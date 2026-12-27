import ComposableArchitecture
import Foundation
import Testing
@testable import Cyclometer

/// Where a cached Strava route meets the rest of the app (#634): S19's tabs, S20, and the
/// WeatherKit rule (PRD §8.12, OQ-S4) on S20, S05.1 and the ride.
@MainActor
@Suite("Strava routes across screens")
struct StravaRouteScreensTests {
    private static let now = WeatherReading.fixtureNow
    private nonisolated static let fargo = Coordinate(latitude: 46.8772, longitude: -96.7898)

    /// A cached Strava route with geometry, fetched `age` before `now`.
    private static func strava(_ id: String = "s-1", age: TimeInterval = 3_600) -> RouteDetail {
        let imported = try! GPXRouteImporter.route(from: StravaRoutesFeatureTests.gpx)
        let summary = RouteSummary.cachedStrava(imported, stravaRouteID: id, fetchedAt: now.addingTimeInterval(-age))
        return RouteDetail(summary: summary, coordinates: imported.coordinates, cuePoints: [])
    }

    private static var stravaRecord: ConnectedService {
        ConnectedService(serviceType: .strava, keychainIdentifier: "strava", athleteID: "1",
                         grantedScopes: Set(StravaConfig.requestedScopes), connectedAt: now)
    }

    // MARK: - S19

    private func makeRoutesStore(
        connected: Bool, initialEntitlement: EntitlementState = .unlocked
    ) -> TestStoreOf<RoutesFeature> {
        let storage = FileStorage.inMemory
        let memory = InMemoryStorage()
        return withDependencies {
            $0.defaultFileStorage = storage
            $0.defaultInMemoryStorage = memory
        } operation: {
            @Shared(.appPreferences) var preferences
            $preferences.withLock { $0.connectedServices = connected ? [Self.stravaRecord] : [] }
            @Shared(.entitlement) var entitlement
            $entitlement.withLock { $0 = initialEntitlement }
            return TestStore(initialState: RoutesFeature.State()) {
                RoutesFeature()
            } withDependencies: {
                $0.defaultFileStorage = storage
                $0.defaultInMemoryStorage = memory
                $0.persistenceClient = .mock()
                // The Strava tab dates its cached routes (seven days at most) as they load.
                $0.date = .constant(Self.now)
            }
        }
    }

    @Test("The tabs show only while Strava is connected")
    func tabsNeedAConnection() {
        #expect(makeRoutesStore(connected: true).state.isStravaConnected)
        #expect(!makeRoutesStore(connected: false).state.isStravaConnected)
    }

    @Test("While Free the tabs hide, as with Strava not connected; the unlock brings them back (#667)")
    func tabsNeedFullAccess() {
        let store = makeRoutesStore(connected: true, initialEntitlement: .free)
        store.exhaustivity = .off
        #expect(!store.state.isStravaConnected)
        withDependencies { $0.defaultInMemoryStorage = store.dependencies.defaultInMemoryStorage } operation: {
            @Shared(.entitlement) var entitlement
            $entitlement.withLock { $0 = .unlocked }
        }
        #expect(store.state.isStravaConnected)
    }

    @Test("Opening a Strava route opens its S20 in the detail column")
    func openOpensS20() async {
        let store = makeRoutesStore(connected: true)
        let route = Self.strava().summary
        await store.send(.sourceChanged(.strava)) { $0.source = .strava }
        await store.send(.strava(.delegate(.open(route)))) {
            $0.detail = RouteDetailFeature.State(summary: route)
        }
    }

    /// Beside the list (#747) the rider taps the row again rather than opening S20 afresh: a newer
    /// copy replaces the one S20 shows, which reads it again. An older one changes nothing.
    @Test("Opening the Strava route S20 already shows, fetched again since, reloads it")
    func reopenTakesTheNewerCopy() async {
        let store = makeRoutesStore(connected: true)
        store.exhaustivity = .off(showSkippedAssertions: false)
        let shown = Self.strava(age: 2 * 24 * 3_600).summary
        let fresh = Self.strava().summary
        await store.send(.strava(.delegate(.open(shown))))
        await store.send(.strava(.delegate(.open(fresh))))
        #expect(store.state.detail?.summary == fresh)
        await store.receive(\.detail.presented.task)

        await store.send(.strava(.delegate(.open(shown))))
        #expect(store.state.detail?.summary == fresh)
    }

    @Test("Losing the account goes back to Local and drops the list read from Strava")
    func disconnectFallsBack() async {
        let store = makeRoutesStore(connected: true)
        store.exhaustivity = .off(showSkippedAssertions: false)
        await store.send(.sourceChanged(.strava))
        await store.send(.strava(.pageResponse(page: 1, .success([StravaRoutesFeatureTests.ride("a")]), fetchedAt: Self.now)))
        #expect(store.state.strava.rows.map(\.routeID) == ["a"])

        await store.send(.stravaConnectionChanged(false))
        #expect(store.state.source == .local)
        #expect(store.state.strava.rows.isEmpty)
        #expect(store.state.strava.listFetchedAt == nil)
        #expect(store.state.strava.seenIDs.isEmpty)
    }

