import ComposableArchitecture
import CoreData
import Foundation
import SwiftData

// MARK: - PersistenceClient

/// TCA dependency for the app's two persistence stacks: CoreData's high-frequency
/// TrackPoint time series, and SwiftData's low-frequency Ride/VehiclePassEvent
/// records (the latter delegated to `RidePersistenceActor`). UserProfile operations
/// are added to this struct by a later M9 issue once that schema exists.
struct PersistenceClient: Sendable {
    /// Batch-insert via NSBatchInsertRequest on a background context (DataModel.md §4.2).
    var flushTrackPoints: @Sendable ([TrackPointDTO]) async throws -> Void
    /// Ascending by timestamp, for GPXExporter and Ride Detail (DataModel.md §7).
    var fetchTrackPoints: @Sendable (UUID) async throws -> [TrackPointDTO]
    /// Ride metadata read path, for GPXExporter (#173) — the rest of this client is
    /// write-only for Ride by design (#171).
    var fetchRide: @Sendable (UUID) async throws -> RideExportMetadata
    /// S15's Stats section (#251). Throws `rideNotFound` for an unknown id, as `fetchRide` does.
    var fetchRideStats: @Sendable (UUID) async throws -> RideStats
    /// Inserts a new Ride record at ride start, denormalizing the route it is being
    /// ridden on (nil for a free ride).
    var createRide: @Sendable (UUID, Date, RouteReference?) async throws -> Void
    /// Writes running aggregates onto an existing Ride — the 30s checkpoint
    /// (DataModel.md §1 Checkpoint Policy). Ride-end goes through `finalizeRide`
    /// instead, which writes the same aggregates in the same atomic call.
    var updateRideSummary: @Sendable (RideSummaryUpdate) async throws -> Void
    /// Writes final aggregates, endedAt, recordingState .ended, and the exported
    /// GPX file's URL (nil if export failed) in one call. The last argument is what its Apple
    /// Health workout waits on (`RideHealthWorkout.status`): the rider's remembered Sync To choice
    /// (#631), deferred while Free (#793), so a kill before S10 closes follows it. Closing S10 then
    /// sets it again (`setHealthWorkoutStatus`).
    var finalizeRide: @Sendable (UUID, Date, RideSummaryUpdate, URL?, HealthWorkoutStatus) async throws -> Void
    /// `finalizeRide` for a ride closed out at launch with no ride-end marker: ended at the
    /// relaunch, no export, and never owed an Apple Health workout (#277), in the same one write.
    /// A finalize and then a settle would leave it owed in between, where S10's closing backfill
    /// could write a workout spanning every hour since the kill (#606).
    var finalizeRideWithoutWorkout: @Sendable (UUID, Date, RideSummaryUpdate) async throws -> Void
    /// Sets a finished ride's title — S10's rename field (#249).
    var renameRide: @Sendable (UUID, String) async throws -> Void
    /// Sets a finished ride's notes — S15's Edit sheet (#538).
    var updateRideNotes: @Sendable (UUID, String) async throws -> Void
    /// Replaces a ride's exported GPX with new contents in place, found by name in
    /// `Documents/Rides/` (#546) — a rename's rewrite (#286). A no-op for a ride with no file,
    /// including one the rider deleted from Files.
    var replaceRideGPX: @Sendable (UUID, Data) async throws -> Void
    /// Stores S15's on-device weather paragraph (#651).
    var saveRideWeatherNarrative: @Sendable (UUID, String) async throws -> Void
    /// Stores S14's map thumbnail, light then dark, rendered after the ride ended (#177).
    var saveRideMapThumbnail: @Sendable (UUID, Data, Data) async throws -> Void
    /// Finished rides with no map thumbnail yet, newest first — what `RideMapThumbnail.backfill`
    /// works through: a failed capture, a ride closed out at launch, one recorded before #177.
    var fetchRideIdsMissingMapThumbnail: @Sendable () async throws -> [UUID]
    /// One ride's map thumbnail, both appearances, or nil when it has none yet (#248). Read
    /// per row as S14 shows it rather than with `fetchRides`, so a reload of the list never
    /// pulls every ride's images off disk.
    var fetchRideMapThumbnail: @Sendable (UUID) async throws -> RideMapThumbnailData?
    /// Finished rides not yet checked for being indoor, newest first: what `IndoorRide.backfill`
    /// works through (#831). A ride whose track isn't on hand is left out, as for the backfills below.
    var fetchRideIdsMissingIndoorCheck: @Sendable () async throws -> [UUID]
    /// Stores whether a ride was indoor, which settles its check.
    var saveRideIsIndoor: @Sendable (UUID, Bool) async throws -> Void
    /// Finished rides whose Apple Health workout hasn't landed yet, newest first — what
    /// `RideHealthWorkout.backfill` works through (#277).
    var fetchRidesOwedHealthWorkout: @Sendable () async throws -> [OwedHealthWorkout]
    /// Marks a ride's workout as done with: written, or skipped as another source's duplicate.
    var settleRideHealthWorkout: @Sendable (UUID) async throws -> Void
    /// Sets what a finished ride's Apple Health workout waits on: S10's Sync To row as the rider
    /// left it when the sheet closed (#631), or S15's capsule (#632).
    var setHealthWorkoutStatus: @Sendable (UUID, HealthWorkoutStatus) async throws -> Void
    /// How many rides finished while Free wait to be added to Apple Health (#793).
    var countRidesDeferredHealthWorkout: @Sendable () async throws -> Int
    /// Marks every one of them owed, for `RideHealthWorkout.backfill` to write (#793).
    var oweDeferredHealthWorkouts: @Sendable () async throws -> Void
    /// Finished rides still owed their finish stats, newest first — what
    /// `RideFinishStats.backfill` works through (#460).
    var fetchRidesOwedFinishStats: @Sendable () async throws -> [OwedFinishStats]
    /// Stores a ride's finish stats worked out from its saved track, and marks it no longer owed.
    var saveRideFinishStats: @Sendable (UUID, RideFinishStats) async throws -> Void
    /// Finished rides' sync records still pending, uploading or processing, oldest ride first:
    /// what `SyncQueueFeature` resumes at launch (#630). A ride whose track isn't on hand is left
    /// out, as for the backfills above: its GPX would be empty.
    var fetchRidesOwedSync: @Sendable () async throws -> [OwedSync]
    /// A ride's record for one service, nil when it was never sent there: what `enqueue` reads so
    /// a ride already on Strava isn't sent again (#630). Throws `rideNotFound` for a deleted ride.
    var fetchSyncRecord: @Sendable (UUID, ExternalService) async throws -> RideSyncRecord?
    /// Writes a ride's record for one service, replacing the one it had (#630). A no-op for a
    /// ride deleted while its upload ran.
    var saveSyncRecord: @Sendable (UUID, RideSyncRecord) async throws -> Void
    /// Removes a ride's record for one service, so it reads as never sent: its activity was
    /// deleted there (#632). A no-op for a ride that's gone.
    var deleteSyncRecord: @Sendable (UUID, ExternalService) async throws -> Void
    /// Finished rides whose Strava upload is under way or failed, newest first: S12.1's Uploads
    /// section (#632).
    var fetchRidesWithStravaWork: @Sendable () async throws -> [StravaWorkItem]
    /// Inserts confirmed vehicle-pass events in one batch — `VehiclePassDetector`
    /// can legitimately confirm more than one on the same tick (#172, DataModel.md §3.4).
    var appendVehiclePassEvents: @Sendable ([VehiclePassEventDTO]) async throws -> Void
    /// Ascending by timestamp, for GPXExporter (#173).
    var fetchVehiclePassEvents: @Sendable (UUID) async throws -> [VehiclePassEventDTO]
    /// Removes everything one ride owns: its CoreData `TrackPoint` rows, its SwiftData
    /// `VehiclePassEvent` rows, its exported GPX file and the `Ride` itself (#261).
    /// Deleting the row alone is what left three orphaned `.gpx` files on a test device.
    var deleteRide: @Sendable (UUID) async throws -> Void
    /// The file name of every ride's GPX export — what the launch sweep keeps (#346).
    var fetchRideGPXFileNames: @Sendable () async throws -> Set<String>
    /// Read path for app-relaunch resume (#175) — the in-progress Ride left behind
    /// by a kill mid-ride, if one exists.
    var fetchResumableRide: @Sendable () async throws -> RideSummaryUpdate?
    /// Every finished ride, newest first — the Rides tab's list (#247).
    var fetchRides: @Sendable () async throws -> [RideListSummary]
    /// One finished ride as S14 lists it: what a Spotlight result opens (#529). Nil for an unknown
    /// id and for a ride still in progress.
    var fetchRideSummary: @Sendable (UUID) async throws -> RideListSummary?
    /// Persists a parsed `.gpx` (#191) and hands back the stored summary, whose id the
    /// importing screen needs to select what it just imported.
    var importRoute: @Sendable (ImportedRoute) async throws -> RouteSummary
    /// An import's Overwrite (#721): the route under the id becomes the file, keeping the id.
    var replaceRoute: @Sendable (UUID, ImportedRoute) async throws -> RouteSummary
    /// Every library route, newest first, without geometry — S19's list and filters. Never a
    /// cached Strava route (#634).
    var fetchRoutes: @Sendable () async throws -> [RouteSummary]
    /// One route with its polyline and cues, for S20 and ride start. Nil when the id no
    /// longer resolves, which a `Ride.routeId` legitimately may.
    var fetchRoute: @Sendable (UUID) async throws -> RouteDetail?
    /// One route without its polyline, for S15's link to S20 (#426): opening S20 needs the
    /// summary, and decoding geometry to get it is the cost `RouteSummary` exists to avoid.
    /// Nil when the id no longer resolves, as `fetchRoute`.
    var fetchRouteSummary: @Sendable (UUID) async throws -> RouteSummary?
    /// Removes a route. Past rides keep their `routeId` and `routeName`.
    var deleteRoute: @Sendable (UUID) async throws -> Void
    /// Completed rides ridden on a route, newest first — S20's Previous Rides (#195).
    /// Named for the route, not the rides: at a call site `fetchRides(someId)` would give
    /// no hint that the id has to be a *route* id, and S15's own ride-history read will
    /// want the plain name.
    var fetchRouteRides: @Sendable (UUID) async throws -> [RouteRideSummary]
    /// Stores the OpenStreetMap surface looked up after import (#252).
    var saveRouteSurface: @Sendable (UUID, RouteSurfaceBreakdown) async throws -> Void
    /// Stores S20's on-device narrative, generated after import (#203).
    var saveRouteNarrative: @Sendable (UUID, String) async throws -> Void
    /// Analyses terrain on routes imported before #252; returns how many it filled in.
    var backfillRouteTerrain: @Sendable () async throws -> Int
    /// Stores the start of routes imported before #706; returns how many it filled in.
    var backfillRouteStarts: @Sendable () async throws -> Int
    /// Stores S19's map thumbnail, light then dark, rendered after import (#273).
    var saveRouteMapThumbnail: @Sendable (UUID, Data, Data) async throws -> Void
    /// Routes with no map thumbnail yet, newest first — what `RouteMapThumbnail.backfill`
    /// works through: a failed capture, or a route imported before #273.
    var fetchRouteIdsMissingMapThumbnail: @Sendable () async throws -> [UUID]
    /// One route's map thumbnail, or nil when it has none yet. Read per row, like
    /// `fetchRideMapThumbnail`, so `fetchRoutes` never pulls every route's images (#273).
    var fetchRouteMapThumbnail: @Sendable (UUID) async throws -> RideMapThumbnailData?
    /// Deletes all Strava data on the device when Strava is disconnected or refuses a refresh (PRD
    /// §8.12, DataModel.md §3.8.1): rides' segment efforts and every cached Strava route. Keeps
    /// every `RideSyncRecord`, and library routes.
    var clearStravaCaches: @Sendable () async throws -> Void
    /// A ride's cached Strava segment efforts (S15, #633). Nil when never fetched, or when past
    /// `StravaSegmentCachePolicy.maxAge`: expired data is never shown, even before the sweep.
    var fetchStravaSegments: @Sendable (_ rideId: UUID, _ now: Date) async throws -> StravaSegmentCache?
    /// Replaces a ride's cached efforts and their fetch time.
    var saveStravaSegments: @Sendable (UUID, StravaSegmentCache) async throws -> Void
    /// Deletes the Strava data fetched before the date (PRD §8.12's seven-day sweep): rides'
    /// efforts and cached Strava routes.
    var purgeStravaCaches: @Sendable (_ fetchedBefore: Date) async throws -> Void
    /// The cached Strava routes, newest fetch first (S19's Strava tab, #634).
    var fetchStravaRoutes: @Sendable () async throws -> [RouteSummary]
    /// Writes a fetched Strava route under its derived id, replacing an earlier fetch in place.
    var saveStravaRoute: @Sendable (_ route: ImportedRoute, _ stravaRouteID: String, _ fetchedAt: Date) async throws -> RouteSummary
    /// Deletes one cached Strava route, which Strava answered 404 for.
    var deleteStravaRoute: @Sendable (_ stravaRouteID: String) async throws -> Void
    /// Deletes the cached Strava routes missing from a list read to its last page.
    var deleteStravaRoutesNotIn: @Sendable (_ kept: Set<String>) async throws -> Void
    /// Which store, if either, failed to open at launch and is running on a stand-in (#206).
    var storeStatus: @Sendable () -> PersistentStoreStatus
    /// The rider's reset (#206): moves each failed store aside and opens a fresh one where it
    /// was. A no-op when both opened.
    var resetUnavailableStores: @Sendable () async throws -> PersistentStoreReset
    /// Queues a rebuild of Spotlight's index of rides and routes from the stores (#529), when the
    /// system asks for a reindex. Every write here keeps the index current on its own.
    var rebuildSearchIndex: @Sendable () async -> Void
    /// Queues a rebuild only when the index is stale: written by another build, in other units or
    /// locale, or left behind by a failed write or a kill. At launch and on a units change.
    var refreshSearchIndex: @Sendable () async -> Void
    /// Returns once every Spotlight update queued so far has landed. The writes above queue theirs
    /// and return without waiting.
    var waitForSearchIndex: @Sendable () async -> Void
}

