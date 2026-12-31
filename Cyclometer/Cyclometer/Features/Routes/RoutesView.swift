import SwiftUI
import MapKit
import ComposableArchitecture
import CoreLocation

/// S19 — Route Management. A row pushes S20, `RouteDetailView`, onto the tab's navigation stack
/// as `RideRoutePath` state (#195).
struct RoutesView: View {
    @Bindable var store: StoreOf<RoutesFeature>
    /// Start Ride is the global toolbar affordance every tab opts into, but items in
    /// *separate* `.toolbar` modifiers sort by ancestry — the outermost lands leftmost, no
    /// matter where in the chain it is applied — so `.startRideToolbarItem` would always put
    /// it first. Declared inside this screen's own toolbar instead, where written order
    /// holds, giving Import, Filter, Start Ride.
    var isStartRideHidden: Bool = false
    var onStartRide: () -> Void = {}

    var body: some View {
        // The tabs sit under the title and above whichever tab shows, as Design.sketch draws S19
        // (#634). Above the content rather than an inset over it: an inset covered the large title.
        VStack(spacing: 0) {
            if store.isStravaConnected && store.storeStatus.history == nil {
                Picker("Routes", selection: $store.source.sending(\.sourceChanged)) {
                    Text("Local").tag(RouteSource.local)
                    Text("Strava").tag(RouteSource.strava)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, Spacing.lg)
                .padding(.bottom, Spacing.sm)
            }
            content
        }
        .navigationTitle("Routes")
        .onChange(of: store.isStravaConnected) { _, isConnected in
            store.send(.stravaConnectionChanged(isConnected))
        }
        .toolbar {
            // Not while history is unavailable (#206): an import would land in the stand-in,
            // out of sight behind this screen, and be gone when the app quits. Nor on the Strava
            // tab: an import goes to the library.
            if store.storeStatus.history == nil && !store.showsStrava {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        store.send(.importButtonTapped)
                    } label: {
                        if store.isImporting {
                            ProgressView()
                        } else {
                            Image(systemName: "square.and.arrow.down")
                        }
                    }
                    .disabled(store.isImporting)
                    .accessibilityLabel("Import Route")
                }
            }
            // Gated on the domain, not merely on `routes.isEmpty`: `RouteFilterDomain.from`
            // also answers nil when no route has a finite distance, and the button must not
            // open a sheet whose sliders have no travel to offer.
            // Each tab filters its own routes (#634): the Strava tab's domain is the routes read
            // from Strava, not the library's.
            if store.showsStrava {
                if store.strava.filterDomain != nil {
                    ToolbarItem(placement: .topBarTrailing) {
                        RouteFilterButton(activeCount: store.strava.filter.activeCount) {
                            store.send(.strava(.filterButtonTapped))
                        }
                    }
                }
            } else if store.filterDomain != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    RouteFilterButton(activeCount: store.activeFilterCount) {
                        store.send(.filterButtonTapped)
                    }
                }
            }
            if !isStartRideHidden {
                ToolbarItem(placement: .topBarTrailing) {
                    StartRideButton(action: onStartRide)
                }
            }
        }
        // An inset rather than a `.bottomBar` item or an overlay: the tab bar and a minimised
        // ride's accessory both belong to this view's bottom safe area, so the control stays
        // above whichever is showing (#331).
        .safeAreaInset(edge: .bottom, alignment: .trailing) {
            // Nothing to map while history is unavailable (#206), and the Strava tab has no map.
            if store.storeStatus.history == nil && !store.showsStrava {
                MapSheetButton(title: store.showsMap ? "Show as List" : "Show on Map",
                               systemImage: store.showsMap ? "list.bullet" : "map") {
                    store.send(.mapToggled)
                }
                .padding(.trailing, Spacing.lg)
                .padding(.bottom, Spacing.sm)
            }
        }
        .fileImporter(
            isPresented: $store.isImporterPresented.sending(\.importerPresentationChanged),
            allowedContentTypes: GPXRouteImporter.contentTypes,
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first { store.send(.fileSelected(url)) }
            case .failure:
                store.send(.filePickerFailed)
            }
        }
        .sheet(isPresented: $store.isFilterSheetPresented.sending(\.filterSheetPresentationChanged)) {
            RouteFilterSheet(store: store)
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $store.scope(state: \.paywall, action: \.paywall)) { paywall in
            PaywallView(store: paywall)
        }
        .alert($store.scope(state: \.alert, action: \.alert))
        // Not awaited, unlike the repo's usual `.finish()`. Awaiting ties every effect the read
        // sets off to this view's lifetime — TCA appends the tasks of actions an effect sends to
        // the originating send's — and the root disappears whenever S20 is pushed or the tab
        // changes. That cancelled #252's surface lookup mid-request, every time. Nothing started
        // here needs tearing down: each effect is finite.
        .task { store.send(.task) }
    }

    // MARK: - Branches

    /// Whichever tab shows, or the notice that history is unavailable.
    @ViewBuilder
    private var content: some View {
        if store.storeStatus.history != nil {
            // Ahead of the map, which would show an empty library as if it were real.
            HistoryUnavailableView(isResetDisabled: isStartRideHidden) {
                store.send(.resetStoreButtonTapped)
            }
        } else if store.showsStrava {
            StravaRoutesList(store: store.scope(state: \.strava, action: \.strava))
        } else if store.showsMap {
            mapView
        } else if store.hasLoaded && store.routes.isEmpty {
            emptyLibrary
        } else {
            // Read once. `filteredRoutes` walks every route and then a `Set`, and this
            // branch would otherwise ask for it three times per body pass — which is the
            // very cost `mapFilteredRouteIDs` is stored to avoid.
            let shown = store.filteredRoutes
            // Three empty states, kept distinct on purpose: not read yet renders a blank
            // list, nothing saved is `emptyLibrary` above, and nothing *matching* is this.
            // Collapsing the last two would tell a rider who filtered too hard that their
            // routes are gone.
            if store.hasLoaded && shown.isEmpty {
                VStack(spacing: 0) {
                    filterChips(shown: shown.count)
                    noMatches
                }
            } else {
                routeList(shown)
            }
        }
    }


    /// The chips ride in the list's own section header rather than in a bar stacked above it.
    /// Stacked, the bar sat outside the list's insets so it never lined up with the rows, and
    /// showing or hiding it resized the list's frame — which is what made it jump. As a header
    /// it takes the list's insets, sticks to the top while the rows scroll under it, and
    /// appearing costs the list nothing.
    private func routeList(_ routes: [RouteSummary]) -> some View {
        // Selection opens the route in the detail column (#747), as `RidesView`'s list does.
        List(selection: $store.selectedRouteID.sending(\.selectionChanged)) {
            Section {
                ForEach(routes) { route in
                    // Seeded with the summary the row already holds, so S20 has its name,
                    // distance and climb from its first frame and reads only the geometry.
                    NavigationLink(value: route.id) {
                        RouteRow(route: route, thumbnail: store.thumbnails[route.id],
                                 unitSystem: store.unitSystem, isNew: store.newRouteIDs.contains(route.id))
                    }
                    .onAppear { store.send(.rowAppeared(route.id)) }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            store.send(.deleteButtonTapped(route.id))
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                        // `role: .destructive` alone is not enough: the app-wide `.tint`
                        // wins over the role inside a swipe action, so Delete rendered in
                        // the brand green.
                        .tint(Color.cyDestructive)
                    }
                    // A full swipe is safe here: it only opens the Start sheet, which has Cancel.
                    .swipeActions(edge: .leading, allowsFullSwipe: true) {
                        if !isStartRideHidden {
                            Button {
                                store.send(.useRouteSwiped(route.reference))
                            } label: {
                                Label("Use Route", systemImage: "play.fill")
                            }
                            // Explicit for the same reason as Delete: never the ambient tint.
                            .tint(Color.cyPrimary)
                        }
                    }
                }
            } header: {
                filterChips(shown: routes.count)
            }
        }
        // Plain, like S14's Rides list, as Design.sketch draws it (#248).
        .listStyle(.plain)
    }

    private var emptyLibrary: some View {
        ContentUnavailableView {
            Label("No Routes", systemImage: RouteLibrary.symbolName)
        } description: {
            Text("Import a route to ride, or connect a service.")
        } actions: {
            Button {
                store.send(.importButtonTapped)
            } label: {
                Label("Import Route", systemImage: "square.and.arrow.down")
            }
            .labelStyle(.titleAndIcon)
            .buttonStyle(.borderedProminent)
            .tint(.cyPrimary)
            .disabled(store.isImporting)
        }
    }

    /// One chip per applied filter, each clearing just itself, plus how much of the library
    /// survives them. The issue asks the list to say plainly that it is filtered — otherwise
    /// "my route vanished" and "this is a bug" are the same experience.
    @ViewBuilder
    private func filterChips(shown: Int) -> some View {
        if store.isFiltered {
            RouteFilterChips(shown: shown, total: store.routes.count, filter: store.filter,
                             unitSystem: store.unitSystem,
                             onClearDistance: { store.send(.distanceFilterCleared) },
                             onClearGain: { store.send(.elevationGainFilterCleared) }) {
                if store.mapFilterBounds != nil {
                    FilterChip(label: "In map area",
                               accessibilityLabel: "Clear map filter") {
                        store.send(.mapFilterCleared)
                    }
                }
            }
        }
    }

    private var noMatches: some View {
        ContentUnavailableView {
            Label("No Matching Routes", systemImage: "line.3.horizontal.decrease.circle")
        } description: {
            Text(store.mapFilterBounds == nil
                 ? "No saved route matches the current filters."
                 : "No saved route matches the current filters in this map area.")
        } actions: {
            // Everything, the map narrowing included. A rider who has filtered down to nothing
            // wants their library back; clearing only the sheet's two would leave the screen
            // still empty and the reason for it still on.
            Button("Clear Filters") { store.send(.allFiltersCleared) }
        }
    }

    private var mapView: some View {
        RoutesMapView(
            routes: store.sheetFilteredRoutes,
            allRoutes: store.routes,
            polylines: store.polylines,
            riderCoordinate: store.riderCoordinate,
            storedViewport: store.visibleMapBounds,
            onRegionChanged: { store.send(.mapRegionChanged($0)) }
        )
        .overlay {
            // The map branch short-circuits both list empty states, so without this a sheet
            // filter matching nothing leaves a blank map and no way to find out why.
            if store.hasLoaded && !store.routes.isEmpty && store.sheetFilteredRoutes.isEmpty {
                ContentUnavailableView {
                    Label("No Matching Routes", systemImage: "line.3.horizontal.decrease.circle")
                } description: {
                    Text("No saved route matches the current filters.")
                } actions: {
                    Button("Clear Filters") { store.send(.allFiltersCleared) }
                }
                .background(.regularMaterial)
            }
        }
    }

}

