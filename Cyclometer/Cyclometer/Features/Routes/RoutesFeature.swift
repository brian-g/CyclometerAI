import ComposableArchitecture
import Foundation
import UniformTypeIdentifiers
import os

private let logger = Logger.cyclometer(.routes)

/// S19 — the Routes tab: saved routes as a list or a map, plus GPX import from the Files app.
///
/// Everything the screen shows comes from `PersistenceClient`; nothing reads the demo data
/// the prototype was built on. Tapping a row opens S20 in the detail column (#195, #747).
///
/// Three filters narrow the list and compose: a distance range and an elevation-gain maximum
/// from the sheet (`RouteFilter`), and the map's own viewport, captured when the rider switches
/// back to the list. `routes` always holds everything the store returned — the filters are
/// applied on the way out, never by editing it.
@Reducer
struct RoutesFeature {

    @ObservableState
    struct State: Equatable {
        /// Row distances follow the S12 units picker, the same read-through
        /// `ActiveRideFeature.State.unitSystem` does.
        @Shared(.appPreferences) var preferences

        /// `RouteOrder.ordered`: routes imported in the last half hour first, then nearest start
        /// first once the rider's fix is in, newest first until then (#706). Every write goes
        /// through `orderRoutes(now:)`.
        var routes: [RouteSummary] = []

        /// The routes badged New (#706), worked out with the order, so the badge and the routes
        /// pinned first always agree. A badge clears on the first read after its half hour.
        var newRouteIDs: Set<UUID> = []

        /// False until the first read comes back. Distinguishes "nothing saved" from "not
        /// read yet" and from "the read failed" — without it the empty state claims the
        /// rider has no routes during the first frames of every launch, and again behind
        /// the read-failure alert, when the store may be full.
        var hasLoaded = false

        /// Loaded only when the map is shown, and cached after that. `RouteSummary` carries
        /// no geometry on purpose — the list reads far more often than the map does — so the
        /// polylines UX.md §S19 asks for are a second, deliberate read.
        var polylines: [UUID: [RouteCoordinate]] = [:]

        var showsMap = false
        var isImporterPresented = false
        var isImporting = false
        var isFilterSheetPresented = false

        /// The sheet's two filters. `RouteFilter` keeps the rule itself testable without a
        /// `TestStore`; this is only where the rider's current answer lives.
        var filter = RouteFilter()

        /// The viewport the map last settled on, updated as the rider pans. Not itself a
        /// filter — it becomes one only when they switch back to the list.
        var visibleMapBounds: RouteBounds?

        /// The viewport that *is* filtering the list, captured from `visibleMapBounds` on the
        /// way back to the list. Nil when the rider has not narrowed by map.
        var mapFilterBounds: RouteBounds?

        /// The viewport the rider dismissed from the chip, remembered so that returning to the
        /// map and back does not silently re-apply it. Without it the map re-opens on the same
        /// region, reports it, and the next switch to the list captures exactly the filter that
        /// was just cleared — the chip would look like it had done nothing.
        var dismissedMapBounds: RouteBounds?

        /// Which store failed to open at launch (#206). Routes live in the history store, so
        /// S19 is replaced, as S14 is, when that one did.
        @SharedReader(.persistentStoreStatus) var storeStatus

        /// Which routes survive `mapFilterBounds`, or nil when there is no map filter.
        ///
        /// **Stored rather than computed on read.** The test walks every coordinate of every
        /// route, and a computed property would re-run it on every body pass — twice in the
        /// list branch alone, once for the empty-state check and once for the `List` itself —
        /// and would make the list body observe `polylines`, invalidating it every time a
        /// batch of geometry lands. Stored, the sweep runs once per thing that can change it.
        var mapFilteredRouteIDs: Set<UUID>?

        /// Routes whose OpenStreetMap surface has been asked for this session (#252), whether
        /// the answer came back or not. A route is asked about once per launch: a second read
        /// or an import mid-lookup skips it rather than restarting it, and a failure — offline,
        /// a busy server — waits for the next launch instead of hammering Overpass on every
        /// visit to the tab.
        var surfaceLookupsStarted: Set<UUID> = []

        /// Routes whose on-device narrative has been asked for this session (#203). Once per
        /// launch, as with the surface: a rejected or failed paragraph waits for the next launch
        /// rather than running the model again on every visit to the tab.
        var narrativeRequestsStarted: Set<UUID> = []

        /// Map thumbnails of the rows that have been on screen, by route id (#273) — the same
        /// lazy, per-row read `RidesFeature.State.thumbnails` does.
        var thumbnails: [UUID: MapThumbnail] = [:]

        /// Nil until a fix arrives, and permanently nil when location is denied — which is
        /// an ordinary state for this screen, not a failure. `RoutesMapCamera` falls back, and so
        /// does the list's order (#706).
        var riderCoordinate: Coordinate?

        @Presents var alert: AlertState<Action.Alert>?

        /// The route open in the detail column (#747): S20, picked from a row of either tab or by
        /// Open Route. The root of that column's stack, beside the list on a wide display and
        /// pushed over it on a narrow one. Nil shows the column's placeholder.
        @Presents var detail: RouteDetailFeature.State?

        /// What `detail`'s cross-links push over it: S15 from S20's Previous Rides (#426), and S20
        /// again from that S15's Route row. A stack because each screen is one ride or route, and
        /// `NavigationLink(state:)` is what tells the reducer which one was tapped.
        var path = StackState<RideRoutePath.State>()