enum PersistenceError: Error, Equatable {
    case batchInsertFailed
    case batchDeleteFailed
    case rideNotFound
    /// History is on its in-memory stand-in (#206), so it can't say which exports are a ride's.
    case storeUnavailable
}

// MARK: - DependencyKey

extension PersistenceClient: DependencyKey {
    /// Factory with injectable storage, matching BLEHRClient.live(bleClient:), so tests
    /// can drive real NSBatchInsertRequest/NSFetchRequest and SwiftData behavior against
    /// in-memory containers instead of the shared singletons.
    ///
    /// Every call reads the current stores from `stores` once, rather than capturing them
    /// here, so a reset can replace them in place (#206).
    ///
    /// Spotlight is kept here, after each write, rather than by the features that write (#529):
    /// rides finish, are renamed and are deleted from several places, and a writer added later is
    /// covered without knowing the index exists.
    static func live(
        stores: PersistentStores,
        searchIndexSink: any SearchIndexSink,
        searchIndexStamps: SearchIndexStampStore = .inMemory()
    ) -> PersistenceClient {
        // Readers, not data: the index reads each row itself, from the stores as they are then.
        let searchIndex = EntitySearchIndex(
            readers: EntitySearchIndex.Readers(
                ride: { try await stores.rideActor.fetchRideSummary(id: $0) },
                rides: { try await stores.rideActor.fetchRides() },
                // Library routes only, as `fetchRoutes`: a cached Strava route never goes into
                // Spotlight (§8.12), whichever writer names it.
                route: { id in
                    try await stores.routeActor.fetchRouteSummary(id: id).flatMap { $0.isStravaRoute ? nil : $0 }
                },
                routes: { try await stores.routeActor.fetchRoutes() },
                rideMapImage: { try await stores.rideActor.fetchMapThumbnail(id: $0)?.light }
            ),
            sink: searchIndexSink,
            stamps: searchIndexStamps
        )
        return PersistenceClient(
            flushTrackPoints: { try await batchInsertTrackPoints($0, container: stores.trackContainer) },
            // Interpolated here, the one read every consumer of a saved track shares, so the map,
            // GPX, Health route and energy all put a poor-GPS second in the same place.
            fetchTrackPoints: {
                TrackPointDTO.interpolatingUntrustedPositions(
                    try await fetchTrackPointsLive(rideId: $0, container: stores.trackContainer)
                )
            },
            fetchRide: { try await stores.rideActor.fetchRideExportMetadata(id: $0) },
            fetchRideStats: { try await stores.rideActor.fetchRideStats(id: $0) },
            createRide: { try await stores.rideActor.createRide(id: $0, startedAt: $1, route: $2) },
            updateRideSummary: { try await stores.rideActor.updateRideSummary($0) },
            finalizeRide: { id, endedAt, summary, gpxFileURL, healthWorkout in
                try stores.retainExportIfHistoryUnavailable(gpxFileURL)
                try await stores.rideActor.finalizeRide(
                    id: id, endedAt: endedAt, summary: summary, gpxFileURL: gpxFileURL, healthWorkout: healthWorkout
                )
                await searchIndex.rideChanged(id)
            },
            finalizeRideWithoutWorkout: { id, endedAt, summary in
                try await stores.rideActor.finalizeRide(
                    id: id, endedAt: endedAt, summary: summary, gpxFileURL: nil, healthWorkout: .none
                )
                await searchIndex.rideChanged(id)
            },
            renameRide: { id, title in
                try await stores.rideActor.renameRide(id: id, title: title)
                await searchIndex.rideChanged(id)
            },
            updateRideNotes: { try await stores.rideActor.updateRideNotes(id: $0, notes: $1) },
            replaceRideGPX: { try await stores.rideActor.replaceGPXFile(id: $0, contents: $1) },
            saveRideWeatherNarrative: { try await stores.rideActor.saveWeatherNarrative(id: $0, narrative: $1) },
            saveRideMapThumbnail: { id, light, dark in
                try await stores.rideActor.saveMapThumbnail(id: id, light: light, dark: dark)
                // Rendered after the finish that indexed the ride: its image would be missing (#819).
                await searchIndex.rideChanged(id)
            },
            fetchRideIdsMissingMapThumbnail: { try await stores.rideActor.rideIdsMissingMapThumbnail() },
            fetchRideMapThumbnail: { try await stores.rideActor.fetchMapThumbnail(id: $0) },
            fetchRideIdsMissingIndoorCheck: {
                try await ridesWithTrackOnHand(try await stores.rideActor.rideIdsMissingIndoorCheck(), rideId: { $0 }, stores: stores)
            },
            saveRideIsIndoor: { id, isIndoor in
                try await stores.rideActor.saveIsIndoor(id: id, isIndoor: isIndoor)
                // Checked after the finish that indexed the ride with its elevation gain. Only an
                // indoor one changes, so the first launch doesn't index every older ride again (#831).
                if isIndoor { await searchIndex.rideChanged(id) }
            },
            fetchRidesOwedHealthWorkout: {
                try await ridesWithTrackOnHand(try await stores.rideActor.ridesOwedHealthWorkout(), rideId: \.rideId, stores: stores)
            },
            settleRideHealthWorkout: { try await stores.rideActor.settleHealthWorkout(id: $0) },
            setHealthWorkoutStatus: { try await stores.rideActor.setHealthWorkoutStatus(id: $0, status: $1) },
            countRidesDeferredHealthWorkout: { try await stores.rideActor.countRidesDeferredHealthWorkout() },
            oweDeferredHealthWorkouts: { try await stores.rideActor.oweDeferredHealthWorkouts() },
            fetchRidesOwedFinishStats: {
                try await ridesWithTrackOnHand(try await stores.rideActor.ridesOwedFinishStats(), rideId: \.rideId, stores: stores)
            },
            saveRideFinishStats: { id, stats in
                try await stores.rideActor.saveFinishStats(id: id, stats: stats)
                await searchIndex.rideChanged(id)
            },
            fetchRidesOwedSync: {
                try await ridesWithTrackOnHand(try await stores.rideActor.ridesOwedSync(), rideId: \.rideId, stores: stores)
            },
            fetchSyncRecord: { try await stores.rideActor.syncRecord(id: $0, service: $1) },
            saveSyncRecord: { id, record in
                try await stores.rideActor.saveSyncRecord(id: id, record: record)
                if record.service == .strava { publishStravaRecord(record, rideId: id) }
            },
            deleteSyncRecord: { id, service in
                try await stores.rideActor.deleteSyncRecord(id: id, service: service)
                if service == .strava { publishStravaRecord(nil, rideId: id) }
            },
            fetchRidesWithStravaWork: { try await stores.rideActor.ridesWithStravaWork() },
            appendVehiclePassEvents: { try await stores.rideActor.appendVehiclePassEvents($0) },
            fetchVehiclePassEvents: { try await stores.rideActor.fetchVehiclePassEvents(rideId: $0) },
            deleteRide: { id in
                try await deleteRideLive(id: id, rideActor: stores.rideActor, container: stores.trackContainer)
                await searchIndex.rideDeleted(id)
            },
            fetchRideGPXFileNames: { try await stores.gpxFileNamesToKeep() },
            fetchResumableRide: { try await stores.rideActor.fetchResumableRide() },
            fetchRides: { try await stores.rideActor.fetchRides() },
            fetchRideSummary: { try await stores.rideActor.fetchRideSummary(id: $0) },
            importRoute: {
                let route = try await stores.routeActor.importRoute($0)
                CyclometerShortcuts.routeLibraryChanged()
                await searchIndex.routeChanged(route.id)
                return route
            },
            replaceRoute: {
                let route = try await stores.routeActor.replaceRoute(id: $0, with: $1)
                CyclometerShortcuts.routeLibraryChanged()
                await searchIndex.routeChanged(route.id)
                return route
            },
            fetchRoutes: { try await stores.routeActor.fetchRoutes() },
            fetchRoute: { try await stores.routeActor.fetchRoute(id: $0) },
            fetchRouteSummary: { try await stores.routeActor.fetchRouteSummary(id: $0) },
            deleteRoute: { id in
                try await stores.routeActor.deleteRoute(id: id)
                CyclometerShortcuts.routeLibraryChanged()
                await searchIndex.routeDeleted(id)
            },
            fetchRouteRides: { try await stores.rideActor.fetchRides(routeId: $0) },
            saveRouteSurface: { try await stores.routeActor.saveRouteSurface(id: $0, surface: $1) },
            saveRouteNarrative: { try await stores.routeActor.saveRouteNarrative(id: $0, narrative: $1) },
            backfillRouteTerrain: { try await stores.routeActor.backfillRouteTerrain() },
            backfillRouteStarts: { try await stores.routeActor.backfillRouteStarts() },
            saveRouteMapThumbnail: { try await stores.routeActor.saveMapThumbnail(id: $0, light: $1, dark: $2) },
            fetchRouteIdsMissingMapThumbnail: { try await stores.routeActor.routeIdsMissingMapThumbnail() },
            fetchRouteMapThumbnail: { try await stores.routeActor.fetchMapThumbnail(id: $0) },
            clearStravaCaches: {
                try await bothStravaStores(
                    { try await stores.rideActor.clearStravaCaches() },
                    { try await stores.routeActor.clearStravaCaches() }
                )
            },
            fetchStravaSegments: { try await stores.rideActor.fetchStravaSegments(id: $0, now: $1) },
            saveStravaSegments: { try await stores.rideActor.saveStravaSegments(id: $0, cache: $1) },
            purgeStravaCaches: { cutoff in
                try await bothStravaStores(
                    { try await stores.rideActor.purgeStravaCaches(fetchedBefore: cutoff) },
                    { try await stores.routeActor.purgeStravaCaches(fetchedBefore: cutoff) }
                )
            },
            fetchStravaRoutes: { try await stores.routeActor.fetchStravaRoutes() },
            saveStravaRoute: { try await stores.routeActor.saveStravaRoute($0, stravaRouteID: $1, fetchedAt: $2) },
            deleteStravaRoute: { try await stores.routeActor.deleteStravaRoute(stravaRouteID: $0) },
            deleteStravaRoutesNotIn: { try await stores.routeActor.deleteStravaRoutes(notIn: $0) },
            storeStatus: { stores.status },
            resetUnavailableStores: {
                @Dependency(\.date) var date
                let reset: Result<PersistentStoreReset, any Error> = Result {
                    try stores.resetUnavailableStores(now: date.now)
                }
                // A reset route store holds none of the routes Siri was told about, and Spotlight
                // holds the old stores' rides and routes. Whether or not it threw: a reset that
                // throws part-way can already have replaced a store (`storeResetFinished`).
                CyclometerShortcuts.routeLibraryChanged()
                await searchIndex.rebuild()
                return try reset.get()
            },
            rebuildSearchIndex: { await searchIndex.rebuild() },
            refreshSearchIndex: { await searchIndex.refresh() },
            waitForSearchIndex: { await searchIndex.drain() }
        )
    }

