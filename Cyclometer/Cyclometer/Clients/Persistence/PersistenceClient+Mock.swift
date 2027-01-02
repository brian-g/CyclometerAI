import Foundation

extension PersistenceClient {
    static func mock(
        trackPoints: [UUID: [TrackPointDTO]] = [:],
        rideExportMetadata: [UUID: RideExportMetadata] = [:],
        rideStats: [UUID: RideStats] = [:],
        vehiclePassEvents: [UUID: [VehiclePassEventDTO]] = [:],
        resumableRide: RideSummaryUpdate? = nil,
        rides: [RideListSummary] = [],
        routes: [RouteSummary] = [],
        routeDetails: [UUID: RouteDetail] = [:],
        importResult: RouteSummary? = nil,
        ridesByRoute: [UUID: [RouteRideSummary]] = [:],
        rideIdsMissingMapThumbnail: [UUID] = [],
        mapThumbnails: [UUID: RideMapThumbnailData] = [:],
        rideIdsMissingIndoorCheck: [UUID] = [],
        ridesOwedHealthWorkout: [OwedHealthWorkout] = [],
        deferredHealthRideCount: Int = 0,
        ridesOwedFinishStats: [OwedFinishStats] = [],
        ridesOwedSync: [OwedSync] = [],
        syncRecords: [UUID: [RideSyncRecord]] = [:],
        ridesWithStravaWork: [StravaWorkItem] = [],
        routeIdsMissingMapThumbnail: [UUID] = [],
        routeMapThumbnails: [UUID: RideMapThumbnailData] = [:],
        stravaSegments: [UUID: StravaSegmentCache] = [:],
        stravaRoutes: [RouteSummary] = [],
        onFlush: @escaping @Sendable ([TrackPointDTO]) -> Void = { _ in },
        onCreateRide: @escaping @Sendable (UUID, Date, RouteReference?) -> Void = { _, _, _ in },
        onUpdateRideSummary: @escaping @Sendable (RideSummaryUpdate) -> Void = { _ in },
        onFinalizeRide: @escaping @Sendable (UUID, Date, RideSummaryUpdate, URL?, HealthWorkoutStatus) -> Void = { _, _, _, _, _ in },
        onFinalizeRideWithoutWorkout: @escaping @Sendable (UUID, Date, RideSummaryUpdate) -> Void = { _, _, _ in },
        onRenameRide: @escaping @Sendable (UUID, String) -> Void = { _, _ in },
        onUpdateRideNotes: @escaping @Sendable (UUID, String) -> Void = { _, _ in },
        onReplaceRideGPX: @escaping @Sendable (UUID, Data) -> Void = { _, _ in },
        onSaveRideWeatherNarrative: @escaping @Sendable (UUID, String) -> Void = { _, _ in },
        onSaveRideMapThumbnail: @escaping @Sendable (UUID, Data, Data) -> Void = { _, _, _ in },
        onSaveRideIsIndoor: @escaping @Sendable (UUID, Bool) -> Void = { _, _ in },
        onSettleRideHealthWorkout: @escaping @Sendable (UUID) -> Void = { _ in },
        onSetHealthWorkoutStatus: @escaping @Sendable (UUID, HealthWorkoutStatus) -> Void = { _, _ in },
        onOweDeferredHealthWorkouts: @escaping @Sendable () -> Void = {},
        onSaveRideFinishStats: @escaping @Sendable (UUID, RideFinishStats) -> Void = { _, _ in },
        onSaveSyncRecord: @escaping @Sendable (UUID, RideSyncRecord) -> Void = { _, _ in },
        onDeleteSyncRecord: @escaping @Sendable (UUID, ExternalService) -> Void = { _, _ in },
        onAppendVehiclePassEvents: @escaping @Sendable ([VehiclePassEventDTO]) -> Void = { _ in },
        onDeleteRide: @escaping @Sendable (UUID) -> Void = { _ in },
        onImportRoute: @escaping @Sendable (ImportedRoute) -> Void = { _ in },
        onReplaceRoute: @escaping @Sendable (UUID, ImportedRoute) -> Void = { _, _ in },
        onDeleteRoute: @escaping @Sendable (UUID) -> Void = { _ in },
        onSaveRouteSurface: @escaping @Sendable (UUID, RouteSurfaceBreakdown) -> Void = { _, _ in },
        onSaveRouteNarrative: @escaping @Sendable (UUID, String) -> Void = { _, _ in },
        onSaveRouteMapThumbnail: @escaping @Sendable (UUID, Data, Data) -> Void = { _, _, _ in },
        onClearStravaCaches: @escaping @Sendable () -> Void = {},
        onSaveStravaSegments: @escaping @Sendable (UUID, StravaSegmentCache) -> Void = { _, _ in },
        onPurgeStravaCaches: @escaping @Sendable (Date) -> Void = { _ in },
        onSaveStravaRoute: @escaping @Sendable (ImportedRoute, String, Date) -> Void = { _, _, _ in },
        onDeleteStravaRoute: @escaping @Sendable (String) -> Void = { _ in },
        onDeleteStravaRoutesNotIn: @escaping @Sendable (Set<String>) -> Void = { _ in },
        backfilledRouteCount: Int = 0,
        backfilledRouteStartCount: Int = 0,
        storeStatus: PersistentStoreStatus = .available,
        storeReset: PersistentStoreReset = PersistentStoreReset(preservedStores: [], status: .available)
    ) -> PersistenceClient {
        PersistenceClient(
            flushTrackPoints: { onFlush($0) },
            fetchTrackPoints: { trackPoints[$0] ?? [] },
            fetchRide: {
                // Matches live's throw-on-unknown-rideId behavior (RidePersistenceActor),
                // unlike fetchTrackPoints/fetchVehiclePassEvents where an empty result is
                // itself the faithful live behavior for an unknown rideId.
                guard let metadata = rideExportMetadata[$0] else { throw PersistenceError.rideNotFound }
                return metadata
            },
            fetchRideStats: {
                // Throws for an unknown id, like `fetchRide` above and the live actor.
                guard let stats = rideStats[$0] else { throw PersistenceError.rideNotFound }
                return stats
            },
            createRide: { onCreateRide($0, $1, $2) },
            updateRideSummary: { onUpdateRideSummary($0) },
            finalizeRide: { onFinalizeRide($0, $1, $2, $3, $4) },
            finalizeRideWithoutWorkout: { onFinalizeRideWithoutWorkout($0, $1, $2) },
            renameRide: { onRenameRide($0, $1) },
            updateRideNotes: { onUpdateRideNotes($0, $1) },
            replaceRideGPX: { onReplaceRideGPX($0, $1) },
            saveRideWeatherNarrative: { onSaveRideWeatherNarrative($0, $1) },
            saveRideMapThumbnail: { onSaveRideMapThumbnail($0, $1, $2) },
            fetchRideIdsMissingMapThumbnail: { rideIdsMissingMapThumbnail },
            fetchRideMapThumbnail: { mapThumbnails[$0] },
            fetchRideIdsMissingIndoorCheck: { rideIdsMissingIndoorCheck },
            saveRideIsIndoor: { onSaveRideIsIndoor($0, $1) },
            fetchRidesOwedHealthWorkout: { ridesOwedHealthWorkout },
            settleRideHealthWorkout: { onSettleRideHealthWorkout($0) },
            setHealthWorkoutStatus: { onSetHealthWorkoutStatus($0, $1) },
            countRidesDeferredHealthWorkout: { deferredHealthRideCount },
            oweDeferredHealthWorkouts: { onOweDeferredHealthWorkouts() },
            fetchRidesOwedFinishStats: { ridesOwedFinishStats },
            saveRideFinishStats: { onSaveRideFinishStats($0, $1) },
            fetchRidesOwedSync: { ridesOwedSync },
            fetchSyncRecord: { rideId, service in syncRecords[rideId]?.first { $0.service == service } },
            saveSyncRecord: { onSaveSyncRecord($0, $1) },
            deleteSyncRecord: { onDeleteSyncRecord($0, $1) },
            fetchRidesWithStravaWork: { ridesWithStravaWork },
            appendVehiclePassEvents: { onAppendVehiclePassEvents($0) },
            fetchVehiclePassEvents: { vehiclePassEvents[$0] ?? [] },
            deleteRide: { onDeleteRide($0) },
            fetchRideGPXFileNames: { [] },
            fetchResumableRide: { resumableRide },
            fetchRides: { rides },
            fetchRideSummary: { id in rides.first { $0.id == id } },
            importRoute: {
                onImportRoute($0)
                // Unscripted, this runs the caller's route through the same derivation the
                // live path uses, so a feature test sees real distance and elevation
                // without standing up a store. `importResult` is for the tests that need a
                // known id back: the live path mints a fresh UUID below the dependency
                // boundary, so `$0.uuid = .incrementing` cannot reach it.
                return importResult ?? RouteSummary(imported: $0)
            },
            replaceRoute: {
                onReplaceRoute($0, $1)
                return RouteSummary(imported: $1, id: $0)
            },
            fetchRoutes: { routes },
            fetchRoute: { routeDetails[$0] },
            // Either scripting serves, so a test that only lists routes need not build details.
            fetchRouteSummary: { id in routes.first { $0.id == id } ?? routeDetails[id]?.summary },
            deleteRoute: { onDeleteRoute($0) },
            fetchRouteRides: { ridesByRoute[$0] ?? [] },
            saveRouteSurface: { onSaveRouteSurface($0, $1) },
            saveRouteNarrative: { onSaveRouteNarrative($0, $1) },
            backfillRouteTerrain: { backfilledRouteCount },
            backfillRouteStarts: { backfilledRouteStartCount },
            saveRouteMapThumbnail: { onSaveRouteMapThumbnail($0, $1, $2) },
            fetchRouteIdsMissingMapThumbnail: { routeIdsMissingMapThumbnail },
            fetchRouteMapThumbnail: { routeMapThumbnails[$0] },
            clearStravaCaches: { onClearStravaCaches() },
            fetchStravaSegments: { id, now in
                stravaSegments[id].flatMap { StravaSegmentCachePolicy.isExpired(fetchedAt: $0.fetchedAt, now: now) ? nil : $0 }
            },
            saveStravaSegments: { onSaveStravaSegments($0, $1) },
            purgeStravaCaches: { onPurgeStravaCaches($0) },
            fetchStravaRoutes: { stravaRoutes },
            saveStravaRoute: { imported, stravaRouteID, fetchedAt in
                onSaveStravaRoute(imported, stravaRouteID, fetchedAt)
                // The live derivation, so a feature test sees the id and summary the store would.
                return .cachedStrava(imported, stravaRouteID: stravaRouteID, fetchedAt: fetchedAt)
            },
            deleteStravaRoute: { onDeleteStravaRoute($0) },
            deleteStravaRoutesNotIn: { onDeleteStravaRoutesNotIn($0) },
            storeStatus: { storeStatus },
            resetUnavailableStores: { storeReset },
            rebuildSearchIndex: {},
            refreshSearchIndex: {},
            waitForSearchIndex: {}
        )
    }
}
