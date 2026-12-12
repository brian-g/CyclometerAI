import Foundation

/// The order S19's and S05.2's Local lists show the library in (#706): the route that starts
/// nearest the rider first, in a straight line. The two screens read the same library, so they
/// order it with one rule.
enum RouteOrder {

    /// How long an imported route stays first in the list, badged New (#706). Distance alone could
    /// sort a route imported for a trip far away below the fold, where the rider can't see that the
    /// import worked.
    static let newDuration: TimeInterval = 30 * 60

    /// Imported within `newDuration` of `now`. A cached Strava route is never new: it isn't imported.
    static func isNew(_ route: RouteSummary, now: Date) -> Bool {
        !route.isStravaRoute && (0..<newDuration).contains(now.timeIntervalSince(route.importedAt))
    }

    /// The library as S19 and S05.2 list it: routes that are new first, newest first, then the rest
    /// by `nearestStartFirst`.
    static func ordered(_ routes: [RouteSummary], rider: Coordinate?, now: Date) -> [RouteSummary] {
        let new = routes.filter { isNew($0, now: now) }.sorted { $0.importedAt > $1.importedAt }
        return new + nearestStartFirst(routes.filter { !isNew($0, now: now) }, to: rider)
    }

    /// `routes` nearest start first. Without a fix (location denied, or not in yet) it's newest
    /// first, the store's order. Sorted rather than passed through, because S19 hands back a list
    /// it has already ordered by distance when a later visit's fix doesn't come. A route with no
    /// start (one imported before #706, until `backfillRouteStarts` runs) goes after every route
    /// that has one, newest first. Equal distances go to the newer route.
    static func nearestStartFirst(_ routes: [RouteSummary], to rider: Coordinate?) -> [RouteSummary] {
        let distances: [UUID: Double] = rider.map { rider in
            routes.reduce(into: [:]) { distances, route in
                guard let start = route.start else { return }
                distances[route.id] = straightLineMeters(from: rider, to: start)
            }
        } ?? [:]
        return routes.enumerated().sorted { lhs, rhs in
            switch (distances[lhs.element.id], distances[rhs.element.id]) {
            case let (left?, right?) where left != right:
                return left < right
            case (.some, nil):
                return true
            case (nil, .some):
                return false
            default:
                if lhs.element.importedAt != rhs.element.importedAt {
                    return lhs.element.importedAt > rhs.element.importedAt
                }
                return lhs.offset < rhs.offset
            }
        }.map(\.element)
    }

    /// `RouteGeometry.segmentMeters`, the short way round: its tangent plane doesn't wrap
    /// longitude, so a start just across ±180° would otherwise measure most of the way round
    /// the Earth.
    private static func straightLineMeters(from rider: Coordinate, to start: Coordinate) -> Double {
        var longitude = start.longitude
        if longitude - rider.longitude > 180 {
            longitude -= 360
        } else if longitude - rider.longitude < -180 {
            longitude += 360
        }
        return RouteGeometry.segmentMeters(
            from: RouteCoordinate(latitude: rider.latitude, longitude: rider.longitude),
            to: RouteCoordinate(latitude: start.latitude, longitude: longitude)
        )
    }
}
