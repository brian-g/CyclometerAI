import XCTest
import SnapshotTesting
import SwiftUI
@testable import Cyclometer

/// #712 — the ride's Live Activity in its `.small` family (S22): the Apple Watch Smart Stack, and
/// CarPlay, which draws the same family. Two rows: the status mark and speed, then elapsed time
/// and distance. Drawn on black in the dark scheme, as the Watch shows it.
final class RideSmallActivitySnapshotTests: XCTestCase {

    // The Smart Stack tile less `Spacing.sm` padding each side, as `RideLiveActivity` pads it.
    private let canvas: SwiftUISnapshotLayout = .fixed(width: 170, height: 76)

    private func state(
        status: RideStatus = .riding,
        speedMPS: Double = 5.59,
        distanceMeters: Double = 25_270,
        elapsed: TimeInterval = 5_674,
        routeProgress: Double? = 0.42
    ) -> RideActivityAttributes.ContentState {
        // A riding timer counts from now, so only paused pins the time.
        let start = status == .paused ? Date.now.addingTimeInterval(-elapsed) : .now
        return .init(status: status, startDate: start, pausedElapsed: status == .paused ? elapsed : nil,
                     speedMPS: speedMPS, distanceMeters: distanceMeters, routeProgress: routeProgress)
    }

    private func tile(
        _ state: RideActivityAttributes.ContentState,
        units: UnitSystem = .imperial,
        isStale: Bool = false
    ) -> some View {
        RideSmallActivityView(state: state, units: units, isStale: isStale)
            .padding(Spacing.sm)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(.black)
            .environment(\.colorScheme, .dark)
    }

    /// Passes the caller's name through: the reference is named after the test, not this helper.
    private func snap(_ view: some View, traits: UITraitCollection = .snapshot(.dark),
                      testName: String = #function) {
        assertSnapshot(of: view, as: .image(layout: canvas, traits: traits), testName: testName)
    }

    func testLiveActivitySmallRoute() {
        snap(tile(state()))
    }

    func testLiveActivitySmallNoRoute() {
        snap(tile(state(routeProgress: nil)))
    }

    func testLiveActivitySmallPaused() {
        snap(tile(state(status: .paused, speedMPS: 0)))
    }

    func testLiveActivitySmallStale() {
        snap(tile(state(status: .paused), isStale: true))
    }

    func testLiveActivitySmallMetric() {
        snap(tile(state(status: .paused, speedMPS: 7.89), units: .metric))
    }

    /// The widest values: past 9 h ("44:44:44"), 125.3 km, 45.0 km/h. The bottom row steps down a
    /// text style; nothing is cut (it was, at `.body`).
    func testLiveActivitySmallLongRideMetric() {
        snap(tile(state(status: .paused, speedMPS: 12.5, distanceMeters: 125_300, elapsed: 34_200),
                  units: .metric))
    }

    /// A larger text size: the bottom row steps down a text style rather than cut the time and
    /// distance (both were cut at `.body`).
    func testLiveActivitySmallExtraLargeText() {
        snap(tile(state(status: .paused, speedMPS: 12.5, distanceMeters: 125_300), units: .metric),
             traits: .snapshot(.dark) { $0.preferredContentSizeCategory = .extraExtraLarge })
    }

    /// The largest accessibility size draws as XXX Large (`cyCaptionMax`): the tile can't grow,
    /// and uncapped, speed's digits ran into the time row and the values were cut (#712 review).
    func testLiveActivitySmallAccessibilityText() {
        snap(tile(state(status: .paused, speedMPS: 12.5, distanceMeters: 125_300, elapsed: 34_200),
                  units: .metric),
             traits: .snapshot(.dark) { $0.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge })
    }
}
