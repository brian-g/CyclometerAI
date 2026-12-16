import XCTest
import SnapshotTesting
import SwiftUI
@testable import Cyclometer

/// S15's Strava Segments row (#633) above Synced To, ending the Summary card (Brian, #633): the PR
/// medals, more than five, the processing line, and no PRs.
///
/// The Summary card alone, in an inset-grouped list as S15 draws it. Synced To's own states are
/// `RideDetailSyncedToSnapshotTests`'.
///
/// Skipped in CI along with the other snapshot suites (see `.github/workflows/tests.yml`).
@MainActor
final class RideDetailStravaSegmentsSnapshotTests: XCTestCase {

    private let device = ViewImageConfig(
        safeArea: .zero,
        size: CGSize(width: 402, height: 400),
        traits: UITraitCollection { traits in
            traits.horizontalSizeClass = .compact
            traits.verticalSizeClass = .regular
            traits.displayScale = 3
        }
    )

    private static let syncedTo = RideDetailFeature.SyncedTo(
        capsules: [.init(destination: .appleHealth, isSent: true), .init(destination: .service(.strava), isSent: true)],
        status: nil
    )

    private static let stats = RideStats(
        averageSpeedMPS: 7.2, maxSpeedMPS: 12.4, vehiclePassCount: 4, averageHeartRateBPM: 142,
        ascentMeters: 412, descentMeters: 398, movingSeconds: 7_100
    )

    private func card(count: Int, prRanks: [Int], isProcessing: Bool = false) -> some View {
        List {
            RideSummarySection(stats: Self.stats, unit: .imperial, hasTrailingRows: true) { passes in
                LabeledContent("Vehicle Passes", value: passes.formatted())
            } trailingRows: {
                StravaSegmentsRow(count: count, prRanks: prRanks, isProcessing: isProcessing) {}
                SyncedToRow(syncedTo: Self.syncedTo, tap: { _ in }, retry: {})
            }
        }
        .tint(Color.cyPrimary)
    }

    private func assertBothSchemes(
        _ view: some View,
        named name: String,
        file: StaticString = #filePath,
        testName: String = #function,
        line: UInt = #line
    ) {
        assertSnapshot(
            of: UIHostingController(rootView: view.preferredColorScheme(.light)),
            as: .image(on: device, traits: .snapshot(.light)),
            named: "\(name)-light", file: file, testName: testName, line: line
        )
        assertSnapshot(
            of: UIHostingController(rootView: view.preferredColorScheme(.dark)),
            as: .image(on: device, traits: .snapshot(.dark)),
            named: "\(name)-dark", file: file, testName: testName, line: line
        )
    }

    // MARK: Tests
    //
    // Named for this screen — reference PNGs are flat in the test bundle.

    /// Four PRs, gold to bronze, as Sketch draws the row.
    func testRideDetailStravaSegmentsMedals() {
        assertBothSchemes(card(count: 15, prRanks: [1, 2, 3, 2]), named: "medals")
    }

    /// Seven PRs: five medals, then "…".
    func testRideDetailStravaSegmentsMoreThanFive() {
        assertBothSchemes(card(count: 49, prRanks: [1, 1, 2, 3, 2, 1, 3]), named: "moreThanFive")
    }

    /// Segments but no PRs: the title alone.
    func testRideDetailStravaSegmentsNoPRs() {
        assertBothSchemes(card(count: 6, prRanks: []), named: "noPRs")
    }

    /// Strava hasn't matched the segments yet.
    func testRideDetailStravaSegmentsProcessing() {
        assertBothSchemes(card(count: 0, prRanks: [], isProcessing: true), named: "processing")
    }
}
