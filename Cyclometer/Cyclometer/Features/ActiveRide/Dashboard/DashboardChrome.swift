import SwiftUI
import ComposableArchitecture

// The dashboard's chrome, the parts that float over its pages (#352). Each is its own view and
// reads only its own inputs, so a banner or a pause redraws that part and not the pages under it.
// `RideDashboardView` places them.

// MARK: - Top bar

/// The grabber and the banner slot, below the Dynamic Island.
///
/// The grabber is a visual affordance only: the zoom presentation's own drag, anywhere on the
/// dashboard, collapses it into the accessory (#333).
struct DashboardTopBar: View {
    let store: StoreOf<ActiveRideFeature>
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let banner = activeBanner
        VStack(spacing: Spacing.xs) {
            // Edit mode can't be minimised (#141), so the grabber, a minimise cue, steps aside.
            if !store.isEditingDashboard {
                grabber()
            }
            if let banner {
                banner
                    .transition(bannerTransition)
                    // A notice, not a control. In edit mode it sits over the top row's remove
                    // buttons (#141 review), so touches pass through to them.
                    .allowsHitTesting(false)
            }
        }
        .animation(.default, value: banner?.text)
    }

    // Sits at the top of the safe area, just below the Dynamic Island.
    private func grabber() -> some View {
        Capsule()
            .fill(Color(.systemGray3))
            .frame(width: Spacing.xxl, height: Spacing.grabberHeight)
            .frame(maxWidth: .infinity, minHeight: Spacing.sm, alignment: .top)
            .padding(.bottom, Spacing.xs)
            // VoiceOver can't perform the drag.
            .accessibilityRepresentation {
                Button("Minimize Ride") { dismiss() }
            }
    }

    /// Reduce Motion swaps the slide-in for a plain fade.
    private var bannerTransition: AnyTransition {
        reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity)
    }

    private var activeBanner: RideBanner? {
        RideDashboardView.banner(
            sourceSwitch: store.speed.sourceSwitchBanner,
            calibrationMM: store.calibration.bannerMM,
            rain: store.weather.rainAhead,
            unitSystem: store.unitSystem,
            isOffRoute: store.navigation.isOffRoute
        )
    }
}

// MARK: - Turn overlay

/// The turn the rider is about to make, centred over the whole dashboard (#197, Sketch
/// "Sxx - Route overlay"). Not hit-testable, so the rider can still page through it.
struct DashboardTurnOverlay: View {
    let store: StoreOf<ActiveRideFeature>
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let turn = store.navigation.turnInstruction {
                TurnInstructionOverlay(maneuver: turn)
                    .transition(turnTransition)
            }
        }
        .animation(.default, value: store.navigation.turnInstruction)
        .allowsHitTesting(false)
    }

    /// Reduce Motion swaps the pop-in for a plain fade.
    private var turnTransition: AnyTransition {
        reduceMotion ? .opacity : .scale(scale: 0.85).combined(with: .opacity)
    }
}

// MARK: - Paging indicator

/// Always visible, one dot per screen of the pager: a page, or two-up a spread (#747).
struct DashboardPageIndicator: View {
    let store: StoreOf<ActiveRideFeature>
    let spreads: DashboardSpreads

