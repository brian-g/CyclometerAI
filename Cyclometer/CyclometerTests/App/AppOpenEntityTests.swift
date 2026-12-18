import ComposableArchitecture
import Foundation
import Testing
@testable import Cyclometer

/// `IntentCommand.openRide` / `openRoute` (#529): what Spotlight runs when a result is tapped. S15 or
/// S20 opened in its tab's detail column (#747), replacing what that column showed, or pushed beneath
/// S15's Edit holding changes (#691). A dashboard that is up is minimized, unless the Finish alert, one of
/// its sheets or edit mode holds it (#696); it, S10, the Start Sheet and a tab's own sheets stay, with
/// the screen waiting beneath them.
@MainActor
@Suite("Open Ride and Open Route intents")
struct AppOpenEntityTests {
    private static let ride = RideListSummary(
        id: UUID(uuidString: "00000000-0000-0000-0000-000000000529")!,
        title: "Fargo Morning Loop",
        startedAt: Date(timeIntervalSince1970: 1_790_000_000),
        distanceMeters: 42_300,
        durationSeconds: 6_720
    )
    /// "Summit Climb".
    private static let route = RouteSummary.previewRoutes[1]

    private struct ReadFailed: Error {}

    private func makeStore(
        hasCompletedOnboarding: Bool = true,
        persistenceClient: PersistenceClient? = nil,
        initialState: () -> AppFeature.State = { AppFeature.State() }
    ) -> TestStoreOf<AppFeature> {
        let storage = FileStorage.inMemory
        let store = withDependencies {
            $0.defaultFileStorage = storage
        } operation: {
            // Seeded in the store's own storage, which this closure runs in.
            @Shared(.appPreferences) var preferences
            $preferences.withLock { $0.hasCompletedOnboarding = hasCompletedOnboarding }
            // Past the launch's resume check, which holds a command that arrives before it (#697).
            var state = initialState()
            state.hasCheckedForResumableRide = true
            return TestStore(initialState: state) {
                AppFeature()
            } withDependencies: {
                $0.persistenceClient = persistenceClient ?? .mock(rides: [Self.ride], routes: RouteSummary.previewRoutes)
            }
        }
        store.exhaustivity = .off(showSkippedAssertions: false)
        return store
    }

    /// A stack's screens by what they show. Their states hold `@Shared` preferences, which compare
    /// unequal to the store's when built out here.
    private enum Screen: Equatable {
        case ride(UUID), route(UUID)
    }

    /// The tab's screens past its list: the detail column's, then those pushed over it.
    private static func screens(_ tab: RidesFeature.State) -> [Screen] {
        (tab.detail.map { [.ride($0.summary.id)] } ?? []) + screens(tab.path)
    }

    private static func screens(_ tab: RoutesFeature.State) -> [Screen] {
        (tab.detail.map { [.route($0.summary.id)] } ?? []) + screens(tab.path)
    }

    private static func screens(_ path: StackState<RideRoutePath.State>) -> [Screen] {
        path.map {
            switch $0 {
            case .ride(let detail): .ride(detail.summary.id)
            case .route(let detail): .route(detail.summary.id)
            }
        }
    }

    @Test("A ride opens S15 on the Rides tab")
    func opensTheRide() async {
        let store = makeStore { var state = AppFeature.State(); state.selectedTab = .settings; return state }

        await store.send(.intent(.openRide(Self.ride.id)))
        await store.receive(\.intentOpenRideResolved, Self.ride)
        await store.receive(\.rides.open)

        #expect(store.state.selectedTab == .rides)
        #expect(Self.screens(store.state.rides) == [.ride(Self.ride.id)])
    }

    @Test("A route opens S20 on the Routes tab")
    func opensTheRoute() async {
        let store = makeStore()

        await store.send(.intent(.openRoute(Self.route.id)))
        await store.receive(\.intentOpenRouteResolved, Self.route)
        await store.receive(\.routes.open)

        #expect(store.state.selectedTab == .routes)
        #expect(Self.screens(store.state.routes) == [.route(Self.route.id)])
    }

    @Test("A ride or route that no longer exists opens nothing, and the app stays where it was")
    func unknownIdChangesNothing() async {
        let store = makeStore { var state = AppFeature.State(); state.selectedTab = .settings; return state }

        await store.send(.intent(.openRide(UUID())))
        await store.receive(\.intentOpenRideResolved, nil)
        await store.send(.intent(.openRoute(UUID())))
        await store.receive(\.intentOpenRouteResolved, nil)

        #expect(store.state.selectedTab == .settings)
        #expect(Self.screens(store.state.rides).isEmpty && Self.screens(store.state.routes).isEmpty)
    }

