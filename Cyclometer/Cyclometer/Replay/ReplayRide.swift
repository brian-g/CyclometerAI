#if DEBUG && targetEnvironment(simulator)
import Foundation

/// The hero ride as the replay reads it (#655): the GPX's recorded seconds and vehicle passes, each
/// timed in seconds from the ride's start.
struct ReplayRide: Equatable, Sendable {
    struct Second: Equatable, Sendable {
        var offset: TimeInterval
        var segmentIndex: Int
        var latitude: Double
        var longitude: Double
        var altitudeMeters: Double?
        var speedMPS: Double
        var heartRateBPM: Int?
        var cadenceRPM: Int?
    }

    struct VehiclePass: Equatable, Sendable {
        var offset: TimeInterval
        var latitude: Double
        var longitude: Double
        var alertLevel: AlertLevel
        var riderSpeedKph: Double
        var passSpeedKph: Double?
    }

    enum Failure: Error { case notARide }

    var seconds: [Second]
    var passes: [VehiclePass]

    init(seconds: [Second], passes: [VehiclePass]) {
        self.seconds = seconds
        self.passes = passes
    }

    init(gpx: ParsedGPX) throws {
        func date(_ text: String?) throws -> Date {
            guard let text else { throw Failure.notARide }
            return try Date(text, strategy: .iso8601)
        }
        let start = try date(gpx.metadataTime)
        let segments = gpx.trackSegmentPointCounts.enumerated().flatMap { Array(repeating: $0.offset, count: $0.element) }
        seconds = Self.removingAltitudeSteps(Self.fillingHeartRateGaps(try zip(gpx.trackPoints, segments).compactMap { point, segment in
            guard let latitude = point.latitude, let longitude = point.longitude else { return nil }
            return Second(
                offset: try date(point.time).timeIntervalSince(start), segmentIndex: segment,
                latitude: latitude, longitude: longitude, altitudeMeters: point.elevation,
                speedMPS: point.speed ?? 0, heartRateBPM: point.heartRate, cadenceRPM: point.cadence
            )
        }))
        passes = try gpx.waypoints.compactMap { waypoint in
            guard let latitude = waypoint.latitude, let longitude = waypoint.longitude else { return nil }
            let level: AlertLevel = switch waypoint.alertLevel {
            case "danger": .danger
            case "caution": .caution
            default: .advisory
            }
            return VehiclePass(
                offset: try date(waypoint.time).timeIntervalSince(start), latitude: latitude, longitude: longitude,
                alertLevel: level, riderSpeedKph: waypoint.riderSpeedKph ?? 0, passSpeedKph: waypoint.estimatedPassSpeedKph
            )
        }
        guard !seconds.isEmpty else { throw Failure.notARide }
    }

    /// The strap dropped out for a few minutes, which would break the charts' line. Each gap gets a
    /// straight line between the readings either side; a gap at either end of the ride stays.
    static func fillingHeartRateGaps(_ seconds: [Second]) -> [Second] {
        var seconds = seconds
        var before: Int?
        for index in seconds.indices {
            guard let bpm = seconds[index].heartRateBPM else { continue }
            if let before, index - before > 1, let from = seconds[before].heartRateBPM {
                let span = seconds[index].offset - seconds[before].offset
                for gap in (before + 1)..<index {
                    let fraction = (seconds[gap].offset - seconds[before].offset) / span
                    seconds[gap].heartRateBPM = Int((Double(from) + Double(bpm - from) * fraction).rounded())
                }
            }
            before = index
        }
        return seconds
    }

    /// For seven minutes the recorded altitude sits some 300 m low, stepping down and back up within a
    /// second or two. No road does that, so each step is taken out of everything after it.
    static func removingAltitudeSteps(_ seconds: [Second]) -> [Second] {
        var seconds = seconds
        var previous: Double?
        var stepsMeters = 0.0
        for index in seconds.indices {
            guard let altitude = seconds[index].altitudeMeters else { continue }
            if let previous, abs(altitude - previous) > 50 { stepsMeters += altitude - previous }
            previous = altitude
            seconds[index].altitudeMeters = altitude - stepsMeters
        }
        return seconds
    }

    /// Only what was recorded before `offset`.
    func before(_ offset: TimeInterval) -> ReplayRide {
        ReplayRide(seconds: seconds.filter { $0.offset < offset }, passes: passes.filter { $0.offset < offset })
    }

