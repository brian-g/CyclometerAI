import ComposableArchitecture
import Foundation
import Testing
@testable import Cyclometer

/// "Ride Not Sent to Strava": an upload Strava refuses the account for tells the rider, on whatever
/// screen they are, and Reconnect leads to S12.1.
@MainActor
@Suite("Strava reconnect alert")
struct StravaReconnectAlertTests {
    private static let rideId = UUID(0)
    private static let other = UUID(1)

    private func makeStore(
        isDisconnected: Bool = true,
        state change: (inout AppFeature.State) -> Void = { _ in }
    ) -> TestStoreOf<AppFeature> {
        let storage = FileStorage.inMemory
        let memory = InMemoryStorage()
        let store = withDependencies {
            $0.defaultFileStorage = storage
            $0.defaultInMemoryStorage = memory
        } operation: {
            @Shared(.appPreferences) var preferences
            $preferences.withLock { $0.connectedServices = [RideDetailSyncedToTests.account(isDisconnected: isDisconnected)] }
            var state = AppFeature.State()
            state.hasCheckedForResumableRide = true
            change(&state)
            return TestStore(initialState: state) {
                AppFeature()
            } withDependencies: {
                $0.defaultFileStorage = storage
                $0.defaultInMemoryStorage = memory
                $0.persistenceClient = .mock()
                $0.date = .constant(Date(timeIntervalSince1970: 2_000_000))
                $0.continuousClock = TestClock()
            }
        }
        store.exhaustivity = .off
        return store
    }

    private func refuse(_ rideId: UUID = rideId) -> AppFeature.Action {
        .syncQueue(.jobFinished(rideId: rideId, outcome: .waitingOnRider))
    }

    @Test("a refused upload says so, and several refused together say it once")
    func asksOnce() async {
        let store = makeStore()
        await store.send(refuse())
        #expect(store.state.stravaReconnect == .rideNotSentToStrava)
        await store.send(refuse(Self.other))
        // Due until it's answered: the app can be ended with the alert up.
        #expect(store.state.isStravaReconnectDue)
        await store.send(.stravaReconnect(.dismiss))
        #expect(store.state.stravaReconnect == nil)
        #expect(!store.state.isStravaReconnectDue)
    }

    @Test("one the rider never answered is asked again at the next launch")
    func asksAfterRelaunch() async {
        let store = makeStore {
            $0.hasCheckedForResumableRide = false
            $0.$isStravaReconnectDue.withLock { $0 = true }
        }
        await store.send(.tabSelected(.routes))
        #expect(store.state.stravaReconnect == nil)
        await store.send(.resumableRideCheckFinished(foundResumableRide: false))
        #expect(store.state.stravaReconnect == .rideNotSentToStrava)
        await store.skipInFlightEffects(strict: false)
    }

    @Test("a waiting ride's retry says so when another request found Strava disconnected")
    func retryFindsItDisconnected() async {
        let store = makeStore()
        store.dependencies.persistenceClient = .mock(
            ridesOwedSync: [OwedSync(rideId: Self.rideId, record: RideSyncRecord(service: .strava, status: .pending))]
        )
        await store.send(.syncQueue(.resume))
        await store.receive(\.syncQueue.owedFetched)
        #expect(store.state.stravaReconnect == .rideNotSentToStrava)
    }

    /// The ride went, or was deleted, before its retry was due, and then Strava dropped the account.
    @Test("a retry left over from a ride that no longer waits says nothing")
    func leftoverRetrySaysNothing() async {
        let clock = TestClock()
        let store = makeStore(isDisconnected: false)
        store.dependencies.continuousClock = clock
        await store.send(.syncQueue(.jobFinished(rideId: Self.rideId, outcome: .waiting)))
        store.state.settings.$preferences.withLock { $0.connectedServices = [RideDetailSyncedToTests.account(isDisconnected: true)] }
        await clock.advance(by: SyncQueueFeature.retryDelays[0])
        await store.receive(\.syncQueue.owedFetched)
        #expect(store.state.stravaReconnect == nil)
        #expect(!store.state.isStravaReconnectDue)
    }

    @Test("an upload that can pass by itself says nothing")
    func waitingSaysNothing() async {
        let store = makeStore(isDisconnected: false)
        await store.send(.syncQueue(.jobFinished(rideId: Self.rideId, outcome: .waiting)))
        #expect(store.state.stravaReconnect == nil)
        #expect(!store.state.isStravaReconnectDue)
        await store.skipInFlightEffects(strict: false)
    }

    @Test("the rider disconnecting Strava themselves, mid-upload, isn't told about it")
    func ownDisconnectSaysNothing() async {
        let store = makeStore()
        store.state.settings.$preferences.withLock { $0.connectedServices = [] }
        await store.send(refuse())
        #expect(store.state.stravaReconnect == nil)
        #expect(!store.state.isStravaReconnectDue)
    }

    @Test("it waits for a tab's sheet to close")
    func waitsForSheet() async {
        let store = makeStore { $0.rides.paywall = PaywallFeature.State(feature: .services) }
        await store.send(refuse())
        #expect(store.state.stravaReconnect == nil)
        await store.send(.rides(.paywall(.dismiss)))
        #expect(store.state.stravaReconnect == .rideNotSentToStrava)
    }

