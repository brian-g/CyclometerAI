import Foundation

/// Whether a parsed file is a route already in the library (#721), so an import asks before
/// adding a second copy. A GPX file carries no identity to key on, so a duplicate is judged
/// from what the library stores without decoding a polyline: the same name, and a point count
/// equal or within 2% of the stored route's, which tolerates a re-export that dropped or added
/// a few points.
enum RouteDuplicate {
    /// How far apart two point counts may be, as a fraction of the stored route's.
    static let pointCountTolerance = 0.02

    /// The library route `imported` duplicates, or nil. `library` is `fetchRoutes()`, newest
    /// first, so of two matches (copies imported before #721) the newer one is returned. A cached
    /// Strava route is never one: it isn't the rider's (PRD §8.12).
    static func match(for imported: ImportedRoute, in library: [RouteSummary]) -> RouteSummary? {
        let name = normalized(imported.name ?? Route.defaultName)
        let count = imported.coordinates.count
        return library.first { route in
            !route.isStravaRoute && normalized(route.name) == name && isNear(count, route.coordinateCount)
        }
    }

    private static func isNear(_ count: Int, _ stored: Int) -> Bool {
        let difference = Double(abs(count - stored))
        return difference <= pointCountTolerance * Double(stored)
    }

    /// Names can't be edited in the app, so the only difference to absorb is how a file spells one.
    private static func normalized(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
