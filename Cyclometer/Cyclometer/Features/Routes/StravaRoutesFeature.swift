import ComposableArchitecture
import Foundation
import os

private let logger = Logger.cyclometer(.routes)

/// S19's Strava tab (#634, UX.md §S19): the rider's Strava ride routes, newest first, 30 a page.
///
/// Strava routes are browsed, never imported (PRD §8.12, Strava API Policy §6.2). The list is held
/// in memory only, and refetched when the tab is shown more than a day after its last read.
/// Opening a route fetches its GPX into a cached `Route` row (`StravaRouteCache`), which S20, the
/// map and navigation read like any other; the seven-day sweep in `AppFeature` deletes it.
///
/// The tab filters by distance and gain as the Local tab does, on its own `RouteFilter` and a
/// domain from the routes read so far. Strava can't filter the list itself, so while a filter is
/// on, the tab reads on to the last page: a match on a page not yet read would otherwise be
/// missing without a word.
///
/// A cached route is deleted as gone from Strava only when its own fetch answers 404, or when the
/// list has been read to its last page without it: the list is paged, so a route missing from a
/// partial read stays (TCA.md §4.15). When the list can't be read, the tab shows the cached rows,
/// which open offline.
@Reducer
struct StravaRoutesFeature {
    @ObservableState
    struct State: Equatable {
        @Shared(.appPreferences) var preferences

        /// Strava's ride routes in its own order (newest first), as read this session.
        var rows: [StravaRouteSummary] = []
        /// The cached routes, by Strava id: which rows open offline, and the fallback list.
        var cached: [String: RouteSummary] = [:]
        /// The next page to read; 1 until the first page lands.
        var nextPage = 1
        /// A page shorter than `StravaConfig.routesPerPage` came back: there's nothing after it.
        var reachedEnd = false
        /// Every route id this read has returned, runs included, from page 1 on: what decides,
        /// once the read reaches the end, which cached routes Strava no longer has.
        var seenIDs: Set<String> = []
        /// When page 1 was last read. Shown more than a day later, the list is read again.
        var listFetchedAt: Date?
        /// The account page 1 was last read with, when known. A reconnect that grants `read_all`
        /// (the footer's own advice) or brings another athlete reads the list again on the next
        /// show, rather than keeping the old one for up to a day.
        var listAccount: ConnectedService?
        var load: Load = .idle
        /// The latest read failed and none has succeeded since. Unlike `load`, it stays set while
        /// Try Again or a pull to refresh runs, so the list it shows (the cached routes, when
        /// none of Strava's are held) stays on screen with its refresh control rather than giving
        /// way to the first-load spinner, which would cancel that refresh mid-read.
        var lastReadFailed = false
        /// Row thumbnails, drawn in memory from each route's summary polyline as rows appear.
        var thumbnails: [String: MapThumbnail] = [:]
        /// The route whose GPX is being fetched, which shows a spinner on its row and holds
        /// other taps.
        var opening: String?
        /// `opening`, when it came from another app's share sheet (#678): its 404 names `read_all`.
        var openingSharedRoute: String?
        @Presents var alert: AlertState<Action.Alert>?
        /// The tab's own distance and gain filter; the Local tab's is the library's.
        var filter = RouteFilter()
        var isFilterSheetPresented = false

        var unitSystem: UnitSystem { preferences.preferredUnit }

        /// Without `read_all`, Strava lists public routes only, and a footer says so.
        var isMissingPrivateRoutes: Bool {
            guard let account = preferences.stravaAccount else { return false }
            return !account.grantedScopes.contains(StravaConfig.privateDataScope)
        }

        /// Every route the tab holds: Strava's rows, or, when the list couldn't be read and none
        /// are held, the cached routes, which open offline. `filteredItems` is what it lists.
        var items: [Item] {
            if !rows.isEmpty || !lastReadFailed {
                return rows.map(Item.init)
            }
            return cached.values
                .sorted { ($0.stravaFetchedAt ?? .distantPast) > ($1.stravaFetchedAt ?? .distantPast) }
                .compactMap(Item.init)
        }

        /// What the tab lists: `items` through the filter.
        var filteredItems: [Item] {
            guard !filter.isEmpty else { return items }
            return items.filter { filter.matches(distanceMeters: $0.distanceMeters, elevationGainMeters: $0.elevationGainMeters) }
        }

