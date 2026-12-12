import Foundation
import SwiftData

/// A planned route imported from a `.gpx` file (DataModel.md schema v1.1, brought
/// forward into MVP by M8). Written once at import, read whole at ride start — with one
/// exception, `surfaceData`, which arrives from the network after the import has saved.
///
/// The polyline and the file's turn cues are JSON blobs in external storage rather than
/// child rows: nothing queries *inside* them, and the scalar columns above them are what
/// S19's list, its filters and S05.1's row actually read — so none of those screens pays
/// to decode a polyline that, for a route exported from a recorded ride, can run to tens
/// of thousands of points.
///
/// Elevation is deliberately **not** a third blob. `RouteCoordinate.elevationMeters`
/// already carries it per point, and a second copy could drift from the first.
///
/// Any non-optional attribute added here later needs a *declaration-site* default
/// (`= 0`, not just an `init` assignment): SwiftData takes the store-level default from
/// the declaration, and lightweight migration cannot backfill a mandatory attribute that
/// has none — it fails the whole store load and crashes at launch (#186, `Ride.swift:8`).
/// That rule does not bind the attributes below, because an entity arriving in the
/// schema for the first time has no existing rows to backfill.
@Model
final class Route {
    /// Used when the GPX names itself nowhere. `ImportedRoute.name` is a `var`, so an
    /// importing screen with a better fallback — the filename, say — sets it first.
    static let defaultName = "Imported Route"

    // MARK: - Identity
    var id: UUID
    var name: String
    /// S19's route row subtitle: the file's `<desc>`, falling back to `<type>`.
    var terrainDescription: String?
    var importedAt: Date

    // MARK: - Derived at import (RouteGeometry)
    var distanceMeters: Double
    var coordinateCount: Int
    /// Nil when the source GPX carried no `<ele>` at all — distinct from `0`, which is a
    /// genuinely flat route. S20 hides its whole elevation section on nil (#195).
    var elevationGainMeters: Double?
    var elevationLossMeters: Double?

    // MARK: - Analysis (#252)
    // Small JSON blobs rather than columns: nothing filters on them, S19's row reads them
    // whole, and a climb list has no flat shape. Inline rather than external storage — a few
    // hundred bytes each, read for every row. Both optional, so a store from before #252
    // migrates lightly with nil in each.

    /// `RouteTerrainAnalysis`, derived at import. Nil exactly when `elevationGainMeters` is,
    /// except on a route imported before #252, which `backfillRouteTerrain` fills in — with an
    /// empty value, read back as no analysis, when the polyline has elevation but no length.
    var terrainData: Data?

    /// `RouteSurfaceBreakdown` from OpenStreetMap. Nil until the lookup succeeds, which may
    /// be long after import — the import never waits on the network.
    var surfaceData: Data?

    /// S20's paragraph from the on-device model (#203), number-free (`RouteNarrative.validated`).
    /// Nil until it is written, which needs Apple Intelligence and may be long after import, and
    /// for good on a route with no terrain analysis. Optional, so an older store migrates lightly.
    var terrainNarrative: String?

    // The JSON columns are read, and written in `init`, through `JSONColumn` (#563), which logs a
    // value that doesn't decode or encode rather than passing it off as absent.

    /// Nil also for the empty value `backfillRouteTerrain` stores, which `JSONColumn` reads as none.
    var terrain: RouteTerrainAnalysis? {
        Self.column("terrainData", of: id).read(RouteTerrainAnalysis.self, from: terrainData)
    }

    var surface: RouteSurfaceBreakdown? {
        Self.column("surfaceData", of: id).read(RouteSurfaceBreakdown.self, from: surfaceData)
    }

    // MARK: - Strava (#628)
    // DataModel.md §3.8.1. All optional, so an older store migrates lightly with nil in each.

    /// Non-nil for a cached Strava route (#634), nil for a library route. A cached route is
    /// browsed, never imported (Strava API Policy §6.2): its `id` is derived from this
    /// (`StravaConfig.routeUUID`), and the row is deleted seven days after its fetch, on
    /// disconnect, and when Strava answers that it's gone.
    var stravaRouteID: String?

    /// Unused, stays nil: S20's segments were dropped (#637). Kept so the store needs no migration.
    var stravaSegmentsData: Data?

    /// A cached Strava route's fetch time (the name predates #637): refetched when shown more
    /// than a day after it, deleted seven days after it (`StravaCachePolicy`).
    var stravaSegmentsFetchedAt: Date?

    // MARK: - Bounding box
    // Flat columns rather than a nested value so a #Predicate can filter on them:
    // #194's map-as-filter has to narrow routes to a viewport without loading polylines.
    var minLatitude: Double
    var maxLatitude: Double
    var minLongitude: Double
    var maxLongitude: Double

    // MARK: - Start (#706)
    // The first point of the polyline, as columns so S19 and S05.2 can order routes by how far
    // the rider is from each start without decoding a polyline. Optional, so an older store
    // migrates lightly; `backfillRouteStarts` fills in a route imported before #706.
    var startLatitude: Double?
    var startLongitude: Double?