        /// The Local row the detail column shows, for the list's selection.
        var selectedRouteID: UUID? { detail?.summary.id }

        /// Which tab of S19's segmented control shows (UX.md §S19): the library, or the rider's
        /// Strava routes (#634). The control shows only while Strava is connected.
        var source: RouteSource = .local
        /// The Strava tab. Not optional: it holds the list read this session, so switching tabs
        /// doesn't read it again.
        var strava = StravaRoutesFeature.State()

        /// See `AppFeature.State.closeTabPresentations()` (#691).
        var hasUnfinishedPresentation: Bool { path.hasUnfinishedPresentation }
        /// See `AppFeature.State.hasBusyTabPaywall`.
        var hasBusyPaywall: Bool { (paywall?.isBusy ?? false) || (detail?.hasBusyPaywall ?? false) || path.hasBusyPaywall }

        /// Back to the list alone (#747): no route in the detail column, nothing pushed over it.
        mutating func showList() {
            detail = nil
            path.removeAll()
        }

        /// The trial ended (#667): Strava's routes close, as their tab hides. Not under an Edit sheet
        /// holding changes, which closing would drop unasked (#691).
        mutating func closeStravaRoutes() {
            guard !hasUnfinishedPresentation else { return }
            if detail?.summary.isStravaRoute == true { showList() } else { path.closeStravaRoutes() }
        }

        /// Shows `route` in the detail column, over nothing (#747): a row of either tab, or Open
        /// Route. Not over an S15's Edit holding changes, as `RidesFeature.State.open` (#691): the
        /// route is pushed beneath that sheet instead.
        mutating func open(_ route: RouteSummary) {
            guard !hasUnfinishedPresentation else {
                let top = path.isEmpty ? detail?.summary.id : path.last?.routeID
                if top != route.id { path.append(.route(RouteDetailFeature.State(summary: route))) }
                return
            }
            path.removeAll()
            guard detail?.summary.id != route.id else { return }
            detail = RouteDetailFeature.State(summary: route)
        }

        /// The route is gone (#747): with the list beside it, a swipe can delete the route the
        /// detail column shows. Every screen of it closes, and whatever was pushed over one.
        mutating func closeScreens(ofRoute id: UUID) {
            if detail?.summary.id == id {
                showList()
            } else if let index = path.firstIndex(where: { $0.routeID == id }) {
                path.removeSubrange(index...)
            }
        }

        /// Closes S19's picker, filter sheet and alert, the Strava tab's, and those of the screens
        /// pushed on the stack (#691).
        mutating func closePresentations() {
            isImporterPresented = false
            isFilterSheetPresented = false
            alert = nil
            paywall = nil
            sharedStravaRouteIDAwaitingUnlock = nil
            strava.isFilterSheetPresented = false
            strava.alert = nil
            // S20's alert goes as its OK takes it: with S20, as `StackState.closePresentations`
            // does for one on the stack (#691).
            if detail?.alert != nil {
                detail = nil
                path.removeAll()
            }
            detail?.closePresentations()
            path.closePresentations()
        }

        var unitSystem: UnitSystem { preferences.preferredUnit }

        /// The library's order (#706), after a read, an import or a new fix. Ordering in state
        /// rather than in `filteredRoutes` keeps the sort out of every body pass.
        mutating func orderRoutes(now: Date) {
            routes = RouteOrder.ordered(routes, rider: riderCoordinate, now: now)
            newRouteIDs = Set(routes.filter { RouteOrder.isNew($0, now: now) }.map(\.id))
        }

        /// Strava's routes are part of the unlock (#667).
        @SharedReader(.entitlement) var entitlement
        /// The paywall for a Strava route shared to Acme Ride while Free (#667).
        @Presents var paywall: PaywallFeature.State?
        /// That route, for `AppFeature` to open if the paywall closes unlocked.
        var sharedStravaRouteIDAwaitingUnlock: String?

        /// One tab per connected service; with none, no tabs (UX.md §S19). While Free, Strava reads
        /// as not connected.
        var isStravaConnected: Bool { preferences.stravaAccount != nil && entitlement.hasFullAccess }

        var showsStrava: Bool { isStravaConnected && source == .strava }

        /// The travel of the sheet's sliders, derived from what is actually saved. Nil for an
        /// empty library, which is also when the filter button is hidden.
        var filterDomain: RouteFilterDomain? { RouteFilterDomain.from(routes) }

        /// What the *map* draws: the sheet filters only. Leaving the map's own viewport out is
        /// what stops it ratcheting itself ever narrower — a route panned off-screen has to
        /// still be there to pan back to.
        var sheetFilteredRoutes: [RouteSummary] { routes.filter(filter.matches) }

        /// What the *list* shows: the sheet filters and the map viewport, composed.
        var filteredRoutes: [RouteSummary] {
            guard let mapFilteredRouteIDs else { return sheetFilteredRoutes }
            return sheetFilteredRoutes.filter { mapFilteredRouteIDs.contains($0.id) }
        }

        /// The toolbar badge. Sheet filters only — the map narrowing has its own chip, because
        /// a number in the toolbar cannot explain an exclusion the rider made by panning.
        var activeFilterCount: Int { filter.activeCount }

        var isFiltered: Bool { !filter.isEmpty || mapFilterBounds != nil }
    }

