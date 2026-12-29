import Testing
import Foundation
import ComposableArchitecture
@testable import Cyclometer

/// S20 — Route Detail reading its route and its rides from the store rather than the
/// `RouteStub` the prototype was built on (#195).
///
/// The two reads in `.task` are merged, so which lands first is up to the scheduler. These tests
/// assert on the state once both have settled rather than on the order they arrived in: `finish()`
/// lets them land, and `skipReceivedActions()` is what applies them. A `TestStore`'s `state` moves
/// past a received action only once that action is received or skipped — its reducer records the
/// resulting state without adopting it (`TestStore.swift`, `TestReducer`'s `.receive` branch) — so
/// asserting straight after `finish()` reads the state from before either read landed. The first
/// version of this suite did exactly that, and two of its tests passed with nothing loaded.
@MainActor
@Suite("RouteDetailFeature")
struct RouteDetailFeatureTests {

    // MARK: Harness

    /// Same in-memory `@Shared` idiom as `RoutesFeatureTests.makeStore`. WeatherKit is the
    /// fixture client unless a test passes another, answering at the fixture's own clock (#204).
    private func makeStore(
        summary: RouteSummary,
        persistenceClient: PersistenceClient,
        weatherClient: WeatherClient = .testValue,
        networkStatus: NetworkStatusClient = .testValue,
        entitlements: EntitlementsClient = .testValue,
        coordinates: [RouteCoordinate] = []
    ) -> TestStoreOf<RouteDetailFeature> {
        let storage = FileStorage.inMemory
        return withDependencies {
            $0.defaultFileStorage = storage
        } operation: {
            var state = RouteDetailFeature.State(summary: summary)
            state.coordinates = coordinates
            return TestStore(initialState: state) {
                RouteDetailFeature()
            } withDependencies: {
                $0.persistenceClient = persistenceClient
                $0.defaultFileStorage = storage
                $0.weatherClient = weatherClient
                $0.networkStatus = networkStatus
                $0.entitlements = entitlements
                $0.date = .constant(WeatherReading.fixtureNow)
            }
        }
    }

    /// "River Loop" carries `<ele>` on every point; "Coffee Spin" carries none at all.
    private static let withElevation = RouteSummary.previewRoutes[0]
    private static let withoutElevation = RouteSummary.previewRoutes[3]

    private static func detail(_ summary: RouteSummary) -> RouteDetail {
        RouteDetail.previewRouteDetails[summary.id]!
    }

    // MARK: Loading

