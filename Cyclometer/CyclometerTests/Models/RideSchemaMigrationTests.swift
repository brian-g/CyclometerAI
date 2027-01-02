import Foundation
import SwiftData
import Testing
@testable import Cyclometer

/// `Ride` exactly as it stood before #175 added the crash-recovery attributes —
/// the oldest on-disk shape a device in the wild can still be carrying. Kept as a
/// real `@Model` rather than a checked-in binary `.store` so it stays readable and
/// diffable; SwiftData derives the entity name from the class name, so this writes
/// a store whose `Ride` table is byte-compatible with what that build produced.
///
/// `VehiclePassEvent` is the shipping model, not a copy: it hasn't changed, and
/// including it keeps the only delta between the two schemas the five attributes
/// under test.
private enum RideSchemaBeforeSampleCounts {
    @Model
    final class Ride {
        var id: UUID
        var title: String
        var notes: String

        var startedAt: Date
        var endedAt: Date?

        var distanceMeters: Double
        var durationSeconds: TimeInterval
        var averageSpeedMPS: Double
        var maxSpeedMPS: Double
        var elevationGainMeters: Double
        var elevationDropMeters: Double

        var averageHeartRateBPM: Int?
        var maxHeartRateBPM: Int?
        var hrZoneDurations: [Int: TimeInterval]

        var averageCadenceRPM: Int?
        var maxCadenceRPM: Int?

        var radarEventCount: Int?
        var vehiclePassCount: Int?

        var routeName: String?
        var gpxFileURL: URL?

        @Attribute(.externalStorage)
        var weatherData: Data?

        @Attribute(.externalStorage)
        var syncRecordsData: Data?

        /// The shipping enum — its `String` raw values are the stored
        /// representation and are unchanged, so there is nothing to fork here.
        var recordingState: Cyclometer.Ride.RecordingState

        init(id: UUID = UUID(), startedAt: Date = .now) {
            self.id = id
            self.title = ""
            self.notes = ""
            self.startedAt = startedAt
            self.distanceMeters = 0
            self.durationSeconds = 0
            self.averageSpeedMPS = 0
            self.maxSpeedMPS = 0
            self.elevationGainMeters = 0
            self.elevationDropMeters = 0
            self.recordingState = .active
            self.hrZoneDurations = [:]
        }
    }

    static let schema = Schema([Self.Ride.self, VehiclePassEvent.self])
}

/// `Ride` exactly as it stood before #79 replaced W5's four efficiency-zone columns with five
/// intensity-zone ones — the shape every install from #340 onward is carrying. Stored attributes
/// only: the computed accessors don't reach the store.
private enum RideSchemaBeforeCadenceIntensityZones {
    @Model
    final class Ride {
        var id: UUID
        var title: String
        var notes: String
        var startedAt: Date
        var endedAt: Date?
        var distanceMeters: Double
        var durationSeconds: TimeInterval
        var averageSpeedMPS: Double
        var maxSpeedMPS: Double
        var averageHeartRateBPM: Int?
        var maxHeartRateBPM: Int?
        var averageCadenceRPM: Int?
        var maxCadenceRPM: Int?
        var radarEventCount: Int?
        var vehiclePassCount: Int?
        var routeId: UUID?
        var routeName: String?
        var routeProgressMeters: Double?
        var gpxFileURL: URL?
        @Attribute(.externalStorage)
        var weatherData: Data?
        @Attribute(.externalStorage)
        var mapThumbnailLight: Data?
        @Attribute(.externalStorage)
        var mapThumbnailDark: Data?
        var isHealthWorkoutOwed: Bool = false
        @Attribute(.externalStorage)
        var syncRecordsData: Data?
        var recordingState: Cyclometer.Ride.RecordingState
        var isAutoPaused: Bool = false
        var zeroSpeedSeconds: Int = 0
        var speedSampleCount: Int = 0
        var hrSampleCount: Int = 0
        var cadenceSampleCount: Int = 0
        var cadenceGrindingSeconds: TimeInterval = 0
        var cadenceTransitionSeconds: TimeInterval = 0
        var cadenceOptimalSeconds: TimeInterval = 0
        var cadenceOverspinSeconds: TimeInterval = 0
        var cadenceCoastingSeconds: TimeInterval = 0
        var trackSegmentIndex: Int = 0

