import SwiftUI

/// The trial's last ten days, pinned under S14's title (UX.md §S14, #789). A tap opens the paywall;
/// the × puts it away for good.
struct TrialBanner: View {
    let daysLeft: Int
    /// The App Store's price, nil until it answers: never a written-in one.
    let price: String?
    let onUnlock: () -> Void
    let onDismiss: () -> Void

    private var title: String {
        let ending = daysLeft == 1 ? "Trial ends in 1 day" : "Trial ends in \(daysLeft) days"
        return price.map { "\(ending) — Unlock for \($0)" } ?? "\(ending) — Unlock Acme Ride"
    }

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onUnlock) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, minHeight: Spacing.mapControl, alignment: .leading)
                    .contentShape(Rectangle())
            }
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.cyTextSecondary)
                    .frame(width: Spacing.mapControl, height: Spacing.mapControl)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Dismiss")
        }
        .buttonStyle(.plain)
        // Not the brand green: at this size it's under AA on a light background.
        .foregroundStyle(Color.cyTextPrimary)
        .padding(.leading, Spacing.lg)
        .background(Color.cyBgSecondary, in: RoundedRectangle(cornerRadius: Spacing.cornerMd))
        .padding(.horizontal, Spacing.lg)
        .padding(.vertical, Spacing.xs)
    }
}

// MARK: - Previews

#Preview("States") {
    VStack {
        TrialBanner(daysLeft: 10, price: "$9.99", onUnlock: {}, onDismiss: {})
        TrialBanner(daysLeft: 1, price: "$9.99", onUnlock: {}, onDismiss: {})
        TrialBanner(daysLeft: 10, price: nil, onUnlock: {}, onDismiss: {})
        TrialBanner(daysLeft: 10, price: "$9.99", onUnlock: {}, onDismiss: {})
            .dynamicTypeSize(.accessibility3)
        TrialBanner(daysLeft: 10, price: "$9.99", onUnlock: {}, onDismiss: {})
            .background(Color.cyBgPrimary)
            .environment(\.colorScheme, .dark)
    }
}