    var body: some View {
        let pageCount = spreads.count
        let visiblePage = spreads.spread(containing: store.visibleDashboardPage)
        HStack(spacing: Spacing.xs) {
            ForEach(0..<pageCount, id: \.self) { page in
                Circle()
                    .fill(page == visiblePage ? Color.cyPrimary : Color.cyTextTertiary)
                    .frame(width: Spacing.pageIndicatorDot, height: Spacing.pageIndicatorDot)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Page \(visiblePage + 1) of \(pageCount)")
        // VoiceOver's way into S07 edit mode (#141), which is otherwise only a long press.
        .accessibilityAction(named: "Edit Dashboard") {
            store.send(.dashboardLongPressed, animation: .default)
        }
    }
}

// MARK: - Ride controls

/// The floating glass ride controls (S05). Sensors sits beside Bell, as in the Sketch frame
/// "Sxx - Route overlay" (#466).
///
/// A row along the bottom, or a stack in the iPhone Duo's status column (#797). The stack grows
/// upward from Bell, so Finish goes above Resume: Resume then takes Pause's place, as it does in
/// the row, and a second tap on Pause never lands on Finish. Sensors keeps its place there while
/// hidden, so a sensor dropping or reconnecting never moves the buttons above it under a tap.
struct RideControls: View {
    let store: StoreOf<ActiveRideFeature>
    var axis = Axis.horizontal
    /// The vertical stack's gaps.
    var gaps = SideControlGaps.regular
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let sensorsNeedingAttention = store.sensorDevices.filter(\.needsAttention)
        Group {
            switch axis {
            case .horizontal:
                HStack(spacing: Spacing.sm) {
                    pauseOrResume
                    finish
                    Spacer()
                    sensors(sensorsNeedingAttention)
                    bell
                }
                .padding(.horizontal, Spacing.lg)
            case .vertical:
                VStack(spacing: gaps.button) {
                    finish
                    pauseOrResume
                        .padding(.bottom, gaps.group - gaps.button)
                    ZStack {
                        // Sizes the empty place as a button.
                        bell.hidden()
                        sensors(sensorsNeedingAttention)
                    }
                    bell
                }
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.75), value: store.isPaused)
        .animation(.spring(response: 0.35, dampingFraction: 0.75), value: sensorsNeedingAttention.isEmpty)
    }

    @ViewBuilder private var pauseOrResume: some View {
        if store.isPaused {
            RideControlButton("Resume", systemImage: "play.fill") { store.send(.resumeTapped) }
                .transition(controlTransition)
        } else {
            RideControlButton("Pause", systemImage: "pause.fill") { store.send(.pauseTapped) }
                .transition(controlTransition)
        }
    }

    @ViewBuilder private var finish: some View {
        if store.isPaused {
            RideControlButton("Finish", systemImage: "stop.fill") { store.send(.finishTapped) }
                .transition(controlTransition)
        }
    }

    @ViewBuilder private func sensors(_ devices: [SensorHealthFeature.Device]) -> some View {
        if !devices.isEmpty {
            SensorsButton(devices: devices) { store.send(.sensorsButtonTapped) }
                .transition(controlTransition)
        }
    }

    private var bell: some View {
        RideControlButton("Ring Bell", systemImage: "bell.fill") { store.send(.bellTapped) }
    }

    /// Reduce Motion swaps the scale animation for a plain fade.
    private var controlTransition: AnyTransition {
        reduceMotion ? .opacity : .scale.combined(with: .opacity)
    }
}

/// One floating glass ride-control button (S05). The icon-only `Label` keeps its title
/// available to VoiceOver, so no separate `accessibilityLabel` is needed.
struct RideControlButton: View {
    let title: String
    let systemImage: String
    let action: () -> Void

    init(_ title: String, systemImage: String, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.action = action
    }

    var body: some View {
        Button { action() } label: {
            Label(title, systemImage: systemImage)
                .labelStyle(.iconOnly)
                .font(.title3.weight(.semibold))
                .frame(width: Spacing.tapTarget, height: Spacing.tapTarget)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
    }
}

// MARK: - Edit controls

/// S07's Add and Done (#141), Sketch "S07 - Dashboard Customization". They flank the Dynamic
/// Island, centred in the band above the safe area, so they never sit on a top-row widget's remove
/// button. Add opens S08 (#142).
///
/// The iPhone Duo has no such band beside its status column, so there they stack in the column,
/// above the ride controls (#797).
struct DashboardEditControls: View {
    let store: StoreOf<ActiveRideFeature>
    let spreads: DashboardSpreads
    var axis = Axis.horizontal
    /// The vertical stack's gaps.
    var gaps = SideControlGaps.regular