    /// Already-open containers, as the tests build them. No store failed, so there is nothing
    /// to reset. Spotlight is left alone unless a test passes a sink to look at.
    static func live(
        coreDataContainer: NSPersistentContainer,
        modelContainer: ModelContainer,
        searchIndexSink: any SearchIndexSink = NoSearchIndexSink()
    ) -> PersistenceClient {
        @Dependency(\.gpxDocumentsDirectory) var documentsDirectory
        return live(
            stores: PersistentStores(
                history: SwiftDataStack(container: modelContainer),
                tracks: CoreDataStack(container: coreDataContainer),
                supportDirectory: FileManager.default.temporaryDirectory
                    .appending(component: "PersistentStores-\(UUID().uuidString)", directoryHint: .isDirectory),
                documentsDirectory: documentsDirectory
            ),
            searchIndexSink: searchIndexSink
        )
    }

    /// Tells the screens of a Strava record written or deleted (#632), once the store has it.
    private static func publishStravaRecord(_ record: RideSyncRecord?, rideId: UUID) {
        @Shared(.liveStravaSyncRecords) var live
        $live.withLock { $0.set(record, for: rideId) }
    }

    static let liveValue = PersistenceClient.live(
        stores: PersistentStores(
            history: .shared,
            tracks: .shared,
            supportDirectory: .applicationSupportDirectory,
            documentsDirectory: .documentsDirectory
        ),
        searchIndexSink: SpotlightSearchIndexSink(),
        searchIndexStamps: .userDefaults
    )

