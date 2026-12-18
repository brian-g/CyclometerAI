import Testing
import Foundation
import ComposableArchitecture
@testable import Cyclometer

/// S19 → S20: the Routes tab's detail column and the stack over it (#195, #747).
///
/// A row's selection opens that route's own `RouteDetailFeature.State` as the column's root. S20's
/// links push onto the stack over it: one screen per ride or route, each its own state.
@MainActor
@Suite("RoutesFeature — route detail")
struct RoutesNavigationTests {

    /// "Summit Climb": elevation on every point.
    private static let route = RouteSummary.previewRoutes[1]

    /// Same in-memory `@Shared` idiom as `RoutesFeatureTests.makeStore`.
    private func makeStore(persistenceClient: PersistenceClient = .mock(),
                           routes: [RouteSummary] = [route]) -> TestStoreOf<RoutesFeature> {
        let storage = FileStorage.inMemory
        return withDependencies {
            $0.defaultFileStorage = storage
        } operation: {
            var state = RoutesFeature.State()
            state.routes = routes
            return TestStore(initialState: state) {
                RoutesFeature()
            } withDependencies: {
                $0.persistenceClient = persistenceClient
                $0.defaultFileStorage = storage
                // A pushed S20 fetches the weather at the route's start (#204), dated by the clock.
                $0.date = .constant(WeatherReading.fixtureNow)
            }
        }
    }

    @Test("a picked route opens S20, which loads its geometry and its rides")
    func aPickedRouteLoadsInTheDetail() async {
        let route = Self.route
        let detail = RouteDetail.previewRouteDetails[route.id]!
        let store = makeStore(persistenceClient: .mock(
            routeDetails: RouteDetail.previewRouteDetails,
            ridesByRoute: [route.id: RouteRideSummary.previewRides]
        ))
        // The two reads are merged, so their arrival order is the scheduler's; the settled state
        // is what is asserted.
        store.exhaustivity = .off

        await store.send(.selectionChanged(route.id))
        await store.send(.detail(.presented(.task)))
        await store.finish()
        // `finish()` lets the reads land; skipping is what applies them (`RouteDetailFeatureTests`).
        await store.skipReceivedActions()

        let opened = store.state.detail
        #expect(opened?.summary == route)
        #expect(opened?.coordinates == detail.coordinates)
        #expect(opened?.previousRides == RouteRideSummary.previewRides)
    }

    @Test("Use This Route leaves as the Routes feature's own delegate action, from the detail or the stack",
          arguments: [true, false])
    func useRouteBubblesOut(fromDetail: Bool) async {
        let route = Self.route
        let store = makeStore()

        await store.send(.selectionChanged(route.id)) {
            $0.detail = RouteDetailFeature.State(summary: route)
        }
        if fromDetail {
            await store.send(.detail(.presented(.useRouteButtonTapped)))
            await store.receive(\.detail.presented.delegate.useRoute, route.reference)
        } else {
            // S20 again, from its own S15's Route row.
            await store.send(.path(.push(id: 0, state: .route(RouteDetailFeature.State(summary: route))))) {
                $0.path[id: 0] = .route(RouteDetailFeature.State(summary: route))
            }
            await store.send(.path(.element(id: 0, action: .route(.useRouteButtonTapped))))
            await store.receive(\.path[id: 0].route.delegate.useRoute, route.reference)
        }
        await store.receive(\.delegate.useRoute, route.reference)
    }

    // MARK: Detail column (#747)

    @Test("Picking another route replaces the detail and what was pushed over it; nil goes back to the list")
    func selectionReplacesTheDetail() async {
        let route = Self.route
        let other = RouteSummary.previewRoutes[0]
        let ride = RideListSummary(RouteRideSummary.previewRides[0])
        let store = makeStore(routes: [route, other])

        await store.send(.selectionChanged(route.id)) {
            $0.detail = RouteDetailFeature.State(summary: route)
        }
        await store.send(.path(.push(id: 0, state: .ride(RideDetailFeature.State(summary: ride))))) {
            $0.path[id: 0] = .ride(RideDetailFeature.State(summary: ride))
        }
        await store.send(.selectionChanged(other.id)) {
            $0.detail = RouteDetailFeature.State(summary: other)
            $0.path.removeAll()
        }
        await store.send(.selectionChanged(nil)) {
            $0.detail = nil
        }
    }

