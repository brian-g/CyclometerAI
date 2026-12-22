import SwiftUI

/// S22 — the ride's Live Activity on the Lock Screen (PRD §8.10, #309): the status mark, elapsed
/// time, distance and speed, the S05.3 mini-player's content, with speed the largest (Sketch "S22 -
/// Live Activity"). Display only. The expanded Dynamic Island shows it too (#310).
///
/// Compiled into the app, so it can be snapshot-tested, and into the `CyclometerWidgets`
/// extension, which draws it. It has no margins of its own: `RideLiveActivity` sets them for the
/// Lock Screen and for the expanded Dynamic Island, which shows it too (#310). The card behind
/// it, `card(colorScheme:isLuminanceReduced:)`, is the activity's background tint,
/// `RideLiveActivity`'s job, since a view can't draw the Lock Screen's own background.
struct RideLockScreenView: View {
    /// `cyBgPrimary` at `Opacity.liveActivityCard`: WCAG AA over any wallpaper
    /// (`LiveActivityContrastTests`). Dark on the Always-On display whatever the appearance. With
    /// no tint there, iOS draws a light glass of its own, and the units all but vanished on it
    /// (seen on the simulator, #309).
    nonisolated static func card(colorScheme: ColorScheme, isLuminanceReduced: Bool) -> Color {
        var environment = EnvironmentValues()
        environment.colorScheme = isLuminanceReduced ? .dark : colorScheme
        return Color(Color.cyBgPrimary.resolve(in: environment)).opacity(Opacity.liveActivityCard)
    }

    let state: RideActivityAttributes.ContentState
    let units: UnitSystem
    /// `ActivityViewContext.isStale`: the app stopped updating, so the values may be old.
    let isStale: Bool
    /// Distance's unit under it on the Lock Screen (Sketch's `small-hero`); beside it in the
    /// expanded Dynamic Island (`small-hero-h`, #310). Beside it only while the row fits: Sketch's
    /// values do, but a metric or long ride runs 8–17pt over the island, so the unit drops under
    /// distance rather than truncating speed (asked).
    var distanceLayout: HeroUnitAlignment = .vertical

    /// Speed's decimals: one, as everywhere, unless the row still doesn't fit with distance's unit
    /// under it. Past 9 h the timer's slot is "44:44:44", and a metric long ride is then ~13pt over
    /// the island and the card alike; so is a 393pt phone's island at 4:44:44 (#310 review, asked).
    private enum SpeedDecimals: Int { case tenths = 1, whole = 0 }

    @Environment(\.isLuminanceReduced) private var isLuminanceReduced
    @Environment(\.colorScheme) private var colorScheme

    private var valueColor: Color { isStale ? .cyTextSecondary : .cyTextPrimary }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            HStack(spacing: Spacing.md) {
                RideStatusMark(state: state)
                    .frame(width: Spacing.xxxl, height: Spacing.xxxl)

                ViewThatFits(in: .horizontal) {
                    metrics(distanceLayout)
                    if distanceLayout != .vertical {
                        metrics(.vertical)
                    }
                    metrics(.vertical, speed: .whole)
                }
                .foregroundStyle(.cyTextSecondary)   // the units
            }

            if isStale {
                Text("Reconnecting…")
                    .font(.caption)
                    .foregroundStyle(.cyTextSecondary)
            }
        }
        // The Always-On display's card is always dark, so the text is white on it.
        .environment(\.colorScheme, isLuminanceReduced ? .dark : colorScheme)
    }

    /// Time, distance and speed. First baselines: with distance's unit under it, its last baseline
    /// is the unit's.
    private func metrics(_ layout: HeroUnitAlignment, speed decimals: SpeedDecimals = .tenths) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.md) {
            // On the Lock Screen a `Text(timerInterval:)` takes far more width than it shows,
            // pushing distance across the card (seen on the simulator). It's laid out as h:mm:ss
            // instead, Sketch's slot, so nothing moves at the hour either.
            HeroNumber(ElapsedTime.widest(state), unit: "")
                .heroNumberSize(.small)
                .hidden()
                .overlay(alignment: .leading) {
                    HeroNumber(ElapsedTime.text(state), unit: "")
                        .heroNumberSize(.small)
                        .valueColor(valueColor)
                }
            HeroNumber(units.distance(fromMeters: state.distanceMeters), unit: units.distanceLabel)
                .heroNumberSize(.small)
                .layout(layout)
                .valueColor(valueColor)
            Spacer(minLength: 0)
            HeroNumber(units.speed(fromMPS: state.speedMPS), decimals: decimals.rawValue, unit: units.speedLabel)
                .heroNumberSize(.medium)
                .valueColor(valueColor)
        }
    }
}

