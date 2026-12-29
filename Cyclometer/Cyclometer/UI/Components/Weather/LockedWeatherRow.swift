import SwiftUI

/// The Weather section's one row while the app is Free (#792): S05.1's and S20's. A tap opens the
/// paywall.
struct LockedWeatherRow: View {
    let onUnlock: () -> Void

    var body: some View {
        Button(action: onUnlock) {
            HStack {
                Text("Unlock to use")
                Spacer()
                Image(systemName: "lock")
                    .accessibilityHidden(true)
            }
            .foregroundStyle(Color.cyTextSecondary)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Weather, Unlock to use")
    }
}

// MARK: - Previews

#Preview("Light") {
    List {
        Section("Weather") { LockedWeatherRow {} }
    }
}

#Preview("Dark") {
    List {
        Section("Weather") { LockedWeatherRow {} }
    }
    .preferredColorScheme(.dark)
}
