import AppIntents
import ComposableArchitecture
import Foundation
import Testing
@testable import Cyclometer

/// GPX through Shortcuts (#527): a ride's file out as it is in Files, and a file in as a route,
/// the same as opening it from Files.
@MainActor
@Suite("GPX intents")
struct GPXIntentTests {
    static func ride(_ startedAt: Date) -> RideListSummary {
        RideListSummary(id: UUID(), title: "Ride", startedAt: startedAt, distanceMeters: 20_000, durationSeconds: 3_600)
    }

    static func stats(file: URL?) -> RideStats {
        var stats = RideStats(averageSpeedMPS: 0, maxSpeedMPS: 0)
        stats.gpxFileURL = file
        return stats
    }

    static let newest = ride(Date(timeIntervalSince1970: 1_790_000_000))
    static let older = ride(Date(timeIntervalSince1970: 1_789_000_000))
    static let newestFile = URL(filePath: "/Rides/AcmeRide_newest.gpx")
    static let olderFile = URL(filePath: "/Rides/AcmeRide_older.gpx")

    /// Two finished rides, newest first as `fetchRides` returns them, each with its file.
    static var twoRides: PersistenceClient {
        .mock(
            rideStats: [newest.id: stats(file: newestFile), older.id: stats(file: olderFile)],
            rides: [newest, older]
        )
    }

    static func export(_ rideID: UUID?, from client: PersistenceClient) async throws -> URL {
        try await withDependencies {
            $0.persistenceClient = client
        } operation: {
            try await RideExport.fileURL(for: rideID)
        }
    }

    // MARK: - Export

    @Test("With no ride, it exports the last finished ride's file")
    func exportsLastRide() async throws {
        #expect(try await Self.export(nil, from: Self.twoRides) == Self.newestFile)
    }

    @Test("A ride passed in, as Find Rides on a day passes it, exports that ride's file, not the last")
    func exportsPassedRide() async throws {
        #expect(try await Self.export(Self.older.id, from: Self.twoRides) == Self.olderFile)
    }