        /// The sliders' travel, from the routes held so far. Nil with none, which hides the
        /// filter button.
        var filterDomain: RouteFilterDomain? {
            let items = items
            return RouteFilterDomain.from(distances: items.map(\.distanceMeters),
                                          elevationGains: items.compactMap(\.elevationGainMeters))
        }

        var isFiltered: Bool { !filter.isEmpty }

        /// The empty state: the whole list read, and no ride routes in it.
        var isEmpty: Bool { reachedEnd && rows.isEmpty && load == .idle }

        /// Filtered down to nothing, with nothing left to read that could match.
        var hasNoMatches: Bool {
            isFiltered && !items.isEmpty && filteredItems.isEmpty && load != .loading
        }
    }

    enum Load: Equatable {
        case idle
        case loading
        /// The last read failed: offline, a 429, a 5xx. The footer offers Try Again.
        case failed
    }

    /// One row of the tab, from Strava's list or a cached route.
    struct Item: Equatable, Identifiable {
        var id: String
        var name: String
        var distanceMeters: Double
        var elevationGainMeters: Double?

        init(_ summary: StravaRouteSummary) {
            id = summary.routeID
            name = summary.name
            distanceMeters = summary.distanceMeters
            elevationGainMeters = summary.elevationGainMeters
        }

        init?(_ cached: RouteSummary) {
            guard let stravaRouteID = cached.stravaRouteID else { return nil }
            id = stravaRouteID
            name = cached.name
            distanceMeters = cached.distanceMeters
            elevationGainMeters = cached.elevationGainMeters
        }
    }

    /// A list read that failed. The cause is logged; the rider sees one footer for all of them.
    struct ListFailure: Error, Equatable {}

    enum Action: Equatable {
        /// The tab appeared.
        case task
        /// Pull to refresh: page 1 again, whatever its age.
        case refresh
        case retryButtonTapped
        case pageResponse(page: Int, Result<[StravaRouteSummary], ListFailure>, fetchedAt: Date)
        case cachedLoaded([RouteSummary])
        case rowAppeared(String)
        case thumbnailRendered(String, MapThumbnailImages?)
        case rowTapped(String)
        /// A route shared from another app (#678), which the tab may never have listed.
        case openSharedRoute(stravaRouteID: String)
        /// The cache, read for a shared route before it opens. Nil when the read failed: the
        /// copies already held stay, as after a failed `loadCached`.
        case sharedRouteCacheRead(stravaRouteID: String, [RouteSummary]?)
        case routeFetched(String, Result<RouteSummary, StravaRouteFetchError>)
        /// S20 found a route gone from Strava (404) and deleted it: drop its row.
        case routeGone(stravaRouteID: String)
        case filterButtonTapped
        case filterSheetPresentationChanged(Bool)
        case distanceFilterChanged(ClosedRange<Double>)
        case elevationGainFilterChanged(Double)
        case distanceFilterCleared
        case elevationGainFilterCleared
        case allFiltersCleared
        case alert(PresentationAction<Alert>)
        case delegate(Delegate)

        enum Alert: Equatable {}

        @CasePathable
        enum Delegate: Equatable {
            /// A cached route to push S20 for.
            case open(RouteSummary)
        }
    }

    enum CancelID: CaseIterable {
        case list
        /// Opening a row: its GPX fetch and save.
        case open
        /// Reads of the cache, and the end-of-list cleanup.
        case cache
    }

    @Dependency(\.strava) var strava
    @Dependency(\.persistenceClient) var persistenceClient
    @Dependency(\.date) var date

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .task:
                // Reconnected since the list was read: never show another athlete's routes, nor a
                // list read without a scope the rider has since granted. A read still running
                // for the old account is replaced (`cancelInFlight`).
                let isReconnected = state.listAccount.map { $0 != state.preferences.stravaAccount } ?? false
                if isReconnected {
                    state.rows = []
                    state.thumbnails = [:]
                    state.listFetchedAt = nil
                }
                let isStale = state.listFetchedAt.map { StravaCachePolicy.needsRefresh(fetchedAt: $0, now: date.now) } ?? true
                guard isReconnected || (isStale && state.load != .loading) else { return loadCached() }
                return .merge(loadCached(), loadPage(1, &state))

