import ComposableArchitecture
import Foundation
import os

private let logger = Logger.cyclometer(.routes)

/// S20 — Route Detail: one saved route's map, elevation, the weather at its start, and the rides
/// ridden on it.
///
/// Seeded with the `RouteSummary` S19's row already holds, so the name, distance and climb are on
/// screen from the first frame. The polyline and the previous rides are a second read, because
/// `RouteSummary` deliberately carries no geometry (`Route.swift:138-140`).
///
/// An element of `RoutesFeature`'s navigation stack (#195). Nothing here hangs off
/// `onDisappear` — a popped element's state is gone before SwiftUI runs it (`tasks/lessons.md`) —
/// and nothing needs tearing down: every read runs from `.task`, and `.forEach` cancels a popped
/// element's effects.
@Reducer
struct RouteDetailFeature {

    /// Points in the elevation chart. `RouteGeometry.elevationProfile` spaces them evenly by
    /// distance; this many draws a smooth line at any phone width without handing Swift Charts
    /// the tens of thousands of points a route exported from a recorded ride can carry.
    static let elevationProfileSampleCount = 200

    @ObservableState
    struct State: Equatable, Identifiable {
        /// Units follow the S12 picker — the same read-through `RoutesFeature` does.
        @Shared(.appPreferences) var preferences

        var summary: RouteSummary

        /// The route shown (#747), as `RideDetailFeature.State.id`: `RoutesFeature.detail` is
        /// replaced in place, and `.ifLet` cancels the old S20's reads only when this changes. A
        /// Strava refetch keeps it (`StravaConfig.routeUUID`).
        var id: UUID { summary.id }

        /// Empty until `fetchRoute` lands, and empty for good if the polyline could not be
        /// decoded (`Route.coordinates` coalesces to `[]`) — the map header then keeps its room
        /// with no map drawn in it, and doesn't open the map sheet (#570).
        var coordinates: [RouteCoordinate] = []

        /// A cached Strava route more than seven days past its fetch, the sweep not yet run (#634):
        /// its copy is never shown (PRD §8.12), so S20 waits on the refetch, without geometry and
        /// with Use Route disabled, and closes if the fetch fails.
        var isAwaitingStravaRefetch = false

        /// Nil until the route loads, and nil for a route with no `<ele>`.
        ///
        /// Deliberately separate from `summary.elevationGainMeters`, which gates the *section*:
        /// a polyline that failed to decode leaves stored gain and loss still worth showing, with
        /// no chart beside them.
        var elevationProfileMeters: [Double]?

        /// Newest first. Empty hides the section — UX.md §S20 answers "hidden" for a route that
        /// has never been ridden.
        var previousRides: [RouteRideSummary] = []

        /// The weather at the route's start (#204), fetched live each time S20 appears: this is a
        /// planning screen, so a value cached at import would defeat it (UX.md §S20).
        var weather: RouteWeather = .loading

        /// The forecast along the route for when a ride starting now reaches each point (#561),
        /// drawn by `WindLayer` in the map sheet (#570), and behind the Weather section's shares.
        var wind = RouteWindFeature.State()
        /// Whether this appearance's forecast and rides have landed. The wind waits for both: the
        /// forecast is its first sample, and the rides time the rest. Reset each time S20 appears,
        /// so a return samples once, on the fresh answers.
        var hasFreshForecast = false
        var hasFreshRides = false
        /// How that wind would meet a ride on the route (#570), for the Weather section: worked out
        /// once the samples land, not on every draw. Nil until then, and with no forecast.
        var windExposure: RideWindExposure?
        /// The on-device paragraph about that weather (#651): written live, each time the wind
        /// lands, since the forecast is fetched each time S20 appears. Nil until then, without
        /// Apple Intelligence, and with no forecast.
        var weatherNarrative: String?

        /// The full-screen map, opened from the map header (#570).
        @Presents var mapSheet: RouteMapSheetFeature.State?

        /// A cached Strava route that Strava says is gone (#634): S20 closes once it's read.
        @Presents var alert: AlertState<Action.Alert>?

        /// The paywall, from the locked Weather row (#792).
        @Presents var paywall: PaywallFeature.State?

        /// See `AppFeature.State.hasBusyTabPaywall`.
        var hasBusyPaywall: Bool { paywall?.isBusy ?? false }

        init(summary: RouteSummary) {
            self.summary = summary
        }

        /// Closes S20's map sheet, alert and paywall, so a presentation from outside the tab can show (#691).
        mutating func closePresentations() {
            mapSheet = nil
            alert = nil
            paywall = nil
        }