/// S19's toolbar filter button, for whichever tab shows (#634).
struct RouteFilterButton: View {
    let activeCount: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            // Filled when something is applied, and nothing more. A count badge belongs
            // outside the glyph's bounds, and a toolbar clips its items — the badge was being
            // cut off. The chips above the list carry the detail instead, and say *which*
            // filters are on rather than only how many.
            Image(systemName: activeCount > 0
                  ? "line.3.horizontal.decrease.circle.fill"
                  : "line.3.horizontal.decrease.circle")
        }
        .accessibilityLabel("Filter Routes")
        // Without this the badge reads to VoiceOver as a stray number beside an icon.
        .accessibilityValue(activeCount == 0
                            ? "No filters active"
                            : (activeCount == 1 ? "1 filter active" : "\(activeCount) filters active"))
    }
}

// MARK: - Split view

/// The Routes tab (#747): S19 beside S20 on a wide display, such as an open iPhone Duo, and
/// collapsed to one stack on a narrow one, where a row pushes S20 as it always has (#195). S20 is
/// the root of the detail column's stack, and its Previous Rides push S15 over it (#426). One
/// definition for the app, the previews and the snapshot tests, because S20's
/// `NavigationLink(state:)` rows outside a store-powered stack report an issue — a failure under
/// XCTest — and cannot push.
struct RoutesSplitView: View {
    @Bindable var store: StoreOf<RoutesFeature>
    /// Hides every way into the Start sheet while a ride records: S19's Start Ride and its row
    /// swipe, and S20's Use Route.
    var isStartRideHidden: Bool = false
    var onStartRide: () -> Void = {}

