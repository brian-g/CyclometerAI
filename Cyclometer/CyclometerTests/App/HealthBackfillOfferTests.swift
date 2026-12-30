import ComposableArchitecture
import Foundation
import Testing
@testable import Cyclometer

/// The unlock's offer to add the rides finished while Free to Apple Health (#793,
/// Monetization.md §4.1): once per unlock, never over another presentation, and Settings' row after.
@MainActor
@Suite("Apple Health backfill offer")
struct HealthBackfillOfferTests {

    /// The deferred rides as the live actor keeps them: counted, then moved to owed together.
    private struct Rides {
        let deferred: LockIsolated<Int>
        let owed = LockIsolated<[OwedHealthWorkout]>([])
        let written = LockIsolated<[UUID]>([])

        init(deferred: Int) { self.deferred = LockIsolated(deferred) }

        var persistenceClient: PersistenceClient {
            var client = PersistenceClient.mock()
            client.countRidesDeferredHealthWorkout = { [deferred] in deferred.value }
            client.oweDeferredHealthWorkouts = { [deferred, owed] in
                let start = Date(timeIntervalSince1970: 1_000_000)
                owed.setValue((0..<deferred.value).map {
                    OwedHealthWorkout(rideId: UUID($0), startedAt: start, endedAt: start.addingTimeInterval(1_800),
                                      distanceMeters: 9_000, movingSeconds: 1_700)
                })
                deferred.setValue(0)
            }
            client.fetchRidesOwedHealthWorkout = { [owed] in owed.value }
            client.settleRideHealthWorkout = { [owed] id in owed.withValue { $0.removeAll { $0.rideId == id } } }
            return client
        }
    }

    /// Free, launched, with nothing on screen. `state` changes that inside the store's storage.
    private func makeStore(
        _ rides: Rides,
        hasAnswered: Bool = false,
        state change: (inout AppFeature.State) -> Void = { _ in }
    ) -> TestStoreOf<AppFeature> {
        let storage = FileStorage.inMemory
        let store = withDependencies {
            $0.defaultFileStorage = storage
        } operation: {
            @Shared(.appPreferences) var preferences
            $preferences.withLock {
                $0.hasAnsweredHealthBackfillOffer = hasAnswered
                // The day-29 sheet (#789) isn't what's tested here.
                $0.hasSeenTrialEnded = true
            }
            var state = AppFeature.State(entitlement: .free)
            state.settings.entitlement = .free
            state.hasCheckedForResumableRide = true
            change(&state)
            return TestStore(initialState: state) {
                AppFeature()
            } withDependencies: {
                $0.defaultFileStorage = storage
                $0.persistenceClient = rides.persistenceClient
                $0.healthKitClient = .mock(onSaveWorkout: { [written = rides.written] workout in
                    written.withValue { $0.append(workout.rideId) }
                })
                $0.date = .constant(Date(timeIntervalSince1970: 2_000_000))
                $0.continuousClock = TestClock()
            }
        }
        store.exhaustivity = .off
        return store
    }

    @Test("an unlock with rides deferred asks, and Add Rides writes them all")
    func addRides() async {
        let rides = Rides(deferred: 2)
        let store = makeStore(rides)

        await store.send(.entitlementChanged(.unlocked))
        await store.receive(\.healthBackfillCounted)
        #expect(store.state.healthBackfill == .offerHealthBackfill(rideCount: 2))
        #expect(store.state.settings.showsAddDeferredRides)

        await store.send(.healthBackfill(.presented(.addRides)))
        await store.receive(\.settings.deferredHealthRidesCounted)
        await store.finish()

        #expect(store.state.healthBackfill == nil)
        #expect(rides.written.value == [UUID(0), UUID(1)])
        #expect(!store.state.settings.showsAddDeferredRides)
        #expect(store.state.preferences.hasAnsweredHealthBackfillOffer)
    }

    @Test("Add Rides has an S15 left open ask Health again (#667)")
    func addRidesRefreshesOpenDetail() async {
        let store = makeStore(Rides(deferred: 1)) {
            $0.rides.detail = RideDetailFeature.State(summary: RideListSummary(
                id: UUID(0), title: "Gnarly", startedAt: Date(timeIntervalSince1970: 1_000_000),
                distanceMeters: 10_000, durationSeconds: 1_800
            ))
        }
        await store.send(.entitlementChanged(.unlocked))
        await store.receive(\.healthBackfillCounted)
        await store.send(.healthBackfill(.presented(.addRides)))
        await store.receive(\.deferredHealthRidesAdded)
        await store.receive(\.rides.detail.presented.healthWorkoutsAdded)
        await store.finish()
    }

