import ComposableArchitecture
import Foundation
import SwiftData
import Testing
import UIKit
@testable import Cyclometer

/// #188: the ride-end sequence (`ActiveRideFeature.finishAlert(.presented(.confirmFinish))`)
/// has three writes that can fail, and every one of them was swallowed and untested.
/// Two degrade acceptably — a truncated export, a nil `gpxFileURL` — and this suite pins
/// that they still end the ride. The third did not: `finalizeRide` is the only thing that
/// sets `Ride.endedAt`, and `fetchResumableRide` treats a nil `endedAt` as "still in
/// progress", so a failed finalize made a finished ride come back as resumable at the next
/// launch.
///
/// Built on the real persistence stack with exactly one endpoint swapped for a throwing
/// one, so each test exercises the genuine pipeline around the single failure it induces.
@MainActor
@Suite("Ride end — failure paths")
struct RideEndFailureTests {

    nonisolated private static let testDate = Date(timeIntervalSince1970: 1_000_000)
    private static let coordinate = Coordinate(latitude: 43.0731, longitude: -89.4012)

    private static func fetchRide(_ id: UUID, from swiftDataStack: SwiftDataStack) throws -> Ride {
        let context = ModelContext(swiftDataStack.container)
        var descriptor = FetchDescriptor<Ride>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try #require(try context.fetch(descriptor).first)
    }

    /// One in-memory intent store shared between the ride and the simulated relaunch,
    /// standing in for the real JSON file that outlives the process.
    private static func makeRideStore(
        persistenceClient: PersistenceClient,
        documentsDirectory: URL,
        rideEndIntentClient: RideEndIntentClient,
        healthKitClient: HealthKitClient = .testValue,
        profile: RiderProfile = RiderProfile(),
        syncDestinationDefaults: [SyncDestination: Bool] = [:],
        date: DateGenerator = .constant(testDate)
    ) -> TestStoreOf<ActiveRideFeature> {
        // Seeded in the scope the state is built in: `@SharedReader` resolves on construction.
        let storage = FileStorage.inMemory
        let store = withDependencies {
            $0.defaultFileStorage = storage
        } operation: {
            @Shared(.riderProfile) var stored
            $stored.withLock { $0 = profile }
            @Shared(.appPreferences) var preferences
            $preferences.withLock { $0.syncDestinationDefaults = syncDestinationDefaults }
            return TestStore(
                initialState: ActiveRideFeature.State(recordingState: .idle)
            ) {
                RideEndHost()
            } withDependencies: {
                $0.defaultFileStorage = storage
                $0.calendar = Calendar(identifier: .gregorian)
                $0.continuousClock = TestClock()
                $0.date = date
                $0.uuid = .incrementing
                $0.hapticsClient = .testValue
                $0.audioClient = .testValue
                $0.variaRadarClient = .testValue
                $0.bleHRClient = .testValue
                $0.locationClient = .testValue
                $0.persistenceClient = persistenceClient
                $0.gpxDocumentsDirectory = documentsDirectory
                $0.rideEndIntentClient = rideEndIntentClient
                $0.healthKitClient = healthKitClient
                // Its own: rides here share ids, and `unsavedTrackPoints` is keyed by them (#345).
                $0.defaultInMemoryStorage = InMemoryStorage()
            }
        }
        store.exhaustivity = .off
        return store
    }

    /// The Rides tab's half of a Finish (#248): once the ride is finalized, `AppFeature` sends
    /// `RidesFeature.rideFinalized`, which captures the thumbnail (#725).
    /// Driven directly here, on the same real persistence stack the ride ended on;
    /// `AppFeatureTests.thumbnailSurvivesRideTeardown` pins the forwarding itself.
    private static func finishOnRidesTab(
        _ rideId: UUID,
        persistenceClient: PersistenceClient,
        mapSnapshotClient: MapSnapshotClient
    ) async {
        let store = TestStore(initialState: RidesFeature.State()) {
            RidesFeature()
        } withDependencies: {
            $0.date = .constant(testDate)
            $0.calendar = Calendar(identifier: .gregorian)
            $0.continuousClock = TestClock()
            $0.persistenceClient = persistenceClient
            $0.mapSnapshotClient = mapSnapshotClient
        }
        store.exhaustivity = .off
        await store.send(.rideFinalized(rideId))
        await store.finish(timeout: effectDrainTimeout)
    }

    /// One second later on every read. With a constant clock a ride starts and ends at the same
    /// instant, and a zero-length ride is settled without a workout (#277). Its ticks also share
    /// one timestamp, so only the first records a track point (#582), which leaves no line to draw.
    private static func movingClock() -> DateGenerator {
        let reads = LockIsolated(0.0)
        return DateGenerator { reads.withValue { $0 += 1; return testDate.addingTimeInterval($0) } }
    }

    /// A cold launch against the same persistence: `AppFeature`'s `.task`, drained.
    private static func relaunch(
        persistenceClient: PersistenceClient,
        documentsDirectory: URL,
        rideEndIntentClient: RideEndIntentClient,
        healthKitClient: HealthKitClient
    ) async {
        let appStore = TestStore(initialState: AppFeature.State()) {
            AppFeature()
        } withDependencies: {
            $0.calendar = Calendar(identifier: .gregorian)
            $0.continuousClock = TestClock()
            $0.date = .constant(Self.testDate.addingTimeInterval(600))
            $0.uuid = .incrementing
            $0.bleCSCClient = .testValue
            $0.bleHRClient = .testValue
            $0.variaRadarClient = .testValue
            $0.locationClient = .testValue
            $0.hapticsClient = .testValue
            $0.screenClient = .testValue
            $0.persistenceClient = persistenceClient
            $0.gpxDocumentsDirectory = documentsDirectory
            $0.rideEndIntentClient = rideEndIntentClient
            $0.healthKitClient = healthKitClient
            $0.mapSnapshotClient = Self.countingSnapshots(LockIsolated(0))
        }
        appStore.exhaustivity = .off
        await appStore.send(.task)
        await appStore.finish(timeout: effectDrainTimeout)
    }

