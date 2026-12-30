import SwiftUI
import ComposableArchitecture

/// Full-screen active ride dashboard — a fullScreenCover that zooms out of the ride
/// accessory and collapses back into it on a drag down (#333).
/// Matches prototype RideDashboardView with TCA store replacing local @State.
/// Its pages come from the rider's `dashboardLayout` (#139), each a 2-col × 7-row widget grid.
struct RideDashboardView: View {
    @Bindable var store: StoreOf<ActiveRideFeature>
    /// The pager's size, which decides two-up (#747) and the grid's size.
    @State private var pagerSize = CGSize.zero
    /// A book fold across the pager, which two-up splits the spread at (`DashboardSpreadView`).
    @State private var pagerFold: CGRect?
    /// The iPhone Duo's status column, which the ride controls move into (#797).
    @State private var controlsColumn: RideControlsColumn?
    @Environment(\.hasSideStatusColumn) private var hasSideStatusColumn

    private var spreads: DashboardSpreads {
        DashboardSpreads(pageCount: store.dashboardLayout.pages.count, pagerSize: pagerSize)
    }

    /// One page's grid, which S08's previews take their proportions from (#142): half the pager
    /// two-up.
    private var gridSize: CGSize {
        CGSize(width: pagerSize.width / CGFloat(spreads.pagesPerSpread), height: pagerSize.height)
    }

    /// The pager selects a spread, the store a page: a swipe lands on the spread's first page.
    private var selectedSpread: Binding<Int> {
        let spreads = spreads
        return Binding(
            get: { spreads.spread(containing: store.visibleDashboardPage) },
            set: { store.send(.dashboardPageChanged(spreads.firstPage(of: $0))) }
        )
    }