    @Test("Not Now writes nothing and leaves Settings' row, which adds them later")
    func notNowThenSettingsRow() async {
        let rides = Rides(deferred: 3)
        let store = makeStore(rides)

        await store.send(.entitlementChanged(.unlocked))
        await store.receive(\.healthBackfillCounted)
        await store.send(.healthBackfill(.presented(.notNow)))
        await store.finish()
        #expect(rides.written.value.isEmpty)
        #expect(store.state.settings.showsAddDeferredRides)

        await store.send(.settings(.addDeferredRidesTapped))
        await store.receive(\.settings.delegate.addDeferredRidesToHealth)
        await store.receive(\.settings.deferredHealthRidesCounted)
        await store.finish()
        #expect(rides.written.value.count == 3)
        #expect(!store.state.settings.showsAddDeferredRides)
    }

    @Test("no question when no ride is deferred")
    func nothingDeferred() async {
        let store = makeStore(Rides(deferred: 0))
        await store.send(.entitlementChanged(.unlocked))
        await store.receive(\.healthBackfillCounted)
        #expect(store.state.healthBackfill == nil)
        #expect(!store.state.preferences.hasAnsweredHealthBackfillOffer)
    }

    /// Every launch reports the unlock again.
    @Test("once answered, the next launch doesn't ask; going back to Free and unlocking again does")
    func askedOncePerUnlock() async {
        let store = makeStore(Rides(deferred: 1), hasAnswered: true)

        await store.send(.entitlementChanged(.unlocked))
        await store.finish()
        #expect(!store.state.isHealthBackfillOfferDue)
        #expect(store.state.healthBackfill == nil)

        await store.send(.entitlementChanged(.free))
        #expect(!store.state.preferences.hasAnsweredHealthBackfillOffer)
        await store.send(.entitlementChanged(.unlocked))
        await store.receive(\.healthBackfillCounted)
        #expect(store.state.healthBackfill == .offerHealthBackfill(rideCount: 1))
    }

    @Test("it waits for the paywall that sold the unlock to close")
    func waitsForPaywall() async {
        let store = makeStore(Rides(deferred: 1)) {
            $0.settings.paywall = PaywallFeature.State(feature: .appleHealth)
        }
        await store.send(.entitlementChanged(.unlocked))
        #expect(store.state.isHealthBackfillOfferDue)
        #expect(store.state.healthBackfill == nil)

        await store.send(.settings(.paywall(.dismiss)))
        await store.receive(\.healthBackfillCounted)
        #expect(store.state.healthBackfill != nil)
    }

    /// The Pair tap that opened the paywall finishes after it (#792), and can ask about replacing a
    /// radar. That alert couldn't show under this one, and would keep Start Ride from opening.
    @Test("it waits for the pairing an unlock finishes, and for the prompt that raises")
    func waitsForPairing() async {
        let radar = UUID(7)
        let store = makeStore(Rides(deferred: 1)) {
            $0.settings.deviceManagement.sources = [.radar: [
                DiscoveredDevice(id: radar, name: "Varia RCT715", kinds: [.radar], roles: [], connectionState: nil),
            ]]
            $0.settings.$preferences.withLock {
                $0.pairedSensors = [PairedSensor(peripheralID: UUID(8), role: .radar, displayName: "Varia RTL515")]
            }
            $0.settings.deviceManagement.paywall = PaywallFeature.State(feature: .radar)
            $0.settings.deviceManagement.radarAwaitingUnlock = radar
        }
        store.dependencies.entitlements = .unlocked

        await store.send(.entitlementChanged(.unlocked))
        await store.send(.settings(.deviceManagement(.paywall(.dismiss))))
        #expect(store.state.isHealthBackfillOfferDue, "the sheet is still closing")

        await store.send(.settings(.deviceManagement(.paywallClosed)))
        await store.receive(\.settings.deviceManagement.radarAccessResolved)
        #expect(store.state.settings.deviceManagement.collisionAlert != nil)
        #expect(store.state.healthBackfill == nil)

        await store.send(.settings(.deviceManagement(.collisionAlert(.dismiss))))
        await store.receive(\.healthBackfillCounted)
        #expect(store.state.healthBackfill != nil)
    }

