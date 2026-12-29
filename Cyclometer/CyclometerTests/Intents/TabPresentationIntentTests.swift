import ComposableArchitecture
import Foundation
import Testing
@testable import Cyclometer

/// Start Ride and End Ride from an intent, and auto-end (#711), over a tab's own sheet, alert or
/// picker (#691). The Start Sheet and the dashboard's cover present from the root, which can't show
/// over one. Each closes it in the same action, or, over one holding the rider's unfinished work,
/// does nothing at all (auto-end waits). Either way nothing is left set with nothing on screen.
@MainActor
@Suite("Intents over a tab's presentation")
struct TabPresentationIntentTests {
    typealias ScanCall = StartSheetPresentationTests.ScanCall

    private static let begun: [ScanCall] = [.begin(.speedCadence), .begin(.radar), .begin(.heartRate)]
    private static let ended: [ScanCall] = [.end(.speedCadence), .end(.radar), .end(.heartRate)]
    /// "Summit Climb".
    nonisolated private static let route = RouteSummary.previewRoutes[1]
    nonisolated private static let ride = RideListSummary(
        id: UUID(uuidString: "00000000-0000-0000-0000-000000000691")!,
        title: "River Loop",
        startedAt: Date(timeIntervalSince1970: 1_790_000_000),
        distanceMeters: 42_300,
        durationSeconds: 6_720
    )

    /// Each presentation the tabs can have up that an intent closes.
    enum Closable: String, CaseIterable, CustomTestStringConvertible {
        case routeMapSheet, routeAlert, routeAlertInDetail, rideMapSheetOnRoutes, rideMapSheet, ridePasses,
             rideEditUnchanged,
             rideSegments, importer, filterSheet, routesAlert, stravaFilterSheet, stravaAlert, accountAlert,
             debugPaywall, ridePaywall, routeWeatherPaywall, ridesPaywall, routesPaywall, accountPaywall,
             sensorsPaywall

        var testDescription: String { rawValue }

        /// S20's alert takes S20 with it, as its only button, OK, does: from the stack, or out of
        /// the detail column (#747).
        var screensItCloses: Int { self == .routeAlert || self == .routeAlertInDetail ? 1 : 0 }