    var body: some View {
        HStack(spacing: 0) {
            // S05 — Map widget safe-area bleed. The toolbar floats as an overlay
            // (not a safe-area inset) so the grid's map cell can extend behind it
            // all the way to the physical screen bottom.
            //
            // Not into the sides (#747). An iPhone Duo puts the status bar, island and bars in a
            // column on the trailing edge, and the grid stays clear of it. A pager that took it
            // too was wider than the safe area and opened scrolled by half the inset, showing a
            // sliver of page 2.
            TabView(selection: selectedSpread) {
                // A spread is identified by its first page, and each page inside it by its own id
                // (`DashboardSpreadView`), never by index: S07 (#141) inserts and prunes pages, and
                // a view keyed by index would carry one page's widget state onto another.
                let pages = store.dashboardLayout.pages
                ForEach(Array(spreads.spreads.map { Array(pages[$0]) }.enumerated()), id: \.element[0].id) { index, spread in
                    DashboardSpreadView(pages: spread, isTwoUp: spreads.isTwoUp, fold: pagerFold, store: store)
                        .tag(index)
                }
            }
            // A new pager when a fold turns two-up on or off, opening on the spread that shows the
            // rider's page. Kept, it lost the selected item when a second page joined its spread,
            // whose id is its first page, and paged on to the next spread. The widgets rebuild, maps
            // included; folding mid-ride is rare.
            .id(spreads.isTwoUp)
            .environment(\.isEditingDashboard, store.isEditingDashboard)
            .environment(\.widgetDetailPresentation, WidgetDetailPresentationReporter(store: store))
            .tabViewStyle(.page(indexDisplayMode: .never))
            .ignoresSafeArea(edges: .vertical)
            .onGeometryChange(for: CGSize.self, of: \.size) { pagerSize = $0 }
            .onGeometryChange(for: CGRect?.self) { DashboardSpreadView.bookFold(in: $0) } action: { pagerFold = $0 }

            RadarLane(store: store)
        }
        .background(Color.cyBgSecondary)
        .overlay { DashboardTurnOverlay(store: store) }
        // Grabber floats as a top overlay (not a safe-area inset) so it does not
        // push page content down. The overlay keeps the safe area, so the grabber
        // sits just below the Dynamic Island while the pages bleed up behind it.
        .overlay(alignment: .top) { DashboardTopBar(store: store) }
        // The dots share the ride controls' row, flush with the buttons' bottom edge (#447), and
        // sit beneath them: a long indicator can be drawn over, but never takes a button's touch.
        .overlay(alignment: .bottom) {
            ZStack(alignment: .bottom) {
                DashboardPageIndicator(store: store, spreads: spreads)
                if controlsColumn == nil {
                    RideControls(store: store)
                }
            }
            .padding(.bottom, -1 * Spacing.cornerMd)
        }
        // In the Duo's status column the controls stack under the status bar instead, with S07's
        // Add and Done above them (#797).
        .overlay {
            if let controlsColumn {
                GeometryReader { proxy in
                    DashboardSideControls(store: store, spreads: spreads)
                        .frame(width: controlsColumn.width)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: controlsColumn.alignment)
                        .padding(.top, controlsColumn.statusHeight(in: proxy.containerCornerInsets))
                }
                .ignoresSafeArea(edges: .horizontal)
            }
        }
        .overlay {
            if store.isEditingDashboard, controlsColumn == nil {
                DashboardEditControls(store: store, spreads: spreads)
            }
        }
        // S07 (#141): Done is the only way out of edit mode — no drag-down minimise — and its
        // controls take the status bar's place beside the Dynamic Island, as on SpringBoard.
        .interactiveDismissDisabled(store.isEditingDashboard)
        // In a side column the status bar isn't in their way, and hiding it would give the column
        // to the grid (#797). Asked of the system, not of `controlsColumn`, which a hidden status
        // bar leaves without an inset to measure.
        .statusBarHidden(store.isEditingDashboard && !hasSideStatusColumn)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: RideControlsColumn?.self) {
            RideControlsColumn(safeArea: $0.safeAreaInsets)
        } action: { controlsColumn = $0 }
        // Ride effects (timer/HR/radar/location) are started by AppFeature when
        // the ride begins and live for the whole ride, so they keep running when
        // this dashboard is minimized to the accessory strip. Do NOT start them
        // from a view `.task` here — that ties them to this view's lifetime.
        .alert($store.scope(state: \.finishAlert, action: \.finishAlert))
        .sheet(isPresented: $store.isAddWidgetPresented.sending(\.addWidgetPresentationChanged)) {
            AddWidgetSheet(store: store, canvas: gridSize)
        }
        .sheet(isPresented: $store.isSensorsSheetPresented.sending(\.sensorsSheetPresentationChanged)) {
            SensorsSheet { store.sensorDevices }
        }
        // S08 presents it itself while it's up: a view already showing a sheet can't show another.
        .sheet(item: store.isAddWidgetPresented
            ? .constant(nil) : $store.scope(state: \.paywall, action: \.paywall), onDismiss: {
            store.send(.paywallClosed)
        }) { paywall in
            PaywallView(store: paywall)
        }
    }

    /// The banner slot holds exactly one notice. Four sources can be armed at once, so they
    /// are resolved to a single value here rather than each rendering its own capsule and
    /// stacking. A turn is not one of them: it has the centred `TurnInstructionOverlay` (#197).
    ///
    /// 1. **A speed-source switch** — it changes what the rider is currently reading.
    /// 2. **A wheel auto-calibration.**
    /// 3. **Rain on the route ahead** (#152) — informational, so below the two that change the
    ///    numbers on screen.
    /// 4. **Off route** — last because it is the only one that lasts. It stays up until the
    ///    rider rejoins, so ranking it higher would hide any of the others for their whole
    ///    four seconds.
    ///
    /// Takes the inputs rather than the state, so the view keeps observing exactly those and
    /// the order can be tested without rendering a dashboard. Only the winner's text is built.
    /// A notice whose text carries a unit symbol is spoken with the unit in words (#568).
    static func banner(
        sourceSwitch: String?,
        calibrationMM: Int?,
        rain: RainAhead?,
        unitSystem: UnitSystem,
        isOffRoute: Bool
    ) -> RideBanner? {
        if let sourceSwitch { return RideBanner(text: sourceSwitch, icon: "shuffle") }
        if let mm = calibrationMM {
            return RideBanner(
                text: WheelCalibration.bannerText(mm: mm),
                icon: "ruler",
                spokenText: WheelCalibration.spokenBannerText(mm: mm)
            )
        }
        if let rain {
            return RideBanner(
                text: rain.bannerText(unitSystem: unitSystem),
                icon: rain.symbolName,
                spokenText: rain.spokenText(unitSystem: unitSystem)
            )
        }
        if isOffRoute { return RideBanner(text: NavigationFeature.offRouteBannerText, icon: "exclamationmark.triangle") }
        return nil
    }
}