    var body: some View {
        // Both columns always (#747): with the sidebar toggle gone, a list the system hid could not
        // come back, and side by side keeps the detail from sliding over it.
        NavigationSplitView(columnVisibility: .constant(.all), preferredCompactColumn: compactColumn) {
            RoutesView(store: store, isStartRideHidden: isStartRideHidden, onStartRide: onStartRide)
                // The list keeps the whole column (#747): the system's sidebar toggle crowded this
                // toolbar into overflow on an open iPhone Duo, and hiding the list has no use here.
                .toolbar(removing: .sidebarToggle)
        } detail: {
            NavigationStack(path: $store.scope(state: \.path, action: \.path)) {
                if let detailStore = store.scope(state: \.detail, action: \.detail.presented) {
                    RouteDetailView(store: detailStore, isUseRouteHidden: isStartRideHidden)
                        // A fresh S20 for each route picked, not the last one's view state.
                        .id(detailStore.summary.id)
                } else {
                    ContentUnavailableView("Select a Route", systemImage: RouteLibrary.symbolName)
                }
            } destination: { pathStore in
                RideRoutePathView(store: pathStore, isUseRouteHidden: isStartRideHidden)
            }
        }
        .navigationSplitViewStyle(.balanced)
    }

    /// Which column a narrow display shows: the detail while a route is open in it, so a Strava
    /// row and Open Route push it too. SwiftUI sets it back to the sidebar as the rider leaves S20,
    /// which closes it. A `Binding(get:set:)` because the setter turns a column into a selection.
    private var compactColumn: Binding<NavigationSplitViewColumn> {
        Binding(
            get: { store.detail == nil ? .sidebar : .detail },
            set: { if $0 == .sidebar { store.send(.selectionChanged(nil)) } }
        )
    }
}

