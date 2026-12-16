import XCTest
import SnapshotTesting
import SwiftUI
@testable import Cyclometer

/// The share extension's sheet (#678, UX.md §S19 "From the share sheet"), at an iPhone 17 Pro
/// sheet's size. No Design.sketch frame draws it: the standard close and a `ContentUnavailableView`.
///
/// In a key window: the sheet's close button is glass, which renders blank offscreen. Drawn on a
/// full-screen canvas, under a status bar the share sheet never has, the glass differed run to run
/// (#678); on a sheet's canvas it doesn't. Each capture still waits a second, as the dashboard's do,
/// for the glass to settle.
///
/// Skipped in CI along with the other snapshot suites (see `.github/workflows/tests.yml`).
@MainActor
final class ShareRouteSnapshotTests: XCTestCase {

    /// A sheet, as the share sheet presents the extension: no status bar above it. The canvas is
    /// `StravaSegmentsSheetSnapshotTests`' sheet.
    private let device = ViewImageConfig(
        safeArea: .zero,
        size: CGSize(width: 402, height: 720),
        traits: UITraitCollection { traits in
            traits.horizontalSizeClass = .compact
            traits.verticalSizeClass = .regular
            traits.displayScale = 3
        }
    )

    private func assertBothSchemes(
        _ outcome: ShareRouteView.Outcome,
        named name: String,
        file: StaticString = #filePath,
        testName: String = #function,
        line: UInt = #line
    ) {
        let view = ShareRouteView(outcome: outcome, onClose: {}).tint(Color.cyPrimary)
        assertSnapshot(
            of: UIHostingController(rootView: view.preferredColorScheme(.light)),
            as: .wait(for: 1, on: .image(on: device, drawHierarchyInKeyWindow: true, traits: .snapshot(.light))),
            named: "\(name)-light", file: file, testName: testName, line: line
        )
        assertSnapshot(
            of: UIHostingController(rootView: view.preferredColorScheme(.dark)),
            as: .wait(for: 1, on: .image(on: device, drawHierarchyInKeyWindow: true, traits: .snapshot(.dark))),
            named: "\(name)-dark", file: file, testName: testName, line: line
        )
    }

    /// A Strava route, left for the app: open Acme Ride to see it.
    func testShareRouteReady() {
        assertBothSchemes(.routeReady, named: "routeReady")
    }

    /// Not a Strava route.
    func testShareRouteUnsupported() {
        assertBothSchemes(.unsupported, named: "unsupported")
    }
}