    // MARK: - Geometry (external storage)
    @Attribute(.externalStorage)
    var polylineData: Data?

    /// Get-only: a route is written once at import and never edited, so there is no
    /// setter to misuse. `init` writes the blob directly.
    var coordinates: [RouteCoordinate] {
        Self.column("polylineData", of: id).read([RouteCoordinate].self, from: polylineData) ?? []
    }

    @Attribute(.externalStorage)
    var cuePointsData: Data?

    var cuePoints: [RouteCuePoint] {
        Self.column("cuePointsData", of: id).read([RouteCuePoint].self, from: cuePointsData) ?? []
    }

    /// Static so `init` can use it before every stored property is set.
    private static func column(_ name: String, of id: UUID) -> JSONColumn {
        JSONColumn(entity: "Route", name: name, owner: id)
    }

    // MARK: - Map Thumbnail (#273)
    // S19's row image, the route's polyline over a static map, rendered after import by
    // `RouteMapThumbnail.backfill` (which also catches routes imported before #273). PNG, one
    // per appearance, for the reason given on `Ride.mapThumbnailLight`. Nil until a capture
    // succeeds; optional, so an older store migrates lightly.
    @Attribute(.externalStorage)
    var mapThumbnailLight: Data?
    @Attribute(.externalStorage)
    var mapThumbnailDark: Data?

    /// The only way a `Route` is made: from a parsed file, deriving distance, elevation
    /// and bounds once. Everything derived is stored rather than recomputed on read,
    /// because S19 sorts and filters on it.
    init(imported: ImportedRoute, id: UUID = UUID(), importedAt: Date = .now) {
        // The derivation itself lives on RouteSummary, so the one place that computes
        // these numbers is a plain value type — callers that want them without a store
        // (PersistenceClient.mock) don't have to allocate a @Model to get at it.
        let summary = RouteSummary(imported: imported, id: id, importedAt: importedAt)

        self.id = summary.id
        self.name = summary.name
        self.terrainDescription = summary.terrainDescription
        self.importedAt = summary.importedAt

        self.distanceMeters = summary.distanceMeters
        self.coordinateCount = summary.coordinateCount
        self.elevationGainMeters = summary.elevationGainMeters
        self.elevationLossMeters = summary.elevationLossMeters

        self.minLatitude = summary.bounds.minLatitude
        self.maxLatitude = summary.bounds.maxLatitude
        self.minLongitude = summary.bounds.minLongitude
        self.maxLongitude = summary.bounds.maxLongitude

        self.startLatitude = summary.start?.latitude
        self.startLongitude = summary.start?.longitude

        // The stored blobs directly, not the computed accessors above: those are
        // unavailable until every stored property is initialised. A new row has no earlier
        // value to keep, so a failed encode (logged) stores nil; `GPXRouteImporter` drops the
        // non-finite numbers that would cause one (#191).
        self.terrainData = summary.terrain.flatMap { Self.column("terrainData", of: summary.id).encode($0) }
        self.surfaceData = nil
        self.terrainNarrative = nil

        self.polylineData = Self.column("polylineData", of: summary.id).encode(imported.coordinates)
        self.cuePointsData = Self.column("cuePointsData", of: summary.id).encode(imported.cuePoints)

        // Rendered after the save, from the network (`RouteMapThumbnail`).
        self.mapThumbnailLight = nil
        self.mapThumbnailDark = nil
    }
}

extension Route {
    /// This route without its geometry — everything S19's list, its filter sheet and
    /// S05.1's row need, and nothing that costs a blob decode.
    var summary: RouteSummary {
        RouteSummary(
            id: id,
            name: name,
            terrainDescription: terrainDescription,
            importedAt: importedAt,
            distanceMeters: distanceMeters,
            coordinateCount: coordinateCount,
            elevationGainMeters: elevationGainMeters,
            elevationLossMeters: elevationLossMeters,
            bounds: RouteBounds(
                minLatitude: minLatitude,
                maxLatitude: maxLatitude,
                minLongitude: minLongitude,
                maxLongitude: maxLongitude
            ),
            terrain: terrain,
            surface: surface,
            narrative: terrainNarrative,
            stravaRouteID: stravaRouteID,
            stravaFetchedAt: stravaSegmentsFetchedAt,
            start: startLatitude.flatMap { latitude in
                startLongitude.map { Coordinate(latitude: latitude, longitude: $0) }
            }
        )
    }

    /// The whole route, geometry included — S20 and ride start.
    var detail: RouteDetail {
        RouteDetail(summary: summary, coordinates: coordinates, cuePoints: cuePoints)
    }

    /// What a `Ride` denormalizes at start.
    var reference: RouteReference {
        RouteReference(id: id, name: name)
    }
}