    /// Stands in for MapKit's tiles (#177): counts renders and answers each appearance with
    /// its own bytes, so a test can tell the two stored images apart.
    private static func countingSnapshots(_ renders: LockIsolated<Int>) -> MapSnapshotClient {
        MapSnapshotClient { _, _, _, style in
            renders.withValue { $0 += 1 }
            return Data(style == .dark ? "dark".utf8 : "light".utf8)
        }
    }

    /// Start → record a few seconds → pause → finish → confirm, then drain the
    /// fire-and-forget ride-end pipeline. Three ticks is deliberately short of the 30-tick
    /// checkpoint, so nothing reaches persistence until the final flush.
    ///
    /// `until` is the caller's evidence that the fire-and-forget pipeline has finished.
    /// It is required because `skipInFlightEffects` **cancels** in-flight effects rather
    /// than awaiting them: without observing the pipeline first, a loaded machine kills
    /// it mid-flight and the assertions below see a half-ended ride. CI on 2026-09-07
    /// caught exactly that here (`pending.gpxFileURL → nil`).
    ///
    /// `speedMPS`, when given, is held for the recorded seconds so the ride covers distance.
    private static func runRideToEnd(
        _ store: TestStoreOf<ActiveRideFeature>,
        speedMPS: Double? = nil,
        heartRateBPM: Int? = nil,
        until pipelineFinished: @escaping @Sendable (UUID) -> Bool
    ) async -> UUID {
        await store.startFreshRide()
        let rideId = store.state.rideId

        await store.send(.locationUpdated(LocationUpdate(
            coordinate: coordinate, altitude: 12, speed: 5,
            horizontalAccuracy: 5, heading: 90, timestamp: testDate
        )))
        if let speedMPS {
            await store.send(.speed(.gpsSpeedReceived(speedMPS)))
        }
        if let heartRateBPM {
            // A strap, not a stray reading: unpaired, the tick blanks heart rate with no source
            // behind it (#161). Pairing opens the 10 s warm-up that drops readings (#221), so
            // resend until one lands — a store with a moving clock gets there in a few sends.
            await store.send(.heartRate(.hrPairingChanged(true)))
            for _ in 1...20 where store.state.heartRate.heartRateBPM != heartRateBPM {
                await store.send(.heartRate(.heartRateUpdated(heartRateBPM)))
            }
        }
        for _ in 1...3 {
            await store.send(.elapsedTick)
        }

        await store.send(.pauseTapped)
        await store.send(.finishTapped)
        await store.send(.finishAlert(.presented(.confirmFinish)))
        await expectEventually { pipelineFinished(rideId) }
        await store.skipInFlightEffects(strict: false)
        await store.finish(timeout: effectDrainTimeout)
        return rideId
    }

    /// S10 closing with its Apple Health row as `sendsToHealth` (#631), which is what writes the
    /// workout now: a Finish doesn't. `AppFeature`'s own close is pinned in
    /// `RideSummaryPresentationTests`; this is its Health half, on the real persistence stack.
    /// With the ride store's dependencies, so the write reads the same file storage the ride did
    /// (an S12 zone override, #238).
    private static func closeRideSummary(
        _ rideId: UUID,
        sendsToHealth: Bool = true,
        store: TestStoreOf<ActiveRideFeature>
    ) async {
        await withDependencies {
            $0 = store.dependencies
        } operation: {
            @Dependency(\.persistenceClient) var persistenceClient
            try? await persistenceClient.setHealthWorkoutStatus(rideId, sendsToHealth ? .owed : .none)
            await RideHealthWorkout.backfill()
        }
    }

    /// The ride's finalize has landed: what the tests below wait for before closing S10.
    private static func isEnded(_ swiftDataStack: SwiftDataStack) -> @Sendable (UUID) -> Bool {
        { fetchRideIfPresent($0, from: swiftDataStack)?.endedAt != nil }
    }

    private static func makeTempDirectory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    // MARK: - Paths that degrade acceptably

    @Test("a flushTrackPoints failure at ride end still ends the ride and still writes a GPX file, missing only the unflushed points")
    func flushFailureTruncatesExportButStillEndsRide() async throws {
        let (liveClient, swiftDataStack) = PersistenceClientTests.makeLiveClient()
        var client = liveClient
        let attempts = LockIsolated<[[TrackPointDTO]]>([])
        client.flushTrackPoints = { batch in
            attempts.withValue { $0.append(batch) }
            throw WriteFailed()
        }

        let tempDir = Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let rideEndIntent = RideEndIntentClient.inMemory()

        let store = Self.makeRideStore(persistenceClient: client, documentsDirectory: tempDir, rideEndIntentClient: rideEndIntent)
        // finalizeRide still succeeds here, so the ride reaching `.ended` is the signal.
        let rideId = await Self.runRideToEnd(store) {
            fetchRideIfPresent($0, from: swiftDataStack)?.recordingState == .ended
        }

        // The pause's flush (#505) puts its batch back; the ride end then tries it and retries once,
        // with the same points, and records it for S10 to tell the rider (#345).
        #expect(attempts.value.count == 3)
        let batch = try #require(attempts.value.first)
        #expect(!batch.isEmpty)
        #expect(attempts.value.last == batch)
        let timestamps = batch.map(\.timestamp)
        #expect(unsavedTrack(in: store.dependencies).wrappedValue[rideId] == timestamps.min()!...timestamps.max()!)

        // The ride still closes out — a lost flush must not strand it out of `.ended`.
        let ride = try Self.fetchRide(rideId, from: swiftDataStack)
        #expect(ride.recordingState == .ended)
        #expect(ride.endedAt != nil)

        // And a file is still produced, just without the points that never landed.
        let gpxURL = try #require(ride.gpxFileURL)
        let parsed = try GPXParsing.parse(try String(contentsOf: gpxURL, encoding: .utf8))
        #expect(parsed.trackPoints.isEmpty)
        #expect(try await client.fetchTrackPoints(rideId).isEmpty)

        // finalizeRide succeeded, so the end intent is discharged.
        #expect(rideEndIntent.loadAll().isEmpty)
    }

