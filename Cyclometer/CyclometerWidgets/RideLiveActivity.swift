import ActivityKit
import SwiftUI
import WidgetKit

/// The ride on the Lock Screen and in the Dynamic Island (PRD §8.10). The Lock Screen is
/// `RideLockScreenView` (#309) on a `cyBgPrimary` card. The Dynamic Island (#310, Sketch "S22 -
/// Dynamic Island" and "S22 - Expanded Dynamic Island"): compact is the status mark and the speed,
/// minimal the status mark, expanded the Lock Screen's row with distance's unit beside it. The
/// island is always black, so its views take the dark scheme whatever the phone's appearance. The
/// Apple Watch Smart Stack and CarPlay get `RideSmallActivityView`, the `.small` family (#712), dark
/// whatever the phone's appearance (#783).
struct RideLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RideActivityAttributes.self) { context in
            LockScreenCard {
                RideActivityContent(context: context)
            }
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) {
                    RideLockScreenView(state: context.state, units: context.attributes.units,
                                       isStale: context.isStale, distanceLayout: .horizontal)
                        // `HeroNumber`'s digits and units hang past its frame, and the region's
                        // bottom corners are rounded: unpadded, "mph" was cut (simulator, #310).
                        .padding(.vertical, Spacing.sm)
                        .environment(\.colorScheme, .dark)
                }
            } compactLeading: {
                RideIslandStatusMark(state: context.state)
                    .environment(\.colorScheme, .dark)
            } compactTrailing: {
                RideIslandSpeed(state: context.state, units: context.attributes.units,
                                isStale: context.isStale)
                    .environment(\.colorScheme, .dark)
            } minimal: {
                RideIslandStatusMark(state: context.state)
                    .environment(\.colorScheme, .dark)
            }
            // Sketch's 15pt, near enough, for the Lock Screen card's padding. The system's ~18pt
            // left the row ~338pt, near its 337pt worst case (simulator, #310).
            .contentMargins(.horizontal, Spacing.lg, for: .expanded)
        }
        // The Apple Watch Smart Stack, and CarPlay, which draws the same family (#712). Without it
        // both show the island's compact views. The Mac menu bar keeps the island's.
        .supplementalActivityFamilies([.small])
    }
}

/// The Lock Screen (`.medium`), or the two-row layout for the Watch and CarPlay (`.small`, #712).
private struct RideActivityContent: View {
    let context: ActivityViewContext<RideActivityAttributes>
    @Environment(\.activityFamily) private var activityFamily
    /// A Watch out of the phone's range gets only alerting updates, and the ride sends none.
    @Environment(\.isActivityUpdateReduced) private var isActivityUpdateReduced

    var body: some View {
        switch activityFamily {
        case .small:
            RideSmallActivityView(state: context.state, units: context.attributes.units,
                                  isStale: context.isStale || isActivityUpdateReduced)
                .padding(Spacing.sm)
        default:
            RideLockScreenView(state: context.state, units: context.attributes.units,
                               isStale: context.isStale)
                .padding(Spacing.lg)
        }
    }
}

/// Tints the activity's background with `RideLockScreenView`'s card. The tint is the system's to
/// draw: it lives on the Lock Screen's own rounded shape, so this view draws none.
private struct LockScreenCard<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.activityFamily) private var activityFamily
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    /// The `.small` family is always dark, as the island is. The card is resolved here, on the
    /// phone, but the Watch resolves the text's colors in its own dark scheme: with the phone in
    /// light, the Watch drew white text on a light grey card (#783).
    private var scheme: ColorScheme { activityFamily == .small ? .dark : colorScheme }

    var body: some View {
        content
            .environment(\.colorScheme, scheme)
            .activityBackgroundTint(
                RideLockScreenView.card(colorScheme: scheme, isLuminanceReduced: isLuminanceReduced)
            )
    }
}

// MARK: - Previews

private extension RideActivityAttributes.ContentState {
    static let riding = Self(status: .riding, startDate: .now.addingTimeInterval(-2_340), pausedElapsed: nil,
                             speedMPS: 7.89, distanceMeters: 12_300, routeProgress: 0.42)
    static let noRoute = Self(status: .riding, startDate: .now.addingTimeInterval(-2_340), pausedElapsed: nil,
                              speedMPS: 7.89, distanceMeters: 12_300, routeProgress: nil)
    /// Past the hour, where the timer gains a field.
    static let pastTheHour = Self(status: .riding, startDate: .now.addingTimeInterval(-5_674), pausedElapsed: nil,
                                  speedMPS: 12.4, distanceMeters: 48_700, routeProgress: 0.87)
    static let paused = Self(status: .paused, startDate: .now.addingTimeInterval(-5_674), pausedElapsed: 5_674,
                             speedMPS: 0, distanceMeters: 48_700, routeProgress: 0.87)
}

// Stale and reduced luminance come from the system (`isStale`, the Always-On display), so the
// canvas can't show them; `RideLockScreenSnapshotTests` covers both.
#Preview("Lock Screen", as: .content, using: RideActivityAttributes(units: .metric)) {
    RideLiveActivity()
} contentStates: {
    RideActivityAttributes.ContentState.riding
    RideActivityAttributes.ContentState.noRoute
    RideActivityAttributes.ContentState.pastTheHour
    RideActivityAttributes.ContentState.paused
}

#Preview("Lock Screen (imperial)", as: .content, using: RideActivityAttributes(units: .imperial)) {
    RideLiveActivity()
} contentStates: {
    RideActivityAttributes.ContentState.riding
    RideActivityAttributes.ContentState.paused
}

#Preview("Island compact", as: .dynamicIsland(.compact), using: RideActivityAttributes(units: .metric)) {
    RideLiveActivity()
} contentStates: {
    RideActivityAttributes.ContentState.riding
    RideActivityAttributes.ContentState.noRoute
    RideActivityAttributes.ContentState.paused
}

#Preview("Island expanded", as: .dynamicIsland(.expanded), using: RideActivityAttributes(units: .imperial)) {
    RideLiveActivity()
} contentStates: {
    RideActivityAttributes.ContentState.riding
    RideActivityAttributes.ContentState.noRoute
    RideActivityAttributes.ContentState.paused
}

#Preview("Island minimal", as: .dynamicIsland(.minimal), using: RideActivityAttributes(units: .metric)) {
    RideLiveActivity()
} contentStates: {
    RideActivityAttributes.ContentState.riding
    RideActivityAttributes.ContentState.noRoute
    RideActivityAttributes.ContentState.paused
}
