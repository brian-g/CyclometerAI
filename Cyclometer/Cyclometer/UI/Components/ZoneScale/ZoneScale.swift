import SwiftUI

/// Five zones as one bar of equal segments in their colours, with each zone's start under the join
/// where it begins (#714): S12's HR Zones and Cadence Zones rows. The segments are equal, not to
/// scale, so a narrow zone still shows its colour.
///
/// `boundaries` reads left to right: the first zone's start under the bar's leading edge, each
/// later zone's start under its join, then the last zone's end under the trailing edge, if it has
/// one (cadence's Sprint is open-ended).
struct ZoneScale: View {
    let colors: [Color]
    let boundaries: [String]

    var body: some View {
        VStack(spacing: Spacing.xs) {
            HStack(spacing: Spacing.strokeHairline) {
                ForEach(colors.indices, id: \.self) { index in
                    Rectangle().fill(colors[index])
                }
            }
            .frame(height: Spacing.sm)
            .clipShape(Capsule())
            ZoneScaleLabels(segmentCount: colors.count) {
                ForEach(boundaries.indices, id: \.self) { index in
                    Text(boundaries[index])
                }
            }
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(Color.cyTextSecondary)
            // The labels sit at fixed points a fifth of the bar apart, so at the accessibility
            // sizes neighbours overlap. The pages list every range at full size.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        }
        // The row reads the zones in words; the bar alone says nothing.
        .accessibilityHidden(true)
    }
}

/// Places label `i` at `i / segmentCount` of the width: centred on its join, except the first,
/// which starts at the leading edge, and one at the trailing edge, which ends there.
private struct ZoneScaleLabels: Layout {
    let segmentCount: Int

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let height = subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0
        return CGSize(width: proposal.width ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (index, subview) in subviews.enumerated() {
            let x = bounds.minX + bounds.width * CGFloat(index) / CGFloat(segmentCount)
            let anchor: UnitPoint = switch index {
            case 0: .leading
            case segmentCount: .trailing
            default: .center
            }
            subview.place(at: CGPoint(x: x, y: bounds.midY), anchor: anchor, proposal: .unspecified)
        }
    }
}

// MARK: - Previews

#Preview("HR and cadence") {
    List {
        ZoneScale(colors: HeartRateZone.allCases.map { .hrZone($0.rawValue) },
                  boundaries: ["60", "138", "151", "164", "177", "190"])
        ZoneScale(colors: CadenceZone.allCases.map(\.color),
                  boundaries: ["60", "70", "85", "95", "110+"])
    }
}