    @Test("task loads the polyline, its elevation profile and the route's rides")
    func taskLoadsGeometryProfileAndRides() async {
        let route = Self.withElevation
        let detail = Self.detail(route)
        let store = makeStore(summary: route, persistenceClient: .mock(
            routeDetails: [route.id: detail],
            ridesByRoute: [route.id: RouteRideSummary.previewRides]
        ))
        store.exhaustivity = .off

        await store.send(.task)
        await store.finish()
        await store.skipReceivedActions()

        #expect(store.state.coordinates == detail.coordinates)
        #expect(store.state.elevationProfileMeters == RouteGeometry.elevationProfile(
            detail.coordinates, sampleCount: RouteDetailFeature.elevationProfileSampleCount
        ))
        #expect(store.state.elevationProfileMeters?.count == RouteDetailFeature.elevationProfileSampleCount)
        #expect(store.state.previousRides == RouteRideSummary.previewRides)
    }

    @Test("a route with no <ele> loads its polyline and no profile")
    func aRouteWithoutElevationHasNoProfile() async {
        let route = Self.withoutElevation
        let detail = Self.detail(route)
        let store = makeStore(summary: route, persistenceClient: .mock(routeDetails: [route.id: detail]))
        store.exhaustivity = .off

        await store.send(.task)
        await store.finish()
        await store.skipReceivedActions()

        #expect(store.state.coordinates == detail.coordinates)
        #expect(store.state.elevationProfileMeters == nil)
    }

    @Test("a route that has never been ridden leaves Previous Rides empty")
    func aNeverRiddenRouteHasNoPreviousRides() async {
        let route = Self.withElevation
        let store = makeStore(summary: route, persistenceClient: .mock(routeDetails: [route.id: Self.detail(route)]))
        store.exhaustivity = .off

        await store.send(.task)
        await store.finish()
        await store.skipReceivedActions()

        // The route has to have loaded too, or an empty Previous Rides proves nothing about the
        // rides read — it is also what the state looks like before anything lands.
        #expect(store.state.coordinates == Self.detail(route).coordinates)
        #expect(store.state.previousRides.isEmpty)
    }

    /// Only a route deleted out from under the screen resolves to nil; a throw is SwiftData failing.
    /// Either way the rider keeps the name, distance and climb the screen was seeded with.
    @Test("a route that cannot be read leaves the screen on its summary", arguments: [false, true])
    func anUnreadableRouteKeepsTheSummary(throwing: Bool) async {
        let route = Self.withElevation
        var client = PersistenceClient.mock()
        if throwing {
            client.fetchRoute = { _ in throw PersistenceError.rideNotFound }
        }
        let store = makeStore(summary: route, persistenceClient: client)
        store.exhaustivity = .off

        await store.send(.task)
        await store.finish()
        await store.skipReceivedActions()

        #expect(store.state.summary == route)
        #expect(store.state.coordinates.isEmpty)
        #expect(store.state.elevationProfileMeters == nil)
        #expect(store.state.weather == .unavailable(.failed), "no route, no start to ask about")
    }

    @Test("a failed rides read leaves Previous Rides hidden rather than failing the screen")
    func aFailedRidesReadHidesTheSection() async {
        let route = Self.withElevation
        let detail = Self.detail(route)
        var client = PersistenceClient.mock(routeDetails: [route.id: detail])
        client.fetchRouteRides = { _ in throw PersistenceError.rideNotFound }
        let store = makeStore(summary: route, persistenceClient: client)
        store.exhaustivity = .off

        await store.send(.task)
        await store.finish()
        await store.skipReceivedActions()

        #expect(store.state.previousRides.isEmpty)
        #expect(store.state.coordinates == detail.coordinates, "the route read is independent of the rides read")
    }

    // MARK: Weather (#204)

    @Test("task fetches the weather at the route's start, in one request")
    func taskLoadsWeatherAtTheStart() async {
        let route = Self.withElevation
        let detail = Self.detail(route)
        let asked = LockIsolated<[RouteCoordinate]>([])
        var weather = WeatherClient.testValue
        weather.forecast = { coordinate in
            asked.withValue { $0.append(coordinate) }
            return WeatherForecast(current: .fixture, hourly: WeatherReading.fixtureHourly)
        }
        weather.current = { _ in Issue.record("Current conditions come with the forecast"); return .fixture }
        let store = makeStore(summary: route, persistenceClient: .mock(routeDetails: [route.id: detail]),
                              weatherClient: weather)
        store.exhaustivity = .off

        await store.send(.task)
        await store.finish()
        await store.skipReceivedActions()

        #expect(store.state.weather == .loaded(.fixture))
        // The wind map (#561) asks about the points ahead; the start is asked once, and first.
        #expect(asked.value.first == detail.coordinates[0])
        #expect(asked.value.filter { $0 == detail.coordinates[0] }.count == 1)
    }

    // MARK: Locked while Free (#792)

    @Test("While Free, S20 asks WeatherKit for nothing, wind included")
    func weatherLockedWhileFree() async {
        let route = Self.withElevation
        let detail = Self.detail(route)
        let store = makeStore(summary: route, persistenceClient: .mock(
            routeDetails: [route.id: detail], ridesByRoute: [route.id: RouteRideSummary.previewRides]
        ), weatherClient: .neverCalled, entitlements: .free)
        store.exhaustivity = .off

        await store.send(.task)
        await store.finish()
        await store.skipReceivedActions()
        #expect(store.state.coordinates == detail.coordinates)
        #expect(store.state.weather == .locked)
        #expect(store.state.wind.samples.isEmpty)

        await store.send(.weatherLockTapped)
        #expect(store.state.paywall == PaywallFeature.State(feature: .weather))
        // Closed without buying: still locked, still nothing asked.
        await store.send(.paywall(.dismiss))
        await store.finish()
        #expect(store.state.weather == .locked)
    }

    @Test("Unlocking from S20's Weather row loads the weather, then the wind")
    func weatherLoadsAfterUnlock() async {
        let route = Self.withElevation
        let store = makeStore(summary: route, persistenceClient: .mock(routeDetails: [route.id: Self.detail(route)]),
                              entitlements: .free)
        store.exhaustivity = .off

        await store.send(.task)
        await store.finish()
        await store.skipReceivedActions()
        await store.send(.weatherLockTapped)
        await store.send(.paywall(.presented(.priceLoaded("$9.99"))))
        await store.send(.paywall(.presented(.unlockTapped)))
        await store.receive(\.weatherUnlocked)
        await store.finish()
        await store.skipReceivedActions()

        #expect(store.state.paywall == nil)
        #expect(store.state.weather == .loaded(.fixture))
        #expect(!store.state.wind.samples.isEmpty)
    }

    // MARK: Wind (#561)

    /// The points the wind map samples for `detail`'s route, ridden from now.
    private static func windPoints(_ detail: RouteDetail, rides: [RouteRideSummary] = [],
                                   summary: RouteSummary) -> [WindSamplePoint] {
        let coordinates = detail.coordinates
        return WindSampling.points(
            coordinates: coordinates,
            cumulative: RouteGeometry.cumulativeDistances(coordinates),
            isLoop: NavigationRoute.isLoop(coordinates),
            start: WeatherReading.fixtureNow,
            speedMPS: WindSampling.speedMPS(
                routeDistanceMeters: summary.distanceMeters,
                estimate: RideDurationEstimate.fromRouteRides(routeDistanceMeters: summary.distanceMeters, rides: rides)
            )
        )
    }

    @Test("Once the forecast and the rides land, the wind is sampled along the route, the start's forecast first")
    func windAlongTheRoute() async {
        let route = Self.withElevation
        let detail = Self.detail(route)
        let rides = RouteRideSummary.previewRides
        let asked = LockIsolated<[RouteCoordinate]>([])
        var weather = WeatherClient.testValue
        weather.forecast = { coordinate in
            asked.withValue { $0.append(coordinate) }
            return WeatherForecast(current: .fixture, hourly: WeatherReading.fixtureHourly)
        }
        let store = makeStore(summary: route, persistenceClient: .mock(
            routeDetails: [route.id: detail], ridesByRoute: [route.id: rides]
        ), weatherClient: weather)
        store.exhaustivity = .off

        await store.send(.task)
        await store.finish()
        await store.skipReceivedActions()

        let points = Self.windPoints(detail, rides: rides, summary: route)
        #expect(points.count >= WindSampling.minimumSamples)
        // The first sample is the route's own start point, elevation and all; the rest are the
        // points ahead.
        #expect(store.state.wind.samples.first
                == WindSample(coordinate: detail.coordinates[0], reading: .fixture, distanceMeters: 0))
        #expect(store.state.wind.samples.dropFirst().map(\.coordinate) == points.dropFirst().map(\.coordinate))
        // Each knows how far along the route it is, which times the Weather section's shares (#570).
        #expect(store.state.wind.samples.dropFirst().map(\.distanceMeters) == points.dropFirst().map(\.distanceMeters))
        // One request per sample: the start's forecast is the first, not asked for again.
        #expect(asked.value.count == points.count)
        #expect(store.state.windExposure != nil)
        #expect(store.state.windExposure == RideWindExposure.alongRoute(detail.coordinates, samples: store.state.wind.samples))
    }

    @Test("With no forecast at the start there is no wind")
    func noForecastNoWind() async {
        let route = Self.withElevation
        let store = makeStore(summary: route, persistenceClient: .mock(routeDetails: [route.id: Self.detail(route)]),
                              weatherClient: .unavailable)
        store.exhaustivity = .off

        await store.send(.task)
        await store.finish()
        await store.skipReceivedActions()

        #expect(store.state.wind.samples.isEmpty)
        #expect(store.state.wind.requestedAt == nil)
    }

    /// The rides only time the route; failing to read them leaves the default ride window.
    @Test("A failed rides read still samples the wind, timed by the default ride window")
    func windWithoutRides() async {
        let route = Self.withElevation
        let detail = Self.detail(route)
        var client = PersistenceClient.mock(routeDetails: [route.id: detail])
        client.fetchRouteRides = { _ in throw PersistenceError.rideNotFound }
        let store = makeStore(summary: route, persistenceClient: client)
        store.exhaustivity = .off

        await store.send(.task)
        await store.finish()
        await store.skipReceivedActions()

        #expect(store.state.wind.samples.dropFirst().map(\.coordinate)
                == Self.windPoints(detail, summary: route).dropFirst().map(\.coordinate))
    }

    /// S20 refetches each time it appears; the second appearance's two answers sample once.
    @Test("Each appearance samples the wind once, on that appearance's answers")
    func windOncePerAppearance() async {
        let route = Self.withElevation
        let detail = Self.detail(route)
        let asked = LockIsolated(0)
        var weather = WeatherClient.testValue
        weather.forecast = { _ in
            asked.withValue { $0 += 1 }
            return WeatherForecast(current: .fixture, hourly: WeatherReading.fixtureHourly)
        }
        let store = makeStore(summary: route, persistenceClient: .mock(routeDetails: [route.id: detail]),
                              weatherClient: weather)
        store.exhaustivity = .off

        for _ in 0..<2 {
            await store.send(.task)
            await store.finish()
            await store.skipReceivedActions()
        }

        #expect(asked.value == 2 * Self.windPoints(detail, summary: route).count)
    }

    /// The arrows extend the start's forecast: a return that can't fetch it can't keep them.
    @Test("A return whose forecast fails clears the last appearance's wind")
    func failedRefetchClearsWind() async {
        let route = Self.withElevation
        let detail = Self.detail(route)
        let isOnline = LockIsolated(true)
        var weather = WeatherClient.testValue
        weather.forecast = { _ in
            guard isOnline.value else { throw WeatherClientError.unavailable }
            return WeatherForecast(current: .fixture, hourly: WeatherReading.fixtureHourly)
        }
        let store = makeStore(summary: route, persistenceClient: .mock(routeDetails: [route.id: detail]),
                              weatherClient: weather)
        store.exhaustivity = .off

        await store.send(.task)
        await store.finish()
        await store.skipReceivedActions()
        #expect(!store.state.wind.samples.isEmpty)

        isOnline.setValue(false)
        await store.send(.task)
        await store.finish()
        await store.skipReceivedActions()

        #expect(store.state.weather == .unavailable(.failed))
        #expect(store.state.wind.samples.isEmpty)
        #expect(store.state.windExposure == nil, "no wind, no shares (#570)")
    }

    // MARK: Weather paragraph (#651)

    private static func narrator(asked: LockIsolated<[WeatherNarrativeInput]>) -> WeatherNarrativeClient {
        WeatherNarrativeClient(isAvailable: { true }, narrate: { input in
            asked.withValue { $0.append(input) }
            return "Paragraph \(asked.value.count)."
        })
    }

    @Test("Once the wind lands, the paragraph is written from the strip's hours and the shares, about a ride to come")
    func weatherNarrativeWritten() async throws {
        let route = Self.withElevation
        let detail = Self.detail(route)
        let asked = LockIsolated<[WeatherNarrativeInput]>([])
        let store = makeStore(summary: route, persistenceClient: .mock(routeDetails: [route.id: detail]))
        store.dependencies.weatherNarrativeClient = Self.narrator(asked: asked)
        store.exhaustivity = .off

        await store.send(.task)
        await store.finish()
        await store.skipReceivedActions()

        let exposure = try #require(store.state.windExposure)
        let hours = store.state.forecastHours(at: WeatherReading.fixtureNow)
        #expect(!hours.isEmpty)
        let expected = try #require(WeatherNarrativeInput(
            summary: RideWeatherSummary(samples: hours.compactMap(RideWeatherSample.init), exposure: exposure),
            tense: .forecast
        ))
        #expect(asked.value == [expected])
        #expect(store.state.weatherNarrative == "Paragraph 1.")
    }

    @Test("Each appearance writes a new paragraph for its own forecast")
    func weatherNarrativePerAppearance() async {
        let route = Self.withElevation
        let asked = LockIsolated<[WeatherNarrativeInput]>([])
        let store = makeStore(summary: route, persistenceClient: .mock(routeDetails: [route.id: Self.detail(route)]))
        store.dependencies.weatherNarrativeClient = Self.narrator(asked: asked)
        store.exhaustivity = .off

        for _ in 0..<2 {
            await store.send(.task)
            await store.finish()
            await store.skipReceivedActions()
        }

        #expect(asked.value.count == 2)
        #expect(store.state.weatherNarrative == "Paragraph 2.")
    }

    @Test("A return whose forecast fails clears the last appearance's paragraph")
    func failedRefetchClearsWeatherNarrative() async {
        let route = Self.withElevation
        let isOnline = LockIsolated(true)
        var weather = WeatherClient.testValue
        weather.forecast = { _ in
            guard isOnline.value else { throw WeatherClientError.unavailable }
            return WeatherForecast(current: .fixture, hourly: WeatherReading.fixtureHourly)
        }
        let store = makeStore(summary: route, persistenceClient: .mock(routeDetails: [route.id: Self.detail(route)]),
                              weatherClient: weather)
        store.dependencies.weatherNarrativeClient = Self.narrator(asked: LockIsolated([]))
        store.exhaustivity = .off

        await store.send(.task)
        await store.finish()
        await store.skipReceivedActions()
        #expect(store.state.weatherNarrative != nil)

        isOnline.setValue(false)
        await store.send(.task)
        await store.finish()
        await store.skipReceivedActions()

        #expect(store.state.weatherNarrative == nil)
    }

    @Test("A return's forecast takes the last appearance's paragraph with it, even when no new one is written")
    func refetchClearsLastWeatherNarrative() async {
        let route = Self.withElevation
        let isAvailable = LockIsolated(true)
        let store = makeStore(summary: route, persistenceClient: .mock(routeDetails: [route.id: Self.detail(route)]))
        store.dependencies.weatherNarrativeClient = WeatherNarrativeClient(
            isAvailable: { isAvailable.value }, narrate: { _ in "Paragraph." }
        )
        store.exhaustivity = .off

        await store.send(.task)
        await store.finish()
        await store.skipReceivedActions()
        #expect(store.state.weatherNarrative == "Paragraph.")

        // The model can stop being ready between appearances (Apple Intelligence off, or updating).
        isAvailable.setValue(false)
        await store.send(.task)
        await store.finish()
        await store.skipReceivedActions()

        #expect(store.state.windExposure != nil)
        #expect(store.state.weatherNarrative == nil)
    }

    @Test("Without Apple Intelligence S20 has no paragraph")
    func weatherNarrativeUnavailable() async {
        let route = Self.withElevation
        let store = makeStore(summary: route, persistenceClient: .mock(routeDetails: [route.id: Self.detail(route)]))
        store.exhaustivity = .off

        await store.send(.task)
        await store.finish()
        await store.skipReceivedActions()

        #expect(store.state.windExposure != nil)
        #expect(store.state.weatherNarrative == nil)
    }

    /// A failed read leaves the screen on what it already shows, Previous Rides included.
    @Test("A return whose rides read fails keeps the rides already shown, and still samples the wind")
    func failedRidesRefetchKeepsRides() async {
        let route = Self.withElevation
        let detail = Self.detail(route)
        let rides = RouteRideSummary.previewRides
        let isReadable = LockIsolated(true)
        var client = PersistenceClient.mock(routeDetails: [route.id: detail], ridesByRoute: [route.id: rides])
        let fetchRouteRides = client.fetchRouteRides
        client.fetchRouteRides = { id in
            guard isReadable.value else { throw PersistenceError.rideNotFound }
            return try await fetchRouteRides(id)
        }
        let asked = LockIsolated(0)
        var weather = WeatherClient.testValue
        weather.forecast = { _ in
            asked.withValue { $0 += 1 }
            return WeatherForecast(current: .fixture, hourly: WeatherReading.fixtureHourly)
        }
        let store = makeStore(summary: route, persistenceClient: client, weatherClient: weather)
        store.exhaustivity = .off

        await store.send(.task)
        await store.finish()
        await store.skipReceivedActions()
        isReadable.setValue(false)
        await store.send(.task)
        await store.finish()
        await store.skipReceivedActions()

        #expect(store.state.previousRides == rides)
        #expect(asked.value == 2 * Self.windPoints(detail, rides: rides, summary: route).count)
    }

    @Test("WeatherKit failing online is unavailable; failing offline says so", arguments: [false, true])
    func weatherFails(offline: Bool) async {
        let route = Self.withElevation
        let store = makeStore(summary: route, persistenceClient: .mock(routeDetails: [route.id: Self.detail(route)]),
                              weatherClient: .unavailable,
                              networkStatus: offline ? .offline : .testValue)
        store.exhaustivity = .off

        await store.send(.task)
        await store.finish()
        await store.skipReceivedActions()

        #expect(store.state.weather == .unavailable(offline ? .offline : .failed))
    }

    /// A polyline that could not be decoded (`Route.coordinates` coalesces to `[]`).
    @Test("A route with no geometry has no start to ask about, and WeatherKit is not asked")
    func noGeometryNoWeather() async {
        let route = Self.withElevation
        var detail = Self.detail(route)
        detail.coordinates = []
        var weather = WeatherClient.testValue
        weather.forecast = { _ in Issue.record("No start, no request"); throw WeatherClientError.unavailable }
        let store = makeStore(summary: route, persistenceClient: .mock(routeDetails: [route.id: detail]),
                              weatherClient: weather, networkStatus: .offline)
        store.exhaustivity = .off

        await store.send(.task)
        await store.finish()
        await store.skipReceivedActions()

        // Failed, not offline: going online would not give the route a start.
        #expect(store.state.weather == .unavailable(.failed))
    }

    @Test("The strip starts at the hour under way by the clock, not by the fetch")
    func forecastHoursFollowTheClock() {
        var state = RouteDetailFeature.State(summary: Self.withoutElevation)
        #expect(state.forecastHours(at: WeatherReading.fixtureNow).isEmpty, "nothing loaded")

        state.weather = .loaded(.fixture)
        // Never ridden: the default three hours past the hour under way.
        #expect(state.forecastHours(at: WeatherReading.fixtureNow) == Array(WeatherReading.fixtureHourly.prefix(4)))
        // Two hours on, the strip has moved two hours with S20 still up.
        let later = WeatherReading.fixtureNow.addingTimeInterval(2 * AttributedForecast.hourLength)
        #expect(state.forecastHours(at: later) == Array(WeatherReading.fixtureHourly.dropFirst(2).prefix(4)))
    }

    @Test("The strip covers a ride of this route, estimated from its own rides")
    func forecastHoursFromTheRoutesRides() throws {
        var route = Self.withoutElevation
        route.distanceMeters = 36_050
        var state = RouteDetailFeature.State(summary: route)
        state.weather = .loaded(.fixture)
        state.previousRides = RouteRideSummary.previewRides
        let estimate = try #require(RideDurationEstimate.fromRouteRides(
            routeDistanceMeters: route.distanceMeters, rides: state.previousRides
        ))

        #expect(state.forecastHours(at: WeatherReading.fixtureNow)
                == AttributedForecast.fixture.rideHours(estimate: estimate, from: WeatherReading.fixtureNow))
        #expect(state.forecastHours(at: WeatherReading.fixtureNow)
                == AttributedForecast.fixture.hours(within: estimate, from: WeatherReading.fixtureNow))
    }

    // MARK: Use This Route

    @Test("Use This Route hands the route to the parent as a delegate action")
    func useRouteSendsTheDelegate() async {
        let route = Self.withElevation
        let store = makeStore(summary: route, persistenceClient: .mock())

        await store.send(.useRouteButtonTapped)
        await store.receive(\.delegate.useRoute, RouteReference(id: route.id, name: route.name))
    }

    // MARK: Directions to Start (#736)

    @Test("Directions opens the maps app at the route's first point, changing nothing on S20")
    func directionsOpensTheStart() async throws {
        let route = Self.withElevation
        let coordinates = Self.detail(route).coordinates
        let start = try #require(coordinates.first)
        let store = makeStore(summary: route, persistenceClient: .mock(), coordinates: coordinates)
        let opened = LockIsolated<[URL]>([])
        store.dependencies.openURL = OpenURLEffect { url in opened.withValue { $0.append(url) }; return true }

        await store.send(.directionsToStartTapped)
        await store.finish()
        #expect(opened.value == [RouteDetailFeature.directionsURL(to: start)])
    }

    @Test("With no polyline there is no start, and nothing opens")
    func directionsWithoutGeometryOpensNothing() async {
        let store = makeStore(summary: Self.withElevation, persistenceClient: .mock())
        store.dependencies.openURL = OpenURLEffect { _ in Issue.record("opened a URL"); return true }

        await store.send(.directionsToStartTapped)
    }

    @Test("The directions URL names the start as its destination, to six decimal places")
    func directionsURLFormat() throws {
        let start = RouteCoordinate(latitude: 46.877_212_34, longitude: -96.789_8, elevationMeters: 274)
        let url = try #require(RouteDetailFeature.directionsURL(to: start))
        #expect(url.absoluteString == "https://maps.apple.com/directions?destination=46.877212,-96.789800")
    }
}