// MARK: - Filter status

/// The chip row over a filtered list: how many routes survive, then one chip per sheet filter,
/// then `extra` (the Local tab's map chip). Shared by both of S19's tabs (#634).
struct RouteFilterChips<Extra: View>: View {
    let shown: Int
    let total: Int
    let filter: RouteFilter
    let unitSystem: UnitSystem
    let onClearDistance: () -> Void
    let onClearGain: () -> Void
    @ViewBuilder let extra: Extra

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Spacing.sm) {
                Text("\(shown) of \(total)")
                    .font(.footnote)
                    .foregroundStyle(Color.cyTextSecondary)
                    .fixedSize()
                if let range = filter.distanceMeters {
                    FilterChip(label: distanceRangeLabel(range),
                               accessibilityLabel: "Clear distance filter", onClear: onClearDistance)
                }
                if let gain = filter.maxElevationGainMeters {
                    FilterChip(label: "≤ " + elevationLabel(gain, unitSystem),
                               accessibilityLabel: "Clear elevation gain filter", onClear: onClearGain)
                }
                extra
            }
            .padding(.vertical, Spacing.xs)
        }
        // Ideal height, not every point offered: left to itself the scroll view claims the
        // whole header and pushes the rows off. It still scrolls sideways once Dynamic Type
        // makes the labels too wide to fit.
        .fixedSize(horizontal: false, vertical: true)
        // A section header is uppercased by default, which would shout the chip labels.
        .textCase(nil)
    }

    private func distanceRangeLabel(_ range: ClosedRange<Double>) -> String {
        let low = unitSystem.distance(fromMeters: range.lowerBound)
            .formatted(.number.precision(.fractionLength(1)))
        let high = unitSystem.distance(fromMeters: range.upperBound)
            .formatted(.number.precision(.fractionLength(1)))
        return "\(low)–\(high) \(unitSystem.distanceLabel)"
    }
}

