import ComposableArchitecture
import Foundation
import Testing
@testable import Cyclometer

/// #277: a ride's Apple Health workout is written until it lands. The owed list is scripted
/// here and shrinks as rides are settled, the way the live actor's does.
@Suite("RideHealthWorkout")
struct RideHealthWorkoutTests {
    private struct WriteFailed: Error {}

    private static let start = Date(timeIntervalSince1970: 1_757_155_800)

    private static func owed(_ rideId: UUID = UUID(), minutes: Double = 30) -> OwedHealthWorkout {
        OwedHealthWorkout(
            rideId: rideId,
            startedAt: start,
            endedAt: start.addingTimeInterval(minutes * 60),
            distanceMeters: 12_000,
            movingSeconds: minutes * 60 - 120
        )
    }

    private static func track(_ rideId: UUID) -> [TrackPointDTO] {
        [0, 1].map {
            TrackPointDTO(
                rideId: rideId, timestamp: start.addingTimeInterval(Double($0)),
                latitude: 43.07 + Double($0) * 0.0001, longitude: -89.4,
                altitudeMeters: 260, horizontalAccuracyMeters: 5,
                speedSource: .gps, heartRateSource: .none
            )
        }
    }

    /// A persistence mock whose owed list loses a ride when it is settled.
    private static func persistence(
        _ owed: LockIsolated<[OwedHealthWorkout]>,
        trackPoints: [UUID: [TrackPointDTO]] = [:]
    ) -> PersistenceClient {
        var client = PersistenceClient.mock(trackPoints: trackPoints)
        client.fetchRidesOwedHealthWorkout = { owed.value }
        client.settleRideHealthWorkout = { id in owed.withValue { $0.removeAll { $0.rideId == id } } }
        return client
    }

