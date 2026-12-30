import SwiftUI
import ComposableArchitecture

struct AppView: View {
    @Bindable var store: StoreOf<AppFeature>
    @Environment(\.scenePhase) private var scenePhase
    /// Regular on a wide display, such as an open iPhone Duo (#747).
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    /// The dashboard zooms out of the ride accessory and collapses back into it (#333).
    @Namespace private var dashboardZoom

    /// The accessory strip shows only while a ride is active or paused (S05.3).
    private var hasVisibleRide: Bool {
        switch store.activeRide?.recordingState {
        case .active, .paused: return true
        default: return false
        }
    }

    /// The dashboard's store while it's presented. `item:` rather than `isPresented:`
    /// so SwiftUI keeps the last store through the collapse: Finish nils `activeRide`
    /// in the same action that dismisses, and the scoped store holds its last state.
    private var dashboardStore: Binding<StoreOf<ActiveRideFeature>?> {
        Binding(
            get: {
                store.isDashboardPresented
                    ? store.scope(state: \.activeRide, action: \.activeRide)
                    : nil
            },
            set: { if $0 == nil { store.send(.dashboardDismissed) } }
        )
    }

    var body: some View {
        ZStack() {
            TabView(selection: $store.selectedTab.sending(\.tabSelected)) {
                
                // ── Rides ────────────────────────────────────────────────────────
                // Brings its own split view (#747): S15 opens as reducer state, beside the list on a
                // wide display and pushed over it on a narrow one (#251) — the Routes tab's arrangement.
                RidesSplitView(
                    store: store.scope(state: \.rides, action: \.rides),
                    isStartRideHidden: store.activeRide != nil,
                    onStartRide: { store.send(.startRideButtonTapped) }
                )
                .tabItem { Label("Rides", image: "cyclometer.rider") }
                .tag(AppFeature.Tab.rides)
                
                // ── Routes ───────────────────────────────────────────────────────
                // Brings its own split view (#747): S20 opens as reducer state, beside the list on a
                // wide display and pushed over it on a narrow one (#195). Start Ride is passed in rather than layered on from
                // here: this screen has toolbar items of its own, and an ancestor's item would
                // sort ahead of them.
                RoutesSplitView(
                    store: store.scope(state: \.routes, action: \.routes),
                    isStartRideHidden: store.activeRide != nil,
                    onStartRide: { store.send(.startRideButtonTapped) }
                )
                .tabItem { Label("Routes", systemImage: RouteLibrary.symbolName) }
                .tag(AppFeature.Tab.routes)
                
                // ── Settings ─────────────────────────────────────────────────────
                // Brings its own stack, driven by `SettingsFeature.path`, so S12.1's Disconnect
                // pops it (#629) — the Rides and Routes tabs' arrangement.
                SettingsNavigationStack(
                    store: store.scope(state: \.settings, action: \.settings),
                    isStartRideHidden: store.activeRide != nil,
                    onStartRide: { store.send(.startRideButtonTapped) }
                )
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(AppFeature.Tab.settings)
            }
            
            // ── Active Ride Accessory (Apple Music mini-player pattern) ──────────
            // Visible only while a ride is active or paused (S05.3), not during the
            // brief .idle window before `.task` starts the ride.
            .tabViewBottomAccessory(isEnabled: hasVisibleRide) {
                if hasVisibleRide, let rideStore = store.scope(state: \.activeRide, action: \.activeRide) {
                    ActiveRideAccessory(store: rideStore) { store.send(.dashboardOpened) }
                    .padding(.horizontal, 4)
                    .matchedTransitionSource(id: DashboardZoom.sourceID, in: dashboardZoom)
                }
            }
            // One Start Ride for every tab: the glyph alone where Rides and Routes sit in a
            // narrow column beside their detail (#747).
            .environment(\.isStartRideIconOnly, horizontalSizeClass == .regular)
            .environment(\.isUnderDashboard, store.isDashboardPresented)
            .tabBarMinimizeBehavior(.onScrollDown)
            .tint(.cyPrimary)
            .tabViewStyle(.tabBarOnly)
            .fontDesign(.rounded)
            
            // ── Start Ride Sheet (S05.1) ──────────────────────────────────────────
            .sheet(item: $store.scope(state: \.startSheet, action: \.startSheet)) { sheetStore in
                StartSheetView(store: sheetStore)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }

            // ── Ride Summary (S10) ───────────────────────────────────────────────
            .sheet(item: $store.scope(state: \.rideSummary, action: \.rideSummary), onDismiss: {
                store.send(.summaryDismissalCompleted)
            }) { summaryStore in
                // Finish Ride or Delete closes it, never a swipe: a gesture shouldn't send the ride
                // anywhere, nor throw it away without a prompt (#670). No grabber, since it can't be dragged.
                RideSummaryView(store: summaryStore)
                    .interactiveDismissDisabled()
            }

            // ── Trial ended (S24, #789) ──────────────────────────────────────────
            // Once, on day 29. A swipe is Continue with Free.
            .sheet(item: $store.scope(state: \.trialEnded, action: \.trialEnded), onDismiss: {
                store.send(.trialEndedDismissalCompleted)
            }) { trialEndedStore in
                TrialEndedView(store: trialEndedStore)
            }

            // ── Store reset (#206) ───────────────────────────────────────────────
            // Its confirmation and its outcome, from S14's or S19's Reset button.
            .alert($store.scope(state: \.storeReset, action: \.storeReset))

            // ── Apple Health backfill (#793) ─────────────────────────────────────
            // Asked once after the unlock, when nothing else is up.
            .alert($store.scope(state: \.healthBackfill, action: \.healthBackfill))

            // ── Strava disconnected ──────────────────────────────────────────────
            // A ride was sent and Strava refused the account.
            .alert($store.scope(state: \.stravaReconnect, action: \.stravaReconnect))

            // ── Active Ride Dashboard (#333) ─────────────────────────────────────
            // A system zoom presentation, as Apple Music's player does it: it expands from
            // the accessory, and a drag down anywhere collapses it back in. Hand-built
            // motion can't do this: moving a view re-flows its safe-area extension, so
            // the old overlay squished as it was dragged (#330).
            //
            // Finish slides it down instead, as the accessory goes with the ride, and S10 rises
            // once it has gone (#365).
            .fullScreenCover(item: dashboardStore, onDismiss: {
                store.send(.dashboardDismissalCompleted)
            }) { rideStore in
                RideDashboardView(store: rideStore)
                    .navigationTransition(.zoom(sourceID: DashboardZoom.sourceID, in: dashboardZoom))
                    .background { DashboardFinishTransition(store: rideStore) }
            }

            // ── Onboarding (S01→S02) ──────────────────────────────────────────────
            // Non-dismissible by design (#105) — a manual overlay, not a system
            // presentation.
            if let onboardingStore = store.scope(state: \.onboarding, action: \.onboarding) {
                OnboardingView(store: onboardingStore)
                    .zIndex(3)
            }
        }
        // Auto-dim (#110, #333): the countdown pauses under any finger in the app
        // window, and while dimmed a blocker window takes every touch.
        .background {
            AutoDimWindowBridge(
                isTracking: store.isDashboardPresented,
                isDimmed: store.isDimmed,
                onTouchBegan: { store.send(.touchBegan) },
                onTouchEnded: { store.send(.touchEnded) },
                onWake: { store.send(.wakeTapped) }
            )
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            store.send(.scenePhaseChanged(phase))
        }
        // Hands the rider's persisted pairings to BLECSCClient, which connects
        // nothing it hasn't been told about.
        .task { await store.send(.task).finish() }
        // "Open in Cyclometer" on a `.gpx` from Files, Mail or Safari, and Strava's sign-in
        // redirect from the Strava app.
        .onOpenURL { store.send(.urlOpened($0)) }
    }
}