extension RouteFilterChips where Extra == EmptyView {
    init(shown: Int, total: Int, filter: RouteFilter, unitSystem: UnitSystem,
         onClearDistance: @escaping () -> Void, onClearGain: @escaping () -> Void) {
        self.init(shown: shown, total: total, filter: filter, unitSystem: unitSystem,
                  onClearDistance: onClearDistance, onClearGain: onClearGain) { EmptyView() }
    }
}

/// One applied filter, with its own way out. Used for all three, so a filter set from the
/// sheet and one set by panning the map are cleared the same way.
struct FilterChip: View {
    let label: String
    let accessibilityLabel: String
    let onClear: () -> Void

    var body: some View {
        Button(action: onClear) {
            HStack(spacing: Spacing.xs) {
                Text(label).font(.footnote.weight(.medium))
                Image(systemName: "xmark.circle.fill").font(.footnote)
            }
            .padding(.horizontal, Spacing.sm)
            .padding(.vertical, Spacing.xs)
            .foregroundStyle(Color.cyPrimary)
            .background(Color.cyPrimary.opacity(Opacity.iconTile), in: Capsule())
        }
        .buttonStyle(.plain)
        .fixedSize()
        // The chips are the only thing explaining why rows are missing, so each clear has to
        // announce as more than "x".
        .accessibilityLabel(accessibilityLabel)
    }
}

/// Shared by the chip row, the sheet and S20 (#195), so none of them disagree about how a climb
/// reads.
func elevationLabel(_ meters: Double, _ unit: UnitSystem) -> String {
    let value = unit.elevation(fromMeters: meters)
    return "\(value.formatted(.number.precision(.fractionLength(0)))) \(unit.elevationLabel)"
}

/// The filter sheet's distance format, shared with S20 (#195) for the same reason.
func distanceLabel(_ meters: Double, _ unit: UnitSystem) -> String {
    let value = unit.distance(fromMeters: meters)
    return "\(value.formatted(.number.precision(.fractionLength(1)))) \(unit.distanceLabel)"
}

// MARK: - Filter sheet

/// Wrapper only: the navigation chrome and its close (#335). The content is
/// `RouteFilterSheetBody`, apart from the chrome so a snapshot can pin it.
private struct RouteFilterSheet: View {
    @Bindable var store: StoreOf<RoutesFeature>

    var body: some View {
        NavigationStack {
            // Read here, in the presented body, so the sliders follow the store (#144).
            RouteFilterSheetBody(
                filter: store.filter, domain: store.filterDomain, unitSystem: store.unitSystem,
                isFiltered: store.isFiltered,
                onDistanceChanged: { store.send(.distanceFilterChanged($0)) },
                onGainChanged: { store.send(.elevationGainFilterChanged($0)) },
                onClearAll: { store.send(.allFiltersCleared) }
            )
                .navigationTitle("Filter Routes")
                .navigationBarTitleDisplayMode(.inline)
                .sheetCloseButton { store.send(.filterSheetPresentationChanged(false)) }
        }
    }
}

/// The filter sheet's sliders, for either of S19's tabs (#634): each passes its own filter,
/// domain and actions, read in its presented body.
struct RouteFilterSheetBody: View {
    let filter: RouteFilter
    let domain: RouteFilterDomain?
    let unitSystem: UnitSystem
    /// Any filter on, the Local tab's map area included: what enables Clear All.
    let isFiltered: Bool
    let onDistanceChanged: (ClosedRange<Double>) -> Void
    let onGainChanged: (Double) -> Void
    let onClearAll: () -> Void

    var body: some View {
        Form {
            if let domain {
                Section("Distance") {
                    distanceRow(domain)
                }
                // Hidden rather than empty when no saved route carries an elevation: a GPX
                // library exported without `<ele>` is ordinary, and a slider with nothing
                // behind it invites a filter that cannot do anything.
                if let gainRange = domain.elevationGain, let gainStep = domain.elevationGainStep {
                    Section("Elevation Gain") {
                        gainRow(range: gainRange, step: gainStep)
                    }
                }
            }
            Section {
                Button("Clear All Filters", action: onClearAll)
                    .disabled(!isFiltered)
            }
        }
    }