    /// Inert, except that the ride-end, ride-delete and route-delete writes fail a test that
    /// didn't stub them (#727): a silent no-op let a new write path go untested.
    static let testValue = PersistenceClient(
        flushTrackPoints: { _ in },
        fetchTrackPoints: { _ in [] },
        fetchRide: { _ in RideExportMetadata(title: "", startedAt: .init(timeIntervalSince1970: 0)) },
        fetchRideStats: { _ in RideStats(averageSpeedMPS: 0, maxSpeedMPS: 0) },
        createRide: { _, _, _ in },
        updateRideSummary: { _ in },
        finalizeRide: unimplemented("PersistenceClient.finalizeRide"),
        finalizeRideWithoutWorkout: unimplemented("PersistenceClient.finalizeRideWithoutWorkout"),
        renameRide: { _, _ in },
        updateRideNotes: { _, _ in },
        replaceRideGPX: unimplemented("PersistenceClient.replaceRideGPX"),
        saveRideWeatherNarrative: { _, _ in },
        saveRideMapThumbnail: { _, _, _ in },
        fetchRideIdsMissingMapThumbnail: { [] },
        fetchRideMapThumbnail: { _ in nil },
        fetchRideIdsMissingIndoorCheck: { [] },
        saveRideIsIndoor: { _, _ in },
        fetchRidesOwedHealthWorkout: { [] },
        settleRideHealthWorkout: { _ in },
        setHealthWorkoutStatus: { _, _ in },
        countRidesDeferredHealthWorkout: { 0 },
        oweDeferredHealthWorkouts: {},
        fetchRidesOwedFinishStats: { [] },
        saveRideFinishStats: { _, _ in },
        fetchRidesOwedSync: { [] },
        fetchSyncRecord: { _, _ in nil },
        saveSyncRecord: { _, _ in },
        deleteSyncRecord: { _, _ in },
        fetchRidesWithStravaWork: { [] },
        appendVehiclePassEvents: { _ in },
        fetchVehiclePassEvents: { _ in [] },
        deleteRide: unimplemented("PersistenceClient.deleteRide"),
        fetchRideGPXFileNames: { [] },
        fetchResumableRide: { nil },
        fetchRides: { [] },
        fetchRideSummary: { _ in nil },
        importRoute: { _ in RouteSummary.empty },
        replaceRoute: { _, _ in RouteSummary.empty },
        fetchRoutes: { [] },
        fetchRoute: { _ in nil },
        fetchRouteSummary: { _ in nil },
        deleteRoute: unimplemented("PersistenceClient.deleteRoute"),
        fetchRouteRides: { _ in [] },
        saveRouteSurface: { _, _ in },
        saveRouteNarrative: { _, _ in },
        backfillRouteTerrain: { 0 },
        backfillRouteStarts: { 0 },
        saveRouteMapThumbnail: { _, _, _ in },
        fetchRouteIdsMissingMapThumbnail: { [] },
        fetchRouteMapThumbnail: { _ in nil },
        clearStravaCaches: {},
        fetchStravaSegments: { _, _ in nil },
        saveStravaSegments: { _, _ in },
        purgeStravaCaches: { _ in },
        fetchStravaRoutes: { [] },
        saveStravaRoute: { _, _, _ in RouteSummary.empty },
        deleteStravaRoute: { _ in },
        deleteStravaRoutesNotIn: { _ in },
        storeStatus: { .available },
        resetUnavailableStores: { PersistentStoreReset(preservedStores: [], status: .available) },
        rebuildSearchIndex: {},
        refreshSearchIndex: {},
        waitForSearchIndex: {}
    )
}