            case .refresh:
                return .merge(loadCached(), loadPage(1, &state))

            case .retryButtonTapped:
                // `nextPage` is the page that failed: a failed page 1 reset it (`loadPage`), so a
                // read that restarted at the top restarts there again.
                return .merge(loadCached(), loadPage(state.nextPage, &state))

            case let .pageResponse(page, .success(routes), fetchedAt):
                state.load = .idle
                state.lastReadFailed = false
                let domainBefore = state.filterDomain
                let rides = routes.filter { $0.type == StravaRouteSummary.rideType }
                let added: Int
                if page == 1 {
                    state.rows = rides
                    added = rides.count
                    state.seenIDs = Set(routes.map(\.routeID))
                    state.listFetchedAt = fetchedAt
                } else {
                    let held = Set(state.rows.map(\.routeID))
                    let new = rides.filter { !held.contains($0.routeID) }
                    state.rows += new
                    added = new.count
                    state.seenIDs.formUnion(routes.map(\.routeID))
                }
                state.nextPage = page + 1
                state.reachedEnd = routes.count < StravaConfig.routesPerPage
                Self.carryFilter(&state, from: domainBefore)
                guard state.reachedEnd else {
                    // A page with no new ride (runs only) brings no new last row to appear and
                    // ask for the next one: read on, or the list stalls, on a spinner for good
                    // when the rider's latest 30 routes are all runs.
                    if added == 0 { return loadPage(state.nextPage, &state) }
                    return readOnIfFiltered(&state)
                }
                // Read from page 1 to the end: a cached route Strava didn't list is gone there.
                let kept = state.seenIDs
                return .run { [persistenceClient] send in
                    do {
                        try await persistenceClient.deleteStravaRoutesNotIn(kept)
                        await send(.cachedLoaded(try await persistenceClient.fetchStravaRoutes()))
                    } catch {
                        logger.error("Strava routes cleanup failed: \(error.localizedDescription, privacy: .public)")
                    }
                }
                .cancellable(id: CancelID.cache)

            case .pageResponse(_, .failure, _):
                state.load = .failed
                state.lastReadFailed = true
                return .none

            case .cachedLoaded(let routes):
                state.cached = Self.unexpired(routes, now: date.now)
                return .none

            case .rowAppeared(let id):
                var effects: [Effect<Action>] = []
                // The last row asks for the next page, unless the end is known or a read is
                // already running or has just failed (the footer's Try Again retries).
                if id == state.rows.last?.routeID, !state.reachedEnd, state.load == .idle {
                    effects.append(loadPage(state.nextPage, &state))
                }
                // No entry draws the placeholder, as `.missing` would, but leaves the row free to
                // try again: a cached row shown offline has no line until Strava's list lands,
                // and a render that failed offline can succeed once back online.
                if state.thumbnails[id] == nil,
                   let polyline = state.rows.first(where: { $0.routeID == id })?.summaryPolyline {
                    state.thumbnails[id] = .loading
                    effects.append(.run { send in
                        await send(.thumbnailRendered(id, await RouteMapThumbnail.stravaImages(summaryPolyline: polyline)))
                    })
                }
                return .merge(effects)

            case let .thumbnailRendered(id, images):
                // The row may have been dropped, or the tab reset, while its image rendered.
                guard state.thumbnails[id] == .loading else { return .none }
                state.thumbnails[id] = images.map(MapThumbnail.loaded)
                return .none

            case .rowTapped(let id):
                guard state.opening == nil else { return .none }
                return open(id, &state)

            case .openSharedRoute(let id):
                // The tab may never have appeared, so the cache is read first: a fresh copy opens
                // without a fetch, and an unexpired one offline, as a row's does. It replaces a row
                // still opening: the rider has since chosen this route in another app.
                state.opening = id
                state.openingSharedRoute = id
                return .run { [persistenceClient] send in
                    let cached: [RouteSummary]?
                    do {
                        cached = try await persistenceClient.fetchStravaRoutes()
                    } catch {
                        logger.error("fetchStravaRoutes failed: \(error.localizedDescription, privacy: .public)")
                        cached = nil
                    }
                    await send(.sharedRouteCacheRead(stravaRouteID: id, cached))
                }
                .cancellable(id: CancelID.open, cancelInFlight: true)

