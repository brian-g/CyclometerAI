import ComposableArchitecture
import Foundation
import Testing
@testable import Cyclometer

/// S15's Strava Segments row and S15.1 (#633): reading the cache, fetching under Strava's rules,
/// what the row shows, and opening a segment.
@MainActor
@Suite("StravaSegmentsFeature")
struct StravaSegmentsFeatureTests {

    nonisolated private static let rideId = UUID()
    nonisolated private static let now = Date(timeIntervalSince1970: 1_800_000_000)
    nonisolated private static let hour: TimeInterval = 3_600
    nonisolated private static let source = StravaSegmentsFeature.Source(activityID: "987", uploadedAt: now.addingTimeInterval(-48 * hour))

    nonisolated private static let climb = StravaSegmentEffort.sample(0, name: "Tunnel Road", prRank: 1)
    nonisolated private static let sprint = StravaSegmentEffort.sample(1, name: "Skyline Sprint", komRank: 4)
    nonisolated private static let hidden = StravaSegmentEffort.sample(2, name: "Hidden", prRank: 2, isHidden: true)
    nonisolated private static let descent = StravaSegmentEffort.sample(3, name: "Pinehurst", prRank: 3)

    private func makeStore(
        cache: StravaSegmentCache? = nil,
        efforts: [String: [StravaSegmentEffort]] = [:],
        saved: LockIsolated<[StravaSegmentCache]> = LockIsolated([]),
        state: StravaSegmentsFeature.State? = nil,
        dependencies: (inout DependencyValues) -> Void = { _ in }
    ) -> TestStoreOf<StravaSegmentsFeature> {
        TestStore(initialState: state ?? StravaSegmentsFeature.State(rideId: Self.rideId)) {
            StravaSegmentsFeature()
        } withDependencies: {
            $0.date = .constant(Self.now)
            $0.persistenceClient = .mock(
                stravaSegments: cache.map { [Self.rideId: $0] } ?? [:],
                onSaveStravaSegments: { _, cache in saved.withValue { $0.append(cache) } }
            )
            $0.strava = .mock(efforts: efforts)
            $0.openURL = OpenURLEffect { _ in Issue.record("opened a URL"); return true }
            dependencies(&$0)
        }
    }

    // MARK: - Fetching

    @Test("A cache under a day old is shown without a fetch")
    func freshCacheNoFetch() async {
        let cache = StravaSegmentCache(efforts: [Self.climb], fetchedAt: Self.now.addingTimeInterval(-Self.hour))
        let saved = LockIsolated<[StravaSegmentCache]>([])
        let store = makeStore(cache: cache, saved: saved) {
            $0.strava.segmentEfforts = { _ in Issue.record("fetched a fresh cache"); return [] }
        }

        await store.send(.task(Self.source)) { $0.source = Self.source }
        await store.receive(\.cacheLoaded) { $0.cache = cache }
        await store.finish()
        #expect(saved.value.isEmpty)
    }

    @Test("A cache over a day old is shown, then fetched again and saved")
    func staleCacheRefetches() async {
        let stale = StravaSegmentCache(efforts: [Self.climb], fetchedAt: Self.now.addingTimeInterval(-25 * Self.hour))
        let fresh = StravaSegmentCache(efforts: [Self.climb, Self.sprint], fetchedAt: Self.now)
        let saved = LockIsolated<[StravaSegmentCache]>([])
        let store = makeStore(cache: stale, efforts: ["987": fresh.efforts], saved: saved)

        await store.send(.task(Self.source)) { $0.source = Self.source }
        await store.receive(\.cacheLoaded) { $0.cache = stale }
        await store.receive(\.fetched) { $0.cache = fresh }
        #expect(saved.value == [fresh])
    }

