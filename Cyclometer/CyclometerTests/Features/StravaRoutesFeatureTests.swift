import ComposableArchitecture
import Foundation
import Testing
@testable import Cyclometer

/// S19's Strava tab (#634): the paged list, its refetch after a day, opening a route into the
/// cache, and what a route gone from Strava does. PRD §8.12, TCA.md §4.15.
///
/// The tab's `.task` merges two reads (the cached rows and page 1), so which lands first is up to
/// the scheduler: these tests assert on the state once both have settled, as
/// `RouteDetailFeatureTests` does.
@MainActor
@Suite("StravaRoutesFeature")
struct StravaRoutesFeatureTests {
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)
    private static let hour: TimeInterval = 3_600

    nonisolated static let gpx = Data("""
    <?xml version="1.0" encoding="UTF-8"?>
    <gpx version="1.1" creator="Strava" xmlns="http://www.topografix.com/GPX/1/1">
      <trk><name>GPX Name</name><trkseg>
        <trkpt lat="37.8716" lon="-122.2727"><ele>52</ele></trkpt>
        <trkpt lat="37.8800" lon="-122.2600"><ele>120</ele></trkpt>
        <trkpt lat="37.8900" lon="-122.2500"><ele>240</ele></trkpt>
      </trkseg></trk>
    </gpx>
    """.utf8)

    static func ride(_ id: String, name: String? = nil, type: Int = StravaRouteSummary.rideType) -> StravaRouteSummary {
        StravaRouteSummary(routeID: id, name: name ?? "Route \(id)", distanceMeters: 20_000, elevationGainMeters: 300,
                           type: type, isPrivate: false, isStarred: false)
    }

    /// A cached Strava route, fetched `age` before `now`.
    static func cached(_ id: String, name: String = "Cached", age: TimeInterval) -> RouteSummary {
        .cachedStrava(try! GPXRouteImporter.route(from: gpx).with(name: name), stravaRouteID: id, fetchedAt: now.addingTimeInterval(-age))
    }

    static func account(scopes: Set<String> = Set(StravaConfig.requestedScopes)) -> ConnectedService {
        ConnectedService(serviceType: .strava, keychainIdentifier: "strava", athleteID: "1",
                         grantedScopes: scopes, connectedAt: now)
    }

    /// Strava with `pages` answering `routes`, counting the reads.
    static func strava(pages: [Int: [StravaRouteSummary]] = [:], gpx: [String: Data] = [:],
                       reads: LockIsolated<[Int]> = LockIsolated([]),
                       routeGPXError: (any Error)? = nil) -> StravaClient {
        var client = StravaClient.mock(gpx: gpx)
        client.routes = { page in
            reads.withValue { $0.append(page) }
            return pages[page] ?? []
        }
        if let routeGPXError {
            client.routeGPX = { _ in throw routeGPXError }
        }
        return client
    }

    /// `configure` runs inside the store's storage scope, so the state's `@Shared` preferences
    /// read the seeded account: a state built outside it binds the default storage instead.
    private func makeStore(
        _ configure: (inout StravaRoutesFeature.State) -> Void = { _ in },
        scopes: Set<String> = Set(StravaConfig.requestedScopes),
        strava: StravaClient,
        persistence: PersistenceClient = .mock()
    ) -> TestStoreOf<StravaRoutesFeature> {
        let storage = FileStorage.inMemory
        return withDependencies {
            $0.defaultFileStorage = storage
        } operation: {
            @Shared(.appPreferences) var preferences
            $preferences.withLock { $0.connectedServices = [Self.account(scopes: scopes)] }
            var initial = StravaRoutesFeature.State()
            configure(&initial)
            let store = TestStore(initialState: initial) {
                StravaRoutesFeature()
            } withDependencies: {
                $0.defaultFileStorage = storage
                $0.strava = strava
                $0.persistenceClient = persistence
                $0.date = .constant(Self.now)
                $0.mapSnapshotClient = .testValue
            }
            store.exhaustivity = .off(showSkippedAssertions: false)
            return store
        }
    }

    private func settle(_ store: TestStoreOf<StravaRoutesFeature>) async {
        await store.finish()
        await store.skipReceivedActions(strict: false)
    }

    // MARK: - The list

    @Test("The first show reads page 1 and lists its rides only, in Strava's order")
    func firstShowListsRides() async {
        let kept = LockIsolated<[Set<String>]>([])
        let store = makeStore(
            strava: Self.strava(pages: [1: [Self.ride("a"), Self.ride("run", type: 2), Self.ride("b")]]),
            persistence: .mock(onDeleteStravaRoutesNotIn: { set in kept.withValue { $0.append(set) } })
        )

        await store.send(.task)
        await settle(store)

        #expect(store.state.rows.map(\.routeID) == ["a", "b"])
        #expect(store.state.listFetchedAt == Self.now)
        #expect(store.state.reachedEnd)
        // A short first page is the whole list: the cache keeps only what Strava still lists,
        // runs included, which the tab doesn't show but are still Strava's.
        #expect(kept.value == [["a", "run", "b"]])
    }

    @Test("The last row reads the next page; a short page ends the list and prunes the cache")
    func pagination() async {
        let first = (0..<StravaConfig.routesPerPage).map { Self.ride("p1-\($0)") }
        let reads = LockIsolated<[Int]>([])
        let kept = LockIsolated<[Set<String>]>([])
        let store = makeStore(
            strava: Self.strava(pages: [1: first, 2: [Self.ride("p2-0")]], reads: reads),
            persistence: .mock(onDeleteStravaRoutesNotIn: { set in kept.withValue { $0.append(set) } })
        )

        await store.send(.task)
        await settle(store)
        #expect(store.state.rows.count == StravaConfig.routesPerPage)
        #expect(!store.state.reachedEnd)
        // A partial read deletes nothing: the missing routes may be on a later page.
        #expect(kept.value.isEmpty)

        await store.send(.rowAppeared(first[3].routeID))
        await settle(store)
        #expect(reads.value == [1], "Only the last row asks for more")

        await store.send(.rowAppeared(first.last!.routeID))
        await settle(store)
        #expect(reads.value == [1, 2])
        #expect(store.state.rows.count == StravaConfig.routesPerPage + 1)
        #expect(store.state.reachedEnd)
        #expect(kept.value == [Set(first.map(\.routeID) + ["p2-0"])])

        await store.send(.rowAppeared("p2-0"))
        await settle(store)
        #expect(reads.value == [1, 2], "Nothing after the end")
    }

    @Test("Shown again within a day, the list isn't read again; after a day it is")
    func refetchAfterADay() async {
        let reads = LockIsolated<[Int]>([])
        let store = makeStore({ initial in initial.rows = [Self.ride("a")]; initial.listFetchedAt = Self.now.addingTimeInterval(-23 * Self.hour) }, strava: Self.strava(pages: [1: [Self.ride("b")]], reads: reads))

        await store.send(.task)
        await settle(store)
        #expect(reads.value.isEmpty)
        #expect(store.state.rows.map(\.routeID) == ["a"])

        let staleStore = makeStore({ stale in stale.rows = [Self.ride("a")]; stale.listFetchedAt = Self.now.addingTimeInterval(-25 * Self.hour) }, strava: Self.strava(pages: [1: [Self.ride("b")]], reads: reads))
        await staleStore.send(.task)
        await settle(staleStore)
        #expect(reads.value == [1])
        #expect(staleStore.state.rows.map(\.routeID) == ["b"], "A route deleted on Strava is gone from the list")
    }

    @Test("Pull to refresh reads page 1 whatever its age")
    func refresh() async {
        let reads = LockIsolated<[Int]>([])
        let store = makeStore({ initial in initial.listFetchedAt = Self.now }, strava: Self.strava(pages: [1: [Self.ride("a")]], reads: reads))

        await store.send(.refresh)
        await settle(store)
        #expect(reads.value == [1])
        #expect(store.state.rows.map(\.routeID) == ["a"])
    }

    @Test("When Strava can't be reached, the tab lists the cached routes, which still open")
    func offlineShowsCached() async {
        var strava = Self.strava()
        strava.routes = { _ in throw URLError(.notConnectedToInternet) }
        let cached = Self.cached("c", name: "Cached Loop", age: 2 * 24 * Self.hour)
        let store = makeStore(strava: strava, persistence: .mock(stravaRoutes: [cached]))

        await store.send(.task)
        await settle(store)
        #expect(store.state.load == .failed)
        #expect(store.state.items.map(\.id) == ["c"])
        #expect(store.state.items.first?.name == "Cached Loop")
        #expect(!store.state.isEmpty)
    }

    @Test("An empty list read to its end is the empty state")
    func emptyList() async {
        let store = makeStore(strava: Self.strava(pages: [1: [Self.ride("run", type: 2)]]))
        await store.send(.task)
        await settle(store)
        #expect(store.state.isEmpty)
    }

    @Test("Without read_all, the tab says private routes aren't listed")
    func missingReadAll() {
        let without = makeStore(scopes: ["read", "activity:write"], strava: Self.strava())
        #expect(without.state.isMissingPrivateRoutes)
        let with = makeStore(strava: Self.strava())
        #expect(!with.state.isMissingPrivateRoutes)
    }

    // MARK: - Opening a route

    @Test("Opening an uncached route fetches its GPX into the cache under its derived id, named as Strava lists it")
    func openUncached() async {
        let saved = LockIsolated<[(String?, String, Date)]>([])
        let store = makeStore(
            { $0.rows = [Self.ride("a", name: "Strava Name")] },
            strava: Self.strava(gpx: ["a": Self.gpx]),
            persistence: .mock(onSaveStravaRoute: { route, id, at in saved.withValue { $0.append((route.name, id, at)) } })
        )

        await store.send(.rowTapped("a")) { $0.opening = "a" }
        await store.receive(\.routeFetched) {
            $0.opening = nil
        }
        await store.receive(\.delegate.open)
        #expect(saved.value.map(\.0) == ["Strava Name"])
        #expect(saved.value.map(\.1) == ["a"])
        #expect(saved.value.map(\.2) == [Self.now])
        #expect(store.state.cached["a"]?.id == StravaConfig.routeUUID("a"))
    }

    @Test("A cached route under a day old opens without a fetch")
    func openFreshCached() async {
        let cached = Self.cached("a", age: Self.hour)
        var strava = Self.strava()
        strava.routeGPX = { _ in Issue.record("A fresh copy needs no fetch"); return Data() }
        let store = makeStore({ initial in initial.cached = ["a": cached] }, strava: strava)

        await store.send(.rowTapped("a"))
        await store.receive(.delegate(.open(cached)))
    }

    @Test("A cached route more than a day old is fetched again before it opens")
    func openStaleCached() async {
        let fetched = LockIsolated(0)
        var strava = Self.strava(gpx: ["a": Self.gpx])
        strava.routeGPX = { _ in fetched.withValue { $0 += 1 }; return Self.gpx }
        let store = makeStore({ initial in initial.cached = ["a": Self.cached("a", name: "Old Name", age: 2 * 24 * Self.hour)] }, strava: strava)

        await store.send(.rowTapped("a")) { $0.opening = "a" }
        await store.receive(\.routeFetched)
        await store.receive(\.delegate.open)
        #expect(fetched.value == 1)
        // Not in this session's list: the GPX's name wins over the cached one.
        #expect(store.state.cached["a"]?.name == "GPX Name")
        #expect(store.state.cached["a"]?.stravaFetchedAt == Self.now)
    }

    @Test("A route Strava answers 404 for is deleted from the cache and the list, with an alert")
    func openGone() async {
        let deleted = LockIsolated<[String]>([])
        let store = makeStore({ initial in initial.rows = [Self.ride("a"), Self.ride("b")]; initial.cached = ["a": Self.cached("a", age: 2 * 24 * Self.hour)] }, strava: Self.strava(), persistence: .mock(onDeleteStravaRoute: { id in deleted.withValue { $0.append(id) } }))

        await store.send(.rowTapped("a")) { $0.opening = "a" }
        await store.receive(.routeFetched("a", .failure(.gone))) {
            $0.opening = nil
            $0.rows = [Self.ride("b")]
            $0.cached = [:]
            $0.alert = AlertState {
                TextState("Route Not on Strava")
            } actions: {
                ButtonState(role: .cancel) { TextState("OK") }
            } message: {
                TextState("This route was deleted on Strava, or is private.")
            }
        }
        #expect(deleted.value == ["a"])
    }

    @Test("Offline, a stale cached copy still opens")
    func openOfflineCached() async {
        let cached = Self.cached("a", age: 3 * 24 * Self.hour)
        let store = makeStore({ initial in initial.cached = ["a": cached] }, strava: Self.strava(routeGPXError: URLError(.notConnectedToInternet)))

        await store.send(.rowTapped("a")) { $0.opening = "a" }
        await store.receive(.routeFetched("a", .failure(.failed))) { $0.opening = nil }
        await store.receive(.delegate(.open(cached)))
    }

    @Test("Offline with no cached copy, the route doesn't open and the rider is told")
    func openOfflineUncached() async {
        let store = makeStore({ initial in initial.rows = [Self.ride("a")] }, strava: Self.strava(routeGPXError: URLError(.notConnectedToInternet)))

        await store.send(.rowTapped("a")) { $0.opening = "a" }
        await store.receive(.routeFetched("a", .failure(.failed))) {
            $0.opening = nil
            $0.alert = AlertState {
                TextState("Couldn't Reach Strava")
            } actions: {
                ButtonState(role: .cancel) { TextState("OK") }
            } message: {
                TextState("Check your connection and try again.")
            }
        }
    }

    @Test("A route S20 found gone drops from the list")
    func goneFromS20() async {
        let store = makeStore({ initial in initial.rows = [Self.ride("a"), Self.ride("b")] }, strava: Self.strava())
        await store.send(.routeGone(stravaRouteID: "a")) { $0.rows = [Self.ride("b")] }
    }

    // MARK: - Filter

    /// A ride `km` long with `gain` metres of climbing.
    static func ride(_ id: String, km: Double, gain: Double) -> StravaRouteSummary {
        StravaRouteSummary(routeID: id, name: "Route \(id)", distanceMeters: km * 1_000, elevationGainMeters: gain,
                           type: StravaRouteSummary.rideType, isPrivate: false, isStarred: false)
    }

    /// A full page, so the list doesn't end on it: rides from `km` up, a kilometre apart, so a
    /// filter has a range to narrow.
    static func fullPage(_ prefix: String, km: Double) -> [StravaRouteSummary] {
        (0..<StravaConfig.routesPerPage).map { ride("\(prefix)-\($0)", km: km + Double($0), gain: 100) }
    }

    @Test("The filter lists only the routes matching its distance and gain")
    func filterMatches() {
        var state = StravaRoutesFeature.State()
        state.rows = [Self.ride("short", km: 10, gain: 50), Self.ride("long", km: 80, gain: 900),
                      Self.ride("mid", km: 30, gain: 200)]
        state.filter.maxElevationGainMeters = 500
        #expect(state.filteredItems.map(\.id) == ["short", "mid"])
        state.filter.distanceMeters = 20_000...90_000
        #expect(state.filteredItems.map(\.id) == ["mid"])
        #expect(state.filterDomain?.distance.contains(80_000) == true)
    }

    @Test("With a filter on, the tab reads on to the last page; without one it waits for the last row")
    func filterReadsToTheEnd() async {
        let reads = LockIsolated<[Int]>([])
        let store = makeStore(strava: Self.strava(
            pages: [1: Self.fullPage("p1", km: 20), 2: Self.fullPage("p2", km: 40), 3: [Self.ride("p3", km: 60, gain: 100)]],
            reads: reads
        ))
        await store.send(.task)
        await settle(store)
        #expect(reads.value == [1])

        await store.send(.distanceFilterChanged(15_000...25_000))
        await settle(store)
        #expect(reads.value == [1, 2, 3])
        #expect(store.state.reachedEnd)
        // 20–25 km from page 1, nothing from the later, longer pages.
        #expect(store.state.filteredItems.map(\.id) == (0...5).map { "p1-\($0)" })
    }

    @Test("A raised minimum with the maximum at the end keeps the longer routes later pages bring")
    func filterMaximumFollowsTheDomain() async {
        let store = makeStore({ initial in
            // Page 1 read: 20–49 km.
            initial.rows = Self.fullPage("p1", km: 20)
            initial.nextPage = 2
            initial.listFetchedAt = Self.now
        }, strava: Self.strava(pages: [2: [Self.ride("far", km: 150, gain: 100)]]))
        let upper = try! #require(store.state.filterDomain).distance.upperBound

        // The minimum raised to 45 km, the maximum left at the end.
        await store.send(.distanceFilterChanged(45_000...upper))
        await settle(store)

        #expect(store.state.reachedEnd)
        #expect(store.state.filteredItems.map(\.id) == (25...29).map { "p1-\($0)" } + ["far"])
    }

    @Test("A failed read stops the reading on; Try Again goes on from there")
    func filterReadStopsOnFailure() async {
        let reads = LockIsolated<[Int]>([])
        var client = Self.strava(reads: reads)
        let failPage2 = LockIsolated(true)
        let first = Self.fullPage("p1", km: 20), second = [Self.ride("p2", km: 30, gain: 100)]
        client.routes = { page in
            reads.withValue { $0.append(page) }
            if page == 2 && failPage2.value { throw URLError(.notConnectedToInternet) }
            return page == 1 ? first : second
        }
        let store = makeStore(strava: client)
        await store.send(.task)
        await settle(store)

        await store.send(.elevationGainFilterChanged(50))
        await settle(store)
        #expect(reads.value == [1, 2])
        #expect(store.state.load == .failed)

        failPage2.setValue(false)
        await store.send(.retryButtonTapped)
        await settle(store)
        #expect(reads.value == [1, 2, 2])
        #expect(store.state.reachedEnd)
    }

    @Test("Filtered to nothing with the list read, the tab says so; clearing brings every route back")
    func filterNoMatches() async {
        let store = makeStore({ initial in
            initial.rows = [Self.ride("a", km: 10, gain: 50), Self.ride("b", km: 30, gain: 400)]
            initial.reachedEnd = true
        }, strava: Self.strava())
        await store.send(.distanceFilterChanged(12_000...20_000))
        #expect(store.state.hasNoMatches)
        await store.send(.allFiltersCleared)
        #expect(!store.state.hasNoMatches)
        #expect(store.state.filteredItems.count == 2)
    }

    // MARK: - Review follow-ups

    @Test("A full page with no ride reads on by itself: it brings no last row to ask for the next")
    func runsOnlyPageReadsOn() async {
        let runs = (0..<StravaConfig.routesPerPage).map { Self.ride("run-\($0)", type: 2) }
        let reads = LockIsolated<[Int]>([])
        let store = makeStore(strava: Self.strava(pages: [1: runs, 2: [Self.ride("a")]], reads: reads))

        await store.send(.task)
        await settle(store)
        #expect(reads.value == [1, 2])
        #expect(store.state.rows.map(\.routeID) == ["a"])
        #expect(store.state.reachedEnd)
    }

    @Test("Try Again after a failed refresh reads page 1, so the cleanup never compares against a partial read")
    func retryAfterFailedRefreshRestarts() async {
        let reads = LockIsolated<[Int]>([])
        let kept = LockIsolated<[Set<String>]>([])
        let failPage1 = LockIsolated(true)
        let first = Self.fullPage("p1", km: 20), second = Self.fullPage("p2", km: 50)
        let pages = [1: first, 2: second, 3: [Self.ride("p3", km: 80, gain: 100)]]
        var client = Self.strava(reads: reads)
        client.routes = { page in
            reads.withValue { $0.append(page) }
            if page == 1 && failPage1.value { throw URLError(.notConnectedToInternet) }
            return pages[page] ?? []
        }
        let store = makeStore({ initial in
            initial.rows = first + second
            initial.nextPage = 3
            initial.listFetchedAt = Self.now
        }, strava: client, persistence: .mock(onDeleteStravaRoutesNotIn: { set in kept.withValue { $0.append(set) } }))

        await store.send(.refresh)
        await settle(store)
        #expect(store.state.load == .failed)

        failPage1.setValue(false)
        await store.send(.retryButtonTapped)
        await settle(store)
        #expect(reads.value == [1, 1])
        #expect(kept.value.isEmpty, "Page 3 alone would have pruned every cached route from pages 1 and 2")
    }

    @Test("A refresh keeps a filter beyond page 1's range: only the whole list can clamp it")
    func refreshKeepsTheFilter() async {
        let near = Self.fullPage("near", km: 20), far = Self.fullPage("far", km: 100)
        let store = makeStore({ initial in
            initial.rows = near + far
            initial.reachedEnd = true
            initial.nextPage = 3
            initial.listFetchedAt = Self.now
            initial.filter = RouteFilter(distanceMeters: 105_000...115_000)
        }, strava: Self.strava(pages: [1: near, 2: far]))

        await store.send(.refresh)
        await settle(store)
        #expect(store.state.reachedEnd)
        #expect(store.state.filter.distanceMeters == 105_000...115_000)
        #expect(store.state.filteredItems.map(\.id) == (5...15).map { "far-\($0)" })
    }

    @Test("A reconnect reads the list again on the next show, however fresh the old one")
    func reconnectRereads() async {
        let reads = LockIsolated<[Int]>([])
        let store = makeStore({ initial in
            initial.rows = [Self.ride("public")]
            initial.listFetchedAt = Self.now
            // Read before the rider granted `read_all`, as the footer asks.
            initial.listAccount = Self.account(scopes: ["read"])
        }, strava: Self.strava(pages: [1: [Self.ride("public"), Self.ride("private")]], reads: reads))

        await store.send(.task)
        await settle(store)
        #expect(reads.value == [1])
        #expect(store.state.rows.map(\.routeID) == ["public", "private"])
    }

    @Test("A cached copy past seven days is neither listed nor opened, even before the sweep")
    func expiredCacheNeverShown() async {
        let fresh = Self.cached("fresh", age: 2 * 24 * Self.hour)
        let expired = Self.cached("old", age: 8 * 24 * Self.hour)
        var offline = Self.strava()
        offline.routes = { _ in throw URLError(.notConnectedToInternet) }
        let store = makeStore(strava: offline, persistence: .mock(stravaRoutes: [fresh, expired]))
        await store.send(.task)
        await settle(store)
        #expect(store.state.items.map(\.id) == ["fresh"])

        // Read into `cached` while fresh, then aged past seven days on screen.
        let aged = makeStore({ $0.cached = ["old": expired] }, strava: Self.strava(routeGPXError: URLError(.notConnectedToInternet)))
        await aged.send(.rowTapped("old")) { $0.opening = "old" }
        await aged.receive(.routeFetched("old", .failure(.failed)))
        #expect(aged.state.alert != nil, "Not opened: the rider is told Strava can't be reached")
    }

    // MARK: - A route shared from another app (#678)

    @Test("A shared route with a fresh cached copy opens it without a fetch, though the tab never appeared")
    func sharedFreshCached() async {
        let cached = Self.cached("a", age: Self.hour)
        var strava = Self.strava()
        strava.routeGPX = { _ in Issue.record("A fresh copy needs no fetch"); return Data() }
        let store = makeStore(strava: strava, persistence: .mock(stravaRoutes: [cached]))

        await store.send(.openSharedRoute(stravaRouteID: "a")) { $0.opening = "a" }
        await store.receive(\.sharedRouteCacheRead) {
            $0.opening = nil
            $0.cached = ["a": cached]
        }
        await store.receive(.delegate(.open(cached)))
    }

    @Test("A shared route not in the cache is fetched, named by its GPX, and opens")
    func sharedUncached() async {
        let store = makeStore(strava: Self.strava(gpx: ["a": Self.gpx]))

        await store.send(.openSharedRoute(stravaRouteID: "a")) { $0.opening = "a" }
        await store.receive(\.sharedRouteCacheRead)
        await store.receive(\.routeFetched) { $0.opening = nil }
        await store.receive(\.delegate.open)
        #expect(store.state.cached["a"]?.name == "GPX Name")
    }

    @Test("Offline, a shared route's unexpired cached copy still opens")
    func sharedOfflineCached() async {
        let cached = Self.cached("a", age: 3 * 24 * Self.hour)
        let store = makeStore(strava: Self.strava(routeGPXError: URLError(.notConnectedToInternet)),
                              persistence: .mock(stravaRoutes: [cached]))

        await store.send(.openSharedRoute(stravaRouteID: "a"))
        await store.receive(\.sharedRouteCacheRead)
        await store.receive(.routeFetched("a", .failure(.failed)))
        await store.receive(.delegate(.open(cached)))
    }

    @Test("A failed cache read for a shared route keeps the copies already held, which still open offline")
    func sharedCacheReadFailureKeepsHeldCopies() async {
        let cached = Self.cached("a", age: 3 * 24 * Self.hour)
        var persistence = PersistenceClient.mock()
        persistence.fetchStravaRoutes = { throw CocoaError(.fileReadUnknown) }
        let store = makeStore({ $0.cached = ["a": cached] },
                              strava: Self.strava(routeGPXError: URLError(.notConnectedToInternet)),
                              persistence: persistence)

        await store.send(.openSharedRoute(stravaRouteID: "a"))
        await store.receive(.sharedRouteCacheRead(stravaRouteID: "a", nil))
        #expect(store.state.cached == ["a": cached])
        await store.receive(.routeFetched("a", .failure(.failed)))
        await store.receive(.delegate(.open(cached)))
    }

    @Test("Without read_all, a row's 404 still says the route was deleted: the list holds public routes only")
    func rowGoneWithoutReadAll() async {
        let store = makeStore({ $0.rows = [Self.ride("a")] }, scopes: ["read", "activity:write"], strava: Self.strava())

        await store.send(.rowTapped("a"))
        await store.receive(.routeFetched("a", .failure(.gone))) {
            $0.opening = nil
            $0.rows = []
            $0.alert = AlertState {
                TextState("Route Not on Strava")
            } actions: {
                ButtonState(role: .cancel) { TextState("OK") }
            } message: {
                TextState("This route was deleted on Strava, or is private.")
            }
        }
    }

    @Test("Without read_all, a route Strava answers 404 for says private routes need permission")
    func sharedPrivateWithoutReadAll() async {
        let store = makeStore(scopes: ["read", "activity:write"], strava: Self.strava())

        await store.send(.openSharedRoute(stravaRouteID: "a"))
        await store.receive(\.sharedRouteCacheRead)
        await store.receive(.routeFetched("a", .failure(.gone))) {
            $0.opening = nil
            $0.alert = AlertState {
                TextState("Can't Open Route")
            } actions: {
                ButtonState(role: .cancel) { TextState("OK") }
            } message: {
                TextState(StravaRoutesFeature.privateRoutesMessage)
            }
        }
    }
}

extension ImportedRoute {
    func with(name: String) -> ImportedRoute {
        var copy = self
        copy.name = name
        return copy
    }
}
