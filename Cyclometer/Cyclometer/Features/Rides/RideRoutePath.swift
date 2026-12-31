import ComposableArchitecture
import SwiftUI

/// What the Rides and Routes tabs can push: S15 and S20, on either stack (#426).
///
/// One type for both tabs because each detail screen links to the other. S20's Previous Rides
/// rows open S15, and S15's Route row opens S20. TCA's `NavigationLink(state:)` reports an issue
/// unless the link's state type is the enclosing stack's element type, so a link built inside
/// `RouteDetailList` can only push on a stack of the same type whichever tab it is shown in.
@Reducer
enum RideRoutePath {
    case ride(RideDetailFeature)
    case route(RouteDetailFeature)
}

extension RideRoutePath.State: Equatable {}

extension RideRoutePath.State {
    /// The ride an S15 shows, for closing it when the ride is deleted (#747).
    var rideID: UUID? {
        guard case let .ride(ride) = self else { return nil }
        return ride.summary.id
    }

    /// The route an S20 shows, for closing it when the route is deleted (#747).
    var routeID: UUID? {
        guard case let .route(route) = self else { return nil }
        return route.summary.id
    }

    /// An S20 on one of Strava's routes, which the unlock includes (#667).
    var isStravaRoute: Bool {
        guard case let .route(route) = self else { return false }
        return route.summary.isStravaRoute
    }

    var hasUnfinishedPresentation: Bool {
        guard case let .ride(ride) = self else { return false }
        return ride.hasUnfinishedPresentation
    }

    /// See `AppFeature.State.hasBusyTabPaywall`.
    var hasBusyPaywall: Bool {
        switch self {
        case .ride(let ride): ride.hasBusyPaywall
        case .route(let route): route.hasBusyPaywall
        }
    }

    /// S20 with its alert up. The alert's only button closes S20 (the route is gone from Strava,
    /// or its expired copy couldn't be fetched), so closing the alert alone would leave S20 on a
    /// route it can no longer show (#691).
    var isClosedWithItsAlert: Bool {
        guard case let .route(route) = self else { return false }
        return route.alert != nil
    }

    mutating func closePresentations() {
        switch self {
        case .ride(var ride):
            ride.closePresentations()
            self = .ride(ride)
        case .route(var route):
            route.closePresentations()
            self = .route(route)
        }
    }
}

extension StackState<RideRoutePath.State> {
    /// A screen on the stack holds a presentation an outside one mustn't close (#691).
    var hasUnfinishedPresentation: Bool { contains { $0.hasUnfinishedPresentation } }

    /// See `AppFeature.State.hasBusyTabPaywall`.
    var hasBusyPaywall: Bool { contains { $0.hasBusyPaywall } }

    /// Closes the first S20 on a Strava route, and whatever was pushed above it (#667).
    mutating func closeStravaRoutes() {
        if let index = firstIndex(where: \.isStravaRoute) { removeSubrange(index...) }
    }

    /// Closes what every screen on the stack has presented (#691). S20's alert goes as its OK
    /// takes it: with S20, and whatever was pushed above it.
    mutating func closePresentations() {
        if let index = firstIndex(where: \.isClosedWithItsAlert) { removeSubrange(index...) }
        for id in ids { self[id: id]?.closePresentations() }
    }
}

extension RideRoutePath.Action: Equatable {}

/// The `destination:` of both tabs' stacks.
struct RideRoutePathView: View {
    let store: StoreOf<RideRoutePath>
    /// Hides S20's Use Route while a ride records, as every tab hides Start Ride.
    var isUseRouteHidden = false

    var body: some View {
        switch store.case {
        case .ride(let rideStore):
            RideDetailView(store: rideStore)
        case .route(let routeStore):
            RouteDetailView(store: routeStore, isUseRouteHidden: isUseRouteHidden)
        }
    }
}
