import Testing
import Foundation
import ComposableArchitecture
@testable import Cyclometer

/// The intent bridge (#523): `AppFeature.Action.intent` and the `IntentCommandCenter` that sends
/// it to the app's store.
@MainActor
@Suite("Intent command bridge")
struct IntentCommandCenterTests {
    static func withTestDependencies<T>(_ operation: () async throws -> T) async rethrows -> T {
        try await withDependencies {
            $0.defaultFileStorage = .inMemory
            $0.persistenceClient = .mock()
            $0.date = .constant(Date(timeIntervalSince1970: 1_000_000))
        } operation: {
            try await operation()
        }
    }

    // MARK: - Reducer

    @Test("Pause sends the dashboard's Pause to a recording ride")
    func pauseRidePausesARecordingRide() async {
        await Self.withTestDependencies {
            let store = TestStore(
                initialState: AppFeature.State(activeRide: ActiveRideFeature.State(recordingState: .active))
            ) {
                AppFeature()
            }
            // The pause's own bookkeeping is ActiveRideFeature's tests' business.
            store.exhaustivity = .off

            await store.send(.intent(.pauseRide))
            await store.receive(\.activeRide.pauseTapped) {
                $0.activeRide?.recordingState = .paused
            }
        }
    }

    @Test("Pause with no ride changes nothing")
    func pauseRideWithNoRide() async {
        await Self.withTestDependencies {
            let store = TestStore(initialState: AppFeature.State()) {
                AppFeature()
            }
            await store.send(.intent(.pauseRide))
            await store.finish()
        }
    }

    // MARK: - Command center

    @Test("The command center sends to the store it holds, and reads the ride back from it")
    func commandCenterDrivesTheStore() async {
        await Self.withTestDependencies {
            var ride = ActiveRideFeature.State(recordingState: .active)
            ride.distanceMeters = 18_400
            ride.elapsedSeconds = 3_120
            let store = Store(initialState: AppFeature.State(activeRide: ride)) {
                AppFeature()
            }
            let center = IntentCommandCenter(store: store)
            #expect(center.ride?.status == .recording)

            center.send(.pauseRide)

            #expect(store.activeRide?.recordingState == .paused)
            #expect(center.ride?.status == .paused)
            #expect(center.ride?.distance == Measurement(value: 18_400, unit: .meters))
            #expect(center.ride?.elapsed == .seconds(3_120))
        }
    }

    // MARK: - Ride snapshot

    @Test("The snapshot is nil with no ride, or one not recording or paused")
    func snapshotNilWithoutARideInProgress() {
        #expect(IntentRideSnapshot(nil) == nil)
        #expect(IntentRideSnapshot(ActiveRideFeature.State(recordingState: .idle)) == nil)
        #expect(IntentRideSnapshot(ActiveRideFeature.State(recordingState: .ended)) == nil)
    }

    @Test("The snapshot carries the dashboard's distance, elapsed time and average speed")
    func snapshotValues() throws {
        var ride = ActiveRideFeature.State(recordingState: .paused)
        ride.distanceMeters = 18_400
        ride.elapsedSeconds = 3_120
        let snapshot = try #require(IntentRideSnapshot(ride))
        #expect(snapshot.status == .paused)
        #expect(snapshot.distance == Measurement(value: 18_400, unit: .meters))
        #expect(snapshot.elapsed == .seconds(3_120))
        #expect(snapshot.averageSpeed == Measurement(value: ride.averageSpeedMPS, unit: .metersPerSecond))
    }
}
