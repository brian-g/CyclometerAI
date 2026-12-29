import ComposableArchitecture
import Foundation

/// W10's wind map along the route being ridden (#561).
///
/// Here rather than in `RideWeatherFeature` because the timing needs the ride: the route and how far
/// along it the rider is (`NavigationFeature`), where they are, and how fast they have been riding.
extension ActiveRideFeature {
    /// How far a ride goes before its own average moving speed times the route ahead. Before it,
    /// a stop at the first light would put the rider hours behind; S05.1's estimate stands in.
    static let routeWindOwnSpeedMeters = 5_000.0

    private enum RouteWindCancelID { case estimate }

    /// The route whose points may be sent to WeatherKit: the one being ridden, but never a Strava
    /// route (PRD §8.12, OQ-S4), whose ride has the rider's own forecast and nothing along it. None
    /// while Free, whose ride makes no requests (#792).
    static func weatherRoute(_ state: State) -> NavigationRoute? {
        guard state.hasFullAccess, let route = state.navigation.activeRoute, !route.isStravaRoute
        else { return nil }
        return route
    }

    /// The sheet's opening samples the route ahead, unless a sampling began within
    /// `RideWeatherFeature.refreshInterval`. Nothing to do on a free ride, before the first fix,
    /// or with no forecast to be the first sample.
    func openWeatherSheet(_ state: inout State) -> Effect<Action> {
        let now = date.now
        guard Self.weatherRoute(state) != nil, state.coordinate != nil,
              state.weather.forecast(at: now) != nil,
              !state.weather.routeWind.isFresh(at: now)
        else { return .none }
        if let speedMPS = Self.ownSpeedMPS(state) {
            return loadRouteWind(&state, speedMPS: speedMPS)
        }
        guard let routeID = state.route?.id else {
            return loadRouteWind(&state, estimate: nil)
        }
        return .run { send in
            // A failed read is no estimate: the route is timed by the default ride window.
            await send(.routeWindEstimated(try? await persistenceClient.rideEstimate(forRoute: routeID)))
        }
        .cancellable(id: RouteWindCancelID.estimate, cancelInFlight: true)
    }

    /// Before `routeWindOwnSpeedMeters`: the route ridden in its estimate, as S05.1 and S20 assume.
    func loadRouteWind(_ state: inout State, estimate: TimeInterval?) -> Effect<Action> {
        guard let route = Self.weatherRoute(state) else { return .none }
        return loadRouteWind(
            &state,
            speedMPS: WindSampling.speedMPS(routeDistanceMeters: route.totalDistanceMeters, estimate: estimate)
        )
    }

    /// Samples the route from where the rider is to the finish, each point timed at `speedMPS` from
    /// now. W10's own reading, where the rider is, is the first sample, so only the points ahead
    /// cost requests.
    private func loadRouteWind(_ state: inout State, speedMPS: Double) -> Effect<Action> {
        let now = date.now
        guard let route = Self.weatherRoute(state), let coordinate = state.coordinate,
              let forecast = state.weather.forecast(at: now)
        else { return .none }
        let rider = RouteCoordinate(latitude: coordinate.latitude, longitude: coordinate.longitude, elevationMeters: nil)
        let points = WindSampling.points(
            coordinates: route.coordinates,
            cumulative: route.cumulativeDistances,
            fromMeters: Self.routeAheadProgressMeters(
                of: rider, on: route, navigation: state.navigation, course: state.weather.course
            ),
            isLoop: route.isLoop,
            start: now,
            speedMPS: speedMPS
        )
        let known = WindSample(coordinate: rider, reading: forecast.current)
        return .send(.weather(.routeWind(.load(known: known, ahead: Array(points.dropFirst())))))
    }

    /// The ride's own average moving speed, once it has gone `routeWindOwnSpeedMeters`; nil before,
    /// when the route's estimate stands in. The wind map and rain along the route (#152) time the
    /// route ahead by it.
    static func ownSpeedMPS(_ state: State) -> Double? {
        state.distanceMeters >= routeWindOwnSpeedMeters && state.averageSpeedMPS > 0 ? state.averageSpeedMPS : nil
    }

    /// How far along `route` the rider is, where the route ahead starts: navigation's match while it
    /// follows the route, else the rider projected onto it. With turn-by-turn off nothing is matched,
    /// and `progressMeters` is nil or a stale restored value: the route's start would have the map
    /// ask about, and time as still ahead, ground the rider has already ridden. The course keeps a
    /// rider on the way back of an out-and-back off the way out.
    static func routeAheadProgressMeters(
        of rider: RouteCoordinate, on route: NavigationRoute,
        navigation: NavigationFeature.State, course: Double?
    ) -> Double {
        if navigation.isFollowingRoute, let progress = navigation.progressMeters { return progress }
        let nearest = RouteGeometry.candidates(
            of: rider, onto: route.coordinates, cumulative: route.cumulativeDistances, heading: course
        ).min { $0.offsetMeters < $1.offsetMeters }
            ?? RouteGeometry.projection(of: rider, onto: route.coordinates, cumulative: route.cumulativeDistances)
        return nearest?.distanceAlongRouteMeters ?? 0
    }
}
