import SwiftUI

// MARK: - Zone Dot

/// A zone's colour as a small dot, keying a row or reading to the chart's band and donut's slice.
/// Every zone key in the app is this dot, never a square (#768).
struct ZoneDot: View {
    let color: Color

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: Spacing.zoneDot, height: Spacing.zoneDot)
    }
}

// MARK: - Previews

private struct ZoneDotPreview: View {
    var body: some View {
        HStack(spacing: Spacing.sm) {
            ForEach(1...5, id: \.self) { ZoneDot(color: .hrZone($0)) }
        }
        .padding()
    }
}

#Preview("HR zones") {
    ZoneDotPreview()
}

#Preview("HR zones — Dark") {
    ZoneDotPreview()
        .preferredColorScheme(.dark)
}
