#if DEBUG && targetEnvironment(simulator)
import Foundation
import Testing
@testable import Cyclometer

/// The App Store replay (#655): the hero ride read into what the stores and sensors would hold.
@Suite("App Store replay")
struct ReplayTests {
    private static let rideId = UUID()
    private static let startedAt = Date(timeIntervalSince1970: 1_000_000)

    private static func second(
        _ offset: TimeInterval, segment: Int = 0, altitude: Double? = 100, speed: Double = 5, heartRate: Int? = 120,
        cadence: Int? = 80
    ) -> ReplayRide.Second {
        ReplayRide.Second(
            offset: offset, segmentIndex: segment, latitude: 35 + offset * 0.00005, longitude: -82,
            altitudeMeters: altitude, speedMPS: speed, heartRateBPM: heartRate, cadenceRPM: cadence
        )
    }

    // MARK: - Reading the GPX

    @Test("Points and passes are timed from the ride's start, and each point knows its segment")
    func readsTheRide() throws {
        var gpx = ParsedGPX()
        gpx.metadataTime = "2026-10-16T17:00:00Z"
        gpx.trackSegmentPointCounts = [1, 1]
        gpx.trackPoints = ["2026-10-16T17:00:04Z", "2026-10-16T17:01:00Z"].map {
            var point = ParsedGPX.TrackPoint()
            (point.latitude, point.longitude, point.time, point.speed) = (35, -82, $0, 6)
            return point
        }
        var pass = ParsedGPX.Waypoint()
        (pass.latitude, pass.longitude, pass.time) = (35, -82, "2026-10-16T17:00:30Z")
        (pass.alertLevel, pass.riderSpeedKph, pass.estimatedPassSpeedKph) = ("danger", 20, 70)
        gpx.waypoints = [pass]

        let ride = try ReplayRide(gpx: gpx)

        #expect(ride.seconds.map(\.offset) == [4, 60])
        #expect(ride.seconds.map(\.segmentIndex) == [0, 1])
        #expect(ride.passes == [ReplayRide.VehiclePass(
            offset: 30, latitude: 35, longitude: -82, alertLevel: .danger, riderSpeedKph: 20, passSpeedKph: 70
        )])
    }

    @Test("A file with no recorded points is not a ride")
    func rejectsAnEmptyFile() {
        var gpx = ParsedGPX()
        gpx.metadataTime = "2026-10-16T17:00:00Z"
        #expect(throws: ReplayRide.Failure.self) { try ReplayRide(gpx: gpx) }
    }

    @Test("A heart-rate gap gets a straight line; one at either end of the ride stays")
    func fillsHeartRateGaps() {
        let recorded: [Int?] = [nil, 100, nil, nil, nil, 140, nil]
        let seconds = recorded.enumerated().map { Self.second(TimeInterval($0.offset), heartRate: $0.element) }
        #expect(
            ReplayRide.fillingHeartRateGaps(seconds).map(\.heartRateBPM) == [nil, 100, 110, 120, 130, 140, nil]
        )
    }

    @Test("Altitude steps no road could make are taken out, and the climbing between them is kept")
    func removesAltitudeSteps() {
        let recorded: [Double?] = [1_475, 1_476, 1_277, 1_178, nil, 1_180, 1_480, 1_481]
        let seconds = recorded.enumerated().map { Self.second(TimeInterval($0.offset), altitude: $0.element) }
        #expect(
            ReplayRide.removingAltitudeSteps(seconds).map(\.altitudeMeters)
                == [1_475, 1_476, 1_476, 1_476, nil, 1_478, 1_478, 1_479]
        )
    }

    // MARK: - Totals at a moment

    @Test("Totals count only what was recorded before the moment, by the dashboard's rules")
    func totalsAtAMoment() {
        let ride = ReplayRide(
            seconds: [
                Self.second(0, speed: 4, heartRate: 100, cadence: 60),
                Self.second(1, speed: 6, heartRate: 110, cadence: 0),
                // Standing still: no distance, and no part in the average speed.
                Self.second(2, speed: 0, heartRate: 120, cadence: 0),
                Self.second(60, segment: 1, speed: 8, heartRate: 130, cadence: 90),
                Self.second(61, segment: 1, speed: 20, heartRate: 190, cadence: 120),
            ],
            passes: [10, 61].map {
                ReplayRide.VehiclePass(
                    offset: $0, latitude: 35, longitude: -82, alertLevel: .caution, riderSpeedKph: 20, passSpeedKph: 60
                )
            }
        )

        let summary = ride.before(61).summary(rideId: Self.rideId, startedAt: Self.startedAt)

        #expect(summary.durationSeconds == 4)
        #expect(summary.distanceMeters == 18)
        #expect(summary.averageSpeedMPS == 6)
        #expect(summary.maxSpeedMPS == 8)
        #expect(summary.averageHeartRateBPM == 115)
        #expect(summary.maxHeartRateBPM == 130)
        #expect(summary.averageCadenceRPM == 75)
        #expect(summary.cadenceCoastingSeconds == 2)
        #expect(summary.vehiclePassCount == 1)
        #expect(summary.trackSegmentIndex == 1)
        #expect(summary.pauses == [RidePause(
            startedAt: Self.startedAt.addingTimeInterval(2), endedAt: Self.startedAt.addingTimeInterval(60), isAuto: true
        )])
    }

    @Test("The rider's course is the way the track runs")
    func course() {
        let north = ReplayRide(seconds: (0..<6).map { Self.second(TimeInterval($0)) }, passes: [])
        let south = ReplayRide(seconds: north.seconds.reversed(), passes: [])
        #expect(north.course(at: 3) == 0)
        #expect(south.course(at: 3) == 180)
    }

    // MARK: - Clock

    @Test("Time stands still until it is moved on, and stops for good at the end")
    func clockStops() {
        let clock = ReplayClock(startDate: Self.startedAt, playing: .seconds(20))
        #expect(clock.date == Self.startedAt)

        clock.advance(by: .seconds(15))
        #expect(clock.date == Self.startedAt.addingTimeInterval(15))
        #expect(!clock.isFinished)

        clock.advance(by: .seconds(15))
        #expect(clock.isFinished)
        #expect(clock.date == clock.endDate)
        #expect(clock.date == Self.startedAt.addingTimeInterval(20))
    }

    @Test("A stream gives each value when time reaches it", .timeLimit(.minutes(1)))
    func streamFollowsTheClock() async {
        let clock = ReplayClock(startDate: Self.startedAt, playing: .seconds(20))
        var values = clock.stream([(.seconds(1), "first"), (.seconds(2), "second")]).makeAsyncIterator()
        clock.advance(by: .seconds(1))
        #expect(await values.next() == "first")
        clock.advance(by: .seconds(1))
        #expect(await values.next() == "second")
    }

    @Test("A sleep past the end never returns, and still cancels", .timeLimit(.minutes(1)))
    func sleepPastTheEndNeverReturns() async throws {
        let clock = ReplayClock(startDate: Self.startedAt, playing: .seconds(1))
        let deadline = clock.now.advanced(by: .seconds(2))
        clock.advance(by: .seconds(5))
        let sleeper = Task { try await clock.sleep(until: deadline, tolerance: nil) }
        // Real time: only waiting can show that it hasn't returned.
        try await Task.sleep(for: .milliseconds(200))
        sleeper.cancel()
        await #expect(throws: CancellationError.self) { try await sleeper.value }
    }

    // MARK: - Radar

    @Test("Approaches worked back from the recorded passes make the detector record those passes again")
    func radarMakesTheRecordedPasses() {
        let riderKph = 18.0
        // Four cars inside six seconds, as in `radar`, and one hardly faster than the rider.
        let recorded: [(offset: TimeInterval, kph: Double)] = [(40, 70), (42, 62), (44, 75), (46, 58), (90, 20)]
        let passes = recorded.map {
            ReplayRadar.Pass(offset: $0.offset, riderSpeedKph: riderKph, passSpeedKph: $0.kph)
        }
        var tracked: [UUID: VehicleTrackingRecord] = [:]
        var events: [VehiclePassEventDTO] = []
        for offset in stride(from: 0, through: 100, by: ReplayRadar.frameInterval) {
            let targets = ReplayRadar.targets(at: offset, passes: passes)
            events += VehiclePassDetector.processTick(
                targets: targets, trackedVehicles: &tracked, now: Self.startedAt.addingTimeInterval(offset),
                rideId: Self.rideId, alertLevel: AlertLevel.level(for: targets),
                riderCoordinate: Coordinate(latitude: 35, longitude: -82), riderSpeedMPS: riderKph / 3.6
            )
        }

        #expect(events.count == recorded.count)
        let speeds = events.compactMap(\.estimatedPassSpeedKph).sorted()
        // The slow car closes at the replay's minimum: 4 m/s over the rider.
        for (speed, expected) in zip(speeds, [32.4, 58, 62, 70, 75]) {
            #expect(abs(speed - expected) < 0.01)
        }
    }

    @Test("A car is behind the rider only from the radar's range to the pass")
    func carsComeAndGo() {
        let pass = ReplayRadar.Pass(offset: 100, riderSpeedKph: 18, passSpeedKph: 54) // 10 m/s, so 14 s of approach.
        #expect(ReplayRadar.targets(at: 85, passes: [pass]).isEmpty)
        #expect(ReplayRadar.targets(at: 95, passes: [pass]).map(\.rangeMetres) == [50])
        #expect(ReplayRadar.targets(at: 101, passes: [pass]).isEmpty)
    }
}
#endif
