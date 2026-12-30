import XCTest

/// Opens the iPhone Duo simulator for `scripts/app-store-screenshots.sh` (#655), since `simctl` can't
/// and a reboot closes it. A tool rather than a test: it skips on a device without a hinge.
///
/// Run it with parallel testing off. With it on, Xcode opens a clone of the simulator instead.
final class DuoHingeTests: XCTestCase {
    @MainActor
    func testOpen() throws {
        guard let hinge = XCUIDevice.shared.hinge else { throw XCTSkip("Not an iPhone Duo") }
        hinge.angle = .pi
    }
}