    // MARK: - As the stores hold it

    func trackPoints(rideId: UUID, startedAt: Date) -> [TrackPointDTO] {
        seconds.map { second in
            TrackPointDTO(
                rideId: rideId, timestamp: startedAt.addingTimeInterval(second.offset),
                latitude: second.latitude, longitude: second.longitude,
                altitudeMeters: second.altitudeMeters, horizontalAccuracyMeters: 4,
                speedMPS: second.speedMPS, speedSource: .bleWheel,
                heartRateBPM: second.heartRateBPM, heartRateSource: second.heartRateBPM == nil ? .none : .bleHR,
                cadenceRPM: second.cadenceRPM, powerWatts: nil, segmentIndex: second.segmentIndex
            )
        }
    }

    func passEvents(rideId: UUID, startedAt: Date) -> [VehiclePassEventDTO] {
        passes.map {
            VehiclePassEventDTO(
                rideId: rideId, timestamp: startedAt.addingTimeInterval($0.offset),
                latitude: $0.latitude, longitude: $0.longitude, alertLevelAtPass: $0.alertLevel,
                riderSpeedKph: $0.riderSpeedKph, estimatedPassSpeedKph: $0.passSpeedKph
            )
        }
    }

    /// The ride's totals, by the dashboard tick's own rules: a second above the stationary speed
    /// adds its speed to the distance, and only pedalling counts toward the cadence average.
    func summary(rideId: UUID, startedAt: Date) -> RideSummaryUpdate {
        let moving = seconds.map(\.speedMPS).filter { $0 > ActiveRideFeature.stationarySpeedMPS }
        let distance = moving.reduce(0, +)
        let heartRates = seconds.compactMap(\.heartRateBPM)
        let cadences = seconds.compactMap(\.cadenceRPM)
        let pedalling = cadences.filter { $0 > 0 }
        func average(_ values: [Int]) -> Int? {
            values.isEmpty ? nil : Int((Double(values.reduce(0, +)) / Double(values.count)).rounded())
        }
        let pauses = zip(seconds, seconds.dropFirst()).filter { $0.segmentIndex != $1.segmentIndex }.map {
            RidePause(
                startedAt: startedAt.addingTimeInterval($0.offset), endedAt: startedAt.addingTimeInterval($1.offset),
                isAuto: true
            )
        }
        var summary = RideSummaryUpdate(
            rideId: rideId, durationSeconds: TimeInterval(seconds.count), distanceMeters: distance,
            averageSpeedMPS: moving.isEmpty ? 0 : distance / Double(moving.count), maxSpeedMPS: moving.max() ?? 0,
            averageHeartRateBPM: average(heartRates), maxHeartRateBPM: heartRates.max(),
            averageCadenceRPM: average(pedalling), maxCadenceRPM: pedalling.max(),
            vehiclePassCount: passes.count
        )
        summary.speedSampleCount = moving.count
        summary.hrSampleCount = heartRates.count
        summary.cadenceSampleCount = pedalling.count
        summary.cadenceSecondsByRPM = Dictionary(grouping: pedalling, by: \.self).mapValues { TimeInterval($0.count) }
        summary.cadenceCoastingSeconds = TimeInterval(cadences.count - pedalling.count)
        summary.trackSegmentIndex = seconds.last?.segmentIndex ?? 0
        summary.pauses = pauses
        return summary
    }

    // MARK: - As a planned route

    /// The track as a route to follow, thinned so GPS scatter at a stop doesn't read as turns.
    var routeCoordinates: [RouteCoordinate] {
        var kept: [RouteCoordinate] = []
        for second in seconds {
            let next = RouteCoordinate(
                latitude: second.latitude, longitude: second.longitude, elevationMeters: second.altitudeMeters
            )
            if let last = kept.last, RouteGeometry.distanceMeters([last, next]) < 10 { continue }
            kept.append(next)
        }
        return kept
    }

    /// The way the rider is heading at `index`, over a few seconds so it doesn't twitch.
    func course(at index: Int) -> Double {
        let from = seconds[max(index - 2, 0)], to = seconds[min(index + 2, seconds.count - 1)]
        let east = (to.longitude - from.longitude) * cos(from.latitude * .pi / 180)
        let degrees = atan2(east, to.latitude - from.latitude) * 180 / .pi
        return degrees < 0 ? degrees + 360 : degrees
    }
}
#endif
