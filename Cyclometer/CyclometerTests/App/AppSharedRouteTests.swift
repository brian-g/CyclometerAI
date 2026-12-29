import ComposableArchitecture
import Foundation
import SwiftUI
import Testing
@testable import Cyclometer

/// A Strava route shared to Acme Ride from another app (#678): the share extension leaves it in
/// `SharedRouteInbox`, and the app takes it as it becomes active and opens S20, or S12.1 first
/// when Strava isn't connected.
///
/// How the Strava tab opens the route is `StravaRoutesFeatureTests`' business; here, that it gets
/// there, and that the rider is looking at it.
@MainActor
@Suite("AppFeature — a route shared from Strava")
struct AppSharedRouteTests {
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)
    private static let routeID = "3533271018670171846"

    private static let account = ConnectedService(
        serviceType: .strava, keychainIdentifier: "strava", athleteID: "1",
        grantedScopes: Set(StravaConfig.requestedScopes), connectedAt: now
    )

    /// A cached copy fetched an hour ago, so the Strava tab opens it without a fetch.
    private static let cached = RouteSummary.cachedStrava(
        try! GPXRouteImporter.route(from: StravaRoutesFeatureTests.gpx),
        stravaRouteID: routeID, fetchedAt: now.addingTimeInterval(-3_600)
    )

    private static func shared(ago age: TimeInterval) -> SharedRoute {
        SharedRoute(stravaRouteID: routeID, sharedAt: now.addingTimeInterval(-age))
    }

    /// The store, and a way to connect Strava mid-test. `configure` runs inside the storage scope,
    /// so the state's `@SharedReader` preferences read the seeded account and onboarding.
    private func makeStore(
        connected: Bool,
        onboarded: Bool = true,
        inbox: SharedRoute?,
        takes: LockIsolated<Int> = LockIsolated(0),
        entitlements: EntitlementsClient = .testValue,
        _ configure: (inout AppFeature.State) -> Void = { _ in }
    ) -> (TestStoreOf<AppFeature>, connect: () -> Void) {
        let storage = FileStorage.inMemory
        let waiting = LockIsolated(inbox)
        return withDependencies {
            $0.defaultFileStorage = storage
        } operation: {
            @Shared(.appPreferences) var preferences
            $preferences.withLock {
                $0.hasCompletedOnboarding = onboarded
                // The day-29 sheet (#789) has its own tests.
                $0.hasSeenTrialEnded = true
                if connected { $0.connectedServices = [Self.account] }
            }
            var initial = AppFeature.State()
            configure(&initial)
            let store = TestStore(initialState: initial) {
                AppFeature()
            } withDependencies: {
                $0.defaultFileStorage = storage
                $0.date = .constant(Self.now)
                $0.continuousClock = TestClock()
                $0.uuid = .incrementing
                $0.bleCSCClient = .testValue
                $0.bleHRClient = .testValue
                $0.variaRadarClient = .testValue
                $0.locationClient = .testValue
                $0.hapticsClient = .testValue
                $0.healthKitClient = .testValue
                $0.mapSnapshotClient = .testValue
                $0.persistenceClient = .mock(stravaRoutes: [Self.cached])
                $0.strava = .mock()
                $0.entitlements = entitlements
                $0.sharedRouteInbox.take = {
                    takes.withValue { $0 += 1 }
                    return waiting.withValue { route in defer { route = nil }; return route }
                }
            }
            // The rest of `scenePhaseChanged` is covered elsewhere.
            store.exhaustivity = .off(showSkippedAssertions: false)
            return (store, { $preferences.withLock { $0.connectedServices = [Self.account] } })
        }
    }

    @Test("Connected: becoming active opens the shared route's S20 from the Strava tab, popping what was there")
    func connectedOpensS20() async {
        let (store, _) = makeStore(connected: true, inbox: Self.shared(ago: 60)) {
            $0.selectedTab = .rides
            $0.routes.detail = RouteDetailFeature.State(summary: RouteSummary.previewRoutes[1])
            $0.routes.path.append(.route(RouteDetailFeature.State(summary: RouteSummary.previewRoutes[0])))
        }

        await store.send(.scenePhaseChanged(.active))
        await store.receive(\.sharedRouteReceived) {
            $0.selectedTab = .routes
            $0.routes.source = .strava
            $0.routes.detail = nil
            $0.routes.path.removeAll()
        }
        await store.receive(\.routes.strava.openSharedRoute)
        await store.receive(\.routes.strava.delegate.open)
        #expect(store.state.routes.path.isEmpty)
        #expect(store.state.routes.detail?.summary.stravaRouteID == Self.routeID)
        await store.finish()
    }

    @Test("A route shared more than ten minutes ago doesn't open")
    func expiredRouteIgnored() async {
        let (store, _) = makeStore(connected: true, inbox: Self.shared(ago: AppFeature.sharedRouteLifetime + 1))

        await store.send(.scenePhaseChanged(.active))
        await store.receive(\.sharedRouteReceived)
        await store.finish()
        #expect(store.state.selectedTab == .rides)
        #expect(store.state.routes.detail == nil && store.state.routes.path.isEmpty)
    }

    @Test("Over onboarding, a shared route is dropped")
    func onboardingDropsTheRoute() async {
        let takes = LockIsolated(0)
        let (store, _) = makeStore(connected: true, onboarded: false, inbox: Self.shared(ago: 60), takes: takes) {
            $0.onboarding = OnboardingFeature.State(step: .welcome)
        }

        await store.send(.scenePhaseChanged(.active))
        await store.receive(\.sharedRouteReceived)
        await store.finish()
        #expect(takes.value == 1, "Taken, so it doesn't open at a later `.active`")
        #expect(store.state.selectedTab == .rides)
        #expect(store.state.routes.detail == nil && store.state.routes.path.isEmpty)
        #expect(store.state.pendingSharedStravaRouteID == nil)
    }

    @Test("Not onboarded, before `.task` has presented onboarding, a shared route is dropped")
    func notOnboardedAheadOfTaskDropsTheRoute() async {
        let (store, _) = makeStore(connected: false, onboarded: false, inbox: Self.shared(ago: 60))

        await store.send(.scenePhaseChanged(.active))
        await store.receive(\.sharedRouteReceived)
        await store.finish()
        #expect(store.state.selectedTab == .rides)
        #expect(store.state.settings.path.isEmpty)
        #expect(store.state.pendingSharedStravaRouteID == nil)
    }

    @Test("Not connected: S12.1 opens with the reason, and its connect opens the route")
    func notConnectedConnectsFirst() async throws {
        let (store, connect) = makeStore(connected: false, inbox: Self.shared(ago: 60))

        await store.send(.sharedRouteReceived(Self.shared(ago: 60), hasFullAccess: true)) {
            $0.selectedTab = .settings
            $0.pendingSharedStravaRouteID = Self.routeID
        }
        let account = store.state.settings.path.last?.stravaAccount
        #expect(store.state.settings.path.count == 1)
        #expect(account?.connectReason == AccountsFeature.sharedRouteReason)
        let id = try #require(store.state.settings.path.ids.last)

        connect()
        await store.send(.settings(.path(.element(id: id, action: .stravaAccount(.connectFinished(.connected(missing: []))))))) {
            $0.pendingSharedStravaRouteID = nil
            $0.selectedTab = .routes
            $0.routes.source = .strava
        }
        await store.receive(\.routes.strava.openSharedRoute)
        await store.receive(\.routes.strava.delegate.open)
        #expect(store.state.routes.detail?.summary.stravaRouteID == Self.routeID)
        await store.finish()
    }

    /// #669's alert names what the sign-in came back without. Opening the route at once would
    /// switch tabs and leave the alert on Settings, unseen.
    @Test("A connect missing a permission keeps the rider on S12.1's alert; closing it opens the route")
    func connectMissingPermissionWaitsForTheAlert() async throws {
        let (store, connect) = makeStore(connected: false, inbox: nil)

        await store.send(.sharedRouteReceived(Self.shared(ago: 60), hasFullAccess: true))
        let id = try #require(store.state.settings.path.ids.last)

        connect()
        let missing = StravaPermission.missing(from: Set(StravaConfig.requestedScopes).subtracting([StravaConfig.privateDataScope]))
        try #require(!missing.isEmpty)
        await store.send(.settings(.path(.element(id: id, action: .stravaAccount(.connectFinished(.connected(missing: missing)))))))
        #expect(store.state.selectedTab == .settings)
        #expect(store.state.pendingSharedStravaRouteID == Self.routeID)
        #expect(store.state.settings.path[id: id]?.stravaAccount?.alert != nil)

        await store.send(.settings(.path(.element(id: id, action: .stravaAccount(.alert(.dismiss)))))) {
            $0.pendingSharedStravaRouteID = nil
            $0.selectedTab = .routes
            $0.routes.source = .strava
        }
        await store.receive(\.routes.strava.openSharedRoute)
        await store.finish()
    }

    @Test("Shared during a ride, the route waits rather than switching tabs under the dashboard")
    func rideHoldsTheRoute() async {
        let (store, _) = makeStore(connected: true, inbox: nil) {
            $0.activeRide = ActiveRideFeature.State(rideId: UUID(), recordingState: .active)
        }

        await store.send(.sharedRouteReceived(Self.shared(ago: 60), hasFullAccess: true)) {
            $0.heldSharedStravaRouteID = Self.routeID
        }
        #expect(store.state.selectedTab == .rides)
    }

    @Test("Shared while S10 is up, the route waits for S10 to close, then opens")
    func summaryHoldsTheRoute() async {
        let (store, _) = makeStore(connected: true, inbox: nil) {
            $0.rideSummary = RideSummaryFeature.State(rideId: UUID())
        }
        store.dependencies.healthKitClient.deleteWorkout = { _ in }

        // Older than the inbox's ten minutes by the time S10 closes: a ride can take hours.
        await store.send(.sharedRouteReceived(Self.shared(ago: 60), hasFullAccess: true)) {
            $0.heldSharedStravaRouteID = Self.routeID
        }
        #expect(store.state.selectedTab == .rides)

        await store.send(.rideSummary(.presented(.delegate(.deleteRide)))) {
            $0.rideSummary = nil
            $0.heldSharedStravaRouteID = nil
            $0.selectedTab = .routes
            $0.routes.source = .strava
        }
        await store.receive(\.routes.strava.openSharedRoute)
        await store.receive(\.routes.strava.delegate.open)
        await store.finish()
    }

    @Test("Leaving S12.1 without connecting drops the shared route; a later connect opens nothing")
    func leavingS121DropsTheRoute() async throws {
        let (store, connect) = makeStore(connected: false, inbox: nil)

        await store.send(.sharedRouteReceived(Self.shared(ago: 60), hasFullAccess: true))
        let id = try #require(store.state.settings.path.ids.last)
        await store.send(.settings(.path(.popFrom(id: id)))) {
            $0.pendingSharedStravaRouteID = nil
        }

        connect()
        await store.send(.settings(.delegate(.stravaConnected)))
        await store.finish()
        #expect(store.state.selectedTab == .settings)
    }

    @Test("Changing tab without connecting drops the shared route, and S12.1 stops giving the reason")
    func changingTabDropsTheRoute() async {
        let (store, _) = makeStore(connected: false, inbox: nil)

        await store.send(.sharedRouteReceived(Self.shared(ago: 60), hasFullAccess: true))
        await store.send(.tabSelected(.rides)) {
            $0.selectedTab = .rides
            $0.pendingSharedStravaRouteID = nil
        }
        #expect(store.state.settings.path.count == 1, "S12.1 stays on the Settings stack")
        #expect(store.state.settings.path.last?.stravaAccount?.connectReason == nil)
    }

    // MARK: - While Free (#667)

    /// The launch's first `.active` can beat the first entitlement answer, with `entitlement` still
    /// its trial guess: the client's own answer decides.
    @Test("While Free a shared route opens the paywall on the Routes tab, a cold launch included", arguments: [
        EntitlementState.free, .trial(daysRemaining: TrialClock.length),
    ])
    func freeOpensThePaywall(known: EntitlementState) async {
        let (store, _) = makeStore(connected: true, inbox: Self.shared(ago: 60), entitlements: .free) {
            $0.entitlement = known
            $0.hasCheckedForResumableRide = true
            // S20 left open would cover the list, which presents the paywall.
            $0.routes.detail = RouteDetailFeature.State(summary: RouteSummary.previewRoutes[0])
        }
        await store.send(.scenePhaseChanged(.active))
        await store.receive(\.sharedRouteReceived) {
            $0.selectedTab = .routes
            $0.routes.paywall = PaywallFeature.State(feature: .services)
            $0.routes.sharedStravaRouteIDAwaitingUnlock = Self.routeID
            $0.routes.detail = nil
        }
        await store.finish()
        #expect(store.state.routes.detail == nil)
    }

    @Test("Unlocking from that paywall opens the route, even before the app hears of the unlock")
    func unlockOpensTheRoute() async {
        let current = LockIsolated(EntitlementState.free)
        let (store, _) = makeStore(connected: true, inbox: nil, entitlements: .mock(.free, current: current)) {
            $0.hasCheckedForResumableRide = true
            $0.entitlement = .free
        }
        await store.send(.sharedRouteReceived(Self.shared(ago: 60), hasFullAccess: false))
        #expect(store.state.routes.paywall != nil)
        current.setValue(.unlocked)
        await store.send(.routes(.paywall(.dismiss))) {
            $0.routes.paywall = nil
            $0.routes.sharedStravaRouteIDAwaitingUnlock = nil
        }
        await store.receive(\.sharedRoutePaywallClosed)
        await store.receive(\.routes.strava.openSharedRoute)
        await store.receive(\.routes.strava.delegate.open)
        #expect(store.state.routes.detail?.summary.stravaRouteID == Self.routeID)
        await store.finish()
    }

    @Test("Closing that paywall without unlocking drops the route")
    func closingThePaywallDropsTheRoute() async {
        let (store, _) = makeStore(connected: true, inbox: nil, entitlements: .free) {
            $0.entitlement = .free
            $0.hasCheckedForResumableRide = true
        }
        await store.send(.sharedRouteReceived(Self.shared(ago: 60), hasFullAccess: false))
        await store.send(.routes(.paywall(.dismiss)))
        await store.receive(\.sharedRoutePaywallClosed)
        await store.finish()
        #expect(store.state.routes.detail == nil)
        #expect(store.state.routes.source == .local)
        #expect(store.state.routes.sharedStravaRouteIDAwaitingUnlock == nil)
    }

    @Test("Under the Start Sheet, which the paywall can't open over, the route is dropped")
    func startSheetDropsTheRoute() async {
        let (store, _) = makeStore(connected: true, inbox: nil, entitlements: .free) {
            $0.entitlement = .free
            $0.hasCheckedForResumableRide = true
            $0.startSheet = StartSheetFeature.State()
        }
        await store.send(.sharedRouteReceived(Self.shared(ago: 60), hasFullAccess: false))
        #expect(store.state.routes.paywall == nil)
        #expect(store.state.startSheet != nil)
        #expect(store.state.selectedTab == .rides)
    }

    /// A sheet can't show over a root alert, and stays set with nothing on screen.
    @Test("Under the store reset's alert, which the paywall can't open over, the route is dropped")
    func storeResetDropsTheRoute() async {
        let (store, _) = makeStore(connected: false, inbox: nil) {
            $0.hasCheckedForResumableRide = true
            $0.entitlement = .free
            $0.storeReset = .confirmReset(.available)
        }

        await store.send(.sharedRouteReceived(Self.shared(ago: 60), hasFullAccess: false))
        #expect(store.state.routes.paywall == nil)
        #expect(store.state.heldSharedStravaRouteID == nil)
        #expect(store.state.storeReset != nil)
        await store.finish()
    }

    /// A store at launch, while Free, with the alert a quit left unanswered up and a route shared.
    private func shareUnderStravaAlert() async -> TestStoreOf<AppFeature> {
        let (store, _) = makeStore(connected: false, inbox: nil, entitlements: .free) {
            $0.entitlement = .free
            $0.$isStravaReconnectDue.withLock { $0 = true }
        }
        await store.send(.sharedRouteReceived(Self.shared(ago: 60), hasFullAccess: false))
        await store.send(.resumableRideCheckFinished(foundResumableRide: false))
        #expect(store.state.stravaReconnect == .rideNotSentToStrava)

        await store.receive(\.sharedRouteReceived)
        #expect(store.state.stravaReconnect == .rideNotSentToStrava)
        #expect(store.state.routes.paywall == nil)
        #expect(store.state.heldSharedStravaRouteID == Self.routeID)
        return store
    }

    @Test("With \"Ride Not Sent to Strava\" up, the paywall waits for the answer", arguments: [
        PresentationAction<AppFeature.Action.StravaReconnect>.dismiss, .presented(.dontSend),
    ])
    func paywallWaitsForTheStravaAlert(_ answer: PresentationAction<AppFeature.Action.StravaReconnect>) async {
        let store = await shareUnderStravaAlert()

        await store.send(.stravaReconnect(answer))
        #expect(store.state.stravaReconnect == nil)
        #expect(!store.state.isStravaReconnectDue)
        #expect(store.state.selectedTab == .routes)
        #expect(store.state.routes.paywall != nil)
        #expect(store.state.routes.sharedStravaRouteIDAwaitingUnlock == Self.routeID)
        #expect(store.state.heldSharedStravaRouteID == nil)
        await store.skipInFlightEffects(strict: false)
    }

    @Test("Reconnect on that alert opens S12.1, whose connect opens the route")
    func reconnectKeepsTheSharedRoute() async {
        let store = await shareUnderStravaAlert()

        await store.send(.stravaReconnect(.presented(.reconnect)))
        #expect(store.state.selectedTab == .settings)
        #expect(store.state.settings.path.count == 1)
        #expect(store.state.routes.paywall == nil)
        #expect(store.state.pendingSharedStravaRouteID == Self.routeID)
        #expect(store.state.heldSharedStravaRouteID == nil)
        await store.skipInFlightEffects(strict: false)
    }

    @Test("Before the launch's look for a killed ride answers, the paywall waits for it", arguments: [false, true])
    func paywallWaitsForTheResumeCheck(foundRide: Bool) async {
        let (store, _) = makeStore(connected: true, inbox: nil, entitlements: .free) { $0.entitlement = .free }
        await store.send(.sharedRouteReceived(Self.shared(ago: 60), hasFullAccess: false)) {
            $0.heldSharedStravaRouteID = Self.routeID
        }
        #expect(store.state.routes.paywall == nil)

        guard !foundRide else {
            // Resumed: held until its S10 closes, like any route shared during a ride.
            let ride = ActiveRideFeature.State(rideId: UUID(), recordingState: .active)
            let (resumed, _) = makeStore(connected: true, inbox: nil, entitlements: .free) {
                $0.entitlement = .free
                $0.activeRide = ride
                $0.heldSharedStravaRouteID = Self.routeID
            }
            await resumed.send(.resumableRideCheckFinished(foundResumableRide: true))
            #expect(resumed.state.heldSharedStravaRouteID == Self.routeID)
            #expect(resumed.state.routes.paywall == nil)
            await resumed.skipInFlightEffects(strict: false)
            return
        }
        await store.send(.resumableRideCheckFinished(foundResumableRide: false)) {
            $0.heldSharedStravaRouteID = nil
        }
        await store.receive(\.sharedRouteReceived) {
            $0.routes.paywall = PaywallFeature.State(feature: .services)
        }
        await store.skipInFlightEffects(strict: false)
    }

    @Test("While Free, a route held through S10 opens the paywall only once S10's sheet has gone")
    func heldRoutePaywallWaitsForS10() async {
        let (store, _) = makeStore(connected: true, inbox: nil, entitlements: .free) {
            $0.entitlement = .free
            $0.hasCheckedForResumableRide = true
            $0.rideSummary = RideSummaryFeature.State(rideId: UUID())
            $0.heldSharedStravaRouteID = Self.routeID
        }
        store.exhaustivity = .off
        store.dependencies.healthKitClient.deleteWorkout = { _ in }

        await store.send(.rideSummary(.presented(.delegate(.deleteRide))))
        #expect(store.state.rideSummary == nil)
        #expect(store.state.routes.paywall == nil)
        #expect(store.state.heldSharedStravaRouteID == Self.routeID)

        await store.send(.summaryDismissalCompleted)
        #expect(store.state.routes.paywall == PaywallFeature.State(feature: .services))
        #expect(store.state.selectedTab == .routes)
        #expect(store.state.heldSharedStravaRouteID == nil)
        await store.skipInFlightEffects(strict: false)
    }

    @Test("The trial ending closes a Strava route left open on either tab, and leaves a saved one")
    func trialEndClosesStravaRoutes() async {
        let strava = RouteDetailFeature.State(summary: Self.cached)
        let saved = RouteDetailFeature.State(summary: RouteSummary.previewRoutes[0])
        let (store, _) = makeStore(connected: true, inbox: nil) {
            $0.routes.detail = strava
            $0.rides.path.append(.route(saved))
            $0.rides.path.append(.route(strava))
        }
        await store.send(.entitlementChanged(.free))
        #expect(store.state.routes.detail == nil)
        #expect(store.state.rides.path.map(\.routeID) == [saved.summary.id])
    }
}
