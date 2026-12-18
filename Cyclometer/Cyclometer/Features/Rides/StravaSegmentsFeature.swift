import ComposableArchitecture
import Foundation
import os

// Stream live: Console.app / Xcode console, filter subsystem "xyz.acmeapps.ride".
private let logger = Logger.cyclometer(.persistence)

/// S15's Strava Segments row and its S15.1 sheet (#633, UX §S15, §S15.1): the segment efforts
/// Strava matched on the ride's activity, cached on the ride under Strava's rules (PRD §8.12).
///
/// `RideDetailFeature`'s `segments` child (TCA.md §4.15). The parent says when the ride has an
/// activity to read (`Source`): synced to Strava while Strava is connected. Each time S15 appears
/// with one, the cache is read, and fetched again when `StravaSegmentCachePolicy` says so. A
/// failed fetch (offline, rate-limited, a server error) keeps what was cached; a 404 clears it. While Strava is still
/// matching segments after the upload, S15 keeps fetching on a backoff, so the efforts appear
/// on screen without leaving it (Brian, #633).
@Reducer
struct StravaSegmentsFeature {

    /// The activity whose efforts S15 shows, and when it was uploaded (for the processing window).
    struct Source: Equatable, Sendable {
        var activityID: String
        var uploadedAt: Date?
    }

    @ObservableState
    struct State: Equatable {
        let rideId: UUID
        /// Set by `task`; pull to refresh fetches it again.
        var source: Source?
        /// Nil until read, when never fetched, and when expired.
        var cache: StravaSegmentCache?
        var isSheetPresented = false

        init(rideId: UUID, source: Source? = nil, cache: StravaSegmentCache? = nil, isSheetPresented: Bool = false) {
            self.rideId = rideId
            self.source = source
            self.cache = cache
            self.isSheetPresented = isSheetPresented
        }

        /// The efforts S15 lists, in ride order. Hidden efforts are left out, as Strava's own
        /// activity page leaves them out (#633).
        var efforts: [StravaSegmentEffort] {
            (cache?.efforts ?? []).filter { !$0.isHidden }.sorted { $0.startIndex < $1.startIndex }
        }

        /// No efforts yet from a fetch soon after the upload: Strava may not have matched them.
        var isProcessing: Bool {
            guard let cache else { return false }
            return efforts.isEmpty
                && StravaSegmentCachePolicy.isInsideProcessingWindow(cache.fetchedAt, uploadedAt: source?.uploadedAt)
        }

        /// Whether the row shows: there are efforts, or Strava is still processing. Hidden before
        /// anything has been read, so the row never shows and then disappears.
        var showsRow: Bool { !efforts.isEmpty || isProcessing }

        /// The PR ranks (1–3) of the listed efforts, in ride order: the row's medals.
        var prRanks: [Int] { efforts.compactMap(\.prMedalRank) }
    }

    enum Action: Equatable {
        /// S15 appeared with an activity: read the cache, and fetch when it's due.
        case task(Source)
        /// The ride has no activity to read any more: Strava was disconnected, the record went, or
        /// Strava answered 404 (deleted there, or private without `activity:read_all`).
        /// What was shown goes with it, the sheet included, as the cache on disk does (PRD §8.12).
        case activityGone
        /// Pull to refresh on S15.1: always fetches, once, so the spinner ends with the answer. The
        /// processing poll is `task`'s.
        case refresh
        case cacheLoaded(StravaSegmentCache?)
        case fetched(StravaSegmentCache)
        case rowTapped
        case sheetPresentationChanged(Bool)
        case segmentTapped(segmentID: String)
    }

    @Dependency(\.persistenceClient) var persistenceClient
    @Dependency(\.strava) var strava
    @Dependency(\.date) var date
    @Dependency(\.openURL) var openURL
    @Dependency(\.continuousClock) var clock

    private enum CancelID { case load }

    /// The segment in the Strava app, which `openURL` reports false for when it isn't installed.
    static func stravaAppURL(segmentID: String) -> URL? { URL(string: "strava://segments/\(segmentID)") }
    static func stravaWebURL(segmentID: String) -> URL? { URL(string: "https://www.strava.com/segments/\(segmentID)") }

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .task(let source):
                let now = date.now
                state.source = source
                // What an earlier appearance left on screen goes too when it isn't displayable now.
                state.cache = StravaSegmentCachePolicy.displayable(state.cache, uploadedAt: source.uploadedAt, now: now)
                let rideId = state.rideId
                return .run { [persistenceClient, strava, date, clock] send in
                    let cache: StravaSegmentCache?
                    do {
                        cache = try await persistenceClient.fetchStravaSegments(rideId, now)
                    } catch {
                        logger.error("Reading ride \(rideId, privacy: .public)'s Strava segments failed: \(error.localizedDescription, privacy: .public)")
                        cache = nil
                    }
                    await send(.cacheLoaded(StravaSegmentCachePolicy.displayable(cache, uploadedAt: source.uploadedAt, now: now)))
                    guard StravaSegmentCachePolicy.needsFetch(cache, uploadedAt: source.uploadedAt, now: now) else { return }
                    await Self.fetchWhileProcessing(rideId: rideId, source: source, strava: strava,
                                                    persistenceClient: persistenceClient, date: date, clock: clock, send: send)
                }
                .cancellable(id: CancelID.load, cancelInFlight: true)