extension DependencyValues {
    var persistenceClient: PersistenceClient {
        get { self[PersistenceClient.self] }
        set { self[PersistenceClient.self] = newValue }
    }
}

// MARK: - Live implementation

private func batchInsertTrackPoints(_ points: [TrackPointDTO], container: NSPersistentContainer) async throws {
    let context = container.newBackgroundContext()
    // Built inside `perform`, on the context's queue: the request isn't Sendable, so it
    // can't be made out here and carried in.
    try await context.perform {
        var index = 0
        let request = NSBatchInsertRequest(entityName: "TrackPoint", managedObjectHandler: { managedObject in
            guard index < points.count else { return true }
            let point = points[index]
            let mo = managedObject as! TrackPointMO
            mo.id = point.id
            mo.rideId = point.rideId
            mo.timestamp = point.timestamp
            mo.latitude = point.latitude
            mo.longitude = point.longitude
            mo.altitudeMeters = point.altitudeMeters.map(NSNumber.init(value:))
            mo.horizontalAccuracyMeters = point.horizontalAccuracyMeters
            // Every optional sensor field stores "no reading" as a negative sentinel, because
            // the attributes are non-optional scalars. It has to be negative, not 0: a
            // coasting rider genuinely reads 0 rpm and a stopped rider 0 m/s, and 0 as the
            // sentinel silently erased those readings on the way back out (#211).
            mo.speedMPS = point.speedMPS ?? -1.0
            mo.speedSourceRaw = point.speedSource.rawValue
            mo.heartRateBPM = Int16(clamping: point.heartRateBPM ?? -1)
            mo.heartRateSourceRaw = point.heartRateSource.rawValue
            mo.cadenceRPM = Int16(clamping: point.cadenceRPM ?? -1)
            mo.powerWatts = Int16(clamping: point.powerWatts ?? -1)
            // Not a sensor reading, so no sentinel: 0 is the first segment (#263).
            mo.segmentIndex = Int16(clamping: point.segmentIndex)
            mo.isPositionTrusted = point.isPositionTrusted
            index += 1
            return false
        })
        request.resultType = .statusOnly
        let result = try context.execute(request) as! NSBatchInsertResult
        guard result.result as? Bool == true else { throw PersistenceError.batchInsertFailed }
    }
}

