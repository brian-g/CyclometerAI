import Foundation
import SwiftData
import os

// Stream live: Console.app / Xcode console, filter subsystem "xyz.acmeapps.ride".
private let logger = Logger.cyclometer(.persistence)

/// Serializes every SwiftData `Route` access behind one long-lived ModelContext, the way
/// `RidePersistenceActor` does for rides.
///
/// A second actor rather than more methods on that one, because the two own disjoint
/// tables and neither reads the other's: this touches only `Route`, `RidePersistenceActor`
/// only `Ride` and `VehiclePassEvent`. Keeping them apart means there is no cross-context
/// staleness to reason about, and a route import — user-initiated and rare — never queues
/// behind the 30-second ride checkpoint, which runs for the whole duration of every ride.
/// The one place a ride needs route data, `createRide`, is handed a `RouteReference`
/// rather than resolving an id against this table, which is what keeps that true.
@ModelActor
actor RoutePersistenceActor {

    /// Persists a parsed file. Returns the stored summary because the importing screen
    /// needs the new id to select or navigate to what it just imported.
    ///
    /// Always a new row. Whether the file duplicates a route already here is the importing
    /// screen's question (#721, `RouteDuplicate`), since only it can ask the rider; an Overwrite
    /// comes back through `replaceRoute`.
    func importRoute(_ imported: ImportedRoute) throws -> RouteSummary {
        let route = Route(imported: imported)
        // Read before the insert: after it, `route` shares the context's region, which the
        // compiler can't tie to this actor (#728). Same in `replaceRoute` and `saveStravaRoute`.
        let summary = route.summary
        try savingChanges("importRoute", id: route.id, context: modelContext) {
            modelContext.insert(route)
        }
        return summary
    }

    /// An import's Overwrite (#721): the route under `id` becomes the file, imported now. The id
    /// stays, so rides on the route keep it in S20's Previous Rides; everything else is the new
    /// file's.
    ///
    /// A fresh row under the same id rather than the old row's fields rewritten, so every derived
    /// column is derived once, in `Route.init`, and the surface, narrative and thumbnail start
    /// empty for their backfills to fill in for the new geometry. One save, so the store never
    /// holds both rows or neither. A route deleted while the rider was deciding is simply saved.
    ///
    /// A failed save is rolled back. Left pending in this long-lived context, the delete and the
    /// insert would be committed by the next route write's save — a thumbnail, a surface — and
    /// the Overwrite the rider was told failed would happen anyway, the old route gone with it.
    func replaceRoute(id: UUID, with imported: ImportedRoute) throws -> RouteSummary {
        let route = Route(imported: imported, id: id)
        let summary = route.summary
        do {
            try savingChanges("replaceRoute", id: id, context: modelContext) {
                if let old = try routeRow(id: id) { modelContext.delete(old) }
                modelContext.insert(route)
            }
        } catch {
            modelContext.rollback()
            throw error
        }
        return summary
    }

    /// The library: every route the rider owns, newest first, matching the rides list. Scalar
    /// columns only — `RouteSummary` carries no geometry, so this never decodes a polyline blob.
    /// Cached Strava routes aren't the rider's and stay out (#634), which also keeps them out of
    /// the surface and narrative backfills that run over this list.
    func fetchRoutes() throws -> [RouteSummary] {
        do {
            let descriptor = FetchDescriptor<Route>(
                predicate: #Predicate { $0.stravaRouteID == nil },
                sortBy: [SortDescriptor(\.importedAt, order: .reverse)]
            )
            return try modelContext.fetch(descriptor).map(\.summary)
        } catch {
            logger.error("fetchRoutes failed: \(error.localizedDescription, privacy: .public)")
            throw error
        }
    }

    /// The whole route, geometry decoded. `nil` rather than a thrown `.routeNotFound`,
    /// deliberately: unlike a ride id — which the app minted moments earlier and must
    /// therefore exist — a route id can be a dangling FK *by design*, because deleting a
    /// route leaves `Ride.routeId` pointing at nothing. Absence is an expected outcome
    /// here, not an error.
    func fetchRoute(id: UUID) throws -> RouteDetail? {
        try routeRow(id: id)?.detail
    }

    /// The route without its geometry, for a screen that only links to it — S15 (#426). Nil
    /// for a dangling id, as `fetchRoute`.
    func fetchRouteSummary(id: UUID) throws -> RouteSummary? {
        try routeRow(id: id)?.summary
    }

    /// No-op when the route is already gone — deleting something twice is not a failure,
    /// and S19's swipe-to-delete can race its own list refresh.
    ///
    /// Rides that referenced this route keep their `routeId` and their `routeName`. The
    /// id is left dangling on purpose: `routeName` is the historical record of what the
    /// ride was, and clearing either would rewrite history to tidy up a foreign key.
    func deleteRoute(id: UUID) throws {
        guard let route = try routeRow(id: id) else { return }
        try savingChanges("deleteRoute", id: id, context: modelContext) {
            modelContext.delete(route)
        }
    }

    /// Stores a route's OpenStreetMap surface (#252), written after import like the map
    /// thumbnail (`saveMapThumbnail`).
    /// No-op when the route was deleted while the lookup was in flight.
    func saveRouteSurface(id: UUID, surface: RouteSurfaceBreakdown) throws {
        guard let route = try routeRow(id: id) else { return }
        let data = try JSONEncoder().encode(surface)
        try savingChanges("saveRouteSurface", id: id, context: modelContext) {
            route.surfaceData = data
        }
    }

    /// Stores S20's on-device narrative (#203), written after import like the surface.
    /// No-op when the route was deleted while the model was writing it, like `saveRouteSurface`.
    func saveRouteNarrative(id: UUID, narrative: String) throws {
        guard let route = try routeRow(id: id) else { return }
        try savingChanges("saveRouteNarrative", id: id, context: modelContext) {
            route.terrainNarrative = narrative
        }
    }

    /// S19's map thumbnail, both appearances in one save (#273). A write of its own rather than
    /// part of `importRoute`, for the reason `RidePersistenceActor.saveMapThumbnail` gives: the
    /// render needs map tiles, and the import must not wait on them. No-op when the route was
    /// deleted while it rendered, like `saveRouteSurface`.
    func saveMapThumbnail(id: UUID, light: Data, dark: Data) throws {
        guard let route = try routeRow(id: id) else { return }
        try savingChanges("saveRouteMapThumbnail", id: id, context: modelContext) {
            route.mapThumbnailLight = light
            route.mapThumbnailDark = dark
        }
    }

    // MARK: - Cached Strava routes (#634, DataModel.md §3.8.1)

    /// The cached Strava routes, newest fetch first: what S19's Strava tab shows when Strava
    /// can't be reached, and what tells it which rows open offline.
    func fetchStravaRoutes() throws -> [RouteSummary] {
        do {
            let descriptor = FetchDescriptor<Route>(
                predicate: #Predicate { $0.stravaRouteID != nil },
                sortBy: [SortDescriptor(\.importedAt, order: .reverse)]
            )
            return try modelContext.fetch(descriptor).map(\.summary)
        } catch {
            logger.error("fetchStravaRoutes failed: \(error.localizedDescription, privacy: .public)")
            throw error
        }
    }

    /// Writes a Strava route's fetch, whole, under its derived id: inserted the first time,
    /// replaced in place after that, so `Ride.routeId` on the rides that followed it resolves
    /// again. `importedAt` and the fetch time are both `fetchedAt`. No surface and no narrative.
    func saveStravaRoute(_ imported: ImportedRoute, stravaRouteID: String, fetchedAt: Date) throws -> RouteSummary {
        let id = StravaConfig.routeUUID(stravaRouteID)
        let route = Route(imported: imported, id: id, importedAt: fetchedAt)
        route.stravaRouteID = stravaRouteID
        route.stravaSegmentsFetchedAt = fetchedAt
        let summary = route.summary
        let existing = try routeRow(id: id)
        try savingChanges("saveStravaRoute", id: id, context: modelContext) {
            // Delete and insert under the same id rather than copying column by column: the row
            // is a cache with nothing of the rider's on it, and a new column can't be forgotten.
            if let existing { modelContext.delete(existing) }
            modelContext.insert(route)
        }
        return summary
    }

    /// Deletes one cached Strava route: Strava answered 404 for it. No-op when it isn't cached.
    func deleteStravaRoute(stravaRouteID: String) throws {
        try deleteStravaRoutes("deleteStravaRoute", #Predicate { $0.stravaRouteID == stravaRouteID })
    }

    /// Deletes the cached Strava routes missing from a list read to its last page: gone from
    /// Strava, or no longer visible to the app.
    func deleteStravaRoutes(notIn kept: Set<String>) throws {
        let cached = try fetchStravaRoutes().compactMap(\.stravaRouteID)
        let gone = cached.filter { !kept.contains($0) }
        guard !gone.isEmpty else { return }
        try deleteStravaRoutes("deleteStravaRoutesNotIn", #Predicate { route in
            route.stravaRouteID.flatMap { gone.contains($0) } ?? false
        })
    }

    /// Deletes every cached Strava route, when Strava is disconnected or refuses a refresh (PRD
    /// §8.12). A route the rider exported from Strava and opened as a file is a library route
    /// with no `stravaRouteID`, and stays (OQ-S3).
    func clearStravaCaches() throws {
        try deleteStravaRoutes("clearStravaCaches", #Predicate { $0.stravaRouteID != nil })
    }

    /// Deletes the cached Strava routes fetched before `date`: the seven-day sweep. A row with no
    /// fetch time can't be dated, so it goes too.
    func purgeStravaCaches(fetchedBefore date: Date) throws {
        try deleteStravaRoutes("purgeStravaCaches", #Predicate { route in
            route.stravaRouteID != nil && (route.stravaSegmentsFetchedAt.flatMap { $0 < date } ?? true)
        })
    }

    private func deleteStravaRoutes(_ operation: String, _ predicate: Predicate<Route>) throws {
        do {
            let routes = try modelContext.fetch(FetchDescriptor<Route>(predicate: predicate))
            guard !routes.isEmpty else { return }
            for route in routes { modelContext.delete(route) }
            try modelContext.save()
            logger.notice("\(operation, privacy: .public) deleted \(routes.count, privacy: .public) Strava routes")
        } catch {
            logger.error("\(operation, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
            throw error
        }
    }

    /// Library routes still without a map thumbnail, newest first (#273) — what
    /// `RouteMapThumbnail.backfill` works through. Not a cached Strava route: its thumbnail is
    /// drawn in memory from Strava's summary polyline, and none is stored (#634).
    func routeIdsMissingMapThumbnail() throws -> [UUID] {
        do {
            let descriptor = FetchDescriptor<Route>(
                predicate: #Predicate { $0.mapThumbnailLight == nil && $0.stravaRouteID == nil },
                sortBy: [SortDescriptor(\.importedAt, order: .reverse)]
            )
            return try modelContext.fetch(descriptor).map(\.id)
        } catch {
            logger.error("routeIdsMissingMapThumbnail failed: \(error.localizedDescription, privacy: .public)")
            throw error
        }
    }

    /// One route's stored thumbnail (#273). Nil for a route without one, and for an unknown id,
    /// which a row outliving its route's delete can ask about.
    func fetchMapThumbnail(id: UUID) throws -> RideMapThumbnailData? {
        do {
            guard let route = try routeRow(id: id),
                  let light = route.mapThumbnailLight, let dark = route.mapThumbnailDark
            else { return nil }
            return RideMapThumbnailData(light: light, dark: dark)
        } catch {
            logger.error("fetchMapThumbnail(\(id, privacy: .public)) failed: \(error.localizedDescription, privacy: .public)")
            throw error
        }
    }

    /// Derives terrain for routes imported before #252, whose polylines were stored but never
    /// analysed. Returns how many it filled in, so the caller re-reads only when that is not 0.
    ///
    /// Only routes with elevation qualify, so a route without `<ele>` is never decoded here. One
    /// with elevation can still analyse to nil — a polyline that no longer decodes, or one with
    /// no length — and that route is marked with an empty `terrainData`, which reads back as no
    /// analysis but keeps it out of this predicate. Left nil, it would be decoded and
    /// re-analysed to nil on every visit to the Routes tab, forever.
    func backfillRouteTerrain() throws -> Int {
        let descriptor = FetchDescriptor<Route>(
            predicate: #Predicate { $0.terrainData == nil && $0.elevationGainMeters != nil }
        )
        do {
            var filled = 0
            for route in try modelContext.fetch(descriptor) {
                route.terrainData = try RouteTerrain.analyze(route.coordinates).map { try JSONEncoder().encode($0) }
                    ?? Data()
                filled += 1
            }
            guard filled > 0 else { return 0 }
            try modelContext.save()
            logger.notice("backfilled terrain on \(filled, privacy: .public) routes")
            return filled
        } catch {
            logger.error("backfillRouteTerrain failed: \(error.localizedDescription, privacy: .public)")
            throw error
        }
    }

    /// Polylines `backfillRouteStarts` decodes per save.
    private static let startBackfillBatchSize = 20

    /// Stores the start of every route imported before #706, which S19 and S05.2 order by. Decodes
    /// each such polyline once; a route with no points keeps no start and is never fetched here.
    ///
    /// A polyline that no longer decodes has no first point, so its bounding box's centre stands
    /// in. Left nil, the route would match this predicate and be decoded again on every visit to
    /// S19 and S05.2, forever — what `backfillRouteTerrain`'s empty marker prevents for terrain.
    ///
    /// In batches of `startBackfillBatchSize`, each saved, yielding the actor between them. In one
    /// turn, the first visit after the update would hold every route's polyline in memory at once,
    /// and the list read S19 or S05.2 sends beside this one would wait behind all of them.
    func backfillRouteStarts() async throws -> Int {
        var descriptor = FetchDescriptor<Route>(
            predicate: #Predicate { $0.startLatitude == nil && $0.coordinateCount > 0 }
        )
        descriptor.fetchLimit = Self.startBackfillBatchSize
        do {
            var filled = 0
            while true {
                let batch = try modelContext.fetch(descriptor)
                guard !batch.isEmpty else { break }
                for route in batch {
                    if let start = route.coordinates.first {
                        route.startLatitude = start.latitude
                        route.startLongitude = start.longitude
                    } else {
                        route.startLatitude = (route.minLatitude + route.maxLatitude) / 2
                        route.startLongitude = (route.minLongitude + route.maxLongitude) / 2
                    }
                }
                // Every row in the batch now has a start, so the next fetch is past it.
                try modelContext.save()
                filled += batch.count
                await Task.yield()
            }
            guard filled > 0 else { return 0 }
            logger.notice("backfilled the start of \(filled, privacy: .public) routes")
            return filled
        } catch {
            logger.error("backfillRouteStarts failed: \(error.localizedDescription, privacy: .public)")
            throw error
        }
    }

    /// The row itself, for the callers that need the object rather than a DTO.
    /// Named apart from `fetchRoute(id:)` on purpose — overloading on return type alone
    /// would make every call site's meaning depend on inference.
    private func routeRow(id: UUID) throws -> Route? {
        var descriptor = FetchDescriptor<Route>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }
}
