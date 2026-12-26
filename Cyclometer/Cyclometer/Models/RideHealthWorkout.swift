import ComposableArchitecture
import Foundation
import os

// Stream live: Console.app / Xcode console, filter subsystem "xyz.acmeapps.ride".
private let logger = Logger.cyclometer(.healthkit)

/// The ride's outdoor cycling `HKWorkout` (UX.md §S10, #250), written until it lands (#277), for a
/// ride the rider sent to Apple Health from S10's Sync To (#631).
enum RideHealthWorkout {
    /// Writes the workout of every finished ride still owed one, newest first, and returns how
    /// many it settled.
    ///
    /// The one way workouts get written, whichever way a ride ended, like
    /// `RideMapThumbnail.backfill`. It runs as S10 closes, once its Apple Health row has set or
    /// cleared the ride just finished as owed (#631). It runs again at launch (unless the launch resumes
    /// a ride) and after AppFeature's close-outs, which catches a ride whose finalize failed
    /// (#188), an app killed before the write, and any write that threw. A ride's workout is
    /// then late rather than never.
    ///
    /// Without Workouts share access it does nothing, not even the reads: every write would
    /// fail. The rides stay owed, so a rider who allows Health later still gets the rides
    /// recorded before they did. Otherwise the first failed write ends the batch, since a
    /// locked store fails every ride the same way.
    ///
    /// One at a time: S10 can close while the launch backfill is still writing, and both
    /// would write the same rides. The later one waits, then reads the owed list afresh.
    @discardableResult
    static func backfill() async -> Int {
        @Dependency(\.healthWorkoutGate) var gate
        return await gate.run { await backfillNow() }
    }

    /// Whether a finished ride's workout is owed or, finished while Free, deferred until the rider
    /// unlocks (#793, Monetization.md §4). `isChosen` is the rider's Apple Health choice in S10's
    /// Sync To (#631), and `hasFullAccess` the ride's own, as S10 locks by: a ride finishes with what
    /// it started with (§3 "Mid-ride expiry").
    static func status(isChosen: Bool, hasFullAccess: Bool) -> HealthWorkoutStatus {
        guard isChosen else { return .none }
        return hasFullAccess ? .owed : .deferred
    }

    /// The same for a ride closed out at launch, whose access went with the ride: asked of the client,
    /// since the app's state holds a guess until its first answer. Never on the way to a Finish's
    /// save, as the client can wait on the App Store.
    static func status(rideId: UUID, isChosen: Bool) async -> HealthWorkoutStatus {
        @Dependency(\.entitlements) var entitlements
        @Dependency(\.persistenceClient) var persistenceClient
        guard isChosen else { return .none }
        if await entitlements.state().hasFullAccess { return status(isChosen: isChosen, hasFullAccess: true) }
        // Unreadable, it waits for the rider rather than being written while Free.
        guard let startedAt = try? await persistenceClient.fetchRide(rideId).startedAt else { return .deferred }
        return status(isChosen: isChosen, hasFullAccess: await entitlements.fullAccessAtRideStart(startedAt))
    }

    private static func backfillNow() async -> Int {
        @Dependency(\.persistenceClient) var persistenceClient
        @Dependency(\.healthKitClient) var healthKitClient
        guard healthKitClient.isWorkoutSharingAllowed() else {
            logger.notice("workout backfill skipped: Workouts share not allowed in Health — owed rides wait")
            return 0
        }
        let owed: [OwedHealthWorkout]
        do {
            owed = try await persistenceClient.fetchRidesOwedHealthWorkout()
        } catch {
            return 0 // Logged inside RidePersistenceActor.
        }
        var settled = 0
        for ride in owed {
            do {
                try await write(ride)
                settled += 1
            } catch {
                logger.error("workout for ride \(ride.rideId, privacy: .public) not written: \(error.localizedDescription, privacy: .public) — retried next launch")
                break
            }
        }
        return settled
    }

    /// Deletes a ride and the workout written for it (#452), the one way any ride is deleted.
    ///
    /// Under the backfill's gate, so a delete never interleaves with a write of the same workout:
    /// it waits out a backfill in flight, its whole batch rather than only this ride's write, and
    /// a backfill queued behind it reads the owed list afresh and finds the ride gone. Health goes
    /// first, as the ride's row goes last in #261: a Health delete that throws leaves the ride
    /// whole and in the list, to be deleted again, where the other order would strand a workout
    /// no screen can reach. Share access is the client's to check, type by type: a rider who
    /// turned Workouts off can still have distance and energy samples the app may delete.
    static func deleteRide(_ id: UUID) async throws {
        @Dependency(\.healthWorkoutGate) var gate
        @Dependency(\.persistenceClient) var persistenceClient
        @Dependency(\.healthKitClient) var healthKitClient
        // `run` doesn't throw, so the error comes out as a value.
        try await gate.run { () async -> Result<Void, any Error> in
            do {
                try await healthKitClient.deleteWorkout(id)
                try await persistenceClient.deleteRide(id)
                return .success(())
            } catch {
                return .failure(error)
            }
        }.get()
    }

