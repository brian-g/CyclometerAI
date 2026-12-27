import Testing
import Foundation
import ComposableArchitecture
import UIKit
@testable import Cyclometer

/// S05.2 — the Route picker's own reducer (#196), and its source tabs (#636). How its answer reaches
/// the sheet and the ride is `StartSheetFeatureTests` and `AppRouteSelectionTests`; the Strava tab's
/// own list is `StravaRoutesFeatureTests`.
@MainActor
@Suite("RoutePickerFeature")
struct RoutePickerFeatureTests {

    private static let routes = RouteSummary.previewRoutes

    /// Same in-memory `@Shared` idiom as `RoutesNavigationTests.makeStore`; the state is built inside
    /// the scope too, so its preferences land in the store's storage.
    private func makeStore(
        selection: RouteReference? = nil,
        library: RoutePickerFeature.Library = .loading,
        persistenceClient: PersistenceClient = .mock(routes: RouteSummary.previewRoutes),
        stravaConnected: Bool = false,
        strava: StravaClient = .mock(),
        locationClient: LocationClient = .testValue,
        locationPermission: PermissionState = .denied,
        initialEntitlement: EntitlementState = .unlocked,
        configure: (inout RoutePickerFeature.State) -> Void = { _ in }
    ) -> TestStoreOf<RoutePickerFeature> {
        let storage = FileStorage.inMemory
        let memory = InMemoryStorage()
        return withDependencies {
            $0.defaultFileStorage = storage
            $0.defaultInMemoryStorage = memory
        } operation: {
            @Shared(.entitlement) var entitlement
            $entitlement.withLock { $0 = initialEntitlement }
            @Shared(.appPreferences) var preferences
            $preferences.withLock { $0.connectedServices = stravaConnected ? [StravaRoutesFeatureTests.account()] : [] }
            var state = RoutePickerFeature.State(selection: selection)
            state.library = library
            configure(&state)
            return TestStore(initialState: state) {
                RoutePickerFeature()
            } withDependencies: {
                $0.persistenceClient = persistenceClient
                $0.defaultFileStorage = storage
                $0.defaultInMemoryStorage = memory
                $0.strava = strava
                $0.locationClient = locationClient
                $0.permissionsClient = .mock(initial: [.locationWhenInUse: locationPermission])
                $0.date = .constant(Self.now)
            }
        }
    }

    private static let now = Date(timeIntervalSince1970: 1_800_000_000)
    private static let hour: TimeInterval = 3_600

    /// A cached Strava route, as the Strava tab reads it from the cache.
    private static func cachedStrava(_ id: String, age: TimeInterval) -> RouteSummary {
        .cachedStrava(try! GPXRouteImporter.route(from: StravaRoutesFeatureTests.gpx), stravaRouteID: id,
                      fetchedAt: now.addingTimeInterval(-age))
    }

    private static var failingClient: PersistenceClient {
        var client = PersistenceClient.mock()
        client.fetchRoutes = { throw PersistenceError.rideNotFound }
        return client
    }

    @Test("Appearing lists every saved route, in the order the store returns them")
    func appearingLoadsTheLibrary() async {
        let store = makeStore()

        await store.send(.task)
        await store.receive(.routesResponse(.success(Self.routes))) {
            $0.library = .loaded(Self.routes)
        }
    }

    // MARK: Nearest start first (#706)

    nonisolated private static let rider = Coordinate(latitude: 37.33, longitude: -122.01)

    /// Newest first, as the store returns them; the older one starts beside the rider.
    nonisolated private static let nearestLast: [RouteSummary] = [("Far", 37.63), ("Near", 37.34)].map { name, latitude in
        var summary = RouteSummary.empty
        summary.id = UUID()
        summary.name = name
        summary.start = Coordinate(latitude: latitude, longitude: rider.longitude)
        return summary
    }

    @Test("With a fix, the library is listed nearest start first, as S19's, the fix landing first")
    func fixOrdersTheLibrary() async {
        var location = LocationClient.testValue
        location.currentCoordinateWithin = { _ in Self.rider }
        let store = makeStore(persistenceClient: .mock(routes: Self.nearestLast),
                              locationClient: location, locationPermission: .granted)

        await store.send(.task)
        await store.receive(.riderCoordinateResponse(Self.rider)) { $0.riderCoordinate = Self.rider }
        await store.receive(.routesResponse(.success(Self.nearestLast))) {
            $0.library = .loaded(Self.nearestLast.reversed())
        }
    }

    @Test("The list waits a second at most for the fix, then shows newest first")
    func waitsASecondForTheFix() async {
        let wait = LockIsolated<Duration?>(nil)
        var location = LocationClient.testValue
        // What the live client answers when no fix comes within the wait.
        location.currentCoordinateWithin = { wait.setValue($0); return nil }
        let store = makeStore(persistenceClient: .mock(routes: Self.nearestLast),
                              locationClient: location, locationPermission: .granted)

        await store.send(.task)
        await store.receive(.routesResponse(.success(Self.nearestLast))) {
            $0.library = .loaded(Self.nearestLast)
        }
        #expect(wait.value == .seconds(1))
    }