/// W7 — Radar full-height lane (S06), beside the pager, not in it, so it stays put while the
/// pages swipe (#747).
///
/// Per PRD §8.2/UX.md §S06 it represents the road behind the rider and needs the dashboard's full
/// height to space vehicles readably, which no grid row can give it. `isRadarSidebarVisible`
/// reserves its width only once radar has paired this ride; the grid gets the rest. Its own view so
/// radar updates, several a second, redraw only the lane and not the pages.
///
/// `RadarColumnView`'s body is a `GeometryReader`, which has no intrinsic height of its own —
/// sitting next to the pager in an `HStack`, it collapses toward a tiny cross-axis size unless told
/// to be greedy. `.frame(maxHeight: .infinity)` makes it claim the same full height the grid gets,
/// to the physical top and bottom edges. It also takes the trailing safe area, the iPhone Duo's
/// status column, which the grid leaves alone: the threat colour runs to the screen edge there.
private struct RadarLane: View {
    let store: StoreOf<ActiveRideFeature>

    var body: some View {
        if store.isRadarSidebarVisible {
            // Inside the frame: the lane keeps its 24 pt in the layout, and only the column's
            // drawing grows into the safe area, its glyphs still in the leading 24 pt.
            RadarColumnView(targets: store.radarTargets, isOffline: store.isRadarOffline, isLocked: !store.hasFullAccess)
                .ignoresSafeArea(edges: [.vertical, .trailing])
                .frame(width: Spacing.radarColumnWidth)
                .frame(maxHeight: .infinity)
                .dashboardEditLongPress(store: store)
                .modifier(RadarUnlockTap(store: store))
        }
    }
}

/// The locked lane's way to the paywall (#792). Nothing with full access, or in edit mode, where a tap
/// belongs to the edit controls.
private struct RadarUnlockTap: ViewModifier {
    let store: StoreOf<ActiveRideFeature>

    func body(content: Content) -> some View {
        if store.hasFullAccess {
            content
        } else {
            let isEditing = store.isEditingDashboard
            content
                .onTapGesture { unlock() }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Radar")
                .accessibilityValue("Unlock to use")
                .accessibilityAction { unlock() }
                .accessibilityAddTraits(isEditing ? [] : .isButton)
                .accessibilityRemoveTraits(isEditing ? .isButton : [])
        }
    }

    private func unlock() {
        if !store.isEditingDashboard { store.send(.unlockTapped(.radar)) }
    }
}

@MainActor
private func rideDashboardPreviewStore(
    initialState: ActiveRideFeature.State,
    reducer: () -> ActiveRideFeature
) -> StoreOf<ActiveRideFeature> {
    let initialState = initialState
    initialState.$preferences.withLock { preferences in
        preferences.dashboardLayout = .rideDashboardPreview
    }
    return Store(initialState: initialState, reducer: reducer)
}

private extension DashboardLayout {
    /// A representative, map-free page keeps the interactive canvas responsive.
    static let rideDashboardPreview = DashboardLayout(pages: [
        DashboardPage(placements: [
            WidgetPlacement(SpeedDashboardWidget.self, size: .twoByTwo, row: 0, column: 0),
            WidgetPlacement(CadenceDashboardWidget.self, size: .twoByOne, row: 2, column: 0),
            WidgetPlacement(HeartRateDashboardWidget.self, size: .oneByOne, row: 3, column: 0),
            WidgetPlacement(HRZonesDashboardWidget.self, size: .oneByOne, row: 3, column: 1),
            WidgetPlacement(PaceDashboardWidget.self, size: .oneByOne, row: 4, column: 0),
            WidgetPlacement(DirectionsDashboardWidget.self, size: .oneByOne, row: 4, column: 1)
        ])
    ])
}

// MARK: - Previews

