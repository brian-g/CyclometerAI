import XCTest
import SnapshotTesting
import SwiftUI
// For `navigationDestinationType`: see `screen(_:rides:)`.
@_spi(Internals) import ComposableArchitecture
@testable import Cyclometer

/// S20 — Route Detail (#195, laid out as S15 by #570), from seeded state.
///
/// Renders `RouteDetailList`, not `RouteDetailView`. The list is everything except the loading and
/// the clock, so a capture never starts a read that could land between its light and dark images.
/// It also takes its map header as a parameter: a live `Map` renders its tiles asynchronously and
/// the first render per process differs from later ones (`RoutesSnapshotTests`), so these pass a
/// placeholder, and the chevron and framing arithmetic is pinned by `RouteDirectionMarkersTests`
/// and `RoutesMapCameraTests` instead. The header's scroll arithmetic is `MapHeaderChromeTests`'.
/// The toolbar's "Use Route" would render as nothing here anyway; `AppRouteSelectionTests` covers
/// it.
///
/// Skipped in CI along with the other snapshot suites — the references were recorded against a
/// local simulator (see `.github/workflows/tests.yml`).
@MainActor
final class RouteDetailSnapshotTests: XCTestCase {

    /// The iPhone 17 Pro's width, insets and scale, drawn taller than the device so the whole
    /// screen — Previous Rides included — is in one reference rather than cut off at the fold. The
    /// header is sized from `screenHeight`, a phone's, not from this canvas.
    private let device = ViewImageConfig(
        safeArea: UIEdgeInsets(top: 62, left: 0, bottom: 34, right: 0),
        size: CGSize(width: 402, height: 1_900),
        traits: UITraitCollection { traits in
            traits.horizontalSizeClass = .compact
            traits.verticalSizeClass = .regular
            traits.displayScale = 3
        }
    )

    // MARK: Harness

    /// Imperial units, and the state `.task` would have produced seeded directly — a snapshot
    /// captures one layout pass and never awaits an effect. The weather (#204) is the fixture
    /// forecast, read at the fixture's own clock, unless a test seeds another state.
    private func screen(_ route: RouteSummary, rides: [RouteRideSummary],
                        weather: RouteWeather = .loaded(.fixture),
                        windExposure: RideWindExposure? = nil) -> some View {
        let storage = FileStorage.inMemory
        let store = withDependencies {
            $0.defaultFileStorage = storage
        } operation: {
            @Shared(.appPreferences) var preferences
            $preferences.withLock { $0.preferredUnit = .imperial }
            let coordinates = RouteDetail.previewRouteDetails[route.id]?.coordinates ?? []
            var state = RouteDetailFeature.State(summary: route)
            state.coordinates = coordinates
            state.elevationProfileMeters = RouteGeometry.elevationProfile(
                coordinates, sampleCount: RouteDetailFeature.elevationProfileSampleCount
            )
            state.previousRides = rides
            state.weather = weather
            state.windExposure = windExposure
            return Store(initialState: state) {
                RouteDetailFeature()
            } withDependencies: {
                $0.defaultFileStorage = storage
            }
        }
        // No `NavigationStack`, so no title. An inline navigation title renders white in an offscreen
        // `UIHostingController` capture on iOS 26 — a bare `List` with an inline title does it too,
        // while a large title offscreen and an inline title drawn in the key window both render in
        // the label colour — so a reference could only ever pin that artefact, never the screen.
        //
        // A stack all the same, with its bar hidden (#426): outside any stack a `NavigationLink`
        // draws dimmed, as if disabled, which the app never shows. A plain stack does not tell
        // TCA's links where they push, so the type a store-powered one would set is set here;
        // without it every Previous Rides row reports "not presentable" and fails the test.
        return NavigationStack {
            // iPhone 17 Pro's screen and status bar (`device`'s top inset), as S15's suite draws it.
            // The placeholder runs under the header's safe-area padding, as the `Map` does.
            RouteDetailList(store: store, now: WeatherReading.fixtureNow, screenHeight: 874, toolbarBottom: 62) {
                Color.cyBgTertiary.ignoresSafeArea()
            }
                .toolbar(.hidden, for: .navigationBar)
        }
            .environment(\.navigationDestinationType, RideRoutePath.State.self)
            // Explicit rather than ambient: a reference recorded against whatever the host bundle
            // resolved would silently encode that instead of the token.
            .tint(Color.cyPrimary)
            // The first reference in this repo to render a date. Pinned, or a machine in another
            // locale or time zone records a different image.
            .environment(\.locale, Locale(identifier: "en_US"))
            .environment(\.timeZone, TimeZone(identifier: "UTC")!)
    }