    enum Tab: CaseIterable { case rides, routes }

    /// S15's Apple Health tap finishes after the unlock (#814): the ride is still deferred as its
    /// paywall closes, and the question mustn't offer the ride the rider has just sent.
    @Test("a ride S15's capsule adds to Health on the unlock isn't counted", arguments: Tab.allCases)
    func skipsTheRideS15Adds(from tab: Tab) async {
        let rides = Rides(deferred: 1)
        let store = makeStore(rides) {
            var detail = RideDetailFeature.State(summary: RideListSummary(
                id: UUID(0), title: "Gnarly", startedAt: Date(timeIntervalSince1970: 1_000_000),
                distanceMeters: 10_000, durationSeconds: 1_800
            ))
            detail.stats = RideStats(averageSpeedMPS: 6, maxSpeedMPS: 11, endedAt: Date(timeIntervalSince1970: 1_001_800))
            detail.healthPresence = .absent
            // Asked for before the unlock, as the locked capsule leaves it.
            detail.syncAwaitingUnlock = .appleHealth
            // The Synced To row shows for an unsent ride only while Strava is connected.
            detail.$preferences.withLock { $0.connectedServices = [RideDetailSyncedToTests.account()] }
            switch tab {
            case .rides: $0.rides.detail = detail
            case .routes: $0.routes.path[id: 0] = .ride(detail)
            }
        }
        store.dependencies.entitlements = .unlocked
        // Held, so the ride is still deferred while the question could be asked.
        let (gate, marked) = AsyncStream<Void>.makeStream()
        store.dependencies.persistenceClient.setHealthWorkoutStatus = { [deferred = rides.deferred] _, status in
            for await _ in gate { break }
            if status == .owed { deferred.setValue(0) }
        }
        let s15: (RideDetailFeature.Action) -> AppFeature.Action = {
            switch tab {
            case .rides: .rides(.detail(.presented($0)))
            case .routes: .routes(.path(.element(id: 0, action: .ride($0))))
            }
        }

        await store.send(.entitlementChanged(.unlocked))
        #expect(store.state.isHealthBackfillOfferDue)
        await store.send(s15(.paywallClosed))
        switch tab {
        case .rides: await store.receive(\.rides.detail.presented.accessResolved)
        case .routes: await store.receive(\.routes.path[id: 0].ride.accessResolved)
        }
        switch tab {
        case .rides: await store.receive(\.rides.detail.presented.delegate)
        case .routes: await store.receive(\.routes.path[id: 0].ride.delegate)
        }
        await allowStrayCallsToLand()
        #expect(store.state.savingHealthChoiceIDs == [UUID(0)])
        #expect(store.state.isHealthBackfillOfferDue)
        #expect(store.state.healthBackfill == nil)

        marked.yield()
        await store.receive(\.healthChoiceSaved)
        #expect(store.state.savingHealthChoiceIDs.isEmpty)
        await store.receive(\.healthBackfillCounted, 0)
        #expect(store.state.healthBackfill == nil)
    }

    /// An alert raised under Strava's sign-in never shows, and would keep Start Ride from opening.
    @Test("it waits for the Strava sign-in an unlock goes on to (#814)")
    func waitsForStravaSignIn() async {
        let (gate, signedIn) = AsyncStream<Void>.makeStream()
        let store = makeStore(Rides(deferred: 1)) {
            var account = AccountsFeature.State()
            account.tapAwaitingUnlock = .connect
            $0.settings.path[id: 0] = .stravaAccount(account)
        }
        store.dependencies.entitlements = .unlocked
        store.dependencies.stravaAuth.connect = {
            for await _ in gate { break }
            throw StravaAuthError.cancelled
        }

        await store.send(.entitlementChanged(.unlocked))
        #expect(store.state.isHealthBackfillOfferDue, "Connect is waiting on the paywall")
        await store.send(.settings(.path(.element(id: 0, action: .stravaAccount(.paywallClosed)))))
        await store.receive(\.settings.path[id: 0].stravaAccount.accessResolved)
        #expect(store.state.isHealthBackfillOfferDue, "the sign-in is showing")
        #expect(store.state.healthBackfill == nil)

        signedIn.yield()
        await store.receive(\.settings.path[id: 0].stravaAccount.connectFinished)
        await store.receive(\.healthBackfillCounted)
        #expect(store.state.healthBackfill != nil)
    }