    @Test("a ride-end flush that fails once is retried: every point is written once, and the rider isn't told of a loss (#345)")
    func flushFailingOnceIsRetried() async throws {
        let (liveClient, swiftDataStack) = PersistenceClientTests.makeLiveClient()
        var client = liveClient
        let attempts = LockIsolated<[Int]>([])
        // The pause's flush (#505) fails too, so the ride end gets the points and must retry them.
        client.flushTrackPoints = { batch in
            let fails = attempts.withValue { $0.append(batch.count); return $0.count <= 2 }
            if fails { throw WriteFailed() }
            try await liveClient.flushTrackPoints(batch)
        }

        let tempDir = Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let store = Self.makeRideStore(persistenceClient: client, documentsDirectory: tempDir, rideEndIntentClient: .inMemory())
        let rideId = await Self.runRideToEnd(store) {
            fetchRideIfPresent($0, from: swiftDataStack)?.recordingState == .ended
        }

        #expect(attempts.value.count == 3)
        let recorded = try #require(attempts.value.first)
        #expect(recorded > 0)
        let stored = try await client.fetchTrackPoints(rideId)
        #expect(stored.count == recorded)
        #expect(Set(stored.map(\.id)).count == recorded)

        let gpxURL = try #require(try Self.fetchRide(rideId, from: swiftDataStack).gpxFileURL)
        let parsed = try GPXParsing.parse(try String(contentsOf: gpxURL, encoding: .utf8))
        #expect(parsed.trackPoints.count == recorded)
        #expect(unsavedTrack(in: store.dependencies).wrappedValue[rideId] == nil)
    }

    @Test("a GPX export failure at ride end still ends the ride, with a nil gpxFileURL")
    func exportFailureStillEndsRideWithNilURL() async throws {
        let (liveClient, swiftDataStack) = PersistenceClientTests.makeLiveClient()
        var client = liveClient
        // GPXExporter.generate reads the ride's metadata first, so this is the seam that
        // makes the export — and only the export — fail.
        client.fetchRide = { _ in throw PersistenceError.rideNotFound }

        let tempDir = Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let rideEndIntent = RideEndIntentClient.inMemory()

        let store = Self.makeRideStore(persistenceClient: client, documentsDirectory: tempDir, rideEndIntentClient: rideEndIntent)
        // Only the export fails, so finalizeRide still lands the ride in `.ended`.
        let rideId = await Self.runRideToEnd(store) {
            fetchRideIfPresent($0, from: swiftDataStack)?.recordingState == .ended
        }

        let ride = try Self.fetchRide(rideId, from: swiftDataStack)
        #expect(ride.recordingState == .ended)
        #expect(ride.endedAt != nil)
        #expect(ride.gpxFileURL == nil)
        #expect(rideEndIntent.loadAll().isEmpty)
    }

    // MARK: - Map thumbnail (#177)

    @Test("a finished ride gets its map thumbnail, both appearances, rendered once after it is finalized")
    func finishedRideGetsItsThumbnail() async throws {
        let (client, swiftDataStack) = PersistenceClientTests.makeLiveClient()
        let tempDir = Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let renders = LockIsolated(0)

        let store = Self.makeRideStore(
            persistenceClient: client, documentsDirectory: tempDir, rideEndIntentClient: .inMemory(),
            date: Self.movingClock()
        )
        let rideId = await Self.runRideToEnd(store) {
            fetchRideIfPresent($0, from: swiftDataStack)?.endedAt != nil
        }
        await Self.finishOnRidesTab(
            rideId, persistenceClient: client, mapSnapshotClient: Self.countingSnapshots(renders)
        )

        let ride = try Self.fetchRide(rideId, from: swiftDataStack)
        #expect(ride.recordingState == .ended)
        #expect(ride.mapThumbnailLight == Data("light".utf8))
        #expect(ride.mapThumbnailDark == Data("dark".utf8))
        // One light, one dark: captured once, not per list render.
        #expect(renders.value == 2)
    }

    @Test("a map thumbnail failure at ride end leaves the ride ended with its GPX, and the next launch captures it")
    func thumbnailFailureStillEndsRide() async throws {
        let (client, swiftDataStack) = PersistenceClientTests.makeLiveClient()
        let tempDir = Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let rideEndIntent = RideEndIntentClient.inMemory()
        let attempts = LockIsolated(0)

        let store = Self.makeRideStore(
            persistenceClient: client, documentsDirectory: tempDir, rideEndIntentClient: rideEndIntent,
            date: Self.movingClock()
        )
        let rideId = await Self.runRideToEnd(store) {
            fetchRideIfPresent($0, from: swiftDataStack)?.endedAt != nil
        }
        await Self.finishOnRidesTab(
            rideId, persistenceClient: client,
            mapSnapshotClient: MapSnapshotClient { _, _, _, _ in
                attempts.withValue { $0 += 1 }
                throw MapSnapshotError.unavailable
            }
        )

        #expect(attempts.value > 0)
        let ride = try Self.fetchRide(rideId, from: swiftDataStack)
        #expect(ride.recordingState == .ended)
        #expect(ride.endedAt != nil)
        #expect(ride.gpxFileURL != nil)
        #expect(ride.mapThumbnailLight == nil)
        #expect(ride.mapThumbnailDark == nil)
        #expect(rideEndIntent.loadAll().isEmpty)

        // Next launch, back online: the thumbnail is late, not lost.
        let appStore = TestStore(initialState: AppFeature.State()) {
            AppFeature()
        } withDependencies: {
            $0.calendar = Calendar(identifier: .gregorian)
            $0.continuousClock = TestClock()
            $0.date = .constant(Self.testDate.addingTimeInterval(600))
            $0.uuid = .incrementing
            $0.bleCSCClient = .testValue
            $0.bleHRClient = .testValue
            $0.variaRadarClient = .testValue
            $0.locationClient = .testValue
            $0.hapticsClient = .testValue
            $0.screenClient = .testValue
            $0.persistenceClient = client
            $0.gpxDocumentsDirectory = tempDir
            $0.rideEndIntentClient = rideEndIntent
            // The launch backfill writes the ride's owed workout (#277).
            $0.healthKitClient = .mock()
            $0.mapSnapshotClient = Self.countingSnapshots(LockIsolated(0))
        }
        appStore.exhaustivity = .off
        await appStore.send(.task)
        await appStore.finish(timeout: effectDrainTimeout)

        let relaunched = try Self.fetchRide(rideId, from: swiftDataStack)
        #expect(relaunched.mapThumbnailLight == Data("light".utf8))
        #expect(relaunched.mapThumbnailDark == Data("dark".utf8))
    }