    @Test("backfill writes every owed ride in the order given, each from its persisted summary and track, and settles it")
    func backfillWritesEveryOwedRide() async {
        let newest = Self.owed(minutes: 45), oldest = Self.owed(minutes: 20)
        let owed = LockIsolated([newest, oldest])
        let written = LockIsolated<[RideWorkout]>([])
        let tracks = [newest.rideId: Self.track(newest.rideId), oldest.rideId: Self.track(oldest.rideId)]

        let settled = await withDependencies {
            $0.persistenceClient = Self.persistence(owed, trackPoints: tracks)
            $0.healthKitClient = .mock(onSaveWorkout: { workout in written.withValue { $0.append(workout) } })
        } operation: {
            await RideHealthWorkout.backfill()
        }

        #expect(settled == 2)
        #expect(owed.value.isEmpty)
        #expect(written.value == [newest, oldest].map {
            RideWorkout(
                rideId: $0.rideId, startedAt: $0.startedAt, endedAt: $0.endedAt,
                distanceMeters: $0.distanceMeters, trackPoints: tracks[$0.rideId] ?? [],
                // No body mass in the mock, so no energy (#276).
                activeEnergyKilocalories: nil
            )
        })
    }

    @Test("with body mass in Health, the energy is estimated over the ride's moving time, not its span")
    func energyUsesMovingSeconds() async throws {
        let ride = Self.owed()
        let track = Self.track(ride.rideId)
        let written = LockIsolated<[RideWorkout]>([])

        await withDependencies {
            $0.persistenceClient = Self.persistence(LockIsolated([ride]), trackPoints: [ride.rideId: track])
            $0.healthKitClient = .mock(bodyMassKilograms: 75, onSaveWorkout: { workout in written.withValue { $0.append(workout) } })
        } operation: {
            await RideHealthWorkout.backfill()
        }

        let workout = try #require(written.value.first)
        let expected = RideEnergy.activeKilocalories(
            trackPoints: track, movingSeconds: ride.movingSeconds,
            distanceMeters: ride.distanceMeters, rider: RideEnergy.Rider(kilograms: 75)
        )
        let overSpan = RideEnergy.activeKilocalories(
            trackPoints: track, movingSeconds: ride.endedAt.timeIntervalSince(ride.startedAt),
            distanceMeters: ride.distanceMeters, rider: RideEnergy.Rider(kilograms: 75)
        )
        // Distinct, so the comparison below can tell the two apart.
        #expect(expected.kilocalories != overSpan.kilocalories)
        #expect(workout.activeEnergyKilocalories == expected.kilocalories)
    }

    /// #238's zones resolve when the workout is written, from the rider's profile and Health,
    /// so a retry long after the ride's state is gone still carries them.
    @Test("with an S12 override the workout carries the resolved zones, and without one it carries none")
    func zonesResolveAtWriteTime() async throws {
        for (profile, expected) in [
            (RiderProfile(zone1CeilingOverrideBPM: 130), [131, 141, 161, 176] as [Int]?),
            (RiderProfile(), nil),
        ] {
            let ride = Self.owed()
            let written = LockIsolated<[RideWorkout]>([])
            let storage = FileStorage.inMemory
            await withDependencies {
                $0.defaultFileStorage = storage
            } operation: {
                @Shared(.riderProfile) var stored
                $stored.withLock { $0 = profile }
                await withDependencies {
                    $0.persistenceClient = Self.persistence(LockIsolated([ride]))
                    $0.healthKitClient = .mock(
                        heartRateZoneCeilings: [120, 140, 160, 175],
                        onSaveWorkout: { workout in written.withValue { $0.append(workout) } }
                    )
                } operation: {
                    await RideHealthWorkout.backfill()
                }
            }
            let workout = try #require(written.value.first)
            // The pinned 130, then Health's 140/160/175, each zone starting a bpm above the one below.
            #expect(workout.heartRateZoneStartsBPM == expected)
        }
    }

    @Test("backfill stops at the first failed write, leaving that ride and the rest owed")
    func backfillStopsAtFirstFailure() async {
        let first = Self.owed(), second = Self.owed()
        let owed = LockIsolated([first, second])
        let attempts = LockIsolated<[UUID]>([])

        let settled = await withDependencies {
            $0.persistenceClient = Self.persistence(owed)
            // Sharing allowed, and the write throws anyway: a locked store fails every ride alike.
            $0.healthKitClient = .mock(onSaveWorkout: { workout in
                attempts.withValue { $0.append(workout.rideId) }
                throw WriteFailed()
            })
        } operation: {
            await RideHealthWorkout.backfill()
        }

        #expect(settled == 0)
        #expect(attempts.value == [first.rideId])
        #expect(owed.value == [first, second])
    }

    @Test("without Workouts share access the backfill reads nothing and writes nothing, and the rides stay owed")
    func noShareAccessSkipsEverything() async {
        let ride = Self.owed()
        let owed = LockIsolated([ride])
        let reads = LockIsolated(0)
        let attempts = LockIsolated(0)

        let settled = await withDependencies {
            var client = Self.persistence(owed)
            client.fetchRidesOwedHealthWorkout = {
                reads.withValue { $0 += 1 }
                return owed.value
            }
            $0.persistenceClient = client
            $0.healthKitClient = .mock(
                onSaveWorkout: { _ in attempts.withValue { $0 += 1 } },
                isWorkoutSharingAllowed: false
            )
        } operation: {
            await RideHealthWorkout.backfill()
        }

        #expect(settled == 0)
        #expect(reads.value == 0)
        #expect(attempts.value == 0)
        #expect(owed.value == [ride])
    }

    @Test("a ride deleted while its workout was being written doesn't end the batch")
    func deletedRideDoesNotEndBatch() async {
        let deleted = Self.owed(), next = Self.owed()
        let owed = LockIsolated([deleted, next])
        let written = LockIsolated<[UUID]>([])

        let settled = await withDependencies {
            var client = Self.persistence(owed)
            let settle = client.settleRideHealthWorkout
            // The live actor's answer for a row that's gone.
            client.settleRideHealthWorkout = { id in
                guard id != deleted.rideId else { throw PersistenceError.rideNotFound }
                try await settle(id)
            }
            $0.persistenceClient = client
            $0.healthKitClient = .mock(onSaveWorkout: { workout in written.withValue { $0.append(workout.rideId) } })
        } operation: {
            await RideHealthWorkout.backfill()
        }

        #expect(written.value == [deleted.rideId, next.rideId])
        #expect(settled == 2)
        #expect(owed.value == [deleted])
    }

    /// `saveWorkout` returns normally when it skips a ride another source already recorded
    /// (#250), exactly as when it writes one. Either way the ride is done with.
    @Test("a write that returns, including a skipped duplicate, settles the ride, and the next run doesn't try it again")
    func settledRideIsNotRetried() async {
        let ride = Self.owed()
        let owed = LockIsolated([ride])
        let attempts = LockIsolated(0)

        let runs = await withDependencies {
            $0.persistenceClient = Self.persistence(owed)
            $0.healthKitClient = .mock(onSaveWorkout: { _ in attempts.withValue { $0 += 1 } })
        } operation: {
            (await RideHealthWorkout.backfill(), await RideHealthWorkout.backfill())
        }

        #expect(runs.0 == 1)
        #expect(runs.1 == 0)
        #expect(attempts.value == 1)
        #expect(owed.value.isEmpty)
    }

    @Test("a ride that ends before it starts is settled without a write, and doesn't hold back the rides after it")
    func endsBeforeStartIsSettledUnwritten() async {
        let backwards = Self.owed(minutes: -1)
        let good = Self.owed()
        let owed = LockIsolated([backwards, good])
        let written = LockIsolated<[UUID]>([])

        let settled = await withDependencies {
            $0.persistenceClient = Self.persistence(owed)
            $0.healthKitClient = .mock(onSaveWorkout: { workout in written.withValue { $0.append(workout.rideId) } })
        } operation: {
            await RideHealthWorkout.backfill()
        }

        #expect(written.value == [good.rideId])
        #expect(settled == 2)
        #expect(owed.value.isEmpty)
    }

    /// #646: HealthKit raised an uncatchable exception on a ride left running for 5 days, so the
    /// launch backfill would have crashed on it at every launch.
    @Test("a ride longer than Health allows is settled without a write, and doesn't hold back the rides after it")
    func overLongRideIsSettledUnwritten() async {
        let forgotten = Self.owed(minutes: 5 * 24 * 60)
        let good = Self.owed()
        let owed = LockIsolated([forgotten, good])
        let written = LockIsolated<[UUID]>([])

        let settled = await withDependencies {
            $0.persistenceClient = Self.persistence(owed)
            $0.healthKitClient = .mock(onSaveWorkout: { workout in written.withValue { $0.append(workout.rideId) } })
        } operation: {
            await RideHealthWorkout.backfill()
        }

        #expect(written.value == [good.rideId])
        #expect(settled == 2)
        #expect(owed.value.isEmpty)
    }

    /// A Finish's backfill landing while the launch backfill is still writing must not write
    /// the same ride a second time.
    @Test("an overlapping backfill waits for the one running, then finds nothing left to do")
    func overlappingBackfillsRunOneAtATime() async {
        let ride = Self.owed()
        let owed = LockIsolated([ride])
        let reads = LockIsolated(0)
        let writes = LockIsolated(0)
        let (writeStarted, writeStartedContinuation) = AsyncStream<Void>.makeStream()
        let (release, releaseContinuation) = AsyncStream<Void>.makeStream()

        await withDependencies {
            var client = Self.persistence(owed)
            client.fetchRidesOwedHealthWorkout = {
                reads.withValue { $0 += 1 }
                return owed.value
            }
            $0.persistenceClient = client
            // Only the very first write holds, until the second backfill has had its chance.
            $0.healthKitClient = .mock(onSaveWorkout: { _ in
                if writes.withValue({ $0 += 1; return $0 }) == 1 {
                    writeStartedContinuation.yield()
                    for await _ in release { break }
                }
            })
        } operation: {
            async let first = RideHealthWorkout.backfill()
            for await _ in writeStarted { break }
            async let second = RideHealthWorkout.backfill()
            // Real time, not yields, for the reason given on RideMapThumbnailTests' twin of this
            // test: a loaded machine can only make this pass wrongly, never fail wrongly.
            try? await Task.sleep(for: .milliseconds(200))
            #expect(reads.value == 1, "the second backfill started while the first was writing")
            releaseContinuation.yield()
            let settled = await (first, second)
            #expect(settled.0 == 1)
            #expect(settled.1 == 0)
        }
        #expect(writes.value == 1)
    }

    // MARK: - Owed or deferred (#793)

    @Test("a chosen workout is owed with full access, deferred while Free, and neither when not chosen")
    func statusFollowsAccess() async {
        func status(_ entitlements: EntitlementsClient, isChosen: Bool = true) async -> HealthWorkoutStatus {
            let id = UUID()
            return await withDependencies {
                $0.entitlements = entitlements
                $0.persistenceClient = .mock(rideExportMetadata: [id: RideExportMetadata(title: "", startedAt: Self.start)])
            } operation: {
                await RideHealthWorkout.status(rideId: id, isChosen: isChosen)
            }
        }
        #expect(await status(.unlocked) == .owed)
        #expect(await status(.trial(days: 3)) == .owed)
        #expect(await status(.free) == .deferred)
        #expect(await status(.free, isChosen: false) == .none)
        #expect(await status(.unlocked, isChosen: false) == .none)

        // The trial ran out during the ride: it finishes with what it started with (§3).
        var ranOutMidRide = EntitlementsClient.free
        ranOutMidRide.fullAccessAtRideStart = { $0 == Self.start }
        #expect(await status(ranOutMidRide) == .owed)
    }

    @Test("a workout written long after the finish carries the calories the ride stored, not today's weight's")
    func storedCaloriesAreWritten() async throws {
        let written = LockIsolated<RideWorkout?>(nil)
        try await withDependencies {
            $0.persistenceClient = .mock()
            $0.healthKitClient = .mock(bodyMassKilograms: 60, onSaveWorkout: { written.setValue($0) })
        } operation: {
            try await RideHealthWorkout.write(OwedHealthWorkout(
                rideId: UUID(), startedAt: Self.start, endedAt: Self.start.addingTimeInterval(1_800),
                distanceMeters: 9_000, movingSeconds: 1_700, activeKilocalories: 321
            ))
        }
        #expect(written.value?.activeEnergyKilocalories == 321)
    }

    @Test("while Free, a ride that can't be read is deferred, never written")
    func unreadableRideIsDeferred() async {
        let status = await withDependencies {
            $0.entitlements = .free
            $0.persistenceClient = .mock()
        } operation: {
            await RideHealthWorkout.status(rideId: UUID(), isChosen: true)
        }
        #expect(status == .deferred)
    }

    // MARK: - Deleting (#452)

    @Test("deleting a ride removes its Health workout first, then the ride")
    func deleteRemovesWorkoutThenRide() async throws {
        let id = UUID()
        let calls = LockIsolated<[String]>([])

        try await withDependencies {
            $0.persistenceClient = .mock(onDeleteRide: { id in calls.withValue { $0.append("ride \(id)") } })
            $0.healthKitClient = .mock(onDeleteWorkout: { id in calls.withValue { $0.append("workout \(id)") } })
        } operation: {
            try await RideHealthWorkout.deleteRide(id)
        }

        #expect(calls.value == ["workout \(id)", "ride \(id)"])
    }

    /// The other order would leave a workout in Health that no screen can reach.
    @Test("a Health delete that throws leaves the ride undeleted, and the error reaches the caller")
    func failedWorkoutDeleteKeepsRide() async {
        let rideDeletes = LockIsolated(0)

        await #expect(throws: WriteFailed.self) {
            try await withDependencies {
                $0.persistenceClient = .mock(onDeleteRide: { _ in rideDeletes.withValue { $0 += 1 } })
                $0.healthKitClient = .mock(onDeleteWorkout: { _ in throw WriteFailed() })
            } operation: {
                try await RideHealthWorkout.deleteRide(UUID())
            }
        }
        #expect(rideDeletes.value == 0)
    }

    /// Distance and energy have share access of their own: Workouts off doesn't mean nothing
    /// of the ride's is left in Health. The client skips each type it can't delete.
    @Test("without Workouts share access the delete still goes to Health, then deletes the ride")
    func deleteWithoutWorkoutShareStillAsksHealth() async throws {
        let id = UUID()
        let workoutDeletes = LockIsolated(0)
        let rideDeletes = LockIsolated<[UUID]>([])

        try await withDependencies {
            $0.persistenceClient = .mock(onDeleteRide: { id in rideDeletes.withValue { $0.append(id) } })
            $0.healthKitClient = .mock(
                onDeleteWorkout: { _ in workoutDeletes.withValue { $0 += 1 } },
                isWorkoutSharingAllowed: false
            )
        } operation: {
            try await RideHealthWorkout.deleteRide(id)
        }

        #expect(workoutDeletes.value == 1)
        #expect(rideDeletes.value == [id])
    }

    /// Deleting from S10 right after Finish (#452) lands while that Finish's backfill can still
    /// be writing the same ride's workout. The delete has to come after the write, or the write
    /// would put back the workout the delete just removed.
    @Test("a delete waits for a workout write in flight to finish")
    func deleteWaitsForWriteInFlight() async throws {
        let ride = Self.owed()
        let owed = LockIsolated([ride])
        let events = LockIsolated<[String]>([])
        let (writeStarted, writeStartedContinuation) = AsyncStream<Void>.makeStream()
        let (release, releaseContinuation) = AsyncStream<Void>.makeStream()

        try await withDependencies {
            var client = Self.persistence(owed)
            client.deleteRide = { id in
                events.withValue { $0.append("ride deleted") }
                owed.withValue { $0.removeAll { $0.rideId == id } }
            }
            $0.persistenceClient = client
            $0.healthKitClient = .mock(
                onSaveWorkout: { _ in
                    events.withValue { $0.append("write started") }
                    writeStartedContinuation.yield()
                    for await _ in release { break }
                    events.withValue { $0.append("write finished") }
                },
                onDeleteWorkout: { _ in events.withValue { $0.append("workout deleted") } }
            )
        } operation: {
            async let backfill = RideHealthWorkout.backfill()
            for await _ in writeStarted { break }
            async let delete: Void = RideHealthWorkout.deleteRide(ride.rideId)
            // Real time, as in `overlappingBackfillsRunOneAtATime`: a loaded machine can only
            // make this pass wrongly, never fail wrongly.
            try? await Task.sleep(for: .milliseconds(200))
            #expect(events.value == ["write started"], "the delete ran while the write was in flight")
            releaseContinuation.yield()
            _ = await backfill
            try await delete
        }
        #expect(events.value == ["write started", "write finished", "workout deleted", "ride deleted"])
    }
}