    @Test("Never fetched: fetched and saved")
    func neverFetched() async {
        let fresh = StravaSegmentCache(efforts: [Self.climb], fetchedAt: Self.now)
        let saved = LockIsolated<[StravaSegmentCache]>([])
        let store = makeStore(efforts: ["987": fresh.efforts], saved: saved)

        await store.send(.task(Self.source)) { $0.source = Self.source }
        await store.receive(\.cacheLoaded)
        await store.receive(\.fetched) { $0.cache = fresh }
        #expect(saved.value == [fresh])
    }

    @Test("Expired past seven days: never shown, fetched again")
    func expiredCacheNotShown() async {
        let expired = StravaSegmentCache(efforts: [Self.climb], fetchedAt: Self.now.addingTimeInterval(-8 * 24 * Self.hour))
        let fresh = StravaSegmentCache(efforts: [Self.sprint], fetchedAt: Self.now)
        let store = makeStore(cache: expired, efforts: ["987": fresh.efforts])

        await store.send(.task(Self.source)) { $0.source = Self.source }
        await store.receive(\.cacheLoaded)
        await store.receive(\.fetched) { $0.cache = fresh }
    }

    @Test("Empty within ten minutes of the upload: processing, and fetched again on the next appearance")
    func emptyInsideProcessingWindowRefetches() async {
        let source = StravaSegmentsFeature.Source(activityID: "987", uploadedAt: Self.now.addingTimeInterval(-5 * 60))
        let empty = StravaSegmentCache(efforts: [], fetchedAt: Self.now.addingTimeInterval(-60))
        let fresh = StravaSegmentCache(efforts: [Self.climb], fetchedAt: Self.now)
        let store = makeStore(cache: empty, efforts: ["987": fresh.efforts])

        await store.send(.task(source)) { $0.source = source }
        await store.receive(\.cacheLoaded) {
            $0.cache = empty
            #expect($0.isProcessing)
            #expect($0.showsRow)
        }
        await store.receive(\.fetched) {
            $0.cache = fresh
            #expect(!$0.isProcessing)
        }
    }

    @Test("Empty well after the upload: no row, no fetch")
    func emptyAfterProcessingWindow() async {
        let empty = StravaSegmentCache(efforts: [], fetchedAt: Self.now.addingTimeInterval(-Self.hour))
        let store = makeStore(cache: empty) {
            $0.strava.segmentEfforts = { _ in Issue.record("fetched an empty answer from past the window"); return [] }
        }

        await store.send(.task(Self.source)) { $0.source = Self.source }
        // Nothing to list, and not processing: shown as nothing.
        await store.receive(\.cacheLoaded)
        await store.finish()
        #expect(!store.state.isProcessing)
        #expect(!store.state.showsRow)
    }

    @Test("Empty from inside the window, read after it, with the refetch failing: no stale processing line")
    func staleProcessingLineNotShown() async {
        let uploadedAt = Self.now.addingTimeInterval(-Self.hour)
        let source = StravaSegmentsFeature.Source(activityID: "987", uploadedAt: uploadedAt)
        let empty = StravaSegmentCache(efforts: [], fetchedAt: uploadedAt.addingTimeInterval(60))
        let store = makeStore(cache: empty) {
            $0.strava.segmentEfforts = { _ in throw StravaError.rateLimited(until: Self.now.addingTimeInterval(900)) }
        }

        await store.send(.task(source)) { $0.source = source }
        await store.receive(\.cacheLoaded)
        await store.finish()
        #expect(!store.state.isProcessing)
        #expect(!store.state.showsRow)
    }

    @Test("Shown efforts from an earlier activity go as the new one's read starts")
    func earlierActivityEffortsDroppedOnTask() async {
        let old = StravaSegmentCache(efforts: [Self.climb], fetchedAt: Self.now.addingTimeInterval(-2 * Self.hour))
        let reuploaded = StravaSegmentsFeature.Source(activityID: "988", uploadedAt: Self.now.addingTimeInterval(-Self.hour))
        let store = makeStore(state: StravaSegmentsFeature.State(rideId: Self.rideId, source: Self.source, cache: old)) {
            $0.strava.segmentEfforts = { _ in throw URLError(.notConnectedToInternet) }
        }

        await store.send(.task(reuploaded)) {
            $0.source = reuploaded
            $0.cache = nil
        }
        await store.receive(\.cacheLoaded)
        await store.finish()
    }