            case let .sharedRouteCacheRead(id, routes):
                if let routes { state.cached = Self.unexpired(routes, now: date.now) }
                state.opening = nil
                let opened = open(id, &state)
                // A fresh cached copy opened without a fetch, so no `routeFetched` will clear it.
                if state.opening == nil { state.openingSharedRoute = nil }
                return opened

            case let .routeFetched(id, .success(route)):
                state.opening = nil
                state.openingSharedRoute = nil
                state.cached[id] = route
                return .send(.delegate(.open(route)))

            case .routeFetched(let id, .failure(.gone)):
                let isShared = state.openingSharedRoute == id
                state.opening = nil
                state.openingSharedRoute = nil
                Self.drop(id, from: &state)
                // Strava answers 404 for a private route without `read_all` as for a deleted one.
                // Only a shared route can be private here (#678): without `read_all` the list
                // holds public routes only, so a row's 404 means it was deleted.
                state.alert = isShared && state.isMissingPrivateRoutes
                    ? Self.alert("Can't Open Route", Self.privateRoutesMessage)
                    : Self.alert("Route Not on Strava", "This route was deleted on Strava, or is private.")
                return .none

            case .routeFetched(let id, .failure(.failed)):
                state.opening = nil
                state.openingSharedRoute = nil
                // Offline, a cached copy still opens until it expires (PRD §8.12). Checked here
                // too: `cached` was read when the tab appeared, and may have aged past it since.
                if let cached = state.cached[id], let fetchedAt = cached.stravaFetchedAt,
                   !StravaCachePolicy.isExpired(fetchedAt: fetchedAt, now: date.now) {
                    return .send(.delegate(.open(cached)))
                }
                state.alert = Self.alert("Couldn't Reach Strava", "Check your connection and try again.")
                return .none

            case .routeGone(let id):
                Self.drop(id, from: &state)
                return .none

            case .filterButtonTapped:
                state.isFilterSheetPresented = true
                return .none

            case .filterSheetPresentationChanged(let isPresented):
                state.isFilterSheetPresented = isPresented
                return .none

            case .distanceFilterChanged(let range):
                state.filter.distanceMeters = range
                Self.normalizeFilter(&state)
                return readOnIfFiltered(&state)

            case .elevationGainFilterChanged(let maximum):
                state.filter.maxElevationGainMeters = maximum
                Self.normalizeFilter(&state)
                return readOnIfFiltered(&state)

            case .distanceFilterCleared:
                state.filter.distanceMeters = nil
                return .none

            case .elevationGainFilterCleared:
                state.filter.maxElevationGainMeters = nil
                return .none

            case .allFiltersCleared:
                state.filter = RouteFilter()
                return .none