    @Test("A fix landing once the rows show never moves them")
    func lateFixDoesNotReorder() async {
        let store = makeStore(library: .loaded(Self.nearestLast))

        await store.send(.riderCoordinateResponse(Self.rider)) {
            $0.riderCoordinate = Self.rider
        }
        #expect(store.state.library == .loaded(Self.nearestLast))
    }

    @Test("With location denied, no fix is asked for and the store's order stands")
    func deniedKeepsStoreOrder() async {
        let asked = LockIsolated(false)
        var location = LocationClient.testValue
        location.currentCoordinateWithin = { _ in asked.setValue(true); return Self.rider }
        let store = makeStore(persistenceClient: .mock(routes: Self.nearestLast),
                              locationClient: location, locationPermission: .denied)

        await store.send(.task)
        await store.receive(.routesResponse(.success(Self.nearestLast))) {
            $0.library = .loaded(Self.nearestLast)
        }
        #expect(asked.value == false)
    }

    @Test("A route imported in the last half hour is listed first and badged, as on S19")
    func newRouteGoesFirst() async {
        var imported = RouteSummary.empty
        imported.id = UUID()
        imported.name = "Just Imported"
        imported.importedAt = Self.now.addingTimeInterval(-60)
        imported.start = Coordinate(latitude: 40, longitude: -100)
        let store = makeStore { $0.riderCoordinate = Self.rider }

        await store.send(.routesResponse(.success(Self.nearestLast + [imported]))) {
            $0.library = .loaded([imported] + Self.nearestLast.reversed())
            $0.newRouteIDs = [imported.id]
        }
    }

    @Test("The picker leaves the start backfill to S19: its re-read would reorder rows on screen")
    func noStartBackfill() async {
        let backfilled = LockIsolated(false)
        var client = PersistenceClient.mock(routes: Self.nearestLast)
        client.backfillRouteStarts = { backfilled.setValue(true); return 1 }
        let store = makeStore(persistenceClient: client)

        await store.send(.task)
        await store.receive(.routesResponse(.success(Self.nearestLast))) {
            $0.library = .loaded(Self.nearestLast)
        }
        #expect(backfilled.value == false)
    }

    @Test("An empty library is loaded and empty, not failed")
    func emptyLibraryIsNotAFailure() async {
        let store = makeStore(persistenceClient: .mock(routes: []))

        await store.send(.task)
        await store.receive(.routesResponse(.success([]))) {
            $0.library = .loaded([])
        }
    }

    /// What #193 got wrong on S19: a read that failed must not look like a library with nothing in it.
    @Test("A failed read is its own state, never an empty library")
    func failedReadIsDistinctFromEmpty() async {
        let store = makeStore(persistenceClient: Self.failingClient)

        await store.send(.task)
        await store.receive(.routesResponse(.failure(PersistenceFailure()))) {
            $0.library = .failed
        }
    }

    /// The failure screen's "Try Again": the retry its "Try again in a moment" copy promises.
    @Test("Try Again after a failed read reads the library again")
    func tryAgainReadsTheLibraryAgain() async {
        let store = makeStore(library: .failed)

        await store.send(.retryButtonTapped) {
            $0.library = .loading
        }
        await store.receive(.routesResponse(.success(Self.routes))) {
            $0.library = .loaded(Self.routes)
        }
    }

    @Test("Tapping a route checks it and hands it back")
    func tappingARouteHandsItBack() async {
        let store = makeStore()
        let route = Self.routes[1]

        await store.send(.routeTapped(route)) {
            $0.selection = route.reference
        }
        await store.receive(.delegate(.routeSelected(route.reference)))
    }

