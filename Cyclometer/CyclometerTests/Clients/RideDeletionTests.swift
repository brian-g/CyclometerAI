import Foundation
import SwiftData
import Testing
@testable import Cyclometer

/// #261: deleting a ride used to remove one SwiftData row and nothing else, leaving the
/// exported GPX file visible in Files, thousands of CoreData `TrackPoint` rows on disk and
/// the ride's `VehiclePassEvent` rows behind it. Three orphaned `.gpx` files on a test
/// device are what the issue was filed from.
@Suite("PersistenceClient — deleteRide")
struct RideDeletionTests {

    /// Everything one ride owns, in a temp directory that is the test's to delete.
    private struct Fixture {
        let client: PersistenceClient
        let swiftDataStack: SwiftDataStack
        let rideId: UUID
        let directory: URL
        /// Where the export really is: `Documents/Rides/` under `directory`.
        var fileURL: URL { GPXExporter.ridesDirectory(in: directory).appendingPathComponent("AcmeRide_ride.gpx") }
    }

    /// A finalized ride with three track points, two pass events and a real file on disk.
    /// `writesFile: false` is the ride whose export failed — `gpxFileURL` stays nil.
    /// `movedContainer` stores the URL the file had before iOS moved the app's container (#546).
    private static func makeRide(writesFile: Bool = true, movedContainer: Bool = false) async throws -> Fixture {
        let rideId = UUID()
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("RideDeletionTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: GPXExporter.ridesDirectory(in: directory), withIntermediateDirectories: true
        )
        let (client, swiftDataStack) = PersistenceClientTests.makeLiveClient(documentsDirectory: directory)
        let fixture = Fixture(
            client: client, swiftDataStack: swiftDataStack, rideId: rideId, directory: directory
        )

        let base = Date()
        try await client.createRide(rideId, base, nil)
        try await client.flushTrackPoints((0..<3).map { offset in
            TrackPointDTO(
                rideId: rideId,
                timestamp: base.addingTimeInterval(TimeInterval(offset)),
                latitude: 36.09, longitude: -79.52,
                altitudeMeters: 200, horizontalAccuracyMeters: 5,
                speedMPS: 4, speedSource: .gps,
                heartRateBPM: nil, heartRateSource: .none,
                cadenceRPM: nil, powerWatts: nil
            )
        })
        try await client.appendVehiclePassEvents((0..<2).map { offset in
            VehiclePassEventDTO(
                rideId: rideId,
                timestamp: base.addingTimeInterval(TimeInterval(offset)),
                latitude: 36.09, longitude: -79.52,
                alertLevelAtPass: .caution, riderSpeedKph: 25, estimatedPassSpeedKph: 50
            )
        })
        if writesFile {
            try Data("<gpx/>".utf8).write(to: fixture.fileURL)
        }
        let storedURL = movedContainer ? PersistenceClientTests.movedContainerURL(of: fixture.fileURL) : fixture.fileURL
        let summary = RideSummaryUpdate(
            rideId: rideId, recordingState: .ended,
            durationSeconds: 3, distanceMeters: 12, averageSpeedMPS: 4, maxSpeedMPS: 4
        )
        try await client.finalizeRide(rideId, base.addingTimeInterval(3), summary, writesFile ? storedURL : nil, .owed)

        return fixture
    }