/// The pause icon while paused; otherwise the mini-player's route ring, or the app's rider glyph
/// with no route (Sketch "S22 - Dynamic Island", #310). Also the Dynamic Island's compact leading
/// and minimal presentations, where it's too small for the ring's percentage.
struct RideStatusMark: View {
    let state: RideActivityAttributes.ContentState
    var showsPercent = true

    var body: some View {
        if state.status == .paused {
            // Sized to the mark, as the rider glyph is: a text style would grow with Dynamic Type
            // past the island's 26pt (#310 review, asked). It fills the mark, Sketch's circle.
            Image(systemName: "pause.circle.fill")
                .resizable()
                .scaledToFit()
                .foregroundStyle(.cyPrimary)
                // A state, not the symbol's "Pause", which sounds like a button.
                .accessibilityLabel("Paused")
        } else if let progress = state.routeProgress {
            OpenRingProgressView(progress: progress, showsPercent: showsPercent)
        } else {
            // Sized to the mark, not by font: the glyph is wider than a system symbol, and the
            // mark is 40pt on the Lock Screen but 26pt in the island.
            Image("cyclometer.rider")
                .resizable()
                .scaledToFit()
                .padding(Spacing.xs)
                .foregroundStyle(.cyPrimary)
                // The minimal island shows nothing else, so the mark has to say something.
                .accessibilityLabel("Riding")
        }
    }
}

/// The status mark in the Dynamic Island's compact leading and minimal presentations (#310):
/// Sketch's 26pt, too small for the ring's percentage.
struct RideIslandStatusMark: View {
    let state: RideActivityAttributes.ContentState

    var body: some View {
        RideStatusMark(state: state, showsPercent: false)
            .frame(width: Spacing.islandStatusMark, height: Spacing.islandStatusMark)
    }
}

/// The Dynamic Island's compact trailing side (#310): the speed alone, without its unit. Sketch's
/// SF Pro Medium 18, as the nearest text style, `.body` medium. System type, not `HeroNumber`: D-DIN's
/// smallest hero is 34pt, twice the island. Dims when stale, as the Lock Screen's values do.
struct RideIslandSpeed: View {
    let state: RideActivityAttributes.ContentState
    let units: UnitSystem
    let isStale: Bool

    var body: some View {
        Text(units.speed(fromMPS: state.speedMPS), format: .number.precision(.fractionLength(0)))
            .font(.body.weight(.medium))
            .monospacedDigit()
            .foregroundStyle(isStale ? .cyTextSecondary : .cyTextPrimary)
            // The unit isn't shown, so it's spoken, to the whole number shown; so is the Lock
            // Screen's "Reconnecting…".
            .accessibilityLabel("Speed, \(units.spokenSpeed(fromMPS: state.speedMPS, fractionLength: 0))")
            .accessibilityValue(isStale ? "Reconnecting" : "")
    }
}

/// The Live Activity's `.small` family (#712): the Apple Watch Smart Stack, and the CarPlay Home
/// Screen, which draws the same family. Without it both showed the island's compact views. The
/// Lock Screen's content in two rows, since its one row doesn't fit the tile: the status mark and
/// speed, the largest as on the Lock Screen, then elapsed time and distance. Those two are system
/// type, as `RideIslandSpeed` is: D-DIN's smallest hero is too tall for a second row here.
///
/// No margins of its own, like `RideLockScreenView`; `RideLiveActivity` pads it.
struct RideSmallActivityView: View {
    let state: RideActivityAttributes.ContentState
    let units: UnitSystem
    /// `ActivityViewContext.isStale`, or a Watch that isn't receiving the phone's updates
    /// (`isActivityUpdateReduced`): either way the values may be old. Too small for
    /// "Reconnecting…", so the values dim and VoiceOver says it, as in the compact island.
    let isStale: Bool