        var unitSystem: UnitSystem { preferences.preferredUnit }

        /// The strip's hours at `now`: the hour under way, then each that starts before a ride of
        /// this route would end, estimated from the rides already ridden on it as S05.1 does.
        /// Read against the clock, not the fetch, so the strip moves on while S20 stays up.
        func forecastHours(at now: Date) -> [WeatherReading] {
            guard case let .loaded(forecast) = weather else { return [] }
            let estimate = RideDurationEstimate.fromRouteRides(
                routeDistanceMeters: summary.distanceMeters, rides: previousRides
            )
            return forecast.rideHours(estimate: estimate, from: now)
        }
    }

    enum Action: Equatable {
        case task
        case routeLoaded(coordinates: [RouteCoordinate], elevationProfile: [Double]?)
        case previousRidesLoaded([RouteRideSummary])
        /// The rides read failed: the section keeps what it shows, and the wind stops waiting.
        case previousRidesUnavailable
        case weatherLoaded(AttributedForecast)
        case weatherUnavailable(RouteWeather.Unavailable)
        /// The app is Free, so nothing was fetched (#792).
        case weatherLocked
        case weatherLockTapped
        /// The paywall closed with the app unlocked.
        case weatherUnlocked
        case paywall(PresentationAction<PaywallFeature.Action>)
        case wind(RouteWindFeature.Action)
        case weatherNarrativeWritten(String)
        case mapTapped
        case mapSheet(PresentationAction<RouteMapSheetFeature.Action>)
        case useRouteButtonTapped
        /// A cached Strava route more than a day old, fetched again and replaced in place (#634).
        case stravaRouteRefreshed(RouteSummary, coordinates: [RouteCoordinate], elevationProfile: [Double]?)
        /// Strava answered 404 for this cached route, which is deleted.
        case stravaRouteGone
        /// An expired copy's refetch failed (offline): nothing left that may be shown.
        case expiredStravaRouteUnavailable
        case viewOnStravaTapped
        /// Directions to the route's start in the rider's maps app (#736): the app has no car routing.
        case directionsToStartTapped
        case alert(PresentationAction<Alert>)
        case delegate(Delegate)

        enum Alert: Equatable {
            case ok
        }

        @CasePathable
        enum Delegate: Equatable {
            /// UX.md §S20: "sets active route in Start Sheet and navigates to S05.1". Both halves
            /// belong to `AppFeature`, which owns the sheet.
            case useRoute(RouteReference)
            /// This cached Strava route was deleted as gone from Strava, for S19's Strava tab to
            /// drop its row (#634).
            case stravaRouteGone(stravaRouteID: String)
        }
    }

    @Dependency(\.persistenceClient) var persistenceClient
    @Dependency(\.weatherClient) var weatherClient
    @Dependency(\.entitlements) var entitlements
    @Dependency(\.weatherNarrativeClient) var weatherNarrativeClient
    @Dependency(\.networkStatus) var networkStatus
    @Dependency(\.date) var date
    @Dependency(\.strava) var strava
    @Dependency(\.openURL) var openURL
    @Dependency(\.dismiss) var dismiss

    private enum CancelID { case weatherNarrative }

    /// The route in the Strava app, which `openURL` reports false for when it isn't installed.
    static func stravaAppURL(routeID: String) -> URL? { URL(string: "strava://routes/\(routeID)") }
    static func stravaWebURL(routeID: String) -> URL? { URL(string: "https://www.strava.com/routes/\(routeID)") }

    /// Directions from wherever the rider is to `start`, as a unified Maps URL, which opens Maps
    /// (or a default navigation app chosen in the EU or Japan) rather than Safari. No `mode`: Maps
    /// uses the rider's own default (#736). `String(format:)` takes no locale, so the decimal
    /// point is a `.` on every device.
    static func directionsURL(to start: RouteCoordinate) -> URL? {
        var components = URLComponents(string: "https://maps.apple.com/directions")
        components?.queryItems = [
            URLQueryItem(name: "destination", value: String(format: "%.6f,%.6f", start.latitude, start.longitude))
        ]
        return components?.url
    }