    // MARK: - Apple Health workout (#250, #631)

    @Test("a Finish writes no workout, and leaves the ride owed one while the remembered Apple Health choice is on (#631)")
    func finishWritesNoWorkout() async throws {
        let (client, swiftDataStack) = PersistenceClientTests.makeLiveClient()
        let tempDir = Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let writes = LockIsolated(0)
        let store = Self.makeRideStore(
            persistenceClient: client, documentsDirectory: tempDir, rideEndIntentClient: .inMemory(),
            healthKitClient: .mock(onSaveWorkout: { _ in writes.withValue { $0 += 1 } }),
            date: Self.movingClock()
        )
        // Waits for the finish stats too, the finish effect's last step, so a write it made would be in.
        let rideId = await Self.runRideToEnd(store) {
            fetchRideIfPresent($0, from: swiftDataStack)?.isFinishStatsOwed == false
        }

        #expect(writes.value == 0)
        #expect(try Self.fetchRide(rideId, from: swiftDataStack).isHealthWorkoutOwed)
    }

    @Test("with Apple Health remembered off, the ride is never owed a workout, so a kill before S10 closes writes none (#631)")
    func rememberedHealthOffIsNotOwed() async throws {
        let (client, swiftDataStack) = PersistenceClientTests.makeLiveClient()
        let tempDir = Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let rideEndIntent = RideEndIntentClient.inMemory()
        let writes = LockIsolated(0)
        let healthKit = HealthKitClient.mock(onSaveWorkout: { _ in writes.withValue { $0 += 1 } })
        let store = Self.makeRideStore(
            persistenceClient: client, documentsDirectory: tempDir, rideEndIntentClient: rideEndIntent,
            healthKitClient: healthKit, syncDestinationDefaults: [.appleHealth: false], date: Self.movingClock()
        )
        let rideId = await Self.runRideToEnd(store, until: Self.isEnded(swiftDataStack))
        #expect(try Self.fetchRide(rideId, from: swiftDataStack).isHealthWorkoutOwed == false)

        // Killed with S10 still open: the launch backfill finds nothing owed.
        await Self.relaunch(
            persistenceClient: client, documentsDirectory: tempDir,
            rideEndIntentClient: rideEndIntent, healthKitClient: healthKit
        )
        #expect(writes.value == 0)
    }

    @Test("closing S10 with Apple Health off clears a ride the remembered choice left owed, and writes nothing (#631)")
    func closingWithHealthOffWritesNothing() async throws {
        let (client, swiftDataStack) = PersistenceClientTests.makeLiveClient()
        let tempDir = Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let writes = LockIsolated(0)
        let healthKit = HealthKitClient.mock(onSaveWorkout: { _ in writes.withValue { $0 += 1 } })
        let store = Self.makeRideStore(
            persistenceClient: client, documentsDirectory: tempDir, rideEndIntentClient: .inMemory(),
            healthKitClient: healthKit, date: Self.movingClock()
        )
        let rideId = await Self.runRideToEnd(store, until: Self.isEnded(swiftDataStack))

        await Self.closeRideSummary(rideId, sendsToHealth: false, store: store)

        #expect(writes.value == 0)
        #expect(try Self.fetchRide(rideId, from: swiftDataStack).isHealthWorkoutOwed == false)
    }

