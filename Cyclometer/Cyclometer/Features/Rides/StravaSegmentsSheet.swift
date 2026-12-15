import ComposableArchitecture
import SwiftUI

/// S15.1 — the ride's Strava segment efforts (#633, UX §S15.1), as Design.sketch — S15.1 - Strava
/// Segment Sheet draws it: one row per effort in ride order, "Powered by Strava" under them. A row
/// opens the segment on Strava. Pull to refresh fetches the efforts again.
struct StravaSegmentsSheet: View {
    let store: StoreOf<StravaSegmentsFeature>
    let unitSystem: UnitSystem

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(store.efforts, id: \.effortID) { effort in
                        Button {
                            store.send(.segmentTapped(segmentID: effort.segmentID))
                        } label: {
                            StravaSegmentEffortRow(effort: effort, unitSystem: unitSystem)
                        }
                        .foregroundStyle(Color.cyTextPrimary)
                    }
                }
                Section {
                    PoweredByStravaFooter()
                }
                .listRowBackground(Color.clear)
            }
            .refreshable { await store.send(.refresh).finish() }
            .navigationTitle("Strava Segments")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseButton()
        }
        .presentationDetents([.medium, .large])
    }
}

/// One effort: the segment's name over its distance and average grade; trailing, the PR medal over
/// the KOM/QOM rank, each a solid symbol and a rank badge, then the elapsed time as a small hero and a chevron
/// (#633).
struct StravaSegmentEffortRow: View {
    let effort: StravaSegmentEffort
    let unitSystem: UnitSystem

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.sm) {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(effort.name)
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(Color.cyTextSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // The PR medal over the KOM/QOM rank, each on its own line (Brian, #633).
            if effort.prMedalRank != nil || effort.leaderboardRank != nil {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    if let rank = effort.prMedalRank {
                        RankBadge(systemImage: "medal.fill", rank: rank, tint: .medal(rank: rank), onTint: .cyMedalOn)
                    }
                    if let rank = effort.leaderboardRank {
                        RankBadge(systemImage: "crown.fill", rank: rank, tint: .cyTextSecondary, onTint: .cyTextInverted)
                    }
                }
            }
            // A small hero (Brian, #633), in Strava's form as Sketch draws it: "2:35", "13:34",
            // "1:02:05", minutes unpadded.
            HeroNumber(elapsed, unit: "")
                .heroNumberSize(.small)
            _DisclosureIndicator()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(effort.name)
        .accessibilityValue(spokenValue)
        .accessibilityHint("Opens the segment on Strava")
    }

    private var elapsed: String {
        Duration.seconds(effort.elapsedSeconds).formatted(.time(pattern: effort.elapsedSeconds >= 3_600
            ? .hourMinuteSecond : .minuteSecond))
    }

    private var distance: String {
        unitSystem.distance(fromMeters: effort.distanceMeters).formatted(.number.precision(.fractionLength(1)))
            + " " + unitSystem.distanceLabel
    }

    private var grade: String {
        (effort.averageGradePercent / 100).formatted(.percent.precision(.fractionLength(1)))
    }

    private var subtitle: String { "\(distance) · \(grade)" }

    private var spokenValue: String {
        var parts: [String] = []
        if let rank = effort.prMedalRank { parts.append(String(localized: "PR rank \(rank)")) }
        if let rank = effort.leaderboardRank { parts.append(String(localized: "Leaderboard rank \(rank)")) }
        parts.append(effort.elapsedSeconds.spokenElapsed)
        parts.append(unitSystem.spokenDistance(fromMeters: effort.distanceMeters))
        parts.append(String(localized: "\(grade) average grade"))
        return parts.formatted(.list(type: .and, width: .narrow))
    }
}

/// An award's solid symbol and its rank as a badge filled with the award's colour (Brian, #633):
/// the PR medal in gold, silver or bronze, the KOM/QOM crown in `cyTextSecondary`.
private struct RankBadge: View {
    let systemImage: String
    let rank: Int
    let tint: Color
    /// The rank's colour on the fill (colors.md, Strava medals).
    let onTint: Color

    var body: some View {
        // Tucked against the symbol and raised, so it sits high like a badge: its bottom edge on
        // the symbol's baseline, rather than its number on it (Brian, #633). The symbol keeps
        // the row's baseline.
        HStack(alignment: .firstTextBaseline, spacing: Spacing.rankBadgeGap) {
            Image(systemName: systemImage).foregroundStyle(tint)
            Text(rank.formatted())
                .font(.footnote.bold())
                .monospacedDigit()
                .foregroundStyle(onTint)
                .padding(.horizontal, Spacing.sm)
                .background(tint, in: .capsule)
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] }
        }
    }
}

// MARK: - Previews

@MainActor
private func sheetPreview(_ efforts: [StravaSegmentEffort], unit: UnitSystem = .imperial) -> some View {
    StravaSegmentsSheet(
        store: Store(initialState: StravaSegmentsFeature.State(
            rideId: UUID(), cache: StravaSegmentCache(efforts: efforts, fetchedAt: .now)
        )) {
            StravaSegmentsFeature()
        },
        unitSystem: unit
    )
}

#Preview("Efforts") {
    sheetPreview(StravaSegmentEffort.samples)
}

#Preview("Efforts — metric, dark") {
    sheetPreview(StravaSegmentEffort.samples, unit: .metric)
        .preferredColorScheme(.dark)
}