    enum Obstacle: CaseIterable {
        case launch, ride, pendingSummary, summary, closingSummary, deletingRide, startSheet, onboarding
        case routesAlert, routesFilter, filePicker, syncAwaitingUnlock
    }

    @Test("it waits for whatever else is up", arguments: Obstacle.allCases)
    func waits(for obstacle: Obstacle) async {
        let store = makeStore(Rides(deferred: 1)) {
            switch obstacle {
            case .launch: $0.hasCheckedForResumableRide = false
            case .ride: $0.activeRide = ActiveRideFeature.State(recordingState: .active)
            case .pendingSummary: $0.pendingRideSummary = RideSummaryFeature.State(rideId: UUID(9))
            case .summary: $0.rideSummary = RideSummaryFeature.State(rideId: UUID(9))
            case .closingSummary: $0.savingHealthChoiceIDs = [UUID(9)]
            case .deletingRide: $0.rides.deletingRideIds = [UUID(9)]
            case .routesAlert: $0.routes.alert = AlertState { TextState("Duplicate Route") }
            case .routesFilter: $0.routes.isFilterSheetPresented = true
            case .filePicker: $0.routes.isImporterPresented = true
            case .syncAwaitingUnlock: $0.rides.syncAwaitingUnlock = UUID(9)
            case .startSheet: $0.startSheet = StartSheetFeature.State(route: nil)
            case .onboarding: $0.onboarding = OnboardingFeature.State(step: .welcome)
            }
        }
        let routes = store.state.routes
        await store.send(.entitlementChanged(.unlocked))
        #expect(store.state.isHealthBackfillOfferDue)
        #expect(store.state.healthBackfill == nil)
        // Waited for, never closed: an import's alert holds the route it would save.
        #expect(store.state.routes == routes)
    }

    @Test("Start Ride takes the offer's place, and it's asked again after")
    func startRideReplacesOffer() async {
        let store = makeStore(Rides(deferred: 1))
        await store.send(.entitlementChanged(.unlocked))
        await store.receive(\.healthBackfillCounted)
        #expect(store.state.healthBackfill != nil)

        await store.send(.startRideButtonTapped)
        #expect(store.state.startSheet != nil)
        #expect(store.state.healthBackfill == nil)
        #expect(store.state.isHealthBackfillOfferDue)

        await store.send(.startSheet(.dismiss))
        await store.receive(\.healthBackfillCounted)
        #expect(store.state.healthBackfill != nil)
    }

    @Test("a ride deleted from its S10 is gone before the rides are counted")
    func deletedFromSummary() async {
        let rides = Rides(deferred: 1)
        let store = makeStore(rides) {
            $0.rideSummary = RideSummaryFeature.State(rideId: UUID(9))
            $0.isHealthBackfillOfferDue = true
            $0.entitlement = .unlocked
        }
        store.dependencies.persistenceClient.deleteRide = { [deferred = rides.deferred] _ in deferred.setValue(0) }

        await store.send(.rideSummary(.presented(.delegate(.deleteRide))))
        #expect(store.state.isHealthBackfillOfferDue)
        await store.receive(\.rides.deleteFinished)
        await store.receive(\.healthBackfillCounted)
        #expect(store.state.healthBackfill == nil)
    }

    @Test("something opened during the count puts the question off, not away")
    func openedDuringCount() async {
        let store = makeStore(Rides(deferred: 1)) {
            $0.rideSummary = RideSummaryFeature.State(rideId: UUID(9))
            $0.entitlement = .unlocked
        }
        await store.send(.healthBackfillCounted(1))
        #expect(store.state.healthBackfill == nil)
        #expect(store.state.isHealthBackfillOfferDue)
    }

    @Test("while Free, Settings has no row and a tap adds nothing")
    func noRowWhileFree() async {
        let store = makeStore(Rides(deferred: 2)) { $0.settings.deferredHealthRideCount = 2 }
        #expect(!store.state.settings.showsAddDeferredRides)
        store.exhaustivity = .on
        await store.send(.settings(.addDeferredRidesTapped))
    }
}
