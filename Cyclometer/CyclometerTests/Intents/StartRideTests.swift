import ComposableArchitecture
import Foundation
import Testing
@testable import Cyclometer

/// `IntentCommand.startRide` (#525): the Start Sheet, the route preselected, or the dashboard with a
/// ride in progress. Never a ride by itself (OQ18).
///
/// Built on `StartSheetPresentationTests.makeStore`, whose scan log shows the sheet opened the way
/// the toolbar's Start Ride opens it.
@MainActor
@Suite("Start Ride intent")
struct StartRideTests {
    typealias ScanCall = StartSheetPresentationTests.ScanCall

    /// "Summit Climb".
    private static let route = RouteSummary.previewRoutes[1]
    private static let begun: [ScanCall] = [.begin(.speedCadence), .begin(.radar), .begin(.heartRate)]

    private struct ReadFailed: Error {}

    private func makeStore(
        into log: LockIsolated<[ScanCall]>,
        hasCompletedOnboarding: Bool = true,
        initialState: () -> AppFeature.State = { AppFeature.State() }
    ) -> TestStoreOf<AppFeature> {
        let store = StartSheetPresentationTests.makeStore(into: log) {
            // Seeded in the store's own storage, which this closure runs in. Onboarded, as any rider
            // the intent opens the sheet for; `onboardingNotCompleted` covers the rest.
            @Shared(.appPreferences) var preferences
            $preferences.withLock { $0.hasCompletedOnboarding = hasCompletedOnboarding }
            // Past the launch's resume check, which holds a command that arrives before it (#697).
            var state = initialState()
            state.hasCheckedForResumableRide = true
            return state
        }
        store.dependencies.persistenceClient = .mock(
            routes: RouteSummary.previewRoutes, routeDetails: RouteDetail.previewRouteDetails
        )
        store.exhaustivity = .off(showSkippedAssertions: false)
        return store
    }

    /// A sheet up on `route`, as Use This Route leaves it.
    private static func sheetOpen(on route: RouteReference?) -> AppFeature.State {
        var state = AppFeature.State()
        state.startSheet = StartSheetFeature.State(route: route)
        return state
    }

    @Test("With no route, it opens the Start Sheet on a free ride, with its pairing scan, and starts nothing")
    func opensTheSheet() async {
        let log = LockIsolated<[ScanCall]>([])
        let store = makeStore(into: log)

        await store.send(.intent(.startRide(routeID: nil)))
        await store.finish()

        #expect(store.state.startSheet != nil)
        #expect(store.state.startSheet?.route == nil)
        #expect(store.state.startSheet?.isStarting == false)
        #expect(store.state.activeRide == nil)
        #expect(log.value == Self.begun)
    }

    @Test("A named route is preselected, as Use This Route preselects it")
    func preselectsTheRoute() async {
        let log = LockIsolated<[ScanCall]>([])
        let store = makeStore(into: log)

        await store.send(.intent(.startRide(routeID: Self.route.id)))
        await store.receive(\.intentStartRouteResolved, Self.route.reference)
        await store.finish()

        #expect(store.state.startSheet?.route == Self.route.reference)
        #expect(store.state.activeRide == nil)
        #expect(log.value == Self.begun)
    }

    @Test("A route id that no longer resolves opens the sheet with no route")
    func unknownRoute() async {
        let log = LockIsolated<[ScanCall]>([])
        let store = makeStore(into: log)

        await store.send(.intent(.startRide(routeID: UUID())))
        await store.receive(\.intentStartRouteResolved, nil)
        await store.finish()

        #expect(store.state.startSheet != nil)
        #expect(store.state.startSheet?.route == nil)
        #expect(log.value == Self.begun)
    }

    @Test("A route that can't be read opens the sheet with no route")
    func unreadableRoute() async {
        let log = LockIsolated<[ScanCall]>([])
        let store = makeStore(into: log)
        store.dependencies.persistenceClient.fetchRouteSummary = { _ in throw ReadFailed() }

        await store.send(.intent(.startRide(routeID: Self.route.id)))
        await store.receive(\.intentStartRouteResolved, nil)
        await store.finish()

        #expect(store.state.startSheet?.route == nil)
        #expect(store.state.startSheet != nil)
    }

    @Test("With a ride in progress it opens the dashboard, from the accessory too, and no sheet",
          arguments: [RideRecordingState.active, .paused], [true, false])
    func rideInProgress(_ recordingState: RideRecordingState, isDashboardPresented: Bool) async {
        let log = LockIsolated<[ScanCall]>([])
        let store = makeStore(into: log) {
            AppFeature.State(
                activeRide: ActiveRideFeature.State(recordingState: recordingState),
                isDashboardPresented: isDashboardPresented
            )
        }

        await store.send(.intent(.startRide(routeID: Self.route.id)))
        await store.receive(\.intentStartRouteResolved, Self.route.reference)
        await store.finish()

        #expect(store.state.isDashboardPresented)
        #expect(store.state.startSheet == nil)
        #expect(store.state.activeRide?.recordingState == recordingState)
        #expect(log.value.isEmpty)
    }

    /// The ride starting isn't in `activeRide` yet; the dashboard opens on its own when it is.
    @Test("With the sheet writing its ride's row (#344), it does nothing")
    func sheetStarting() async {
        let log = LockIsolated<[ScanCall]>([])
        let pendingRideId = UUID()
        let store = makeStore(into: log) {
            var state = Self.sheetOpen(on: nil)
            state.startSheet?.pendingRideId = pendingRideId
            return state
        }

        await store.send(.intent(.startRide(routeID: Self.route.id)))
        await store.receive(\.intentStartRouteResolved, Self.route.reference)
        await store.finish()

        #expect(store.state.startSheet?.pendingRideId == pendingRideId)
        #expect(store.state.startSheet?.route == nil)
        #expect(store.state.isDashboardPresented == false)
        #expect(log.value.isEmpty)
    }

