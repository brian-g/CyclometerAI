import SwiftUI

extension View {
    /// The current zone's colour as a bar down a widget's leading edge: W4's heart-rate zone, and
    /// W5's cadence zone (#745). Applied after the card's background, so it draws over it. Nil, for
    /// no reading or no zone, draws no bar; as an overlay, the card's content doesn't move.
    func zoneBorder(_ color: Color?) -> some View {
        overlay(alignment: .leading) {
            if let color {
                Rectangle()
                    .fill(color)
                    .frame(width: Spacing.zoneBorderWidth)
            }
        }
    }
}

// MARK: - Previews

#Preview("Each zone and none") {
    VStack(spacing: Spacing.xs) {
        ForEach(0...5, id: \.self) { zone in
            Color.cyBgSecondary
                .frame(width: 196, height: 48)
                .zoneBorder(zone > 0 ? .hrZone(zone) : nil)
        }
    }
}