    @Test("A read that fails opens nothing")
    func failedReadChangesNothing() async {
        var client = PersistenceClient.mock()
        client.fetchRideSummary = { _ in throw ReadFailed() }
        client.fetchRouteSummary = { _ in throw ReadFailed() }
        let store = makeStore(persistenceClient: client)

        await store.send(.intent(.openRide(Self.ride.id)))
        await store.receive(\.intentOpenRideResolved, nil)
        await store.send(.intent(.openRoute(Self.route.id)))
        await store.receive(\.intentOpenRouteResolved, nil)

        #expect(Self.screens(store.state.rides).isEmpty && Self.screens(store.state.routes).isEmpty)
    }

    @Test("Mid-ride, the dashboard is minimized to the accessory and the ride keeps recording")
    func minimizesTheDashboard() async {
        let store = makeStore {
            AppFeature.State(activeRide: ActiveRideFeature.State(recordingState: .active), isDashboardPresented: true)
        }

        await store.send(.intent(.openRide(Self.ride.id)))
        await store.receive(\.intentOpenRideResolved, Self.ride)
        await store.receive(\.rides.open)

        #expect(store.state.isDashboardPresented == false)
        #expect(store.state.activeRide?.recordingState == .active)
        #expect(Self.screens(store.state.rides) == [.ride(Self.ride.id)])
    }

    /// What the rider's own swipe can't get past on the dashboard (#696).
    enum DashboardHold: CaseIterable, CustomTestStringConvertible {
        case finishAlert, sensorsSheet, addWidgetSheet, widgetDetail, editMode

        var testDescription: String { "\(self)" }

        func apply(to ride: inout ActiveRideFeature.State) {
            switch self {
            case .finishAlert: ride.finishAlert = AlertState { TextState("Finish Ride") }
            case .sensorsSheet: ride.isSensorsSheetPresented = true
            case .addWidgetSheet: ride.isEditingDashboard = true; ride.isAddWidgetPresented = true
            case .widgetDetail: ride.isWidgetDetailPresented = true
            case .editMode: ride.isEditingDashboard = true
            }
        }
    }

    @Test(
        "Over the Finish alert, a dashboard sheet or edit mode, the dashboard stays up and the screen waits beneath it",
        arguments: DashboardHold.allCases
    )
    func dashboardStaysUpOverWhatHoldsIt(_ hold: DashboardHold) async {
        let store = makeStore {
            var ride = ActiveRideFeature.State(recordingState: .paused)
            hold.apply(to: &ride)
            var state = AppFeature.State(activeRide: ride, isDashboardPresented: true)
            state.selectedTab = .settings
            return state
        }

        await store.send(.intent(.openRide(Self.ride.id)))
        await store.receive(\.intentOpenRideResolved, Self.ride)
        await store.receive(\.rides.open)

        #expect(store.state.isDashboardPresented)
        #expect(store.state.activeRide?.isMinimizable == false)
        #expect(store.state.selectedTab == .rides)
        #expect(Self.screens(store.state.rides) == [.ride(Self.ride.id)])
    }

    @Test("Over S10 the screen is pushed beneath it, and S10 stays")
    func pushesBeneathRideSummary() async {
        let store = makeStore {
            var state = AppFeature.State()
            state.rideSummary = RideSummaryFeature.State(rideId: UUID())
            return state
        }

        await store.send(.intent(.openRoute(Self.route.id)))
        await store.receive(\.intentOpenRouteResolved, Self.route)
        await store.receive(\.routes.open)

        #expect(store.state.rideSummary != nil)
        #expect(Self.screens(store.state.routes) == [.route(Self.route.id)])
    }

    @Test("Over the Start Sheet the screen is pushed beneath it, and the sheet keeps its route")
    func pushesBeneathStartSheet() async {
        let store = makeStore {
            var state = AppFeature.State()
            state.startSheet = StartSheetFeature.State(route: Self.route.reference)
            return state
        }

        await store.send(.intent(.openRide(Self.ride.id)))
        await store.receive(\.intentOpenRideResolved, Self.ride)
        await store.receive(\.rides.open)

        #expect(store.state.startSheet?.route == Self.route.reference)
        #expect(Self.screens(store.state.rides) == [.ride(Self.ride.id)])
    }