        func open(in state: inout AppFeature.State) {
            let route = TabPresentationIntentTests.route
            let ride = TabPresentationIntentTests.ride
            var routeDetail = RouteDetailFeature.State(summary: route)
            var rideDetail = RideDetailFeature.State(summary: ride)
            let mapSheet = RideMapSheetFeature.State(
                segments: [], passes: [], unitSystem: .metric, hasRadar: false,
                heartRateZones: rideDetail.heartRateZoneBounds, cadenceZones: rideDetail.preferences.cadenceZones
            )
            switch self {
            case .routeMapSheet:
                // S20's map sheet, the case #691 was found with.
                routeDetail.mapSheet = RouteMapSheetFeature.State(summary: route, coordinates: [], wind: [])
                state.routes.detail = routeDetail
            case .routeAlert:
                // S20 pushed from S15's Route row.
                routeDetail.alert = Self.alert()
                state.rides.detail = rideDetail
                state.rides.path.append(.route(routeDetail))
            case .routeAlertInDetail:
                routeDetail.alert = Self.alert()
                state.routes.detail = routeDetail
            case .rideMapSheetOnRoutes:
                rideDetail.destination = .mapSheet(mapSheet)
                state.routes.detail = routeDetail
                state.routes.path.append(.ride(rideDetail))
            case .rideMapSheet:
                rideDetail.destination = .mapSheet(mapSheet)
                state.rides.detail = rideDetail
            case .ridePasses:
                rideDetail.destination = .passes(RidePassesFeature.State(passes: [], unitSystem: .metric))
                state.rides.detail = rideDetail
            case .rideEditUnchanged:
                rideDetail.destination = .edit(RideEditFeature.State(title: "River Loop", notes: ""))
                state.rides.detail = rideDetail
            case .rideSegments:
                rideDetail.segments.isSheetPresented = true
                state.rides.detail = rideDetail
            case .importer:
                state.routes.isImporterPresented = true
            case .filterSheet:
                state.routes.isFilterSheetPresented = true
            case .routesAlert:
                state.routes.alert = Self.alert()
            case .stravaFilterSheet:
                state.routes.strava.isFilterSheetPresented = true
            case .stravaAlert:
                state.routes.strava.alert = Self.alert()
            case .accountAlert:
                var account = AccountsFeature.State()
                account.alert = Self.alert()
                state.settings.path.append(.stravaAccount(account))
            case .debugPaywall:
                // Settings → Debug → Show Paywall (#788).
                state.settings.debugPaywall = PaywallFeature.State(feature: .radar)
            // While Free (#667): S15's capsules, S14's swipe, a shared Strava route, S12.1's Connect.
            case .ridePaywall:
                rideDetail.destination = .paywall(PaywallFeature.State(feature: .appleHealth))
                rideDetail.syncAwaitingUnlock = .appleHealth
                state.rides.detail = rideDetail
            case .routeWeatherPaywall:
                // S20's locked Weather row (#792).
                routeDetail.paywall = PaywallFeature.State(feature: .weather)
                state.routes.detail = routeDetail
            case .ridesPaywall:
                state.rides.paywall = PaywallFeature.State(feature: .services)
                state.rides.syncAwaitingUnlock = UUID(7)
            case .routesPaywall:
                state.routes.paywall = PaywallFeature.State(feature: .services)
                state.routes.sharedStravaRouteIDAwaitingUnlock = "1"
            case .accountPaywall:
                var account = AccountsFeature.State()
                account.paywall = PaywallFeature.State(feature: .services)
                account.tapAwaitingUnlock = .connect
                state.settings.path.append(.stravaAccount(account))
            case .sensorsPaywall:
                state.settings.deviceManagement.paywall = PaywallFeature.State(feature: .radar)
                state.settings.deviceManagement.radarAwaitingUnlock = UUID(7)
            }
        }

        private static func alert<Action>() -> AlertState<Action> {
            AlertState { TextState("Something") }
        }

        func isOpen(in state: AppFeature.State) -> Bool {
            let screens = Array(state.rides.path) + Array(state.routes.path)
            let rideDetails = [state.rides.detail].compactMap { $0 } + screens.compactMap(\.ride)
            let routeDetails = [state.routes.detail].compactMap { $0 } + screens.compactMap(\.route)
            switch self {
            case .routeMapSheet: return routeDetails.contains { $0.mapSheet != nil }
            case .routeAlert, .routeAlertInDetail: return routeDetails.contains { $0.alert != nil }
            case .rideMapSheetOnRoutes, .rideMapSheet, .ridePasses, .rideEditUnchanged:
                return rideDetails.contains { $0.destination != nil }
            case .ridePaywall:
                return rideDetails.contains { $0.destination != nil || $0.syncAwaitingUnlock != nil }
            case .rideSegments: return rideDetails.contains { $0.segments.isSheetPresented }
            case .importer: return state.routes.isImporterPresented
            case .filterSheet: return state.routes.isFilterSheetPresented
            case .routesAlert: return state.routes.alert != nil
            case .stravaFilterSheet: return state.routes.strava.isFilterSheetPresented
            case .stravaAlert: return state.routes.strava.alert != nil
            case .accountAlert:
                return state.settings.path.contains { $0.stravaAccount?.alert != nil }
            case .debugPaywall: return state.settings.debugPaywall != nil
            case .routeWeatherPaywall: return routeDetails.contains { $0.paywall != nil }
            case .ridesPaywall: return state.rides.paywall != nil || state.rides.syncAwaitingUnlock != nil
            case .routesPaywall:
                return state.routes.paywall != nil || state.routes.sharedStravaRouteIDAwaitingUnlock != nil
            case .accountPaywall:
                return state.settings.path.contains {
                    $0.stravaAccount?.paywall != nil || $0.stravaAccount?.tapAwaitingUnlock != nil
                }
            case .sensorsPaywall:
                return state.settings.deviceManagement.paywall != nil
                    || state.settings.deviceManagement.radarAwaitingUnlock != nil
            }
        }
    }

