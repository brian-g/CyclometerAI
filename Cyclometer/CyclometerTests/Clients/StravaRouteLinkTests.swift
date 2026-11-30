import Foundation
import Testing
@testable import Cyclometer

/// What the share extension makes of a shared link or text (#678). The Strava app shares a route
/// as its bare URL (checked on device), the first case here.
@Suite("StravaRouteLink")
struct StravaRouteLinkTests {
    private static let id = "3533271018670171846"

    @Test("A Strava route URL in the forms Strava and a browser give", arguments: [
        "https://www.strava.com/routes/3533271018670171846",
        "https://strava.com/routes/3533271018670171846",
        "http://www.strava.com/routes/3533271018670171846",
        "https://WWW.Strava.com/routes/3533271018670171846",
        "https://www.strava.com/routes/3533271018670171846/",
        "https://www.strava.com/routes/3533271018670171846?share_sig=abc&utm_source=share",
        "https://www.strava.com/routes/3533271018670171846#map",
    ])
    func routeURL(_ string: String) {
        #expect(StravaRouteLink(url: URL(string: string)!) == .route(id: Self.id))
    }

    @Test("Anything that isn't a Strava route", arguments: [
        "https://www.strava.com/activities/1234567890",
        "https://www.strava.com/segments/229781",
        "https://www.strava.com/routes",
        "https://www.strava.com/routes/new",
        "https://www.strava.com/routes/123/export_gpx",
        "https://www.strava.com/athletes/1/routes",
        "https://strava.app.link/AbCdEf123",
        "https://example.com/routes/3533271018670171846",
        "https://strava.com.example.com/routes/3533271018670171846",
        "strava://routes/3533271018670171846",
        "ftp://www.strava.com/routes/3533271018670171846",
    ])
    func unsupportedURL(_ string: String) {
        #expect(StravaRouteLink(url: URL(string: string)!) == .unsupported)
    }

    @Test("A route URL inside text, with or without its scheme", arguments: [
        "https://www.strava.com/routes/3533271018670171846",
        "Check out my route on Strava: https://www.strava.com/routes/3533271018670171846 🚴",
        "Morning loop\nwww.strava.com/routes/3533271018670171846",
        "First https://www.strava.com/activities/1 then https://www.strava.com/routes/3533271018670171846",
    ])
    func routeInText(_ text: String) {
        #expect(StravaRouteLink(text: text) == .route(id: Self.id))
    }

    @Test("Text with no Strava route", arguments: [
        "",
        "Meet at the bridge at 7",
        "routes/3533271018670171846",
        "https://www.strava.com/activities/1234567890",
        "https://strava.app.link/AbCdEf123",
    ])
    func unsupportedText(_ text: String) {
        #expect(StravaRouteLink(text: text) == .unsupported)
    }
}

/// The App Group slot the share extension leaves a route in (#678), on a throwaway suite.
@Suite("SharedRouteInbox")
struct SharedRouteInboxTests {
    @Test("A route put is taken once; a later put replaces an earlier one")
    func putTake() throws {
        let name = "SharedRouteInboxTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let at = Date(timeIntervalSince1970: 1_800_000_000)

        #expect(SharedRouteInbox.take(from: defaults) == nil)
        SharedRouteInbox.put(SharedRoute(stravaRouteID: "1", sharedAt: at), in: defaults)
        SharedRouteInbox.put(SharedRoute(stravaRouteID: "2", sharedAt: at), in: defaults)
        #expect(SharedRouteInbox.take(from: defaults) == SharedRoute(stravaRouteID: "2", sharedAt: at))
        #expect(SharedRouteInbox.take(from: defaults) == nil)
    }
}
