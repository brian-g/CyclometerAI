import XCTest
import SnapshotTesting
import SwiftUI
import ComposableArchitecture
@testable import Cyclometer

/// S24 — Trial Ended (#789): the two lists, and two buttons drawn alike.
///
/// In a key window, as `PaywallSheetSnapshotTests` is: the buttons are glass, which renders blank
/// offscreen. Skipped in CI along with the other snapshot suites.
@MainActor
final class TrialEndedSnapshotTests: XCTestCase {

    private let device = ViewImageConfig(
        safeArea: .zero,
        size: CGSize(width: 402, height: 874),
        traits: UITraitCollection { traits in
            traits.horizontalSizeClass = .compact
            traits.verticalSizeClass = .regular
            traits.displayScale = 3
        }
    )

    private var sheet: some View {
        TrialEndedView(store: Store(initialState: TrialEndedFeature.State()) { EmptyReducer() })
            .tint(Color.cyPrimary)
    }

    func testTrialEndedSheet() {
        assertSnapshot(
            of: UIHostingController(rootView: sheet.preferredColorScheme(.light)),
            as: .image(on: device, drawHierarchyInKeyWindow: true, traits: .snapshot(.light))
        )
    }

    func testTrialEndedSheetDark() {
        assertSnapshot(
            of: UIHostingController(rootView: sheet.preferredColorScheme(.dark)),
            as: .image(on: device, drawHierarchyInKeyWindow: true, traits: .snapshot(.dark))
        )
    }
}
