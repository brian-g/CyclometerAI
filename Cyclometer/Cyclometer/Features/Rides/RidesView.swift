import SwiftUI
import MapKit
import Charts
import ComposableArchitecture

struct RidesView: View {
    @Bindable var store: StoreOf<RidesFeature>
    let onStartRide: () -> Void
    /// What the row dates are relative to. Snapshots pin it; the app leaves it nil and each
    /// row follows the clock (#291).
    var now: Date?
    /// A ride is recording, so the stores can't be reset under it (#206).
    var isResetDisabled: Bool = false

    var body: some View {
        Group {
            if store.storeStatus.history != nil {
                HistoryUnavailableView(isResetDisabled: isResetDisabled) {
                    store.send(.resetStoreButtonTapped)
                }
            } else if store.hasLoaded && store.rides.isEmpty {
                emptyRides
            } else {
                rideList
            }
        }
        // Around every state of the tab, the empty list included (#789).
        .safeAreaBar(edge: .top) {
            if let daysLeft = store.trialBannerDaysLeft {
                TrialBanner(
                    daysLeft: daysLeft,
                    price: store.trialBannerPrice,
                    onUnlock: { store.send(.trialBannerTapped) },
                    onDismiss: { store.send(.trialBannerDismissed) }
                )
                .task { await store.send(.trialBannerAppeared).finish() }
            }
        }
        .navigationTitle("Rides")
        .task { store.send(.task) }
        .task {
            for await _ in NotificationCenter.default.notifications(named: .NSCalendarDayChanged) {
                store.send(.dayChanged)
            }
        }
        .sheet(item: $store.scope(state: \.paywall, action: \.paywall), onDismiss: {
            store.send(.paywallClosed)
        }) { paywall in
            PaywallView(store: paywall)
        }
    }

    private var rideList: some View {
        // Selection opens the ride in the detail column (#747): beside the list on a wide display,
        // pushed over it on a narrow one, where a row keeps the link's chevron.
        List(selection: $store.selectedRideID.sending(\.selectionChanged)) {
            if store.storeStatus.tracks != nil {
                TracksUnavailableNotice(isResetDisabled: isResetDisabled) {
                    store.send(.resetStoreButtonTapped)
                }
            }
            if let periods = store.periods {
                ForEach(store.sections) { section in
                    Section {
                        ForEach(section.rides, content: row)
                    } header: {
                        Text(periods.title(of: section.id))
                    }
                    // No line under a group's last row: the next header already divides them.
                    .listSectionSeparator(.hidden, edges: .bottom)
                }
            }
        }
        .listStyle(.plain)
    }

    private func row(_ ride: RideListSummary) -> some View {
        NavigationLink(value: ride.id) {
            RideRow(ride: ride, thumbnail: store.thumbnails[ride.id],
                    unitSystem: store.unitSystem, now: now)
        }
        .onAppear { store.send(.rowAppeared(ride.id)) }
        // Leading Sync (#632), for a failed upload or a ride never sent. §S14's Make
        // Route waits on a route-from-ride model (#248).
        .swipeActions(edge: .leading) {
            if store.state.offersSync(ride) {
                Button {
                    store.send(.syncSwiped(ride.id))
                } label: {
                    Label("Sync", systemImage: "arrow.triangle.2.circlepath")
                }
                .tint(Color.cyInfo)
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                deleteRide(ride.id)
            } label: {
                Label("Delete", systemImage: "trash")
            }
            // `role: .destructive` alone is not enough: the app-wide `.tint` wins
            // over the role inside a swipe action, so Delete rendered in the brand
            // green.
            .tint(Color.cyDestructive)
        }
    }

    private var emptyRides: some View {
        ContentUnavailableView {
            Label("No Rides Yet", systemImage: "figure.outdoor.cycle")
        } description: {
            Text("Your completed rides will appear here. Tap the Start Ride button below to get started!")
        } actions: {
            Button {
                onStartRide()
            } label: {
                Label("Start Ride", systemImage: "play.fill")
            }
            .labelStyle(.titleAndIcon)
            .buttonStyle(.borderedProminent)
            .tint(.cyPrimary)
        }
    }