    /// `testName` defaults to the *caller's* `#function` — Swift evaluates a magic literal
    /// default at the call site — so references are filed under the test that asked for them
    /// rather than under this helper.
    private func assertBothSchemes(
        _ view: some View,
        named name: String,
        file: StaticString = #filePath,
        testName: String = #function,
        line: UInt = #line
    ) {
        // Light pinned as a trait, as dark is, rather than left to whatever the host resolves.
        assertSnapshot(
            of: UIHostingController(rootView: view.preferredColorScheme(.light)),
            as: .image(on: device, traits: .snapshot(.light)),
            named: "\(name)-light", file: file, testName: testName, line: line
        )
        assertSnapshot(
            of: UIHostingController(rootView: view.preferredColorScheme(.dark)),
            as: .image(on: device, traits: .snapshot(.dark)),
            named: "\(name)-dark", file: file, testName: testName, line: line
        )
    }

    // MARK: Tests

    /// "Summit Climb": elevation on every point, and three previous rides, one of them over an hour.
    /// The rides carry conditions (#204): a range, one reading, and none for the oldest.
    func testWithElevationAndPreviousRides() {
        assertBothSchemes(screen(RouteSummary.previewRoutes[1], rides: RouteRideSummary.previewRides),
                          named: "elevation-rides")
    }

    /// A cached Strava route (#634): View on Strava under the distance, no Weather section (OQ-S4),
    /// Powered by Strava at the end.
    func testRouteDetailStravaRoute() {
        var route = RouteSummary.previewRoutes[1]
        route.stravaRouteID = "3344556677"
        route.stravaFetchedAt = WeatherReading.fixtureNow
        assertBothSchemes(screen(route, rides: RouteRideSummary.previewRides), named: "strava-route")
    }

    func testWithElevationNeverRidden() {
        assertBothSchemes(screen(RouteSummary.previewRoutes[1], rides: []), named: "elevation-no-rides")
    }

    /// "Summit Climb" once the on-device model has written its paragraph (#203), under the
    /// summary line. Without one, the section is `testWithElevationNeverRidden`'s, unchanged.
    func testWithElevationAndNarrative() {
        var route = RouteSummary.previewRoutes[1]
        route.narrative = RouteSummary.previewNarrative
        assertBothSchemes(screen(route, rides: []), named: "elevation-narrative")
    }

    // MARK: Weather (#204)

    /// The ranges over the hours a ride would see, and the wind along the route once it has landed
    /// (#570).
    func testRouteDetailWeatherWind() {
        assertBothSchemes(screen(RouteSummary.previewRoutes[3], rides: [],
                                 windExposure: .shares(headwind: 45, crosswind: 30, tailwind: 25)),
                          named: "weather-wind")
    }

    func testRouteDetailWeatherCalm() {
        assertBothSchemes(screen(RouteSummary.previewRoutes[3], rides: [], windExposure: .calm),
                          named: "weather-calm")
    }

    /// While Free (#792).
    func testRouteDetailWeatherLocked() {
        assertBothSchemes(screen(RouteSummary.previewRoutes[3], rides: [], weather: .locked), named: "weather-locked")
    }

    func testRouteDetailWeatherLoading() {
        assertBothSchemes(screen(RouteSummary.previewRoutes[3], rides: [], weather: .loading), named: "weather-loading")
    }

    func testRouteDetailWeatherOffline() {
        assertBothSchemes(screen(RouteSummary.previewRoutes[3], rides: [], weather: .unavailable(.offline)),
                          named: "weather-offline")
    }

    func testRouteDetailWeatherUnavailable() {
        assertBothSchemes(screen(RouteSummary.previewRoutes[3], rides: [], weather: .unavailable(.failed)),
                          named: "weather-unavailable")
    }

    /// "Coffee Spin": a GPX with no `<ele>`, so the whole elevation section is absent.
    func testWithoutElevationWithPreviousRides() {
        assertBothSchemes(screen(RouteSummary.previewRoutes[3], rides: RouteRideSummary.previewRides),
                          named: "no-elevation-rides")
    }

    func testWithoutElevationNeverRidden() {
        assertBothSchemes(screen(RouteSummary.previewRoutes[3], rides: []), named: "no-elevation-no-rides")
    }

    /// "Coffee Spin" once OpenStreetMap has answered (#252): no terrain to show, so the Summary
    /// section is the surface alone, with its attribution.
    func testWithoutElevationWithSurface() {
        var route = RouteSummary.previewRoutes[3]
        route.surface = RouteSurfaceBreakdown(pavedMeters: 16_900, gravelMeters: 2_600, unknownMeters: 780)
        assertBothSchemes(screen(route, rides: []), named: "no-elevation-surface")
    }
}
