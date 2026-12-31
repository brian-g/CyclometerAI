import ComposableArchitecture
import Foundation
import Testing
@testable import Cyclometer

@Suite("IndoorRide — a trainer ride, for Strava's trainer flag")
struct IndoorRideTests {

    /// A second of riding `north` metres from the start.
    private static func point(_ second: Int, north: Double = 0, mps: Double = 5, source: SensorSource = .bleWheel,
                              trusted: Bool = true, accuracy: Double = 10) -> TrackPointDTO {
        TrackPointDTO(
            rideId: UUID(0), timestamp: Date(timeIntervalSinceReferenceDate: Double(second)),
            latitude: 36 + north / 110_970, longitude: -79, horizontalAccuracyMeters: accuracy,
            speedMPS: mps, speedSource: source, heartRateSource: .none, isPositionTrusted: trusted
        )
    }

    @Test("The wheel covers ground while GPS wanders a few metres: indoor")
    func trainer() {
        #expect(IndoorRide.isIndoor((0..<600).map { Self.point($0, north: Double($0 % 20)) }))
    }

    @Test("The same wheel distance with GPS moving along: not indoor")
    func outdoor() {
        #expect(!IndoorRide.isIndoor((0..<600).map { Self.point($0, north: Double($0) * 5) }))
    }

    @Test("GPS speed alone never makes a ride indoor")
    func noWheelSensor() {
        #expect(!IndoorRide.isIndoor((0..<600).map { Self.point($0, source: .gps) }))
    }

    @Test("Nothing recorded: not indoor")
    func noPoints() {
        #expect(!IndoorRide.isIndoor([]))
    }

    @Test("A ride whose GPS stops soon after the start went somewhere: not indoor")
    func gpsStops() {
        #expect(!IndoorRide.isIndoor((0..<600).map { Self.point($0, north: Double(min($0, 10)) * 5, trusted: $0 <= 10) }))
    }

    @Test("Fixes too vague to show a move, as with Precise Location off: not indoor")
    func vagueFixes() {
        #expect(!IndoorRide.isIndoor((0..<600).map { Self.point($0, trusted: $0 % 60 == 0, accuracy: 3_000) }))
    }

    @Test("From 500 m of wheel distance", arguments: [(99, false), (100, true)])
    func wheelThreshold(seconds: Int, isIndoor: Bool) {
        #expect(IndoorRide.isIndoor((0..<seconds).map { Self.point($0) }) == isIndoor)
    }

    @Test("Up to a 75 m spread", arguments: [(74.0, true), (76.0, false)])
    func spreadThreshold(north: Double, isIndoor: Bool) {
        let points = (0..<200).map { Self.point($0, north: $0 == 100 ? north : 0) }
        #expect(IndoorRide.isIndoor(points) == isIndoor)
    }

    @Test("A position the GPS filter held back doesn't count toward the spread")
    func untrustedPositionIgnored() {
        let points = (0..<200).map { Self.point($0, north: $0 == 100 ? 400 : 0, trusted: $0 != 100) }
        #expect(IndoorRide.isIndoor(points))
    }
}
