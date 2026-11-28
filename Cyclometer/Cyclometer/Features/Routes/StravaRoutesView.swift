import ComposableArchitecture
import SwiftUI

/// S19's Strava tab (#634, UX.md §S19): the rider's Strava ride routes, a row per route as on the
/// Local tab, with no swipes, filter or map: nothing here is the rider's to delete, and only
/// opening a route fetches its line. Tapping a row fetches it when it isn't cached, then S20.
struct StravaRoutesList: View {
    @Bindable var store: StoreOf<StravaRoutesFeature>

    var body: some View {
        let items = store.items
        Group {
            if store.isEmpty {
                ContentUnavailableView {
                    Label("No Routes on Strava", systemImage: RouteLibrary.symbolName)
                } description: {
                    Text(store.isMissingPrivateRoutes ? Self.privateRoutesMessage : "Routes you make on Strava appear here.")
                }
            } else if items.isEmpty && store.load != .failed {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    Section {
                        ForEach(items) { item in
                            Button {
                                store.send(.rowTapped(item.id))
                            } label: {
                                HStack(spacing: Spacing.sm) {
                                    RouteRow(strava: item, thumbnail: store.thumbnails[item.id], unitSystem: store.unitSystem)
                                    // The Local tab's rows are navigation links; these fetch first,
                                    // so they draw the link's chevron themselves, and the spinner
                                    // in its place while the route is fetched.
                                    if store.opening == item.id {
                                        ProgressView()
                                    } else {
                                        Image(systemName: "chevron.forward")
                                            .font(.footnote.weight(.semibold))
                                            .foregroundStyle(Color.cyTextTertiary)
                                            .accessibilityHidden(true)
                                    }
                                }
                                .foregroundStyle(Color.cyTextPrimary)
                            }
                            .disabled(store.opening != nil && store.opening != item.id)
                            .onAppear { store.send(.rowAppeared(item.id)) }
                        }
                        if store.load == .loading {
                            ProgressView()
                                .frame(maxWidth: .infinity)
                                .listRowSeparator(.hidden)
                        }
                    }
                    footer
                }
                .listStyle(.plain)
                .refreshable { await store.send(.refresh).finish() }
            }
        }
        .alert($store.scope(state: \.alert, action: \.alert))
        // Not awaited, as `RoutesView`'s own `.task`: the reads it starts are finite, and pushing
        // S20 must not cancel a page in flight.
        .task { store.send(.task) }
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
        scopes: Set<String> = ["read", "read_all"]
    ) -> Self {
        var state = Self()
        state.$preferences.withLock {
            $0.connectedServices = [ConnectedService(serviceType: .strava, keychainIdentifier: "strava", athleteID: "1",
                                                     grantedScopes: scopes, connectedAt: .now)]
        }
        state.rows = rows
        state.load = load
        state.reachedEnd = reachedEnd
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

private func previewList(_ state: StravaRoutesFeature.State) -> some View {
    NavigationStack {
        StravaRoutesList(store: Store(initialState: state) { EmptyReducer() })
            .navigationTitle("Routes")
    }
}

#Preview("Routes") {
    previewList(.preview(rows: StravaRoutesFeature.State.sampleRows))
}

#Preview("No read_all") {
    previewList(.preview(rows: StravaRoutesFeature.State.sampleRows, scopes: ["read"]))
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
