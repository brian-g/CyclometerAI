import Foundation
import Testing
@testable import Cyclometer

/// The pieces S19's Strava tab builds on (#634): the derived route id, the summary polyline and
/// the shared cache ages.
@Suite("Strava route helpers")
struct StravaRouteHelpersTests {
    @Test("A version 5 UUID matches RFC 4122's example (DNS namespace, www.example.com)")
    func uuidV5Vector() throws {
        let dns = try #require(UUID(uuidString: "6ba7b810-9dad-11d1-80b4-00c04fd430c8"))
        #expect(UUID(namespace: dns, name: "www.example.com").uuidString.lowercased() == "2ed6657d-e927-568b-95e1-2665a8aea6a2")
    }

    @Test("A Strava route's id is the same on every fetch, and differs between routes")
    func routeUUIDStable() {
        #expect(StravaConfig.routeUUID("3344024577052366532") == StravaConfig.routeUUID("3344024577052366532"))
        #expect(StravaConfig.routeUUID("3344024577052366532") != StravaConfig.routeUUID("3344024577052366533"))
        // The namespace is fixed forever: a ride that followed this route keeps finding it.
        #expect(StravaConfig.routeUUID("1").uuidString == UUID(namespace: StravaConfig.routeIDNamespace, name: "strava-route:1").uuidString)
    }

    @Test("A Strava route's id reads as one; a library route's random id doesn't (#636)")
    func isRouteUUID() throws {
        #expect(StravaConfig.isRouteUUID(StravaConfig.routeUUID("3344024577052366532")))
        #expect(StravaConfig.isRouteUUID(StravaConfig.routeUUID("1")))
        // Library ids are `uuid()`'s: random (version 4) live, incrementing (version 0) in tests.
        for _ in 0..<100 { #expect(!StravaConfig.isRouteUUID(UUID())) }
        #expect(!StravaConfig.isRouteUUID(try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000001"))))
    }

    @Test("Google's documented polyline decodes")
    func polylineDecodes() {
        let points = EncodedPolyline.decode("_p~iF~ps|U_ulLnnqC_mqNvxq`@")
        #expect(points.map(\.latitude) == [38.5, 40.7, 43.252])
        #expect(points.map(\.longitude) == [-120.2, -120.95, -126.453])
        #expect(points.allSatisfy { $0.elevationMeters == nil })
    }

    @Test("A malformed or empty polyline decodes to nothing")
    func malformedPolyline() {
        #expect(EncodedPolyline.decode("").isEmpty)
        #expect(EncodedPolyline.decode("_p~iF~ps|U_").isEmpty)
    }

    @Test("A day old needs a refetch; seven days old has expired")
    func cacheAges() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let hour: TimeInterval = 3_600
        #expect(!StravaCachePolicy.needsRefresh(fetchedAt: now.addingTimeInterval(-23 * hour), now: now))
        #expect(StravaCachePolicy.needsRefresh(fetchedAt: now.addingTimeInterval(-25 * hour), now: now))
        #expect(!StravaCachePolicy.isExpired(fetchedAt: now.addingTimeInterval(-6 * 24 * hour), now: now))
        #expect(StravaCachePolicy.isExpired(fetchedAt: now.addingTimeInterval(-7 * 24 * hour - 1), now: now))
    }
}