    private var valueColor: Color { isStale ? .cyTextSecondary : .cyTextPrimary }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            HStack(alignment: .center, spacing: Spacing.sm) {
                RideStatusMark(state: state, showsPercent: false)
                    .frame(width: Spacing.islandStatusMark, height: Spacing.islandStatusMark)
                Spacer(minLength: 0)
                ViewThatFits(in: .horizontal) {
                    speed(decimals: 1)
                    speed(decimals: 0)
                }
            }
            // A long metric ride ("44:44:44", "125.3 km") or a larger text size is wider than
            // the tile: the row steps down a text style rather than cut either value.
            ViewThatFits(in: .horizontal) {
                timeAndDistance(.body)
                timeAndDistance(.subheadline)
                // A 9 h+ metric ride at the cap ("44:44:44", "125.3 km") overruns every text style:
                // the smallest is ~17pt there and the row fits ~15pt. So the last step shrinks.
                timeAndDistance(.footnote, minimumScale: Self.lastStepMinimumScale)
            }
            .accessibilityElement(children: .combine)
        }
        // The tile is a fixed size the system gives us, so it can't grow with the text the way a
        // dashboard can. Past XXX Large, speed's digits ran into the time row and even `.footnote`
        // cut the values (#712 review). The cap holds the digits too, unlike #499's dashboard.
        .dynamicTypeSize(...DynamicTypeSize.cyCaptionMax)
    }

    /// How far the last step may shrink before it cuts: footnote's ~19pt at the cap to ~13pt, under
    /// the ~15pt the widest row needs.
    private static let lastStepMinimumScale: CGFloat = 0.7

    private func timeAndDistance(_ style: Font.TextStyle, minimumScale: CGFloat = 1) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.sm) {
            // A timer takes far more width than it shows (#309), so it's laid over its widest
            // slot, as on the Lock Screen.
            Text(verbatim: ElapsedTime.widest(state))
                .hidden()
                .overlay(alignment: .leading) {
                    ElapsedTime.text(state).foregroundStyle(valueColor)
                }
            Spacer(minLength: 0)
            distance
                .accessibilityLabel(units.spokenDistance(fromMeters: state.distanceMeters))
        }
        .font(.system(style).weight(.medium))
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(minimumScale)
    }

    /// Distance with its unit after it, on one baseline. The unit is `HeroNumber`'s: footnote,
    /// secondary, so it matches speed's.
    private var distance: Text {
        let value = Text(units.distance(fromMeters: state.distanceMeters),
                         format: .number.precision(.fractionLength(1)))
            .foregroundStyle(valueColor)
        let unit = Text(verbatim: units.distanceLabel)
            .font(.footnote)
            .foregroundStyle(.cyTextSecondary)
        return Text("\(value) \(unit)")
    }

    private func speed(decimals: Int) -> some View {
        HeroNumber(units.speed(fromMPS: state.speedMPS), decimals: decimals, unit: units.speedLabel)
            .heroNumberSize(.small)
            .valueColor(valueColor)
            .foregroundStyle(.cyTextSecondary)   // the unit
            .accessibilityElement(children: .combine)
            .accessibilityValue(isStale ? "Reconnecting" : "")
    }
}

/// The ride's elapsed time: counts up from `startDate` on its own while riding, frozen while
/// paused. One timer for both, so the frozen value is formatted exactly as the running one.
enum ElapsedTime {
    /// The slot the timer is laid out in, as wide as any time it could show next. D-DIN's digits
    /// are proportional, with no tabular figures, and "4" is the widest. Two-digit hours from 9 h
    /// in, ahead of the tenth, since the timer ticks between updates.
    static func widest(_ state: RideActivityAttributes.ContentState) -> String {
        let elapsed = state.status == .paused
            ? state.pausedElapsed ?? 0
            : Date.now.timeIntervalSince(state.startDate)
        return elapsed < 9 * 3_600 ? "4:44:44" : "44:44:44"
    }

