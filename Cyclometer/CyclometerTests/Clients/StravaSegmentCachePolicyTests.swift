import Foundation
import Testing
@testable import Cyclometer

/// When S15 fetches a ride's efforts again, and when the cache has expired (PRD §8.12, #633).
@Suite("Strava segment cache policy")
struct StravaSegmentCachePolicyTests {
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)
    private static let hour: TimeInterval = 3_600
    private static let effort = StravaSegmentEffort.sample(0, name: "Tunnel Road")

    private static func cache(_ efforts: [StravaSegmentEffort] = [effort], age: TimeInterval) -> StravaSegmentCache {
        StravaSegmentCache(efforts: efforts, fetchedAt: now.addingTimeInterval(-age))
    }

    @Test("Never fetched: fetch")
    func neverFetched() {
        #expect(StravaSegmentCachePolicy.needsFetch(nil, uploadedAt: nil, now: Self.now))
    }

    @Test("Under a day old: no fetch")
    func fresh() {
        #expect(!StravaSegmentCachePolicy.needsFetch(Self.cache(age: 23 * Self.hour), uploadedAt: nil, now: Self.now))
    }

    @Test("Over a day old: fetch")
    func stale() {
        #expect(StravaSegmentCachePolicy.needsFetch(Self.cache(age: 25 * Self.hour), uploadedAt: nil, now: Self.now))
    }

    @Test("Expired past seven days: fetch, and treated as never fetched")
    func expired() {
        let old = Self.cache(age: 7 * 24 * Self.hour + 1)
        #expect(StravaSegmentCachePolicy.isExpired(fetchedAt: old.fetchedAt, now: Self.now))
        #expect(StravaSegmentCachePolicy.needsFetch(old, uploadedAt: nil, now: Self.now))
        #expect(!StravaSegmentCachePolicy.isExpired(fetchedAt: Self.cache(age: 6 * 24 * Self.hour).fetchedAt, now: Self.now))
    }

    @Test("Empty from a fetch within ten minutes of the upload: fetch, as Strava may not have matched yet")
    func emptyInsideProcessingWindow() {
        let uploadedAt = Self.now.addingTimeInterval(-5 * 60)
        #expect(StravaSegmentCachePolicy.needsFetch(Self.cache([], age: 60), uploadedAt: uploadedAt, now: Self.now))
    }

    @Test("Empty from a fetch more than ten minutes after the upload: no fetch, the activity has none")
    func emptyAfterProcessingWindow() {
        let uploadedAt = Self.now.addingTimeInterval(-2 * Self.hour)
        #expect(!StravaSegmentCachePolicy.needsFetch(Self.cache([], age: Self.hour), uploadedAt: uploadedAt, now: Self.now))
    }

    @Test("Efforts from a fetch inside the processing window: no fetch")
    func effortsInsideProcessingWindow() {
        let uploadedAt = Self.now.addingTimeInterval(-5 * 60)
        #expect(!StravaSegmentCachePolicy.needsFetch(Self.cache(age: 60), uploadedAt: uploadedAt, now: Self.now))
    }

    @Test("A cache fetched before the upload is an earlier activity's: fetch (deleted on Strava, sent again)")
    func fetchedBeforeUpload() {
        let uploadedAt = Self.now.addingTimeInterval(-Self.hour)
        #expect(StravaSegmentCachePolicy.needsFetch(Self.cache(age: 2 * Self.hour), uploadedAt: uploadedAt, now: Self.now))
    }

    @Test("Only hidden efforts inside the processing window: fetch, as there's nothing to list")
    func onlyHiddenInsideProcessingWindow() {
        let uploadedAt = Self.now.addingTimeInterval(-5 * 60)
        let hidden = StravaSegmentEffort.sample(1, name: "Hidden", isHidden: true)
        #expect(StravaSegmentCachePolicy.needsFetch(Self.cache([hidden], age: 60), uploadedAt: uploadedAt, now: Self.now))
    }

    @Test("Processing retries back off 15, 30, 60, then every 120 s")
    func retryBackoff() {
        let uploadedAt = Self.now
        let delays = (0..<6).map { StravaSegmentCachePolicy.processingRetryDelay(after: $0, uploadedAt: uploadedAt, now: Self.now) }
        #expect(delays == [15, 30, 60, 120, 120, 120])
    }

    @Test("Displayable: efforts, and an empty answer inside the window, are shown")
    func displayableShown() {
        let uploadedAt = Self.now.addingTimeInterval(-5 * 60)
        let efforts = Self.cache(age: 60)
        let empty = Self.cache([], age: 60)
        #expect(StravaSegmentCachePolicy.displayable(efforts, uploadedAt: uploadedAt, now: Self.now) == efforts)
        #expect(StravaSegmentCachePolicy.displayable(empty, uploadedAt: uploadedAt, now: Self.now) == empty)
        #expect(StravaSegmentCachePolicy.displayable(efforts, uploadedAt: nil, now: Self.now) == efforts)
    }

    @Test("Displayable: an earlier activity's cache, and an empty one past the window, aren't")
    func displayableHidden() {
        let uploadedAt = Self.now.addingTimeInterval(-Self.hour)
        #expect(StravaSegmentCachePolicy.displayable(Self.cache(age: 2 * Self.hour), uploadedAt: uploadedAt, now: Self.now) == nil)
        let emptyFromInsideWindow = StravaSegmentCache(efforts: [], fetchedAt: uploadedAt.addingTimeInterval(60))
        #expect(StravaSegmentCachePolicy.displayable(emptyFromInsideWindow, uploadedAt: uploadedAt, now: Self.now) == nil)
    }

    @Test("Before the upload (a clock set back) isn't inside the window, so nothing retries")
    func beforeUploadNotProcessing() {
        let uploadedAt = Self.now.addingTimeInterval(Self.hour)
        #expect(!StravaSegmentCachePolicy.isInsideProcessingWindow(Self.now, uploadedAt: uploadedAt))
        #expect(StravaSegmentCachePolicy.processingRetryDelay(after: 0, uploadedAt: uploadedAt, now: Self.now) == nil)
    }

    @Test("The last retry lands just past the window, and none follow it")
    func retryEndsWithTheWindow() {
        let uploadedAt = Self.now.addingTimeInterval(-9 * 60 - 50)
        #expect(StravaSegmentCachePolicy.processingRetryDelay(after: 3, uploadedAt: uploadedAt, now: Self.now) == 11)
        #expect(StravaSegmentCachePolicy.processingRetryDelay(after: 0, uploadedAt: uploadedAt, now: Self.now.addingTimeInterval(11)) == nil)
        #expect(StravaSegmentCachePolicy.processingRetryDelay(after: 0, uploadedAt: nil, now: Self.now) == nil)
    }
}
