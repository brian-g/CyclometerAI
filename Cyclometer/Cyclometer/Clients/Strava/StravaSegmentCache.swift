import Foundation

/// A ride's Strava segment efforts as cached on `Ride` (DataModel.md §3.8.1), with when they were
/// fetched. `efforts` is everything Strava returned, hidden efforts included; S15 filters those.
struct StravaSegmentCache: Equatable, Sendable {
    var efforts: [StravaSegmentEffort]
    var fetchedAt: Date
}

/// Strava's cache rules for a ride's efforts (PRD §8.12, Strava API Policy §6.2).
enum StravaSegmentCachePolicy {
    /// Strava data may be kept at most this long after its fetch. Older is deleted and never shown.
    static let maxAge: TimeInterval = 7 * 24 * 60 * 60
    /// Shown more than this long after its fetch, the cache is fetched again, which keeps a
    /// deletion on Strava inside the policy's 48 hours.
    static let refreshAge: TimeInterval = 24 * 60 * 60
    /// Strava matches segments after it processes an upload, so an empty answer this soon after
    /// the upload may just be early.
    static let processingWindow: TimeInterval = 10 * 60
    /// While S15 shows a ride Strava is still processing, the waits between fetches: the first
    /// few, then the last one repeating until the window ends. At most nine reads while S15
    /// stays open from the upload on, out of the app's shared 100 per 15 minutes; each return to
    /// S15 starts the schedule again.
    static let processingRetryDelays: [TimeInterval] = [15, 30, 60, 120]

    /// How long to wait before fetching again after `attempt` (0-based) came back empty inside
    /// the window, or nil when the window is over. The last wait ends just past the window, so
    /// that fetch lands outside it and an activity with no segments stops reading as processing.
    static func processingRetryDelay(after attempt: Int, uploadedAt: Date?, now: Date) -> TimeInterval? {
        guard let uploadedAt, isInsideProcessingWindow(now, uploadedAt: uploadedAt) else { return nil }
        let untilWindowEnds = uploadedAt.addingTimeInterval(processingWindow).timeIntervalSince(now) + 1
        let delay = processingRetryDelays[min(attempt, processingRetryDelays.count - 1)]
        return min(delay, untilWindowEnds)
    }

    /// Past `maxAge`: deleted at the next sweep, and treated as never fetched until then.
    static func isExpired(fetchedAt: Date, now: Date) -> Bool {
        now.timeIntervalSince(fetchedAt) > maxAge
    }

    /// Whether S15 fetches the efforts when it appears: never fetched (or expired), fetched
    /// before the upload (so for an earlier activity: the ride was deleted on Strava and sent
    /// again), more than a day old, or empty from a fetch inside the processing window.
    static func needsFetch(_ cache: StravaSegmentCache?, uploadedAt: Date?, now: Date) -> Bool {
        guard let cache, !isExpired(fetchedAt: cache.fetchedAt, now: now) else { return true }
        if let uploadedAt, cache.fetchedAt < uploadedAt { return true }
        if now.timeIntervalSince(cache.fetchedAt) > refreshAge { return true }
        // Hidden efforts aren't listed (S15), so only hidden ones is as good as none.
        return cache.efforts.allSatisfy(\.isHidden) && isInsideProcessingWindow(cache.fetchedAt, uploadedAt: uploadedAt)
    }

    /// What S15 shows of a cache before a fetch replaces it: nothing when it was fetched before
    /// the upload (an earlier activity's, deleted on Strava), or when it has nothing to list and
    /// the processing window is over (an old empty answer isn't "processing" any more). Either
    /// way the row stays hidden if the fetch fails, rather than showing those.
    static func displayable(_ cache: StravaSegmentCache?, uploadedAt: Date?, now: Date) -> StravaSegmentCache? {
        guard let cache else { return nil }
        if let uploadedAt, cache.fetchedAt < uploadedAt { return nil }
        if cache.efforts.allSatisfy(\.isHidden), !isInsideProcessingWindow(now, uploadedAt: uploadedAt) { return nil }
        return cache
    }

    /// Whether `date` is within `processingWindow` after the upload. False with no upload time,
    /// and before the upload (a clock set back), so processing can't outlast the window.
    static func isInsideProcessingWindow(_ date: Date, uploadedAt: Date?) -> Bool {
        guard let uploadedAt else { return false }
        let sinceUpload = date.timeIntervalSince(uploadedAt)
        return sinceUpload >= 0 && sinceUpload < processingWindow
    }
}