    /// What an intent waits on rather than close.
    enum Unfinished: String, CaseIterable, CustomTestStringConvertible {
        /// Closing it would drop what the rider typed.
        case rideEditWithChanges
        /// Only its own `.dismiss` releases a sensor part-way through pairing.
        case sensorRoleDialog, sensorCollisionAlert

        var testDescription: String { rawValue }

        func open(in state: inout AppFeature.State) {
            switch self {
            case .rideEditWithChanges:
                var rideDetail = RideDetailFeature.State(summary: TabPresentationIntentTests.ride)
                var edit = RideEditFeature.State(title: "River Loop", notes: "")
                edit.notes = "Headwind out"
                rideDetail.destination = .edit(edit)
                state.rides.detail = rideDetail
            case .sensorRoleDialog:
                state.settings.deviceManagement.roleDialog = ConfirmationDialogState { TextState("Use As") }
            case .sensorCollisionAlert:
                state.settings.deviceManagement.collisionAlert = AlertState { TextState("Replace?") }
            }
        }

        func isOpen(in state: AppFeature.State) -> Bool {
            switch self {
            case .rideEditWithChanges:
                return state.rides.detail?.destination != nil
            case .sensorRoleDialog: return state.settings.deviceManagement.roleDialog != nil
            case .sensorCollisionAlert: return state.settings.deviceManagement.collisionAlert != nil
            }
        }
    }

    // MARK: - Start Ride

