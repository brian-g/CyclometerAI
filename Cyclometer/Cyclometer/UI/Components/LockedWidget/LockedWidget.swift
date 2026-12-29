import SwiftUI

/// A dashboard widget the Free tier locks (#792, UX.md §W10): its title, a lock, and the way to the
/// paywall. Drawn in the widget's place, since a widget is never hidden from the rider's page.
///
/// One VoiceOver button, inert in edit mode, as `.widgetDetail` makes an unlocked widget.
struct LockedWidget: View {
    let title: String
    let onUnlock: () -> Void

    @Environment(\.isEditingDashboard) private var isEditingDashboard

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            WidgetLabel(title)
            Spacer(minLength: 0)
            HStack(spacing: Spacing.sm) {
                Image(systemName: "lock")
                    .font(.title3)
                Text("Unlock to use")
                    .font(.subheadline)
                    .minimumScaleFactor(0.8)
            }
            .lineLimit(1)
            .dynamicTypeSize(...DynamicTypeSize.cyCaptionMax)
            .foregroundStyle(Color.cyTextSecondary)
            Spacer(minLength: 0)
        }
        .padding(Spacing.sm)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(Color.cyBgSecondary)
        .contentShape(Rectangle())
        .onTapGesture { unlock() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue("Unlock to use")
        .accessibilityAction { unlock() }
        .accessibilityAddTraits(isEditingDashboard ? [] : .isButton)
        .accessibilityRemoveTraits(isEditingDashboard ? .isButton : [])
    }

    private func unlock() {
        if !isEditingDashboard { onUnlock() }
    }
}

// MARK: - Previews

#Preview("1×1") {
    LockedWidget(title: "Weather") {}
        .frame(width: 196, height: 96)
}

#Preview("2×1, dark") {
    LockedWidget(title: "Weather") {}
        .frame(width: 393, height: 96)
        .preferredColorScheme(.dark)
}
