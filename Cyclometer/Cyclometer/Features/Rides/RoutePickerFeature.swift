import ComposableArchitecture
import Foundation

/// S05.2 — the Route picker: which route, if any, the ride about to start follows (#196).
///
/// Source tabs (#636), as S19 has them: **Local**, the saved routes, then **Strava** while it is
/// connected, S19's own Strava tab. Choosing a Strava route that isn't cached fetches it into the
/// seven-day cache first (`StravaRoutesFeature`); nothing is imported. The picker opens on the tab
/// of the route already chosen.
///
/// Pushed on the Start sheet's own stack from its Route row. A choice goes back as a delegate and
/// `StartSheetFeature` pops, so the answer and the navigation land in one reducer pass.
///
/// A list and nothing more. Importing, filtering and the map are S19's — the Start sheet offers no
/// `fileImporter`. Nothing hangs off `onDisappear` (`tasks/lessons.md`): the read runs from `.task`
/// or a retry, and `.forEach` cancels a popped element's effects, as `.ifLet` does the whole stack's
/// when the sheet goes.
@Reducer
struct RoutePickerFeature {

    /// The library read, in the three states S05.2 draws differently (`tasks/lessons.md`, #193). One
    /// value rather than two flags, so a failure can never sit beside a stale list, and a failed read
    /// can never look like an empty library.
    enum Library: Equatable {
        case loading
        case loaded([RouteSummary])
        case failed
    }

    @ObservableState
    struct State: Equatable {
        /// Row distances follow the S12 units picker, the same read-through `RoutesFeature` does.
        @Shared(.appPreferences) var preferences

        /// The sheet's current answer, nil for a free ride — the row that carries the checkmark.
        var selection: RouteReference?

        var library: Library = .loading

        /// The rider's fix, which orders the Local list as S19's (#706). Nil when location is denied
        /// or no fix came within `fixWait`: the list is newest first.
        var riderCoordinate: Coordinate?

        /// Map thumbnails of the rows that have been on screen (#273), read as S19 reads them.
        /// Read only — rendering is S19's, after import.
        var thumbnails: [UUID: MapThumbnail] = [:]

        /// Which tab shows (#636). The control shows only while Strava is connected.
        var source: RouteSource
        /// The Strava tab: S19's, read only once the tab shows.
        var strava = StravaRoutesFeature.State()

        init(selection: RouteReference? = nil) {
            self.selection = selection
            // A Strava route opens its own tab, where its checkmark is (#636). Read from the id,
            // as nothing else on a `RouteReference` says where it came from.
            source = selection.map { StravaConfig.isRouteUUID($0.id) } == true ? .strava : .local
        }

        var unitSystem: UnitSystem { preferences.preferredUnit }

        /// S19's New badges (#706), worked out with the order.
        var newRouteIDs: Set<UUID> = []

        /// The library loaded, set in S19's order (#706).
        mutating func setLibrary(_ routes: [RouteSummary], now: Date) {
            let ordered = RouteOrder.ordered(routes, rider: riderCoordinate, now: now)
            library = .loaded(ordered)
            newRouteIDs = Set(ordered.filter { RouteOrder.isNew($0, now: now) }.map(\.id))
        }

        /// Strava's routes are part of the unlock (#667).
        @SharedReader(.entitlement) var entitlement

        /// One tab per connected service; with none, no tabs (UX.md §S05.2). While Free, Strava
        /// reads as not connected.
        var isStravaConnected: Bool { preferences.stravaAccount != nil && entitlement.hasFullAccess }

        var showsStrava: Bool { isStravaConnected && source == .strava }
    }

    enum Action: Equatable {
        case task
        case retryButtonTapped
        case routesResponse(Result<[RouteSummary], PersistenceFailure>)
        /// Before the first read's `routesResponse`, never after it (`.task`).
        case riderCoordinateResponse(Coordinate)
        /// Nil is the None button.
        case routeTapped(RouteSummary?)
        case rowAppeared(UUID)
        case thumbnailLoaded(UUID, MapThumbnailImages?)
        case sourceChanged(RouteSource)
        /// Strava's tab came or went (connect, disconnect, a refused refresh, the trial's end, an unlock).
        case stravaConnectionChanged(Bool)
        case strava(StravaRoutesFeature.Action)
        case delegate(Delegate)