/// Runs a Strava cache deletion on the ride store, then the route store, the second even when
/// the first throws, and rethrows the first failure. One store failing must not keep the other's
/// Strava data past its seven days or a disconnect (PRD §8.12, #634).
private func bothStravaStores(
    _ rides: () async throws -> Void,
    _ routes: () async throws -> Void
) async throws {
    var failure: (any Error)?
    do { try await rides() } catch { failure = error }
    try await routes()
    if let failure { throw failure }
}

/// Deletes a ride's file, its time series and its rows, in that order (#261).
///
/// The order is the whole design: the `Ride` row is the only thing that knows where the
/// GPX file is and the only thing any screen can reach the other three from, so it goes
/// last. Interrupted anywhere before that — a crash, a throw — leaves a ride the rider can
/// see and delete again, rather than the unreachable leftovers this issue is about.
///
/// File removal is non-fatal for the same reason: a missing or unreadable file must not
/// strand the rows behind it, and the rider's intent was to be rid of the ride either way.
private func deleteRideLive(
    id: UUID,
    rideActor: RidePersistenceActor,
    container: NSPersistentContainer
) async throws {
    try await rideActor.removeGPXFile(id: id)
    try await batchDeleteTrackPoints(rideId: id, container: container)
    try await rideActor.deleteRide(id: id)
}

