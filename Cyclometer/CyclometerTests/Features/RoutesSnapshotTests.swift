import XCTest
import SnapshotTesting
import SwiftUI
import ComposableArchitecture
@testable import Cyclometer

/// S19 — Routes, at the width `Design.sketch` draws the frame at.
///
/// The list and the empty state only. The map view is deliberately absent: a live `MapKit`
/// `Map` renders its tiles asynchronously and the first render per process differs from
/// later ones, so a reference recorded from it is not reproducible. Its behaviour is pinned
/// by `RoutesMapCameraTests` and `RoutesFeatureTests` instead.
///
/// Skipped in CI along with the other snapshot suites — the references were recorded
/// against a local simulator (see `.github/workflows/tests.yml`).
@MainActor
final class RoutesSnapshotTests: XCTestCase {

    /// The iPhone 17 Pro — 402x874pt, with the Dynamic Island's 62pt top inset and the home
    /// indicator's 34pt. A device config rather than a bare `.fixed` canvas: a
    /// `NavigationStack` takes its large title's leading margin from the window's layout
    /// margins, and with no window the title renders flush to x=0.
    private let device = ViewImageConfig(
        safeArea: UIEdgeInsets(top: 62, left: 0, bottom: 34, right: 0),
        size: CGSize(width: 402, height: 874),
        traits: UITraitCollection { traits in
            traits.horizontalSizeClass = .compact
            traits.verticalSizeClass = .regular
            traits.displayScale = 3
        }
    )

    // MARK: Harness

    /// Imperial and a denied location: the units the row formats with have to be pinned to
    /// something, and denying location keeps the reference free of a simulator fix that
    /// would differ between machines.
    private func screen(
        routes: [RouteSummary],
        filter: RouteFilter = RouteFilter(),
        mapFilterBounds: RouteBounds? = nil,
        mapFilteredRouteIDs: Set<UUID>? = nil,
        thumbnails: [UUID: MapThumbnail] = [:],
        newRouteIDs: Set<UUID> = [],
        storeStatus: PersistentStoreStatus = .available,
        stravaScopes: Set<String>? = nil,
        source: RouteSource = .local,
        strava: (inout StravaRoutesFeature.State) -> Void = { _ in }
    ) -> some View {
        let storage = FileStorage.inMemory
        let store = withDependencies {
            $0.defaultFileStorage = storage
        } operation: {
            @Shared(.appPreferences) var preferences
            $preferences.withLock {
                $0.preferredUnit = .imperial
                // Connected Strava brings S19's tabs (#634).
                $0.connectedServices = stravaScopes.map {
                    [ConnectedService(serviceType: .strava, keychainIdentifier: "strava", athleteID: "1",
                                      grantedScopes: $0, connectedAt: Date(timeIntervalSince1970: 1_800_000_000))]
                } ?? []
            }
            @Shared(.persistentStoreStatus) var status
            $status.withLock { $0 = storeStatus }
            // Seeded into state rather than left to `.task`: a snapshot captures one layout
            // pass and never awaits an effect, so a fetched list would photograph as empty.
            var state = RoutesFeature.State()
            state.routes = routes
            state.filter = filter
            state.mapFilterBounds = mapFilterBounds
            state.mapFilteredRouteIDs = mapFilteredRouteIDs
            // Seeded for the same reason as the routes: a row's image is read by an effect.
            state.thumbnails = thumbnails
            state.newRouteIDs = newRouteIDs
            // The screen after its first read, which is the state worth pinning — an
            // unseeded `hasLoaded` would photograph the pre-read blank instead.
            state.hasLoaded = true
            state.source = source
            // Read already, so the tab's `.task` doesn't start a read the snapshot can't await; the
            // cached rows it re-reads are the seeded ones, so whenever it lands nothing changes.
            let now = Date(timeIntervalSince1970: 1_800_000_000)
            state.strava.listFetchedAt = now
            strava(&state.strava)
            let stravaRoutes = Array(state.strava.cached.values)
            return Store(initialState: state) {
                RoutesFeature()
            } withDependencies: {
                $0.date = .constant(now)
                $0.persistenceClient = .mock(routes: routes, stravaRoutes: stravaRoutes)
                $0.locationClient = .testValue
                $0.permissionsClient = .mock(initial: [.locationWhenInUse: .denied])
                $0.defaultFileStorage = storage
            }
        }
        // The app's own stack rather than a bare `NavigationStack`: a `NavigationLink(state:)` row
        // outside a store-powered stack reports an issue, which XCTest records as a failure (#195).
        return RoutesNavigationStack(store: store)
            // Explicit rather than ambient: a reference recorded against whatever the host
            // bundle resolved would silently encode that instead of the token.
            .tint(Color.cyPrimary)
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
        assertSnapshot(
            of: UIHostingController(rootView: view.preferredColorScheme(.light)),
            as: .image(on: device, traits: .snapshot()),
            named: "\(name)-light", file: file, testName: testName, line: line
        )
        assertSnapshot(
            of: UIHostingController(rootView: view.preferredColorScheme(.dark)),
            as: .image(on: device, traits: .snapshot(.dark)),
            named: "\(name)-dark", file: file, testName: testName, line: line
        )
    }

