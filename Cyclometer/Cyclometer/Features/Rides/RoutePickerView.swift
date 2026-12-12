import ComposableArchitecture
import SwiftUI

/// S05.2 — the Route picker, pushed from the Start sheet's Route row (#196).
///
/// `Design.sketch` draws the frame — the title "Routes", a back button and the source tabs (#636)
/// — and leaves the body blank. The body is S19's own rows, on both tabs, so a route looks the
/// same wherever the rider meets it.
///
/// This view owns only what a snapshot must not run: the read. The screen itself is
/// `RoutePickerList`, as S20's is `RouteDetailList`.
struct RoutePickerView: View {
    let store: StoreOf<RoutePickerFeature>

    var body: some View {
        RoutePickerList(store: store)
            .navigationTitle("Routes")
            .navigationBarTitleDisplayMode(.inline)
            .task { await store.send(.task).finish() }
    }
}

/// S05.2's content: everything except the read, so a snapshot renders it from seeded state without
/// one landing mid-capture — and without a title, since an inline title renders white in an
/// offscreen capture.
struct RoutePickerList: View {
    @Bindable var store: StoreOf<RoutePickerFeature>

    var body: some View {
        // The tabs sit under the title and above whichever tab shows, as on S19 (#636).
        VStack(spacing: 0) {
            if store.isStravaConnected {
                Picker("Routes", selection: $store.source.sending(\.sourceChanged)) {
                    Text("Local").tag(RouteSource.local)
                    Text("Strava").tag(RouteSource.strava)
                }
                .pickerStyle(.segmented)
                // Held while a Strava route is fetched, as the tab's other rows are: its answer
                // chooses the route and pops, which must not land under the Local tab.
                .disabled(store.strava.opening != nil)
                .padding(.horizontal, Spacing.lg)
                .padding(.bottom, Spacing.sm)
            }
            if store.showsStrava {
                StravaRoutesList(store: store.scope(state: \.strava, action: \.strava),
                                 accessory: .selection(store.selection?.id))
            } else {
                localRoutes
            }
        }
        .toolbar {
            // On every tab, and whatever the read did, so a route S20 seeded can still be cleared
            // when the library can't be read (#636). It does what the None row did: clears the
            // choice and goes back.
            ToolbarItem(placement: .topBarTrailing) {
                Button("None") { store.send(.routeTapped(nil)) }
                    // No row carries the free ride's checkmark any more; VoiceOver still hears it.
                    .accessibilityAddTraits(store.selection == nil ? .isSelected : [])
            }
        }
        .onChange(of: store.isStravaConnected) { _, isConnected in
            store.send(.stravaConnectionChanged(isConnected))
        }
    }

    /// The Local tab, which is the whole screen with no service connected. Plain, as the Strava
    /// tab's list is, so the two tabs look alike.
    private var localRoutes: some View {
        List {
            // One of three screens: nothing before the first read; the routes, or an empty
            // library, after it; and a failure that never claims the library is empty.
            switch store.library {
            case .loading:
                EmptyView()
            case .loaded(let routes):
                if routes.isEmpty {
                    message("No Routes", systemImage: RouteLibrary.symbolName,
                            "Import a route in the Routes tab, or connect a service.") { EmptyView() }
                } else {
                    Section {
                        ForEach(routes) { route in
                            // By id, not by value: the reference is only ever a pointer to the route.
                            ChoiceRow(isSelected: store.selection?.id == route.id) {
                                store.send(.routeTapped(route))
                            } label: {
                                RouteRow(route: route, thumbnail: store.thumbnails[route.id],
                                         unitSystem: store.unitSystem,
                                         isNew: store.newRouteIDs.contains(route.id))
                            }
                            .onAppear { store.send(.rowAppeared(route.id)) }
                        }
                    }
                }
            case .failed:
                message(RouteLibrary.loadFailedTitle, systemImage: "exclamationmark.triangle",
                        RouteLibrary.loadFailedMessage) {
                    Button("Try Again") { store.send(.retryButtonTapped) }
                }
            }
        }
        .listStyle(.plain)
    }

