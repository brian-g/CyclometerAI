import XCTest
import SnapshotTesting
import SwiftUI
import ComposableArchitecture
@testable import Cyclometer

/// S15.1 — Strava Segments (#633), as Design.sketch — S15.1 - Strava Segment Sheet draws it, with
/// #633's subtitle and ranks: a PR, a PR with a leaderboard rank, a leaderboard rank alone, a plain
/// effort, an hour-long one, and a name too long for one line. A hidden effort is in the cache and
/// must not draw.
///
/// In a key window: the sheet's close button is glass, which renders blank offscreen.
///
/// Skipped in CI along with the other snapshot suites (see `.github/workflows/tests.yml`).
@MainActor
final class StravaSegmentsSheetSnapshotTests: XCTestCase {

    private let device = ViewImageConfig(
        safeArea: .zero,
        size: CGSize(width: 402, height: 720),
        traits: UITraitCollection { traits in
            traits.horizontalSizeClass = .compact
            traits.verticalSizeClass = .regular
            traits.displayScale = 3
        }
    )

    private func sheet(unit: UnitSystem) -> some View {
        let efforts = StravaSegmentEffort.samples + [.sample(9, name: "Hidden by Strava", prRank: 1, isHidden: true)]
        return StravaSegmentsSheet(
            store: Store(initialState: StravaSegmentsFeature.State(
                rideId: UUID(), cache: StravaSegmentCache(efforts: efforts, fetchedAt: Date(timeIntervalSince1970: 1_800_000_000))
            )) {
                StravaSegmentsFeature()
            },
            unitSystem: unit
        )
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
            as: .image(on: device, drawHierarchyInKeyWindow: true, traits: .snapshot(.light)),
            named: "\(name)-light", file: file, testName: testName, line: line
        )
        assertSnapshot(
            of: UIHostingController(rootView: view.preferredColorScheme(.dark)),
            as: .image(on: device, drawHierarchyInKeyWindow: true, traits: .snapshot(.dark)),
            named: "\(name)-dark", file: file, testName: testName, line: line
        )
    }

    // MARK: Tests
    //
    // Named for this screen — reference PNGs are flat in the test bundle.

    func testStravaSegmentsSheetImperial() {
        assertBothSchemes(sheet(unit: .imperial), named: "imperial")
    }

    func testStravaSegmentsSheetMetric() {
        assertSnapshot(
            of: UIHostingController(rootView: sheet(unit: .metric).preferredColorScheme(.light)),
            as: .image(on: device, drawHierarchyInKeyWindow: true, traits: .snapshot(.light)),
            named: "metric-light"
        )
    }
}
