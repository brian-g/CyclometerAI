import SwiftUI

/// Strava's "Powered by Strava" mark, as its brand guidelines ask under anything read from the
/// API: centred, inset from the sides. S12.1 and S15.1 (#633) put it under their content.
struct PoweredByStravaFooter: View {
    var body: some View {
        Image(.stravaPoweredBy)
            .resizable()
            .scaledToFit()
            .padding(.horizontal, Spacing.xl)
            .frame(maxWidth: .infinity)
            .accessibilityLabel("Powered by Strava")
    }
}

// MARK: - Previews

#Preview("Light") {
    List {
        Section {
            PoweredByStravaFooter()
        }
        .listRowBackground(Color.clear)
    }
}

#Preview("Dark") {
    List {
        Section {
            PoweredByStravaFooter()
        }
        .listRowBackground(Color.clear)
    }
    .preferredColorScheme(.dark)
}