        init(id: UUID, startedAt: Date) {
            self.id = id
            self.title = ""
            self.notes = ""
            self.startedAt = startedAt
            self.distanceMeters = 0
            self.durationSeconds = 0
            self.averageSpeedMPS = 0
            self.maxSpeedMPS = 0
            self.recordingState = .active
        }
    }

    static let schema = Schema([Self.Ride.self, VehiclePassEvent.self])
}

/// Regression coverage for the #186 launch crash: the five attributes #175 added
/// to `Ride` were non-optional and set only in `init`, so SwiftData emitted them
/// as mandatory-with-no-default. Lightweight migration then refused every store
/// written by an earlier build (`NSCocoaErrorDomain 134110`, "Validation error
/// missing attribute values on mandatory destination attribute"), and
/// `SwiftDataStack`'s `fatalError` turned that into a crash before first frame.
///
/// This suite fails on any future non-optional attribute added without a
/// declaration-site default, not just the original five.
@Suite("Ride schema migration")
struct RideSchemaMigrationTests {

    /// Writes one `Ride` in the pre-#175 shape and closes the store. Scoped so the
    /// container deallocates — the reopen below has to be a genuine cold open.
    private func writeLegacyStore(at url: URL, rideId: UUID, startedAt: Date) throws {
        let schema = RideSchemaBeforeSampleCounts.schema
        let container = try ModelContainer(
            for: schema,
            configurations: [ModelConfiguration(schema: schema, url: url)]
        )
        let context = ModelContext(container)
        let ride = RideSchemaBeforeSampleCounts.Ride(id: rideId, startedAt: startedAt)
        ride.title = "Morning Ride"
        ride.distanceMeters = 32_186
        ride.durationSeconds = 4_212
        ride.averageSpeedMPS = 7.64
        ride.averageHeartRateBPM = 148
        ride.recordingState = .ended
        // Attributes #284 removed from `Ride`. Real values, not the defaults, so the
        // migration has to drop columns that carry data — the dictionary included.
        ride.elevationGainMeters = 412
        ride.elevationDropMeters = 398
        ride.hrZoneDurations = [2: 1_800, 3: 2_400]
        context.insert(ride)
        try context.save()
    }


    @Test("a store written before #175 still opens against the current schema")
    func opensPreSampleCountStore() throws {
        let rideId = UUID()
        let startedAt = Date(timeIntervalSince1970: 1_757_155_800)

        try withTemporaryStoreURL(prefix: "RideMigration") { url in
            try writeLegacyStore(at: url, rideId: rideId, startedAt: startedAt)

            // Threw NSCocoaErrorDomain 134110 before the declaration-site defaults.
            let container = try openStore(at: url)

            let rides = try ModelContext(container).fetch(FetchDescriptor<Ride>())
            #expect(rides.count == 1)
            let ride = try #require(rides.first, "the pre-existing ride should survive migration")

            // Data written by the old build is intact...
            #expect(ride.id == rideId)
            #expect(ride.title == "Morning Ride")
            #expect(ride.startedAt == startedAt)
            #expect(ride.distanceMeters == 32_186)
            #expect(ride.durationSeconds == 4_212)
            #expect(ride.averageHeartRateBPM == 148)
            #expect(ride.recordingState == .ended)

            // ...and the attributes #175 added are backfilled with their defaults,
            // which is what a resumed ride would otherwise read as garbage.
            #expect(ride.isAutoPaused == false)
            #expect(ride.zeroSpeedSeconds == 0)
            #expect(ride.speedSampleCount == 0)
            #expect(ride.hrSampleCount == 0)
            #expect(ride.cadenceSampleCount == 0)

            // #340's cadence tallies: a ride from before them reads as having none.
            #expect(ride.cadenceSecondsByRPM.isEmpty)
            #expect(ride.cadenceCoastingSeconds == 0)

            // #537's pauses: a ride recorded before them has none, and S15 offers no Stops layer.
            #expect(ride.pauses.isEmpty)

            // #177's thumbnail: a ride recorded before it has none, and S14 shows its
            // placeholder rather than a decode failure.
            #expect(ride.mapThumbnailLight == nil)
            #expect(ride.mapThumbnailDark == nil)
        }
    }