    /// Writes one ride's workout, then marks it settled. `HealthKitClient.saveWorkout` returns
    /// normally both when it writes and when it skips another source's duplicate, and either
    /// way the ride is done with. A throw leaves it owed.
    ///
    /// Rewriting a workout that already landed, because the app was killed before the settle,
    /// replaces it rather than adding a second: it carries the ride's sync identifier.
    static func write(_ ride: OwedHealthWorkout) async throws {
        @Dependency(\.persistenceClient) var persistenceClient
        // A `let`, not a local `@Dependency`: the `async let`s below would send the wrapper's
        // storage, a `var`, across isolation. Still read at call time (#242).
        let healthKitClient = Dependency(\.healthKitClient).wrappedValue

        // `saveWorkout` would throw on a span Health can't take every time, and a failure that
        // never clears would hold back every ride queued behind it: a clock set back mid-ride,
        // or a ride left running for days (#646).
        do {
            try HealthKitClient.checkSpan(from: ride.startedAt, to: ride.endedAt)
        } catch {
            logger.error("workout for ride \(ride.rideId, privacy: .public) never written: \(error.localizedDescription, privacy: .public)")
            try await settle(ride.rideId)
            return
        }

        async let riderKilograms = try? healthKitClient.fetchBodyMass()
        async let dateOfBirth = try? healthKitClient.fetchDateOfBirth()
        async let sex = try? healthKitClient.fetchBiologicalSex()
        // The persisted track, so already filtered of untrustworthy fixes (#210) and of
        // anything recorded while paused. Becomes the workout's route (#295).
        let trackPoints = try await persistenceClient.fetchTrackPoints(ride.rideId)
        // No body mass, no energy (#276): a guessed weight would be written to Health as if
        // it were measured.
        var energy: RideEnergy.Estimate?
        if let rider = RideEnergy.Rider(
            kilograms: await riderKilograms, dateOfBirth: await dateOfBirth, sex: await sex, on: ride.startedAt
        ) {
            let estimate = RideEnergy.activeKilocalories(
                trackPoints: trackPoints,
                movingSeconds: ride.movingSeconds,
                distanceMeters: ride.distanceMeters,
                rider: rider
            )
            energy = estimate
            logger.notice("energy for ride \(ride.rideId, privacy: .public): \(Int(estimate.kilocalories.rounded()), privacy: .public) kcal from \(estimate.method.rawValue, privacy: .public)")
        }
        // Write failures are logged in the client.
        try await healthKitClient.saveWorkout(RideWorkout(
            rideId: ride.rideId,
            startedAt: ride.startedAt,
            endedAt: ride.endedAt,
            distanceMeters: ride.distanceMeters,
            trackPoints: trackPoints,
            // The finish's figure when the ride has one, as S15 shows it: a deferred ride can be
            // written months later, at another body weight (#793).
            activeEnergyKilocalories: ride.activeKilocalories ?? energy?.kilocalories,
            heartRateZoneStartsBPM: await zoneStarts(for: ride, dateOfBirth: await dateOfBirth)
        ))
        try await settle(ride.rideId)
    }

    /// Where zones 2–5 start, for the workout to carry (#238) — only when the rider overrode
    /// Health in S12. Otherwise nil, and the workout keeps Health's preferred zones: stamping
    /// Karvonen because a Health read failed would put the app's guess over zones the rider
    /// set in Health.
    ///
    /// Resolved when the workout is written, as S10 and S15 resolve them when they show the
    /// ride, rather than stored with it: the override lives in the rider's profile, and a
    /// retry at the next launch has no ride state to read them from (#277).
    private static func zoneStarts(for ride: OwedHealthWorkout, dateOfBirth: DateComponents?) async -> [Int]? {
        @SharedReader(.riderProfile) var riderProfile
        let healthKitClient = Dependency(\.healthKitClient).wrappedValue  // A `let`, as in `write`.
        guard riderProfile.hasZoneOverride else { return nil }
        async let restingBPM = try? healthKitClient.fetchRestingHeartRate()
        async let zoneCeilings = try? healthKitClient.fetchHeartRateZoneCeilings()
        return riderProfile.resolvedZoneCeilings(
            healthResting: await restingBPM,
            healthMax: RiderProfile.estimatedMaxBPM(fromDateOfBirth: dateOfBirth, on: ride.startedAt),
            healthZoneCeilings: await zoneCeilings
        ).map { $0 + 1 }
    }

    /// A ride deleted since the owed list was read has nothing left to owe, so its missing row
    /// is not a failure that should end the batch. Since #452 every delete waits on the gate in
    /// `deleteRide`, so only a delete from outside it could land here.
    private static func settle(_ rideId: UUID) async throws {
        @Dependency(\.persistenceClient) var persistenceClient
        do {
            try await persistenceClient.settleRideHealthWorkout(rideId)
        } catch PersistenceError.rideNotFound {
            logger.notice("ride \(rideId, privacy: .public) was deleted during its workout write")
        }
    }
}