    @Test("A row's first appearance reads its stored map thumbnail, or marks it missing (#273)")
    func rowAppearanceLoadsThumbnail() async {
        let withImage = Self.routes[0], without = Self.routes[1]
        let png = UIGraphicsImageRenderer(size: CGSize(width: 2, height: 2)).pngData { context in
            UIColor.gray.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 2, height: 2))
        }
        let store = makeStore(persistenceClient: .mock(
            routes: Self.routes,
            routeMapThumbnails: [withImage.id: RideMapThumbnailData(light: png, dark: png)]
        ))

        await store.send(.rowAppeared(without.id)) { $0.thumbnails[without.id] = .loading }
        await store.receive(.thumbnailLoaded(without.id, nil)) { $0.thumbnails[without.id] = .missing }

        store.exhaustivity = .off(showSkippedAssertions: false)
        await store.send(.rowAppeared(withImage.id)) { $0.thumbnails[withImage.id] = .loading }
        await store.receive(\.thumbnailLoaded)
        guard case .loaded = store.state.thumbnails[withImage.id] else {
            Issue.record("expected a loaded thumbnail")
            return
        }
    }

    @Test("Tapping None clears the choice and hands back nil")
    func tappingNoneHandsBackNil() async {
        let store = makeStore(selection: Self.routes[1].reference)

        await store.send(.routeTapped(nil)) {
            $0.selection = nil
        }
        await store.receive(.delegate(.routeSelected(nil)))
    }

    // MARK: - Source tabs (#636)

    @Test("The tabs show only while Strava is connected; without it the Strava tab can't show")
    func tabsNeedAConnection() {
        let connected = makeStore(stravaConnected: true)
        #expect(connected.state.isStravaConnected)

        let strava = RouteReference(id: StravaConfig.routeUUID("a"), name: "Strava Route")
        let disconnected = makeStore(selection: strava)
        #expect(!disconnected.state.isStravaConnected)
        #expect(disconnected.state.source == .strava)
        #expect(!disconnected.state.showsStrava)

        // Nor while Free, though the account stays connected (#667).
        let free = makeStore(selection: strava, stravaConnected: true, initialEntitlement: .free)
        #expect(!free.state.isStravaConnected)
        #expect(!free.state.showsStrava)
    }

    @Test("The picker opens on the chosen route's tab: Strava for a Strava route, Local otherwise")
    func opensOnTheChoicesTab() {
        let strava = RouteReference(id: StravaConfig.routeUUID("a"), name: "Strava Route")
        #expect(makeStore(selection: strava, stravaConnected: true).state.showsStrava)
        #expect(makeStore(selection: Self.routes[1].reference, stravaConnected: true).state.source == .local)
        #expect(makeStore(selection: nil, stravaConnected: true).state.source == .local)
    }

    @Test("A cached Strava route under a day old is chosen at once, with no fetch")
    func choosesFreshCachedStrava() async {
        let cached = Self.cachedStrava("a", age: Self.hour)
        var strava = StravaClient.mock()
        strava.routeGPX = { _ in Issue.record("A fresh copy needs no fetch"); return Data() }
        let store = makeStore(stravaConnected: true, strava: strava) { $0.strava.cached = ["a": cached] }

        await store.send(.strava(.rowTapped("a")))
        await store.receive(.strava(.delegate(.open(cached)))) {
            $0.selection = cached.reference
        }
        await store.receive(.delegate(.routeSelected(cached.reference)))
        #expect(cached.reference.id == StravaConfig.routeUUID("a"))
    }

    @Test("A Strava route not yet cached is fetched into the cache, then chosen; nothing is imported")
    func fetchesUncachedStrava() async {
        let saved = LockIsolated<[String]>([])
        let store = makeStore(
            persistenceClient: .mock(onSaveStravaRoute: { _, id, _ in saved.withValue { $0.append(id) } }),
            stravaConnected: true,
            strava: StravaClient.mock(gpx: ["a": StravaRoutesFeatureTests.gpx])
        ) { $0.strava.rows = [StravaRoutesFeatureTests.ride("a", name: "Strava Name")] }
        store.exhaustivity = .off(showSkippedAssertions: false)

        await store.send(.strava(.rowTapped("a"))) { $0.strava.opening = "a" }
        await store.receive(\.strava.routeFetched)
        await store.receive(\.strava.delegate.open)
        await store.receive(\.delegate.routeSelected)
        #expect(saved.value == ["a"])
        #expect(store.state.selection == RouteReference(id: StravaConfig.routeUUID("a"), name: "Strava Name"))
    }

    @Test("Offline, a cached Strava copy more than a day old is still chosen")
    func choosesCachedStravaOffline() async {
        let cached = Self.cachedStrava("a", age: 2 * 24 * Self.hour)
        var strava = StravaClient.mock()
        strava.routeGPX = { _ in throw URLError(.notConnectedToInternet) }
        let store = makeStore(stravaConnected: true, strava: strava) { $0.strava.cached = ["a": cached] }

        await store.send(.strava(.rowTapped("a"))) { $0.strava.opening = "a" }
        await store.receive(.strava(.routeFetched("a", .failure(.failed)))) { $0.strava.opening = nil }
        await store.receive(.strava(.delegate(.open(cached)))) { $0.selection = cached.reference }
        await store.receive(.delegate(.routeSelected(cached.reference)))
    }

    @Test("Losing the account goes back to Local and drops the list read from Strava")
    func disconnectFallsBack() async {
        let store = makeStore(stravaConnected: true) { state in
            state.source = .strava
            state.strava.rows = [StravaRoutesFeatureTests.ride("a")]
            state.strava.listFetchedAt = Self.now
        }

        await store.send(.stravaConnectionChanged(false)) {
            $0.source = .local
            $0.strava = StravaRoutesFeature.State()
        }
    }
}
