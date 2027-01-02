import ComposableArchitecture
import Foundation
import SwiftData
import Testing
@testable import Cyclometer

@Suite("PersistenceClient")
struct PersistenceClientTests {

    /// Fresh in-memory CoreData + SwiftData stacks per test — no shared state, no disk I/O.
    /// The SwiftData stack is returned alongside the client so Ride tests can also
    /// fetch directly against it when asserting on state the client doesn't expose
    /// as a DTO (e.g. `recordingState`).
    static func makeLiveClient() -> (client: PersistenceClient, swiftDataStack: SwiftDataStack) {
        let coreDataStack = CoreDataStack(inMemory: true)
        let swiftDataStack = SwiftDataStack(inMemory: true)
        let client = PersistenceClient.live(
            coreDataContainer: coreDataStack.container,
            modelContainer: swiftDataStack.container
        )
        return (client, swiftDataStack)
    }

    /// A live client whose ride exports resolve under `documentsDirectory`, as the app's resolve
    /// under the real `Documents/` (#546).
    static func makeLiveClient(
        documentsDirectory: URL
    ) -> (client: PersistenceClient, swiftDataStack: SwiftDataStack) {
        withDependencies {
            $0.gpxDocumentsDirectory = documentsDirectory
        } operation: {
            makeLiveClient()
        }
    }

    /// The URL a row stored for `fileURL` before iOS moved the app's container (#546): the same
    /// file name, under a container that no longer exists.
    static func movedContainerURL(of fileURL: URL) -> URL {
        URL(filePath: "/var/mobile/Containers/Data/Application/\(UUID().uuidString)/Documents/Rides", directoryHint: .isDirectory)
            .appending(component: fileURL.lastPathComponent)
    }

    @Test("flushed points are queryable by rideId, ordered by timestamp")
    func flushAndFetchRoundTrip() async throws {
        let (client, _) = Self.makeLiveClient()
        let rideId = UUID()
        let otherRideId = UUID()
        let base = Date()

        let points = (0..<5).map { offset in
            TrackPointDTO(
                rideId: rideId,
                timestamp: base.addingTimeInterval(TimeInterval(offset)),
                latitude: 37.0 + Double(offset),
                longitude: -122.0,
                altitudeMeters: 10,
                horizontalAccuracyMeters: 5,
                speedMPS: 4.5,
                speedSource: .gps,
                heartRateBPM: 140,
                heartRateSource: .bleHR,
                cadenceRPM: 85,
                powerWatts: nil
            )
        }
        let otherRidePoint = TrackPointDTO(
            rideId: otherRideId,
            timestamp: base,
            latitude: 0,
            longitude: 0,
            altitudeMeters: 0,
            horizontalAccuracyMeters: 0,
            speedMPS: nil,
            speedSource: .none,
            heartRateBPM: nil,
            heartRateSource: .none,
            cadenceRPM: nil,
            powerWatts: nil
        )

        try await client.flushTrackPoints(points.shuffled() + [otherRidePoint])

        let fetched = try await client.fetchTrackPoints(rideId)
        #expect(fetched.count == 5)
        #expect(fetched.map(\.rideId) == Array(repeating: rideId, count: 5))
        #expect(fetched.map(\.timestamp) == points.map(\.timestamp))
    }

    @Test("nil sensor fields round-trip as nil, not as their CoreData sentinel value")
    func sentinelFieldsRoundTripAsNil() async throws {
        let (client, _) = Self.makeLiveClient()
        let rideId = UUID()
        let point = TrackPointDTO(
            rideId: rideId,
            timestamp: Date(),
            latitude: 1,
            longitude: 2,
            altitudeMeters: 3,
            horizontalAccuracyMeters: 4,
            speedMPS: nil,
            speedSource: .none,
            heartRateBPM: nil,
            heartRateSource: .none,
            cadenceRPM: nil,
            powerWatts: nil
        )

        try await client.flushTrackPoints([point])

        let fetched = try await client.fetchTrackPoints(rideId)
        #expect(fetched.count == 1)
        #expect(fetched[0].speedMPS == nil)
        #expect(fetched[0].heartRateBPM == nil)
        #expect(fetched[0].cadenceRPM == nil)
        #expect(fetched[0].powerWatts == nil)
    }

    @Test("altitude round-trips as nil when invalid, and as itself below sea level (#303)")
    func altitudeRoundTrips() async throws {
        let (client, _) = Self.makeLiveClient()
        let rideId = UUID()
        let base = Date()
        // No sentinel can stand for "invalid": −28 m is Death Valley's road, not a marker.
        let points = [nil, -28.0, 0].enumerated().map { offset, altitude in
            TrackPointDTO(
                rideId: rideId, timestamp: base.addingTimeInterval(TimeInterval(offset)),
                latitude: 1, longitude: 2, altitudeMeters: altitude, horizontalAccuracyMeters: 4,
                speedSource: .none, heartRateSource: .none
            )
        }

        try await client.flushTrackPoints(points)

        let fetched = try await client.fetchTrackPoints(rideId)
        #expect(fetched.map(\.altitudeMeters) == [nil, -28.0, 0])
    }

    @Test("an untrusted point round-trips its flag and comes back on the line between its trusted neighbours")
    func untrustedPointIsInterpolatedOnFetch() async throws {
        let (client, _) = Self.makeLiveClient()
        let rideId = UUID()
        // Whole seconds, so the fraction along the line is exactly a half.
        let base = Date(timeIntervalSinceReferenceDate: 800_000_000)
        // The middle second was recorded under a poor fix, at the last trusted position, held.
        let points = [(0.0, 10.0, true), (1, 10, false), (2, 12, true)].map { second, latitude, trusted in
            TrackPointDTO(
                rideId: rideId, timestamp: base.addingTimeInterval(second),
                latitude: latitude, longitude: 20, horizontalAccuracyMeters: trusted ? 2 : 35,
                speedSource: .none, heartRateBPM: 130, heartRateSource: .bleHR, isPositionTrusted: trusted
            )
        }

        try await client.flushTrackPoints(points)

        let fetched = try await client.fetchTrackPoints(rideId)
        #expect(fetched.map(\.isPositionTrusted) == [true, false, true])
        #expect(fetched.map(\.latitude) == [10, 11, 12])
        #expect(fetched.map(\.heartRateBPM) == [130, 130, 130])
    }

    @Test("a zero sensor reading round-trips as 0, not as nil")
    func zeroSensorReadingsRoundTripAsZero() async throws {
        let (client, _) = Self.makeLiveClient()
        let rideId = UUID()
        // The coasting/stopped rider: every sensor is connected and reporting, and every
        // one of them legitimately reads 0. Storing 0 as the "no reading" sentinel used
        // to erase these on the way back out, so the GPX dropped the elements entirely
        // and misreported an active sensor as absent (#211).
        let point = TrackPointDTO(
            rideId: rideId,
            timestamp: Date(),
            latitude: 1,
            longitude: 2,
            altitudeMeters: 3,
            horizontalAccuracyMeters: 4,
            speedMPS: 0,
            speedSource: .gps,
            heartRateBPM: 0,
            heartRateSource: .bleHR,
            cadenceRPM: 0,
            powerWatts: 0
        )

        try await client.flushTrackPoints([point])

        let fetched = try await client.fetchTrackPoints(rideId)
        #expect(fetched.count == 1)
        #expect(fetched[0].speedMPS == 0)
        #expect(fetched[0].heartRateBPM == 0)
        #expect(fetched[0].cadenceRPM == 0)
        #expect(fetched[0].powerWatts == 0)
    }

    @Test("fetchTrackPoints for an unknown rideId returns empty, not an error")
    func fetchUnknownRideIdIsEmpty() async throws {
        let (client, _) = Self.makeLiveClient()
        let fetched = try await client.fetchTrackPoints(UUID())
        #expect(fetched.isEmpty)
    }

    @Test("testValue never persists or returns data")
    func testValueIsInert() async throws {
        let client = PersistenceClient.testValue
        try await client.flushTrackPoints([
            TrackPointDTO(rideId: UUID(), timestamp: Date(), latitude: 0, longitude: 0, altitudeMeters: 0, horizontalAccuracyMeters: 0, speedSource: .none, heartRateSource: .none)
        ])
        #expect(try await client.fetchTrackPoints(UUID()).isEmpty)
        #expect(try await client.fetchRide(UUID()) == RideExportMetadata(title: "", startedAt: .init(timeIntervalSince1970: 0)))
        #expect(try await client.fetchVehiclePassEvents(UUID()).isEmpty)
        #expect(try await client.fetchResumableRide() == nil)
        #expect(try await client.importRoute(ImportedRoute(coordinates: [], cuePoints: [])) == .empty)
        #expect(try await client.fetchRoutes().isEmpty)
        #expect(try await client.fetchRoute(UUID()) == nil)
        #expect(try await client.fetchRouteRides(UUID()).isEmpty)
        try await client.createRide(UUID(), Date(), nil)
        let update = RideSummaryUpdate(rideId: UUID(), durationSeconds: 0, distanceMeters: 0, averageSpeedMPS: 0, maxSpeedMPS: 0)
        try await client.updateRideSummary(update)
        try await client.appendVehiclePassEvents([VehiclePassEventDTO(
            rideId: UUID(), timestamp: Date(), latitude: 0, longitude: 0,
            alertLevelAtPass: .clear, riderSpeedKph: 0, estimatedPassSpeedKph: nil
        )])
    }

    @Test("testValue fails a test that ends, deletes or rewrites ride data without stubbing it (#727)")
    func testValueFailsUnstubbedRideDataWrites() async {
        let client = PersistenceClient.testValue
        let update = RideSummaryUpdate(rideId: UUID(), durationSeconds: 0, distanceMeters: 0, averageSpeedMPS: 0, maxSpeedMPS: 0)
        await withKnownIssue { try await client.finalizeRide(UUID(), Date(), update, nil, .owed) }
        await withKnownIssue { try await client.finalizeRideWithoutWorkout(UUID(), Date(), update) }
        await withKnownIssue { try await client.deleteRide(UUID()) }
        await withKnownIssue { try await client.deleteRoute(UUID()) }
        await withKnownIssue { try await client.replaceRideGPX(UUID(), Data()) }
    }