extension EnvironmentValues {
    /// The ride dashboard covers the tabs. SwiftUI leaves the screen beneath in the window, where a
    /// live map goes on drawing for as long as the dashboard is up (#800).
    @Entry var isUnderDashboard = false
}

/// The dashboard's zoom-transition source, shared by the accessory and the cover.
private enum DashboardZoom {
    static let sourceID = "activeRideDashboard"
}

/// The accessory's ride metrics, read here rather than in `AppView.body` (#352). They change
/// every second, and a read in the root's body would re-run the whole app shell with them.
private struct ActiveRideAccessory: View {
    let store: StoreOf<ActiveRideFeature>
    let onOpen: () -> Void

    var body: some View {
        ActiveRideAccessoryView(
            progress: store.navigation.routeProgressFraction,
            distanceMeters: store.distanceMeters,
            speedMPS: store.speedMPS,
            elapsedSeconds: store.elapsedSeconds,
            unit: store.unitSystem,
            onOpen: onOpen
        )
    }
}

// MARK: - Previews

#Preview("Rides Tab") {
    withDependencies {
        $0.defaultFileStorage = .inMemory
        $0.persistenceClient = .mock()
    } operation: {
        @Shared(.appPreferences) var preferences
        $preferences.withLock { $0.hasCompletedOnboarding = true }
        return AppView(
            store: Store(initialState: AppFeature.State()) {
                AppFeature()
            }
        )
    }
}

#Preview("Active Ride") {
    withDependencies {
        $0.defaultFileStorage = .inMemory
        $0.persistenceClient = .mock()
    } operation: {
        @Shared(.appPreferences) var preferences
        $preferences.withLock { $0.hasCompletedOnboarding = true }
        return AppView(
            store: Store(
                initialState: AppFeature.State(
                    activeRide: ActiveRideFeature.State(
                        recordingState: .active,
                        elapsedSeconds: 2340,
                        heartRate: HeartRateFeature.State(heartRateBPM: 155, hrZone: 4, isHRPaired: true),
                        cadence: CadenceFeature.State(cadenceRPM: 87),
                        distanceMeters: 12300,
                        speed: SpeedFeature.State(speedMPS: 7.89, activeSpeedSource: .gps),
                        maxSpeedMPS: 9.47,
                        speedSampleCount: 1560
                    )
                )
            ) {
                AppFeature()
            }
        )
    }
}
