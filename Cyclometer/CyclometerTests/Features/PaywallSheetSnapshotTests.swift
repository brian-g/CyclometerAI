import XCTest
import SnapshotTesting
import SwiftUI
import ComposableArchitecture
@testable import Cyclometer

/// S23 — Paywall (#788), opened for radar: the headline, the rest of the unlock's list, and the
/// unlock button with its App Store price. The state is set up already loaded: a snapshot doesn't wait for `.task`.
///
/// In a key window: the unlock button and the close button are glass, which renders blank offscreen.
///
/// Skipped in CI along with the other snapshot suites (see `.github/workflows/tests.yml`).
@MainActor
final class PaywallSheetSnapshotTests: XCTestCase {

    private let device = ViewImageConfig(
        safeArea: .zero,
        size: CGSize(width: 402, height: 874),
        traits: UITraitCollection { traits in
            traits.horizontalSizeClass = .compact
            traits.verticalSizeClass = .regular
            traits.displayScale = 3
        }
    )

    private func sheet(_ feature: GatedFeature?) -> some View {
        var state = PaywallFeature.State(feature: feature)
        state.price = .loaded("$9.99")
        return PaywallView(store: Store(initialState: state) { EmptyReducer() })
            .tint(Color.cyPrimary)
    }

    // Named for this screen — reference PNGs are flat in the test bundle.

    func testPaywallSheetRadar() {
        assertSnapshot(
            of: UIHostingController(rootView: sheet(.radar).preferredColorScheme(.light)),
            as: .image(on: device, drawHierarchyInKeyWindow: true, traits: .snapshot(.light))
        )
    }

    /// Opened for the unlock itself (#789): the whole list, under Included.
    func testPaywallSheetGeneral() {
        assertSnapshot(
            of: UIHostingController(rootView: sheet(nil).preferredColorScheme(.light)),
            as: .image(on: device, drawHierarchyInKeyWindow: true, traits: .snapshot(.light))
        )
    }

    func testPaywallSheetRadarDark() {
        assertSnapshot(
            of: UIHostingController(rootView: sheet(.radar).preferredColorScheme(.dark)),
            as: .image(on: device, drawHierarchyInKeyWindow: true, traits: .snapshot(.dark))
        )
    }
}