    // MARK: Tests

    /// Four saved routes, the last of which carries no `<desc>` — its row has to read as
    /// distance alone rather than leaving a dangling separator.
    func testPopulatedList() {
        assertBothSchemes(screen(routes: RouteSummary.previewRoutes), named: "populated")
    }

    /// Map thumbnails on the first two rows and the placeholder on the rest (#273), so both
    /// states of the 56pt frame are pinned side by side. Flat stand-ins in two greys, one per
    /// appearance, rather than MapKit tiles, which can't be pixel-tested.
    func testRoutesWithMapThumbnails() {
        let routes = RouteSummary.previewRoutes
        let images = MapThumbnailImages(light: Self.flatImage(.systemGray4), dark: Self.flatImage(.systemGray))
        assertBothSchemes(
            screen(routes: routes, thumbnails: [routes[0].id: .loaded(images), routes[1].id: .loaded(images)]),
            named: "thumbnails"
        )
    }

    /// Two routes just imported (#706): the New badge over a map thumbnail and over the placeholder.
    func testNewRouteBadges() {
        let routes = RouteSummary.previewRoutes
        let images = MapThumbnailImages(light: Self.flatImage(.systemGray4), dark: Self.flatImage(.systemGray))
        assertBothSchemes(
            screen(routes: routes, thumbnails: [routes[0].id: .loaded(images)],
                   newRouteIDs: [routes[0].id, routes[1].id]),
            named: "new"
        )
    }