    @Test("S20 deleting a gone route tells the Strava tab")
    func s20GoneForwards() async {
        let store = makeRoutesStore(connected: true)
        store.exhaustivity = .off(showSkippedAssertions: false)
        let route = Self.strava().summary
        await store.send(.strava(.delegate(.open(route))))
        await store.send(.detail(.presented(.delegate(.stravaRouteGone(stravaRouteID: "s-1")))))
        await store.receive(.strava(.routeGone(stravaRouteID: "s-1")))
    }

    // MARK: - S20

    private func makeDetailStore(_ detail: RouteDetail, strava: StravaClient = .mock(),
                                 persistence: PersistenceClient? = nil) -> TestStoreOf<RouteDetailFeature> {
        let storage = FileStorage.inMemory
        return withDependencies {
            $0.defaultFileStorage = storage
        } operation: {
            let store = TestStore(initialState: RouteDetailFeature.State(summary: detail.summary)) {
                RouteDetailFeature()
            } withDependencies: {
                $0.defaultFileStorage = storage
                $0.persistenceClient = persistence ?? .mock(routeDetails: [detail.summary.id: detail])
                $0.weatherClient.forecast = { _ in Issue.record("A Strava route's points never reach WeatherKit"); throw URLError(.badURL) }
                $0.strava = strava
                $0.date = .constant(Self.now)
            }
            store.exhaustivity = .off(showSkippedAssertions: false)
            return store
        }
    }

    @Test("S20 asks WeatherKit nothing for a Strava route")
    func s20NoWeather() async {
        let detail = Self.strava()
        let store = makeDetailStore(detail)
        await store.send(.task)
        await store.finish()
        await store.skipReceivedActions()
        #expect(store.state.coordinates == detail.coordinates)
        #expect(store.state.weather == .loading)
        #expect(store.state.wind.samples.isEmpty)
    }

    @Test("S20 fetches a Strava route more than a day old again, replacing it in place")
    func s20RefetchesStale() async {
        let detail = Self.strava(age: 2 * 24 * 3_600)
        let saved = LockIsolated<[String]>([])
        let refreshed = RouteSummary.cachedStrava(
            try! GPXRouteImporter.route(from: StravaRoutesFeatureTests.gpx), stravaRouteID: "s-1", fetchedAt: Self.now
        )
        let store = makeDetailStore(
            detail,
            strava: .mock(gpx: ["s-1": StravaRoutesFeatureTests.gpx]),
            persistence: .mock(routeDetails: [detail.summary.id: detail],
                               onSaveStravaRoute: { _, id, _ in saved.withValue { $0.append(id) } })
        )
        await store.send(.task)
        await store.finish()
        await store.skipReceivedActions()
        #expect(saved.value == ["s-1"])
        #expect(store.state.summary.stravaFetchedAt == Self.now)
        #expect(store.state.summary.id == refreshed.id)
    }

    @Test("S20 deletes a Strava route Strava answers 404 for, says so, and tells the tab")
    func s20Gone() async {
        let detail = Self.strava(age: 2 * 24 * 3_600)
        let deleted = LockIsolated<[String]>([])
        let store = makeDetailStore(
            detail,
            persistence: .mock(routeDetails: [detail.summary.id: detail],
                               onDeleteStravaRoute: { id in deleted.withValue { $0.append(id) } })
        )
        await store.send(.task)
        await store.receive(\.stravaRouteGone)
        await store.receive(.delegate(.stravaRouteGone(stravaRouteID: "s-1")))
        #expect(store.state.alert != nil)
        #expect(deleted.value == ["s-1"])
    }

    @Test("S20 never shows a Strava copy past seven days: it waits on the refetch, Use Route disabled")
    func s20ExpiredRefetches() async {
        let detail = Self.strava(age: 8 * 24 * 3_600)
        let store = makeDetailStore(
            detail,
            strava: .mock(gpx: ["s-1": StravaRoutesFeatureTests.gpx]),
            persistence: .mock(routeDetails: [detail.summary.id: detail])
        )
        await store.send(.task) { $0.isAwaitingStravaRefetch = true }
        await store.receive(\.stravaRouteRefreshed)
        await store.finish()
        #expect(!store.state.isAwaitingStravaRefetch)
        #expect(store.state.summary.stravaFetchedAt == Self.now)
        #expect(store.state.coordinates == detail.coordinates)
    }