    private func distanceRow(_ domain: RouteFilterDomain) -> some View {
        // Nil means unset, which on the sliders is the domain at full width.
        let range = filter.distanceMeters ?? domain.distance
        return VStack(alignment: .leading, spacing: Spacing.sm) {
            valueLabels(leading: distanceText(range.lowerBound),
                        trailing: distanceText(range.upperBound))
            RangeSlider(
                lowerValue: Binding(
                    get: { range.lowerBound },
                    set: { onDistanceChanged(min($0, range.upperBound)...range.upperBound) }
                ),
                upperValue: Binding(
                    get: { range.upperBound },
                    set: { onDistanceChanged(range.lowerBound...max($0, range.lowerBound)) }
                ),
                in: domain.distance,
                step: domain.distanceStep,
                lowerLabel: "Minimum distance",
                upperLabel: "Maximum distance",
                format: distanceText
            )
        }
        .padding(.vertical, Spacing.xs)
    }

    private func gainRow(range: ClosedRange<Double>, step: Double) -> some View {
        let maximum = filter.maxElevationGainMeters ?? range.upperBound
        return VStack(alignment: .leading, spacing: Spacing.sm) {
            valueLabels(leading: "Up to", trailing: elevationText(maximum))
            RangeSlider(
                upperValue: Binding(
                    get: { maximum },
                    set: { onGainChanged($0) }
                ),
                in: range,
                step: step,
                label: "Maximum elevation gain",
                format: elevationText
            )
            Text("Routes with no elevation data are always shown.")
                .font(.caption)
                .foregroundStyle(Color.cyTextSecondary)
        }
        .padding(.vertical, Spacing.xs)
    }

    /// Side by side while they fit, stacked once Dynamic Type makes them collide.
    private func valueLabels(leading: String, trailing: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                Text(leading)
                Spacer(minLength: Spacing.sm)
                Text(trailing)
            }
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(leading)
                Text(trailing)
            }
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(Color.cyTextPrimary)
    }

    private func distanceText(_ meters: Double) -> String {
        distanceLabel(meters, unitSystem)
    }

    private func elevationText(_ meters: Double) -> String {
        elevationLabel(meters, unitSystem)
    }
}

// MARK: - Rows and map

private struct RoutesMapView: View {
    /// What to draw — the sheet-filtered set, so the map and the list agree about distance and
    /// gain while the map still shows everything outside the captured viewport.
    let routes: [RouteSummary]
    /// Everything saved. Framing and the "this viewport excludes nothing" test both read this
    /// rather than `routes`, so changing a slider cannot move the camera.
    let allRoutes: [RouteSummary]
    let polylines: [UUID: [RouteCoordinate]]
    let riderCoordinate: Coordinate?
    /// Where the rider left the map last time. Restoring it is what stops the map filter from
    /// re-capturing a viewport nobody chose.
    let storedViewport: RouteBounds?
    let onRegionChanged: (RouteBounds?) -> Void

    /// This view is torn down and rebuilt on every list/map toggle, because it lives inside an
    /// `if store.showsMap`. Before the seed below, that meant re-opening the map re-framed on
    /// the rider — so panning to another city, switching to the list and back silently replaced
    /// the captured viewport with the rider's own region, changing the filter with no gesture.
    @State private var position: MapCameraPosition?
    @State private var visibleBounds: RouteBounds?
    /// What one screen point covers on the ground, measured from the map on every camera frame,
    /// so the arrows hold their size through a pinch (#341).
    @State private var metersPerPoint: Double?
    /// Each shown route's arrows, placed for `visibleBounds`. Kept here rather than placed in the
    /// map's content because placing walks every route, and the content is redrawn whenever
    /// `metersPerPoint` changes.
    @State private var arrowsByRoute: [UUID: RouteDirectionMarkers.Arrows] = [:]
    @State private var restoredStoredViewport = false
    @State private var hasCenteredOnRider = false
    /// What `onAppear` framed. A late rider fix re-centres only while the camera is still
    /// sitting on it — otherwise a fix that resolves a second after the map opens throws away
    /// a pan the rider has already made and captures a viewport they never chose.
    @State private var seededBounds: RouteBounds?
    /// A ride can start from this map, which then stays up beneath the dashboard (#800). The rider's
    /// dot and a camera following it would redraw it for the whole ride, so both stop until it shows.
    @Environment(\.isUnderDashboard) private var isUnderDashboard
    /// The camera that was following the rider when the dashboard covered it, to put back.
    @State private var followingPosition: MapCameraPosition?

