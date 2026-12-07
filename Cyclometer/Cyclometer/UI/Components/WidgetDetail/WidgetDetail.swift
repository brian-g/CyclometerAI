import ComposableArchitecture
import SwiftUI

/// Tap anywhere on a widget to open its detail sheet (UX.md §S05: "Tapping any widget opens a
/// detail sheet"). The one place a widget's tap is handled, so S07 edit mode (#141) adds its gate
/// here rather than in every widget.
///
/// It is also the widget's VoiceOver element (#361): one button reading `label` and `value`, whose
/// double-tap opens the same sheet. The modifier groups the children itself, so the button trait
/// never lands on each of a widget's texts, and taking the words as parameters means no widget can
/// adopt the tap without saying what VoiceOver reads.
///
/// The detail closure runs only when the sheet presents. That only keeps data off the dashboard's
/// hot path if the widget also takes it lazily, as `CadenceWidget`'s `detail:` does.
/// Detents belong to the detail content, not to this modifier.
///
/// The closure is called in the presented `WidgetDetailContent`'s own `body`, so the state it reads
/// invalidates the open sheet directly. Called in the `.sheet` builder instead, a change re-ran the
/// builder but now and then never reached the open sheet, which stayed stale until the card behind
/// it redrew (#144, #389).
private struct WidgetDetailModifier<Detail: View>: ViewModifier {
    let label: String
    let value: String
    @ViewBuilder let detail: () -> Detail
    @State private var isPresented = false

    @Environment(\.isEditingDashboard) private var isEditingDashboard
    @Environment(\.widgetDetailPresentation) private var reportPresentation

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            // S07: in edit mode a tap belongs to the edit controls, never the detail sheet.
            .onTapGesture { present() }
            .sheet(isPresented: $isPresented) { WidgetDetailContent(detail: detail) }
            .onChange(of: isPresented) { _, isPresented in reportPresentation(isPresented) }
            // A widget torn down with its sheet up must still report (a Spotlight result did that
            // before #696, which now leaves the dashboard up over a sheet). Unreported, the dashboard
            // would go on thinking a sheet is up and ignore End Ride's intent while it's open, for
            // the rest of the ride.
            .onDisappear { if isPresented { reportPresentation(false) } }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityValue(value)
            .accessibilityAction { present() }
            // Not a button while editing: the tap does nothing then. Removed rather than just not
            // added, because SwiftUI infers the trait from the tap gesture and the action.
            .accessibilityAddTraits(isEditingDashboard ? [] : .isButton)
            .accessibilityRemoveTraits(isEditingDashboard ? .isButton : [])
    }

    private func present() {
        if !isEditingDashboard { isPresented = true }
    }
}

/// The presented sheet, which builds `detail` in its own `body` (see `WidgetDetailModifier`).
private struct WidgetDetailContent<Detail: View>: View {
    let detail: () -> Detail

    var body: some View { detail() }
}

/// Tells the dashboard a widget's detail sheet opened or closed (#691). The sheet is the widget's
/// own state, but the dashboard needs to know it's up: End Ride's Finish alert can't show over it.
/// Holds the store rather than a closure, so the environment compares it by identity and the
/// widgets reading it don't redraw on every dashboard update.
struct WidgetDetailPresentationReporter {
    var store: StoreOf<ActiveRideFeature>?

    @MainActor func callAsFunction(_ isPresented: Bool) {
        store?.send(.widgetDetailPresentationChanged(isPresented))
    }
}

extension EnvironmentValues {
    /// Whether the dashboard is in S07 edit mode (#141). Set by `RideDashboardView`.
    @Entry var isEditingDashboard = false
    /// Set by `RideDashboardView` (#691). Elsewhere a detail sheet tells no one.
    @Entry var widgetDetailPresentation = WidgetDetailPresentationReporter()
}

extension View {
    /// Opens `detail` on a tap, and makes the widget one VoiceOver button reading `label` (its title)
    /// and `value` (what the card currently shows, in words).
    func widgetDetail<Detail: View>(
        label: String,
        value: String = "",
        @ViewBuilder _ detail: @escaping () -> Detail
    ) -> some View {
        modifier(WidgetDetailModifier(label: label, value: value, detail: detail))
    }
}