    enum Action: Equatable {
        case task
        case reloadRoutes
        case routesResponse(Result<[RouteSummary], PersistenceFailure>)
        case polylinesResponse([UUID: [RouteCoordinate]])
        /// One route's OpenStreetMap surface, looked up and saved (#252).
        case surfaceResolved(UUID, RouteSurfaceBreakdown)
        /// One route's on-device narrative, written and saved (#203).
        case narrativeResolved(UUID, String)
        case riderCoordinateResponse(Coordinate?)

        /// A thumbnail capture stored at least one image (#273): rows on screen without one
        /// look again.
        case mapThumbnailsCaptured
        case rowAppeared(UUID)
        /// The Local list's selection (#747): a row tapped, or nil as the rider goes back to the
        /// list from either tab's route.
        case selectionChanged(UUID?)
        /// Open Route (#529), from `AppFeature`: an action, as `RidesFeature.Action.open` is, so the
        /// `.ifLet` here cancels the reads of the S20 it replaces (#747).
        case open(RouteSummary)
        case detail(PresentationAction<RouteDetailFeature.Action>)
        case thumbnailLoaded(UUID, MapThumbnailImages?)

        case mapToggled
        case mapRegionChanged(RouteBounds?)
        case mapFilterCleared

        case filterButtonTapped
        case filterSheetPresentationChanged(Bool)
        case distanceFilterChanged(ClosedRange<Double>?)
        case elevationGainFilterChanged(Double?)
        case filtersCleared
        case allFiltersCleared
        case distanceFilterCleared
        case elevationGainFilterCleared

        case importButtonTapped
        case importerPresentationChanged(Bool)
        case fileSelected(URL)
        case filePickerFailed
        case importResponse(Result<RouteSummary, RouteImportFailure>)
        /// The parsed file matches `existing` (#721): the rider chooses Overwrite or Cancel.
        case duplicateFound(existing: RouteSummary, imported: ImportedRoute)

        case deleteButtonTapped(UUID)
        case deleteFailed
        case resetStoreButtonTapped

        /// S19's leading swipe: "Use Route" without pushing S20 first (#230).
        case useRouteSwiped(RouteReference)

        case sourceChanged(RouteSource)
        /// Strava's tab came or went (connect, disconnect, a refused refresh, the trial's end, an unlock).
        case stravaConnectionChanged(Bool)
        case strava(StravaRoutesFeature.Action)

        case alert(PresentationAction<Alert>)
        case paywall(PresentationAction<PaywallFeature.Action>)
        case path(StackActionOf<RideRoutePath>)
        case delegate(Delegate)

        enum Alert: Equatable {
            /// The duplicate alert's Overwrite (#721). The parsed file rides in the button, so no
            /// state has to hold it while the alert is up.
            case overwriteDuplicate(existingID: UUID, ImportedRoute)
        }

        @CasePathable
        enum Delegate: Equatable {
            /// "Use Route", from S20's CTA or S19's row swipe, on its way to `AppFeature`,
            /// which owns the Start sheet.
            case useRoute(RouteReference)
            /// A ride's title or notes changed in an S15 on this tab's stack (#538), for
            /// `AppFeature` to reload S14 on the Rides tab.
            case rideEdited
            /// Send a ride to Strava, or write its workout to Apple Health, from S15's Synced To
            /// row on this tab's stack (#632). S14's delegates of the same names.
            case uploadToStrava(rideId: UUID)
            case reconnectStrava
            case addToAppleHealth(rideId: UUID)
            /// The rider asked to reset the history store, which failed to open (#206). S14's
            /// delegate of the same name.
            case resetHistoryRequested
        }
    }

    @Dependency(\.persistenceClient) var persistenceClient
    @Dependency(\.overpassClient) var overpassClient
    @Dependency(\.routeNarrativeClient) var routeNarrativeClient
    @Dependency(\.locationClient) var locationClient
    @Dependency(\.permissionsClient) var permissionsClient
    @Dependency(\.date) var date

