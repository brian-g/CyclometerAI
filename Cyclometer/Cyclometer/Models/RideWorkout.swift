import Foundation

/// A finished ride as `HealthKitClient.saveWorkout` writes it to Apple Health (UX.md §S10,
/// #250) — only what the `HKWorkout` carries, so no `@Model` crosses into the client.
struct RideWorkout: Sendable, Equatable {
    /// Becomes the workout's sync identifier, so writing the same ride again replaces its
    /// workout rather than adding a second one.
    var rideId: UUID
    var startedAt: Date
    var endedAt: Date
    var distanceMeters: Double
    /// Becomes the workout's route, the map Fitness draws (#295). The persisted track, so
    /// already filtered of untrustworthy fixes (#210) and of anything recorded while paused.
    var trackPoints: [TrackPointDTO]
    /// `RideEnergy`'s estimate, written as an `activeEnergyBurned` sample so the workout earns
    /// Move credit (#276). Nil when Health has no body mass: no energy rather than a guessed weight.
    var activeEnergyKilocalories: Double?
    /// Where zones 2–5 start, in bpm — the rider's zones, stamped on the workout so Fitness
    /// breaks the ride down by them (#238). Nil unless the rider overrode Health in S12, so
    /// the workout keeps Health's own preferred zones.
    var heartRateZoneStartsBPM: [Int]? = nil
}

/// What a finished ride's Apple Health workout is waiting on (#277, #793). Stored as `Ride`'s
/// `isHealthWorkoutOwed` and `isHealthWorkoutDeferred`, written together from this so a ride is
/// never both.
enum HealthWorkoutStatus: Equatable, Sendable {
    /// None to write: the rider didn't choose Apple Health, or the ride can't have one (#606).
    case none
    /// `RideHealthWorkout.backfill` writes it.
    case owed
    /// Finished while Free: waits until the rider unlocks and adds it (Monetization.md §4.1).
    case deferred
}

/// A finished ride still owed its Apple Health workout (#277): everything `RideWorkout` is
/// built from apart from the track, which is read separately.
struct OwedHealthWorkout: Sendable, Equatable {
    var rideId: UUID
    var startedAt: Date
    var endedAt: Date
    var distanceMeters: Double
    /// `Ride.durationSeconds`, which excludes paused time — the energy estimate's moving time.
    var movingSeconds: TimeInterval
    /// `Ride.activeKilocalories`, stored at the finish. Nil when it had no estimate, or not yet.
    var activeKilocalories: Double? = nil
}