    private func makeStore(
        into log: LockIsolated<[ScanCall]>,
        initialState: () -> AppFeature.State
    ) -> TestStoreOf<AppFeature> {
        let store = StartSheetPresentationTests.makeStore(into: log) {
            @Shared(.appPreferences) var preferences
            $preferences.withLock { $0.hasCompletedOnboarding = true }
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

    /// Siri's Start Ride, the Start Ride control and the Home Screen quick action (`openStartSheet`).
    nonisolated static let startCommands: [IntentCommand] = [.startRide(routeID: nil), .openStartSheet]

    @Test("Start Ride closes the tab's presentation and opens the sheet, with one scan",
          arguments: Closable.allCases, startCommands)
    func startClosesTheTabsPresentation(_ presentation: Closable, _ command: IntentCommand) async {
        let log = LockIsolated<[ScanCall]>([])
        let store = makeStore(into: log) {
            var state = AppFeature.State()
            presentation.open(in: &state)
            return state
        }
        #expect(presentation.isOpen(in: store.state))
        let pushed = Self.pushedScreens(store.state)

        await store.send(.intent(command))
        await store.finish()

        #expect(store.state.startSheet != nil)
        #expect(!presentation.isOpen(in: store.state))
        // The screens stay pushed: only what they presented closes, bar S20 under its alert.
        #expect(Self.pushedScreens(store.state) == pushed - presentation.screensItCloses)
        #expect(log.value == Self.begun)
    }

    @Test("Afterwards the sheet closes as ever, and the toolbar's Start Ride opens it again")
    func toolbarWorksAfterwards() async {
        let log = LockIsolated<[ScanCall]>([])
        let store = makeStore(into: log) {
            var state = AppFeature.State()
            Closable.routeMapSheet.open(in: &state)
            return state
        }

        await store.send(.intent(.openStartSheet))
        await store.send(.startSheet(.dismiss))
        await store.finish()
        #expect(store.state.startSheet == nil)

        await store.send(.startRideButtonTapped)
        await store.finish()

        #expect(store.state.startSheet != nil)
        #expect(log.value == Self.begun + Self.ended + Self.begun)
    }

    @Test("Over the rider's unfinished work, Start Ride opens nothing, takes no scan and leaves it up",
          arguments: Unfinished.allCases, startCommands)
    func startWaitsOnUnfinishedWork(_ presentation: Unfinished, _ command: IntentCommand) async {
        let log = LockIsolated<[ScanCall]>([])
        let store = makeStore(into: log) {
            var state = AppFeature.State()
            presentation.open(in: &state)
            return state
        }

        await store.send(.intent(command))
        await store.finish()

        #expect(store.state.startSheet == nil)
        #expect(presentation.isOpen(in: store.state))
        #expect(log.value.isEmpty)

        // Nothing was held, so the next Start Ride, once the work is done, opens the sheet.
        await store.send(presentation.closeAction(in: store.state))
        await store.send(.intent(command))
        await store.finish()
        #expect(store.state.startSheet != nil)
        #expect(log.value == Self.begun)
    }

    /// Screens past each tab's list: the Rides and Routes detail columns', and every stack's.
    private static func pushedScreens(_ state: AppFeature.State) -> Int {
        (state.rides.detail == nil ? 0 : 1) + (state.routes.detail == nil ? 0 : 1)
            + state.rides.path.count + state.routes.path.count + state.settings.path.count
    }

    // MARK: - Opening the dashboard

    private func makeRideStore(
        _ recordingState: RideRecordingState,
        isDashboardPresented: Bool = false,
        dashboard: (inout ActiveRideFeature.State) -> Void = { _ in },
        tabs: (inout AppFeature.State) -> Void = { _ in }
    ) -> TestStoreOf<AppFeature> {
        let storage = FileStorage.inMemory
        let store = withDependencies {
            $0.defaultFileStorage = storage
        } operation: {
            var ride = ActiveRideFeature.State(recordingState: recordingState)
            dashboard(&ride)
            // Minimized to the accessory by default, the dashboard a tab's sheet can be up over.
            var state = AppFeature.State(activeRide: ride, isDashboardPresented: isDashboardPresented)
            state.hasCheckedForResumableRide = true
            tabs(&state)
            return TestStore(initialState: state) {
                AppFeature()
            } withDependencies: {
                $0.continuousClock = TestClock()
                $0.date = .constant(Date(timeIntervalSince1970: 1_000_000))
                $0.uuid = .incrementing
                $0.bleHRClient = .testValue
                $0.variaRadarClient = .testValue
                $0.locationClient = .testValue
                $0.hapticsClient = .testValue
                $0.persistenceClient = .mock(
                    routes: RouteSummary.previewRoutes, routeDetails: RouteDetail.previewRouteDetails
                )
                $0.defaultFileStorage = storage
            }
        }
        store.exhaustivity = .off(showSkippedAssertions: false)
        return store
    }

    @Test("End Ride closes the tab's presentation and opens the dashboard on its Finish alert",
          arguments: Closable.allCases)
    func endClosesTheTabsPresentation(_ presentation: Closable) async {
        let store = makeRideStore(.active, tabs: presentation.open(in:))

        await store.send(.intent(.endRide))
        await store.receive(\.activeRide.endRequested)

        #expect(store.state.isDashboardPresented)
        #expect(!presentation.isOpen(in: store.state))
        #expect(store.state.activeRide?.recordingState == .paused)
        #expect(store.state.activeRide?.finishAlert != nil)
        await store.skipInFlightEffects(strict: false)
    }

    @Test("Over the rider's unfinished work, End Ride leaves the ride recording and the dashboard down",
          arguments: Unfinished.allCases)
    func endWaitsOnUnfinishedWork(_ presentation: Unfinished) async {
        let store = makeRideStore(.active, tabs: presentation.open(in:))

        await store.send(.intent(.endRide))
        await store.finish()

        #expect(!store.state.isDashboardPresented)
        #expect(presentation.isOpen(in: store.state))
        #expect(store.state.activeRide?.recordingState == .active)
        #expect(store.state.activeRide?.finishAlert == nil)
    }

    /// The dashboard's own sheets.
    enum DashboardSheet: String, CaseIterable, CustomTestStringConvertible {
        case addWidget, sensors, widgetDetail, paywall

        var testDescription: String { rawValue }

        func open(in ride: inout ActiveRideFeature.State) {
            switch self {
            case .addWidget:
                ride.isEditingDashboard = true
                ride.isAddWidgetPresented = true
            case .sensors: ride.isSensorsSheetPresented = true
            case .widgetDetail: ride.isWidgetDetailPresented = true
            case .paywall: ride.paywall = PaywallFeature.State(feature: .extraDashboardPages)
            }
        }
    }

    /// The rider can't reach Finish from one of them either.
    @Test("With one of the dashboard's own sheets up, End Ride does nothing",
          arguments: DashboardSheet.allCases)
    func endIgnoredOverADashboardSheet(_ sheet: DashboardSheet) async {
        let store = makeRideStore(.active, isDashboardPresented: true, dashboard: sheet.open(in:))

        await store.send(.intent(.endRide))
        await store.finish()

        #expect(store.state.activeRide?.recordingState == .active)
        #expect(store.state.activeRide?.finishAlert == nil)
        #expect(store.state.activeRide?.isShowingSheet == true)
    }

    /// A sheet that went with the cover can leave its flag behind (a Spotlight result minimized the
    /// dashboard over one before #696).
    @Test("With the dashboard minimized, a sheet flag it kept doesn't stop End Ride",
          arguments: DashboardSheet.allCases)
    func endOpensAMinimizedDashboardWhateverItsSheetFlags(_ sheet: DashboardSheet) async {
        let store = makeRideStore(.active, dashboard: sheet.open(in:))

        await store.send(.intent(.endRide))
        await store.receive(\.activeRide.endRequested)

        #expect(store.state.isDashboardPresented)
        #expect(store.state.activeRide?.recordingState == .paused)
        #expect(store.state.activeRide?.finishAlert != nil)
        await store.skipInFlightEffects(strict: false)
    }

    @Test("With the dashboard already up, the rider's unfinished work beneath it doesn't stop End Ride",
          arguments: Unfinished.allCases)
    func endOnAnOpenDashboardOverUnfinishedWork(_ presentation: Unfinished) async {
        let store = makeRideStore(.active, isDashboardPresented: true, tabs: presentation.open(in:))

        await store.send(.intent(.endRide))
        await store.receive(\.activeRide.endRequested)

        #expect(presentation.isOpen(in: store.state))
        #expect(store.state.activeRide?.finishAlert != nil)
        await store.skipInFlightEffects(strict: false)
    }

    @Test("A widget's detail sheet reports itself, so End Ride works again once it closes")
    func widgetDetailReports() async {
        let store = makeRideStore(.active, isDashboardPresented: true)

        await store.send(.activeRide(.widgetDetailPresentationChanged(true)))
        #expect(store.state.activeRide?.isShowingSheet == true)
        await store.send(.activeRide(.widgetDetailPresentationChanged(false)))
        #expect(store.state.activeRide?.isShowingSheet == false)

        await store.send(.intent(.endRide))
        await store.receive(\.activeRide.endRequested)
        #expect(store.state.activeRide?.finishAlert != nil)
        await store.skipInFlightEffects(strict: false)
    }

    // MARK: - Auto-end (#711)

    /// Auto-end raises the Finish alert with no rider at the screen. With the dashboard minimized
    /// the alert would be set with nothing on screen, and the ride paused behind it.
    @Test("Auto-end with the dashboard minimized closes the tab's presentation and opens it on the Finish alert",
          arguments: Closable.allCases)
    func autoEndOpensAMinimizedDashboard(_ presentation: Closable) async {
        let store = makeRideStore(.active, tabs: presentation.open(in:))

        await store.send(.activeRide(.autoEndTriggered))
        await store.receive(\.activeRide.finishTapped)

        #expect(store.state.isDashboardPresented)
        #expect(!presentation.isOpen(in: store.state))
        #expect(store.state.activeRide?.recordingState == .paused)
        #expect(store.state.activeRide?.finishAlert != nil)
        await store.skipInFlightEffects(strict: false)
    }

    /// The dashboard can't open over the rider's unfinished work, so auto-end waits, as it does over
    /// a widget's detail sheet (#700). Minimized from on top of it, the way a rider gets there.
    @Test("Over the rider's unfinished work, auto-end waits, and goes ahead once it's closed",
          arguments: Unfinished.allCases)
    func autoEndWaitsOnUnfinishedWork(_ presentation: Unfinished) async {
        let store = makeRideStore(.active, isDashboardPresented: true, tabs: presentation.open(in:))
        await store.send(.dashboardDismissed)
        #expect(store.state.activeRide?.isFinishAlertBlocked == true)

        await store.send(.activeRide(.autoEndTriggered))
        await store.finish()
        #expect(!store.state.isDashboardPresented)
        #expect(presentation.isOpen(in: store.state))
        #expect(store.state.activeRide?.recordingState == .active)
        #expect(store.state.activeRide?.finishAlert == nil)

        await store.send(presentation.closeAction(in: store.state))
        #expect(store.state.activeRide?.isFinishAlertBlocked == false)
        await store.send(.activeRide(.autoEndTriggered))
        await store.receive(\.activeRide.finishTapped)
        #expect(store.state.isDashboardPresented)
        #expect(store.state.activeRide?.recordingState == .paused)
        #expect(store.state.activeRide?.finishAlert != nil)
        await store.skipInFlightEffects(strict: false)
    }

    /// Every paywall a tab can have up.
    enum TabPaywall: String, CaseIterable, CustomTestStringConvertible {
        case ridesList, rideInDetail, rideOnRidesStack, rideOnRoutesStack, routesList, account, sensors, debug,
             routeInDetail, routeOnRidesStack, routeOnRoutesStack

        var testDescription: String { rawValue }

        func open(_ paywall: PaywallFeature.State, in state: inout AppFeature.State) {
            var ride = RideDetailFeature.State(summary: TabPresentationIntentTests.ride)
            ride.destination = .paywall(paywall)
            var route = RouteDetailFeature.State(summary: TabPresentationIntentTests.route)
            route.paywall = paywall
            switch self {
            case .ridesList: state.rides.paywall = paywall
            case .rideInDetail: state.rides.detail = ride
            case .rideOnRidesStack: state.rides.path.append(.ride(ride))
            case .rideOnRoutesStack: state.routes.path.append(.ride(ride))
            case .routesList: state.routes.paywall = paywall
            case .account:
                var account = AccountsFeature.State()
                account.paywall = paywall
                state.settings.path.append(.stravaAccount(account))
            case .sensors: state.settings.deviceManagement.paywall = paywall
            case .debug: state.settings.debugPaywall = paywall
            case .routeInDetail: state.routes.detail = route
            case .routeOnRidesStack: state.rides.path.append(.route(route))
            case .routeOnRoutesStack: state.routes.path.append(.route(route))
            }
        }

        func action(_ action: PaywallFeature.Action, in state: AppFeature.State) -> AppFeature.Action {
            switch self {
            case .ridesList: .rides(.paywall(.presented(action)))
            case .rideInDetail: .rides(.detail(.presented(.destination(.presented(.paywall(action))))))
            case .rideOnRidesStack:
                .rides(.path(.element(id: state.rides.path.ids.first!, action: .ride(.destination(.presented(.paywall(action)))))))
            case .rideOnRoutesStack:
                .routes(.path(.element(id: state.routes.path.ids.first!, action: .ride(.destination(.presented(.paywall(action)))))))
            case .routesList: .routes(.paywall(.presented(action)))
            case .account:
                .settings(.path(.element(id: state.settings.path.ids.first!, action: .stravaAccount(.paywall(.presented(action))))))
            case .sensors: .settings(.deviceManagement(.paywall(.presented(action))))
            case .debug: .settings(.debugPaywall(.presented(action)))
            case .routeInDetail: .routes(.detail(.presented(.paywall(.presented(action)))))
            case .routeOnRidesStack:
                .rides(.path(.element(id: state.rides.path.ids.first!, action: .route(.paywall(.presented(action))))))
            case .routeOnRoutesStack:
                .routes(.path(.element(id: state.routes.path.ids.first!, action: .route(.paywall(.presented(action))))))
            }
        }
    }

    /// Auto-end tries again every second, so letting go as the purchase finishes would close its
    /// alert before the rider could read it.
    @Test("Auto-end waits for a tab's purchase and its alert, then closes the paywall",
          arguments: TabPaywall.allCases)
    func autoEndWaitsForATabsPurchase(_ tab: TabPaywall) async {
        var paywall = PaywallFeature.State(feature: .services)
        paywall.inFlight = .purchase
        let store = makeRideStore(.active, tabs: { tab.open(paywall, in: &$0) })
        // Any action brings the hold into step.
        await store.send(.activeRide(.widgetDetailPresentationChanged(false)))

        await store.send(.activeRide(.autoEndTriggered))
        #expect(store.state.activeRide?.recordingState == .active)
        #expect(store.state.hasBusyTabPaywall)

        await store.send(tab.action(.purchaseFailed, in: store.state))
        await store.send(.activeRide(.autoEndTriggered))
        #expect(store.state.activeRide?.recordingState == .active)
        #expect(!store.state.isDashboardPresented)

        await store.send(tab.action(.alert(.dismiss), in: store.state))
        await store.send(.activeRide(.autoEndTriggered))
        await store.receive(\.activeRide.finishTapped)
        #expect(store.state.isDashboardPresented)
        #expect(!store.state.hasTabPresentation)
        #expect(store.state.activeRide?.finishAlert != nil)
        await store.skipInFlightEffects(strict: false)
    }

    /// Every tab tap an unlock finishes, its paywall just closed (#814).
    enum TabTap: String, CaseIterable, CustomTestStringConvertible {
        case syncSwipe, capsuleInDetail, capsuleOnRidesStack, capsuleOnRoutesStack, connect, signIn, pairRadar

        var testDescription: String { rawValue }

        func open(in state: inout AppFeature.State) {
            var ride = RideDetailFeature.State(summary: TabPresentationIntentTests.ride)
            ride.syncAwaitingUnlock = .service(.strava)
            var account = AccountsFeature.State()
            switch self {
            case .syncSwipe: state.rides.syncAwaitingUnlock = TabPresentationIntentTests.ride.id
            case .capsuleInDetail: state.rides.detail = ride
            case .capsuleOnRidesStack: state.rides.path.append(.ride(ride))
            case .capsuleOnRoutesStack: state.routes.path.append(.ride(ride))
            case .connect:
                account.tapAwaitingUnlock = .connect
                state.settings.path.append(.stravaAccount(account))
            case .signIn:
                account.isConnecting = true
                state.settings.path.append(.stravaAccount(account))
            case .pairRadar: state.settings.deviceManagement.radarAwaitingUnlock = UUID(7)
            }
        }

        /// The answer that ends the wait: no unlock, or a sign-in the rider cancelled.
        func end(in state: AppFeature.State) -> AppFeature.Action {
            switch self {
            case .syncSwipe: .rides(.accessResolved(hasFullAccess: false))
            case .capsuleInDetail: .rides(.detail(.presented(.accessResolved(hasFullAccess: false))))
            case .capsuleOnRidesStack:
                .rides(.path(.element(id: state.rides.path.ids.first!, action: .ride(.accessResolved(hasFullAccess: false)))))
            case .capsuleOnRoutesStack:
                .routes(.path(.element(id: state.routes.path.ids.first!, action: .ride(.accessResolved(hasFullAccess: false)))))
            case .connect:
                .settings(.path(.element(id: state.settings.path.ids.first!, action: .stravaAccount(.accessResolved(hasFullAccess: false)))))
            case .signIn:
                .settings(.path(.element(id: state.settings.path.ids.first!, action: .stravaAccount(.connectFinished(.cancelled)))))
            case .pairRadar: .settings(.deviceManagement(.radarAccessResolved(hasFullAccess: false)))
            }
        }
    }

    /// Opening the dashboard would drop the tap the rider has just paid for, or open under the sign-in.
    @Test("Auto-end waits for the tab tap an unlock is finishing", arguments: TabTap.allCases)
    func autoEndWaitsForATabsTap(_ tap: TabTap) async {
        let store = makeRideStore(.active, tabs: tap.open(in:))
        // Any action brings the hold into step.
        await store.send(.activeRide(.widgetDetailPresentationChanged(false)))

        await store.send(.activeRide(.autoEndTriggered))
        #expect(store.state.activeRide?.recordingState == .active)
        #expect(!store.state.isDashboardPresented)
        #expect(store.state.hasBusyTabPaywall)

        await store.send(tap.end(in: store.state))
        await store.send(.activeRide(.autoEndTriggered))
        await store.receive(\.activeRide.finishTapped)
        #expect(store.state.isDashboardPresented)
        #expect(store.state.activeRide?.finishAlert != nil)
        await store.skipInFlightEffects(strict: false)
    }

    @Test("A restore is busy; a purchase waiting on approval isn't, as it can take days")
    func busyPaywall() {
        var paywall = PaywallFeature.State(feature: .services)
        #expect(!paywall.isBusy)
        paywall.inFlight = .restore
        #expect(paywall.isBusy)
        paywall.inFlight = nil
        paywall.isAwaitingApproval = true
        #expect(!paywall.isBusy)
    }

    @Test("Start Ride with a ride in progress closes the tab's presentation and opens the dashboard",
          arguments: startCommands)
    func startWithARideOpensTheDashboard(_ command: IntentCommand) async {
        let store = makeRideStore(.active, tabs: Closable.routeMapSheet.open(in:))

        await store.send(.intent(command))
        await store.finish()

        #expect(store.state.isDashboardPresented)
        #expect(!Closable.routeMapSheet.isOpen(in: store.state))
        #expect(store.state.startSheet == nil)
    }

    @Test("Start Ride with a ride in progress, over the rider's unfinished work, leaves the dashboard down")
    func startWithARideWaitsOnUnfinishedWork() async {
        let store = makeRideStore(.active, tabs: Unfinished.rideEditWithChanges.open(in:))

        await store.send(.intent(.openStartSheet))
        await store.finish()

        #expect(!store.state.isDashboardPresented)
        #expect(Unfinished.rideEditWithChanges.isOpen(in: store.state))
    }
}

private extension TabPresentationIntentTests.Unfinished {
    /// The rider finishing with it: the Edit sheet's Discard, or cancelling the sensor prompt.
    func closeAction(in state: AppFeature.State) -> AppFeature.Action {
        switch self {
        case .rideEditWithChanges:
            .rides(.detail(.presented(.destination(.dismiss))))
        case .sensorRoleDialog: .settings(.deviceManagement(.roleDialog(.dismiss)))
        case .sensorCollisionAlert: .settings(.deviceManagement(.collisionAlert(.dismiss)))
        }
    }
}
