import ComposableArchitecture
@testable import Cyclometer

/// `ActiveRideFeature` with `AppFeature`'s half of a Finish (#725): its `.delegate(.finished)`
/// runs the ride-end save, then the finish-stats backfill, and lets go of the devices, as
/// `AppFeature` does. For suites that test
/// what the save writes on a store of the ride alone. The ride isn't torn down here; that, and the
/// save outliving it, is `AppFeatureTests.rideEndSaveOutlivesTeardown`'s to pin.
///
/// Same `State` and `Action` as the ride, so a `TestStoreOf<ActiveRideFeature>` built on it reads
/// and sends exactly as one built on the ride.
struct RideEndHost: Reducer {
    typealias State = ActiveRideFeature.State
    typealias Action = ActiveRideFeature.Action

    var body: some ReducerOf<Self> {
        ActiveRideFeature()
        Reduce { _, action in
            guard case .delegate(.finished(let rideEnd)) = action else { return .none }
            return .merge(
                .run { _ in
                    guard await RideEnd.save(rideEnd) else { return }
                    await RideFinishStats.backfill()
                },
                .run { _ in await RideEnd.releaseDevices() }
            )
        }
    }
}