            case .alert, .delegate:
                return .none
            }
        }
        .ifLet(\.$alert, action: \.alert)
    }

    /// Reads one page. Page 1 starts the read over, so the end-of-list cleanup only ever
    /// compares against a read that began at the top: `nextPage` goes back to 1 with it, so a
    /// retry after a failed page 1 doesn't resume the earlier read with `seenIDs` emptied.
    private func loadPage(_ page: Int, _ state: inout State) -> Effect<Action> {
        state.load = .loading
        if page == 1 {
            state.seenIDs = []
            state.reachedEnd = false
            state.nextPage = 1
            state.listAccount = state.preferences.stravaAccount
        }
        return .run { [strava, date] send in
            do {
                let routes = try await strava.routes(page)
                await send(.pageResponse(page: page, .success(routes), fetchedAt: date.now))
            } catch {
                logger.error("Strava routes page \(page, privacy: .public) failed: \(String(describing: error), privacy: .public)")
                await send(.pageResponse(page: page, .failure(ListFailure()), fetchedAt: date.now))
            }
        }
        .cancellable(id: CancelID.list, cancelInFlight: true)
    }

    /// With a filter on, the next page, until the last: Strava can't filter its list, so only
    /// the whole of it can say what matches. Not while a read runs, nor after one failed: the
    /// footer's Try Again goes on from there.
    private func readOnIfFiltered(_ state: inout State) -> Effect<Action> {
        guard state.isFiltered, !state.reachedEnd, state.load == .idle, !state.rows.isEmpty else { return .none }
        return loadPage(state.nextPage, &state)
    }

    /// Clamp the filter into the domain of the routes now held, and drop anything covering all
    /// of it, as the Local tab does whenever its routes change. With `previous`, the domain
    /// before a page landed, a thumb at an end of it stays at the end (`carrying`).
    private static func normalizeFilter(_ state: inout State, from previous: RouteFilterDomain? = nil) {
        guard let domain = state.filterDomain else {
            state.filter = RouteFilter()
            return
        }
        state.filter = previous.map { domain.carrying(state.filter, from: $0) } ?? domain.normalizing(state.filter)
    }

    /// The filter after a page landed. A thumb at an end of `previous` follows the domain to its
    /// new end at once; the clamp and the drop to nil wait for the last page. Mid-read the domain
    /// spans only the pages read so far (page 1 of a refresh can be far narrower than what the
    /// rider filtered), and clamping to it would drop a bound the next pages bring back in range.
    private static func carryFilter(_ state: inout State, from previous: RouteFilterDomain?) {
        if state.reachedEnd {
            normalizeFilter(&state, from: previous)
        } else if let domain = state.filterDomain {
            state.filter = domain.carryingEnds(state.filter, from: previous)
        }
    }

    /// Opens a route: a cached copy fetched within the day at once, otherwise its GPX from
    /// Strava, whose answer arrives as `routeFetched`.
    private func open(_ id: String, _ state: inout State) -> Effect<Action> {
        if let cached = state.cached[id], let fetchedAt = cached.stravaFetchedAt,
           !StravaCachePolicy.needsRefresh(fetchedAt: fetchedAt, now: date.now) {
            return .send(.delegate(.open(cached)))
        }
        state.opening = id
        let name = state.rows.first { $0.routeID == id }?.name
        let fallbackName = state.cached[id]?.name
        return .run { [strava, persistenceClient, now = date.now] send in
            do throws(StravaRouteFetchError) {
                let route = try await StravaRouteCache.fetch(
                    stravaRouteID: id, name: name, fallbackName: fallbackName,
                    strava: strava, persistence: persistenceClient, now: now
                )
                await send(.routeFetched(id, .success(route)))
            } catch {
                await send(.routeFetched(id, .failure(error)))
            }
        }
        .cancellable(id: CancelID.open)
    }

    /// The cached routes by Strava id. Past seven days a copy is never shown, even before the
    /// sweep in `AppFeature` deletes it (PRD §8.12): the app can stay active across that boundary.
    private static func unexpired(_ routes: [RouteSummary], now: Date) -> [String: RouteSummary] {
        Dictionary(
            routes.compactMap { route in
                guard let stravaRouteID = route.stravaRouteID, let fetchedAt = route.stravaFetchedAt,
                      !StravaCachePolicy.isExpired(fetchedAt: fetchedAt, now: now)
                else { return nil }
                return (stravaRouteID, route)
            },
            uniquingKeysWith: { first, _ in first }
        )
    }

    /// Without `read_all`: S19's footer, and the alert when such a route won't open.
    static let privateRoutesMessage = "Private routes need permission to view them. Reconnect Strava in Settings to allow it."

    private func loadCached() -> Effect<Action> {
        .run { [persistenceClient] send in
            do {
                await send(.cachedLoaded(try await persistenceClient.fetchStravaRoutes()))
            } catch {
                logger.error("fetchStravaRoutes failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        .cancellable(id: CancelID.cache)
    }

    /// Strava's account went (disconnect, a refused refresh), for whichever screen holds a tab:
    /// S19 and S05.2 (#636). The list read from Strava is Strava data too: it goes with the
    /// account, as the cached routes do (PRD §8.12), and a reconnect reads it afresh. Its reads
    /// stop too, so a route being opened neither lands in the cleared cache nor reaches the parent.
    static func reset<ParentAction>(_ state: inout State) -> Effect<ParentAction> {
        state = State()
        return .merge(CancelID.allCases.map { .cancel(id: $0) })
    }

    private static func drop(_ id: String, from state: inout State) {
        state.rows.removeAll { $0.routeID == id }
        state.cached[id] = nil
        state.thumbnails[id] = nil
    }

    private static func alert(_ title: String, _ message: String) -> AlertState<Action.Alert> {
        AlertState {
            TextState(title)
        } actions: {
            ButtonState(role: .cancel) { TextState("OK") }
        } message: {
            TextState(message)
        }
    }
}
