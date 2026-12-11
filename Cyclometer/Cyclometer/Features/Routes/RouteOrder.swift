import Foundation

/// The order S19's and S05.2's Local lists show the library in (#706): the route that starts
/// nearest the rider first, in a straight line. The two screens read the same library, so they
/// order it with one rule.
enum RouteOrder {

    /// `routes` nearest start first. Without a fix (location denied, or not in yet) the input
    /// comes back unchanged: the store's order, newest first. A route with no start (one imported
    /// before #706, until `backfillRouteStarts` runs) goes after every route that has one, in the
    /// order it came in. Equal distances go to the newer route.
    static func nearestStartFirst(_ routes: [RouteSummary], to rider: Coordinate?) -> [RouteSummary] {
        guard let rider else { return routes }
        let origin = RouteCoordinate(latitude: rider.latitude, longitude: rider.longitude)
        let distances: [UUID: Double] = routes.reduce(into: [:]) { distances, route in
            guard let start = route.start else { return }
            distances[route.id] = RouteGeometry.segmentMeters(
                from: origin,
                to: RouteCoordinate(latitude: start.latitude, longitude: start.longitude)
            )
        }
        return routes.enumerated().sorted { lhs, rhs in
            switch (distances[lhs.element.id], distances[rhs.element.id]) {
            case let (left?, right?):
                if left != right { return left < right }
                if lhs.element.importedAt != rhs.element.importedAt {
                    return lhs.element.importedAt > rhs.element.importedAt
                }
                return lhs.offset < rhs.offset
            case (.some, nil):
                return true
            case (nil, .some):
                return false
            case (nil, nil):
                return lhs.offset < rhs.offset
            }
        }.map(\.element)
    }
}