    private static func rideExists(_ id: UUID, in stack: SwiftDataStack) throws -> Bool {
        let context = ModelContext(stack.container)
        var descriptor = FetchDescriptor<Ride>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).isEmpty == false
    }

    @Test("Deleting a ride takes its file, its track points, its pass events and its row")
    func deleteRemovesEverythingTheRideOwns() async throws {
        let fixture = try await Self.makeRide()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        #expect(FileManager.default.fileExists(atPath: fixture.fileURL.path))

        try await fixture.client.deleteRide(fixture.rideId)

        #expect(FileManager.default.fileExists(atPath: fixture.fileURL.path) == false)
        #expect(try await fixture.client.fetchTrackPoints(fixture.rideId).isEmpty)
        #expect(try await fixture.client.fetchVehiclePassEvents(fixture.rideId).isEmpty)
        #expect(try Self.rideExists(fixture.rideId, in: fixture.swiftDataStack) == false)
    }

    /// Before #546 the remove missed at the stale path, read that as "already gone", and left the
    /// file for the next launch's sweep.
    @Test("Deleting a ride removes its export after iOS moves the app's container (#546)")
    func deleteRemovesExportInMovedContainer() async throws {
        let fixture = try await Self.makeRide(movedContainer: true)
        defer { try? FileManager.default.removeItem(at: fixture.directory) }

        try await fixture.client.deleteRide(fixture.rideId)

        #expect(FileManager.default.fileExists(atPath: fixture.fileURL.path) == false)
        #expect(try Self.rideExists(fixture.rideId, in: fixture.swiftDataStack) == false)
    }

    @Test("A ride whose export failed deletes cleanly")
    func deleteRideWithNoExportedFile() async throws {
        let fixture = try await Self.makeRide(writesFile: false)
        defer { try? FileManager.default.removeItem(at: fixture.directory) }

        try await fixture.client.deleteRide(fixture.rideId)

        #expect(try await fixture.client.fetchTrackPoints(fixture.rideId).isEmpty)
        #expect(try Self.rideExists(fixture.rideId, in: fixture.swiftDataStack) == false)
    }

    @Test("A ride whose file is already gone deletes cleanly")
    func deleteRideWithAMissingFile() async throws {
        let fixture = try await Self.makeRide()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        // The rider got there first, in Files.
        try FileManager.default.removeItem(at: fixture.fileURL)

        try await fixture.client.deleteRide(fixture.rideId)

        #expect(try await fixture.client.fetchTrackPoints(fixture.rideId).isEmpty)
        #expect(try await fixture.client.fetchVehiclePassEvents(fixture.rideId).isEmpty)
        #expect(try Self.rideExists(fixture.rideId, in: fixture.swiftDataStack) == false)
    }

    @Test("Deleting one ride leaves another ride's data alone")
    func deleteIsScopedToOneRide() async throws {
        let fixture = try await Self.makeRide()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        // A second ride in the same two stores, sharing nothing but the tables.
        let otherRideId = UUID()
        let base = Date()
        try await fixture.client.createRide(otherRideId, base, nil)
        try await fixture.client.flushTrackPoints([
            TrackPointDTO(
                rideId: otherRideId, timestamp: base,
                latitude: 1, longitude: 2, altitudeMeters: 3, horizontalAccuracyMeters: 4,
                speedMPS: nil, speedSource: .none,
                heartRateBPM: nil, heartRateSource: .none,
                cadenceRPM: nil, powerWatts: nil
            )
        ])
        try await fixture.client.appendVehiclePassEvents([
            VehiclePassEventDTO(
                rideId: otherRideId, timestamp: base, latitude: 1, longitude: 2,
                alertLevelAtPass: .danger, riderSpeedKph: 30, estimatedPassSpeedKph: nil
            )
        ])

        try await fixture.client.deleteRide(fixture.rideId)

        #expect(try await fixture.client.fetchTrackPoints(otherRideId).count == 1)
        #expect(try await fixture.client.fetchVehiclePassEvents(otherRideId).count == 1)
        #expect(try Self.rideExists(otherRideId, in: fixture.swiftDataStack))
    }

    /// `deleteRide` runs on `RidePersistenceActor`'s own context, not the container's main
    /// context the app reads from elsewhere (fetches for GPX export, migration checks,
    /// etc.). Before #261 the view deleted the row itself, on the main context, so the row
    /// vanished by construction; now it has to reach the main context from another one.
    /// (The Rides tab itself reads through `PersistenceClient.fetchRides`, not a live
    /// `@Query`, since #247 — this test predates and is independent of that change.)
    ///
    /// This pins the cross-context propagation a deletion depends on — a main-context
    /// fetch no longer finds the ride.
    @Test("A delete on the actor's context is visible to the container's main context")
    @MainActor
    func deleteIsVisibleToTheMainContext() async throws {
        let fixture = try await Self.makeRide()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let mainContext = fixture.swiftDataStack.container.mainContext
        let descriptor = FetchDescriptor<Ride>(predicate: #Predicate { $0.endedAt != nil })
        // Fetched before the delete, so the row is one this context has already seen —
        // a context that never knew about it could report absence for the wrong reason.
        #expect(try mainContext.fetch(descriptor).count == 1)

        try await fixture.client.deleteRide(fixture.rideId)

        #expect(try mainContext.fetch(descriptor).isEmpty)
    }

    /// What the launch sweep keeps (#346): a finalized ride's export, until the ride is deleted.
    @Test("A ride's export is referenced until the ride is deleted")
    func exportIsReferencedUntilDeleted() async throws {
        let fixture = try await Self.makeRide()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        // A ride whose export failed references nothing.
        let unexported = try await Self.makeRide(writesFile: false)
        defer { try? FileManager.default.removeItem(at: unexported.directory) }

        #expect(try await fixture.client.fetchRideGPXFileNames() == [fixture.fileURL.lastPathComponent])
        #expect(try await unexported.client.fetchRideGPXFileNames().isEmpty)

        try await fixture.client.deleteRide(fixture.rideId)

        #expect(try await fixture.client.fetchRideGPXFileNames().isEmpty)
    }

    @Test("Deleting a ride that is already gone is not an error")
    func deleteUnknownRideIsANoop() async throws {
        let (client, _) = PersistenceClientTests.makeLiveClient()
        try await client.deleteRide(UUID())
    }
}
