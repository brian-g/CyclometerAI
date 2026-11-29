import Foundation
import os

// Stream live: Console.app / Xcode console, filter subsystem "xyz.acmeapps.ride".
private let logger = Logger.cyclometer(.routes)

/// Why a Strava route couldn't be fetched.
enum StravaRouteFetchError: Error, Equatable {
    /// Strava answered 404: deleted there, or private without `read_all`. The cached copy, if
    /// any, has been deleted (Strava API Policy §6.3).
    case gone
    /// Anything else: offline, a 429, a 5xx, no connected account, a GPX that didn't parse. A
    /// cached copy stays and can still be shown.
    case failed
}

/// Fetches one Strava route into the cache (PRD §8.12, DataModel.md §3.8.1): `export_gpx`, the
/// GPX importer's parsing and terrain analysis, then a `Route` row under the route's derived id.
/// No surface lookup and no narrative: Strava data is never sent to anyone but Strava, nor given
/// to a model. Shared by S19's Strava tab (opening a row) and S20 (refetching a day-old route).
enum StravaRouteCache {
    /// - Parameters:
    ///   - name: Strava's own name for the route, from the list, which wins over the GPX's.
    ///   - fallbackName: Used when neither has one — the cached copy's name, on a refetch.
    static func fetch(
        stravaRouteID: String,
        name: String?,
        fallbackName: String? = nil,
        strava: StravaClient,
        persistence: PersistenceClient,
        now: Date
    ) async throws(StravaRouteFetchError) -> RouteSummary {
        do {
            let data = try await strava.routeGPX(stravaRouteID)
            var imported = try GPXRouteImporter.route(from: data)
            imported.name = name ?? imported.name ?? fallbackName
            return try await persistence.saveStravaRoute(imported, stravaRouteID, now)
        } catch StravaError.http(status: 404) {
            logger.notice("Strava route \(stravaRouteID, privacy: .public) is gone; deleting its cached copy")
            try? await persistence.deleteStravaRoute(stravaRouteID)
            throw .gone
        } catch {
            logger.error("Strava route \(stravaRouteID, privacy: .public) fetch failed: \(String(describing: error), privacy: .public)")
            throw .failed
        }
    }
}