        @CasePathable
        enum Delegate: Equatable {
            /// The rider's choice, nil for None, on its way to `StartSheetFeature`, which owns it.
            case routeSelected(RouteReference?)
        }
    }

    @Dependency(\.persistenceClient) var persistenceClient
    @Dependency(\.locationClient) var locationClient
    @Dependency(\.permissionsClient) var permissionsClient
    @Dependency(\.date) var date

    /// How long the list waits for the rider's fix before showing newest first (#706). CoreLocation
    /// answers at once from a fix under an hour old; this only bounds the wait for a fresh one.
    static let fixWait: Duration = .seconds(1)

    var body: some ReducerOf<Self> {
        Scope(state: \.strava, action: \.strava) {
            StravaRoutesFeature()
        }
        Reduce { state, action in
            switch action {

            case .task:
                // The rows appear once, already in their order (#706). A fix that landed after them
                // would move them under the rider's finger, and one tap here picks the route. So the
                // read waits for the fix, for `fixWait` at most, and nothing re-sorts the rows after
                // they show: no fix afterwards, and no start backfill here (S19 runs that), whose
                // re-read would reorder too.
                //
                // As S19's `.task`: status, never `request`, so the picker raises no prompt.
                return .run { [permissionsClient, locationClient, persistenceClient] send in
                    async let routes = persistenceClient.loadRoutes()
                    if await permissionsClient.status(.locationWhenInUse).isGranted,
                       let fix = await locationClient.currentCoordinateWithin(Self.fixWait) {
                        await send(.riderCoordinateResponse(fix))
                    }
                    await send(.routesResponse(await routes))
                }

            case .retryButtonTapped:
                // Back to the not-read-yet screen while the read runs, rather than leaving the failure
                // up over a read that may already be succeeding.
                state.library = .loading
                return load()

            case .routesResponse(.success(let routes)):
                state.setLibrary(routes, now: date.now)
                return .none

            case .riderCoordinateResponse(let fix):
                // Stored, not applied to rows already showing (`.task`); Try Again's read uses it.
                state.riderCoordinate = fix
                return .none

            case .routesResponse(.failure):
                state.library = .failed
                return .none

            case .routeTapped(let route):
                // Checked here as well as handed back, so the mark moves to the tapped row while the
                // pop animates rather than sitting on the old answer.
                state.selection = route?.reference
                return .send(.delegate(.routeSelected(route?.reference)))

            case .rowAppeared(let id):
                guard state.thumbnails[id] == nil else { return .none }
                state.thumbnails[id] = .loading
                return .run { [persistenceClient] send in
                    await send(.thumbnailLoaded(id, await RouteMapThumbnail.images(id, from: persistenceClient)))
                }

            case .thumbnailLoaded(let id, let images):
                state.thumbnails[id] = images.map(MapThumbnail.loaded) ?? .missing
                return .none

            case .sourceChanged(let source):
                state.source = source
                return .none

            case .stravaConnectionChanged(let isConnected):
                guard !isConnected else { return .none }
                state.source = .local
                return StravaRoutesFeature.reset(&state.strava)

            case .strava(.delegate(.open(let route))):
                // Cached by now, fetched first if it wasn't: chosen as a saved route is.
                state.selection = route.reference
                return .send(.delegate(.routeSelected(route.reference)))

            case .strava, .delegate:
                return .none
            }
        }
    }

    /// Summaries only: a row needs a name, a terrain line and a distance, never the polyline
    /// (`Route.swift:138-140`). The same read S19 makes, failure handling included.
    private func load() -> Effect<Action> {
        .run { [persistenceClient] send in
            await send(.routesResponse(await persistenceClient.loadRoutes()))
        }
    }
}
