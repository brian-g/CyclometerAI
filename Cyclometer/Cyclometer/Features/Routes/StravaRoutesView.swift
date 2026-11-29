import ComposableArchitecture
import SwiftUI

/// S19's Strava tab (#634, UX.md §S19): the rider's Strava ride routes, a row per route as on the
/// Local tab, with no swipes or map: nothing here is the rider's to delete, and only opening a
/// route fetches its line. Tapping a row fetches it when it isn't cached, then S20. The distance
/// and gain filter is the Local tab's sheet and chips on this tab's own filter; its button is in
/// `RoutesView`'s toolbar.
///
/// S05.2's Strava tab is this list too (#636), its rows choosing rather than opening.
struct StravaRoutesList: View {
    @Bindable var store: StoreOf<StravaRoutesFeature>
    var accessory: RowAccessory = .disclosure

    /// What trails each row, and a spinner in its place while the route is fetched.
    enum RowAccessory: Equatable {
        /// S19: the row opens S20, so it draws the navigation link's chevron.
        case disclosure
        /// S05.2 (#636): the row chooses the route, and the chosen one, by its local id, is
        /// checked as on the Local tab.
        case selection(UUID?)
    }

    var body: some View {
        let items = store.items
        let shown = store.filteredItems
        Group {
            if store.isEmpty {
                ContentUnavailableView {
                    Label("No Routes on Strava", systemImage: RouteLibrary.symbolName)
                } description: {
                    Text(store.isMissingPrivateRoutes ? Self.privateRoutesMessage : "Routes you make on Strava appear here.")
                }
            } else if items.isEmpty && !store.lastReadFailed {
                // The first read only. After a failure the list stays, so Try Again or a pull to
                // refresh doesn't swap it, and its refresh control, for this spinner.
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    Section {
                        ForEach(shown) { item in
                            // Once per row: on S05.2 it hashes the route's id (`routeUUID`).
                            let selected = isSelected(item)
                            Button {
                                store.send(.rowTapped(item.id))
                            } label: {
                                HStack(spacing: Spacing.sm) {
                                    RouteRow(strava: item, thumbnail: store.thumbnails[item.id], unitSystem: store.unitSystem)
                                    if store.opening == item.id {
                                        ProgressView()
                                    } else {
                                        trailing(isSelected: selected)
                                    }
                                }
                                .foregroundStyle(Color.cyTextPrimary)
                            }
                            .disabled(store.opening != nil && store.opening != item.id)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                            .onAppear { store.send(.rowAppeared(item.id)) }
                        }
                        if store.load == .loading {
                            ProgressView()
                                .frame(maxWidth: .infinity)
                                .listRowSeparator(.hidden)
                        }
                    } header: {
                        if store.isFiltered {
                            RouteFilterChips(shown: shown.count, total: items.count, filter: store.filter,
                                             unitSystem: store.unitSystem,
                                             onClearDistance: { store.send(.distanceFilterCleared) },
                                             onClearGain: { store.send(.elevationGainFilterCleared) })
                        }
                    }
                    if store.hasNoMatches {
                        Section {
                            ContentUnavailableView {
                                Label("No Matching Routes", systemImage: "line.3.horizontal.decrease.circle")
                            } description: {
                                Text("No Strava route matches the current filters.")
                            } actions: {
                                // Borderless and tinted by hand: in a list row a plain button takes
                                // the whole row's tap and draws in the label colour.
                                Button("Clear Filters") { store.send(.allFiltersCleared) }
                                    .buttonStyle(.borderless)
                                    .foregroundStyle(Color.cyPrimary)
                            }
                        }
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    }
                    footer
                }
                .listStyle(.plain)
                .refreshable { await store.send(.refresh).finish() }
            }
        }
        .alert($store.scope(state: \.alert, action: \.alert))
        .sheet(isPresented: $store.isFilterSheetPresented.sending(\.filterSheetPresentationChanged)) {
            StravaRouteFilterSheet(store: store)
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
        }
        // Not awaited, as `RoutesView`'s own `.task`: the reads it starts are finite, and pushing
        // S20 must not cancel a page in flight.
        .task { store.send(.task) }
    }

    private func isSelected(_ item: StravaRoutesFeature.Item) -> Bool {
        guard case .selection(let id?) = accessory else { return false }
        return id == StravaConfig.routeUUID(item.id)
    }

    /// The Local tab's rows are navigation links; these fetch first, so on S19 they draw the
    /// link's chevron themselves. On S05.2 the Local tab's checkmark.
    @ViewBuilder
    private func trailing(isSelected: Bool) -> some View {
        switch accessory {
        case .disclosure:
            Image(systemName: "chevron.forward")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.cyTextTertiary)
                .accessibilityHidden(true)
        case .selection:
            SelectionCheckmark(isSelected: isSelected)
        }
    }

    static let privateRoutesMessage = "Private routes need permission to view them. Reconnect Strava in Settings to allow it."

    @ViewBuilder
    private var footer: some View {
        Section {
            if store.load == .failed {
                VStack(spacing: Spacing.sm) {
                    Text(store.rows.isEmpty && !store.items.isEmpty
                         ? "Couldn't reach Strava. Showing routes opened in the last seven days."
                         : "Couldn't reach Strava.")
                    Button("Try Again") { store.send(.retryButtonTapped) }
                        .buttonStyle(.bordered)
                }
                .font(.footnote)
                .foregroundStyle(Color.cyTextSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
            }
            if store.isMissingPrivateRoutes {
                Text(Self.privateRoutesMessage)
                    .font(.footnote)
                    .foregroundStyle(Color.cyTextSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
            PoweredByStravaFooter()
        }
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }
}

/// The Local tab's filter sheet on the Strava tab's filter (#634): the chrome and its close
/// (#335), and the sliders read here, in the presented body, so they follow the store (#144).
private struct StravaRouteFilterSheet: View {
    let store: StoreOf<StravaRoutesFeature>

    var body: some View {
        NavigationStack {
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

extension RouteRow {
    /// A Strava route (#634): its name, distance and gain, as Strava's list gives them. The gain
    /// is worded as the Local tab's summary line words it.
    init(strava item: StravaRoutesFeature.Item, thumbnail: MapThumbnail?, unitSystem: UnitSystem) {
        self.init(
            name: item.name,
            subtitle: item.elevationGainMeters.map { "\(elevationLabel($0, unitSystem)) gain" },
            distanceMeters: item.distanceMeters,
            thumbnail: thumbnail,
            unitSystem: unitSystem
        )
    }
}

// MARK: - Previews

private extension StravaRoutesFeature.State {
    static func preview(
        rows: [StravaRouteSummary] = [],
        load: StravaRoutesFeature.Load = .idle,
        reachedEnd: Bool = true,
        cached: [RouteSummary] = [],
        scopes: Set<String> = ["read", "read_all"],
        filter: RouteFilter = RouteFilter()
    ) -> Self {
        var state = Self()
        state.$preferences.withLock {
            $0.connectedServices = [ConnectedService(serviceType: .strava, keychainIdentifier: "strava", athleteID: "1",
                                                     grantedScopes: scopes, connectedAt: .now)]
        }
        state.rows = rows
        state.load = load
        state.lastReadFailed = load == .failed
        state.reachedEnd = reachedEnd
        state.filter = filter
        state.cached = Dictionary(uniqueKeysWithValues: cached.compactMap { r in r.stravaRouteID.map { ($0, r) } })
        return state
    }

    static let sampleRows = [
        StravaRouteSummary(routeID: "1", name: "Berkeley Hills Loop", distanceMeters: 48_211, elevationGainMeters: 812,
                           type: 1, isPrivate: false, isStarred: true),
        StravaRouteSummary(routeID: "2", name: "Bay Trail Out and Back", distanceMeters: 31_400, elevationGainMeters: 42,
                           type: 1, isPrivate: true, isStarred: false),
    ]
}

private func previewList(_ state: StravaRoutesFeature.State,
                         accessory: StravaRoutesList.RowAccessory = .disclosure) -> some View {
    NavigationStack {
        StravaRoutesList(store: Store(initialState: state) { EmptyReducer() }, accessory: accessory)
            .navigationTitle("Routes")
    }
}

#Preview("Routes") {
    previewList(.preview(rows: StravaRoutesFeature.State.sampleRows))
}

#Preview("Choosing (S05.2)") {
    previewList(.preview(rows: StravaRoutesFeature.State.sampleRows),
                accessory: .selection(StravaConfig.routeUUID("1")))
}

#Preview("No read_all") {
    previewList(.preview(rows: StravaRoutesFeature.State.sampleRows, scopes: ["read"]))
}

#Preview("Filtered") {
    previewList(.preview(rows: StravaRoutesFeature.State.sampleRows, filter: RouteFilter(maxElevationGainMeters: 200)))
}

#Preview("No matches") {
    previewList(.preview(rows: StravaRoutesFeature.State.sampleRows,
                         filter: RouteFilter(distanceMeters: 60_000...80_000)))
}

#Preview("Loading") {
    previewList(.preview(load: .loading, reachedEnd: false))
}

#Preview("Empty") {
    previewList(.preview())
}

#Preview("Offline, cached routes") {
    let cached = RouteSummary.cachedStrava(
        ImportedRoute(name: "Berkeley Hills Loop", terrainDescription: nil, coordinates: [], cuePoints: []),
        stravaRouteID: "1", fetchedAt: .now
    )
    return previewList(.preview(load: .failed, reachedEnd: false, cached: [cached]))
}

#Preview("Dark") {
    previewList(.preview(rows: StravaRoutesFeature.State.sampleRows))
        .preferredColorScheme(.dark)
}