    /// Goes through the reducer, which used to call `modelContext.delete(ride)` straight
    /// from here — that removed the one SwiftData row and left the ride's GPX file, its
    /// CoreData track points and its vehicle-pass events behind — nothing else knew the
    /// ride was gone (#261).
    private func deleteRide(_ id: UUID) {
        store.send(.deleteRecordedRide(id))
    }
}

// MARK: - Split view

/// The Rides tab (#747): S14 beside S15 on a wide display, such as an open iPhone Duo, and collapsed
/// to one stack on a narrow one, where a row pushes S15 as it always has (#251). S15 is the root of
/// the detail column's stack, and its Route row pushes S20 over it (#426). One definition for the
/// app, the previews and the snapshot tests, for the reason `RoutesSplitView` gives: a
/// `NavigationLink(state:)` outside a store-powered stack reports an issue and cannot push.
struct RidesSplitView: View {
    @Bindable var store: StoreOf<RidesFeature>
    /// Hides Start Ride while a ride records, as every tab does.
    var isStartRideHidden: Bool = false
    var onStartRide: () -> Void = {}
    /// See `RidesView.now`.
    var now: Date?

    var body: some View {
        // Both columns always (#747): with the sidebar toggle gone, a list the system hid could not
        // come back, and side by side keeps the detail from sliding over it.
        NavigationSplitView(columnVisibility: .constant(.all), preferredCompactColumn: compactColumn) {
            RidesView(store: store, onStartRide: onStartRide, now: now, isResetDisabled: isStartRideHidden)
                .startRideToolbarItem(isHidden: isStartRideHidden, action: onStartRide)
                // The list keeps the whole column (#747): the system's sidebar toggle crowded this
                // toolbar into overflow on an open iPhone Duo, and hiding the list has no use here.
                .toolbar(removing: .sidebarToggle)
        } detail: {
            NavigationStack(path: $store.scope(state: \.path, action: \.path)) {
                if let detailStore = store.scope(state: \.detail, action: \.detail.presented) {
                    RideDetailView(store: detailStore)
                        // A fresh S15 for each ride picked, not the last one's view state.
                        .id(detailStore.summary.id)
                } else {
                    ContentUnavailableView("Select a Ride", systemImage: "figure.outdoor.cycle")
                }
            } destination: { pathStore in
                RideRoutePathView(store: pathStore, isUseRouteHidden: isStartRideHidden)
            }
        }
        .navigationSplitViewStyle(.balanced)
    }

    /// Which column a narrow display shows: the detail while a ride is open in it, so Open Ride
    /// pushes it too. SwiftUI sets it back to the sidebar as the rider leaves S15, which closes it.
    /// A `Binding(get:set:)` because the setter turns a column into the list's selection.
    private var compactColumn: Binding<NavigationSplitViewColumn> {
        Binding(
            get: { store.detail == nil ? .sidebar : .detail },
            set: { if $0 == .sidebar { store.send(.selectionChanged(nil)) } }
        )
    }
}

// MARK: - Ride Row

/// One ride in S14, laid out as `Design.sketch`'s S14 frame: thumbnail, name over date, then
/// time and distance side by side, each a small `HeroNumber` with its label beneath (#248).
/// Everything is formatted here from the stored values, so a units change in S12 shows on
/// the next render without a reload.
struct RideRow: View {
    let ride: RideListSummary
    let thumbnail: MapThumbnail?
    let unitSystem: UnitSystem
    /// See `RidesView.now`.
    let now: Date?

    /// Hours and minutes, no seconds ("0:45", "1:18") — a list reads at a glance, and the
    /// narrower value leaves the name room. Truncated like a ride clock, not rounded, so a
    /// 1:18:32 ride doesn't read as 1:19.
    private var elapsed: String {
        Duration.seconds(ride.durationSeconds)
            .formatted(.time(pattern: .hourMinute(padHourToLength: 1, roundSeconds: .down)))
    }