    @Test("No finished ride, a missing file, or a deleted ride answers with a dialog")
    func exportFailures() async {
        await #expect(throws: RideQueryError.noRides) {
            try await Self.export(nil, from: .mock(rides: []))
        }
        // `fetchRideStats` says nil for a file deleted from Files, and for a ride never exported.
        await #expect(throws: RideExportError.missingFile) {
            try await Self.export(nil, from: .mock(rideStats: [Self.newest.id: Self.stats(file: nil)], rides: [Self.newest]))
        }
        await #expect(throws: RideExportError.rideNotFound) {
            try await Self.export(UUID(), from: Self.twoRides)
        }
    }

    @Test("The file handed to Shortcuts is the ride's file, byte for byte")
    func exportIsByteIdentical() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(component: "GPXIntentTests-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(component: "AcmeRide_2026-11-28.gpx")
        let bytes = Data(Self.namelessTrack.utf8)
        try bytes.write(to: url)

        let exported = try await Self.export(nil, from: .mock(
            rideStats: [Self.newest.id: Self.stats(file: url)], rides: [Self.newest]
        ))
        let file = IntentFile(fileURL: exported, filename: exported.lastPathComponent, type: RideExport.gpxType)
        #expect(file.data == bytes)
        #expect(file.filename == "AcmeRide_2026-11-28.gpx")
    }

    // MARK: - Import

    static let namelessTrack = """
    <?xml version="1.0" encoding="UTF-8"?>
    <gpx version="1.1" creator="Test" xmlns="http://www.topografix.com/GPX/1/1">
      <trk>
        <trkseg>
          <trkpt lat="51.5074000" lon="-0.1278000"><ele>10</ele></trkpt>
          <trkpt lat="51.5080000" lon="-0.1290000"><ele>14</ele></trkpt>
          <trkpt lat="51.5090000" lon="-0.1300000"><ele>12</ele></trkpt>
        </trkseg>
      </trk>
    </gpx>
    """

    static func importRoute(
        _ xml: String, fileName: String, status: PersistentStoreStatus = .available
    ) async throws -> (RouteSummary, ImportedRoute?) {
        let saved = LockIsolated<ImportedRoute?>(nil)
        let summary = try await withDependencies {
            $0.persistenceClient = .mock(onImportRoute: { route in saved.setValue(route) }, storeStatus: status)
        } operation: {
            try await RouteImport.importRoute(data: Data(xml.utf8), fileName: fileName, confirmOverwrite: Self.neverAsked)
        }
        return (summary, saved.value)
    }

    /// `confirmOverwrite` for a file that duplicates nothing.
    static func neverAsked(_ route: RouteSummary) {
        Issue.record("asked to overwrite \(route.name), which the file doesn't duplicate")
    }

    /// A library route `namelessTrack` imported as "Morning Loop.gpx" duplicates (#721).
    static func morningLoop() throws -> RouteSummary {
        RouteSummary(imported: try GPXRouteImporter.route(from: Data(namelessTrack.utf8), fileName: "Morning Loop.gpx"))
    }

    struct Declined: Error, Equatable {}

    @Test("A duplicate asks first: going on overwrites the matched route under its id, and nothing is added")
    func duplicateOverwritesWhenConfirmed() async throws {
        let existing = try Self.morningLoop()
        let asked = LockIsolated<[UUID]>([])
        let replaced = LockIsolated<[UUID]>([])
        let summary = try await withDependencies {
            $0.persistenceClient = .mock(
                routes: [existing],
                onImportRoute: { _ in Issue.record("added a second copy of a duplicate") },
                onReplaceRoute: { id, _ in replaced.withValue { $0.append(id) } }
            )
        } operation: {
            try await RouteImport.importRoute(
                data: Data(Self.namelessTrack.utf8), fileName: "morning loop .gpx"
            ) { route in asked.withValue { $0.append(route.id) } }
        }
        #expect(asked.value == [existing.id])
        #expect(replaced.value == [existing.id])
        #expect(summary.id == existing.id)
    }

    @Test("A duplicate's Cancel passes through as itself and saves nothing")
    func duplicateDeclinedSavesNothing() async throws {
        let existing = try Self.morningLoop()
        await #expect(throws: Declined()) {
            _ = try await withDependencies {
                $0.persistenceClient = .mock(
                    routes: [existing],
                    onImportRoute: { _ in Issue.record("imported a declined duplicate") },
                    onReplaceRoute: { _, _ in Issue.record("overwrote a declined duplicate") }
                )
            } operation: {
                try await RouteImport.importRoute(
                    data: Data(Self.namelessTrack.utf8), fileName: "Morning Loop.gpx"
                ) { _ in throw Declined() }
            }
        }
    }

    @Test("An imported file saves the route Files would: same name, geometry, and so distance and terrain")
    func importMatchesFiles() async throws {
        let url = FileManager.default.temporaryDirectory.appending(component: "Morning Loop.gpx")
        try Data(Self.namelessTrack.utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let fromFiles = try GPXRouteImporter.route(contentsOf: url)

        let (summary, saved) = try await Self.importRoute(Self.namelessTrack, fileName: "Morning Loop.gpx")
        #expect(saved == fromFiles)
        #expect(summary.name == "Morning Loop")
        // The mock derives the summary the way the live store does.
        let filesSummary = RouteSummary(imported: fromFiles)
        #expect(summary.distanceMeters == filesSummary.distanceMeters)
        #expect(summary.terrain == filesSummary.terrain)
        #expect(summary.terrain != nil)
    }

    @Test("A GPX that names itself keeps its name over the file's")
    func importKeepsOwnName() async throws {
        let named = Self.namelessTrack.replacingOccurrences(of: "<trk>", with: "<trk><name>Thames Path</name>")
        let (summary, _) = try await Self.importRoute(named, fileName: "download (3).gpx")
        #expect(summary.name == "Thames Path")
    }

    @Test("An unavailable library refuses and saves nothing; a bad file says what Routes says")
    func importFailures() async {
        let unavailable = PersistentStoreStatus(history: StoreFailure(storeURL: URL(filePath: "/x"), reason: "test"))
        await #expect(throws: RouteImportError.libraryUnavailable) {
            _ = try await Self.importRoute(Self.namelessTrack, fileName: "a.gpx", status: unavailable)
        }
        await #expect(throws: RouteImportError.failed(RouteImportFailure(GPXImportError.malformed))) {
            _ = try await Self.importRoute("<gpx", fileName: "a.gpx")
        }
        #expect(String(localized: RouteImportError.failed(RouteImportFailure(GPXImportError.noCoordinates))
            .localizedStringResource) == "That file has no route in it.")
    }

    /// Stands in for `IntentFile.data` on a file that must be refused before it is read.
    static func unreadBytes() -> Data {
        Issue.record("read the bytes of a file its size had already refused")
        return Data()
    }

    @Test("A file too large to import is refused from its size, before its bytes are read in")
    func importRefusesOversizedUnread() async {
        await #expect(throws: RouteImportError.failed(RouteImportFailure(GPXImportError.fileTooLarge))) {
            _ = try await withDependencies {
                $0.persistenceClient = .mock()
            } operation: {
                try await RouteImport.importRoute(
                    data: Self.unreadBytes(), fileName: "a.gpx", declaredSize: 33, maximumFileSizeBytes: 32,
                    confirmOverwrite: Self.neverAsked
                )
            }
        }
    }

    @Test("A Shortcuts file's size is read from its URL; one passed as bytes has none")
    func declaredSize() throws {
        let url = FileManager.default.temporaryDirectory.appending(component: "GPXIntentTests-\(UUID()).gpx")
        let bytes = Data(Self.namelessTrack.utf8)
        try bytes.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(RouteImport.declaredSize(of: url) == bytes.count)
        #expect(RouteImport.declaredSize(of: nil) == nil)
    }

    // MARK: - The app's Routes list

    @Test("An import reloads a Routes list that has loaded, with the new route's thumbnail, and leaves one that hasn't to its first read")
    func routeLibraryChanged() async throws {
        let imported = try GPXRouteImporter.route(from: Data(Self.namelessTrack.utf8), fileName: "Morning Loop.gpx")
        let summary = RouteSummary(imported: imported)
        let saved = LockIsolated<[UUID]>([])
        var loaded = AppFeature.State()
        loaded.routes.hasLoaded = true
        let store = TestStore(initialState: loaded) { AppFeature() } withDependencies: {
            // The Routes list reads it to order (#706).
            $0.date = .constant(Date(timeIntervalSince1970: 1_800_000_000))
            // No list rows, so the re-read starts no surface or narrative lookups: the thumbnail
            // backfill reads its own list of routes missing one.
            $0.persistenceClient = .mock(
                routeDetails: [summary.id: RouteDetail(summary: summary, coordinates: imported.coordinates, cuePoints: [])],
                routeIdsMissingMapThumbnail: [summary.id],
                onSaveRouteMapThumbnail: { id, _, _ in saved.withValue { $0.append(id) } }
            )
            $0.mapSnapshotClient = MapSnapshotClient { _, _, _, _ in Data([1]) }
        }
        store.exhaustivity = .off(showSkippedAssertions: false)
        await store.send(.intent(.routeLibraryChanged))
        await store.receive(\.routes.reloadRoutes)
        // As after Routes' own import: a re-read renders no thumbnail (#273).
        await store.receive(\.routes.mapThumbnailsCaptured)
        await store.finish(timeout: effectDrainTimeout)
        #expect(saved.value == [summary.id])

        let notLoaded = TestStore(initialState: AppFeature.State()) { AppFeature() }
        await notLoaded.send(.intent(.routeLibraryChanged))
        await notLoaded.finish()
    }
}