/// The CoreData half — a 70-minute ride is roughly 4 200 rows, so this is a batch delete
/// rather than a fetch-and-delete loop, mirroring `batchInsertTrackPoints`.
///
/// Nothing merges the result into `viewContext`, deliberately: no view holds a fetched
/// `TrackPointMO`. Every read of this table goes through `fetchTrackPointsLive`, which
/// starts a fresh background context and so sees the deletion already applied.
private func batchDeleteTrackPoints(rideId: UUID, container: NSPersistentContainer) async throws {
    let context = container.newBackgroundContext()
    try await context.perform {
        let fetchRequest = NSFetchRequest<NSFetchRequestResult>(entityName: "TrackPoint")
        fetchRequest.predicate = NSPredicate(format: "rideId == %@", rideId as CVarArg)
        let request = NSBatchDeleteRequest(fetchRequest: fetchRequest)
        request.resultType = .resultTypeStatusOnly
        let result = try context.execute(request) as! NSBatchDeleteResult
        guard result.result as? Bool == true else { throw PersistenceError.batchDeleteFailed }
    }
}

/// The owed rides whose track can be read (#206). While tracks are on their stand-in, that is
/// only the rides recorded since launch: every other ride's points are in the store that didn't
/// open. A backfill reading none there would store finish stats and write an Apple Health
/// workout from an empty track, for good. Those rides stay owed until the store opens again or
/// is reset.
private func ridesWithTrackOnHand<Owed: Sendable>(
    _ owed: [Owed],
    rideId: (Owed) -> UUID,
    stores: PersistentStores
) async throws -> [Owed] {
    guard stores.status.tracks != nil else { return owed }
    let container = stores.trackContainer
    var onHand: [Owed] = []
    for ride in owed {
        if try await hasTrackPoints(rideId: rideId(ride), container: container) {
            onHand.append(ride)
        }
    }
    return onHand
}