    var body: some View {
        Group {
            switch axis {
            case .horizontal: islandBand
            case .vertical:
                VStack(spacing: gaps.button) {
                    add
                    done
                }
            }
        }
        .transition(.opacity)
    }

    private var add: some View {
        EditModeButton(title: "Add Widget", systemImage: "plus") {
            // Two-up, a dashboard left on an obscured page 2 and then unfolded shows page 1
            // live beside it: Add is for that one, not the paywall (#791).
            if store.isVisiblePageObscured {
                store.send(.dashboardPageChanged(spreads.firstPageBeside(store.visibleDashboardPage)))
            }
            store.send(.addWidgetTapped)
        }
    }

    private var done: some View {
        EditModeButton(title: "Done", systemImage: "checkmark", isProminent: true) {
            store.send(.dashboardEditingDoneTapped, animation: .default)
        }
    }

    private var islandBand: some View {
        GeometryReader { proxy in
            HStack {
                add
                Spacer()
                done
            }
            .padding(.horizontal, Spacing.xl)
            // At least a tap target tall: without an island or notch, the hidden status bar
            // leaves no top inset, and a 0 pt band would put Done — the only way out — half off
            // screen.
            .frame(height: max(proxy.safeAreaInsets.top, Spacing.mapControl))
            .frame(maxHeight: .infinity, alignment: .top)
            .ignoresSafeArea(edges: .top)
        }
    }
}

/// S07's Add and Done (#141): a glass capsule exactly the Dynamic Island's height and the golden
/// ratio as wide, so the pair reads as part of the island's band. Done is tinted, as a confirm is.
private struct EditModeButton: View {
    let title: String
    let systemImage: String
    var isProminent = false
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled

    private static let goldenRatio = (1 + sqrt(5.0)) / 2