    var body: some ReducerOf<Self> {
        Scope(state: \.wind, action: \.wind) {
            RouteWindFeature()
        }
        Reduce { state, action in
            switch action {

            case .task:
                let id = state.summary.id
                state.hasFreshForecast = false
                state.hasFreshRides = false
                // A Strava route sends none of its points to WeatherKit (PRD §8.12, OQ-S4): no
                // forecast, so no wind either, and the section is hidden.
                let isStravaRoute = state.summary.isStravaRoute
                // `date` read only for a Strava route: a test of a library route needn't provide it.
                state.isAwaitingStravaRefetch = isStravaRoute && StravaCachePolicy.isExpired(
                    fetchedAt: state.summary.stravaFetchedAt ?? .distantPast, now: date.now
                )
                // Two independent reads against two different actors, so merged rather than
                // queued. A failure in either leaves the screen on what it already shows: the
                // summary it was seeded with, and a Previous Rides section that stays hidden —
                // which is also what a never-ridden route looks like.
                //
                // The weather follows the route's read, because its start is in the geometry. It
                // stays in the same effect, so leaving S20 cancels it and coming back fetches it
                // again: the "live at view time" UX.md §S20 asks for.
                return .merge(
                    // An expired Strava copy is never read: its geometry comes with the refetch.
                    state.isAwaitingStravaRefetch ? .none : .run { [persistenceClient] send in
                        let coordinates: [RouteCoordinate]
                        do {
                            guard let detail = try await persistenceClient.fetchRoute(id) else {
                                // Only a route deleted out from under this screen resolves to nil,
                                // and S20 offers no way to do that.
                                logger.error("fetchRoute found no route \(id, privacy: .public)")
                                await send(.weatherUnavailable(.failed))
                                return
                            }
                            // Derived here, once per load, rather than by the view on every body pass.
                            let profile = RouteGeometry.elevationProfile(
                                detail.coordinates, sampleCount: Self.elevationProfileSampleCount
                            )
                            await send(.routeLoaded(coordinates: detail.coordinates, elevationProfile: profile))
                            coordinates = detail.coordinates
                        } catch {
                            logger.error("fetchRoute failed for \(id, privacy: .public): \(error.localizedDescription, privacy: .public)")
                            await send(.weatherUnavailable(.failed))
                            return
                        }
                        guard !isStravaRoute else { return }
                        await fetchWeather(at: coordinates.first, send)
                    },
                    .run { [persistenceClient] send in
                        do {
                            await send(.previousRidesLoaded(try await persistenceClient.fetchRouteRides(id)))
                        } catch {
                            logger.error("fetchRouteRides failed for \(id, privacy: .public): \(error.localizedDescription, privacy: .public)")
                            // The wind map waits on the rides, so it still has to hear back.
                            await send(.previousRidesUnavailable)
                        }
                    },
                    refreshStravaRoute(state.summary, expired: state.isAwaitingStravaRefetch)
                )

            case let .routeLoaded(coordinates, elevationProfile):
                state.coordinates = coordinates
                state.elevationProfileMeters = elevationProfile
                return .none

            case .previousRidesLoaded(let rides):
                state.previousRides = rides
                state.hasFreshRides = true
                return loadWind(&state)

            case .previousRidesUnavailable:
                // Previous Rides keeps what it shows, hidden on a first appearance; the wind is
                // timed by those rides, as the strip is, or by the default with none.
                state.hasFreshRides = true
                return loadWind(&state)

            case .weatherLoaded(let forecast):
                state.weather = .loaded(forecast)
                state.hasFreshForecast = true
                // The last appearance's paragraph was about the last forecast, so it goes with it
                // (#651), and a write of it still in flight too; this forecast's waits on its wind.
                state.weatherNarrative = nil
                return .merge(.cancel(id: CancelID.weatherNarrative), loadWind(&state))

            case .weatherUnavailable(let reason):
                return clearForecast(&state, for: .unavailable(reason))

            case .weatherLocked:
                return clearForecast(&state, for: .locked)

            case .weatherLockTapped:
                state.paywall = PaywallFeature.State(feature: .weather)
                return .none

            case .paywall(.dismiss):
                // Asked, not read from the shared entitlement: the unlock can close the paywall
                // before `AppFeature` has heard of it.
                return .run { [entitlements] send in
                    if await entitlements.state().hasFullAccess { await send(.weatherUnlocked) }
                }

            case .weatherUnlocked:
                state.weather = .loading
                return .run { [start = state.coordinates.first] send in
                    await fetchWeather(at: start, send)
                }

            case .wind(let action):
                // `Scope` has already updated the samples. An open map shows them as they land.
                let samples = state.wind.samples
                state.mapSheet?.wind = samples
                // The shares wait for the answers: the known sample alone would quote the start's
                // wind over the whole route, then change.
                guard case .loaded = action else { return .none }
                state.windExposure = RideWindExposure.alongRoute(state.coordinates, samples: samples)
                return writeWeatherNarrative(&state)

            case .weatherNarrativeWritten(let narrative):
                state.weatherNarrative = narrative
                return .none

            case .mapTapped:
                // The header's tap row is off until the route loads; a polyline that couldn't be
                // decoded has nothing to show full screen.
                guard !state.coordinates.isEmpty else { return .none }
                state.mapSheet = RouteMapSheetFeature.State(
                    summary: state.summary, coordinates: state.coordinates, wind: state.wind.samples
                )
                return .none

            case .mapSheet:
                return .none

            case .useRouteButtonTapped:
                return .send(.delegate(.useRoute(state.summary.reference)))

            case let .stravaRouteRefreshed(summary, coordinates, elevationProfile):
                state.isAwaitingStravaRefetch = false
                state.summary = summary
                state.coordinates = coordinates
                state.elevationProfileMeters = elevationProfile
                return .none

            case .stravaRouteGone:
                guard let stravaRouteID = state.summary.stravaRouteID else { return .none }
                state.alert = AlertState {
                    TextState("Route Not on Strava")
                } actions: {
                    ButtonState(role: .cancel, action: .ok) { TextState("OK") }
                } message: {
                    TextState("This route was deleted on Strava, or is private.")
                }
                return .send(.delegate(.stravaRouteGone(stravaRouteID: stravaRouteID)))

            case .expiredStravaRouteUnavailable:
                state.alert = AlertState {
                    TextState("Couldn't Reach Strava")
                } actions: {
                    ButtonState(role: .cancel, action: .ok) { TextState("OK") }
                } message: {
                    TextState("This copy of the route is more than seven days old. Open it again when you're online.")
                }
                return .none

            case .alert(.presented(.ok)):
                return .run { [dismiss] _ in await dismiss() }

            case .viewOnStravaTapped:
                guard let routeID = state.summary.stravaRouteID else { return .none }
                return .run { [openURL] _ in
                    if let app = Self.stravaAppURL(routeID: routeID), await openURL(app) { return }
                    if let web = Self.stravaWebURL(routeID: routeID) { await openURL(web) }
                }

            case .directionsToStartTapped:
                // The button is disabled until the polyline loads; a route with no geometry has no
                // start. A Strava route's start goes too, at the rider's tap (Brian, #736; PRD §8.12),
                // but never an expired copy's: a return to S20 past seven days keeps the geometry the
                // earlier appearance loaded while it waits on the refetch.
                guard !state.isAwaitingStravaRefetch, let start = state.coordinates.first,
                      let url = Self.directionsURL(to: start) else {
                    return .none
                }
                return .run { [openURL] _ in await openURL(url) }

            case .alert, .delegate, .paywall:
                return .none
            }
        }
        .ifLet(\.$mapSheet, action: \.mapSheet) {
            RouteMapSheetFeature()
        }
        .ifLet(\.$alert, action: \.alert)
        .ifLet(\.$paywall, action: \.paywall) { PaywallFeature() }
    }