private func hasTrackPoints(rideId: UUID, container: NSPersistentContainer) async throws -> Bool {
    let context = container.newBackgroundContext()
    return try await context.perform {
        let request = NSFetchRequest<TrackPointMO>(entityName: "TrackPoint")
        request.predicate = NSPredicate(format: "rideId == %@", rideId as CVarArg)
        request.fetchLimit = 1
        return try context.count(for: request) > 0
    }
}

private func fetchTrackPointsLive(rideId: UUID, container: NSPersistentContainer) async throws -> [TrackPointDTO] {
    let context = container.newBackgroundContext()
    return try await context.perform {
        let request = NSFetchRequest<TrackPointMO>(entityName: "TrackPoint")
        request.predicate = NSPredicate(format: "rideId == %@", rideId as CVarArg)
        request.sortDescriptors = [NSSortDescriptor(key: "timestamp", ascending: true)]
        request.fetchBatchSize = 500
        return try context.fetch(request).map { mo in
            TrackPointDTO(
                id: mo.id,
                rideId: mo.rideId,
                timestamp: mo.timestamp,
                latitude: mo.latitude,
                longitude: mo.longitude,
                altitudeMeters: mo.altitudeMeters?.doubleValue,
                horizontalAccuracyMeters: mo.horizontalAccuracyMeters,
                // Negative is the "no reading" sentinel for every optional sensor
                // field; 0 is a real measurement and round-trips as one (#211).
                speedMPS: mo.speedMPS < 0 ? nil : mo.speedMPS,
                speedSource: SensorSource(rawValue: mo.speedSourceRaw) ?? .none,
                heartRateBPM: mo.heartRateBPM < 0 ? nil : Int(mo.heartRateBPM),
                heartRateSource: SensorSource(rawValue: mo.heartRateSourceRaw) ?? .none,
                cadenceRPM: mo.cadenceRPM < 0 ? nil : Int(mo.cadenceRPM),
                powerWatts: mo.powerWatts < 0 ? nil : Int(mo.powerWatts),
                segmentIndex: Int(mo.segmentIndex),
                isPositionTrusted: mo.isPositionTrusted
            )
        }
    }
}