    @Test("Replaces what the tab shows, and the route it already shows comes back to the top")
    func replacesWhatTheTabShows() async {
        let other = RouteSummary.previewRoutes[0]
        let store = makeStore {
            var state = AppFeature.State()
            state.routes.detail = RouteDetailFeature.State(summary: other)
            return state
        }

        await store.send(.intent(.openRoute(Self.route.id)))
        await store.receive(\.intentOpenRouteResolved, Self.route)
        await store.receive(\.routes.open)
        #expect(Self.screens(store.state.routes) == [.route(Self.route.id)])

        // S15 from S20's Previous Rides, then Open Route for the same S20 again.
        await store.send(.routes(.path(.push(id: 0, state: .ride(RideDetailFeature.State(summary: Self.ride))))))
        await store.send(.intent(.openRoute(Self.route.id)))
        await store.receive(\.intentOpenRouteResolved, Self.route)
        await store.receive(\.routes.open)
        #expect(Self.screens(store.state.routes) == [.route(Self.route.id)])
    }

    /// Open Ride replaces the S15 the tab shows (#747) through the tab's own reducer, so its `.ifLet`
    /// cancels the old screen's reads there and then: one answering late can't land on the ride opened.
    @Test("Open Ride takes the replaced S15's reads with it")
    func replacedScreensReadsAreCancelled() async {
        let shown = RideListSummary(id: UUID(), title: "Summit Climb", startedAt: Self.ride.startedAt,
                                    distanceMeters: 21_000, durationSeconds: 3_600)
        let (gate, release) = AsyncStream<Void>.makeStream()
        var client = PersistenceClient.mock(rides: [Self.ride, shown])
        client.fetchRideStats = { _ in
            // Held until released, or until the read is cancelled.
            for await _ in gate { break }
            return RideStats(averageSpeedMPS: 9, maxSpeedMPS: 14)
        }
        let store = makeStore(persistenceClient: client) {
            var state = AppFeature.State()
            state.rides.detail = RideDetailFeature.State(summary: shown)
            return state
        }
        store.dependencies.date = .constant(Date(timeIntervalSince1970: 1_800_000_000))

        await store.send(.rides(.detail(.presented(.task))))
        // The shown ride's other reads land while it's still shown.
        await allowStrayCallsToLand()
        await store.send(.intent(.openRide(Self.ride.id)))
        await store.receive(\.intentOpenRideResolved, Self.ride)
        await store.receive(\.rides.open)
        release.yield()
        release.finish()
        // Real time for a late answer to land, if it wasn't cancelled, and then applied: a TestStore's
        // state shows a received action only once it's received or skipped.
        await allowStrayCallsToLand()
        await store.finish()
        await store.skipReceivedActions(strict: false)

        #expect(store.state.rides.detail?.summary.id == Self.ride.id)
        #expect(store.state.rides.detail?.stats == nil, "The replaced ride's stats landed on the one opened")
    }

    /// Replacing S15 would drop what the rider typed in its Edit sheet unasked (#691).
    @Test("Over S15's Edit holding changes, the ride is pushed beneath the sheet, which keeps them")
    func pushesBeneathAnUnfinishedEdit() async {
        let edited = RideListSummary(id: UUID(), title: "Summit Climb", startedAt: Self.ride.startedAt,
                                     distanceMeters: 21_000, durationSeconds: 3_600)
        let store = makeStore {
            var edit = RideEditFeature.State(title: edited.title, notes: "")
            edit.notes = "Headwind out"
            var detail = RideDetailFeature.State(summary: edited)
            detail.destination = .edit(edit)
            var state = AppFeature.State()
            state.rides.detail = detail
            return state
        }

        await store.send(.intent(.openRide(Self.ride.id)))
        await store.receive(\.intentOpenRideResolved, Self.ride)
        await store.receive(\.rides.open)
        #expect(Self.screens(store.state.rides) == [.ride(edited.id), .ride(Self.ride.id)])
        #expect(store.state.rides.hasUnfinishedPresentation)

        // Again for the ride now on top: not a second copy.
        await store.send(.intent(.openRide(Self.ride.id)))
        await store.receive(\.intentOpenRideResolved, Self.ride)
        await store.receive(\.rides.open)
        #expect(Self.screens(store.state.rides) == [.ride(edited.id), .ride(Self.ride.id)])
    }

    @Test("Before onboarding is finished, nothing opens")
    func nothingBeforeOnboarding() async {
        let store = makeStore(hasCompletedOnboarding: false)

        await store.send(.intent(.openRide(Self.ride.id)))
        await store.send(.intent(.openRoute(Self.route.id)))
        await store.finish()

        #expect(Self.screens(store.state.rides).isEmpty && Self.screens(store.state.routes).isEmpty)
    }
}