    /// The weather at the route's start. Nothing is asked while Free, as each request is billed
    /// (#792). The client is asked rather than the shared entitlement, which is a guess until the
    /// launch's first answer.
    private func fetchWeather(at start: RouteCoordinate?, _ send: Send<Action>) async {
        guard await entitlements.state().hasFullAccess else {
            await send(.weatherLocked)
            return
        }
        // A polyline that could not be decoded has no start to ask about.
        guard let start else {
            await send(.weatherUnavailable(.failed))
            return
        }
        do {
            // `date` is read only once the forecast lands, so a test of a failed read needn't
            // provide it.
            await send(.weatherLoaded(try await weatherClient.attributedForecast(start, now: { date.now })))
        } catch {
            // Logged in WeatherClient. WeatherKit's error can't say whether the device is offline,
            // so the network path is asked, and only now.
            await send(.weatherUnavailable(await networkStatus.isOffline() ? .offline : .failed))
        }
    }

    /// No forecast at the start. An earlier appearance's arrows extend one that is gone, for a ride
    /// that started then, so they go too (UX.md §S20), as do the shares and the paragraph.
    private func clearForecast(_ state: inout State, for weather: RouteWeather) -> Effect<Action> {
        state.weather = weather
        state.wind.samples = []
        state.windExposure = nil
        state.weatherNarrative = nil
        state.mapSheet?.wind = []
        return .cancel(id: CancelID.weatherNarrative)
    }