    /// A message in place of the routes section, on the list's own background.
    private func message<Actions: View>(
        _ title: String,
        systemImage: String,
        _ description: String,
        @ViewBuilder actions: () -> Actions
    ) -> some View {
        Section {
            ContentUnavailableView {
                Label(title, systemImage: systemImage)
            } description: {
                Text(description)
            } actions: {
                actions()
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        }
    }
}

/// One choice: its label, and a checkmark on the chosen one.
private struct ChoiceRow<Content: View>: View {
    let isSelected: Bool
    let action: () -> Void
    @ViewBuilder let label: Content

    var body: some View {
        Button(action: action) {
            // The Strava tab's row spacing, so the checkmarks line up across the tabs.
            HStack(spacing: Spacing.sm) {
                label
                    .frame(maxWidth: .infinity, alignment: .leading)
                SelectionCheckmark(isSelected: isSelected)
            }
            .contentShape(Rectangle())
        }
        // A `Button` in a `List` draws its label in the accent colour; the rows keep their own.
        .foregroundStyle(Color.cyTextPrimary)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Previews

// No `PersistenceClient.previewValue`: without the mock a preview reads the live store.
#Preview("Route Picker") {
    withDependencies {
        $0.defaultFileStorage = .inMemory
    } operation: {
        NavigationStack {
            RoutePickerView(
                store: Store(
                    initialState: RoutePickerFeature.State(selection: RouteSummary.previewRoutes[1].reference)
                ) {
                    RoutePickerFeature()
                } withDependencies: {
                    $0.persistenceClient = .mock(routes: RouteSummary.previewRoutes)
                }
            )
        }
    }
}

#Preview("Route Picker — empty library") {
    withDependencies {
        $0.defaultFileStorage = .inMemory
    } operation: {
        NavigationStack {
            RoutePickerView(
                store: Store(initialState: RoutePickerFeature.State()) {
                    RoutePickerFeature()
                } withDependencies: {
                    $0.persistenceClient = .mock(routes: [])
                }
            )
        }
    }
}

/// A picker with Strava connected (#636), reading mock routes from both sources.
@MainActor
private func connectedPreview(selection: RouteReference?) -> some View {
    let storage = FileStorage.inMemory
    let store = withDependencies {
        $0.defaultFileStorage = storage
    } operation: {
        @Shared(.appPreferences) var preferences
        $preferences.withLock {
            $0.connectedServices = [ConnectedService(serviceType: .strava, keychainIdentifier: "strava", athleteID: "1",
                                                     grantedScopes: ["read", "read_all"], connectedAt: .now)]
        }
        return Store(initialState: RoutePickerFeature.State(selection: selection)) {
            RoutePickerFeature()
        } withDependencies: {
            $0.defaultFileStorage = storage
            $0.persistenceClient = .mock(routes: RouteSummary.previewRoutes)
            $0.strava = .mock(routes: [
                StravaRouteSummary(routeID: "1", name: "Berkeley Hills Loop", distanceMeters: 48_211,
                                   elevationGainMeters: 812, type: 1, isPrivate: false, isStarred: true),
                StravaRouteSummary(routeID: "2", name: "Bay Trail Out and Back", distanceMeters: 31_400,
                                   elevationGainMeters: 42, type: 1, isPrivate: true, isStarred: false),
            ])
        }
    }
    return NavigationStack { RoutePickerView(store: store) }
}

#Preview("Strava connected — Local tab") {
    connectedPreview(selection: RouteSummary.previewRoutes[1].reference)
}

#Preview("Strava connected — Strava route chosen") {
    connectedPreview(selection: RouteReference(id: StravaConfig.routeUUID("1"), name: "Berkeley Hills Loop"))
}

#Preview("Strava connected — Dark") {
    connectedPreview(selection: nil)
        .preferredColorScheme(.dark)
}
