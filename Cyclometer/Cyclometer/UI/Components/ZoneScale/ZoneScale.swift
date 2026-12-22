import SwiftUI

/// Five zones as one bar in their colours, each segment as wide as its zone (#746), with each
/// zone's start under the join where it begins (#714): S12's HR Zones and Cadence Zones rows.
///
/// `widths` gives each zone's size in whole bpm or rpm, and the bar shares its width out by them.
/// A zone narrower than `Spacing.xs` is drawn at that, so it still shows its colour.
///
/// `boundaries` reads left to right: the first zone's start under the bar's leading edge, each
/// later zone's start under its join, then the last zone's end under the trailing edge, if it has
/// one (cadence's Sprint is open-ended). Labels too close to fit move apart (`ZoneScaleGeometry`).
struct ZoneScale: View {
    let colors: [Color]
    let widths: [Double]
    let boundaries: [String]

    var body: some View {
        VStack(spacing: Spacing.xs) {
            ZoneScaleBar(widths: widths) {
                ForEach(colors.indices, id: \.self) { index in
                    Rectangle().fill(colors[index])
                }
            }
            .frame(height: Spacing.sm)
            .clipShape(Capsule())
            ZoneScaleLabels(widths: widths) {
                ForEach(boundaries.indices, id: \.self) { index in
                    Text(boundaries[index])
                }
            }
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(Color.cyTextSecondary)
            // Crowded labels move apart, but at the accessibility sizes six can't fit the bar's
            // width. The pages list every range at full size.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        }
        // The row reads the zones in words; the bar alone says nothing.
        .accessibilityHidden(true)
    }
}

/// The bar's and the labels' geometry, apart from SwiftUI so it can be tested (#746).
enum ZoneScaleGeometry {
    /// The hairline between two segments.
    static let gap = Spacing.strokeHairline
    /// The narrowest a segment is drawn, so a zone a few bpm wide still shows its colour.
    static let minimumSegment = Spacing.xs
    /// The least space between two labels' text.
    static let labelGap = Spacing.xs

    /// Each segment's span across `totalWidth`, leading to trailing, sized by `widths` less the
    /// hairlines between them. A segment that would be narrower than `minimumSegment` is drawn at
    /// that, and the rest share what is left. Zero or negative widths count as zero; if all are,
    /// the segments are equal.
    static func segments(widths: [Double], totalWidth: CGFloat) -> [ClosedRange<CGFloat>] {
        guard !widths.isEmpty else { return [] }
        let available = max(0, totalWidth - gap * CGFloat(widths.count - 1))
        var weights = widths.map { max(0, $0) }
        if weights.allSatisfy({ $0 == 0 }) { weights = weights.map { _ in 1 } }
        let floor = min(minimumSegment, available / CGFloat(weights.count))

        // Raising one segment to the floor shrinks the others, which can take another under it,
        // so repeat until none is newly raised.
        var raised = Set<Int>()
        var sizes = [CGFloat](repeating: floor, count: weights.count)
        while true {
            let free = weights.indices.filter { !raised.contains($0) }
            let freeWeight = free.reduce(0) { $0 + weights[$1] }
            let freeSpace = available - floor * CGFloat(raised.count)
            var newlyRaised = false
            for index in free {
                let size = freeWeight > 0 ? freeSpace * CGFloat(weights[index] / freeWeight) : 0
                if size < floor {
                    raised.insert(index)
                    newlyRaised = true
                }
                sizes[index] = max(size, floor)
            }
            if !newlyRaised { break }
        }

        var x: CGFloat = 0
        return sizes.map { size in
            defer { x += size + gap }
            return x...(x + size)
        }
    }

