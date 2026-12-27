import ComposableArchitecture
import Foundation
import Testing
@testable import Cyclometer

/// When S15 reads Strava segment efforts (#633, UX §S15): a ride synced to Strava, while Strava
/// is connected. The fetching itself is `StravaSegmentsFeatureTests`'.
@MainActor
@Suite("RideDetailFeature — Strava Segments")
struct RideDetailStravaSegmentsTests {

    nonisolated private static let summary = RideListSummary(
        id: UUID(), title: "River Loop", startedAt: Date(timeIntervalSince1970: 1_700_000_000),
        distanceMeters: 36_050, durationSeconds: 4_712
    )
    nonisolated private static let syncedAt = Date(timeIntervalSince1970: 1_700_005_000)
    nonisolated private static let synced = RideSyncRecord(service: .strava, status: .synced, syncedAt: syncedAt, remoteActivityId: "987")

    private func state(record: RideSyncRecord?, account: ConnectedService? = RideDetailSyncedToTests.account(),
                       initialEntitlement: EntitlementState = .unlocked) -> RideDetailFeature.State {
        withDependencies {
            $0.defaultFileStorage = .inMemory
            $0.defaultInMemoryStorage = InMemoryStorage()
        } operation: {
            @Shared(.entitlement) var entitlement
            $entitlement.withLock { $0 = initialEntitlement }
            var state = RideDetailFeature.State(summary: Self.summary)
            state.$preferences.withLock { $0.connectedServices = account.map { [$0] } ?? [] }
            state.stats = RideStats(averageSpeedMPS: 6, maxSpeedMPS: 11, stravaRecord: record)
            return state
        }
    }

    @Test("Synced with an activity, Strava connected: the activity and its upload time")
    func syncedAndConnected() {
        #expect(state(record: Self.synced).stravaSegmentsSource
                == StravaSegmentsFeature.Source(activityID: "987", uploadedAt: Self.syncedAt))
    }

    @Test("No source when Strava isn't connected, or is disconnected")
    func notConnected() {
        #expect(state(record: Self.synced, account: nil).stravaSegmentsSource == nil)
        #expect(state(record: Self.synced, account: RideDetailSyncedToTests.account(isDisconnected: true)).stravaSegmentsSource == nil)
    }

    @Test("No source while Free, though Strava stays connected (#667)")
    func noSourceWhileFree() {
        #expect(state(record: Self.synced, initialEntitlement: .free).stravaSegmentsSource == nil)
        #expect(state(record: Self.synced, initialEntitlement: .trial(daysRemaining: 1)).stravaSegmentsSource != nil)
    }

    @Test("No source for a ride not synced: never sent, on its way, or failed")
    func notSynced() {
        #expect(state(record: nil).stravaSegmentsSource == nil)
        #expect(state(record: RideSyncRecord(service: .strava, status: .processing, remoteUploadId: "1")).stravaSegmentsSource == nil)
        #expect(state(record: RideSyncRecord(service: .strava, status: .failed, errorMessage: "x")).stravaSegmentsSource == nil)
    }

    @Test("The row waits for efforts: hidden with a source and nothing read")
    func rowWaitsForEfforts() {
        var state = state(record: Self.synced)
        #expect(!state.showsStravaSegments)
        state.segments.cache = StravaSegmentCache(efforts: [.sample(0, name: "Tunnel Road")], fetchedAt: Self.syncedAt)
        #expect(state.showsStravaSegments)
    }

    @Test("Cached efforts don't show once Strava is disconnected")
    func cachedEffortsHiddenWhenDisconnected() {
        var state = state(record: Self.synced, account: nil)
        state.segments.cache = StravaSegmentCache(efforts: [.sample(0, name: "Tunnel Road")], fetchedAt: Self.syncedAt)
        #expect(!state.showsStravaSegments)
    }
}