    @Test("Deleting the open route closes it and what was pushed over it")
    func deletingClosesTheRoutesScreens() async {
        let route = Self.route
        let ride = RideListSummary(RouteRideSummary.previewRides[0])
        let store = makeStore()
        store.exhaustivity = .off

        await store.send(.selectionChanged(route.id))
        await store.send(.path(.push(id: 0, state: .ride(RideDetailFeature.State(summary: ride)))))
        await store.send(.deleteButtonTapped(route.id))
        #expect(store.state.detail == nil)
        #expect(store.state.path.isEmpty)
        await store.finish()
    }

    /// S20 closes itself when its Strava route is gone (#634). In the detail column, what its links
    /// pushed goes with it.
    @Test("An S20 that dismisses itself from the detail takes the stack over it along")
    func detailDismissClearsTheStack() async {
        let route = Self.route
        let ride = RideListSummary(RouteRideSummary.previewRides[0])
        let store = makeStore()

        await store.send(.selectionChanged(route.id)) {
            $0.detail = RouteDetailFeature.State(summary: route)
        }
        await store.send(.path(.push(id: 0, state: .ride(RideDetailFeature.State(summary: ride))))) {
            $0.path[id: 0] = .ride(RideDetailFeature.State(summary: ride))
        }
        await store.send(.detail(.dismiss)) {
            $0.detail = nil
            $0.path.removeAll()
        }
    }

    // MARK: S20 → S15 (#426)

    @Test("a Previous Rides row opens S15 on that ride, under its own title")
    func aPreviousRideSeedsRideDetail() {
        var ride = RouteRideSummary.previewRides[0]
        ride.title = "Saturday Climb"

        let summary = RideListSummary(ride)

        #expect(summary == RideListSummary(id: ride.rideId, title: "Saturday Climb", startedAt: ride.startedAt,
                                           distanceMeters: ride.distanceMeters, durationSeconds: ride.durationSeconds))
    }

    @Test("a ride opened from S20 is pushed over it and loads that ride")
    func aRideOpenedFromRouteDetailLoadsThroughTheStack() async {
        let route = Self.route
        let ride = RideListSummary(RouteRideSummary.previewRides[0])
        let stats = RideStats(averageSpeedMPS: 6, maxSpeedMPS: 11, routeId: route.id, routeName: route.name)
        let store = makeStore(persistenceClient: .mock(rideStats: [ride.id: stats], routes: [route]))
        // S15's Health read estimates max HR from age on this date.
        store.dependencies.date = .constant(Date(timeIntervalSince1970: 1_750_000_000))
        store.exhaustivity = .off

        await store.send(.selectionChanged(route.id))
        await store.send(.path(.push(id: 0, state: .ride(RideDetailFeature.State(summary: ride)))))
        await store.send(.path(.element(id: 0, action: .ride(.task))))
        await store.finish()
        await store.skipReceivedActions()

        #expect(store.state.path[id: 0, case: \.ride]?.summary == ride)
        #expect(store.state.path[id: 0, case: \.ride]?.stats == stats)
        #expect(store.state.path[id: 0, case: \.ride]?.route == route)
    }

    // MARK: S15 Edit (#538)

    /// S20 reads its Previous Rides back when it reappears. S14 is on the other tab, so the edit
    /// leaves this one for `AppFeature` to reload it.
    @Test("an edit saved in an S15 over the Routes tab's S20 tells AppFeature")
    func rideEditedBubblesOut() async throws {
        let ride = RouteRideSummary.previewRides[0]
        var routeState = RouteDetailFeature.State(summary: Self.route)
        routeState.previousRides = RouteRideSummary.previewRides
        var state = RoutesFeature.State()
        state.detail = routeState
        state.path.append(.ride(RideDetailFeature.State(summary: RideListSummary(ride))))
        let storage = FileStorage.inMemory
        let store = withDependencies {
            $0.defaultFileStorage = storage
        } operation: {
            TestStore(initialState: state) {
                RoutesFeature()
            } withDependencies: {
                $0.defaultFileStorage = storage
            }
        }

        let stackID = try #require(store.state.path.ids.first)
        await store.send(.path(.element(id: stackID, action: .ride(.delegate(.rideEdited(id: ride.rideId, title: "Hill Loop", notes: ""))))))
        await store.receive(\.delegate.rideEdited)
    }
}