    /// #284 is the first change to *remove* `Ride` attributes rather than add them. The legacy
    /// store holds data in all three, and lightweight migration has to drop those columns.
    @Test("a store carrying the attributes #284 removed still opens")
    func opensStoreWithRemovedAttributes() throws {
        let rideId = UUID()
        let startedAt = Date(timeIntervalSince1970: 1_757_155_800)

        try withTemporaryStoreURL(prefix: "RideMigration") { url in
            try writeLegacyStore(at: url, rideId: rideId, startedAt: startedAt)

            let rides = try ModelContext(openStore(at: url)).fetch(FetchDescriptor<Ride>())
            let ride = try #require(rides.first, "the ride should survive losing three columns")
            #expect(rides.count == 1)
            #expect(ride.id == rideId)
            #expect(ride.distanceMeters == 32_186)
            #expect(ride.averageHeartRateBPM == 148)
        }
    }

    /// #79 swaps the four #340 efficiency-zone columns for five intensity-zone ones. The old
    /// columns carry data and are dropped; the new ones open at their declared default of 0, so a
    /// ride resumed across the upgrade restarts its zone tally rather than failing to open.
    @Test("a store carrying #340's efficiency-zone columns still opens, and is writable")
    func opensStoreWithEfficiencyZoneColumns() throws {
        let rideId = UUID()

        try withTemporaryStoreURL(prefix: "RideMigration") { url in
            do {
                let schema = RideSchemaBeforeCadenceIntensityZones.schema
                let container = try ModelContainer(
                    for: schema,
                    configurations: [ModelConfiguration(schema: schema, url: url)]
                )
                let context = ModelContext(container)
                let ride = RideSchemaBeforeCadenceIntensityZones.Ride(id: rideId, startedAt: .now)
                ride.distanceMeters = 12_400
                ride.cadenceGrindingSeconds = 120
                ride.cadenceTransitionSeconds = 300
                ride.cadenceOptimalSeconds = 900
                ride.cadenceOverspinSeconds = 45
                ride.cadenceCoastingSeconds = 60
                context.insert(ride)
                try context.save()
            }

            let context = try ModelContext(openStore(at: url))
            let ride = try #require(try context.fetch(FetchDescriptor<Ride>()).first)
            #expect(ride.id == rideId)
            #expect(ride.distanceMeters == 12_400)
            #expect(ride.cadenceSecondsByRPM.isEmpty)
            #expect(ride.cadenceCoastingSeconds == 60)

            ride.cadenceSecondsByRPM = [115: 30]
            try context.save()
            // A fresh context reads the store, not the object `context` still holds in memory.
            let reread = ModelContext(context.container)
            #expect(try reread.fetch(FetchDescriptor<Ride>()).first?.cadenceSecondsByRPM == [115: 30])
        }
    }

