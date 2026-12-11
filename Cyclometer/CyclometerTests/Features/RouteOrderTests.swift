import Foundation
import Testing
@testable import Cyclometer

/// The order S19's and S05.2's Local lists share (#706). The reducers' use of it is
/// `RoutesFeatureTests` and `RoutePickerFeatureTests`.
@Suite("RouteOrder")
struct RouteOrderTests {

    /// Cupertino. A tenth of a degree of latitude is about 11 km, so the fixtures below are
    /// unambiguous at any distance formula.
    private static let rider = Coordinate(latitude: 37.33, longitude: -122.01)

    private static func route(_ name: String, startLatitude: Double?, importedDaysAgo: Double) -> RouteSummary {
        var summary = RouteSummary.empty
        summary.id = UUID()
        summary.name = name
        summary.importedAt = Date(timeIntervalSince1970: 1_800_000_000 - importedDaysAgo * 86_400)
        summary.start = startLatitude.map { Coordinate(latitude: $0, longitude: rider.longitude) }
        return summary
    }

    @Test("the route that starts nearest the rider comes first")
    func nearestFirst() {
        // Newest first, as the store returns them.
        let far = Self.route("Far", startLatitude: 37.63, importedDaysAgo: 0)
        let near = Self.route("Near", startLatitude: 37.34, importedDaysAgo: 1)
        let middle = Self.route("Middle", startLatitude: 37.13, importedDaysAgo: 2)

        let ordered = RouteOrder.nearestStartFirst([far, near, middle], to: Self.rider)

        #expect(ordered.map(\.name) == ["Near", "Middle", "Far"])
    }

    @Test("without a fix, the store's order stands")
    func noFixKeepsTheOrder() {
        let routes = [Self.route("Far", startLatitude: 37.63, importedDaysAgo: 0),
                      Self.route("Near", startLatitude: 37.34, importedDaysAgo: 1)]

        #expect(RouteOrder.nearestStartFirst(routes, to: nil) == routes)
    }

    @Test("without a fix, a list already ordered by distance goes back to newest first")
    func noFixRestoresNewestFirst() {
        // What S19 holds when a later visit's fix times out: ordered by the earlier fix.
        let byDistance = [Self.route("Near", startLatitude: 37.34, importedDaysAgo: 1),
                          Self.route("Far", startLatitude: 37.63, importedDaysAgo: 0)]

        #expect(RouteOrder.nearestStartFirst(byDistance, to: nil).map(\.name) == ["Far", "Near"])
    }

    @Test("routes with no start go last, newest first")
    func noStartGoesLast() {
        let olderUnknown = Self.route("Older, no start", startLatitude: nil, importedDaysAgo: 2)
        let far = Self.route("Far", startLatitude: 37.63, importedDaysAgo: 1)
        let newestUnknown = Self.route("Newest, no start", startLatitude: nil, importedDaysAgo: 0)
        let near = Self.route("Near", startLatitude: 37.34, importedDaysAgo: 3)

        let ordered = RouteOrder.nearestStartFirst([olderUnknown, far, newestUnknown, near], to: Self.rider)

        #expect(ordered.map(\.name) == ["Near", "Far", "Newest, no start", "Older, no start"])
    }

    @Test("a start just across ±180° is measured the short way round")
    func antimeridianIsShortWayRound() {
        // Taveuni, Fiji: the 180th meridian runs across the island.
        let rider = Coordinate(latitude: -16.80, longitude: 179.95)
        var across = Self.route("10 km east, across 180°", startLatitude: nil, importedDaysAgo: 0)
        across.start = Coordinate(latitude: -16.80, longitude: -179.95)
        var north = Self.route("33 km north", startLatitude: nil, importedDaysAgo: 1)
        north.start = Coordinate(latitude: -16.50, longitude: 179.95)

        let ordered = RouteOrder.nearestStartFirst([north, across], to: rider)

        #expect(ordered.map(\.name) == ["10 km east, across 180°", "33 km north"])
    }

    @Test("two routes from the same start go newest first")
    func tieGoesToTheNewer() {
        let older = Self.route("Older", startLatitude: 37.40, importedDaysAgo: 5)
        let newer = Self.route("Newer", startLatitude: 37.40, importedDaysAgo: 1)

        #expect(RouteOrder.nearestStartFirst([older, newer], to: Self.rider).map(\.name) == ["Newer", "Older"])
    }
}