    private func dateText(now: Date) -> some View {
        Text(RideDateText.text(for: ride.startedAt, now: now))
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .lineLimit(1)
    }

    /// Instead of the map for a ride that went nowhere (#831), on the tile `MapThumbnailView` shows
    /// for a missing image.
    private var indoorIcon: some View {
        Image(systemName: "figure.indoor.cycle")
            .font(.title)
            .foregroundStyle(Color.cyTextSecondary)
            .frame(width: Spacing.rideThumbnail, height: Spacing.rideThumbnail)
            .background(Color.cyBgTertiary, in: RoundedRectangle(cornerRadius: Spacing.cornerSm, style: .continuous))
            .accessibilityLabel("Indoor ride")
    }

    var body: some View {
        HStack(spacing: Spacing.sm) {
            if ride.isIndoor {
                indoorIcon
            } else {
                MapThumbnailView(thumbnail: thumbnail)
            }
            VStack(alignment: .leading, spacing: Spacing.sm) {
                // S10 names every ride it shows (#249), but one recorded before it, or closed
                // out at launch, has a "" `title` — a blank row would read as broken.
                Text(ride.title.isEmpty ? "Ride" : ride.title)
                    .font(.headline)
                    .lineLimit(1)
                if let now {
                    dateText(now: now)
                } else {
                    // A `now` taken when the view was built would keep a list left open past
                    // midnight on the day before (#291). The timeline re-reads the clock each
                    // minute while the row is on screen, and again when it comes back.
                    TimelineView(.everyMinute) { context in
                        dateText(now: context.date)
                    }
                }
            }
            Spacer(minLength: Spacing.sm)
            // Fixed-size so the name and date truncate first — a clipped "1:1…" is no reading
            // at all. A minimum column width keeps values right-aligned down the list for the
            // common widths; a longer one (100 mi and up) widens only its own row.
            HStack(alignment: .top, spacing: Spacing.xs) {
                HeroNumber(elapsed, unit: "time")
                    .heroNumberSize(.small)
                    .layout(.vertical)
                    .frame(minWidth: Spacing.rideMetric, alignment: .trailing)
                HeroNumber(unitSystem.distance(fromMeters: ride.distanceMeters),
                           unit: unitSystem.distanceLabel)
                    .heroNumberSize(.small)
                    .layout(.vertical)
                    .frame(minWidth: Spacing.rideMetric, alignment: .trailing)
            }
            .fixedSize()
        }
    }
}

// MARK: - Chart Views

struct ElevationProfileView: View {
    let samples: [Double]
    /// The unit `samples` are already in. This view plots and labels; it does not convert. S20
    /// follows the S12 units picker (#195), while ride history's demo data is in feet.
    let unitLabel: String
    private var points: [ElevationPoint] { ElevationPoint.points(from: samples) }
    var body: some View {
        Chart(points) { point in
            AreaMark(x: .value("Distance", point.distance), y: .value("Elevation", point.elevation))
                .foregroundStyle(Color.cyPrimary.opacity(0.18)).interpolationMethod(.catmullRom)
            LineMark(x: .value("Distance", point.distance), y: .value("Elevation", point.elevation))
                .foregroundStyle(Color.cyPrimary)
                .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                .interpolationMethod(.catmullRom)
        }
        .chartXAxis(.hidden)
        .chartYAxis {
            AxisMarks(position: .leading, values: [samples.min() ?? 0, samples.max() ?? 1]) { value in
                AxisValueLabel { if let e = value.as(Double.self) { Text("\(Int(e)) \(unitLabel)").monospacedDigit() } }
            }
        }
    }
}

// MARK: - Supporting Types

// Identified by sample index, so the same samples give Charts the same identities on every
// rebuild — a fresh `UUID()` per point defeated its diffing (#348).
struct ElevationPoint: Identifiable, Equatable {
    let distance: Int; let elevation: Double
    var id: Int { distance }