    @Test("a ride sent to Apple Health from S10 is written once, after it is finalized, with the persisted ride's start, end, distance and track")
    func finishedRideIsWrittenToHealthAfterFinalize() async throws {
        let (client, swiftDataStack) = PersistenceClientTests.makeLiveClient()
        let tempDir = Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let written = LockIsolated<[RideWorkout]>([])
        // Read inside the write, not after it: what matters is whether the ride was already
        // durably ended at the moment its workout left for Apple Health.
        let endedAtWhenWritten = LockIsolated<Date?>(nil)

        // A clock that moves, one second per read: with a constant one the ride starts and ends
        // at the same instant, and a workout built from the wrong one of the two still matches.
        let reads = LockIsolated(0.0)
        let movingClock = DateGenerator {
            reads.withValue { $0 += 1; return Self.testDate.addingTimeInterval($0) }
        }
        let store = Self.makeRideStore(
            persistenceClient: client, documentsDirectory: tempDir, rideEndIntentClient: .inMemory(),
            healthKitClient: .mock(onSaveWorkout: { workout in
                endedAtWhenWritten.setValue(fetchRideIfPresent(workout.rideId, from: swiftDataStack)?.endedAt)
                written.withValue { $0.append(workout) }
            }),
            date: movingClock
        )
        let rideId = await Self.runRideToEnd(store, speedMPS: 5, until: Self.isEnded(swiftDataStack))
        await Self.closeRideSummary(rideId, store: store)

        let ride = try Self.fetchRide(rideId, from: swiftDataStack)
        // Moving, so the distance comparison below can't pass on two zeros.
        #expect(ride.distanceMeters > 0)
        let workout = try #require(written.value.first)
        let endedAt = try #require(ride.endedAt)
        #expect(written.value.count == 1)
        #expect(endedAtWhenWritten.value == endedAt)
        #expect(ride.startedAt < endedAt)
        // The persisted track becomes the workout's route (#295) — non-empty, so the
        // comparison below can't pass on two empty lists.
        let trackPoints = try await client.fetchTrackPoints(rideId)
        #expect(!trackPoints.isEmpty)
        #expect(workout == RideWorkout(
            rideId: rideId,
            startedAt: ride.startedAt,
            endedAt: endedAt,
            distanceMeters: ride.distanceMeters,
            trackPoints: trackPoints,
            // The mock has no body mass, so no energy rather than a guessed weight (#276).
            activeEnergyKilocalories: nil,
            // No zones in Health either, but no S12 override, so no stamp: the app's Karvonen
            // guess never goes over zones the rider may have in Health (#238).
            heartRateZoneStartsBPM: nil
        ))
    }

    @Test("with Health's own preferred zones in effect, the workout isn't stamped with zones (#238)")
    func healthZonesAreNotStamped() async throws {
        let (client, swiftDataStack) = PersistenceClientTests.makeLiveClient()
        let tempDir = Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let written = LockIsolated<[RideWorkout]>([])
        let reads = LockIsolated(0.0)
        let movingClock = DateGenerator {
            reads.withValue { $0 += 1; return Self.testDate.addingTimeInterval($0) }
        }
        let store = Self.makeRideStore(
            persistenceClient: client, documentsDirectory: tempDir, rideEndIntentClient: .inMemory(),
            healthKitClient: .mock(heartRateZoneCeilings: [120, 140, 160, 175], onSaveWorkout: { workout in
                written.withValue { $0.append(workout) }
            }),
            date: movingClock
        )
        let rideId = await Self.runRideToEnd(store, speedMPS: 5, until: Self.isEnded(swiftDataStack))
        await Self.closeRideSummary(rideId, store: store)

        // The ride did see Health's zones — otherwise nil here would prove nothing.
        #expect(store.state.heartRate.healthZoneCeilingsBPM == [120, 140, 160, 175])
        let workout = try #require(written.value.first)
        #expect(workout.heartRateZoneStartsBPM == nil)
    }

    @Test("with a boundary overridden in S12, the workout carries the zones the dashboard used (#238)")
    func overriddenZonesAreStamped() async throws {
        let (client, swiftDataStack) = PersistenceClientTests.makeLiveClient()
        let tempDir = Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let written = LockIsolated<[RideWorkout]>([])
        let reads = LockIsolated(0.0)
        let movingClock = DateGenerator {
            reads.withValue { $0 += 1; return Self.testDate.addingTimeInterval($0) }
        }
        let store = Self.makeRideStore(
            persistenceClient: client, documentsDirectory: tempDir, rideEndIntentClient: .inMemory(),
            healthKitClient: .mock(heartRateZoneCeilings: [120, 140, 160, 175], onSaveWorkout: { workout in
                written.withValue { $0.append(workout) }
            }),
            profile: RiderProfile(zone1CeilingOverrideBPM: 130),
            date: movingClock
        )
        let rideId = await Self.runRideToEnd(store, speedMPS: 5, until: Self.isEnded(swiftDataStack))
        await Self.closeRideSummary(rideId, store: store)

        #expect(store.state.heartRate.healthZoneCeilingsBPM == [120, 140, 160, 175])
        let workout = try #require(written.value.first)
        // The pinned 130, then Health's 140/160/175 — each zone starting a bpm above the ceiling below it.
        #expect(workout.heartRateZoneStartsBPM == [131, 141, 161, 176])
    }

    @Test("with body mass in Health, the workout carries the ride's estimated active energy")
    func workoutCarriesEstimatedEnergy() async throws {
        let (client, swiftDataStack) = PersistenceClientTests.makeLiveClient()
        let tempDir = Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let written = LockIsolated<[RideWorkout]>([])
        let reads = LockIsolated(0.0)
        let movingClock = DateGenerator {
            reads.withValue { $0 += 1; return Self.testDate.addingTimeInterval($0) }
        }
        let store = Self.makeRideStore(
            persistenceClient: client, documentsDirectory: tempDir, rideEndIntentClient: .inMemory(),
            healthKitClient: .mock(bodyMassKilograms: 75, onSaveWorkout: { workout in
                written.withValue { $0.append(workout) }
            }),
            date: movingClock
        )
        let rideId = await Self.runRideToEnd(store, speedMPS: 5, until: Self.isEnded(swiftDataStack))
        await Self.closeRideSummary(rideId, store: store)

        let ride = try Self.fetchRide(rideId, from: swiftDataStack)
        let workout = try #require(written.value.first)
        let trackPoints = try await client.fetchTrackPoints(rideId)
        let expected = RideEnergy.activeKilocalories(
            trackPoints: trackPoints,
            movingSeconds: ride.durationSeconds,
            distanceMeters: ride.distanceMeters,
            rider: RideEnergy.Rider(kilograms: 75)
        )
        // Moving, so the comparison can't pass on two zeros. No heart rate, so physics.
        #expect(expected.kilocalories > 0)
        #expect(expected.method == .physics)
        #expect(workout.activeEnergyKilocalories == expected.kilocalories)
    }

    @Test("with a strap's heart rate and the rider's weight, age and sex in Health, the workout's energy comes from heart rate")
    func workoutEnergyFromHeartRate() async throws {
        let (client, swiftDataStack) = PersistenceClientTests.makeLiveClient()
        let tempDir = Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let written = LockIsolated<[RideWorkout]>([])
        let reads = LockIsolated(0.0)
        let movingClock = DateGenerator {
            reads.withValue { $0 += 1; return Self.testDate.addingTimeInterval($0) }
        }
        let dateOfBirth = DateComponents(year: 1940, month: 6, day: 1)   // 29 on the 1970 test date
        let store = Self.makeRideStore(
            persistenceClient: client, documentsDirectory: tempDir, rideEndIntentClient: .inMemory(),
            healthKitClient: .mock(
                dateOfBirth: dateOfBirth, bodyMassKilograms: 80, biologicalSex: .male,
                onSaveWorkout: { workout in written.withValue { $0.append(workout) } }
            ),
            date: movingClock
        )
        let rideId = await Self.runRideToEnd(store, speedMPS: 5, heartRateBPM: 140, until: Self.isEnded(swiftDataStack))
        await Self.closeRideSummary(rideId, store: store)

        let ride = try Self.fetchRide(rideId, from: swiftDataStack)
        let workout = try #require(written.value.first)
        let trackPoints = try await client.fetchTrackPoints(rideId)
        let rider = RideEnergy.Rider(
            kilograms: 80,
            age: RiderProfile.age(fromDateOfBirth: dateOfBirth, on: ride.startedAt),
            sex: .male
        )
        let expected = RideEnergy.activeKilocalories(
            trackPoints: trackPoints, movingSeconds: ride.durationSeconds,
            distanceMeters: ride.distanceMeters, rider: rider
        )
        #expect(expected.method == .heartRate)
        #expect(workout.activeEnergyKilocalories == expected.kilocalories)
        // Proves the age and sex reached the estimate: without them, the same ride is physics.
        let physics = RideEnergy.activeKilocalories(
            trackPoints: trackPoints, movingSeconds: ride.durationSeconds,
            distanceMeters: ride.distanceMeters, rider: RideEnergy.Rider(kilograms: 80)
        )
        #expect(physics.kilocalories != expected.kilocalories)
    }

    @Test("an Apple Health workout write failure as S10 closes leaves the ride ended and still owed, and the next launch writes it")
    func workoutWriteFailureStillEndsRide() async throws {
        let (client, swiftDataStack) = PersistenceClientTests.makeLiveClient()
        let tempDir = Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let rideEndIntent = RideEndIntentClient.inMemory()
        let attempts = LockIsolated(0)
        // Sharing allowed, and the write throws anyway: a locked store, say.
        let failing = HealthKitClient.mock(onSaveWorkout: { _ in
            attempts.withValue { $0 += 1 }
            throw WriteFailed()
        })

        let store = Self.makeRideStore(
            persistenceClient: client, documentsDirectory: tempDir, rideEndIntentClient: rideEndIntent,
            healthKitClient: failing, date: Self.movingClock()
        )
        let rideId = await Self.runRideToEnd(store, until: Self.isEnded(swiftDataStack))
        await Self.closeRideSummary(rideId, store: store)

        let ride = try Self.fetchRide(rideId, from: swiftDataStack)
        #expect(attempts.value == 1)
        #expect(ride.recordingState == .ended)
        #expect(ride.endedAt != nil)
        #expect(ride.gpxFileURL != nil)
        #expect(rideEndIntent.loadAll().isEmpty)
        // The workout is still owed (#277)...
        #expect(ride.isHealthWorkoutOwed)

        // ...and the next launch writes it, once, from the persisted ride.
        let written = LockIsolated<[RideWorkout]>([])
        let working = HealthKitClient.mock(onSaveWorkout: { workout in written.withValue { $0.append(workout) } })
        await Self.relaunch(
            persistenceClient: client, documentsDirectory: tempDir,
            rideEndIntentClient: rideEndIntent, healthKitClient: working
        )
        let workout = try #require(written.value.first)
        #expect(written.value.count == 1)
        #expect(workout.rideId == rideId)
        #expect(workout.startedAt == ride.startedAt)
        #expect(workout.endedAt == ride.endedAt)
        #expect(workout.distanceMeters == ride.distanceMeters)
        #expect(try Self.fetchRide(rideId, from: swiftDataStack).isHealthWorkoutOwed == false)

        // Settled, so the launch after that leaves it alone.
        await Self.relaunch(
            persistenceClient: client, documentsDirectory: tempDir,
            rideEndIntentClient: rideEndIntent, healthKitClient: working
        )
        #expect(written.value.count == 1)
    }

    @Test("a ride's workout is settled once written, so no later launch writes it again")
    func writtenWorkoutIsSettled() async throws {
        let (client, swiftDataStack) = PersistenceClientTests.makeLiveClient()
        let tempDir = Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let rideEndIntent = RideEndIntentClient.inMemory()
        let writes = LockIsolated(0)
        let healthKit = HealthKitClient.mock(onSaveWorkout: { _ in writes.withValue { $0 += 1 } })

        let store = Self.makeRideStore(
            persistenceClient: client, documentsDirectory: tempDir, rideEndIntentClient: rideEndIntent,
            healthKitClient: healthKit, date: Self.movingClock()
        )
        let rideId = await Self.runRideToEnd(store, until: Self.isEnded(swiftDataStack))
        await Self.closeRideSummary(rideId, store: store)
        #expect(writes.value == 1)
        #expect(try Self.fetchRide(rideId, from: swiftDataStack).isHealthWorkoutOwed == false)

        await Self.relaunch(
            persistenceClient: client, documentsDirectory: tempDir,
            rideEndIntentClient: rideEndIntent, healthKitClient: healthKit
        )
        #expect(writes.value == 1)
    }

    // MARK: - The path that did not degrade acceptably

    @Test("a finalizeRide failure records the end intent, and the next launch closes the ride out instead of resuming it")
    func finalizeFailureIsRecoveredAtLaunchRatherThanResumed() async throws {
        let (liveClient, swiftDataStack) = PersistenceClientTests.makeLiveClient()
        var failingClient = liveClient
        failingClient.finalizeRide = { _, _, _, _, _ in throw WriteFailed() }

        let tempDir = Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let rideEndIntent = RideEndIntentClient.inMemory()

        let renders = LockIsolated(0)
        let workoutWrites = LockIsolated(0)
        let store = Self.makeRideStore(
            persistenceClient: failingClient, documentsDirectory: tempDir,
            rideEndIntentClient: rideEndIntent,
            healthKitClient: .mock(onSaveWorkout: { _ in workoutWrites.withValue { $0 += 1 } }),
            // Moving, so the closed-out ride has a span for its workout to cover (#277).
            date: Self.movingClock()
        )
        // finalizeRide is the thing failing here, so the ride never reaches `.ended`.
        // The recorded intent, carrying the GPX written before the failure, is the
        // pipeline's observable end state instead.
        let rideId = await Self.runRideToEnd(store) { rideEndIntent.load($0)?.gpxFileURL != nil }

        // The write failed, so the row still looks like a ride in progress — this is the
        // state that used to be resumed.
        let strandedRide = try Self.fetchRide(rideId, from: swiftDataStack)
        #expect(strandedRide.endedAt == nil)
        // A ride that isn't durably ended never reaches Apple Health (#250).
        #expect(workoutWrites.value == 0)
        let summary = try #require(try await liveClient.fetchResumableRide())
        #expect(summary.rideId == rideId)

        // But the rider's intent to end it survived, in storage the failed write cannot
        // reach — including the URL of the GPX that was written before the failure.
        let pending = try #require(rideEndIntent.load(rideId))
        #expect(pending.rideId == rideId)
        // The Finish's own time: after the ride started, and before the relaunch below.
        #expect(pending.endedAt > strandedRide.startedAt)
        #expect(pending.endedAt < Self.testDate.addingTimeInterval(600))
        #expect(pending.gpxFileURL != nil)

        // Relaunch: same persistence, same storage, a working finalize.
        let appStore = TestStore(initialState: AppFeature.State()) {
            AppFeature()
        } withDependencies: {
            $0.calendar = Calendar(identifier: .gregorian)
            $0.continuousClock = TestClock()
            $0.date = .constant(Self.testDate.addingTimeInterval(600))
            $0.uuid = .incrementing
            $0.bleCSCClient = .testValue
            $0.bleHRClient = .testValue
            $0.variaRadarClient = .testValue
            $0.locationClient = .testValue
            $0.hapticsClient = .testValue
            $0.screenClient = .testValue
            $0.persistenceClient = liveClient
            $0.gpxDocumentsDirectory = tempDir
            $0.rideEndIntentClient = rideEndIntent
            $0.mapSnapshotClient = Self.countingSnapshots(renders)
            $0.healthKitClient = .mock(onSaveWorkout: { workout in
                #expect(workout.rideId == rideId)
                workoutWrites.withValue { $0 += 1 }
            })
        }
        appStore.exhaustivity = .off

        await appStore.send(.resumableRideFetched(summary))
        await appStore.finish(timeout: effectDrainTimeout)

        // The ride the rider already ended is not resumed.
        #expect(appStore.state.activeRide == nil)
        #expect(appStore.state.isDashboardPresented == false)

        // It is closed out instead, keeping the export that had already been written.
        let recovered = try Self.fetchRide(rideId, from: swiftDataStack)
        #expect(recovered.recordingState == .ended)
        #expect(recovered.endedAt == pending.endedAt)
        #expect(recovered.gpxFileURL == pending.gpxFileURL)
        // And the thumbnail the failed finish never got to is captured now (#177) — only
        // now: one light and one dark in total. Counted at the end rather than checked for
        // zero after the ride store returns, which is before its finalize has even run.
        #expect(recovered.mapThumbnailLight == Data("light".utf8))
        #expect(recovered.mapThumbnailDark == Data("dark".utf8))
        #expect(renders.value == 2)
        // So is the Apple Health workout the failed finish never wrote (#277): once, then settled.
        #expect(workoutWrites.value == 1)
        #expect(recovered.isHealthWorkoutOwed == false)

        // Intent discharged, and no longer resumable.
        #expect(rideEndIntent.loadAll().isEmpty)
        #expect(try await liveClient.fetchResumableRide() == nil)
    }

    /// #607: the close-out writes the totals the Finish worked out, carried in the marker. It used to
    /// write the row's, which are only as current as the last checkpoint that saved. A failed
    /// finalize means SwiftData writes are failing, so here the pause's checkpoint fails too, and
    /// the row keeps the totals it was created with.
    @Test("a ride closed out at launch keeps its Finish's totals, and its workout carries that distance")
    func closedOutRideKeepsItsFinishTotals() async throws {
        let (liveClient, swiftDataStack) = PersistenceClientTests.makeLiveClient()
        var failingClient = liveClient
        failingClient.updateRideSummary = { _ in throw WriteFailed() }
        failingClient.finalizeRide = { _, _, _, _, _ in throw WriteFailed() }

        let tempDir = Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let rideEndIntent = RideEndIntentClient.inMemory()
        let store = Self.makeRideStore(
            persistenceClient: failingClient, documentsDirectory: tempDir,
            rideEndIntentClient: rideEndIntent, date: Self.movingClock()
        )
        let rideId = await Self.runRideToEnd(store, speedMPS: 5) { rideEndIntent.load($0)?.gpxFileURL != nil }

        let finish = try #require(rideEndIntent.load(rideId)?.summary)
        #expect(finish.recordingState == .ended)
        #expect(finish.distanceMeters > 0)
        let stranded = try Self.fetchRide(rideId, from: swiftDataStack)
        #expect(stranded.distanceMeters < finish.distanceMeters)
        #expect(stranded.durationSeconds < finish.durationSeconds)

        let workouts = LockIsolated<[RideWorkout]>([])
        await Self.relaunch(
            persistenceClient: liveClient, documentsDirectory: tempDir, rideEndIntentClient: rideEndIntent,
            healthKitClient: .mock(onSaveWorkout: { workout in workouts.withValue { $0.append(workout) } })
        )

        let recovered = try Self.fetchRide(rideId, from: swiftDataStack)
        #expect(recovered.recordingState == .ended)
        #expect(recovered.distanceMeters == finish.distanceMeters)
        #expect(recovered.durationSeconds == finish.durationSeconds)
        #expect(recovered.averageSpeedMPS == finish.averageSpeedMPS)
        #expect(recovered.speedSampleCount == finish.speedSampleCount)
        #expect(recovered.pauses == finish.pauses)
        #expect(workouts.value.map(\.distanceMeters) == [finish.distanceMeters])
        #expect(rideEndIntent.loadAll().isEmpty)
    }

    /// #583: markers are kept per ride. A launch close-out racing a start (#357) can fail its
    /// finalize too, and keeps the leftover's marker for the next launch (#580). The ride that was
    /// starting then finishes and writes its own. With one slot that write took the leftover's,
    /// so the next launch found the leftover without it and resumed it (#188), and its export
    /// was left for the sweep (#346).
    @Test("a leftover's marker kept by a failed launch close-out survives the next ride's Finish")
    func failedCloseOutsMarkerSurvivesTheNextRidesFinish() async throws {
        let (liveClient, swiftDataStack) = PersistenceClientTests.makeLiveClient()
        var failingClient = liveClient
        failingClient.finalizeRide = { _, _, _, _, _ in throw WriteFailed() }

        let tempDir = Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let rideEndIntent = RideEndIntentClient.inMemory()

        // The leftover: ended by the rider, but its finalize failed after the export was written.
        let leftoverStore = Self.makeRideStore(
            persistenceClient: failingClient, documentsDirectory: tempDir,
            rideEndIntentClient: rideEndIntent, date: Self.movingClock()
        )
        let leftover = await Self.runRideToEnd(leftoverStore) { rideEndIntent.load($0)?.gpxFileURL != nil }
        let marker = try #require(rideEndIntent.load(leftover))
        let export = try #require(marker.gpxFileURL)
        let summary = try #require(try await liveClient.fetchResumableRide())
        #expect(summary.rideId == leftover)

        // The next launch's fetch lands with a new ride under way, and its close-out fails too.
        let raceStore = TestStore(initialState: AppFeature.State(
            activeRide: ActiveRideFeature.State(rideId: UUID(), recordingState: .active),
            isDashboardPresented: true
        )) {
            AppFeature()
        } withDependencies: {
            $0.calendar = Calendar(identifier: .gregorian)
            $0.date = .constant(Self.testDate.addingTimeInterval(300))
            $0.persistenceClient = failingClient
            $0.gpxDocumentsDirectory = tempDir
            $0.rideEndIntentClient = rideEndIntent
            $0.healthKitClient = .testValue
            $0.mapSnapshotClient = Self.countingSnapshots(LockIsolated(0))
        }
        raceStore.exhaustivity = .off
        await raceStore.send(.resumableRideFetched(summary))
        await raceStore.receive(\.rides.reloadRides)
        await raceStore.finish(timeout: effectDrainTimeout)
        #expect(try Self.fetchRide(leftover, from: swiftDataStack).endedAt == nil)
        #expect(rideEndIntent.loadAll() == [marker])

        // The new ride finishes normally: its own marker is written, then cleared by its finalize.
        let nextStore = Self.makeRideStore(
            persistenceClient: liveClient, documentsDirectory: tempDir, rideEndIntentClient: rideEndIntent
        )
        let next = await Self.runRideToEnd(nextStore) {
            fetchRideIfPresent($0, from: swiftDataStack)?.recordingState == .ended
        }
        #expect(next != leftover)
        #expect(rideEndIntent.loadAll() == [marker])

        // Relaunch with a working finalize: the leftover is closed with its marker, not resumed.
        // The launch backfill writes the next ride's owed workout (#277).
        await Self.relaunch(
            persistenceClient: liveClient, documentsDirectory: tempDir,
            rideEndIntentClient: rideEndIntent, healthKitClient: .mock()
        )
        let recovered = try Self.fetchRide(leftover, from: swiftDataStack)
        #expect(recovered.recordingState == .ended)
        #expect(recovered.endedAt == marker.endedAt)
        #expect(recovered.gpxFileURL == export)
        #expect(rideEndIntent.loadAll().isEmpty)
        #expect(try await liveClient.fetchResumableRide() == nil)

        // And one more: with nothing resumable the sweep runs (#346), and the export, now named
        // by its row, is kept.
        await Self.relaunch(
            persistenceClient: liveClient, documentsDirectory: tempDir,
            rideEndIntentClient: rideEndIntent, healthKitClient: .mock()
        )
        #expect(FileManager.default.fileExists(atPath: export.path(percentEncoded: false)))
    }

    @Test("a stale marker for a different ride does not stop a genuinely interrupted ride from resuming")
    func staleMarkerDoesNotBlockAGenuineResume() async throws {
        let tempDir = Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // A marker left by some other ride entirely — it must not be read as "this ride
        // is over" for the ride actually being recovered.
        let rideEndIntent = RideEndIntentClient.inMemory(
            initial: PendingRideEnd(rideId: UUID(), endedAt: Self.testDate, gpxFileURL: nil)
        )

        let interruptedSummary = RideSummaryUpdate(
            rideId: UUID(), recordingState: .active,
            durationSeconds: 120, distanceMeters: 800, averageSpeedMPS: 5, maxSpeedMPS: 9
        )

        let appStore = TestStore(initialState: AppFeature.State()) {
            AppFeature()
        } withDependencies: {
            $0.calendar = Calendar(identifier: .gregorian)
            $0.continuousClock = TestClock()
            $0.date = .constant(Self.testDate)
            $0.uuid = .incrementing
            $0.bleCSCClient = .testValue
            $0.bleHRClient = .testValue
            $0.variaRadarClient = .testValue
            $0.locationClient = .testValue
            $0.hapticsClient = .testValue
            $0.screenClient = .testValue
            $0.persistenceClient = .mock(resumableRide: interruptedSummary)
            $0.gpxDocumentsDirectory = tempDir
            $0.rideEndIntentClient = rideEndIntent
        }
        appStore.exhaustivity = .off

        await appStore.send(.resumableRideFetched(interruptedSummary))

        #expect(appStore.state.activeRide?.rideId == interruptedSummary.rideId)
        #expect(appStore.state.isDashboardPresented == true)

        // Tear the resumed ride's effects down through the real flow.
        await appStore.send(.activeRide(.pauseTapped))
        await appStore.send(.activeRide(.finishTapped))
        await appStore.send(.activeRide(.finishAlert(.presented(.confirmFinish))))
        await appStore.receive(\.activeRide.delegate.finished)
        await appStore.skipInFlightEffects(strict: false)
        await appStore.finish(timeout: effectDrainTimeout)
    }
}
