import ComposableArchitecture
import Foundation
import Testing
@testable import Cyclometer

/// A cold launch from a Spotlight result, the Start Ride quick action, control or Siri (#697). The
/// command can reach the store before the launch has looked for a ride a kill left behind (#175). It is
/// held until that answer is in, so it is decided against the recovered ride: Start Ride opens the
/// resumed ride's dashboard, never the sheet, and a Spotlight result shows its screen with the ride in
/// the accessory, the cover never put up only to be closed mid-animation. HealthKit's launch prompt
/// (#250) is asked only when nothing is about to be presented, and never ahead of the check.
@MainActor
@Suite("AppFeature — intents held for the launch's resume check")
struct AppLaunchIntentTests {
    private typealias ScanCall = StartSheetPresentationTests.ScanCall

    private static let resumable = RideSummaryUpdate(
        rideId: UUID(uuidString: "00000000-0000-0000-0000-000000000697")!, recordingState: .active,
        durationSeconds: 120, distanceMeters: 800, averageSpeedMPS: 5, maxSpeedMPS: 9
    )
    private static let ride = RideListSummary(
        id: UUID(uuidString: "00000000-0000-0000-0000-000000000529")!,
        title: "Fargo Morning Loop",
        startedAt: Date(timeIntervalSince1970: 1_790_000_000),
        distanceMeters: 42_300,
        durationSeconds: 6_720
    )
    /// "Summit Climb".
    private static let route = RouteSummary.previewRoutes[1]

    /// A launched app, onboarded, before its `.task` has run.
    private func makeStore(
        into log: LockIsolated<[ScanCall]> = LockIsolated([]),
        resuming resumable: RideSummaryUpdate? = nil,
        healthKitClient: HealthKitClient = .mock()
    ) -> TestStoreOf<AppFeature> {
        let store = StartSheetPresentationTests.makeStore(into: log) {
            @Shared(.appPreferences) var preferences
            $preferences.withLock { $0.hasCompletedOnboarding = true }
            return AppFeature.State()
        }
        store.dependencies.persistenceClient = .mock(
            resumableRide: resumable, rides: [Self.ride],
            routes: RouteSummary.previewRoutes, routeDetails: RouteDetail.previewRouteDetails
        )
        store.dependencies.healthKitClient = healthKitClient
        store.dependencies.screenClient = .testValue
        store.exhaustivity = .off(showSkippedAssertions: false)
        return store
    }

    /// The ids of the tab's screens past its list: the detail column's, then those pushed over it.
    private static func screens(_ tab: RidesFeature.State) -> [UUID] {
        (tab.detail.map { [$0.summary.id] } ?? []) + screens(tab.path)
    }

    private static func screens(_ tab: RoutesFeature.State) -> [UUID] {
        (tab.detail.map { [$0.summary.id] } ?? []) + screens(tab.path)
    }

    private static func screens(_ path: StackState<RideRoutePath.State>) -> [UUID] {
        path.map {
            switch $0 {
            case .ride(let detail): detail.summary.id
            case .route(let detail): detail.summary.id
            }
        }
    }

    private static func tookAScan(_ log: [ScanCall]) -> Bool {
        log.contains { if case .begin = $0 { true } else { false } }
    }

    // MARK: - Spotlight

    @Test("A ride from Spotlight, mid-ride, shows S15 over the resumed ride, the cover never up")
    func spotlightRideOverAResumedRide() async {
        let store = makeStore(resuming: Self.resumable)

        await store.send(.intent(.openRide(Self.ride.id)))
        #expect(store.state.heldLaunchIntent == .openRide(Self.ride.id))

        await store.send(.task)
        await store.receive(\.resumableRideFetched)
        #expect(store.state.activeRide?.rideId == Self.resumable.rideId)
        #expect(!store.state.isDashboardPresented)

        await store.receive(\.resumableRideCheckFinished)
        await store.receive(\.intentOpenRideResolved)
        await store.receive(\.rides.open)
        #expect(!store.state.isDashboardPresented)
        #expect(store.state.selectedTab == .rides)
        #expect(Self.screens(store.state.rides) == [Self.ride.id])
        #expect(store.state.heldLaunchIntent == nil)
        await store.skipInFlightEffects(strict: false)
    }

    @Test("A route from Spotlight, mid-ride, shows S20 over the resumed ride, the cover never up")
    func spotlightRouteOverAResumedRide() async {
        let store = makeStore(resuming: Self.resumable)

        await store.send(.intent(.openRoute(Self.route.id)))
        await store.send(.task)
        await store.receive(\.resumableRideFetched)
        #expect(!store.state.isDashboardPresented)

        await store.receive(\.intentOpenRouteResolved)

        await store.receive(\.routes.open)
        #expect(!store.state.isDashboardPresented)
        #expect(store.state.selectedTab == .routes)
        #expect(Self.screens(store.state.routes) == [Self.route.id])
        await store.skipInFlightEffects(strict: false)
    }

    @Test("A ride from Spotlight with no ride to resume opens S15 once the check is done")
    func spotlightRideWithNoRide() async {
        let store = makeStore()

        await store.send(.intent(.openRide(Self.ride.id)))
        #expect(Self.screens(store.state.rides).isEmpty)

        await store.send(.task)
        await store.receive(\.resumableRideCheckFinished)
        await store.receive(\.intentOpenRideResolved)
        await store.receive(\.rides.open)
        #expect(Self.screens(store.state.rides) == [Self.ride.id])
        #expect(store.state.activeRide == nil)
        await store.finish(timeout: effectDrainTimeout)
    }

    // MARK: - Start Ride