    @Test("S20 closes an expired Strava copy it can't refetch, never drawing it")
    func s20ExpiredOffline() async {
        let detail = Self.strava(age: 8 * 24 * 3_600)
        var strava = StravaClient.mock()
        strava.routeGPX = { _ in throw URLError(.notConnectedToInternet) }
        let store = makeDetailStore(detail, strava: strava)
        await store.send(.task) { $0.isAwaitingStravaRefetch = true }
        await store.receive(\.expiredStravaRouteUnavailable)
        await store.finish()
        #expect(store.state.alert != nil)
        #expect(store.state.coordinates.isEmpty)
        #expect(store.state.isAwaitingStravaRefetch)
    }

    @Test("S20 offers directions to a Strava route's start too (Brian, #736)")
    func s20StravaDirections() async throws {
        let detail = Self.strava()
        let store = makeDetailStore(detail)
        let opened = LockIsolated<[URL]>([])
        store.dependencies.openURL = OpenURLEffect { url in opened.withValue { $0.append(url) }; return true }
        await store.send(.task)
        await store.finish()
        await store.send(.directionsToStartTapped)
        await store.finish()
        let start = try #require(detail.coordinates.first)
        #expect(opened.value == [RouteDetailFeature.directionsURL(to: start)])
    }

    @Test("S20 offers no directions from a Strava copy that expired while S20 was in the stack")
    func s20ExpiredNoDirections() async {
        let detail = Self.strava()
        var strava = StravaClient.mock()
        strava.routeGPX = { _ in throw URLError(.notConnectedToInternet) }
        let store = makeDetailStore(detail, strava: strava)
        store.dependencies.openURL = OpenURLEffect { _ in Issue.record("opened an expired copy's start"); return true }
        await store.send(.task)
        await store.finish()
        // A return to S20 past seven days: the geometry the first appearance loaded is still there.
        store.dependencies.date = .constant(Self.now.addingTimeInterval(8 * 24 * 3_600))
        await store.send(.task)
        await store.finish()
        #expect(store.state.isAwaitingStravaRefetch)
        await store.send(.directionsToStartTapped)
        await store.finish()
    }

    @Test("A Strava route under a day old isn't fetched again")
    func s20FreshNoFetch() async {
        let detail = Self.strava(age: 3_600)
        var strava = StravaClient.mock()
        strava.routeGPX = { _ in Issue.record("A fresh copy needs no fetch"); return Data() }
        let store = makeDetailStore(detail, strava: strava)
        await store.send(.task)
        await store.finish()
    }

    @Test("S20's map offers no Wind layer for a Strava route, which has none to draw")
    func mapSheetNoWind() {
        withDependencies {
            $0.defaultFileStorage = .inMemory
        } operation: {
            let strava = Self.strava()
            #expect(!RouteMapSheetFeature.State(summary: strava.summary, coordinates: strava.coordinates, wind: []).offersWind)
            var library = strava
            library.summary.stravaRouteID = nil
            #expect(RouteMapSheetFeature.State(summary: library.summary, coordinates: library.coordinates, wind: []).offersWind)
        }
    }

    // MARK: - S05.1 and the ride

    @Test("S05.1 shows the rider's weather for a Strava route, never its start's")
    func startSheetRiderWeather() async {
        let detail = Self.strava()
        let asked = LockIsolated<[RouteCoordinate]>([])
        let store = TestStore(initialState: StartSheetFeature.State(route: detail.summary.reference)) {
            StartSheetFeature()
        } withDependencies: {
            $0.date = .constant(Self.now)
            $0.persistenceClient = .mock(routes: [detail.summary], routeDetails: [detail.summary.id: detail])
            $0.permissionsClient.status = { _ in .granted }
            $0.locationClient.currentCoordinate = { Self.fargo }
            $0.weatherClient.forecast = { coordinate in
                asked.withValue { $0.append(coordinate) }
                return WeatherForecast(current: .fixture, hourly: WeatherReading.fixtureHourly)
            }
        }
        store.exhaustivity = .off(showSkippedAssertions: false)

        await store.send(.task)
        await store.receive(\.weatherLoaded)
        #expect(asked.value == [RouteCoordinate(latitude: Self.fargo.latitude, longitude: Self.fargo.longitude)])
    }

    @Test("On a Strava route the ride sends no route points to WeatherKit")
    func rideWeatherRoute() {
        var state = ActiveRideFeature.State()
        state.navigation.activeRoute = NavigationRoute(detail: Self.strava())
        #expect(state.navigation.activeRoute != nil)
        #expect(ActiveRideFeature.weatherRoute(state) == nil)

        var library = Self.strava()
        library.summary.stravaRouteID = nil
        state.navigation.activeRoute = NavigationRoute(detail: library)
        #expect(ActiveRideFeature.weatherRoute(state) != nil)
    }
}