    var body: some View {
        Button(action: action) {
            // The icon-only `Label` keeps its title for VoiceOver.
            Label(title, systemImage: systemImage)
                .labelStyle(.iconOnly)
                .font(.body.weight(.semibold))
                .foregroundStyle(glyphColor)
                .frame(width: Spacing.dynamicIsland * Self.goldenRatio, height: Spacing.dynamicIsland)
                .glassEffect(isProminent ? .regular.tint(.cyPrimary).interactive() : .regular.interactive(), in: .capsule)
                // The capsule is the island's height; the touch area is a full 44 pt.
                .padding(.vertical, (Spacing.mapControl - Spacing.dynamicIsland) / 2)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var glyphColor: Color {
        guard isEnabled else { return .cyTextTertiary }
        return isProminent ? .cyTextOnPrimary : .cyPrimary
    }
}

// MARK: - Side column

/// The gaps in the side column's stack: between two buttons, and between two groups of them.
struct SideControlGaps {
    let button: CGFloat
    let group: CGFloat

    static let regular = SideControlGaps(button: Spacing.sm, group: Spacing.xl)
    static let tight = SideControlGaps(button: Spacing.xs, group: Spacing.sm)
}

/// The ride controls stacked in the iPhone Duo's status column, with S07's Add and Done above them
/// while editing (#797).
///
/// The gaps tighten when the full ones don't fit the height offered. Another app's Live Activity
/// stretches the island and pushes the status icons down the column, and editing while paused with
/// a sensor missing then put Add under them.
struct DashboardSideControls: View {
    let store: StoreOf<ActiveRideFeature>
    let spreads: DashboardSpreads

    var body: some View {
        ViewThatFits(in: .vertical) {
            stack(gaps: .regular)
            stack(gaps: .tight)
        }
    }

    private func stack(gaps: SideControlGaps) -> some View {
        VStack(spacing: gaps.group) {
            if store.isEditingDashboard {
                DashboardEditControls(store: store, spreads: spreads, axis: .vertical, gaps: gaps)
            }
            RideControls(store: store, axis: .vertical, gaps: gaps)
        }
    }
}

// MARK: - Previews

/// A riding store with sample values, for the chrome previews.
@MainActor
private func chromePreviewStore(
    recordingState: RideRecordingState = .active,
    pairedSensors: [PairedSensor] = [],
    isEditing: Bool = false,
    configure: (inout ActiveRideFeature.State) -> Void = { _ in }
) -> StoreOf<ActiveRideFeature> {
    withDependencies {
        $0.defaultFileStorage = .inMemory
        $0.persistenceClient = .mock()
    } operation: {
        @Shared(.appPreferences) var preferences
        $preferences.withLock { $0.pairedSensors = pairedSensors }
        var state = ActiveRideFeature.State(recordingState: recordingState)
        state.isEditingDashboard = isEditing
        configure(&state)
        return Store(initialState: state) { ActiveRideFeature() }
    }
}

#Preview("Controls — Riding") {
    RideControls(store: chromePreviewStore())
        .frame(maxHeight: .infinity, alignment: .bottom)
        .background(Color.cyBgSecondary)
}

#Preview("Controls — Paused, Sensor Missing") {
    RideControls(store: chromePreviewStore(
        recordingState: .paused,
        pairedSensors: [PairedSensor(peripheralID: UUID(), role: .radar, displayName: "Varia RTL515")]
    ))
    .frame(maxHeight: .infinity, alignment: .bottom)
    .background(Color.cyBgSecondary)
}

#Preview("Controls — Column, Paused, Sensor Missing") {
    RideControls(store: chromePreviewStore(
        recordingState: .paused,
        pairedSensors: [PairedSensor(peripheralID: UUID(), role: .radar, displayName: "Varia RTL515")]
    ), axis: .vertical)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
    .background(Color.cyBgSecondary)
}

#Preview("Side Controls — Editing, Paused, Sensor Missing") {
    DashboardSideControls(store: chromePreviewStore(
        recordingState: .paused,
        pairedSensors: [PairedSensor(peripheralID: UUID(), role: .radar, displayName: "Varia RTL515")],
        isEditing: true
    ), spreads: DashboardSpreads(pageCount: 1, isTwoUp: true))
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
    .background(Color.cyBgSecondary)
}

#Preview("Side Controls — Tight, Beside a Live Activity") {
    DashboardSideControls(store: chromePreviewStore(
        recordingState: .paused,
        pairedSensors: [PairedSensor(peripheralID: UUID(), role: .radar, displayName: "Varia RTL515")],
        isEditing: true
    ), spreads: DashboardSpreads(pageCount: 1, isTwoUp: true))
    // What a Live Activity leaves of the outer display's column.
    .frame(height: 385, alignment: .bottom)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
    .background(Color.cyBgSecondary)
}

#Preview("Top Bar — Banner") {
    DashboardTopBar(store: chromePreviewStore {
        $0.speed.sourceSwitchBanner = SpeedFeature.gpsFallbackBannerText(sensorName: "Wahoo RPM")
    })
    .frame(maxHeight: .infinity, alignment: .top)
    .background(Color.cyBgSecondary)
}

#Preview("Top Bar — Edit Mode") {
    DashboardTopBar(store: chromePreviewStore(isEditing: true) {
        $0.navigation.isOffRoute = true
    })
    .frame(maxHeight: .infinity, alignment: .top)
    .background(Color.cyBgSecondary)
}

#Preview("Edit Controls") {
    DashboardEditControls(store: chromePreviewStore(isEditing: true), spreads: DashboardSpreads(pageCount: 1, isTwoUp: false))
        .background(Color.cyBgSecondary)
}

#Preview("Page Indicator") {
    let store = chromePreviewStore()
    DashboardPageIndicator(store: store, spreads: DashboardSpreads(pageCount: store.dashboardLayout.pages.count, isTwoUp: false))
        .padding()
        .background(Color.cyBgSecondary)
}