    @Test("The activity going clears what was shown and closes the sheet")
    func activityGoneClears() async {
        let store = makeStore(state: StravaSegmentsFeature.State(
            rideId: Self.rideId, source: Self.source,
            cache: StravaSegmentCache(efforts: [Self.climb], fetchedAt: Self.now), isSheetPresented: true
        ))

        await store.send(.activityGone) {
            $0.source = nil
            $0.cache = nil
            $0.isSheetPresented = false
        }
    }

    @Test("A failed fetch (offline, 429, 5xx) keeps the cache")
    func failedFetchKeepsCache() async {
        let stale = StravaSegmentCache(efforts: [Self.climb], fetchedAt: Self.now.addingTimeInterval(-25 * Self.hour))
        let saved = LockIsolated<[StravaSegmentCache]>([])
        let store = makeStore(cache: stale, saved: saved) {
            $0.strava.segmentEfforts = { _ in throw URLError(.notConnectedToInternet) }
        }

        await store.send(.task(Self.source)) { $0.source = Self.source }
        await store.receive(\.cacheLoaded) { $0.cache = stale }
        #expect(saved.value.isEmpty)
    }

    @Test("Pull to refresh fetches a fresh cache again")
    func refreshAlwaysFetches() async {
        let cache = StravaSegmentCache(efforts: [Self.climb], fetchedAt: Self.now.addingTimeInterval(-Self.hour))
        let fresh = StravaSegmentCache(efforts: [Self.climb, Self.sprint], fetchedAt: Self.now)
        let saved = LockIsolated<[StravaSegmentCache]>([])
        let store = makeStore(
            efforts: ["987": fresh.efforts], saved: saved,
            state: StravaSegmentsFeature.State(rideId: Self.rideId, source: Self.source, cache: cache)
        )

        await store.send(.refresh)
        await store.receive(\.fetched) { $0.cache = fresh }
        #expect(saved.value == [fresh])
    }

    @Test("A 404 (deleted on Strava, or private) clears what was shown, closes the sheet and saves an empty answer")
    func notFoundClears() async {
        let stale = StravaSegmentCache(efforts: [Self.climb], fetchedAt: Self.now.addingTimeInterval(-25 * Self.hour))
        let saved = LockIsolated<[StravaSegmentCache]>([])
        // No efforts scripted for the activity: the mock answers 404.
        let store = makeStore(cache: stale, saved: saved)

        await store.send(.task(Self.source)) { $0.source = Self.source }
        await store.receive(\.cacheLoaded) { $0.cache = stale }
        await store.receive(\.activityGone) {
            $0.source = nil
            $0.cache = nil
        }
        #expect(saved.value == [StravaSegmentCache(efforts: [], fetchedAt: Self.now)])
    }

    @Test("Pull to refresh inside the processing window fetches once, so the spinner ends")
    func refreshFetchesOnce() async {
        let source = StravaSegmentsFeature.Source(activityID: "987", uploadedAt: Self.now.addingTimeInterval(-60))
        let calls = LockIsolated(0)
        let store = makeStore(
            state: StravaSegmentsFeature.State(rideId: Self.rideId, source: source)
        ) {
            // Never advanced: a poll would wait on it, and `finish` would time out.
            $0.continuousClock = TestClock()
            $0.strava.segmentEfforts = { _ in
                calls.withValue { $0 += 1 }
                return []
            }
        }

        await store.send(.refresh)
        await store.receive(\.fetched) {
            $0.cache = StravaSegmentCache(efforts: [], fetchedAt: Self.now)
        }
        await store.finish()
        #expect(calls.value == 1)
    }

    @Test("Pull to refresh before any activity does nothing")
    func refreshWithoutSource() async {
        await makeStore().send(.refresh)
    }

    // MARK: - What the row shows