    /// A cached Strava route shown more than a day after its fetch is fetched again, replacing the
    /// row in place, and deleted when Strava answers 404 (PRD §8.12, TCA.md §4.15): S20 is reached
    /// from S15's Route section too, not only from the Strava tab. A failed fetch (offline) keeps
    /// the cached copy on screen until it expires; an expired copy, never shown, closes S20.
    private func refreshStravaRoute(_ summary: RouteSummary, expired: Bool) -> Effect<Action> {
        guard let stravaRouteID = summary.stravaRouteID,
              StravaCachePolicy.needsRefresh(fetchedAt: summary.stravaFetchedAt ?? .distantPast, now: date.now)
        else { return .none }
        return .run { [strava, persistenceClient, now = date.now] send in
            do throws(StravaRouteFetchError) {
                let refreshed = try await StravaRouteCache.fetch(
                    stravaRouteID: stravaRouteID, name: nil, fallbackName: summary.name,
                    strava: strava, persistence: persistenceClient, now: now
                )
                guard let detail = try? await persistenceClient.fetchRoute(refreshed.id) else { return }
                let profile = RouteGeometry.elevationProfile(detail.coordinates, sampleCount: Self.elevationProfileSampleCount)
                await send(.stravaRouteRefreshed(refreshed, coordinates: detail.coordinates, elevationProfile: profile))
            } catch .gone {
                await send(.stravaRouteGone)
            } catch {
                // Logged in StravaRouteCache; the cached copy stays, unless it's expired.
                if expired { await send(.expiredStravaRouteUnavailable) }
            }
        }
    }
}

extension RouteDetailFeature {
    /// Samples the wind along the route once this appearance's forecast and rides have both
    /// landed (#561): the forecast for a ride starting now, at the speed that rides it in the
    /// estimate from its own rides, as the hourly strip assumes (not S05.1's, which falls back to
    /// the rider's recent riding). The forecast at the start is the first sample, so a
    /// route costs one request fewer than it has samples.
    /// Writes the Weather section's paragraph (#651) for the strip's hours and the wind's shares,
    /// once they have both landed: the wind waits on the forecast, so its arrival is the moment
    /// the section is complete. The previous paragraph goes at once, since it was about the
    /// previous forecast, and a write still in flight is replaced. Not stored: the next
    /// appearance fetches a new forecast. Nothing on a device that can't run the model.
    private func writeWeatherNarrative(_ state: inout State) -> Effect<Action> {
        guard weatherNarrativeClient.isAvailable() else { return .none }
        state.weatherNarrative = nil
        let samples = state.forecastHours(at: date.now).compactMap(RideWeatherSample.init)
        guard let input = WeatherNarrativeInput(
            summary: RideWeatherSummary(samples: samples, exposure: state.windExposure), tense: .forecast
        ) else { return .cancel(id: CancelID.weatherNarrative) }
        return .run { [weatherNarrativeClient] send in
            do {
                await send(.weatherNarrativeWritten(try await weatherNarrativeClient.narrate(input)))
            } catch {
                logger.error("route weather narrative failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        .cancellable(id: CancelID.weatherNarrative, cancelInFlight: true)
    }

    private func loadWind(_ state: inout State) -> Effect<Action> {
        guard state.hasFreshForecast, state.hasFreshRides,
              case let .loaded(forecast) = state.weather,
              let start = state.coordinates.first
        else { return .none }
        state.hasFreshForecast = false
        let estimate = RideDurationEstimate.fromRouteRides(
            routeDistanceMeters: state.summary.distanceMeters, rides: state.previousRides
        )
        let points = WindSampling.points(
            coordinates: state.coordinates,
            cumulative: RouteGeometry.cumulativeDistances(state.coordinates),
            isLoop: NavigationRoute.isLoop(state.coordinates),
            start: date.now,
            speedMPS: WindSampling.speedMPS(routeDistanceMeters: state.summary.distanceMeters, estimate: estimate)
        )
        let known = WindSample(coordinate: start, reading: forecast.current, distanceMeters: 0)
        return .send(.wind(.load(known: known, ahead: Array(points.dropFirst()))))
    }
}

/// S20's Weather section (#204).
enum RouteWeather: Equatable {
    case loading
    /// The app is Free (#792).
    case locked
    /// The route's start is a fixed coordinate, so unlike S05.1 there is no location permission
    /// to ask for.
    case unavailable(Unavailable)
    case loaded(AttributedForecast)

    enum Unavailable: Equatable {
        /// WeatherKit failed with no usable network: the one case the rider can fix.
        case offline
        /// Anything else: WeatherKit failed online (or the App ID lacks its App Service), or the
        /// route has no start to ask about.
        case failed
    }
}