    var body: some ReducerOf<Self> {
        Scope(state: \.strava, action: \.strava) {
            StravaRoutesFeature()
        }
        Reduce { state, action in
            switch action {

            case .task:
                return .merge(
                    .send(.reloadRoutes),
                    // Status, never `request`. Browsing saved routes must not raise a
                    // location prompt — S01 owns that conversation — and skipping the
                    // fix entirely when it is denied is what makes "the map still opens
                    // with location denied" true by construction.
                    .run { send in
                        guard await permissionsClient.status(.locationWhenInUse).isGranted else { return }
                        await send(.riderCoordinateResponse(await locationClient.currentCoordinate()))
                    },
                    // Routes imported before #252 have no terrain analysis. Concurrent with the
                    // first read rather than ahead of it, so the list is never held up behind
                    // decoding polylines; a second read picks up whatever this filled in.
                    .run { send in
                        do {
                            if try await persistenceClient.backfillRouteTerrain() > 0 {
                                await send(.reloadRoutes)
                            }
                        } catch {
                            logger.error("backfillRouteTerrain failed: \(error.localizedDescription, privacy: .public)")
                        }
                    },
                    // Routes imported before #706 have no start to order by, as above.
                    .run { send in
                        if await persistenceClient.backfillLibraryStarts() {
                            await send(.reloadRoutes)
                        }
                    },
                    // Routes imported before #273, and any render that failed last time.
                    captureMapThumbnails()
                )

            // Separate from `.task` so a recovery re-read cannot also re-run the permission
            // check and a second location request.
            case .reloadRoutes:
                return .run { send in
                    await send(.routesResponse(await persistenceClient.loadRoutes()))
                }

            case .routesResponse(.success(var routes)):
                state.hasLoaded = true
                // A read that began before a lookup saved its surface or narrative can land
                // after `.surfaceResolved` / `.narrativeResolved`; keep what state already knows
                // rather than blanking it.
                let known = Dictionary(state.routes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                var replaced: [UUID] = []
                for index in routes.indices {
                    let id = routes[index].id
                    guard let previous = known[id] else { continue }
                    // Overwritten from Shortcuts (#721): the id stays and the import time moves,
                    // so nothing known about the old file carries over.
                    guard previous.importedAt == routes[index].importedAt else {
                        replaced.append(id)
                        continue
                    }
                    if routes[index].surface == nil { routes[index].surface = previous.surface }
                    if routes[index].narrative == nil { routes[index].narrative = previous.narrative }
                }
                let domainBefore = state.filterDomain
                state.routes = routes
                state.orderRoutes(now: date.now)
                let forgotten = replaced.map { forgetReplacedRoute($0, in: &state) }
                Self.refreshFilters(&state, from: domainBefore)
                return .merge(
                    .merge(forgotten),
                    state.showsMap ? loadMissingPolylines(state) : .none,
                    resolveMissingSurfaces(&state),
                    resolveMissingNarratives(&state)
                )

            case .polylinesResponse(let polylines):
                state.polylines.merge(polylines) { _, loaded in loaded }
                // Anything no longer in the list — deleted while the fetch was in flight —
                // has no business keeping its geometry alive.
                let live = Set(state.routes.map(\.id))
                state.polylines = state.polylines.filter { live.contains($0.key) }
                // Geometry that has just landed upgrades those routes from the bounding-box
                // approximation to the exact test, so the map filter is re-evaluated here.
                Self.refreshMapFilter(&state)
                return .none

            case let .surfaceResolved(id, surface):
                if let index = state.routes.firstIndex(where: { $0.id == id }) {
                    state.routes[index].surface = surface
                }
                // An open S20 was seeded with a copy of the summary, so it is told too.
                if state.detail?.summary.id == id {
                    state.detail?.summary.surface = surface
                }
                for elementID in state.path.ids {
                    if state.path[id: elementID, case: \.route]?.summary.id == id {
                        state.path[id: elementID, case: \.route]?.summary.surface = surface
                    }
                }
                return .none

            case let .narrativeResolved(id, narrative):
                if let index = state.routes.firstIndex(where: { $0.id == id }) {
                    state.routes[index].narrative = narrative
                }
                // As `.surfaceResolved`: an open S20 holds its own copy of the summary.
                if state.detail?.summary.id == id {
                    state.detail?.summary.narrative = narrative
                }
                for elementID in state.path.ids {
                    if state.path[id: elementID, case: \.route]?.summary.id == id {
                        state.path[id: elementID, case: \.route]?.summary.narrative = narrative
                    }
                }
                return .none

            case .routesResponse(.failure):
                state.alert = Self.alert(RouteLibrary.loadFailedTitle, RouteLibrary.loadFailedMessage)
                return .none

            case .riderCoordinateResponse(let coordinate):
                state.riderCoordinate = coordinate
                state.orderRoutes(now: date.now)
                return .none

            case .mapThumbnailsCaptured:
                let missing = state.thumbnails.filter { $0.value == .missing }.map(\.key)
                for id in missing { state.thumbnails[id] = .loading }
                return .merge(missing.map(loadThumbnail))

            case .rowAppeared(let id):
                guard state.thumbnails[id] == nil else { return .none }
                state.thumbnails[id] = .loading
                return loadThumbnail(id)

            case .thumbnailLoaded(let id, let images):
                // The route may have been deleted while its image was read.
                guard state.thumbnails[id] != nil else { return .none }
                state.thumbnails[id] = images.map(MapThumbnail.loaded) ?? .missing
                return .none

            case .mapToggled:
                state.showsMap.toggle()
                guard state.showsMap else {
                    // UX.md §S19: "When switching back to the list will show only those routes
                    // displayed on the map." This is that moment — the viewport the rider left
                    // the map on becomes the filter, unless it is the very one they dismissed
                    // from the chip and have not moved since.
                    guard state.visibleMapBounds != state.dismissedMapBounds else { return .none }
                    state.dismissedMapBounds = nil
                    state.mapFilterBounds = state.visibleMapBounds
                    Self.refreshMapFilter(&state)
                    return .none
                }
                // Deferred to the first time the map is actually opened, so a rider who
                // only ever uses the list never pays to decode a polyline.
                return loadMissingPolylines(state)

            case .mapRegionChanged(let bounds):
                // Recorded, not applied. Panning the map must not reorder the list underneath
                // it; only the switch back to the list captures.
                state.visibleMapBounds = bounds
                return .none

            case .mapFilterCleared:
                state.dismissedMapBounds = state.mapFilterBounds
                state.mapFilterBounds = nil
                state.mapFilteredRouteIDs = nil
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
                return .none

            case .elevationGainFilterChanged(let maximum):
                state.filter.maxElevationGainMeters = maximum
                Self.normalizeFilter(&state)
                return .none

            case .filtersCleared:
                // The sheet's own Reset. Each chip above the list clears just itself; this
                // clears both of the sheet's without touching the map narrowing.
                state.filter = RouteFilter()
                return .none

            case .distanceFilterCleared:
                state.filter.distanceMeters = nil
                return .none

            case .elevationGainFilterCleared:
                state.filter.maxElevationGainMeters = nil
                return .none

            case .allFiltersCleared:
                // The single "start again" affordance — the sheet's button and the
                // no-matches empty state. A rider who has filtered themselves down to nothing
                // wants everything back, and leaving the map narrowing in place would clear
                // the screen's explanation while still hiding their routes.
                state.filter = RouteFilter()
                state.dismissedMapBounds = state.mapFilterBounds
                state.mapFilterBounds = nil
                state.mapFilteredRouteIDs = nil
                return .none

            case .importButtonTapped:
                // The button is hidden while history is unavailable (#206); this is the guard.
                guard state.storeStatus.history == nil else { return .none }
                state.isImporterPresented = true
                return .none

            case .importerPresentationChanged(let isPresented):
                state.isImporterPresented = isPresented
                return .none

            case .filePickerFailed:
                state.isImporterPresented = false
                state.alert = Self.alert("Couldn't Open File",
                                         "That file couldn't be opened. Try picking it again.")
                return .none

            case .fileSelected(let url):
                state.isImporterPresented = false
                // "Open in Cyclometer" from Files arrives here without the hidden Import
                // button. A route saved now would be lost at the next quit (#206), so it is
                // refused out loud. The rider's own file is untouched; only the Inbox copy goes.
                guard state.storeStatus.history == nil else {
                    state.alert = Self.alert("Can't Import Right Now",
                                             "Your route library is unavailable. Reset it from Routes, then open the file again.")
                    return .run { _ in DocumentFolders.discardInboxCopy(at: url) }
                }
                // A 16 MB file is seconds of parsing. Without this a rider who taps Import
                // again mid-parse gets the same route saved twice.
                //
                // Unreachable from the picker, whose Import button is disabled while this is
                // true, but not from `AppFeature.urlOpened` — a second "Open in Cyclometer"
                // has no such gate, and dropping it silently reads as the app losing the file.
                guard !state.isImporting else {
                    state.alert = Self.alert("Still Importing",
                                             "Acme Ride is finishing the last route. Try this one again in a moment.")
                    return .none
                }
                state.isImporting = true
                return .run { send in
                    // The picker vends a security-scoped URL and this is the only place
                    // that owns its lifetime (GPXRouteImporter.swift:23-25). Held across
                    // the save as well as the parse: `Data(contentsOf:options:.mappedIfSafe)`
                    // memory-maps the file, so releasing early is releasing under the read.
                    //
                    // The discard is declared first so it runs last: the copy goes only
                    // once the read is over and the scope released. A no-op for anything
                    // outside the Inbox.
                    defer { DocumentFolders.discardInboxCopy(at: url) }
                    let didAccess = url.startAccessingSecurityScopedResource()
                    defer { if didAccess { url.stopAccessingSecurityScopedResource() } }

                    // What `GPXRouteImporter.contentTypes` has to admit. This is the line that
                    // found the bug: on iOS 27.0 a `.gpx` came through as `public.gpx`, not
                    // the `com.topografix.gpx` the filter named and the simulator resolves.
                    // Kept rather than deleted now it has answered once — it costs a line and
                    // makes the next report of a greyed-out picker self-diagnosing.
                    //
                    // `.notice`, not `.debug`: debug is memory-only unless the subsystem is
                    // configured for it, which an Xcode-launched run does and a rider tapping
                    // the icon does not — so a `.debug` line would be missing from exactly
                    // the archives this one exists to appear in.
                    let resolved = try? url.resourceValues(forKeys: [.contentTypeKey]).contentType
                    logger.notice("importing a file typed \(resolved?.identifier ?? "unresolved", privacy: .public)")

                    do {
                        // Named after the file when the GPX names itself nowhere.
                        let imported = try GPXRouteImporter.route(contentsOf: url)
                        // From the store, not `state.routes`: "Open in Cyclometer" can arrive
                        // before the list has loaded (#721).
                        if let existing = RouteDuplicate.match(for: imported, in: try await persistenceClient.fetchRoutes()) {
                            await send(.duplicateFound(existing: existing, imported: imported))
                            return
                        }
                        let summary = try await persistenceClient.importRoute(imported)
                        await send(.importResponse(.success(summary)))
                    } catch {
                        logger.error("route import failed: \(error.localizedDescription, privacy: .public)")
                        await send(.importResponse(.failure(RouteImportFailure(error))))
                    }
                }

            // Nothing is in flight while the rider decides, so `isImporting` is cleared: a stuck
            // flag would refuse every later file. A second "Open in Cyclometer" meanwhile imports,
            // and its outcome replaces this alert; the rider opened the newer file last.
            case let .duplicateFound(existing, imported):
                state.isImporting = false
                state.alert = AlertState {
                    TextState("Duplicate Route")
                } actions: {
                    ButtonState(role: .destructive, action: .overwriteDuplicate(existingID: existing.id, imported)) {
                        TextState("Overwrite")
                    }
                    ButtonState(role: .cancel) { TextState("Cancel") }
                } message: {
                    TextState("This route has already been imported.")
                }
                return .none

            case let .alert(.presented(.overwriteDuplicate(id, imported))):
                state.isImporting = true
                return .run { send in
                    do {
                        let summary = try await persistenceClient.replaceRoute(id, imported)
                        await send(.importResponse(.success(summary)))
                    } catch {
                        logger.error("route overwrite failed: \(error.localizedDescription, privacy: .public)")
                        await send(.importResponse(.failure(RouteImportFailure(error))))
                    }
                }

            case .importResponse(.success(let summary)):
                state.isImporting = false
                // Before an Overwrite's old row goes: a filter thumb at an end of the domain the
                // rider set it in has to be read against that domain to stay at the end.
                let domainBefore = state.filterDomain
                // An Overwrite keeps the route's id (#721): the old row and everything known about
                // its geometry go, so the new file is drawn, looked up and narrated afresh.
                state.routes.removeAll { $0.id == summary.id }
                let forgotten = forgetReplacedRoute(summary.id, in: &state)
                // Just imported, so it's new and goes first, badged, wherever it starts (#706). No
                // second round trip to the store.
                state.routes.insert(summary, at: 0)
                state.orderRoutes(now: date.now)
                Self.refreshFilters(&state, from: domainBefore)
                // Nothing else loads this one's geometry: the two other loaders run on the
                // map toggle and on a re-read, and importing from the map does neither.
                return .merge(
                    forgotten,
                    state.showsMap ? loadMissingPolylines(state) : .none,
                    resolveMissingSurfaces(&state),
                    resolveMissingNarratives(&state),
                    captureMapThumbnails()
                )

            case .importResponse(.failure(let failure)):
                state.isImporting = false
                state.alert = Self.alert("Couldn't Import Route", failure.message)
                return .none

            case .deleteButtonTapped(let id):
                // Optimistic: a swiped row that lingers while SwiftData saves reads as a
                // gesture that didn't take. `.deleteFailed` puts the list back.
                let domainBefore = state.filterDomain
                state.routes.removeAll { $0.id == id }
                state.closeScreens(ofRoute: id)
                state.polylines[id] = nil
                state.thumbnails[id] = nil
                Self.refreshFilters(&state, from: domainBefore)
                return .run { send in
                    do {
                        try await persistenceClient.deleteRoute(id)
                    } catch {
                        logger.error("deleteRoute failed for \(id, privacy: .public): \(error.localizedDescription, privacy: .public)")
                        await send(.deleteFailed)
                    }
                }

            case .deleteFailed:
                state.alert = Self.alert("Couldn't Delete Route",
                                         "The route is still saved. Try again in a moment.")
                // Re-read rather than re-insert the row we dropped: the store, not this
                // reducer, is the authority on what survived the failed write.
                return .send(.reloadRoutes)

            // The same delegate S20 sends, so the sheet opens exactly as it does from there.
            case .useRouteSwiped(let route):
                return .send(.delegate(.useRoute(route)))

            case .resetStoreButtonTapped:
                return .send(.delegate(.resetHistoryRequested))

            case .sourceChanged(let source):
                state.source = source
                return .none

            case .stravaConnectionChanged(let isConnected):
                guard !isConnected else { return .none }
                state.source = .local
                return StravaRoutesFeature.reset(&state.strava)

            // A Strava row, or Open Route. The S20 already shown takes a newer Strava copy (#747):
            // beside the list, the rider taps its row again rather than opening S20 afresh, and
            // S20 reads its geometry only as it appears. Past seven days the old copy mustn't
            // stay on screen (PRD §8.12).
            case .strava(.delegate(.open(let route))), .open(let route):
                let isShownCopyOlder = state.detail.map {
                    $0.summary.id == route.id
                        && ($0.summary.stravaFetchedAt ?? .distantPast) < (route.stravaFetchedAt ?? .distantPast)
                } ?? false
                state.open(route)
                guard isShownCopyOlder, state.path.isEmpty else { return .none }
                state.detail?.summary = route
                return .send(.detail(.presented(.task)))

            case .selectionChanged(let id):
                guard let id else {
                    state.showList()
                    return .none
                }
                guard let route = state.routes.first(where: { $0.id == id }) else { return .none }
                state.open(route)
                return .none

            // S20 closed itself (a Strava route found gone): nothing pushed over it outlives it.
            case .detail(.dismiss):
                state.path.removeAll()
                return .none

            case .path(.element(id: _, action: .route(.delegate(.stravaRouteGone(let id))))),
                 .detail(.presented(.delegate(.stravaRouteGone(let id)))):
                return .send(.strava(.routeGone(stravaRouteID: id)))

            case .path(.element(id: _, action: .route(.delegate(.useRoute(let route))))),
                 .detail(.presented(.delegate(.useRoute(let route)))):
                return .send(.delegate(.useRoute(route)))

            // S15 opened from S20's Previous Rides (#426). S14, on the other tab, is
            // `AppFeature`'s to reload. S20 reads its Previous Rides back when it next appears.
            case .path(.element(id: _, action: .ride(.delegate(.rideEdited)))):
                return .send(.delegate(.rideEdited))

            case .path(.element(id: _, action: .ride(.delegate(.uploadToStrava(let id))))):
                return .send(.delegate(.uploadToStrava(rideId: id)))

            case .path(.element(id: _, action: .ride(.delegate(.reconnectStrava)))):
                return .send(.delegate(.reconnectStrava))

            case .path(.element(id: _, action: .ride(.delegate(.addToAppleHealth(let id))))):
                return .send(.delegate(.addToAppleHealth(rideId: id)))

            case .alert, .paywall, .path, .detail, .delegate, .strava:
                return .none
            }
        }
        .ifLet(\.$alert, action: \.alert)
        .ifLet(\.$paywall, action: \.paywall) { PaywallFeature() }
        .ifLet(\.$detail, action: \.detail) { RouteDetailFeature() }
        .forEach(\.path, action: \.path)
    }

    /// Fetches only the polylines state does not already hold, gathered into one action
    /// rather than one per route so the map redraws once when they all land.
    ///
    /// Keyed on ids, never on counts: `loadPolylines` omits any route whose fetch failed, so
    /// a count comparison would re-fetch all N on every toggle forever — and a delete plus an
    /// import balance the counts while leaving the cache holding the wrong routes entirely.
    ///
    /// A route that fails to load is simply absent from the map. The row is still in the
    /// list, and one unreadable polyline must not take the whole map down with it.
    private func loadMissingPolylines(_ state: State) -> Effect<Action> {
        let missing = state.routes.filter { state.polylines[$0.id] == nil }
        guard !missing.isEmpty else { return .none }
        return .run { [persistenceClient] send in
            var polylines: [UUID: [RouteCoordinate]] = [:]
            for route in missing {
                do {
                    if let detail = try await persistenceClient.fetchRoute(route.id) {
                        polylines[route.id] = detail.coordinates
                    }
                } catch {
                    logger.error("fetchRoute failed for \(route.id, privacy: .public): \(error.localizedDescription, privacy: .public)")
                }
            }
            await send(.polylinesResponse(polylines))
        }
    }

    /// Renders the map thumbnail of every route without one (#273), after each import and on
    /// each visit to the tab. Never cancelled: a batch cancelled between its save and its
    /// `mapThumbnailsCaptured` would leave rows on screen showing the placeholder, since the
    /// batch that replaced it finds nothing left to render and reports nothing. Overlap costs
    /// little instead — `RouteMapThumbnail.backfill` runs one at a time, and a batch queued
    /// behind another re-reads the missing list and finds only what the first didn't do.
    private func captureMapThumbnails() -> Effect<Action> {
        .run { send in
            if await RouteMapThumbnail.backfill() > 0 {
                await send(.mapThumbnailsCaptured)
            }
        }
    }

    /// A route overwritten under its id (#721), from Routes' alert or from Shortcuts: its old
    /// polyline goes, and its surface and narrative may be asked for again. A row that has read
    /// its thumbnail reads it again — it won't appear a second time to ask — and finds the new
    /// one, or none yet, which the capture's `.mapThumbnailsCaptured` then fills in. An S20 of it
    /// closes, as for a delete: beside the list (#747), Import is in reach while it's open, and it
    /// would go on showing the old file.
    private func forgetReplacedRoute(_ id: UUID, in state: inout State) -> Effect<Action> {
        state.closeScreens(ofRoute: id)
        state.polylines[id] = nil
        state.surfaceLookupsStarted.remove(id)
        state.narrativeRequestsStarted.remove(id)
        guard state.thumbnails[id] != nil else { return .none }
        state.thumbnails[id] = .loading
        return loadThumbnail(id)
    }

    /// Reads one route's stored image off the main thread; a failed read shows as missing.
    private func loadThumbnail(_ id: UUID) -> Effect<Action> {
        .run { [persistenceClient] send in
            await send(.thumbnailLoaded(id, await RouteMapThumbnail.images(id, from: persistenceClient)))
        }
    }

    /// Looks up the OpenStreetMap surface of every route that has none and has not been asked
    /// about this session, one route at a time (#252). Run after each read and each import.
    ///
    /// The import has already saved by the time this runs, so a slow or failed lookup costs the
    /// rider nothing but the surface word. Failures are logged, never alerted: the surface is a
    /// nicety, and an alert every time the tab opened on a plane would not be.
    ///
    /// The first Overpass failure ends the batch. Offline, or rate-limited (429, 504), every
    /// remaining request would fail the same way, and the usage policy asks a client that is
    /// being refused to stop asking. The routes not reached are retried on the next launch.
    private func resolveMissingSurfaces(_ state: inout State) -> Effect<Action> {
        let started = state.surfaceLookupsStarted
        let missing = state.routes.filter { $0.surface == nil && !started.contains($0.id) }.map(\.id)
        guard !missing.isEmpty else { return .none }
        state.surfaceLookupsStarted.formUnion(missing)
        return .run { [persistenceClient, overpassClient] send in
            for id in missing {
                let coordinates: [RouteCoordinate]
                do {
                    guard let detail = try await persistenceClient.fetchRoute(id) else { continue }
                    coordinates = detail.coordinates
                } catch {
                    logger.error("surface lookup could not read \(id, privacy: .public): \(error.localizedDescription, privacy: .public)")
                    continue
                }
                let ways: [OSMWay]
                do {
                    ways = try await overpassClient.ways(coordinates)
                } catch {
                    logger.error("surface lookup stopped at \(id, privacy: .public): \(error.localizedDescription, privacy: .public)")
                    return
                }
                let surface = RouteSurface.breakdown(route: coordinates, ways: ways)
                do {
                    try await persistenceClient.saveRouteSurface(id, surface)
                } catch {
                    logger.error("surface lookup could not save \(id, privacy: .public): \(error.localizedDescription, privacy: .public)")
                    continue
                }
                await send(.surfaceResolved(id, surface))
            }
        }
    }

    /// Writes the on-device narrative of every route that has a terrain analysis and no
    /// narrative, and has not been asked about this session, one route at a time (#203). Run
    /// after each read and each import, like `resolveMissingSurfaces` — which is also what
    /// backfills routes imported before #203.
    ///
    /// Nothing at all is read on a device that cannot run the model: S20's Summary is complete
    /// without a narrative. A route with no `<ele>` has no analysis, so it is never asked about.
    /// A rejected or failed paragraph is logged and skipped; the next route is still written,
    /// because unlike Overpass the model has no server to stop pestering.
    private func resolveMissingNarratives(_ state: inout State) -> Effect<Action> {
        let started = state.narrativeRequestsStarted
        let missing = state.routes
            .filter { $0.terrain != nil && $0.narrative == nil && !started.contains($0.id) }
            .map(\.id)
        guard !missing.isEmpty else { return .none }
        state.narrativeRequestsStarted.formUnion(missing)
        return .run { [persistenceClient, routeNarrativeClient] send in
            guard routeNarrativeClient.isAvailable() else { return }
            for id in missing {
                do {
                    guard let detail = try await persistenceClient.fetchRoute(id),
                          let input = RouteNarrativeInput(summary: detail.summary, coordinates: detail.coordinates)
                    else { continue }
                    let narrative = try await routeNarrativeClient.narrate(input)
                    try await persistenceClient.saveRouteNarrative(id, narrative)
                    await send(.narrativeResolved(id, narrative))
                } catch {
                    logger.error("route narrative failed for \(id, privacy: .public): \(error.localizedDescription, privacy: .public)")
                }
            }
        }
    }

    // MARK: - Filters

    /// The route set changed from one whose domain was `previous`: bring any active filter into
    /// the domain it now implies, and re-decide what the map viewport holds.
    private static func refreshFilters(_ state: inout State, from previous: RouteFilterDomain?) {
        normalizeFilter(&state, from: previous)
        refreshMapFilter(&state)
    }

    /// Clamp the filter into the current domain and drop anything that now covers all of it.
    ///
    /// Run on every change to `routes`, not only when a thumb moves. Import a 200 km route while
    /// the upper thumb sits at what *was* the longest route — which the rider read as "no upper
    /// limit" — and without this the new route is filtered out the instant it arrives, badge
    /// reading 1, with nothing on screen to explain it. With `previous`, the domain before the
    /// change, a thumb at an end of it moves to the same end of the new one
    /// (`RouteFilterDomain.carrying`): that covers a raised minimum too, where the clamp alone
    /// would keep the old maximum and hide the new route.
    private static func normalizeFilter(_ state: inout State, from previous: RouteFilterDomain? = nil) {
        guard let domain = RouteFilterDomain.from(state.routes) else {
            // Nothing saved. The filter button is hidden in this state, so a filter left set
            // would be unreachable.
            state.filter = RouteFilter()
            return
        }
        state.filter = previous.map { domain.carrying(state.filter, from: $0) } ?? domain.normalizing(state.filter)
    }

    /// Which routes the captured viewport holds.
    ///
    /// The stored bounding box rejects in O(1), and only the survivors pay for the exact
    /// segment-by-segment test — which is what makes "any part of the line is on screen" cheap
    /// enough to be the rule rather than "the start marker is on screen".
    ///
    /// **A route whose polyline has not loaded is kept on its bounding box, not dropped.**
    /// Dropping it looks defensible — it is not drawn on the map either — but `polylines` is
    /// populated only when the map is open (`loadMissingPolylines` runs on the map toggle, on a
    /// re-read and on an import *while the map shows*), so a route imported from the list, or
    /// restored by `deleteFailed`, or whose geometry failed to load at all, would silently
    /// vanish from the list with no way back. The map still draws such a route as a pin at its
    /// bounds centre, so the box is also the honest answer to "displayed on the map"; and
    /// erring toward showing a route the rider owns is the safe direction to be wrong in.
    private static func refreshMapFilter(_ state: inout State) {
        guard let bounds = state.mapFilterBounds else {
            state.mapFilteredRouteIDs = nil
            return
        }
        let polylines = state.polylines
        state.mapFilteredRouteIDs = Set(
            state.routes.lazy
                .filter { route in
                    guard route.bounds.intersects(bounds) else { return false }
                    guard let polyline = polylines[route.id] else { return true }
                    return RouteGeometry.polyline(polyline, intersects: bounds)
                }
                .map(\.id)
        )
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

// MARK: - Failures

/// A read that didn't come back. Carries nothing — the rider-facing message is the same
/// whatever SwiftData's reason was — but it is a distinct `Equatable` type so `Action`
/// stays comparable in a `TestStore`, which `any Error` would not be.
struct PersistenceFailure: Error, Equatable {}

/// Why an import didn't produce a route, in the rider's terms.
///
/// A separate type from `GPXImportError` because the failure set is wider than parsing:
/// the save can fail too. `Equatable` for the same `TestStore` reason as above.
struct RouteImportFailure: Error, Equatable {
    enum Reason: Equatable {
        case parse(GPXImportError)
        case save
    }

    var reason: Reason

    init(_ error: any Error) {
        reason = (error as? GPXImportError).map(Reason.parse) ?? .save
    }

    var message: String {
        switch reason {
        case .parse(.malformed):
            "That file isn't valid GPX."
        case .parse(.noCoordinates):
            "That file has no route in it."
        case .parse(.fileTooLarge):
            "That file is too large to import."
        case .parse(.tooManyPoints):
            "That route has too many points to import."
        case .parse(.unreadableFile):
            "That file couldn't be read."
        case .save:
            "The route was read but couldn't be saved."
        }
    }
}

/// S19's tabs (UX.md §S19): the routes saved on the device, then one per connected service.
enum RouteSource: Hashable {
    case local
    case strava
}