    /// SwiftUI closes a root alert when one comes up in a tab, and the rider never answered it.
    @Test("closed by a tab's alert, it's still due, and asked again after")
    func tabAlertIsNoAnswer() async {
        let store = makeStore()
        await store.send(refuse())
        await store.send(.routes(.importResponse(.failure(RouteImportFailure(GPXImportError.malformed)))))
        await store.send(.stravaReconnect(.dismiss))
        #expect(store.state.stravaReconnect == nil)
        #expect(store.state.isStravaReconnectDue)

        await store.send(.routes(.alert(.dismiss)))
        #expect(store.state.stravaReconnect == .rideNotSentToStrava)
    }

    /// S10's Reconnect, still finishing as the rider closed it, can't resume the queue itself.
    @Test("reconnected before it could show, it never does, and the ride goes")
    func reconnectedFirst() async {
        let store = makeStore { $0.rides.paywall = PaywallFeature.State(feature: .services) }
        await store.send(refuse())
        store.state.settings.$preferences.withLock { $0.connectedServices = [RideDetailSyncedToTests.account()] }
        await store.send(.rides(.paywall(.dismiss)))
        #expect(store.state.stravaReconnect == nil)
        #expect(!store.state.isStravaReconnectDue)
        await store.receive(\.syncQueue.resume)
    }

    @Test("reconnected while it's up, the ride goes once it's answered")
    func reconnectedWhileUp() async {
        let store = makeStore()
        await store.send(refuse())
        store.state.settings.$preferences.withLock { $0.connectedServices = [RideDetailSyncedToTests.account()] }
        await store.send(.stravaReconnect(.dismiss))
        #expect(store.state.stravaReconnect == nil)
        await store.receive(\.syncQueue.resume)
        await store.skipInFlightEffects(strict: false)
    }

    /// The system's sheet is refused during a presentation, and its request then never answers.
    @Test("a launch that shows it doesn't ask for Health as well", arguments: [true, false])
    func launchAsksOneThing(isDue: Bool) async {
        let healthRequests = LockIsolated(0)
        let store = makeStore {
            $0.hasCheckedForResumableRide = false
            $0.$isStravaReconnectDue.withLock { $0 = isDue }
            $0.settings.$preferences.withLock { $0.hasCompletedOnboarding = true }
        }
        store.dependencies.healthKitClient = HealthKitClient.mock(onRequestAuthorization: { healthRequests.withValue { $0 += 1 } })
        await store.send(.resumableRideCheckFinished(foundResumableRide: false))
        await store.finish()
        #expect(healthRequests.value == (isDue ? 0 : 1))
        #expect(store.state.stravaReconnect == (isDue ? .rideNotSentToStrava : nil))
    }

    @Test("Don't Send turns Strava off, drops the waiting ride and doesn't open S12.1")
    func dontSend() async {
        let deleted = LockIsolated<[UUID]>([])
        let store = makeStore()
        store.state.settings.$preferences.withLock { $0.syncDestinationDefaults[.service(.strava)] = true }
        store.dependencies.persistenceClient = .mock(
            ridesOwedSync: [OwedSync(rideId: Self.rideId, record: RideSyncRecord(service: .strava, status: .pending))],
            onDeleteSyncRecord: { id, _ in deleted.withValue { $0.append(id) } }
        )
        await store.send(refuse())
        await store.send(.stravaReconnect(.presented(.dontSend)))
        await store.receive(\.syncQueue.dropWaiting)
        await store.finish()
        #expect(deleted.value == [Self.rideId])
        #expect(!store.state.preferences.isSyncChosen(.service(.strava)))
        #expect(store.state.stravaReconnect == nil)
        #expect(!store.state.isStravaReconnectDue)
        #expect(store.state.settings.path.isEmpty)
    }

    @Test("Reconnect opens S12.1, from the alert and from S15 on either tab", arguments: [
        AppFeature.Action.stravaReconnect(.presented(.reconnect)),
        .rides(.delegate(.reconnectStrava)), .routes(.delegate(.reconnectStrava)),
    ])
    func reconnectOpensAccount(_ action: AppFeature.Action) async {
        let store = makeStore { $0.stravaReconnect = .rideNotSentToStrava }
        await store.send(action)
        #expect(store.state.selectedTab == .settings)
        #expect(store.state.settings.path.count == 1)
        #expect(store.state.settings.path.first?.is(\.stravaAccount) == true)
    }

    /// Shared during the ride: S12.1 is already open for it when the alert comes up (#678).
    @Test("Reconnect keeps an S12.1 open for a shared route, so the connect opens the route too")
    func reconnectKeepsSharedRoute() async {
        let store = makeStore {
            $0.stravaReconnect = .rideNotSentToStrava
            $0.selectedTab = .settings
            $0.pendingSharedStravaRouteID = "42"
            var account = AccountsFeature.State()
            account.connectReason = AccountsFeature.sharedRouteReason
            $0.settings.path = StackState([.stravaAccount(account)])
        }
        await store.send(.stravaReconnect(.presented(.reconnect)))
        #expect(store.state.pendingSharedStravaRouteID == "42")
        #expect(store.state.settings.path.count == 1)
        #expect(store.state.settings.path.first?[case: \.stravaAccount]?.connectReason == AccountsFeature.sharedRouteReason)
    }
}
