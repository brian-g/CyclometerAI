import ComposableArchitecture
import Foundation
import SwiftUI
import Testing
@testable import Cyclometer

/// The seven-day sweep of Strava data (PRD §8.12, #633): each `.active`, the launch's first
/// included, deletes what was fetched more than `StravaSegmentCachePolicy.maxAge` ago.
@MainActor
@Suite("AppFeature — Strava cache expiry")
struct StravaCacheExpiryTests {
    private nonisolated static let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("Becoming active purges Strava data fetched more than seven days ago")
    func activePurges() async {
        let cutoffs = LockIsolated<[Date]>([])
        let storage = FileStorage.inMemory
        let store = withDependencies {
            $0.defaultFileStorage = storage
        } operation: {
            TestStore(initialState: AppFeature.State()) {
                AppFeature()
            } withDependencies: {
                $0.defaultFileStorage = storage
                $0.date = .constant(Self.now)
                $0.continuousClock = TestClock()
                $0.uuid = .incrementing
                $0.bleCSCClient = .testValue
                $0.bleHRClient = .testValue
                $0.variaRadarClient = .testValue
                $0.locationClient = .testValue
                $0.hapticsClient = .testValue
                $0.healthKitClient = .testValue
                $0.persistenceClient = .mock(onPurgeStravaCaches: { cutoff in cutoffs.withValue { $0.append(cutoff) } })
            }
        }
        // The rest of `scenePhaseChanged` is covered elsewhere; here only the sweep.
        store.exhaustivity = .off(showSkippedAssertions: false)

        await store.send(.scenePhaseChanged(.active))
        await expectEventually { cutoffs.value == [Self.now.addingTimeInterval(-StravaSegmentCachePolicy.maxAge)] }
        await store.finish()
    }

    @Test("Going to the background doesn't purge")
    func backgroundDoesNotPurge() async {
        let cutoffs = LockIsolated<[Date]>([])
        let storage = FileStorage.inMemory
        let store = withDependencies {
            $0.defaultFileStorage = storage
        } operation: {
            TestStore(initialState: AppFeature.State()) {
                AppFeature()
            } withDependencies: {
                $0.defaultFileStorage = storage
                $0.date = .constant(Self.now)
                $0.bleCSCClient = .testValue
                $0.bleHRClient = .testValue
                $0.variaRadarClient = .testValue
                $0.persistenceClient = .mock(onPurgeStravaCaches: { cutoff in cutoffs.withValue { $0.append(cutoff) } })
            }
        }
        store.exhaustivity = .off(showSkippedAssertions: false)

        await store.send(.scenePhaseChanged(.background))
        await store.finish()
        #expect(cutoffs.value.isEmpty)
    }
}