    @Test("With the sheet already up, it sets the route, back on the sheet from S05.2, and takes no second scan")
    func sheetOpenTakesTheRoute() async {
        let log = LockIsolated<[ScanCall]>([])
        let store = makeStore(into: log) {
            var state = Self.sheetOpen(on: nil)
            state.startSheet?.path.append(.routePicker(RoutePickerFeature.State()))
            return state
        }

        await store.send(.intent(.startRide(routeID: Self.route.id)))
        await store.receive(\.intentStartRouteResolved, Self.route.reference)
        await store.receive(\.startSheet.presented.routeRequested, Self.route.reference)
        await store.finish()

        #expect(store.state.startSheet?.route == Self.route.reference)
        #expect(store.state.startSheet?.path.isEmpty == true)
        #expect(log.value.isEmpty)
    }

    @Test("With the sheet already up on a route, no route or an unknown one clears it to None",
          arguments: [nil, UUID()] as [UUID?])
    func sheetOpenClearsTheRoute(_ routeID: UUID?) async {
        let log = LockIsolated<[ScanCall]>([])
        let store = makeStore(into: log) { Self.sheetOpen(on: Self.route.reference) }

        await store.send(.intent(.startRide(routeID: routeID)))
        if routeID != nil {
            await store.receive(\.intentStartRouteResolved, nil)
        }
        await store.receive(\.startSheet.presented.routeRequested, nil)
        await store.finish()

        #expect(store.state.startSheet != nil)
        #expect(store.state.startSheet?.route == nil)
        #expect(log.value.isEmpty)
    }

    /// No button reaches the sheet then, but the intent can. A second sheet at S10's level never
    /// shows, and S10's Finish Ride is what sends the ride (#670): the app opens on what is up.
    @Test("Over S10, a pending S10, onboarding or the store reset's alert, it opens no sheet and takes no scan",
          arguments: ["rideSummary", "pendingRideSummary", "onboarding", "storeReset"])
    func blockedByWhatIsUp(_ presentation: String) async {
        let log = LockIsolated<[ScanCall]>([])
        let store = makeStore(into: log) {
            var state = AppFeature.State()
            switch presentation {
            case "rideSummary": state.rideSummary = RideSummaryFeature.State(rideId: UUID())
            case "pendingRideSummary": state.pendingRideSummary = RideSummaryFeature.State(rideId: UUID())
            case "storeReset": state.storeReset = .confirmReset(state.storeStatus)
            default: state.onboarding = OnboardingFeature.State(step: .welcome)
            }
            return state
        }

        await store.send(.intent(.startRide(routeID: nil)))
        await store.finish()

        #expect(store.state.startSheet == nil)
        #expect(log.value.isEmpty)
    }

    /// Onboarding goes up in the scene's `.task`, which the launch the intent caused can beat.
    @Test("Before onboarding is finished, it opens no sheet, even with onboarding not up yet")
    func onboardingNotCompleted() async {
        let log = LockIsolated<[ScanCall]>([])
        let store = makeStore(into: log, hasCompletedOnboarding: false)

        await store.send(.intent(.startRide(routeID: nil)))
        await store.finish()

        #expect(store.state.startSheet == nil)
        #expect(log.value.isEmpty)
    }

    // MARK: - The Start Ride control (#528)

    @Test("Control: with no sheet up, it opens the Start Sheet on a free ride, with its pairing scan")
    func controlOpensTheSheet() async {
        let log = LockIsolated<[ScanCall]>([])
        let store = makeStore(into: log)

        await store.send(.intent(.openStartSheet))
        await store.finish()

        #expect(store.state.startSheet?.route == nil)
        #expect(store.state.activeRide == nil)
        #expect(log.value == Self.begun)
    }

    /// Siri asked for no route and gets None (`sheetOpenClearsTheRoute`); a press asks for nothing.
    @Test("Control: with the sheet already up, it keeps the rider's route, and S05.2 if it is open")
    func controlKeepsTheRoute() async {
        let log = LockIsolated<[ScanCall]>([])
        let store = makeStore(into: log) {
            var state = Self.sheetOpen(on: Self.route.reference)
            state.startSheet?.path.append(.routePicker(RoutePickerFeature.State()))
            return state
        }

        await store.send(.intent(.openStartSheet))
        await store.finish()

        #expect(store.state.startSheet?.route == Self.route.reference)
        #expect(store.state.startSheet?.path.count == 1)
        #expect(log.value.isEmpty)
    }

    @Test("Control: with a ride in progress it opens the dashboard and no sheet",
          arguments: [RideRecordingState.active, .paused])
    func controlRideInProgress(_ recordingState: RideRecordingState) async {
        let log = LockIsolated<[ScanCall]>([])
        let store = makeStore(into: log) {
            AppFeature.State(activeRide: ActiveRideFeature.State(recordingState: recordingState))
        }

        await store.send(.intent(.openStartSheet))
        await store.finish()

        #expect(store.state.isDashboardPresented)
        #expect(store.state.startSheet == nil)
        #expect(log.value.isEmpty)
    }

    @Test("Control: before onboarding is finished, it opens no sheet")
    func controlOnboardingNotCompleted() async {
        let log = LockIsolated<[ScanCall]>([])
        let store = makeStore(into: log, hasCompletedOnboarding: false)

        await store.send(.intent(.openStartSheet))
        await store.finish()

        #expect(store.state.startSheet == nil)
        #expect(log.value.isEmpty)
    }
}