    @Test("Hidden efforts are left out of the list, the count and the medals; the rest are in ride order")
    func hiddenEffortsFiltered() {
        let state = StravaSegmentsFeature.State(
            rideId: Self.rideId, source: Self.source,
            cache: StravaSegmentCache(efforts: [Self.descent, Self.hidden, Self.sprint, Self.climb], fetchedAt: Self.now)
        )
        #expect(state.efforts == [Self.climb, Self.sprint, Self.descent])
        #expect(state.prRanks == [1, 3])
        #expect(state.showsRow)
    }

    @Test("Only hidden efforts: no row")
    func onlyHiddenEfforts() {
        let state = StravaSegmentsFeature.State(
            rideId: Self.rideId, source: Self.source,
            cache: StravaSegmentCache(efforts: [Self.hidden], fetchedAt: Self.now.addingTimeInterval(-Self.hour))
        )
        #expect(!state.showsRow)
    }

    @Test("PR and leaderboard ranks outside Strava's ranges aren't drawn")
    func ranksOutOfRange() {
        #expect(StravaSegmentEffort.sample(0, name: "a", prRank: 4).prMedalRank == nil)
        #expect(StravaSegmentEffort.sample(0, name: "a", komRank: 11).leaderboardRank == nil)
        #expect(StravaSegmentEffort.sample(0, name: "a", prRank: 2, komRank: 10).prMedalRank == 2)
        #expect(StravaSegmentEffort.sample(0, name: "a", prRank: 2, komRank: 10).leaderboardRank == 10)
    }

    // MARK: - The sheet

    @Test("The row opens S15.1, and the sheet's dismissal closes it")
    func rowOpensSheet() async {
        let store = makeStore(state: StravaSegmentsFeature.State(
            rideId: Self.rideId, source: Self.source,
            cache: StravaSegmentCache(efforts: [Self.climb], fetchedAt: Self.now)
        ))
        await store.send(.rowTapped) { $0.isSheetPresented = true }
        await store.send(.sheetPresentationChanged(false)) { $0.isSheetPresented = false }
    }

    @Test("The row has nothing to open while Strava is processing, or before anything is read")
    func processingRowDoesNotOpen() async {
        let source = StravaSegmentsFeature.Source(activityID: "987", uploadedAt: Self.now.addingTimeInterval(-60))
        let processing = makeStore(state: StravaSegmentsFeature.State(
            rideId: Self.rideId, source: source, cache: StravaSegmentCache(efforts: [], fetchedAt: Self.now)
        ))
        #expect(processing.state.isProcessing)
        await processing.send(.rowTapped)

        await makeStore(state: StravaSegmentsFeature.State(rideId: Self.rideId)).send(.rowTapped)
    }

    @Test("A segment opens in the Strava app when it's installed")
    func segmentOpensApp() async {
        let opened = LockIsolated<[URL]>([])
        let store = makeStore { $0.openURL = OpenURLEffect { url in opened.withValue { $0.append(url) }; return true } }

        await store.send(.segmentTapped(segmentID: "s1"))
        await store.finish()
        #expect(opened.value == [URL(string: "strava://segments/s1")!])
    }

    @Test("Without the Strava app, a segment opens on the web")
    func segmentOpensWeb() async {
        let opened = LockIsolated<[URL]>([])
        let store = makeStore {
            $0.openURL = OpenURLEffect { url in
                opened.withValue { $0.append(url) }
                return url.scheme != "strava"
            }
        }

        await store.send(.segmentTapped(segmentID: "s1"))
        await store.finish()
        #expect(opened.value == [URL(string: "strava://segments/s1")!, URL(string: "https://www.strava.com/segments/s1")!])
    }
}

// MARK: - Repro: processing never clears on screen (Brian, #633 device run)