    static func text(_ state: RideActivityAttributes.ContentState) -> Text {
        let pauseTime = state.status == .paused
            ? state.pausedElapsed.map { state.startDate.addingTimeInterval($0) }
            : nil
        return Text(timerInterval: state.startDate...Date.distantFuture, pauseTime: pauseTime,
                    countsDown: false)
    }
}

// MARK: - Previews

// The views alone, for the states the Live Activity canvas can't produce (stale, the Always-On
// display). `RideLiveActivity`'s previews show them in the system's presentations.
private extension RideActivityAttributes.ContentState {
    static func preview(status: RideStatus = .riding, routeProgress: Double? = 0.42) -> Self {
        let elapsed: TimeInterval = 5_674
        return Self(status: status, startDate: .now.addingTimeInterval(-elapsed),
                    pausedElapsed: status == .paused ? elapsed : nil,
                    speedMPS: status == .paused ? 0 : 7.89, distanceMeters: 25_270,
                    routeProgress: routeProgress)
    }
}

private struct LockScreenPreview: View {
    var state = RideActivityAttributes.ContentState.preview()
    var isStale = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    var body: some View {
        RideLockScreenView(state: state, units: .imperial, isStale: isStale)
            .padding(Spacing.lg)
            .background(RideLockScreenView.card(colorScheme: colorScheme, isLuminanceReduced: isLuminanceReduced))
            .padding()
            .background(Color.blue)
    }
}

/// The island's views on its black, in the dark scheme, as `RideLiveActivity` draws them.
private struct IslandPreview: View {
    var state = RideActivityAttributes.ContentState.preview()
    var units = UnitSystem.imperial
    var isStale = false

    var body: some View {
        VStack(spacing: Spacing.lg) {
            HStack {
                RideIslandStatusMark(state: state)
                Spacer()
                RideIslandSpeed(state: state, units: units, isStale: isStale)
            }
            .padding(.horizontal, Spacing.sm)
            .frame(width: 200, height: Spacing.dynamicIsland)
            .background(.black, in: .capsule)

            RideLockScreenView(state: state, units: units, isStale: isStale, distanceLayout: .horizontal)
                .padding(Spacing.lg)
                .background(.black, in: .rect(cornerRadius: Spacing.xl))
        }
        .environment(\.colorScheme, .dark)
        .padding()
    }
}

/// The Watch's Smart Stack tile (#712): the small family on black, as the Watch draws it.
private struct SmallPreview: View {
    var state = RideActivityAttributes.ContentState.preview()
    var units = UnitSystem.imperial
    var isStale = false

    var body: some View {
        RideSmallActivityView(state: state, units: units, isStale: isStale)
            .padding(Spacing.sm)
            .frame(width: 170, alignment: .leading)
            .background(.black, in: .rect(cornerRadius: Spacing.cornerLg))
            .environment(\.colorScheme, .dark)
            .padding()
    }
}

#Preview("Lock Screen route") { LockScreenPreview() }
#Preview("Lock Screen no route") { LockScreenPreview(state: .preview(routeProgress: nil)) }
#Preview("Lock Screen paused") { LockScreenPreview(state: .preview(status: .paused)) }
#Preview("Lock Screen stale") { LockScreenPreview(isStale: true) }
#Preview("Lock Screen dark") { LockScreenPreview().preferredColorScheme(.dark) }
#Preview("Lock Screen Always-On") { LockScreenPreview().environment(\.isLuminanceReduced, true) }

#Preview("Island route") { IslandPreview() }
#Preview("Island no route") { IslandPreview(state: .preview(routeProgress: nil)) }
#Preview("Island paused") { IslandPreview(state: .preview(status: .paused)) }
#Preview("Island stale") { IslandPreview(isStale: true) }
// Metric is wider than the island with the unit inline, so distance's unit drops under it.
#Preview("Island metric") { IslandPreview(units: .metric) }

#Preview("Small route") { SmallPreview() }
#Preview("Small no route") { SmallPreview(state: .preview(routeProgress: nil)) }
#Preview("Small paused") { SmallPreview(state: .preview(status: .paused)) }
#Preview("Small stale") { SmallPreview(isStale: true) }
#Preview("Small metric") { SmallPreview(units: .metric) }