    private var seedRegion: MKCoordinateRegion {
        if let storedViewport { return RoutesMapCamera.region(for: storedViewport) }
        return RoutesMapCamera.region(riderCoordinate: riderCoordinate, routes: allRoutes)
    }

    var body: some View {
        MapReader { proxy in
            map(proxy: proxy)
        }
        .onAppear {
            guard position == nil else { return }
            restoredStoredViewport = storedViewport != nil
            let region = seedRegion
            position = .region(region)
            seededBounds = RoutesMapCamera.bounds(for: region)
            // Reported explicitly rather than waiting on `.onMapCameraChange`: if that does not
            // fire on the first settle, the captured viewport would be nil and the map filter
            // would silently never apply.
            report(region)
        }
        .onChange(of: riderCoordinate) { _, fix in
            // Only on a first-ever open, and only once: after this the camera belongs to the
            // rider's gestures, and a restored viewport outranks a late-arriving fix.
            guard let fix, !restoredStoredViewport, !hasCenteredOnRider,
                  visibleBounds == seededBounds
            else { return }
            hasCenteredOnRider = true
            let region = RoutesMapCamera.region(riderCoordinate: fix, routes: allRoutes)
            position = .region(region)
            report(region)
        }
        .onChange(of: isUnderDashboard) { _, isUnderDashboard in
            if isUnderDashboard {
                guard let position, position.followsUserLocation, let visibleBounds else { return }
                followingPosition = position
                self.position = .region(RoutesMapCamera.region(for: visibleBounds))
            } else if let followingPosition {
                position = followingPosition
                self.followingPosition = nil
            }
        }
        // Placed when the viewport settles, when geometry lands, or when the filter changes what
        // is shown — never per frame.
        .onChange(of: visibleBounds, initial: true) { placeArrows() }
        .onChange(of: polylines) { placeArrows() }
        .onChange(of: routes.map(\.id)) { placeArrows() }
    }

    private func map(proxy: MapProxy) -> some View {
        Map(
            position: Binding(get: { position ?? .region(seedRegion) }, set: { position = $0 }),
            // Pitch and rotation are both off. `MapCameraUpdateContext.region` is the
            // axis-aligned box around the visible *frustum*: pitched, it runs to the horizon and
            // would match nearly every saved route while the screen showed a narrow wedge, and
            // rotated, it is wider than the screen. Either way the filter and the arrow spacing
            // would read the wrong viewport. A route-browsing map loses nothing by dropping them.
            interactionModes: [.pan, .zoom]
        ) {
            if !isUnderDashboard { UserAnnotation() }
            ForEach(routes) { route in
                if let coordinates = polylines[route.id], !coordinates.isEmpty {
                    RouteMapContent(coordinates: coordinates,
                                    startTitle: route.name,
                                    arrows: arrowsByRoute[route.id] ?? .none,
                                    metersPerPoint: metersPerPoint)
                } else if RouteMapContent.drawsFlags(atMetersPerPoint: metersPerPoint) {
                    // Geometry arrives after the routes do, so a pin stands in until it lands —
                    // only where the route's own flag would draw (#715), or a zoomed-out map
                    // flashes pins that vanish as the geometry lands.
                    Marker(route.name, systemImage: "flag.fill",
                           coordinate: markerCoordinate(for: route))
                        .tint(.cyPrimary)
                }
            }
        }
        .mapStyle(.standard(elevation: .realistic))
        .mapControls {
            MapUserLocationButton(); MapCompass(); MapScaleView()
        }
        .measuresMapScale(proxy, into: $metersPerPoint)
        .onMapCameraChange(frequency: .onEnd) { context in
            report(context.region)
        }
    }