    @Test("mock returns exactly what it is scripted with, and reports flushed points")
    func mockReturnsScriptedValues() async throws {
        let rideId = UUID()
        let scripted = [TrackPointDTO(rideId: rideId, timestamp: Date(), latitude: 1, longitude: 1, altitudeMeters: 0, horizontalAccuracyMeters: 0, speedSource: .gps, heartRateSource: .bleHR)]
        let scriptedRideMetadata = RideExportMetadata(title: "Evening Ride", startedAt: Date())
        let scriptedPassEvents = [VehiclePassEventDTO(
            rideId: rideId, timestamp: Date(), latitude: 3, longitude: 4,
            alertLevelAtPass: .advisory, riderSpeedKph: 22, estimatedPassSpeedKph: nil
        )]
        let scriptedResumableRide = RideSummaryUpdate(
            rideId: rideId, recordingState: .paused,
            durationSeconds: 300, distanceMeters: 1_500, averageSpeedMPS: 5, maxSpeedMPS: 9
        )
        let flushed = LockIsolated<[TrackPointDTO]>([])
        let createdRide = LockIsolated<(UUID, Date, RouteReference?)?>(nil)
        let updatedSummary = LockIsolated<RideSummaryUpdate?>(nil)
        let finalizedRide = LockIsolated<(UUID, Date, RideSummaryUpdate, URL?)?>(nil)
        let appendedPassEvents = LockIsolated<[VehiclePassEventDTO]>([])
        let client = PersistenceClient.mock(
            trackPoints: [rideId: scripted],
            rideExportMetadata: [rideId: scriptedRideMetadata],
            vehiclePassEvents: [rideId: scriptedPassEvents],
            resumableRide: scriptedResumableRide,
            onFlush: { flushed.setValue($0) },
            onCreateRide: { createdRide.setValue(($0, $1, $2)) },
            onUpdateRideSummary: { updatedSummary.setValue($0) },
            onFinalizeRide: { id, endedAt, summary, url, _ in finalizedRide.setValue((id, endedAt, summary, url)) },
            onAppendVehiclePassEvents: { appendedPassEvents.setValue($0) }
        )

        #expect(try await client.fetchTrackPoints(rideId) == scripted)
        #expect(try await client.fetchTrackPoints(UUID()).isEmpty)
        #expect(try await client.fetchRide(rideId) == scriptedRideMetadata)
        #expect(try await client.fetchVehiclePassEvents(rideId) == scriptedPassEvents)
        #expect(try await client.fetchVehiclePassEvents(UUID()).isEmpty)
        #expect(try await client.fetchResumableRide() == scriptedResumableRide)

        try await client.flushTrackPoints(scripted)
        #expect(flushed.value == scripted)

        let startedAt = Date()
        let route = RouteReference(id: UUID(), name: "Sauratown Loop")
        try await client.createRide(rideId, startedAt, route)
        #expect(createdRide.value?.0 == rideId)
        #expect(createdRide.value?.1 == startedAt)
        #expect(createdRide.value?.2 == route)

        let summary = RideSummaryUpdate(rideId: rideId, durationSeconds: 120, distanceMeters: 500, averageSpeedMPS: 4, maxSpeedMPS: 9)
        try await client.updateRideSummary(summary)
        #expect(updatedSummary.value == summary)

        let endedAt = Date()
        let gpxURL = URL(string: "file:///tmp/scripted.gpx")!
        try await client.finalizeRide(rideId, endedAt, summary, gpxURL, .owed)
        #expect(finalizedRide.value?.0 == rideId)
        #expect(finalizedRide.value?.1 == endedAt)
        #expect(finalizedRide.value?.2 == summary)
        #expect(finalizedRide.value?.3 == gpxURL)

        let passEvent = VehiclePassEventDTO(
            rideId: rideId, timestamp: Date(), latitude: 1, longitude: 2,
            alertLevelAtPass: .caution, riderSpeedKph: 25, estimatedPassSpeedKph: 55
        )
        try await client.appendVehiclePassEvents([passEvent])
        #expect(appendedPassEvents.value == [passEvent])
    }