#Preview("Zone 4 — Radar Active") {
    withDependencies {
        $0.defaultFileStorage = .inMemory
        $0.persistenceClient = .mock()
    } operation: {
        RideDashboardView(
            store: rideDashboardPreviewStore(
                initialState: ActiveRideFeature.State(
                    recordingState: .active,
                    elapsedSeconds: 2340,
                    heartRate: HeartRateFeature.State(heartRateBPM: 155, hrZone: 4, isHRPaired: true),
                    cadence: CadenceFeature.State(cadenceRPM: 87),
                    distanceMeters: 12300,
                    speed: SpeedFeature.State(speedMPS: 7.89, activeSpeedSource: .gps),
                    maxSpeedMPS: 9.47,
                    speedSampleCount: 1560,
                    isRadarPaired: true,
                    radarTargets: [
                        RadarTarget(id: UUID(), relativeVelocityMPS: 8.5, rangeMetres: 45, threatLevel: .warning),
                        RadarTarget(id: UUID(), relativeVelocityMPS: 12.0, rangeMetres: 20, threatLevel: .danger)
                    ],
                    radarConnectionState: .active,
                    wasRadarEverPaired: true
                )
            ) {
                ActiveRideFeature()
            }
        )
    }
}

/// A Free ride (#792): the radar lane shows its lock.
#Preview("Radar Locked") {
    withDependencies {
        $0.defaultFileStorage = .inMemory
        $0.persistenceClient = .mock()
    } operation: {
        var state = ActiveRideFeature.State(
            recordingState: .active,
            elapsedSeconds: 2340,
            distanceMeters: 12300,
            speed: SpeedFeature.State(speedMPS: 7.89, activeSpeedSource: .gps),
            isRadarPaired: true,
            radarConnectionState: .active,
            wasRadarEverPaired: true
        )
        state.hasFullAccess = false
        return RideDashboardView(store: rideDashboardPreviewStore(initialState: state) { ActiveRideFeature() })
    }
}

#Preview("No Radar") {
    withDependencies {
        $0.defaultFileStorage = .inMemory
        $0.persistenceClient = .mock()
    } operation: {
        RideDashboardView(
            store: rideDashboardPreviewStore(
                initialState: ActiveRideFeature.State(
                    recordingState: .active,
                    elapsedSeconds: 2340,
                    heartRate: HeartRateFeature.State(heartRateBPM: 155, hrZone: 4, isHRPaired: true),
                    cadence: CadenceFeature.State(cadenceRPM: 87),
                    distanceMeters: 12300,
                    speed: SpeedFeature.State(speedMPS: 7.89, activeSpeedSource: .gps),
                    maxSpeedMPS: 9.47,
                    speedSampleCount: 1560,
                    isRadarPaired: false,
                    wasRadarEverPaired: false
                )
            ) {
                ActiveRideFeature()
            }
        )
    }
}

#Preview("Edit Mode") {
    withDependencies {
        $0.defaultFileStorage = .inMemory
        $0.persistenceClient = .mock()
    } operation: {
        let store = rideDashboardPreviewStore(
            initialState: ActiveRideFeature.State(
                recordingState: .active,
                elapsedSeconds: 2340,
                heartRate: HeartRateFeature.State(heartRateBPM: 155, hrZone: 4, isHRPaired: true),
                cadence: CadenceFeature.State(cadenceRPM: 87),
                distanceMeters: 12300,
                speed: SpeedFeature.State(speedMPS: 7.89, activeSpeedSource: .gps),
                maxSpeedMPS: 9.47
            )
        ) {
            ActiveRideFeature()
        }
        // Through the reducer, as a long press does.
        store.send(.dashboardLongPressed)
        return RideDashboardView(store: store)
    }
}

#Preview("Paused") {
    withDependencies {
        $0.defaultFileStorage = .inMemory
        $0.persistenceClient = .mock()
    } operation: {
        RideDashboardView(
            store: rideDashboardPreviewStore(
                initialState: ActiveRideFeature.State(
                    recordingState: .paused,
                    elapsedSeconds: 1230,
                    heartRate: HeartRateFeature.State(heartRateBPM: 130, hrZone: 3, isHRPaired: true),
                    cadence: CadenceFeature.State(),
                    distanceMeters: 7600,
                    speed: SpeedFeature.State(speedMPS: 0, activeSpeedSource: .gps),
                    maxSpeedMPS: 8.67
                )
            ) {
                ActiveRideFeature()
            }
        )
    }
}