    static func points(from samples: [Double]) -> [ElevationPoint] {
        samples.enumerated().map { ElevationPoint(distance: $0.offset, elevation: $0.element) }
    }
}

#Preview("Rides") {
    ridesPreview()
}

#Preview("Rides — dark") {
    ridesPreview()
        .preferredColorScheme(.dark)
}

@MainActor
private func ridesPreview() -> some View {
    let rides = [
        RideListSummary(id: UUID(), title: "River Loop", startedAt: .now.addingTimeInterval(-86_400),
                        distanceMeters: 36_050, durationSeconds: 4_712),
        RideListSummary(id: UUID(), title: "Summit Climb", startedAt: .now.addingTimeInterval(-3 * 86_400),
                        distanceMeters: 51_200, durationSeconds: 7_865),
        RideListSummary(id: UUID(), title: "Trainer Intervals", startedAt: .now.addingTimeInterval(-5 * 86_400),
                        distanceMeters: 24_100, durationSeconds: 3_600, isIndoor: true),
        RideListSummary(id: UUID(), title: "Lakeshore", startedAt: .now.addingTimeInterval(-8 * 86_400),
                        distanceMeters: 28_970, durationSeconds: 3_905),
        RideListSummary(id: UUID(), title: "Farm Roads", startedAt: .now.addingTimeInterval(-9 * 86_400),
                        distanceMeters: 45_060, durationSeconds: 6_130),
        RideListSummary(id: UUID(), title: "Century", startedAt: .now.addingTimeInterval(-60 * 86_400),
                        distanceMeters: 161_000, durationSeconds: 21_845)
    ]
    // Seeded through the client, not `RidesFeature.State(rides:)` directly: the view's
    // own `.task` fires regardless and would otherwise reload through an unmocked
    // `persistenceClient`, clobbering seeded state with an empty list almost immediately.
    return withDependencies {
        $0.persistenceClient = .mock(rides: rides)
    } operation: {
        RidesSplitView(
            store: Store(initialState: RidesFeature.State()) { RidesFeature() },
            onStartRide: {}
        )
    }
}

#Preview("Rides — empty") {
    withDependencies {
        $0.persistenceClient = .mock()
    } operation: {
        RidesSplitView(
            store: Store(initialState: RidesFeature.State()) { RidesFeature() },
            onStartRide: {}
        )
    }
}

/// The history store didn't open (#206). Its own in-memory storage, so the status can't leak
/// into the other previews.
#Preview("Rides — history unavailable") {
    withDependencies {
        $0.defaultInMemoryStorage = InMemoryStorage()
        $0.persistenceClient = .mock()
    } operation: {
        @Shared(.persistentStoreStatus) var storeStatus
        $storeStatus.withLock {
            $0 = PersistentStoreStatus(history: StoreFailure(storeURL: URL(filePath: "/dev/null"), reason: "preview"))
        }
        return RidesSplitView(
            store: Store(initialState: RidesFeature.State()) { RidesFeature() },
            onStartRide: {}
        )
    }
}

/// Only the track store didn't open (#206): the list, led by its notice.
#Preview("Rides — tracks unavailable") {
    withDependencies {
        $0.defaultInMemoryStorage = InMemoryStorage()
        $0.persistenceClient = .mock(rides: [
            RideListSummary(id: UUID(), title: "River Loop", startedAt: .now.addingTimeInterval(-86_400),
                            distanceMeters: 36_050, durationSeconds: 4_712)
        ])
    } operation: {
        @Shared(.persistentStoreStatus) var storeStatus
        $storeStatus.withLock {
            $0 = PersistentStoreStatus(tracks: StoreFailure(storeURL: URL(filePath: "/dev/null"), reason: "preview"))
        }
        return RidesSplitView(
            store: Store(initialState: RidesFeature.State()) { RidesFeature() },
            onStartRide: {}
        )
    }
}
