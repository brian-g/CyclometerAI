import SwiftUI

/// S15's Strava Segments row (#633, UX §S15), as Design.sketch — S15 - Ride Detail (Alternative)
/// draws it: "Strava Segments" with the ride's PR medals under it, the number of segments and a
/// chevron. Opens S15.1. The first row of the card that ends with Synced To.
///
/// While Strava hasn't matched the segments yet, a line under the title says so, and the row has
/// nothing to open.
struct StravaSegmentsRow: View {
    /// The listed efforts: hidden ones left out.
    let count: Int
    /// The PR ranks (1–3), in ride order.
    let prRanks: [Int]
    var isProcessing = false
    let tap: () -> Void

    /// Medals drawn before the "…" (UX §S15).
    static let maxMedals = 5

    var body: some View {
        // A `Button` with the system's disclosure chevron, as the Vehicle Passes row (#660).
        Button(action: tap) {
            HStack {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text("Strava Segments")
                    if isProcessing {
                        Text("Segments appear once Strava has processed the ride")
                            .font(.footnote)
                            .foregroundStyle(Color.cyTextSecondary)
                    } else if !prRanks.isEmpty {
                        MedalStrip(ranks: prRanks)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !isProcessing {
                    Text(count.formatted())
                        .monospacedDigit()
                        .foregroundStyle(Color.cyTextSecondary)
                    _DisclosureIndicator()
                }
            }
        }
        .foregroundStyle(Color.cyTextPrimary)
        .disabled(isProcessing)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Strava Segments")
        .accessibilityValue(accessibilityValue)
    }

    private var accessibilityValue: Text {
        if isProcessing { return Text("Segments appear once Strava has processed the ride") }
        return Text("^[\(count) segment](inflect: true), ^[\(prRanks.count) PR](inflect: true)")
    }
}

/// One `medal.fill` per PR, tinted by rank, up to `StravaSegmentsRow.maxMedals`, then "…".
private struct MedalStrip: View {
    let ranks: [Int]

    var body: some View {
        HStack(spacing: Spacing.xs) {
            ForEach(Array(ranks.prefix(StravaSegmentsRow.maxMedals).enumerated()), id: \.offset) { _, rank in
                Image(systemName: "medal.fill")
                    .foregroundStyle(Color.medal(rank: rank))
            }
            if ranks.count > StravaSegmentsRow.maxMedals {
                Text("…").foregroundStyle(Color.cyTextSecondary)
            }
        }
        .font(.footnote)
    }
}

// MARK: - Previews

@MainActor
private func rowPreview(count: Int, prRanks: [Int], isProcessing: Bool = false) -> some View {
    List {
        Section {
            StravaSegmentsRow(count: count, prRanks: prRanks, isProcessing: isProcessing) {}
        }
    }
}

#Preview("PRs") {
    rowPreview(count: 15, prRanks: [1, 2, 3, 2])
}

#Preview("More than five PRs") {
    rowPreview(count: 49, prRanks: [1, 1, 2, 3, 2, 1, 3])
}

#Preview("No PRs") {
    rowPreview(count: 6, prRanks: [])
}

#Preview("Processing") {
    rowPreview(count: 0, prRanks: [], isProcessing: true)
}

#Preview("PRs — dark") {
    rowPreview(count: 15, prRanks: [1, 2, 3, 2])
        .preferredColorScheme(.dark)
}
