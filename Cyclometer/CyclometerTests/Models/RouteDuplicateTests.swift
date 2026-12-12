import Foundation
import Testing
@testable import Cyclometer

/// What counts as a route already in the library (#721): the same name, and a point count equal
/// or within 2% of the stored route's.
@Suite("RouteDuplicate")
struct RouteDuplicateTests {

    static func file(_ name: String?, points: Int) -> ImportedRoute {
        ImportedRoute(
            name: name,
            terrainDescription: nil,
            coordinates: (0..<points).map { RouteCoordinate(latitude: 36 + Double($0) * 0.001, longitude: -80) },
            cuePoints: []
        )
    }

    static func stored(_ name: String, points: Int, stravaRouteID: String? = nil) -> RouteSummary {
        var route = RouteSummary.empty
        route.id = UUID()
        route.name = name
        route.coordinateCount = points
        route.stravaRouteID = stravaRouteID
        return route
    }

    @Test("the same name and point count is a duplicate")
    func exactMatch() {
        let route = Self.stored("River Loop", points: 500)
        #expect(RouteDuplicate.match(for: Self.file("River Loop", points: 500), in: [route]) == route)
    }

    @Test("case and surrounding whitespace don't tell names apart; other words do")
    func nameMatching() {
        let route = Self.stored("River Loop", points: 500)
        #expect(RouteDuplicate.match(for: Self.file("  river LOOP\n", points: 500), in: [route]) == route)
        #expect(RouteDuplicate.match(for: Self.file("River Loop 2", points: 500), in: [route]) == nil)
    }

    @Test("a point count within 2% of the stored route's matches, either way; beyond it doesn't",
          arguments: [(490, true), (510, true), (489, false), (511, false), (250, false)])
    func pointCountTolerance(_ points: Int, _ matches: Bool) {
        let route = Self.stored("River Loop", points: 500)
        #expect((RouteDuplicate.match(for: Self.file("River Loop", points: points), in: [route]) != nil) == matches)
    }

    @Test("a file that names itself nowhere matches a route stored under the default name")
    func unnamedFile() {
        let route = Self.stored(Route.defaultName, points: 10)
        #expect(RouteDuplicate.match(for: Self.file(nil, points: 10), in: [route]) == route)
    }

    @Test("a cached Strava route is never a duplicate")
    func stravaRouteIgnored() {
        let strava = Self.stored("River Loop", points: 500, stravaRouteID: "123")
        #expect(RouteDuplicate.match(for: Self.file("River Loop", points: 500), in: [strava]) == nil)
    }

    @Test("of two matches, the first in the library's newest-first order is the one")
    func newestMatchWins() {
        let newer = Self.stored("River Loop", points: 500)
        let older = Self.stored("River Loop", points: 500)
        #expect(RouteDuplicate.match(for: Self.file("River Loop", points: 500), in: [newer, older]) == newer)
    }

    @Test("an empty library has no duplicates")
    func emptyLibrary() {
        #expect(RouteDuplicate.match(for: Self.file("River Loop", points: 500), in: []) == nil)
    }
}