            case .refresh:
                guard let source = state.source else { return .none }
                let rideId = state.rideId
                let now = date.now
                return .run { [persistenceClient, strava] send in
                    await Self.fetch(rideId: rideId, activityID: source.activityID, now: now,
                                     strava: strava, persistenceClient: persistenceClient, send: send)
                }
                .cancellable(id: CancelID.load, cancelInFlight: true)

            case .activityGone:
                state.source = nil
                state.cache = nil
                state.isSheetPresented = false
                return .cancel(id: CancelID.load)

            case .cacheLoaded(let cache):
                state.cache = cache
                return .none

            case .fetched(let cache):
                state.cache = cache
                return .none

            case .rowTapped:
                // Not while processing: the row is disabled then, with nothing to list.
                guard !state.efforts.isEmpty else { return .none }
                state.isSheetPresented = true
                return .none

            case .sheetPresentationChanged(let isPresented):
                state.isSheetPresented = isPresented
                return .none

            case .segmentTapped(let segmentID):
                return .run { [openURL] _ in
                    if let app = Self.stravaAppURL(segmentID: segmentID), await openURL(app) { return }
                    if let web = Self.stravaWebURL(segmentID: segmentID) { await openURL(web) }
                }
            }
        }
    }

    /// Fetches, and fetches again on `StravaSegmentCachePolicy.processingRetryDelays` while the
    /// answer has nothing to list and the upload is inside the processing window. Ends with the
    /// first answer that has efforts, the first fetch past the window, a failure, or S15 going
    /// away (`.ifLet`/`.forEach` cancel the presented S15's effects).
    private static func fetchWhileProcessing(
        rideId: UUID, source: Source,
        strava: StravaClient, persistenceClient: PersistenceClient,
        date: DateGenerator, clock: any Clock<Duration>,
        send: Send<Action>
    ) async {
        var attempt = 0
        while true {
            guard let cache = await fetch(rideId: rideId, activityID: source.activityID, now: date.now,
                                          strava: strava, persistenceClient: persistenceClient, send: send),
                  cache.efforts.allSatisfy(\.isHidden),
                  let delay = StravaSegmentCachePolicy.processingRetryDelay(after: attempt, uploadedAt: source.uploadedAt, now: cache.fetchedAt)
            else { return }
            do {
                try await clock.sleep(for: .seconds(delay))
            } catch {
                return
            }
            attempt += 1
        }
    }

    /// Fetches the efforts, saves them, and shows them; returns what it showed. A failed fetch
    /// keeps the cache and returns nil: offline, rate-limited, a server error. A 404 clears it
    /// instead and returns nil: the activity was deleted on Strava, or is private without
    /// `activity:read_all`, and either way nothing of it may be shown. Clearing keeps a deletion
    /// on Strava inside the policy's 48 hours (PRD §8.12, Brian, #633). A failed save still shows
    /// the answer: the next appearance fetches again.
    @discardableResult
    private static func fetch(
        rideId: UUID, activityID: String, now: Date,
        strava: StravaClient, persistenceClient: PersistenceClient,
        send: Send<Action>
    ) async -> StravaSegmentCache? {
        let efforts: [StravaSegmentEffort]
        do {
            efforts = try await strava.segmentEfforts(activityID)
        } catch is CancellationError {
            return nil
        } catch StravaError.http(status: 404) {
            logger.notice("Ride \(rideId, privacy: .public)'s Strava activity answered 404 (deleted, or private); clearing its segments")
            // Saved empty, so the next appearance inside a day doesn't ask again; cleared on
            // screen as gone, not shown as an empty answer, which inside the processing window
            // would read as processing.
            do {
                try await persistenceClient.saveStravaSegments(rideId, StravaSegmentCache(efforts: [], fetchedAt: now))
            } catch {
                logger.error("Clearing ride \(rideId, privacy: .public)'s Strava segments failed: \(error.localizedDescription, privacy: .public)")
            }
            await send(.activityGone)
            return nil
        } catch {
            logger.notice("Fetching ride \(rideId, privacy: .public)'s Strava segments failed: \(error.localizedDescription, privacy: .public); keeping the cache")
            return nil
        }
        let cache = StravaSegmentCache(efforts: efforts, fetchedAt: now)
        await show(cache, rideId: rideId, persistenceClient: persistenceClient, send: send)
        return cache
    }

    /// Saves `cache` over the ride's and shows it.
    private static func show(
        _ cache: StravaSegmentCache, rideId: UUID, persistenceClient: PersistenceClient, send: Send<Action>
    ) async {
        do {
            try await persistenceClient.saveStravaSegments(rideId, cache)
        } catch {
            logger.error("Saving ride \(rideId, privacy: .public)'s Strava segments failed: \(error.localizedDescription, privacy: .public)")
        }
        await send(.fetched(cache))
    }
}

extension StravaSegmentEffort {
    /// The PR medal's rank: 1–3, Strava's best, second and third times. Nil for any other value.
    var prMedalRank: Int? {
        guard let prRank, (1...3).contains(prRank) else { return nil }
        return prRank
    }

    /// The KOM/QOM leaderboard rank, 1–10. Nil for any other value.
    var leaderboardRank: Int? {
        guard let komRank, (1...10).contains(komRank) else { return nil }
        return komRank
    }
}