    private func placeArrows() {
        var placed: [UUID: RouteDirectionMarkers.Arrows] = [:]
        for route in routes {
            guard let coordinates = polylines[route.id], !coordinates.isEmpty else { continue }
            placed[route.id] = RouteDirectionMarkers.arrows(coordinates: coordinates,
                                                            visibleBounds: visibleBounds)
        }
        arrowsByRoute = placed
    }

    /// The arrows need the raw viewport whatever it holds; the filter is absent when the
    /// viewport already shows everything. Two answers, so two calls.
    private func report(_ region: MKCoordinateRegion) {
        visibleBounds = RoutesMapCamera.bounds(for: region)
        onRegionChanged(RoutesMapCamera.filterBounds(for: region, routes: allRoutes))
    }

    /// The route's first point once its polyline is loaded; until then the centre of the
    /// bounding box `RouteSummary` already carries, so every route has a pin immediately once the
    /// map is zoomed in far enough for flags.
    private func markerCoordinate(for route: RouteSummary) -> CLLocationCoordinate2D {
        if let first = polylines[route.id]?.first { return first.coordinate2D }
        let center = route.bounds.center
        return CLLocationCoordinate2D(latitude: center.latitude, longitude: center.longitude)
    }
}

/// Every preview hosts S19 in `RoutesSplitView`, as the app does. In this one a tapped row
/// pushes a fully loaded S20 — geometry for every route, and previous rides for "Summit Climb" —
/// which is the quickest way to look at the route detail map, since no snapshot can pin it.
#Preview("Routes — List") {
    RoutesSplitView(store: Store(initialState: RoutesFeature.State()) {
        RoutesFeature()
    } withDependencies: {
        $0.persistenceClient = .mock(
            routes: RouteSummary.previewRoutes,
            routeDetails: RouteDetail.previewRouteDetails,
            ridesByRoute: [RouteSummary.previewRoutes[1].id: RouteRideSummary.previewRides]
        )
    })
}

#Preview("Routes — Empty") {
    RoutesSplitView(store: Store(initialState: RoutesFeature.State()) { RoutesFeature() })
}

/// Geometry included, so the map draws real polylines with their direction arrows and end
/// flags rather than the bare pins a summary-only mock produces. "River Loop" is closed, which
/// is the case `RouteMapContent` collapses to a single flag.
#Preview("Routes — Map") {
    RoutesSplitView(store: Store(initialState: RoutesFeature.State(showsMap: true)) {
        RoutesFeature()
    } withDependencies: {
        $0.persistenceClient = .mock(routes: RouteSummary.previewRoutes,
                                     routeDetails: RouteDetail.previewRouteDetails)
    })
}

#Preview("Routes — Filtered list") {
    RoutesSplitView(store: Store(
        initialState: {
            var state = RoutesFeature.State()
            state.routes = RouteSummary.previewRoutes
            state.hasLoaded = true
            state.filter = RouteFilter(distanceMeters: 20_000...40_000,
                                       maxElevationGainMeters: nil)
            state.mapFilterBounds = RouteBounds(minLatitude: 37.30, maxLatitude: 37.40,
                                                minLongitude: -122.06, maxLongitude: -121.97)
            state.mapFilteredRouteIDs = Set(RouteSummary.previewRoutes.prefix(2).map(\.id))
            return state
        }()
    ) {
        RoutesFeature()
    } withDependencies: {
        $0.persistenceClient = .mock(routes: RouteSummary.previewRoutes)
    })
}


/// The history store, which routes live in, didn't open (#206). Its own in-memory storage, so
/// the status can't leak into the other previews.
#Preview("Routes — history unavailable") {
    withDependencies {
        $0.defaultInMemoryStorage = InMemoryStorage()
    } operation: {
        @Shared(.persistentStoreStatus) var storeStatus
        $storeStatus.withLock {
            $0 = PersistentStoreStatus(history: StoreFailure(storeURL: URL(filePath: "/dev/null"), reason: "preview"))
        }
        return RoutesSplitView(store: Store(initialState: RoutesFeature.State()) { RoutesFeature() })
    }
}
