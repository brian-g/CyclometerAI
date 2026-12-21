import Testing
import Foundation
@testable import Cyclometer

/// #145 — the Heart Rate sheet's rows: what each reads, and where its zones come from.
@Suite("Heart Rate Metrics")
struct HeartRateMetricsTests {

    @Test func currentReading() {
        let metrics = HeartRateMetrics.sample
        #expect(metrics.current == MetricReading(value: "156", unit: "bpm", spoken: "156 beats per minute"))
        #expect(metrics.currentZone == MetricReading(value: "3", spoken: "Zone 3, Aerobic"))
    }

    /// The widgets' empty states: "—" either way (#494). No source at all says so in the footer
    /// alone, so VoiceOver doesn't read it twice; a source with no reading has no footer.
    @Test func emptyStatesMatchTheWidgets() {
        let noSource = HeartRateMetrics()
        #expect(noSource.current == .missing)
        #expect(noSource.currentZone == .missing)
        #expect(noSource.footer == "No HR Source")

        let silent = HeartRateMetrics(bpm: 0, zone: 0, source: .bleStrap)
        #expect(silent.current == .missing)
        #expect(silent.currentZone == .missing)
        #expect(silent.footer == nil)
    }

    /// S12's names and ranges, against the default profile (resting 60, max 190).
    @Test func zoneRowsUseS12NamesAndRanges() {
        let rows = HeartRateMetrics.sample.zoneRows
        #expect(rows.map(\.name) == [
            "Z1 Recovery/Light", "Z2 Endurance", "Z3 Aerobic", "Z4 Threshold", "Z5 Anaerobic"
        ])
        #expect(rows.map(\.range.shown) == [
            "60–137 bpm", "138–150 bpm", "151–163 bpm", "164–176 bpm", "177–190 bpm"
        ])
        #expect(rows[2].time == MetricReading(value: "0:11:42", spoken: "11 minutes, 42 seconds"))
        #expect(rows[0].range.spoken == "60 to 137 beats per minute")
    }

    /// Before a recorded second, every zone reads zero and there is no donut to draw.
    @Test func noZoneTimeYet() {
        let metrics = HeartRateMetrics()
        #expect(!metrics.hasZoneTime)
        #expect(metrics.zoneRows.count == 5)
        #expect(metrics.zoneRows.allSatisfy { $0.time.shown == "0:00:00" })
    }

    /// The sheet reads W4/W12's display values, and sorts the tally into the zones S12 and S10
    /// resolve, Health's included.
    @Test func builtFromRideState() {
        var state = ActiveRideFeature.State(
            recordingState: .active, heartRate: HeartRateFeature.State(heartRateBPM: 156, hrZone: 3, isHRPaired: true)
        )
        state.heartRate.healthZoneCeilingsBPM = [120, 140, 155, 170]
        state.heartRate.hrSecondsTally.add(point(bpm: 130))
        state.heartRate.hrSecondsTally.add(point(bpm: 156))
        state.heartRate.hrSecondsTally.add(point(bpm: 156))

        let metrics = state.heartRateMetrics
        let bounds = HeartRateZone.allCases.map {
            state.heartRate.riderProfile.bounds(for: $0, healthZoneCeilings: [120, 140, 155, 170])
        }
        #expect(metrics == HeartRateMetrics(
            bpm: 156, zone: 3, source: .bleStrap, zoneBounds: bounds, zoneSeconds: [0, 1, 0, 2, 0]
        ))
    }

    /// The chart spans the first reading to the last, and needs two to draw a line.
    @Test func historyRange() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        let one = [HeartRateSample(time: start, bpm: 140)]
        let two = one + [HeartRateSample(time: start.addingTimeInterval(60), bpm: 150)]
        #expect(HeartRateMetrics().historyRange == nil)
        #expect(HeartRateMetrics(history: one).historyRange == nil)
        #expect(HeartRateMetrics(history: two).historyRange == start...start.addingTimeInterval(60))
    }

    @Test func builtFromRideStateCarriesHistory() {
        var state = ActiveRideFeature.State()
        let samples = [HeartRateSample(time: Date(timeIntervalSince1970: 0), bpm: 120)]
        state.heartRate.hrSamples = samples
        #expect(state.heartRateMetrics.history == samples)
    }

    /// W12 and the sheet read one time-in-zone, the one S10 will compute from the same seconds.
    @Test func zoneSecondsMatchS10() {
        var state = ActiveRideFeature.State()
        for bpm in [120, 145, 145, 156, 170] { state.heartRate.hrSecondsTally.add(point(bpm: bpm)) }
        #expect(state.heartRate.hrZoneSeconds == RideDetailSeries.zoneSeconds(state.heartRate.hrSecondsTally.secondsByBPM,
                                                                     zoneBounds: state.heartRate.hrZoneBounds))
        #expect(state.heartRate.hrZoneSeconds == [1, 2, 1, 1, 0])
        #expect(state.heartRateMetrics.zoneSeconds == state.heartRate.hrZoneSeconds)
    }

    @Test func averageHeartRate() {
        var state = ActiveRideFeature.State()
        #expect(state.heartRate.averageHeartRateBPM == 0)
        state.heartRate.hrSampleCount = 3
        state.heartRate.hrSampleSum = 140 + 150 + 151
        #expect(state.heartRate.averageHeartRateBPM == 147)
    }

    /// #531: the sheet's Average and Max are W4's 2×1 figures, "—" before the first reading. They
    /// outlast the source, as the ride's record of it does.
    @Test func averageAndMaxReadTheRide() {
        var state = ActiveRideFeature.State()
        #expect(state.heartRateMetrics.average == .missing)
        #expect(state.heartRateMetrics.maximum == .missing)

        state.heartRate.hrSampleCount = 3
        state.heartRate.hrSampleSum = 140 + 150 + 151
        state.heartRate.maxHeartRateBPM = 151
        let metrics = state.heartRateMetrics
        #expect(metrics.source == .none)
        #expect(metrics.average == MetricReading(value: "147", unit: "bpm", spoken: "147 beats per minute"))
        #expect(metrics.maximum == MetricReading(value: "151", unit: "bpm", spoken: "151 beats per minute"))
    }

    /// W4's watermark is bucketed to `Watermark.bucketCount` points, as every watermark is, plus the
    /// newest reading held to the window's end (#776).
    @Test func watermarkIsBucketed() {
        var state = ActiveRideFeature.State()
        let start = Date(timeIntervalSince1970: 0)
        state.heartRate.hrSamples = (0..<30).map { HeartRateSample(time: start.addingTimeInterval(Double($0)), bpm: 100 + $0) }
        state.refreshWatermarks()
        #expect(state.hrWatermark.map(\.value) == (0..<30).map { Double(100 + $0) })
        state.heartRate.hrSamples = (0..<600).map { HeartRateSample(time: start.addingTimeInterval(Double($0)), bpm: 120) }
        state.refreshWatermarks()
        #expect(state.hrWatermark.count == Watermark.bucketCount + 1)
        #expect(state.hrWatermark.last?.time == state.watermarkWindow?.upperBound)
        #expect(state.hrWatermark.allSatisfy { $0.value == 120 })
    }

    private func point(bpm: Int) -> TrackPointDTO {
        RideSummaryFeatureTests.track(count: 1, heartRate: { _ in bpm })[0]
    }
}