// MARK: - Boundary types
//
// `@Model` classes aren't `Sendable` (see `VehiclePassEvent.swift:39-41`), so these are
// what actually cross `PersistenceClient`'s `@Sendable` closures.

/// A route without its polyline. The split exists because the list, the filters and the
/// active-route row are read far more often than a route is opened, and decoding a
/// polyline for each of them would be the expensive half of every one of those reads.
struct RouteSummary: Sendable, Equatable, Identifiable {
    var id: UUID
    var name: String
    var terrainDescription: String?
    var importedAt: Date
    var distanceMeters: Double
    var coordinateCount: Int
    var elevationGainMeters: Double?
    var elevationLossMeters: Double?
    var bounds: RouteBounds
    /// Nil for a route with no `<ele>` (#252).
    var terrain: RouteTerrainAnalysis?
    /// Nil until OpenStreetMap has been asked successfully (#252).
    var surface: RouteSurfaceBreakdown?
    /// Nil until the on-device model has written it (#203).
    var narrative: String? = nil
    /// Set for a cached Strava route (#634): not the rider's, so it gets no surface lookup, no
    /// narrative, no weather and no Spotlight entry (PRD §8.12).
    var stravaRouteID: String? = nil
    /// A cached Strava route's fetch time, which decides when it's fetched again.
    var stravaFetchedAt: Date? = nil
    /// The route's first point (#706), which S19 and S05.2 order by. Nil for an empty route, and
    /// for one imported before #706 until `backfillRouteStarts` has run — which gives a polyline
    /// that no longer decodes its box's centre instead.
    var start: Coordinate? = nil

    var isStravaRoute: Bool { stravaRouteID != nil }
}

extension RouteSummary {
    /// Everything a parsed file implies about itself, derived once. `Route.init` stores
    /// the result; `PersistenceClient.mock` returns it directly, so a feature test sees
    /// the same arithmetic the live path would have written.
    init(imported: ImportedRoute, id: UUID = UUID(), importedAt: Date = .now) {
        let elevation = RouteGeometry.elevationGainLoss(imported.coordinates)
        self.init(
            id: id,
            name: imported.name ?? Route.defaultName,
            terrainDescription: imported.terrainDescription,
            importedAt: importedAt,
            distanceMeters: RouteGeometry.distanceMeters(imported.coordinates),
            coordinateCount: imported.coordinates.count,
            elevationGainMeters: elevation?.gain,
            elevationLossMeters: elevation?.loss,
            bounds: RouteGeometry.boundingBox(imported.coordinates),
            terrain: RouteTerrain.analyze(imported.coordinates),
            // The one thing import does not derive: it needs the network (`RoutesFeature`).
            surface: nil,
            start: imported.coordinates.first.map { Coordinate(latitude: $0.latitude, longitude: $0.longitude) }
        )
    }

    /// A fetched Strava route as `RoutePersistenceActor.saveStravaRoute` stores it: its derived
    /// id, and `fetchedAt` as both its import and fetch time (#634).
    static func cachedStrava(_ imported: ImportedRoute, stravaRouteID: String, fetchedAt: Date) -> RouteSummary {
        var summary = RouteSummary(imported: imported, id: StravaConfig.routeUUID(stravaRouteID), importedAt: fetchedAt)
        summary.stravaRouteID = stravaRouteID
        summary.stravaFetchedAt = fetchedAt
        return summary
    }

    /// What a `Ride` denormalizes at start, for a caller holding only the summary — S20's "Use
    /// This Route" (#195). Mirrors `Route.reference`.
    var reference: RouteReference {
        RouteReference(id: id, name: name)
    }

    /// The inert value `PersistenceClient.testValue` hands back, matching how its
    /// `fetchRide` returns a blank `RideExportMetadata`: a test that has not overridden
    /// the dependency should get something obviously empty and deterministic, never a
    /// fresh `UUID()` that makes an assertion unwritable.
    static let empty = RouteSummary(
        id: UUID(uuidString: "00000000-0000-0000-0000-000000000000")!,
        name: "",
        terrainDescription: nil,
        importedAt: Date(timeIntervalSince1970: 0),
        distanceMeters: 0,
        coordinateCount: 0,
        elevationGainMeters: nil,
        elevationLossMeters: nil,
        bounds: RouteBounds(minLatitude: 0, maxLatitude: 0, minLongitude: 0, maxLongitude: 0),
        terrain: nil,
        surface: nil
    )
}

/// A route with its polyline and the file's turn cues. #192 derives maneuvers from these
/// two at route *load*; they are never persisted, so a later fix to the derivation can't
/// leave old routes on stale output.
struct RouteDetail: Sendable, Equatable {
    var summary: RouteSummary
    var coordinates: [RouteCoordinate]
    var cuePoints: [RouteCuePoint]
}

/// The (id, name) pair a `Ride` denormalizes when it starts. One value rather than two
/// parameters, so a ride can't be written with an id and a mismatched name.
struct RouteReference: Codable, Sendable, Equatable {
    var id: UUID
    var name: String
}