    private static func flatImage(_ color: UIColor) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = RideMapThumbnail.scale
        return UIGraphicsImageRenderer(size: RideMapThumbnail.pointSize, format: format).image { context in
            // Resolved here, not by `setFill()` against the simulator's current appearance (#648).
            // Light for both, as the reference was recorded.
            color.resolvedColor(with: .snapshot()).setFill()
            context.fill(CGRect(origin: .zero, size: RideMapThumbnail.pointSize))
        }
    }

    /// Nothing imported yet. The `ContentUnavailableView` and its import action are the
    /// whole screen (UX.md §S19).
    func testEmptyState() {
        assertBothSchemes(screen(routes: []), named: "empty")
    }

    /// The history store, which routes live in, failed to open (#206): S14's unavailable state.
    func testRouteLibraryUnavailable() {
        let failure = StoreFailure(storeURL: URL(filePath: "/tmp/default.store"), reason: "corrupt")
        assertBothSchemes(screen(routes: [], storeStatus: PersistentStoreStatus(history: failure)),
                          named: "history-unavailable")
    }

    // MARK: Filters (#194)
    //
    // The toolbar is not covered by any of these: a `UIHostingController` renders the
    // navigation bar's items as nothing at all here — the existing references above show a
    // title and a list with no Import or Map/List button either — so the filter button and its
    // badge are pinned by `RoutesFeatureTests` and by the running app, not by pixels.

    /// Filtered by the map and by distance at once. The status bar has to say plainly that the
    /// list is short, and the chip has to offer the way out — without them "my route vanished"
    /// and "this is a bug" are the same experience.
    func testFilteredListShowsStatusBarAndChip() {
        let routes = RouteSummary.previewRoutes
        assertBothSchemes(
            screen(
                routes: routes,
                filter: RouteFilter(distanceMeters: 20_000...40_000, maxElevationGainMeters: nil),
                mapFilterBounds: RouteBounds(minLatitude: 37.30, maxLatitude: 37.40,
                                             minLongitude: -122.06, maxLongitude: -121.97),
                mapFilteredRouteIDs: Set(routes.prefix(2).map(\.id))
            ),
            named: "filtered"
        )
    }

    /// Filters that exclude everything. Kept distinct from the "No Routes" state above: a
    /// rider who filtered too hard must not be told their library is empty.
    ///
    /// The emptiness has to come from a filter the reducer could actually produce. An earlier
    /// version of this pinned `mapFilteredRouteIDs: []` alongside `mapFilterBounds: nil`, which
    /// `refreshMapFilter` never emits — and leaned on `maxElevationGainMeters: 0`, which cannot
    /// empty this list at all, because "Coffee Spin" carries no elevation and `RouteFilter`
    /// always keeps those. The reference would have stayed green through a regression in either
    /// rule. 30–32 km falls between every preview route's distance and is inside the derived
    /// domain, so it is reachable from the sliders.
    func testNoMatchingRoutes() {
        assertBothSchemes(
            screen(
                routes: RouteSummary.previewRoutes,
                filter: RouteFilter(distanceMeters: 30_000...32_000, maxElevationGainMeters: nil)
            ),
            named: "no-matches"
        )
    }

    /// The sheet's own body. Snapshotted without its `NavigationStack` wrapper, because a
    /// sheet carrying `.topBarLeading`/`.topBarTrailing` items renders blank inside a
    /// `UIHostingController` (`StartSheetSnapshotTests.swift:6-13`).
    func testFilterSheet() {
        let storage = FileStorage.inMemory
        let store = withDependencies {
            $0.defaultFileStorage = storage
        } operation: {
            @Shared(.appPreferences) var preferences
            $preferences.withLock { $0.preferredUnit = .imperial }
            var state = RoutesFeature.State()
            state.routes = RouteSummary.previewRoutes
            state.hasLoaded = true
            state.filter = RouteFilter(distanceMeters: 20_000...40_000, maxElevationGainMeters: 500)
            return Store(initialState: state) { RoutesFeature() } withDependencies: {
                $0.persistenceClient = .mock(routes: RouteSummary.previewRoutes)
                $0.locationClient = .testValue
                $0.permissionsClient = .mock(initial: [.locationWhenInUse: .denied])
                $0.defaultFileStorage = storage
            }
        }
        assertBothSchemes(
            RouteFilterSheetBody(filter: store.filter, domain: store.filterDomain, unitSystem: store.unitSystem,
                                 isFiltered: store.isFiltered, onDistanceChanged: { _ in }, onGainChanged: { _ in },
                                 onClearAll: {})
                .tint(Color.cyPrimary),
            named: "sheet"
        )
    }

    // MARK: Strava tab (#634)

    private static let allScopes = Set(StravaConfig.requestedScopes)

    private static let stravaRows = [
        StravaRouteSummary(routeID: "1", name: "Berkeley Hills Loop", distanceMeters: 48_211, elevationGainMeters: 812,
                           type: 1, isPrivate: false, isStarred: true),
        StravaRouteSummary(routeID: "2", name: "Bay Trail Out and Back", distanceMeters: 31_400, elevationGainMeters: 42,
                           type: 1, isPrivate: true, isStarred: false),
        StravaRouteSummary(routeID: "3", name: "Mount Diablo Summit", distanceMeters: 64_900, elevationGainMeters: 1_420,
                           type: 1, isPrivate: false, isStarred: false),
    ]

    /// The Local tab with Strava connected: the segmented control under the title (Design.sketch
    /// S19), the list unchanged below it.
    func testPopulatedListWithStravaTabs() {
        assertBothSchemes(screen(routes: RouteSummary.previewRoutes, stravaScopes: Self.allScopes), named: "local-tabs")
    }

    /// The rider's Strava routes: a row per route, thumbnail, name, gain and distance, the chevron
    /// of a row that opens S20, and Powered by Strava under the list.
    func testStravaTab() {
        let images = MapThumbnailImages(light: Self.flatImage(.systemGray4), dark: Self.flatImage(.systemGray))
        assertBothSchemes(
            screen(routes: RouteSummary.previewRoutes, stravaScopes: Self.allScopes, source: .strava) {
                $0.rows = Self.stravaRows
                $0.reachedEnd = true
                $0.thumbnails = ["1": .loaded(images), "2": .missing]
            },
            named: "strava"
        )
    }

    /// Filtered to a gain of at most 1,000 m: the Local tab's chips over the list, the button
    /// filled.
    func testStravaTabFiltered() {
        assertBothSchemes(
            screen(routes: RouteSummary.previewRoutes, stravaScopes: Self.allScopes, source: .strava) {
                $0.rows = Self.stravaRows
                $0.reachedEnd = true
                $0.thumbnails = ["1": .missing, "2": .missing, "3": .missing]
                $0.filter = RouteFilter(maxElevationGainMeters: 1_000)
            },
            named: "strava-filtered"
        )
    }

    /// Filtered to nothing, with the whole list read.
    func testStravaTabNoMatches() {
        assertBothSchemes(
            screen(routes: RouteSummary.previewRoutes, stravaScopes: Self.allScopes, source: .strava) {
                $0.rows = Self.stravaRows
                $0.reachedEnd = true
                $0.filter = RouteFilter(distanceMeters: 50_000...60_000)
            },
            named: "strava-no-matches"
        )
    }

    /// Without `read_all`, a footer says private routes aren't listed.
    func testStravaTabWithoutPrivateRoutes() {
        assertBothSchemes(
            screen(routes: [], stravaScopes: ["read", "activity:write"], source: .strava) {
                $0.rows = Array(Self.stravaRows.prefix(1))
                $0.reachedEnd = true
            },
            named: "strava-no-read-all"
        )
    }

    /// No ride routes on Strava.
    func testStravaTabEmpty() {
        assertBothSchemes(
            screen(routes: [], stravaScopes: Self.allScopes, source: .strava) { $0.reachedEnd = true },
            named: "strava-empty"
        )
    }

    /// Strava unreachable: the routes opened in the last seven days, which open offline, under
    /// a footer saying why the rest are missing.
    func testStravaTabOffline() {
        var cached = RouteSummary.previewRoutes[0]
        cached.stravaRouteID = "1"
        cached.stravaFetchedAt = Date(timeIntervalSince1970: 1_800_000_000)
        assertBothSchemes(
            screen(routes: [], stravaScopes: Self.allScopes, source: .strava) {
                $0.load = .failed
                $0.lastReadFailed = true
                $0.cached = ["1": cached]
            },
            named: "strava-offline"
        )
    }
}