    /// Where each label sits under the bar: label `i` marks where segment `i` starts, and a label
    /// past the last segment marks the bar's trailing edge. The first label starts at the leading
    /// edge, a trailing-edge label ends at the trailing edge, and the rest centre on their joins.
    ///
    /// Labels that would come closer than `labelGap` move apart as one group, as near as they fit
    /// to where each wanted to be, and stay inside the bar. Returns each label's leading x.
    static func labelOrigins(segments: [ClosedRange<CGFloat>], labelWidths: [CGFloat],
                             totalWidth: CGFloat) -> [CGFloat] {
        let wanted: [CGFloat] = labelWidths.enumerated().map { index, width in
            switch index {
            case 0: 0
            case segments.count...: totalWidth - width
            default: segments[index].lowerBound - gap / 2 - width / 2
            }
        }

        // A run of labels placed side by side, `labelGap` apart: its first label's index, how
        // many it holds, and its leading x.
        struct Run {
            var first: Int
            var count: Int
            var x: CGFloat
        }
        func width(of run: Run) -> CGFloat {
            labelWidths[run.first..<(run.first + run.count)].reduce(0, +) + labelGap * CGFloat(run.count - 1)
        }
        // The x that puts the run's labels nearest, on average, to where they wanted to be, kept
        // inside the bar.
        func bestX(for run: Run) -> CGFloat {
            var offset: CGFloat = 0
            var total: CGFloat = 0
            for index in run.first..<(run.first + run.count) {
                total += wanted[index] - offset
                offset += labelWidths[index] + labelGap
            }
            return min(max(total / CGFloat(run.count), 0), max(totalWidth - width(of: run), 0))
        }

        var runs: [Run] = []
        for index in labelWidths.indices {
            var run = Run(first: index, count: 1, x: 0)
            run.x = bestX(for: run)
            runs.append(run)
            // Merge with the run before while they would overlap, since the merged run can move
            // back into the one before that.
            while runs.count > 1, let last = runs.last, let previous = runs.dropLast().last,
                  previous.x + width(of: previous) + labelGap > last.x {
                var merged = Run(first: previous.first, count: previous.count + last.count, x: 0)
                merged.x = bestX(for: merged)
                runs.removeLast(2)
                runs.append(merged)
            }
        }

        return runs.flatMap { run in
            var x = run.x
            return (run.first..<(run.first + run.count)).map { index in
                defer { x += labelWidths[index] + labelGap }
                return x
            }
        }
    }
}

/// Lays the bar's segments out by `ZoneScaleGeometry.segments`.
private struct ZoneScaleBar: Layout {
    let widths: [Double]

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: proposal.width ?? 0, height: proposal.height ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let segments = ZoneScaleGeometry.segments(widths: widths, totalWidth: bounds.width)
        for (subview, segment) in zip(subviews, segments) {
            subview.place(at: CGPoint(x: bounds.minX + segment.lowerBound, y: bounds.minY), anchor: .topLeading,
                          proposal: ProposedViewSize(width: segment.upperBound - segment.lowerBound,
                                                     height: bounds.height))
        }
    }
}

/// Lays the labels out by `ZoneScaleGeometry.labelOrigins`, under the segments the bar draws.
private struct ZoneScaleLabels: Layout {
    let widths: [Double]

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let height = subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0
        return CGSize(width: proposal.width ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let origins = ZoneScaleGeometry.labelOrigins(
            segments: ZoneScaleGeometry.segments(widths: widths, totalWidth: bounds.width),
            labelWidths: subviews.map { $0.sizeThatFits(.unspecified).width },
            totalWidth: bounds.width
        )
        for (subview, x) in zip(subviews, origins) {
            subview.place(at: CGPoint(x: bounds.minX + x, y: bounds.midY), anchor: .leading,
                          proposal: .unspecified)
        }
    }
}

// MARK: - Previews

#Preview("HR, default zones") {
    List {
        ZoneScale(colors: HeartRateZone.allCases.map { .hrZone($0.rawValue) },
                  widths: [78, 13, 13, 13, 14],
                  boundaries: ["60", "138", "151", "164", "177", "190"])
    }
}

#Preview("HR, a zone three bpm wide") {
    List {
        // Zone 3 is 124–126: its labels move apart.
        ZoneScale(colors: HeartRateZone.allCases.map { .hrZone($0.rawValue) },
                  widths: [66, 11, 3, 19, 12],
                  boundaries: ["47", "113", "124", "127", "146", "157"])
    }
}

#Preview("Cadence, open-ended Sprint") {
    List {
        ZoneScale(colors: CadenceZone.allCases.map(\.color),
                  widths: [10, 15, 10, 15, 15],
                  boundaries: ["60", "70", "85", "95", "110+"])
    }
}

#Preview("Dark") {
    List {
        ZoneScale(colors: HeartRateZone.allCases.map { .hrZone($0.rawValue) },
                  widths: [66, 11, 3, 19, 12],
                  boundaries: ["47", "113", "124", "127", "146", "157"])
        ZoneScale(colors: CadenceZone.allCases.map(\.color),
                  widths: [10, 15, 10, 15, 15],
                  boundaries: ["60", "70", "85", "95", "110+"])
    }
    .preferredColorScheme(.dark)
}
