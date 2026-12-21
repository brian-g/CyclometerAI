import Foundation
import Observation
import Testing
import ComposableArchitecture
@testable import Cyclometer

/// Which radar frames reach the store (#775). A Varia sends ~8 frames a second with the road
/// empty, and each one sent ran the whole reducer chain.
@Suite("RadarFrameThrottle (#775)")
struct RadarFrameThrottleTests {
    private static let start = Date(timeIntervalSince1970: 1_000_000)
    private static let frameSpacing: TimeInterval = 0.125
    private static let vehicle = RadarTarget(
        id: VariaRadarClient.vehicleSlotIDs[0], relativeVelocityMPS: 8, rangeMetres: 40, threatLevel: .warning
    )

    /// Sends `frames` at 8 Hz from `start` and returns which went through.
    private static func sent(_ frames: [[RadarTarget]], through throttle: inout RadarFrameThrottle) -> [Bool] {
        frames.enumerated().map { index, targets in
            throttle.shouldSend(targets, at: start.addingTimeInterval(Double(index) * frameSpacing))
        }
    }

    @Test("Every frame with a vehicle goes through")
    func everyVehicleFrameIsSent() {
        var throttle = RadarFrameThrottle()
        let results = Self.sent(Array(repeating: [Self.vehicle], count: 16), through: &throttle)
        #expect(results.allSatisfy { $0 })
    }

    @Test("Empty frames go through once a second")
    func emptyFramesAreSentOnceASecond() {
        var throttle = RadarFrameThrottle()
        // 3 s of an empty road at 8 Hz: frames 0, 8 and 16 go through.
        let results = Self.sent(Array(repeating: [], count: 24), through: &throttle)
        #expect(results.indices.filter { results[$0] } == [0, 8, 16])
    }

    @Test("The first empty frame after a vehicle goes through at once, so the alert clears without a wait")
    func firstEmptyFrameAfterAVehicleIsSent() {
        var throttle = RadarFrameThrottle()
        // An empty frame was just sent, then a vehicle came and went inside the same second.
        let results = Self.sent([[], [Self.vehicle], [Self.vehicle], [], [], []], through: &throttle)
        #expect(results == [true, true, true, true, false, false])
    }

    @Test("A vehicle after a run of dropped empty frames goes through at once, so the alert escalates without a wait")
    func vehicleAfterDroppedEmptyFramesIsSent() {
        var throttle = RadarFrameThrottle()
        let results = Self.sent([[], [], [], [Self.vehicle]], through: &throttle)
        #expect(results == [true, false, false, true])
    }

    @Test("An empty frame after the wall clock is set back goes through, rather than waiting for the clock to catch up")
    func emptyFrameAfterClockSetBackIsSent() {
        var throttle = RadarFrameThrottle()
        let setBack = Self.start.addingTimeInterval(-3600)
        let results = [
            throttle.shouldSend([], at: Self.start),
            throttle.shouldSend([], at: setBack),
            // Throttled again from the new clock.
            throttle.shouldSend([], at: setBack.addingTimeInterval(Self.frameSpacing)),
        ]
        #expect(results == [true, true, false])
    }
}

/// A radar frame equal to the last doesn't redraw `RadarLane` (#775). The reducer writes
/// `radarTargets` on every frame it receives; what keeps an equal write quiet is the
/// `@ObservableState` macro, whose `shouldNotifyObservers` compares an `Equatable` member's old and
/// new values. These pin that, since `RadarTarget` losing `Equatable` would silently bring the
/// redraws back.
@MainActor
@Suite("ActiveRideFeature — an unchanged radar frame doesn't notify (#775)")
struct RadarTargetsObservationTests {
    private nonisolated static let now = Date(timeIntervalSince1970: 1_000_000)

    /// Receding, so the frame doesn't also move the alert level.
    private nonisolated static let vehicle = RadarTarget(
        id: VariaRadarClient.vehicleSlotIDs[0], relativeVelocityMPS: -8, rangeMetres: 40, threatLevel: .allClear
    )

    /// The store a view reads, so the test observes `radarTargets` the way `RadarLane` does.
    private func makeStore() -> StoreOf<ActiveRideFeature> {
        Store(initialState: ActiveRideFeature.State(recordingState: .active)) {
            ActiveRideFeature()
        } withDependencies: {
            $0.date = .constant(Self.now)
        }
    }

    /// Whether sending `targets` notified observers of `store.radarTargets`.
    private func notifies(_ store: StoreOf<ActiveRideFeature>, sending targets: [RadarTarget]) -> Bool {
        let notified = LockIsolated(false)
        withObservationTracking {
            _ = store.radarTargets
        } onChange: {
            notified.setValue(true)
        }
        store.send(.radarTargetsUpdated(targets))
        return notified.value
    }

    @Test("A frame equal to the last one leaves the targets as they were and doesn't notify", arguments: [
        [RadarTarget](), [vehicle],
    ])
    func equalFrameDoesNotNotify(targets: [RadarTarget]) {
        let store = makeStore()
        store.send(.radarTargetsUpdated(targets))

        #expect(!notifies(store, sending: targets))
        #expect(store.radarTargets == targets)
    }

    @Test("A frame that changes the targets does notify, so the check above isn't vacuous")
    func changedFrameNotifies() {
        let store = makeStore()
        store.send(.radarTargetsUpdated([]))

        #expect(notifies(store, sending: [Self.vehicle]))
        #expect(store.radarTargets == [Self.vehicle])
    }
}
