import ComposableArchitecture
import Foundation

/// Holds the app's store for intents (PRD §8.11). `CyclometerApp.init` registers it with
/// `AppDependencyManager`, so it exists on a background launch that never creates a scene.
///
/// On such a launch the store's `.task` hasn't run, so crash recovery (#175) hasn't either: a
/// ride killed mid-ride isn't in the store, and `ride` is nil until the rider opens the app.
@MainActor
final class IntentCommandCenter: IntentCommandCenterProtocol {
    private let store: StoreOf<AppFeature>

    init(store: StoreOf<AppFeature>) {
        self.store = store
    }

    func send(_ command: IntentCommand) {
        store.send(.intent(command))
    }

    var ride: IntentRideSnapshot? {
        IntentRideSnapshot(store.activeRide)
    }
}

extension IntentRideSnapshot {
    /// The ride as the dashboard holds it, or nil when there is none in progress.
    init?(_ ride: ActiveRideFeature.State?) {
        guard let ride else { return nil }
        let status: Status
        switch ride.recordingState {
        case .active: status = .recording
        case .paused: status = .paused
        case .idle, .ended: return nil
        }
        self.init(
            status: status,
            distance: Measurement(value: ride.distanceMeters, unit: .meters),
            elapsed: .seconds(ride.elapsedSeconds),
            averageSpeed: Measurement(value: ride.averageSpeedMPS, unit: .metersPerSecond)
        )
    }
}