@MainActor
@Suite("StravaSegmentsFeature — processing on screen")
struct StravaSegmentsProcessingReproTests {
    @Test("Empty right after the upload: fetched again on screen until the efforts arrive")
    func refetchesWhileProcessing() async {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let source = StravaSegmentsFeature.Source(activityID: "987", uploadedAt: now.addingTimeInterval(-5))
        let effort = StravaSegmentEffort.sample(0, name: "Tunnel Road", prRank: 1)
        let calls = LockIsolated(0)
        let clock = TestClock()
        let store = TestStore(initialState: StravaSegmentsFeature.State(rideId: UUID())) {
            StravaSegmentsFeature()
        } withDependencies: {
            $0.date = .constant(now)
            $0.continuousClock = clock
            $0.persistenceClient = .mock()
            $0.strava.segmentEfforts = { _ in
                calls.withValue { $0 += 1 }
                return calls.value == 1 ? [] : [effort]
            }
        }

        await store.send(.task(source)) { $0.source = source }
        await store.receive(\.cacheLoaded)
        await store.receive(\.fetched) {
            $0.cache = StravaSegmentCache(efforts: [], fetchedAt: now)
            #expect($0.isProcessing)
        }
        await clock.advance(by: .seconds(60))
        await store.receive(\.fetched) {
            $0.cache = StravaSegmentCache(efforts: [effort], fetchedAt: now)
            #expect(!$0.isProcessing)
        }
    }

    @Test("Still empty when the window ends: one last fetch past it, and the processing line goes")
    func processingEndsWithTheWindow() async {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let uploadedAt = start.addingTimeInterval(-9 * 60 - 55)
        let source = StravaSegmentsFeature.Source(activityID: "987", uploadedAt: uploadedAt)
        let current = LockIsolated(start)
        let calls = LockIsolated(0)
        let clock = TestClock()
        let store = TestStore(initialState: StravaSegmentsFeature.State(rideId: UUID())) {
            StravaSegmentsFeature()
        } withDependencies: {
            $0.date = DateGenerator { current.value }
            $0.continuousClock = clock
            $0.persistenceClient = .mock()
            $0.strava.segmentEfforts = { _ in
                calls.withValue { $0 += 1 }
                return []
            }
        }

        await store.send(.task(source)) { $0.source = source }
        await store.receive(\.cacheLoaded)
        await store.receive(\.fetched) {
            $0.cache = StravaSegmentCache(efforts: [], fetchedAt: start)
            #expect($0.isProcessing)
        }
        // The wait is cut to the window's end plus a second: 6 s.
        current.setValue(start.addingTimeInterval(6))
        await clock.advance(by: .seconds(6))
        await store.receive(\.fetched) {
            $0.cache = StravaSegmentCache(efforts: [], fetchedAt: start.addingTimeInterval(6))
            #expect(!$0.isProcessing)
            #expect(!$0.showsRow)
        }
        // The effect has ended: no further sleep or fetch. Not `clock.run()`, whose 0.5 s
        // real-time budget its background-priority yields can spend on a freshly booted simulator.
        await store.finish()
        #expect(calls.value == 2)
    }

    @Test("Re-uploaded after a deletion on Strava: the earlier activity's cache is fetched again")
    func cacheFromEarlierActivityRefetches() async {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let old = StravaSegmentCache(efforts: [.sample(0, name: "Old")], fetchedAt: now.addingTimeInterval(-3_600))
        let source = StravaSegmentsFeature.Source(activityID: "988", uploadedAt: now.addingTimeInterval(-60 * 30))
        let fresh = [StravaSegmentEffort.sample(1, name: "New")]
        let store = TestStore(initialState: StravaSegmentsFeature.State(rideId: UUID())) {
            StravaSegmentsFeature()
        } withDependencies: {
            $0.date = .constant(now)
            $0.persistenceClient = .mock(stravaSegments: [:])
            $0.persistenceClient.fetchStravaSegments = { _, _ in old }
            $0.strava = .mock(efforts: ["988": fresh])
        }

        await store.send(.task(source)) { $0.source = source }
        // Never shown: it's the deleted activity's.
        await store.receive(\.cacheLoaded)
        await store.receive(\.fetched) { $0.cache = StravaSegmentCache(efforts: fresh, fetchedAt: now) }
    }
}