    /// Siri's Start Ride, with and without a route, and the control and quick action's.
    nonisolated static let startCommands: [IntentCommand] = [
        .startRide(routeID: nil), .startRide(routeID: RouteSummary.previewRoutes[1].id), .openStartSheet,
    ]

    @Test("Start Ride, mid-ride, opens the resumed ride's dashboard: no sheet, no scan", arguments: startCommands)
    func startOverAResumedRide(_ command: IntentCommand) async {
        let log = LockIsolated<[ScanCall]>([])
        let store = makeStore(into: log, resuming: Self.resumable)

        await store.send(.intent(command))
        #expect(store.state.startSheet == nil)

        await store.send(.task)
        await store.receive(\.resumableRideCheckFinished)
        if case .startRide(routeID: _?) = command {
            await store.receive(\.intentStartRouteResolved)
        } else {
            await store.receive(\.intent)
        }
        #expect(store.state.activeRide?.rideId == Self.resumable.rideId)
        #expect(store.state.isDashboardPresented)
        #expect(store.state.startSheet == nil)
        #expect(!Self.tookAScan(log.value))
        await store.skipInFlightEffects(strict: false)
    }

    @Test("Start Ride with no ride to resume opens the sheet once the check is done", arguments: startCommands)
    func startWithNoRide(_ command: IntentCommand) async {
        let store = makeStore()

        await store.send(.intent(command))
        #expect(store.state.startSheet == nil)

        await store.send(.task)
        await store.receive(\.resumableRideCheckFinished)
        if case .startRide(routeID: _?) = command {
            await store.receive(\.intentStartRouteResolved)
        } else {
            await store.receive(\.intent)
        }
        #expect(store.state.startSheet != nil)
        #expect(store.state.activeRide == nil)
        await store.finish(timeout: effectDrainTimeout)
    }

    @Test("Only the latest command is held: a launch comes from one")
    func latestHeldCommandWins() async {
        let store = makeStore()

        await store.send(.intent(.openRide(Self.ride.id)))
        await store.send(.intent(.openStartSheet))
        #expect(store.state.heldLaunchIntent == .openStartSheet)

        await store.send(.task)
        await store.receive(\.resumableRideCheckFinished)
        await store.receive(\.intent)
        #expect(store.state.startSheet != nil)
        #expect(Self.screens(store.state.rides).isEmpty)
        await store.finish(timeout: effectDrainTimeout)
    }

    /// Closed for the sheet while still coming up, the alert would keep the sheet from ever showing.
    @Test("Start Ride at launch never raises Strava's alert on its way to the sheet", arguments: startCommands)
    func startRideHoldsStravasAlert(_ command: IntentCommand) async {
        let store = makeStore()
        store.state.$isStravaReconnectDue.withLock { $0 = true }

        await store.send(.intent(command))
        await store.send(.task)
        await store.receive(\.resumableRideCheckFinished)
        #expect(store.state.stravaReconnect == nil)
        if case .startRide(routeID: _?) = command {
            await store.receive(\.intent)
            #expect(store.state.stravaReconnect == nil)
            await store.receive(\.intentStartRouteResolved)
        } else {
            await store.receive(\.intent)
        }
        #expect(store.state.startSheet != nil)
        #expect(store.state.stravaReconnect == nil)

        // Still due: asked once the sheet has closed.
        await store.send(.startSheet(.dismiss))
        #expect(store.state.stravaReconnect == .rideNotSentToStrava)
        await store.skipInFlightEffects(strict: false)
    }

    // MARK: - HealthKit

    @Test("A HealthKit request that never returns can't hold up the resume check")
    func hangingHealthKitDoesNotBlockTheCheck() async {
        let requests = LockIsolated(0)
        let store = makeStore(healthKitClient: .mock(onRequestAuthorization: {
            requests.withValue { $0 += 1 }
            try await Task.never()
        }))

        await store.send(.task)
        await store.receive(\.resumableRideCheckFinished)
        #expect(store.state.hasCheckedForResumableRide)
        // The request runs in an effect off the main actor: give it time to have started.
        await allowStrayCallsToLand()
        #expect(requests.value == 1)

        // Its answer is in, so a command now is carried out at once.
        await store.send(.intent(.openStartSheet))
        #expect(store.state.startSheet != nil)
        await store.skipInFlightEffects(strict: false)
    }

    @Test("A launch that resumes a ride doesn't ask HealthKit: the prompt would land on the dashboard's cover")
    func resumeSkipsTheHealthPrompt() async {
        let requests = LockIsolated(0)
        let store = makeStore(
            resuming: Self.resumable,
            healthKitClient: .mock(onRequestAuthorization: { requests.withValue { $0 += 1 } })
        )

        await store.send(.task)
        await store.receive(\.resumableRideFetched)
        await store.receive(\.resumableRideCheckFinished)
        #expect(store.state.isDashboardPresented)
        // Time for a stray request to land before the effects are dropped, or this passes on a
        // launch that asks.
        await allowStrayCallsToLand()
        await store.skipInFlightEffects(strict: false)
        #expect(requests.value == 0)
    }

    @Test("A launch carrying a held command doesn't ask HealthKit: the prompt would land on what it presents")
    func heldCommandSkipsTheHealthPrompt() async {
        let requests = LockIsolated(0)
        let store = makeStore(healthKitClient: .mock(onRequestAuthorization: { requests.withValue { $0 += 1 } }))

        await store.send(.intent(.openStartSheet))
        await store.send(.task)
        await store.receive(\.resumableRideCheckFinished)
        await store.receive(\.intent)
        await store.finish(timeout: effectDrainTimeout)
        #expect(store.state.startSheet != nil)
        #expect(requests.value == 0)
    }
}
