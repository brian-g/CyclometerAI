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

    /// Ten minutes on a trainer, 3 km by the wheel, with GPS wandering under 20 m.
    static let trainerTrack = (0..<600).map { point($0, north: Double($0 % 20)) }
    private static let outdoorTrack = (0..<600).map { point($0, north: Double($0) * 5) }

    @Test("The wheel covers ground while GPS wanders a few metres: indoor")
    func trainer() {
        #expect(IndoorRide.isIndoor(Self.trainerTrack))
    }

    @Test("The same wheel distance with GPS moving along: not indoor")
    func outdoor() {
        #expect(!IndoorRide.isIndoor(Self.outdoorTrack))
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

    // MARK: - Backfill (#831)

    private struct ReadFailed: Error {}

    @Test("backfill stores the answer for every unchecked ride, and counts the indoor ones")
    func backfillStoresAnswers() async {
        let trainer = UUID(1), outdoor = UUID(2), trackless = UUID(3)
        let saved = LockIsolated<[UUID: Bool]>([:])

        let count = await withDependencies {
            $0.persistenceClient = .mock(
                trackPoints: [trainer: Self.trainerTrack, outdoor: Self.outdoorTrack],
                rideIdsMissingIndoorCheck: [trainer, outdoor, trackless],
                onSaveRideIsIndoor: { id, isIndoor in saved.withValue { $0[id] = isIndoor } }
            )
        } operation: {
            await IndoorRide.backfill()
        }

        #expect(count == 1)
        #expect(saved.value == [trainer: true, outdoor: false, trackless: false])
    }

    @Test("a ride deleted during its check doesn't end the batch, and isn't counted")
    func backfillSkipsDeletedRide() async {
        let deleted = UUID(1), next = UUID(2)
        let saved = LockIsolated<[UUID]>([])

        let count = await withDependencies {
            var client = PersistenceClient.mock(
                trackPoints: [deleted: Self.trainerTrack, next: Self.trainerTrack],
                rideIdsMissingIndoorCheck: [deleted, next]
            )
            client.saveRideIsIndoor = { id, _ in
                guard id != deleted else { throw PersistenceError.rideNotFound }
                saved.withValue { $0.append(id) }
            }
            $0.persistenceClient = client
        } operation: {
            await IndoorRide.backfill()
        }

        #expect(count == 1)
        #expect(saved.value == [next])
    }

    /// An unread track must not be stored as "not indoor", which would be final.
    @Test("a failed read stores nothing and leaves the rest to the next launch")
    func backfillStopsAtFailedRead() async {
        let saves = LockIsolated(0)

        let count = await withDependencies {
            var client = PersistenceClient.mock(
                rideIdsMissingIndoorCheck: [UUID(1), UUID(2)],
                onSaveRideIsIndoor: { _, _ in saves.withValue { $0 += 1 } }
            )
            client.fetchTrackPoints = { id in
                guard id != UUID(1) else { throw ReadFailed() }
                return Self.trainerTrack
            }
            $0.persistenceClient = client
        } operation: {
            await IndoorRide.backfill()
        }

        #expect(count == 0)
        #expect(saves.value == 0)
    }
}
