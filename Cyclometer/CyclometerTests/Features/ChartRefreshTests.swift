import Foundation
import Observation
import Testing
import ComposableArchitecture
@testable import Cyclometer

/// The dashboard charts' inputs are refreshed once a second, not on every reading (#776). Worked out on
/// each read, they made every chart widget observe all four sensors' samples, so each chart redrew on
/// every reading from any sensor.
@MainActor
@Suite("ActiveRideFeature — charts refresh once a second (#776)")
struct ChartRefreshTests {
    private nonisolated static let start = Date(timeIntervalSince1970: 1_000_000)

    private func makeStore(
        _ state: ActiveRideFeature.State, now: LockIsolated<Date>
    ) -> TestStoreOf<ActiveRideFeature> {
        let store = TestStore(initialState: state) {
            ActiveRideFeature()
        } withDependencies: {
            $0.continuousClock = TestClock()
            $0.date = DateGenerator { now.value }
            $0.hapticsClient = .testValue
            $0.variaRadarClient = .testValue
            $0.bleHRClient = .testValue
            $0.locationClient = .testValue
        }
        // About the chart inputs, not everything else a tick does.
        store.exhaustivity = .off
        return store
    }

    /// A minute of speed readings and averages, ending at `start`.
    private func ridingState(_ recordingState: RideRecordingState) -> ActiveRideFeature.State {
        var state = ActiveRideFeature.State(recordingState: recordingState)
        state.speed.speedSamples = (0..<60).map {
            SpeedSample(time: Self.start.addingTimeInterval(Double($0 - 59)), mps: 5 + Double($0 % 7))
        }
        state.averageSpeedSamples = (0..<60).map {
            SpeedSample(time: Self.start.addingTimeInterval(Double($0 - 59)), mps: 7)
        }
        state.heartRate.hrSamples = [HeartRateSample(time: Self.start, bpm: 140)]
        return state
    }

    /// What the computed properties returned before #776, from the samples as they stand.
    private func expectMatchesSamples(_ state: ActiveRideFeature.State) throws {
        let window = try #require(Watermark.window(
            oldest: [state.speed.speedSamples.first?.time, state.heartRate.hrSamples.first?.time],
            newest: [state.speed.speedSamples.last?.time, state.heartRate.hrSamples.last?.time],
            span: SpeedFeature.historyWindow
        ))
        #expect(state.watermarkWindow == window)
        #expect(state.speedWatermark == Watermark.points(state.speed.speedSamples, over: window, time: \.time, value: \.mps))
        #expect(state.hrWatermark == Watermark.points(state.heartRate.hrSamples, over: window, time: \.time) { Double($0.bpm) })
        #expect(state.cadenceWatermark.isEmpty)
        #expect(state.altitudeWatermark.isEmpty)
        let series = AverageSpeedDashboardWidget.plottedSeries(
            speed: state.speed.speedSamples, average: state.averageSpeedSamples
        )
        #expect(state.averageSpeedChartSpeed == series.speed)
        #expect(state.averageSpeedChartAverage == series.average)
    }

    @Test("A reading between ticks leaves the charts as they were; the next tick brings them up to date")
    func readingsWaitForTheTick() async throws {
        let now = LockIsolated(Self.start)
        let store = makeStore(ridingState(.active), now: now)

        await store.send(.elapsedTick)
        try expectMatchesSamples(store.state)
        let afterTick = store.state

        now.setValue(Self.start.addingTimeInterval(0.5))
        await store.send(.speed(.gpsSpeedReceived(20)))
        #expect(store.state.speed.speedSamples.count > afterTick.speed.speedSamples.count)
        #expect(store.state.watermarkWindow == afterTick.watermarkWindow)
        #expect(store.state.speedWatermark == afterTick.speedWatermark)
        #expect(store.state.averageSpeedChartSpeed == afterTick.averageSpeedChartSpeed)

        now.setValue(Self.start.addingTimeInterval(1))
        await store.send(.elapsedTick)
        #expect(store.state.watermarkWindow != afterTick.watermarkWindow)
        try expectMatchesSamples(store.state)
        await store.skipInFlightEffects(strict: false)
    }

    @Test("A paused ride's tick still refreshes the charts: the sensors keep reading through a pause")
    func pausedTickRefreshes() async throws {
        let now = LockIsolated(Self.start)
        let store = makeStore(ridingState(.paused), now: now)

        await store.send(.elapsedTick)
        #expect(!store.state.speedWatermark.isEmpty)
        try expectMatchesSamples(store.state)
    }

    @Test("A refresh that changes nothing doesn't notify the charts; one that does, does")
    func unchangedRefreshDoesNotNotify() {
        var state = ridingState(.active)
        state.refreshWatermarks()

        let notified = LockIsolated(false)
        withObservationTracking {
            _ = state.watermarkWindow
            _ = state.speedWatermark
            _ = state.hrWatermark
            _ = state.cadenceWatermark
            _ = state.altitudeWatermark
            _ = state.averageSpeedChartSpeed
            _ = state.averageSpeedChartAverage
        } onChange: {
            notified.setValue(true)
        }
        state.refreshWatermarks()
        #expect(!notified.value)

        // The harness does see a change, so the check above isn't vacuous.
        state.speed.speedSamples.append(SpeedSample(time: Self.start.addingTimeInterval(1), mps: 30))
        state.refreshWatermarks()
        #expect(notified.value)
    }
}