    /// `Route` (#191) is the first entity added to the schema since the store shipped, as
    /// opposed to an attribute added to an existing one. A store written before it existed
    /// has no `Route` table at all, so this asserts the additive half of lightweight
    /// migration — the half `opensPreSampleCountStore` above cannot see, since it only
    /// checks that the *old* rows survive.
    @Test("a store written before Route existed still opens, and then accepts a Route")
    func aStoreWrittenBeforeRouteExistedAcceptsARoute() throws {
        try withTemporaryStoreURL(prefix: "RideMigration") { url in
            try writeLegacyStore(at: url, rideId: UUID(), startedAt: .now)

            let context = try ModelContext(openStore(at: url))
            let legacyRide = try #require(context.fetch(FetchDescriptor<Ride>()).first)
            // The legacy ride predates both route fields, so both backfill to nil rather
            // than to a zero UUID or an empty string.
            #expect(legacyRide.routeId == nil)
            #expect(legacyRide.routeName == nil)
            #expect(legacyRide.routeProgressMeters == nil)
            #expect(!legacyRide.isRouteComplete)

            context.insert(Route(imported: ImportedRoute(
                name: "Hanging Rock",
                terrainDescription: "Gravel",
                coordinates: [
                    RouteCoordinate(latitude: 36.39, longitude: -80.26, elevationMeters: 380),
                    RouteCoordinate(latitude: 36.40, longitude: -80.25, elevationMeters: 470),
                ],
                cuePoints: []
            )))
            try context.save()

            let routes = try context.fetch(FetchDescriptor<Route>())
            #expect(routes.count == 1)
            #expect(routes.first?.name == "Hanging Rock")
            #expect(routes.first?.coordinates.count == 2)
        }
    }

    /// #277, AC4: rides that ended before the flag existed count as done. Those since #250
    /// already have their workout, and the rest were never going to get one, so a first launch
    /// must not write them all.
    @Test("a ride that ended before #277 migrates as not owed a workout, and the backfill leaves it alone")
    func legacyRideIsNotOwedWorkout() async throws {
        try await withTemporaryStoreURL(prefix: "RideMigration") { url in
            let rideId = UUID()
            try writeLegacyStore(at: url, rideId: rideId, startedAt: .now)
            // The legacy shape has no `endedAt` set; give it one, so the owed-list predicate's
            // `endedAt != nil` can't be what excludes it.
            let container = try openStore(at: url)
            let context = ModelContext(container)
            let legacyRide = try #require(context.fetch(FetchDescriptor<Ride>()).first)
            #expect(legacyRide.isHealthWorkoutOwed == false)
            // #793: nor offered on the unlock.
            #expect(legacyRide.isHealthWorkoutDeferred == false)
            legacyRide.endedAt = legacyRide.startedAt.addingTimeInterval(4_212)
            try context.save()

            let actor = RidePersistenceActor(modelContainer: container)
            #expect(try await actor.ridesOwedHealthWorkout().isEmpty)
            #expect(try await actor.countRidesDeferredHealthWorkout() == 0)
        }
    }

    /// #630: `isSyncOwed` arrives with its declaration default, so no older ride is resumed by
    /// the upload queue. None of them has a sync record to resume.
    @Test("a ride from before #630 migrates as owing no sync, and the queue's fetch leaves it alone")
    func legacyRideOwesNoSync() async throws {
        try await withTemporaryStoreURL(prefix: "RideMigration") { url in
            try writeLegacyStore(at: url, rideId: UUID(), startedAt: .now)
            let container = try openStore(at: url)
            let context = ModelContext(container)
            let legacyRide = try #require(context.fetch(FetchDescriptor<Ride>()).first)
            #expect(legacyRide.isSyncOwed == false)
            legacyRide.endedAt = legacyRide.startedAt.addingTimeInterval(4_212)
            try context.save()

            let actor = RidePersistenceActor(modelContainer: container)
            #expect(try await actor.ridesOwedSync().isEmpty)
        }
    }