    @Test("mock's fetchRide throws rideNotFound for an unscripted rideId, matching live")
    func mockFetchRideThrowsForUnscriptedRideId() async throws {
        let client = PersistenceClient.mock(rideExportMetadata: [UUID(): RideExportMetadata(title: "Other Ride", startedAt: Date())])
        await #expect(throws: PersistenceError.rideNotFound) {
            try await client.fetchRide(UUID())
        }
    }

    // MARK: - Ride

    @Test("createRide persists a Ride with the given id, startedAt, and .active state")
    func createRidePersists() async throws {
        let (client, swiftDataStack) = Self.makeLiveClient()
        let rideId = UUID()
        let startedAt = Date()

        try await client.createRide(rideId, startedAt, nil)

        let ride = try Self.fetchRide(rideId, from: swiftDataStack)
        #expect(ride.id == rideId)
        #expect(ride.startedAt == startedAt)
        #expect(ride.recordingState == .active)
        #expect(ride.endedAt == nil)
    }

    @Test("updateRideSummary writes aggregate metrics onto the existing Ride")
    func updateRideSummaryWritesAggregates() async throws {
        let (client, swiftDataStack) = Self.makeLiveClient()
        let rideId = UUID()
        try await client.createRide(rideId, Date(), nil)

        let update = RideSummaryUpdate(
            rideId: rideId,
            recordingState: .paused,
            durationSeconds: 1800,
            distanceMeters: 12_000,
            averageSpeedMPS: 6.5,
            maxSpeedMPS: 14.2,
            averageHeartRateBPM: 142,
            maxHeartRateBPM: 178,
            averageCadenceRPM: 82,
            maxCadenceRPM: 110,
            vehiclePassCount: nil,
            isAutoPaused: true,
            zeroSpeedSeconds: 7,
            speedSampleCount: 900,
            hrSampleCount: 850,
            cadenceSampleCount: 700,
            cadenceSecondsByRPM: [64: 120, 78: 300, 90: 900, 101: 45, 118: 20],
            cadenceCoastingSeconds: 240
        )
        try await client.updateRideSummary(update)

        let ride = try Self.fetchRide(rideId, from: swiftDataStack)
        #expect(ride.recordingState == .paused)
        #expect(ride.durationSeconds == update.durationSeconds)
        #expect(ride.distanceMeters == update.distanceMeters)
        #expect(ride.averageSpeedMPS == update.averageSpeedMPS)
        #expect(ride.maxSpeedMPS == update.maxSpeedMPS)
        #expect(ride.averageHeartRateBPM == update.averageHeartRateBPM)
        #expect(ride.maxHeartRateBPM == update.maxHeartRateBPM)
        #expect(ride.averageCadenceRPM == update.averageCadenceRPM)
        #expect(ride.maxCadenceRPM == update.maxCadenceRPM)
        #expect(ride.isAutoPaused == true)
        #expect(ride.zeroSpeedSeconds == 7)
        #expect(ride.speedSampleCount == 900)
        #expect(ride.hrSampleCount == 850)
        #expect(ride.cadenceSampleCount == 700)
        #expect(ride.cadenceSecondsByRPM == [64: 120, 78: 300, 90: 900, 101: 45, 118: 20])
        #expect(ride.cadenceCoastingSeconds == 240)
    }

    @Test("updateRideSummary preserves an existing vehiclePassCount when the incoming update is nil")
    func updateRideSummaryPreservesVehiclePassCountWhenNil() async throws {
        let (client, swiftDataStack) = Self.makeLiveClient()
        let rideId = UUID()
        try await client.createRide(rideId, Date(), nil)
        try await client.updateRideSummary(RideSummaryUpdate(
            rideId: rideId, durationSeconds: 60, distanceMeters: 200,
            averageSpeedMPS: 3, maxSpeedMPS: 5, vehiclePassCount: 4
        ))

        try await client.updateRideSummary(RideSummaryUpdate(
            rideId: rideId, durationSeconds: 90, distanceMeters: 300,
            averageSpeedMPS: 3.2, maxSpeedMPS: 5, vehiclePassCount: nil
        ))

        let ride = try Self.fetchRide(rideId, from: swiftDataStack)
        #expect(ride.vehiclePassCount == 4)
        #expect(ride.distanceMeters == 300)
    }

    @Test("updateRideSummary on an unknown rideId throws rideNotFound")
    func updateRideSummaryUnknownRideThrows() async throws {
        let (client, _) = Self.makeLiveClient()
        let update = RideSummaryUpdate(rideId: UUID(), durationSeconds: 0, distanceMeters: 0, averageSpeedMPS: 0, maxSpeedMPS: 0)
        await #expect(throws: PersistenceError.rideNotFound) {
            try await client.updateRideSummary(update)
        }
    }

    @Test("finalizeRide writes final aggregates, endedAt, recordingState .ended, and gpxFileURL in one call")
    func finalizeRideSetsEndedState() async throws {
        let (client, swiftDataStack) = Self.makeLiveClient()
        let rideId = UUID()
        try await client.createRide(rideId, Date(), nil)
        let update = RideSummaryUpdate(
            rideId: rideId, recordingState: .ended,
            durationSeconds: 900, distanceMeters: 5_000, averageSpeedMPS: 5, maxSpeedMPS: 10
        )

        let endedAt = Date()
        let gpxURL = URL(string: "file:///tmp/ride.gpx")!
        try await client.finalizeRide(rideId, endedAt, update, gpxURL, .owed)

        let ride = try Self.fetchRide(rideId, from: swiftDataStack)
        #expect(ride.endedAt == endedAt)
        #expect(ride.recordingState == .ended)
        #expect(ride.distanceMeters == update.distanceMeters)
        #expect(ride.gpxFileURL == gpxURL)
    }

    @Test("finalizeRide always sets recordingState .ended regardless of the summary's recordingState")
    func finalizeRideForcesEndedRegardlessOfSummary() async throws {
        let (client, swiftDataStack) = Self.makeLiveClient()
        let rideId = UUID()
        try await client.createRide(rideId, Date(), nil)
        // A caller passing a stale/mismatched recordingState (e.g. .active) still
        // ends up .ended — finalizeRide is the one place that owns this transition.
        let update = RideSummaryUpdate(
            rideId: rideId, recordingState: .active,
            durationSeconds: 900, distanceMeters: 5_000, averageSpeedMPS: 5, maxSpeedMPS: 10
        )

        try await client.finalizeRide(rideId, Date(), update, nil, .owed)

        let ride = try Self.fetchRide(rideId, from: swiftDataStack)
        #expect(ride.recordingState == .ended)
    }

    @Test("finalizeRide on an unknown rideId throws rideNotFound")
    func finalizeRideUnknownRideThrows() async throws {
        let (client, _) = Self.makeLiveClient()
        let update = RideSummaryUpdate(rideId: UUID(), durationSeconds: 0, distanceMeters: 0, averageSpeedMPS: 0, maxSpeedMPS: 0)
        await #expect(throws: PersistenceError.rideNotFound) {
            try await client.finalizeRide(UUID(), Date(), update, nil, .owed)
        }
    }

    // MARK: - Map thumbnail (#177)

    @Test("saveRideMapThumbnail stores both appearances on the ride, each in its own field")
    func saveRideMapThumbnailRoundTrips() async throws {
        let (client, swiftDataStack) = Self.makeLiveClient()
        let rideId = UUID()
        try await client.createRide(rideId, Date(), nil)
        let light = Data("light".utf8)
        let dark = Data("dark".utf8)

        try await client.saveRideMapThumbnail(rideId, light, dark)

        let ride = try Self.fetchRide(rideId, from: swiftDataStack)
        #expect(ride.mapThumbnailLight == light)
        #expect(ride.mapThumbnailDark == dark)
    }

    @Test("saveRideMapThumbnail on an unknown rideId throws rideNotFound")
    func saveRideMapThumbnailUnknownRideThrows() async throws {
        let (client, _) = Self.makeLiveClient()
        await #expect(throws: PersistenceError.rideNotFound) {
            try await client.saveRideMapThumbnail(UUID(), Data(), Data())
        }
    }

    @Test("fetchRideIdsMissingMapThumbnail returns finished rides without a thumbnail, newest first")
    func ridesMissingMapThumbnail() async throws {
        let (client, _) = Self.makeLiveClient()
        let update = { (id: UUID) in
            RideSummaryUpdate(rideId: id, recordingState: .ended,
                              durationSeconds: 60, distanceMeters: 100, averageSpeedMPS: 2, maxSpeedMPS: 3)
        }
        let base = Date(timeIntervalSince1970: 1_000_000)
        let older = UUID(), newer = UUID(), captured = UUID(), inProgress = UUID()
        for (offset, id) in [older, newer, captured, inProgress].enumerated() {
            try await client.createRide(id, base.addingTimeInterval(TimeInterval(offset) * 3_600), nil)
        }
        for id in [older, newer, captured] {
            try await client.finalizeRide(id, base.addingTimeInterval(86_400), update(id), nil, .owed)
        }
        try await client.saveRideMapThumbnail(captured, Data([1]), Data([2]))

        // Not the captured one, and not the ride still being recorded.
        #expect(try await client.fetchRideIdsMissingMapThumbnail() == [newer, older])
    }

    // MARK: - Apple Health workout (#277)

    @Test("finalizeRide makes a ride owed its workout, carrying its span, distance and moving time; an in-progress ride is not owed")
    func finalizeMakesRideOwedWorkout() async throws {
        let (client, _) = Self.makeLiveClient()
        let startedAt = Date(timeIntervalSince1970: 1_000_000)
        let endedAt = startedAt.addingTimeInterval(3_600)
        let finished = UUID(), inProgress = UUID()
        try await client.createRide(finished, startedAt, nil)
        try await client.createRide(inProgress, startedAt.addingTimeInterval(7_200), nil)
        #expect(try await client.fetchRidesOwedHealthWorkout().isEmpty)

        try await client.finalizeRide(finished, endedAt, RideSummaryUpdate(
            rideId: finished, recordingState: .ended,
            durationSeconds: 3_300, distanceMeters: 21_000, averageSpeedMPS: 6.4, maxSpeedMPS: 11
        ), nil, .owed)

        #expect(try await client.fetchRidesOwedHealthWorkout() == [OwedHealthWorkout(
            rideId: finished, startedAt: startedAt, endedAt: endedAt,
            distanceMeters: 21_000, movingSeconds: 3_300
        )])
    }

    /// #631: the remembered Sync To choice decides the finalize, and S10's close can change it.
    @Test("finalizeRide with Apple Health off leaves the ride not owed; setHealthWorkoutStatus sets and clears it")
    func healthWorkoutOwedFollowsTheChoice() async throws {
        let (client, _) = Self.makeLiveClient()
        let startedAt = Date(timeIntervalSince1970: 1_000_000)
        let rideId = UUID()
        try await client.createRide(rideId, startedAt, nil)

        try await client.finalizeRide(rideId, startedAt.addingTimeInterval(3_600), RideSummaryUpdate(
            rideId: rideId, recordingState: .ended,
            durationSeconds: 3_300, distanceMeters: 21_000, averageSpeedMPS: 6.4, maxSpeedMPS: 11
        ), nil, .none)
        #expect(try await client.fetchRidesOwedHealthWorkout().isEmpty)

        try await client.setHealthWorkoutStatus(rideId, .owed)
        #expect(try await client.fetchRidesOwedHealthWorkout().map(\.rideId) == [rideId])

        try await client.setHealthWorkoutStatus(rideId, .none)
        #expect(try await client.fetchRidesOwedHealthWorkout().isEmpty)
    }

    // MARK: - Deferred while Free (#793)

    /// Finished rides, one per status given.
    private static func finishRides(_ statuses: [HealthWorkoutStatus], _ client: PersistenceClient) async throws -> [UUID] {
        let base = Date(timeIntervalSince1970: 1_000_000)
        var ids: [UUID] = []
        for (offset, status) in statuses.enumerated() {
            let id = UUID()
            let startedAt = base.addingTimeInterval(TimeInterval(offset) * 3_600)
            try await client.createRide(id, startedAt, nil)
            try await client.finalizeRide(id, startedAt.addingTimeInterval(1_800), RideSummaryUpdate(
                rideId: id, recordingState: .ended,
                durationSeconds: 60, distanceMeters: 100, averageSpeedMPS: 2, maxSpeedMPS: 3
            ), nil, status)
            ids.append(id)
        }
        return ids
    }

    @Test("a deferred ride isn't owed, so the launch backfill skips it, until every deferred ride is made owed")
    func deferredRidesWaitThenBecomeOwed() async throws {
        let (client, swiftDataStack) = Self.makeLiveClient()
        let ids = try await Self.finishRides([.deferred, .none, .deferred], client)

        let deferred = try Self.fetchRide(ids[0], from: swiftDataStack)
        #expect(deferred.isHealthWorkoutDeferred)
        #expect(!deferred.isHealthWorkoutOwed)
        #expect(try await client.fetchRidesOwedHealthWorkout().isEmpty)
        #expect(try await client.countRidesDeferredHealthWorkout() == 2)

        try await client.oweDeferredHealthWorkouts()

        #expect(try await client.countRidesDeferredHealthWorkout() == 0)
        #expect(try await client.fetchRidesOwedHealthWorkout().map(\.rideId) == [ids[2], ids[0]])
        #expect(try !Self.fetchRide(ids[1], from: swiftDataStack).isHealthWorkoutOwed)
    }

    @Test("making a deferred ride owed, or settling it, clears the deferral")
    func laterStatusReplacesDeferral() async throws {
        let (client, _) = Self.makeLiveClient()
        let ids = try await Self.finishRides([.deferred, .deferred], client)

        try await client.setHealthWorkoutStatus(ids[0], .owed)
        #expect(try await client.countRidesDeferredHealthWorkout() == 1)
        try await client.settleRideHealthWorkout(ids[1])
        #expect(try await client.countRidesDeferredHealthWorkout() == 0)
        #expect(try await client.fetchRidesOwedHealthWorkout().map(\.rideId) == [ids[0]])
    }

    @Test("a deferred ride deleted before it's added writes nothing to Health; the rest are written")
    func deletedDeferredRideWritesNothing() async throws {
        let (client, _) = Self.makeLiveClient()
        let ids = try await Self.finishRides([.deferred, .deferred], client)
        let written = LockIsolated<[UUID]>([])

        try await client.deleteRide(ids[0])
        #expect(try await client.countRidesDeferredHealthWorkout() == 1)
        try await client.oweDeferredHealthWorkouts()
        await withDependencies {
            $0.persistenceClient = client
            $0.healthKitClient = .mock(onSaveWorkout: { workout in written.withValue { $0.append(workout.rideId) } })
        } operation: {
            _ = await RideHealthWorkout.backfill()
        }

        #expect(written.value == [ids[1]])
    }

    /// #606: a launch close-out with no ride-end marker is ended and never owed its workout in
    /// one write, so no read can find it owed in between. Still owed what the other backfills
    /// give it: its finish stats and its thumbnail.
    @Test("finalizeRideWithoutWorkout ends the ride with no export and never makes it owed a workout")
    func finalizeWithoutWorkoutIsNeverOwed() async throws {
        let (client, swiftDataStack) = Self.makeLiveClient()
        let startedAt = Date(timeIntervalSince1970: 1_000_000)
        let relaunch = startedAt.addingTimeInterval(36_000)
        let rideId = UUID()
        try await client.createRide(rideId, startedAt, nil)

        try await client.finalizeRideWithoutWorkout(rideId, relaunch, RideSummaryUpdate(
            rideId: rideId, recordingState: .active,
            durationSeconds: 1_200, distanceMeters: 8_000, averageSpeedMPS: 6.6, maxSpeedMPS: 11
        ))

        let ride = try Self.fetchRide(rideId, from: swiftDataStack)
        #expect(ride.recordingState == .ended)
        #expect(ride.endedAt == relaunch)
        #expect(ride.gpxFileURL == nil)
        #expect(ride.distanceMeters == 8_000)
        #expect(ride.isHealthWorkoutOwed == false)
        #expect(ride.isFinishStatsOwed)
        #expect(try await client.fetchRidesOwedHealthWorkout().isEmpty)
        #expect(try await client.fetchRideIdsMissingMapThumbnail() == [rideId])
    }

    @Test("fetchRidesOwedHealthWorkout is newest first, and a settled ride leaves it")
    func settledRideLeavesOwedList() async throws {
        let (client, swiftDataStack) = Self.makeLiveClient()
        let base = Date(timeIntervalSince1970: 1_000_000)
        let older = UUID(), newer = UUID(), settled = UUID()
        for (offset, id) in [older, newer, settled].enumerated() {
            try await client.createRide(id, base.addingTimeInterval(TimeInterval(offset) * 3_600), nil)
            try await client.finalizeRide(id, base.addingTimeInterval(86_400), RideSummaryUpdate(
                rideId: id, recordingState: .ended,
                durationSeconds: 60, distanceMeters: 100, averageSpeedMPS: 2, maxSpeedMPS: 3
            ), nil, .owed)
        }

        try await client.settleRideHealthWorkout(settled)

        #expect(try await client.fetchRidesOwedHealthWorkout().map(\.rideId) == [newer, older])
        #expect(try Self.fetchRide(settled, from: swiftDataStack).isHealthWorkoutOwed == false)
    }

    @Test("settleRideHealthWorkout on an unknown rideId throws rideNotFound")
    func settleUnknownRideThrows() async throws {
        let (client, _) = Self.makeLiveClient()
        await #expect(throws: PersistenceError.rideNotFound) {
            try await client.settleRideHealthWorkout(UUID())
        }
    }

    // MARK: - Sync records (#630)

    @Test("saveSyncRecord keeps isSyncOwed in step with the record's status, replacing the service's earlier record")
    func saveSyncRecordKeepsOwedFlag() async throws {
        let (client, swiftDataStack) = Self.makeLiveClient()
        let rideId = UUID()
        try await client.createRide(rideId, Date(timeIntervalSince1970: 1_000_000), nil)

        for status in [SyncStatus.pending, .uploading, .processing, .synced, .failed] {
            try await client.saveSyncRecord(rideId, RideSyncRecord(service: .strava, status: status))
            let ride = try Self.fetchRide(rideId, from: swiftDataStack)
            #expect(ride.isSyncOwed == status.isOwed, "\(status)")
            #expect(ride.syncRecords.map(\.status) == [status])
        }
    }

    @Test("fetchRidesOwedSync is oldest first, leaves out settled records and unfinished rides")
    func owedSyncOldestFirst() async throws {
        let (client, _) = Self.makeLiveClient()
        let base = Date(timeIntervalSince1970: 1_000_000)
        let older = UUID(), newer = UUID(), synced = UUID(), inProgress = UUID()
        for (offset, id) in [newer, older, synced].enumerated() {
            // Started in the reverse of their ids' order, so sorting by insertion can't pass.
            try await client.createRide(id, base.addingTimeInterval(TimeInterval(-offset) * 3_600), nil)
            try await client.finalizeRide(id, base.addingTimeInterval(86_400), RideSummaryUpdate(
                rideId: id, recordingState: .ended,
                durationSeconds: 60, distanceMeters: 100, averageSpeedMPS: 2, maxSpeedMPS: 3
            ), nil, .owed)
        }
        try await client.createRide(inProgress, base, nil)

        let processing = RideSyncRecord(service: .strava, status: .processing, remoteUploadId: "42")
        try await client.saveSyncRecord(newer, processing)
        try await client.saveSyncRecord(older, RideSyncRecord(service: .strava, status: .pending))
        try await client.saveSyncRecord(synced, RideSyncRecord(service: .strava, status: .synced, remoteActivityId: "9"))
        try await client.saveSyncRecord(inProgress, RideSyncRecord(service: .strava, status: .pending))

        #expect(try await client.fetchRidesOwedSync() == [
            OwedSync(rideId: older, record: RideSyncRecord(service: .strava, status: .pending)),
            OwedSync(rideId: newer, record: processing),
        ])
    }

    @Test("saveSyncRecord on a ride deleted mid-upload is a no-op")
    func saveSyncRecordUnknownRide() async throws {
        let (client, _) = Self.makeLiveClient()
        try await client.saveSyncRecord(UUID(), RideSyncRecord(service: .strava, status: .synced))
        #expect(try await client.fetchRidesOwedSync().isEmpty)
    }

    @Test("fetchSyncRecord reads the ride's record for one service: nil before any, then the saved one")
    func fetchSyncRecordReadsService() async throws {
        let (client, _) = Self.makeLiveClient()
        let rideId = UUID()
        try await client.createRide(rideId, Date(timeIntervalSince1970: 1_000_000), nil)
        #expect(try await client.fetchSyncRecord(rideId, .strava) == nil)

        let synced = RideSyncRecord(service: .strava, status: .synced, remoteActivityId: "555")
        try await client.saveSyncRecord(rideId, synced)
        #expect(try await client.fetchSyncRecord(rideId, .strava) == synced)

        await #expect(throws: PersistenceError.rideNotFound) { try await client.fetchSyncRecord(UUID(), .strava) }
    }

    // MARK: - Synced To, Sync swipe, Uploads (#632)

    /// A finished ride started at `base` plus `hours`, for the sync read paths.
    private static func finishedRide(_ client: PersistenceClient, hours: Double) async throws -> UUID {
        let id = UUID()
        let start = Date(timeIntervalSince1970: 1_000_000).addingTimeInterval(hours * 3_600)
        try await client.createRide(id, start, nil)
        try await client.finalizeRide(id, start.addingTimeInterval(1_800), RideSummaryUpdate(
            rideId: id, recordingState: .ended,
            durationSeconds: 60, distanceMeters: 100, averageSpeedMPS: 2, maxSpeedMPS: 3
        ), nil, .none)
        return id
    }

    @Test("deleteSyncRecord removes the service's record only, and clears isSyncOwed with it")
    func deleteSyncRecordKeepsOwedFlag() async throws {
        let (client, swiftDataStack) = Self.makeLiveClient()
        let rideId = try await Self.finishedRide(client, hours: 0)
        let other = RideSyncRecord(service: .rideWithGPS, status: .synced)
        try await client.saveSyncRecord(rideId, RideSyncRecord(service: .strava, status: .pending))
        try await client.saveSyncRecord(rideId, other)
        #expect(try Self.fetchRide(rideId, from: swiftDataStack).isSyncOwed)

        try await client.deleteSyncRecord(rideId, .strava)

        let ride = try Self.fetchRide(rideId, from: swiftDataStack)
        #expect(ride.syncRecords == [other])
        #expect(!ride.isSyncOwed)
        // A ride that's gone is skipped, not thrown for.
        try await client.deleteSyncRecord(UUID(), .strava)
    }

    @Test("fetchRidesWithStravaWork lists owed and failed Strava records, newest first, and nothing else")
    func ridesWithStravaWork() async throws {
        let (client, _) = Self.makeLiveClient()
        let failed = try await Self.finishedRide(client, hours: 0)
        let processing = try await Self.finishedRide(client, hours: 2)
        let synced = try await Self.finishedRide(client, hours: 1)
        _ = try await Self.finishedRide(client, hours: 3)  // never sent: no record
        let otherService = try await Self.finishedRide(client, hours: 4)
        let unfinished = UUID()
        try await client.createRide(unfinished, Date(timeIntervalSince1970: 1_000_000), nil)

        let failedRecord = RideSyncRecord(service: .strava, status: .failed, errorMessage: "The file was empty.")
        let processingRecord = RideSyncRecord(service: .strava, status: .processing, remoteUploadId: "7")
        try await client.saveSyncRecord(failed, failedRecord)
        try await client.saveSyncRecord(processing, processingRecord)
        try await client.saveSyncRecord(synced, RideSyncRecord(service: .strava, status: .synced, remoteActivityId: "9"))
        try await client.saveSyncRecord(otherService, RideSyncRecord(service: .rideWithGPS, status: .failed))
        try await client.saveSyncRecord(unfinished, RideSyncRecord(service: .strava, status: .pending))

        #expect(try await client.fetchRidesWithStravaWork() == [
            StravaWorkItem(rideId: processing, title: "", record: processingRecord),
            StravaWorkItem(rideId: failed, title: "", record: failedRecord),
        ])
    }

    @Test("fetchRides carries each ride's Strava status for S14's Sync swipe; nil for one never sent")
    func fetchRidesCarriesStravaStatus() async throws {
        let (client, _) = Self.makeLiveClient()
        let sent = try await Self.finishedRide(client, hours: 1)
        let neverSent = try await Self.finishedRide(client, hours: 0)
        try await client.saveSyncRecord(sent, RideSyncRecord(service: .strava, status: .failed))

        let statuses = Dictionary(uniqueKeysWithValues: try await client.fetchRides().map { ($0.id, $0.stravaSyncStatus) })
        #expect(statuses[sent] == .failed)
        #expect(statuses[neverSent] == .some(nil))
    }

    @Test("fetchRideStats carries the Strava record and whether a Health workout is owed, for S15's Synced To")
    func fetchRideStatsCarriesSync() async throws {
        let (client, _) = Self.makeLiveClient()
        let rideId = try await Self.finishedRide(client, hours: 0)
        #expect(try await client.fetchRideStats(rideId).stravaRecord == nil)
        #expect(try await client.fetchRideStats(rideId).isHealthWorkoutOwed == false)

        let synced = RideSyncRecord(service: .strava, status: .synced, remoteActivityId: "555")
        try await client.saveSyncRecord(rideId, synced)
        try await client.setHealthWorkoutStatus(rideId, .owed)

        let stats = try await client.fetchRideStats(rideId)
        #expect(stats.stravaRecord == synced)
        #expect(stats.isHealthWorkoutOwed)
    }

    @Test("The live client publishes each Strava record it writes, and a delete as one gone")
    func liveClientPublishesStravaRecords() async throws {
        try await withDependencies {
            $0.defaultInMemoryStorage = InMemoryStorage()
        } operation: {
            @SharedReader(.liveStravaSyncRecords) var live
            let (client, _) = Self.makeLiveClient()
            let rideId = try await Self.finishedRide(client, hours: 0)
            let stale = RideSyncRecord(service: .strava, status: .synced, remoteActivityId: "1")
            #expect(live.record(for: rideId, stored: stale) == stale)

            let uploading = RideSyncRecord(service: .strava, status: .uploading)
            try await client.saveSyncRecord(rideId, uploading)
            #expect(live.record(for: rideId, stored: stale) == uploading)

            // Another service's record isn't Strava's: it leaves the live one alone.
            try await client.saveSyncRecord(rideId, RideSyncRecord(service: .rideWithGPS, status: .failed))
            #expect(live.record(for: rideId, stored: stale) == uploading)

            try await client.deleteSyncRecord(rideId, .strava)
            #expect(live.record(for: rideId, stored: stale) == nil)
            #expect(live.status(for: rideId, stored: .synced) == nil)
        }
    }

    @Test("fetchRide carries the ride's notes, the Strava upload's description")
    func fetchRideCarriesNotes() async throws {
        let (client, _) = Self.makeLiveClient()
        let rideId = UUID()
        try await client.createRide(rideId, Date(timeIntervalSince1970: 1_000_000), nil)
        try await client.updateRideNotes(rideId, "Headwind both ways")
        #expect(try await client.fetchRide(rideId).notes == "Headwind both ways")
    }

    // MARK: - Ride read path (#173, for GPXExporter)

    @Test("fetchRide returns the ride's title and startedAt")
    func fetchRideReturnsMetadata() async throws {
        let (client, swiftDataStack) = Self.makeLiveClient()
        let rideId = UUID()
        let startedAt = Date()
        try await client.createRide(rideId, startedAt, nil)

        let context = ModelContext(swiftDataStack.container)
        var descriptor = FetchDescriptor<Ride>(predicate: #Predicate { $0.id == rideId })
        descriptor.fetchLimit = 1
        let ride = try #require(try context.fetch(descriptor).first)
        ride.title = "Morning Ride"
        try context.save()

        let metadata = try await client.fetchRide(rideId)
        #expect(metadata.title == "Morning Ride")
        #expect(metadata.startedAt == startedAt)
    }

    @Test("fetchRide on an unknown rideId throws rideNotFound")
    func fetchRideUnknownRideThrows() async throws {
        let (client, _) = Self.makeLiveClient()
        await #expect(throws: PersistenceError.rideNotFound) {
            try await client.fetchRide(UUID())
        }
    }

    // MARK: - Ride stats read path (#251, for S15)

    @Test("fetchRideStats returns the finalized aggregates, nil cadence and pass count kept nil")
    func fetchRideStatsReturnsAggregates() async throws {
        let (client, _) = Self.makeLiveClient()
        // S15's time range ends here (#538).
        let endedAt = Date(timeIntervalSince1970: 1_700_000_000)
        let withSensors = UUID()
        try await client.createRide(withSensors, Date(), nil)
        try await client.finalizeRide(withSensors, endedAt, RideSummaryUpdate(
            rideId: withSensors, durationSeconds: 120, distanceMeters: 500, averageSpeedMPS: 4, maxSpeedMPS: 9,
            averageCadenceRPM: 0, maxCadenceRPM: 104, vehiclePassCount: 3
        ), nil, .owed)
        let withoutSensors = UUID()
        try await client.createRide(withoutSensors, Date(), nil)
        try await client.finalizeRide(withoutSensors, endedAt, RideSummaryUpdate(
            rideId: withoutSensors, durationSeconds: 60, distanceMeters: 200, averageSpeedMPS: 3, maxSpeedMPS: 5
        ), nil, .owed)

        // A real 0 rpm average must survive as 0, not collapse into "no sensor". Finalized without
        // finish stats, both are owed them, as S10 reads (#650).
        #expect(try await client.fetchRideStats(withSensors) == RideStats(
            averageSpeedMPS: 4, maxSpeedMPS: 9, averageCadenceRPM: 0, maxCadenceRPM: 104, vehiclePassCount: 3,
            isFinishStatsOwed: true, title: "", endedAt: endedAt, isHealthWorkoutOwed: true
        ))
        #expect(try await client.fetchRideStats(withoutSensors) == RideStats(
            averageSpeedMPS: 3, maxSpeedMPS: 5, isFinishStatsOwed: true, title: "", endedAt: endedAt, isHealthWorkoutOwed: true
        ))
    }

    @Test("fetchRideStats carries the stored title, so an S15 reloading after a rename shows it (#538)")
    func fetchRideStatsCarriesTitle() async throws {
        let (client, _) = Self.makeLiveClient()
        let rideId = UUID()
        try await client.createRide(rideId, Date(), nil)
        try await client.renameRide(rideId, "Hill Loop")
        #expect(try await client.fetchRideStats(rideId).title == "Hill Loop")
    }

    @Test("updateRideNotes stores the notes fetchRideStats reads back, and an unknown ride throws (#538)")
    func updateRideNotesRoundTrips() async throws {
        let (client, _) = Self.makeLiveClient()
        let rideId = UUID()
        try await client.createRide(rideId, Date(), nil)
        #expect(try await client.fetchRideStats(rideId).notes == "")

        try await client.updateRideNotes(rideId, "Headwind out, tailwind home")
        #expect(try await client.fetchRideStats(rideId).notes == "Headwind out, tailwind home")
        try await client.updateRideNotes(rideId, "")
        #expect(try await client.fetchRideStats(rideId).notes == "")

        await #expect(throws: PersistenceError.rideNotFound) {
            try await client.updateRideNotes(UUID(), "Nowhere")
        }
    }

    @Test("pauses survive a checkpoint, a resume and the finish, for S15's stops (#537)")
    func pausesRoundTrip() async throws {
        let (client, _) = Self.makeLiveClient()
        let rideId = UUID()
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let closed = RidePause(startedAt: start, endedAt: start.addingTimeInterval(60), isAuto: false)
        let open = RidePause(startedAt: start.addingTimeInterval(600), endedAt: nil, isAuto: true)
        try await client.createRide(rideId, start, nil)
        #expect(try await client.fetchRideStats(rideId).pauses.isEmpty)

        var checkpoint = RideSummaryUpdate(rideId: rideId, recordingState: .paused, durationSeconds: 600,
                                           distanceMeters: 4_000, averageSpeedMPS: 6, maxSpeedMPS: 9)
        checkpoint.pauses = [closed, open]
        try await client.updateRideSummary(checkpoint)
        #expect(try await client.fetchResumableRide()?.pauses == [closed, open])

        var finish = checkpoint
        finish.recordingState = .ended
        try await client.finalizeRide(rideId, start.addingTimeInterval(700), finish, nil, .owed)
        #expect(try await client.fetchRideStats(rideId).pauses == [closed, open])
    }

    @Test("weather and pauses that no longer decode survive a resume, checkpoints adding to them, and the finish, byte for byte (#563)")
    func undecodableColumnsSurviveResumeCheckpointAndFinish() async throws {
        let (client, swiftDataStack) = Self.makeLiveClient()
        let rideId = UUID()
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        // What an older build's shapes would leave behind: valid JSON whose keys these types
        // no longer have.
        let storedWeather = Data(#"[{"date":0,"temperature":21.5,"humidity":0.4}]"#.utf8)
        let storedPauses = Data(#"[{"start":0,"end":60,"automatic":false}]"#.utf8)
        // Written outside the client's own context, so the resume reads it from the store.
        let context = ModelContext(swiftDataStack.container)
        let ride = Ride(id: rideId, startedAt: start)
        ride.weatherData = storedWeather
        ride.pausesData = storedPauses
        context.insert(ride)
        try context.save()

        let resumed = try #require(try await client.fetchResumableRide())
        #expect(resumed.weather.isEmpty)
        #expect(resumed.pauses.isEmpty)

        // The resumed ride carries on and records more of both, as ActiveRideFeature would.
        var checkpoint = resumed
        checkpoint.durationSeconds = 900
        checkpoint.weather = [RideWeatherSample(date: start.addingTimeInterval(900), temperatureCelsius: 22,
                                                humidity: 0.5, windSpeedMPS: 3, windFromDegrees: 180, condition: .clear)]
        checkpoint.pauses = [RidePause(startedAt: start.addingTimeInterval(800), endedAt: start.addingTimeInterval(860), isAuto: true)]
        try await client.updateRideSummary(checkpoint)
        try await client.updateRideSummary(checkpoint)
        #expect(try Self.fetchRide(rideId, from: swiftDataStack).weatherData == storedWeather)
        #expect(try Self.fetchRide(rideId, from: swiftDataStack).pausesData == storedPauses)

        var finish = checkpoint
        finish.recordingState = .ended
        try await client.finalizeRide(rideId, start.addingTimeInterval(1_000), finish, nil, .owed)
        let finished = try Self.fetchRide(rideId, from: swiftDataStack)
        #expect(finished.weatherData == storedWeather)
        #expect(finished.pausesData == storedPauses)
        // The rest of the finish still landed.
        #expect(finished.recordingState == .ended)
        #expect(finished.durationSeconds == 900)

        for name in ["weatherData", "pausesData"] {
            let column = JSONColumn(entity: "Ride", name: name, owner: rideId)
            #expect(column.hasReported(.unreadable), "\(name)")
            #expect(column.hasReported(.writeDropped), "\(name)")
        }
    }

    @Test("a NaN in a checkpoint's weather leaves the stored weather as it was, rather than clearing it (#563)")
    func unencodableWeatherKeepsTheStoredValue() async throws {
        let (client, swiftDataStack) = Self.makeLiveClient()
        let rideId = UUID()
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let sample = RideWeatherSample(date: start, temperatureCelsius: 18, humidity: 0.6,
                                       windSpeedMPS: 4, windFromDegrees: 270, condition: .cloudy)
        try await client.createRide(rideId, start, nil)

        var checkpoint = RideSummaryUpdate(rideId: rideId, durationSeconds: 300, distanceMeters: 2_000,
                                           averageSpeedMPS: 6, maxSpeedMPS: 9)
        checkpoint.weather = [sample]
        try await client.updateRideSummary(checkpoint)
        let stored = try #require(try Self.fetchRide(rideId, from: swiftDataStack).weatherData)

        var poisoned = sample
        poisoned.date = start.addingTimeInterval(600)
        poisoned.windSpeedMPS = .nan
        checkpoint.durationSeconds = 600
        checkpoint.weather = [sample, poisoned]
        try await client.updateRideSummary(checkpoint)

        let ride = try Self.fetchRide(rideId, from: swiftDataStack)
        #expect(ride.weatherData == stored)
        #expect(ride.durationSeconds == 600)
        #expect(try await client.fetchRideStats(rideId).weather == [sample])
        #expect(JSONColumn(entity: "Ride", name: "weatherData", owner: rideId).hasReported(.unencodable))
    }

    @Test("fetchRideStats offers the GPX export only while the file is there (#538)")
    func fetchRideStatsChecksTheGPXFile() async throws {
        try await Self.fetchRideStatsOffersExport(storing: { $0 })
    }

    /// One device's rides named nine different containers: S15 showed Share for none of them.
    @Test("fetchRideStats finds the export after iOS moves the app's container (#546)")
    func fetchRideStatsFindsExportInMovedContainer() async throws {
        try await Self.fetchRideStatsOffersExport(storing: Self.movedContainerURL(of:))
    }

    /// The row stores `storing(file)`; Share is offered at the file's real place until the rider
    /// deletes it from Files.
    private static func fetchRideStatsOffersExport(storing: (URL) -> URL) async throws {
        let documents = FileManager.default.temporaryDirectory
            .appendingPathComponent("fetchRideStats-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: documents) }
        let (client, _) = makeLiveClient(documentsDirectory: documents)
        let rideId = UUID()
        let rides = GPXExporter.ridesDirectory(in: documents)
        try FileManager.default.createDirectory(at: rides, withIntermediateDirectories: true)
        let url = rides.appendingPathComponent("\(rideId).gpx")
        try Data("<gpx/>".utf8).write(to: url)
        try await client.createRide(rideId, Date(), nil)
        try await client.finalizeRide(rideId, Date(), RideSummaryUpdate(
            rideId: rideId, durationSeconds: 60, distanceMeters: 200, averageSpeedMPS: 3, maxSpeedMPS: 5
        ), storing(url), .owed)

        #expect(try await client.fetchRideStats(rideId).gpxFileURL == url)
        // Deleted from Files.
        try FileManager.default.removeItem(at: url)
        #expect(try await client.fetchRideStats(rideId).gpxFileURL == nil)
    }

    @Test("fetchRideStats on an unknown rideId throws rideNotFound, live and mock alike")
    func fetchRideStatsUnknownRideThrows() async throws {
        let (client, _) = Self.makeLiveClient()
        await #expect(throws: PersistenceError.rideNotFound) {
            try await client.fetchRideStats(UUID())
        }
        await #expect(throws: PersistenceError.rideNotFound) {
            try await PersistenceClient.mock().fetchRideStats(UUID())
        }
    }

    @Test("fetchRideStats carries the route the ride followed, id and name, nil for a free ride")
    func fetchRideStatsCarriesRoute() async throws {
        let (client, _) = Self.makeLiveClient()
        let onRoute = UUID()
        let routeId = UUID()
        try await client.createRide(onRoute, Date(), RouteReference(id: routeId, name: "SW Fargo"))
        let free = UUID()
        try await client.createRide(free, Date(), nil)

        let stats = try await client.fetchRideStats(onRoute)
        #expect(stats.routeName == "SW Fargo")
        // S15's link to S20 (#426).
        #expect(stats.routeId == routeId)
        #expect(try await client.fetchRideStats(free).routeName == nil)
        #expect(try await client.fetchRideStats(free).routeId == nil)
    }

    // MARK: - Finish stats (#460)

    @Test("finalizeRide stores the live finish stats, not owed, and fetchRideStats carries them with HR")
    func finalizeStoresFinishStats() async throws {
        let (client, _) = Self.makeLiveClient()
        let rideId = UUID()
        try await client.createRide(rideId, Date(), nil)
        var summary = RideSummaryUpdate(
            rideId: rideId, durationSeconds: 3_600, distanceMeters: 25_000, averageSpeedMPS: 7, maxSpeedMPS: 12,
            averageHeartRateBPM: 142, maxHeartRateBPM: 171
        )
        summary.finish = RideFinishStats(ascentMeters: 412, descentMeters: 398, activeKilocalories: 845)
        try await client.finalizeRide(rideId, Date(), summary, nil, .owed)

        #expect(try await client.fetchRidesOwedFinishStats().isEmpty)
        let stats = try await client.fetchRideStats(rideId)
        #expect(stats.averageHeartRateBPM == 142)
        #expect(stats.maxHeartRateBPM == 171)
        #expect(stats.ascentMeters == 412)
        #expect(stats.descentMeters == 398)
        #expect(stats.activeKilocalories == 845)
    }

    @Test("finalizeRide stores nil finish stats as no data, without HR the HR stays nil")
    func finalizeStoresNilFinishStats() async throws {
        let (client, _) = Self.makeLiveClient()
        let rideId = UUID()
        try await client.createRide(rideId, Date(), nil)
        var summary = RideSummaryUpdate(rideId: rideId, durationSeconds: 60, distanceMeters: 200,
                                        averageSpeedMPS: 3, maxSpeedMPS: 5)
        summary.finish = RideFinishStats(ascentMeters: nil, descentMeters: nil, activeKilocalories: nil)
        let endedAt = Date(timeIntervalSince1970: 1_700_000_000)
        try await client.finalizeRide(rideId, endedAt, summary, nil, .owed)

        // Nil is a result, not "still to work out": the ride isn't owed a backfill.
        #expect(try await client.fetchRidesOwedFinishStats().isEmpty)
        #expect(try await client.fetchRideStats(rideId) == RideStats(averageSpeedMPS: 3, maxSpeedMPS: 5, title: "", endedAt: endedAt,
                                                                     isHealthWorkoutOwed: true))
    }

    @Test("finalizeRide without finish stats leaves the ride owed them; a checkpoint never writes them")
    func finalizeWithoutFinishStatsIsOwed() async throws {
        let (client, _) = Self.makeLiveClient()
        let startedAt = Date(timeIntervalSince1970: 1_000_000)
        let closedOut = UUID(), inProgress = UUID()
        try await client.createRide(closedOut, startedAt, nil)
        try await client.createRide(inProgress, startedAt.addingTimeInterval(7_200), nil)
        var checkpoint = RideSummaryUpdate(rideId: inProgress, durationSeconds: 30, distanceMeters: 100,
                                           averageSpeedMPS: 3, maxSpeedMPS: 4)
        checkpoint.finish = RideFinishStats(ascentMeters: 10, descentMeters: 5, activeKilocalories: 3)
        try await client.updateRideSummary(checkpoint)

        try await client.finalizeRide(closedOut, startedAt.addingTimeInterval(3_600), RideSummaryUpdate(
            rideId: closedOut, durationSeconds: 3_300, distanceMeters: 21_000, averageSpeedMPS: 6.4, maxSpeedMPS: 11
        ), nil, .owed)

        // The in-progress ride isn't listed: only a finished ride is owed.
        #expect(try await client.fetchRidesOwedFinishStats() == [OwedFinishStats(
            rideId: closedOut, startedAt: startedAt, distanceMeters: 21_000, movingSeconds: 3_300
        )])
        #expect(try await client.fetchRideStats(inProgress).ascentMeters == nil)
        // What S10 reads to wait for the backfill (#650).
        #expect(try await client.fetchRideStats(closedOut).isFinishStatsOwed)

        try await client.saveRideFinishStats(closedOut, RideFinishStats(
            ascentMeters: 120, descentMeters: 118, activeKilocalories: 610
        ))
        #expect(try await client.fetchRidesOwedFinishStats().isEmpty)
        #expect(try await client.fetchRideStats(closedOut).activeKilocalories == 610)
        #expect(try await client.fetchRideStats(closedOut).isFinishStatsOwed == false)
    }

    // MARK: - Ride summary stats (#818, for RideEntity)

    @Test("fetchRides and fetchRideSummary carry the stored stats, elevation as S15 reads it")
    func rideSummaryCarriesStats() async throws {
        let (client, _) = Self.makeLiveClient()
        let id = UUID()
        try await client.createRide(id, Date(), RouteReference(id: UUID(), name: "River Loop"))
        var update = RideSummaryUpdate(rideId: id, durationSeconds: 3_600, distanceMeters: 25_200,
                                       averageSpeedMPS: 7, maxSpeedMPS: 12)
        update.speedSampleCount = 3_600
        update.averageCadenceRPM = 88
        update.maxCadenceRPM = 112
        update.vehiclePassCount = 0
        update.finish = RideFinishStats(ascentMeters: 412, descentMeters: 398, activeKilocalories: nil)
        try await client.finalizeRide(id, Date(), update, nil, .none)

        let ride = try #require(try await client.fetchRideSummary(id))
        #expect(try await client.fetchRides() == [ride])
        let stats = try await client.fetchRideStats(id)
        #expect(ride.ascentMeters == 412)
        #expect(ride.ascentMeters == stats.ascentMeters)
        #expect(ride.descentMeters == 398)
        #expect(ride.descentMeters == stats.descentMeters)
        #expect(ride.averageSpeedMPS == 7)
        #expect(ride.maxSpeedMPS == 12)
        #expect(ride.averageCadenceRPM == 88)
        #expect(ride.maxCadenceRPM == 112)
        // A radar that saw no vehicle: 0, not "no radar".
        #expect(ride.vehiclePassCount == 0)
        #expect(ride.routeName == "River Loop")
    }

    @Test("A ride that never moved and recorded nothing has no stats in its summary, and a Strava route no name")
    func rideSummaryLeavesOutMissingStats() async throws {
        let (client, _) = Self.makeLiveClient()
        let id = UUID()
        try await client.createRide(id, Date(), RouteReference(id: StravaConfig.routeUUID("1"), name: "From Strava"))
        try await client.finalizeRide(id, Date(), RideSummaryUpdate(
            rideId: id, durationSeconds: 60, distanceMeters: 0, averageSpeedMPS: 0, maxSpeedMPS: 0
        ), nil, .none)

        let ride = try #require(try await client.fetchRideSummary(id))
        #expect(ride.ascentMeters == nil)
        #expect(ride.descentMeters == nil)
        #expect(ride.averageSpeedMPS == nil)
        #expect(ride.maxSpeedMPS == nil)
        #expect(ride.averageCadenceRPM == nil)
        #expect(ride.maxCadenceRPM == nil)
        #expect(ride.vehiclePassCount == nil)
        #expect(ride.routeName == nil)
        #expect(try await client.fetchRideStats(id).routeName == "From Strava")
    }

    @Test("A ride that moved with no trusted max has an average speed and no max, not 0")
    func rideSummaryWithoutTrustedMaxSpeed() async throws {
        let (client, _) = Self.makeLiveClient()
        let id = UUID()
        try await client.createRide(id, Date(), nil)
        var update = RideSummaryUpdate(rideId: id, durationSeconds: 600, distanceMeters: 3_600,
                                       averageSpeedMPS: 6, maxSpeedMPS: 0)
        update.speedSampleCount = 600
        try await client.finalizeRide(id, Date(), update, nil, .none)

        let ride = try #require(try await client.fetchRideSummary(id))
        #expect(ride.averageSpeedMPS == 6)
        #expect(ride.maxSpeedMPS == nil)
    }

    // MARK: - Rename (#249, for S10)

    @Test("renameRide stores the title, and the Rides list reads it back")
    func renameRideStoresTitle() async throws {
        let (client, swiftDataStack) = Self.makeLiveClient()
        let id = UUID()
        try await client.createRide(id, Date(), nil)
        try await client.finalizeRide(id, Date(), RideSummaryUpdate(
            rideId: id, durationSeconds: 60, distanceMeters: 200, averageSpeedMPS: 3, maxSpeedMPS: 5
        ), nil, .owed)

        try await client.renameRide(id, "Morning Loop")

        #expect(try await client.fetchRides().map(\.title) == ["Morning Loop"])
        #expect(try Self.fetchRide(id, from: swiftDataStack).title == "Morning Loop")
    }

    @Test("renameRide on an unknown rideId throws rideNotFound")
    func renameRideUnknownRideThrows() async throws {
        let (client, _) = Self.makeLiveClient()
        await #expect(throws: PersistenceError.rideNotFound) {
            try await client.renameRide(UUID(), "Nowhere")
        }
    }

    // MARK: - Ride.RecordingState query behavior (#171 follow-up)

    // On iOS 26, SwiftData's #Predicate macro compiled a comparison against a captured
    // RawRepresentable-enum value fine but faulted at runtime ("Unsupported Predicate:
    // Captured/constant values of type 'RecordingState' are not supported"). That was
    // confirmed live via a device log archive after AppView's Rides list silently never
    // showed a completed ride. iOS 27 fixed it. On 2026-09-15 all three states threw on
    // 26.5, and 27.0 returned the right rows. The deployment target is now 27.0, so this
    // pins the fixed behaviour. AppView and RidePersistenceActor still work around the
    // old fault, and no longer need to.
    @Test("a #Predicate comparing recordingState against a captured enum value returns only the matching rides")
    func recordingStatePredicateFiltersOnCapturedEnum() async throws {
        let (client, swiftDataStack) = Self.makeLiveClient()
        let base = Date()
        let activeId = UUID()
        let endedId = UUID()
        try await client.createRide(activeId, base, nil)
        try await client.createRide(endedId, base.addingTimeInterval(60), nil)
        let finishUpdate = RideSummaryUpdate(
            rideId: endedId, recordingState: .ended,
            durationSeconds: 60, distanceMeters: 200, averageSpeedMPS: 3, maxSpeedMPS: 5
        )
        try await client.finalizeRide(endedId, base.addingTimeInterval(120), finishUpdate, nil, .owed)

        let context = ModelContext(swiftDataStack.container)
        let ended = Ride.RecordingState.ended
        let descriptor = FetchDescriptor<Ride>(predicate: #Predicate<Ride> { $0.recordingState == ended })

        #expect(try context.fetch(descriptor).map(\.id) == [endedId])
    }

    @Test("filtering fetched Rides in Swift (AppView's approach) returns only .ended rides, newest first")
    func endedRidesFilteredInSwift() async throws {
        let (client, swiftDataStack) = Self.makeLiveClient()
        let base = Date()
        let activeId = UUID()
        let pausedId = UUID()
        let endedId = UUID()

        try await client.createRide(activeId, base, nil)
        try await client.createRide(pausedId, base.addingTimeInterval(60), nil)
        try await client.createRide(endedId, base.addingTimeInterval(120), nil)

        let pauseUpdate = RideSummaryUpdate(
            rideId: pausedId, recordingState: .paused,
            durationSeconds: 30, distanceMeters: 100, averageSpeedMPS: 3, maxSpeedMPS: 4
        )
        try await client.updateRideSummary(pauseUpdate)
        let finishUpdate = RideSummaryUpdate(
            rideId: endedId, recordingState: .ended,
            durationSeconds: 60, distanceMeters: 200, averageSpeedMPS: 3, maxSpeedMPS: 5
        )
        try await client.finalizeRide(endedId, base.addingTimeInterval(180), finishUpdate, nil, .owed)

        let context = ModelContext(swiftDataStack.container)
        let descriptor = FetchDescriptor<Ride>(sortBy: [SortDescriptor(\.startedAt, order: .reverse)])
        let items = try context.fetch(descriptor).filter { $0.recordingState == .ended }

        #expect(items.map(\.id) == [endedId])
    }

    // MARK: - fetchResumableRide (#175)

    @Test("fetchResumableRide carries back the route, how far along it the ride had got (#197), and whether it had finished (#406)")
    func fetchResumableRideCarriesTheRouteAndProgress() async throws {
        let (client, _) = Self.makeLiveClient()
        let rideId = UUID()
        let route = RouteReference(id: UUID(), name: "Lake Loop")
        try await client.createRide(rideId, Date(), route)
        // The checkpoint's own `route` is nil. Only `createRide` writes the route, so a checkpoint
        // without one cannot erase it.
        try await client.updateRideSummary(RideSummaryUpdate(
            rideId: rideId,
            durationSeconds: 60,
            distanceMeters: 500,
            averageSpeedMPS: 8,
            maxSpeedMPS: 10,
            routeProgressMeters: 1_234,
            isRouteComplete: true
        ))

        let resumable = try #require(try await client.fetchResumableRide())
        #expect(resumable.route == route)
        #expect(resumable.routeProgressMeters == 1_234)
        #expect(resumable.isRouteComplete)
    }

    @Test("a free ride resumes with no route and no progress")
    func fetchResumableRideOfAFreeRideHasNoRoute() async throws {
        let (client, _) = Self.makeLiveClient()
        try await client.createRide(UUID(), Date(), nil)

        let resumable = try #require(try await client.fetchResumableRide())
        #expect(resumable.route == nil)
        #expect(resumable.routeProgressMeters == nil)
        #expect(!resumable.isRouteComplete)
    }

    @Test("fetchResumableRide returns nil when no rides exist")
    func fetchResumableRideNilWhenEmpty() async throws {
        let (client, _) = Self.makeLiveClient()
        #expect(try await client.fetchResumableRide() == nil)
    }

    @Test("fetchResumableRide returns nil when the only ride is .ended")
    func fetchResumableRideNilWhenOnlyEndedRideExists() async throws {
        let (client, _) = Self.makeLiveClient()
        let rideId = UUID()
        try await client.createRide(rideId, Date(), nil)
        let finishUpdate = RideSummaryUpdate(
            rideId: rideId, recordingState: .ended,
            durationSeconds: 60, distanceMeters: 200, averageSpeedMPS: 3, maxSpeedMPS: 5
        )
        try await client.finalizeRide(rideId, Date(), finishUpdate, nil, .owed)

        #expect(try await client.fetchResumableRide() == nil)
    }

    @Test("fetchResumableRide returns the non-ended ride's snapshot, ignoring an ended one")
    func fetchResumableRideReturnsNonEndedRide() async throws {
        let (client, _) = Self.makeLiveClient()
        let base = Date()
        let endedId = UUID()
        let activeId = UUID()

        try await client.createRide(endedId, base, nil)
        let finishUpdate = RideSummaryUpdate(
            rideId: endedId, recordingState: .ended,
            durationSeconds: 60, distanceMeters: 200, averageSpeedMPS: 3, maxSpeedMPS: 5
        )
        try await client.finalizeRide(endedId, base.addingTimeInterval(60), finishUpdate, nil, .owed)

        try await client.createRide(activeId, base.addingTimeInterval(120), nil)
        let checkpoint = RideSummaryUpdate(
            rideId: activeId, recordingState: .paused,
            durationSeconds: 145, distanceMeters: 980,
            averageSpeedMPS: 5.5, maxSpeedMPS: 11,
            averageHeartRateBPM: 140, maxHeartRateBPM: 172,
            averageCadenceRPM: 78, maxCadenceRPM: 105,
            vehiclePassCount: 2,
            isAutoPaused: true,
            zeroSpeedSeconds: 9,
            speedSampleCount: 120,
            hrSampleCount: 90,
            cadenceSampleCount: 60,
            // Fractional seconds survive the round trip (#79): the live tally credits the
            // real interval between irregular CSC notifications.
            cadenceSecondsByRPM: [78: 14, 90: 52.5],
            cadenceCoastingSeconds: 21
        )
        try await client.updateRideSummary(checkpoint)

        let resumable = try await client.fetchResumableRide()
        #expect(resumable == checkpoint)
    }

    // MARK: - fetchRides (#247)

    @Test("fetchRides returns only finished rides, newest first")
    func fetchRidesReturnsOnlyEndedRidesNewestFirst() async throws {
        let (client, _) = Self.makeLiveClient()
        let base = Date(timeIntervalSince1970: 1_700_000_000)

        let older = UUID()
        let newer = UUID()
        let stillRiding = UUID()

        for (id, startedAt) in [(older, base), (newer, base.addingTimeInterval(86_400)),
                                (stillRiding, base.addingTimeInterval(172_800))] {
            try await client.createRide(id, startedAt, nil)
        }
        for (id, endedAt) in [(older, base.addingTimeInterval(3_600)),
                              (newer, base.addingTimeInterval(90_000))] {
            let summary = RideSummaryUpdate(
                rideId: id, recordingState: .ended,
                durationSeconds: 3_600, distanceMeters: 42_000,
                averageSpeedMPS: 6, maxSpeedMPS: 12
            )
            try await client.finalizeRide(id, endedAt, summary, nil, .owed)
        }
        // stillRiding is left un-finalized, the canary for the endedAt-proxy filter.

        let rides = try await client.fetchRides()

        #expect(rides.map(\.id) == [newer, older])
        #expect(rides.first?.distanceMeters == 42_000)
        #expect(rides.first?.durationSeconds == 3_600)
    }

    @Test("fetchRides with no finished rides returns empty")
    func fetchRidesWithNoFinishedRidesReturnsEmpty() async throws {
        let (client, _) = Self.makeLiveClient()
        try await client.createRide(UUID(), Date(), nil)
        #expect(try await client.fetchRides().isEmpty)
    }

    /// S14's row reads its thumbnail per ride rather than with `fetchRides` (#248), so a
    /// list reload doesn't pull every image off disk.
    @Test("fetchRideMapThumbnail returns both stored appearances, nil for a ride without them or an unknown id")
    func fetchRideMapThumbnailRoundTrips() async throws {
        let (client, _) = PersistenceClientTests.makeLiveClient()
        let captured = UUID(), uncaptured = UUID()
        for id in [captured, uncaptured] {
            try await client.createRide(id, Date(), nil)
        }
        try await client.saveRideMapThumbnail(captured, Data("light".utf8), Data("dark".utf8))

        #expect(try await client.fetchRideMapThumbnail(captured)
                == RideMapThumbnailData(light: Data("light".utf8), dark: Data("dark".utf8)))
        #expect(try await client.fetchRideMapThumbnail(uncaptured) == nil)
        #expect(try await client.fetchRideMapThumbnail(UUID()) == nil)
    }

    @Test("only finished rides wait for their indoor check, newest first, and the answer reaches the list")
    func indoorCheckRoundTrips() async throws {
        let (client, _) = Self.makeLiveClient()
        let base = Date(timeIntervalSince1970: 1_000_000)
        let older = UUID(), newer = UUID(), inProgress = UUID()
        for (offset, id) in [older, newer, inProgress].enumerated() {
            try await client.createRide(id, base.addingTimeInterval(TimeInterval(offset) * 3_600), nil)
        }
        for id in [older, newer] {
            try await client.finalizeRide(id, base.addingTimeInterval(86_400), RideSummaryUpdate(
                rideId: id, durationSeconds: 60, distanceMeters: 100, averageSpeedMPS: 2, maxSpeedMPS: 3
            ), nil, .none)
        }
        #expect(try await client.fetchRideIdsMissingIndoorCheck() == [newer, older])
        #expect(try await client.fetchRides().map(\.isIndoor) == [false, false])

        try await client.saveRideIsIndoor(newer, true)
        try await client.saveRideIsIndoor(older, false)

        #expect(try await client.fetchRideIdsMissingIndoorCheck().isEmpty)
        #expect(try await client.fetchRides().map(\.isIndoor) == [true, false])
        await #expect(throws: PersistenceError.rideNotFound) {
            try await client.saveRideIsIndoor(UUID(), true)
        }
    }

    // MARK: - VehiclePassEvent (#172)

    @Test("appendVehiclePassEvents persists a queryable VehiclePassEvent linked by rideId")
    func appendVehiclePassEventsPersists() async throws {
        let (client, swiftDataStack) = Self.makeLiveClient()
        let rideId = UUID()
        try await client.createRide(rideId, Date(), nil)

        let dto = VehiclePassEventDTO(
            rideId: rideId,
            timestamp: Date(timeIntervalSince1970: 1_000_000),
            latitude: 36.0726,
            longitude: -79.7920,
            alertLevelAtPass: .caution,
            riderSpeedKph: 28.4,
            estimatedPassSpeedKph: 62.1
        )
        try await client.appendVehiclePassEvents([dto])

        let context = ModelContext(swiftDataStack.container)
        let events = try context.fetch(FetchDescriptor<VehiclePassEvent>())
        #expect(events.count == 1)
        let event = try #require(events.first)
        #expect(event.rideId == rideId)
        #expect(event.timestamp == dto.timestamp)
        #expect(event.latitude == dto.latitude)
        #expect(event.longitude == dto.longitude)
        #expect(event.alertLevelAtPass == .caution)
        #expect(event.riderSpeedKph == 28.4)
        #expect(event.estimatedPassSpeedKph == 62.1)
    }

    @Test("appendVehiclePassEvents inserts every event in the batch with a single call")
    func appendVehiclePassEventsBatchInsertsAll() async throws {
        let (client, swiftDataStack) = Self.makeLiveClient()
        let rideId = UUID()
        try await client.createRide(rideId, Date(), nil)

        let dtos = (0..<3).map { offset in
            VehiclePassEventDTO(
                rideId: rideId, timestamp: Date(timeIntervalSince1970: TimeInterval(offset)),
                latitude: 1, longitude: 2, alertLevelAtPass: .advisory,
                riderSpeedKph: 20, estimatedPassSpeedKph: 40
            )
        }
        try await client.appendVehiclePassEvents(dtos)

        let context = ModelContext(swiftDataStack.container)
        let events = try context.fetch(FetchDescriptor<VehiclePassEvent>())
        #expect(events.count == 3)
        #expect(Set(events.map(\.timestamp)) == Set(dtos.map(\.timestamp)))
    }

    @Test("appendVehiclePassEvents with a nil estimatedPassSpeedKph round-trips as nil")
    func appendVehiclePassEventNilEstimatedSpeedRoundTrips() async throws {
        let (client, swiftDataStack) = Self.makeLiveClient()
        let rideId = UUID()
        try await client.createRide(rideId, Date(), nil)

        try await client.appendVehiclePassEvents([VehiclePassEventDTO(
            rideId: rideId, timestamp: Date(), latitude: 1, longitude: 2,
            alertLevelAtPass: .danger, riderSpeedKph: 30, estimatedPassSpeedKph: nil
        )])

        let context = ModelContext(swiftDataStack.container)
        let events = try context.fetch(FetchDescriptor<VehiclePassEvent>())
        #expect(events.count == 1)
        #expect(events.first?.estimatedPassSpeedKph == nil)
    }

    @Test("appendVehiclePassEvents with an empty array is a no-op")
    func appendVehiclePassEventsEmptyArrayIsNoOp() async throws {
        let (client, swiftDataStack) = Self.makeLiveClient()
        try await client.appendVehiclePassEvents([])

        let context = ModelContext(swiftDataStack.container)
        let events = try context.fetch(FetchDescriptor<VehiclePassEvent>())
        #expect(events.isEmpty)
    }

    // MARK: - Resume reconciles vehiclePassCount with its events (#298)

    private static func passEvent(_ rideId: UUID) -> VehiclePassEventDTO {
        VehiclePassEventDTO(
            rideId: rideId, timestamp: Date(), latitude: 1, longitude: 2,
            alertLevelAtPass: .caution, riderSpeedKph: 25, estimatedPassSpeedKph: 50
        )
    }

    private static func checkpoint(_ rideId: UUID, vehiclePassCount: Int?) -> RideSummaryUpdate {
        RideSummaryUpdate(
            rideId: rideId, durationSeconds: 30, distanceMeters: 100,
            averageSpeedMPS: 3, maxSpeedMPS: 5, vehiclePassCount: vehiclePassCount
        )
    }

    @Test("A ride killed after a pass and before its next checkpoint resumes with the pass counted")
    func resumeCountsPassesSavedAfterLastCheckpoint() async throws {
        let (client, _) = Self.makeLiveClient()
        let rideId = UUID()
        try await client.createRide(rideId, Date(), nil)
        try await client.updateRideSummary(Self.checkpoint(rideId, vehiclePassCount: 1))

        // Two more passes land after the checkpoint, then the app is killed.
        try await client.appendVehiclePassEvents([Self.passEvent(rideId)])
        try await client.appendVehiclePassEvents([Self.passEvent(rideId), Self.passEvent(rideId)])

        let resumed = try #require(try await client.fetchResumableRide())
        #expect(resumed.vehiclePassCount == 3)
    }

    @Test("A ride with passes but no checkpoint yet resumes counted, not as \"no radar\"")
    func resumeCountsPassesBeforeFirstCheckpoint() async throws {
        let (client, _) = Self.makeLiveClient()
        let rideId = UUID()
        try await client.createRide(rideId, Date(), nil)
        try await client.appendVehiclePassEvents([Self.passEvent(rideId)])

        let resumed = try #require(try await client.fetchResumableRide())
        #expect(resumed.vehiclePassCount == 1)
    }

    @Test("Resume keeps a checkpointed 0 as 0, and a ride with no count and no events as nil")
    func resumeKeepsZeroAndNil() async throws {
        let (client, _) = Self.makeLiveClient()
        let radarRide = UUID()
        try await client.createRide(radarRide, Date(timeIntervalSince1970: 0), nil)
        try await client.updateRideSummary(Self.checkpoint(radarRide, vehiclePassCount: 0))
        #expect(try await client.fetchResumableRide()?.vehiclePassCount == 0)

        // Newer by startedAt, so it's the one fetchResumableRide returns. Another ride's
        // events don't count toward it.
        try await client.appendVehiclePassEvents([Self.passEvent(radarRide)])
        let noRadarRide = UUID()
        try await client.createRide(noRadarRide, Date(timeIntervalSince1970: 60), nil)
        let resumed = try #require(try await client.fetchResumableRide())
        #expect(resumed.rideId == noRadarRide)
        #expect(resumed.vehiclePassCount == nil)
    }

    @Test("fetchVehiclePassEvents returns only the given ride's events, ascending by timestamp")
    func fetchVehiclePassEventsReturnsOwnEventsInOrder() async throws {
        let (client, _) = Self.makeLiveClient()
        let rideId = UUID()
        let otherRideId = UUID()
        let base = Date()

        let dtos = (0..<3).reversed().map { offset in
            VehiclePassEventDTO(
                rideId: rideId, timestamp: base.addingTimeInterval(TimeInterval(offset)),
                latitude: 1, longitude: 2, alertLevelAtPass: .caution,
                riderSpeedKph: 25, estimatedPassSpeedKph: 50
            )
        }
        let otherRideDto = VehiclePassEventDTO(
            rideId: otherRideId, timestamp: base, latitude: 0, longitude: 0,
            alertLevelAtPass: .danger, riderSpeedKph: 30, estimatedPassSpeedKph: nil
        )
        try await client.appendVehiclePassEvents(dtos + [otherRideDto])

        let fetched = try await client.fetchVehiclePassEvents(rideId)
        #expect(fetched.map(\.rideId) == Array(repeating: rideId, count: 3))
        #expect(fetched.map(\.timestamp) == dtos.map(\.timestamp).sorted())
    }

    @Test("fetchVehiclePassEvents for an unknown rideId returns empty, not an error")
    func fetchVehiclePassEventsUnknownRideIdIsEmpty() async throws {
        let (client, _) = Self.makeLiveClient()
        let fetched = try await client.fetchVehiclePassEvents(UUID())
        #expect(fetched.isEmpty)
    }

    private static func fetchRide(_ id: UUID, from swiftDataStack: SwiftDataStack) throws -> Ride {
        let context = ModelContext(swiftDataStack.container)
        var descriptor = FetchDescriptor<Ride>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        let ride = try context.fetch(descriptor).first
        return try #require(ride)
    }
}