    /// #460's opposite of #277: a ride from before it has no finish stats, so it migrates owed them,
    /// and is settled the first time the backfill stores them — its calorie series too (#536).
    @Test("a ride that ended before #460 migrates owed its finish stats and calorie series, once")
    func legacyRideIsOwedFinishStats() async throws {
        try await withTemporaryStoreURL(prefix: "RideMigration") { url in
            let rideId = UUID()
            try writeLegacyStore(at: url, rideId: rideId, startedAt: .now)
            let container = try openStore(at: url)
            let context = ModelContext(container)
            let legacyRide = try #require(context.fetch(FetchDescriptor<Ride>()).first)
            #expect(legacyRide.isFinishStatsOwed)
            #expect(legacyRide.ascentMeters == nil)
            #expect(legacyRide.descentMeters == nil)
            #expect(legacyRide.activeKilocalories == nil)
            #expect(legacyRide.calorieSeriesData == nil)
            #expect(legacyRide.calorieSeries == nil)
            legacyRide.endedAt = legacyRide.startedAt.addingTimeInterval(4_212)
            try context.save()

            let actor = RidePersistenceActor(modelContainer: container)
            #expect(try await actor.ridesOwedFinishStats().map(\.rideId) == [rideId])
            let series = [CaloriePoint(rideSeconds: 60, movingSeconds: 57, kilocalories: 11, method: .physics)]
            try await actor.saveFinishStats(id: rideId, stats: RideFinishStats(
                ascentMeters: 412, descentMeters: 398, activeKilocalories: 11, calorieSeries: series
            ))
            #expect(try await actor.ridesOwedFinishStats().isEmpty)
            let stats = try await actor.fetchRideStats(id: rideId)
            #expect(stats.ascentMeters == 412)
            #expect(stats.descentMeters == 398)
            #expect(stats.activeKilocalories == 11)
            #expect(stats.calorieSeries == series)
        }
    }

    @Test("a ride from before #831 migrates unchecked for being indoor, and is checked once")
    func legacyRideIsUncheckedForIndoor() async throws {
        try await withTemporaryStoreURL(prefix: "RideMigration") { url in
            let rideId = UUID()
            try writeLegacyStore(at: url, rideId: rideId, startedAt: .now)
            let container = try openStore(at: url)
            let context = ModelContext(container)
            let legacyRide = try #require(context.fetch(FetchDescriptor<Ride>()).first)
            #expect(legacyRide.isIndoor == nil)
            legacyRide.endedAt = legacyRide.startedAt.addingTimeInterval(4_212)
            try context.save()

            let actor = RidePersistenceActor(modelContainer: container)
            #expect(try await actor.rideIdsMissingIndoorCheck() == [rideId])
            try await actor.saveIsIndoor(id: rideId, isIndoor: true)
            #expect(try await actor.rideIdsMissingIndoorCheck().isEmpty)
            #expect(try await actor.fetchRideSummary(id: rideId)?.isIndoor == true)
        }
    }

    @Test("a migrated store is writable, not just readable")
    func migratedStoreAcceptsWrites() throws {
        try withTemporaryStoreURL(prefix: "RideMigration") { url in
            try writeLegacyStore(at: url, rideId: UUID(), startedAt: .now)

            let context = try ModelContext(openStore(at: url))
            let existing = try #require(context.fetch(FetchDescriptor<Ride>()).first)
            // Schema 1.3's Strava cache (#628) is new to a store this old: never fetched.
            #expect(existing.stravaSegmentEffortsData == nil)
            #expect(existing.stravaSegmentsFetchedAt == nil)
            existing.cadenceSampleCount = 42
            existing.cadenceSecondsByRPM = [90: 90]
            let fetchedAt = Date(timeIntervalSince1970: 1_800_000_000)
            existing.stravaSegmentEffortsData = Data("[]".utf8)
            existing.stravaSegmentsFetchedAt = fetchedAt

            context.insert(Ride())
            try context.save()

            // A fresh context, so the checks read what the save wrote, not this context's objects.
            let rides = try ModelContext(context.container).fetch(FetchDescriptor<Ride>())
            #expect(rides.count == 2)
            #expect(rides.contains { $0.cadenceSampleCount == 42 && $0.cadenceSecondsByRPM == [90: 90] })
            #expect(rides.contains {
                $0.stravaSegmentEffortsData == Data("[]".utf8) && $0.stravaSegmentsFetchedAt == fetchedAt
            })
        }
    }
}
