import ComposableArchitecture
import Foundation
import Testing
@testable import Cyclometer

/// Spotlight kept from `PersistenceClient`'s live layer (#529): every writer of a finished ride or a
/// library route keeps the index equal to the store, with no feature involved.
@Suite("Spotlight indexing")
struct SpotlightIndexingTests {
    private static let start = Date(timeIntervalSince1970: 1_790_000_000)

    private static func makeClient(_ sink: RecordingSearchIndexSink) -> PersistenceClient {
        PersistenceClient.live(
            coreDataContainer: CoreDataStack(inMemory: true).container,
            modelContainer: SwiftDataStack(inMemory: true).container,
            searchIndexSink: sink
        )
    }

    private static func summary(_ id: UUID) -> RideSummaryUpdate {
        RideSummaryUpdate(rideId: id, durationSeconds: 3_600, distanceMeters: 30_000, averageSpeedMPS: 8.3, maxSpeedMPS: 14)
    }

    @Test("A finished ride is indexed; one in progress never is, even renamed")
    func finishedRidesOnly() async throws {
        let sink = RecordingSearchIndexSink()
        let client = Self.makeClient(sink)
        let id = UUID()

        try await client.createRide(id, Self.start, nil)
        try await client.updateRideSummary(Self.summary(id))
        try await client.renameRide(id, "Not yet")
        await client.waitForSearchIndex()
        #expect(await sink.rides.isEmpty)

        try await client.finalizeRide(id, Self.start.addingTimeInterval(3_600), Self.summary(id), nil, .none)
        await client.waitForSearchIndex()
        #expect(await sink.rides == [id: "Not yet"])
    }

    @Test("A ride closed out at launch is indexed, named as S14 names an untitled ride")
    func closedOutAtLaunch() async throws {
        let sink = RecordingSearchIndexSink()
        let client = Self.makeClient(sink)
        let id = UUID()

        try await client.createRide(id, Self.start, nil)
        try await client.finalizeRideWithoutWorkout(id, Self.start.addingTimeInterval(3_600), Self.summary(id))
        await client.waitForSearchIndex()

        #expect(await sink.rides == [id: "Ride"])
    }

    @Test("Backfilled finish stats reindex the ride, with no rebuild (#818)")
    func finishStatsBackfill() async throws {
        let sink = RecordingSearchIndexSink()
        let client = Self.makeClient(sink)
        let id = UUID()
        try await client.createRide(id, Self.start, nil)
        try await client.finalizeRide(id, Self.start.addingTimeInterval(3_600), Self.summary(id), nil, .none)
        await client.waitForSearchIndex()
        #expect(await sink.elevationGains.isEmpty)

        try await client.saveRideFinishStats(id, RideFinishStats(
            ascentMeters: 120, descentMeters: 118, activeKilocalories: nil
        ))
        await client.waitForSearchIndex()

        #expect(await sink.elevationGains == [id: Measurement(value: 120, unit: .meters)])
        #expect(await sink.deleteAllCount == 0)
    }

    @Test("A ride found to be indoor is indexed again without its elevation gain (#831)")
    func indoorCheck() async throws {
        let sink = RecordingSearchIndexSink()
        let client = Self.makeClient(sink)
        let id = UUID()
        try await client.createRide(id, Self.start, nil)
        try await client.finalizeRide(id, Self.start.addingTimeInterval(3_600), Self.summary(id), nil, .none)
        try await client.saveRideFinishStats(id, RideFinishStats(
            ascentMeters: 38, descentMeters: 36, activeKilocalories: nil
        ))
        await client.waitForSearchIndex()
        #expect(await sink.elevationGains == [id: Measurement(value: 38, unit: .meters)])

        try await client.saveRideIsIndoor(id, true)
        await client.waitForSearchIndex()

        #expect(await sink.rides == [id: "Ride"])
        #expect(await sink.elevationGains.isEmpty)
        #expect(await sink.deleteAllCount == 0)
    }

    @Test("A rename shows the new name; a delete removes the ride")
    func renameAndDelete() async throws {
        let sink = RecordingSearchIndexSink()
        let client = Self.makeClient(sink)
        let id = UUID()
        try await client.createRide(id, Self.start, nil)
        try await client.finalizeRide(id, Self.start.addingTimeInterval(3_600), Self.summary(id), nil, .none)

        try await client.renameRide(id, "Fargo Morning Loop")
        await client.waitForSearchIndex()
        #expect(await sink.rides == [id: "Fargo Morning Loop"])

        try await client.deleteRide(id)
        await client.waitForSearchIndex()
        #expect(await sink.rides.isEmpty)
    }

    @Test("An imported route is indexed and a deleted one removed; a Strava route never is")
    func routes() async throws {
        let sink = RecordingSearchIndexSink()
        let client = Self.makeClient(sink)

        let route = try await client.importRoute(RoutePersistenceTests.climbingRoute())
        await client.waitForSearchIndex()
        #expect(await sink.routes == [route.id: "Sauratown Ridge"])

        _ = try await client.saveStravaRoute(RoutePersistenceTests.climbingRoute(name: "From Strava"), "r-1", Self.start)
        await client.waitForSearchIndex()
        #expect(await sink.routes == [route.id: "Sauratown Ridge"])

        try await client.deleteRoute(route.id)
        await client.waitForSearchIndex()
        #expect(await sink.routes.isEmpty)
    }

    @Test("An overwritten route is indexed under its id with the new file's name (#721)")
    func overwrittenRoute() async throws {
        let sink = RecordingSearchIndexSink()
        let client = Self.makeClient(sink)

        let route = try await client.importRoute(RoutePersistenceTests.climbingRoute())
        _ = try await client.replaceRoute(route.id, RoutePersistenceTests.climbingRoute(name: "SAURATOWN RIDGE"))
        await client.waitForSearchIndex()
        #expect(await sink.routes == [route.id: "SAURATOWN RIDGE"])
    }

    @Test("A rebuild clears what the index held and indexes exactly what the stores hold")
    func rebuild() async throws {
        let sink = RecordingSearchIndexSink()
        let client = Self.makeClient(sink)
        let ride = UUID()
        try await client.createRide(ride, Self.start, nil)
        try await client.finalizeRide(ride, Self.start.addingTimeInterval(3_600), Self.summary(ride), nil, .none)
        try await client.renameRide(ride, "Kept")
        let inProgress = UUID()
        try await client.createRide(inProgress, Self.start.addingTimeInterval(7_200), nil)
        let route = try await client.importRoute(RoutePersistenceTests.climbingRoute())
        await client.waitForSearchIndex()
        // Left by a kill between a delete and its index write, say.
        let stale = UUID()
        await sink.seed(ride: stale, title: "Deleted long ago")
        await sink.seed(route: stale, name: "Gone")

        await client.rebuildSearchIndex()
        await client.waitForSearchIndex()

        #expect(await sink.rides == [ride: "Kept"])
        #expect(await sink.routes == [route.id: "Sauratown Ridge"])
        #expect(await sink.deleteAllCount == 1)
    }

    @Test("A ride is indexed again with its map image once that is rendered, and by a rebuild (#819)")
    func mapImage() async throws {
        let sink = RecordingSearchIndexSink()
        let client = Self.makeClient(sink)
        let id = UUID()
        try await client.createRide(id, Self.start, nil)
        try await client.finalizeRide(id, Self.start.addingTimeInterval(3_600), Self.summary(id), nil, .none)
        await client.waitForSearchIndex()
        #expect(await sink.mapImages.isEmpty)

        let light = Data([1])
        try await client.saveRideMapThumbnail(id, light, Data([2]))
        await client.waitForSearchIndex()
        #expect(await sink.mapImages == [id: light])

        await client.rebuildSearchIndex()
        await client.waitForSearchIndex()
        #expect(await sink.deleteAllCount == 1)
        #expect(await sink.mapImages == [id: light])
    }

    @Test("A rebuild of more rides than a batch holds indexes them all, even with no image readable (#819)")
    func rebuildInBatches() async {
        struct ReadFailed: Error {}
        let sink = RecordingSearchIndexSink()
        let rides = (0..<101).map {
            RideListSummary(id: UUID(), title: "Ride \($0)", startedAt: Self.start, distanceMeters: 0, durationSeconds: 0)
        }
        let index = EntitySearchIndex(
            readers: EntitySearchIndex.Readers(
                ride: { _ in nil },
                rides: { rides },
                route: { _ in nil },
                routes: { [] },
                rideMapImage: { _ in throw ReadFailed() }
            ),
            sink: sink
        )

        await index.rebuild()
        await index.drain()

        #expect(await Set(sink.rides.keys) == Set(rides.map(\.id)))
        #expect(await sink.mapImages.isEmpty)
    }

    @Test("A rebuild whose read fails leaves the index as it was, not empty")
    func rebuildReadFailureKeepsIndex() async throws {
        struct ReadFailed: Error {}
        let sink = RecordingSearchIndexSink()
        let ride = UUID()
        let route = UUID()
        await sink.seed(ride: ride, title: "Kept")
        await sink.seed(route: route, name: "Kept Route")
        let index = EntitySearchIndex(
            readers: EntitySearchIndex.Readers(
                ride: { _ in nil },
                rides: { [] },
                route: { _ in nil },
                routes: { throw ReadFailed() }
            ),
            sink: sink
        )

        await index.rebuild()
        await index.drain()

        #expect(await sink.rides == [ride: "Kept"])
        #expect(await sink.routes == [route: "Kept Route"])
        #expect(await sink.deleteAllCount == 0)
    }

    @Test("Operations run one at a time, in order: a delete asked for second lands second")
    func serialized() async throws {
        let sink = RecordingSearchIndexSink()
        let held = Self.heldRide(sink)

        await held.index.rideChanged(held.id)
        for await _ in held.entered { break }
        await held.index.rideDeleted(held.id)
        // Unserialized, the delete would land here, before the held read's index write.
        await allowStrayCallsToLand()
        held.release()
        await held.index.drain()

        #expect(await sink.rides.isEmpty)
    }

    @Test("A call returns once its operation is queued, while the one ahead of it is still running")
    func callsDoNotWait() async throws {
        let sink = RecordingSearchIndexSink()
        let held = Self.heldRide(sink)
        await held.index.rideChanged(held.id)
        for await _ in held.entered { break }

        // A store write's hook, behind an operation that hasn't finished: a launch rebuild, say.
        let returned = LockIsolated(false)
        let call = Task {
            await held.index.routeDeleted(UUID())
            returned.setValue(true)
        }
        await allowStrayCallsToLand()
        #expect(returned.value)

        held.release()
        await call.value
        await held.index.drain()
        #expect(await sink.rides == [held.id: "Held"])
    }

    // MARK: Launch refresh: rebuild only when stale

    /// The stamp an index written now, in metric, carries.
    private static var metricStamp: SearchIndexStamp { .current(unitSystem: .metric, rebuiltAt: start) }

    private static func emptyIndex(
        _ sink: RecordingSearchIndexSink,
        stamps: SearchIndexStampStore,
        rideRead: @escaping @Sendable (UUID) async throws -> RideListSummary? = { _ in nil },
        now: @escaping @Sendable () -> Date = { start }
    ) -> EntitySearchIndex {
        EntitySearchIndex(
            readers: EntitySearchIndex.Readers(ride: rideRead, rides: { [] }, route: { _ in nil }, routes: { [] }),
            sink: sink,
            stamps: stamps,
            now: now
        )
    }

    @Test("A refresh leaves an index stamped with this build, units and locale alone")
    func refreshSkipsCurrentIndex() async throws {
        await withDependencies { $0.defaultFileStorage = .inMemory } operation: {
            @Shared(.appPreferences) var preferences
            $preferences.withLock { $0.preferredUnit = .metric }
            let sink = RecordingSearchIndexSink()
            let index = Self.emptyIndex(sink, stamps: .inMemory(Self.metricStamp))

            await index.refresh()
            await index.drain()

            #expect(await sink.deleteAllCount == 0)
        }
    }

    @Test("A refresh rebuilds an unstamped index, or one in other units, and stamps it")
    func refreshRebuildsStaleIndex() async throws {
        await withDependencies { $0.defaultFileStorage = .inMemory } operation: {
            @Shared(.appPreferences) var preferences
            $preferences.withLock { $0.preferredUnit = .metric }
            for stale in [nil, SearchIndexStamp.current(unitSystem: .imperial, rebuiltAt: Self.start)] {
                let sink = RecordingSearchIndexSink()
                let stamps = SearchIndexStampStore.inMemory(stale)
                let index = Self.emptyIndex(sink, stamps: stamps)

                await index.refresh()
                await index.drain()

                #expect(await sink.deleteAllCount == 1)
                #expect(stamps.load() == Self.metricStamp)
            }
        }
    }

    @Test(
        "A refresh rebuilds a matching index a week after its last rebuild, or one of unknown age (#819)",
        arguments: [
            (age: EntitySearchIndex.maxRebuildAge - 1, rebuilds: false),
            (age: EntitySearchIndex.maxRebuildAge, rebuilds: true),
            // The clock was set back since.
            (age: -60, rebuilds: true),
            // Stamped by a build that didn't record the date.
            (age: nil, rebuilds: true),
        ] as [(age: TimeInterval?, rebuilds: Bool)]
    )
    func refreshRebuildsOldIndex(age: TimeInterval?, rebuilds: Bool) async throws {
        await withDependencies { $0.defaultFileStorage = .inMemory } operation: {
            @Shared(.appPreferences) var preferences
            $preferences.withLock { $0.preferredUnit = .metric }
            let sink = RecordingSearchIndexSink()
            let rebuiltAt = age.map { Self.start.addingTimeInterval(-$0) }
            let stamps = SearchIndexStampStore.inMemory(.current(unitSystem: .metric, rebuiltAt: rebuiltAt))
            let index = Self.emptyIndex(sink, stamps: stamps)

            await index.refresh()
            await index.drain()

            #expect(await sink.deleteAllCount == (rebuilds ? 1 : 0))
            #expect(stamps.load()?.rebuiltAt == (rebuilds ? Self.start : rebuiltAt))
        }
    }

    @Test("A single ride's write keeps the last rebuild's date, so riding daily doesn't put the next one off (#819)")
    func writeKeepsRebuildDate() async throws {
        await withDependencies { $0.defaultFileStorage = .inMemory } operation: {
            @Shared(.appPreferences) var preferences
            $preferences.withLock { $0.preferredUnit = .metric }
            let sink = RecordingSearchIndexSink()
            let stamps = SearchIndexStampStore.inMemory(Self.metricStamp)
            let sixDaysOn = Self.start.addingTimeInterval(6 * 24 * 60 * 60)
            let index = Self.emptyIndex(sink, stamps: stamps, now: { sixDaysOn })

            await index.rideChanged(UUID())
            await index.drain()

            #expect(stamps.load() == Self.metricStamp)
        }
    }

    @Test("A queued write clears the stamp before it runs, so a kill mid-write rebuilds next launch")
    func writeClearsStampUntilIdle() async throws {
        await withDependencies { $0.defaultFileStorage = .inMemory } operation: {
            @Shared(.appPreferences) var preferences
            $preferences.withLock { $0.preferredUnit = .metric }
            let sink = RecordingSearchIndexSink()
            let stamps = SearchIndexStampStore.inMemory(Self.metricStamp)
            let held = Self.heldRide(sink, stamps: stamps)

            await held.index.rideChanged(held.id)
            for await _ in held.entered { break }
            // Killed here, the next launch finds no stamp.
            #expect(stamps.load() == nil)

            held.release()
            await held.index.drain()
            #expect(stamps.load() == Self.metricStamp)
        }
    }

    @Test("A failed write leaves the index unstamped until a rebuild succeeds")
    func failedWriteLeavesIndexUnstamped() async throws {
        struct ReadFailed: Error {}
        await withDependencies { $0.defaultFileStorage = .inMemory } operation: {
            @Shared(.appPreferences) var preferences
            $preferences.withLock { $0.preferredUnit = .metric }
            let sink = RecordingSearchIndexSink()
            let stamps = SearchIndexStampStore.inMemory(Self.metricStamp)
            let index = Self.emptyIndex(sink, stamps: stamps, rideRead: { _ in throw ReadFailed() })

            await index.rideChanged(UUID())
            await index.rideDeleted(UUID())
            await index.drain()
            #expect(stamps.load() == nil)

            await index.refresh()
            await index.drain()
            #expect(await sink.deleteAllCount == 1)
            #expect(stamps.load() == Self.metricStamp)
        }
    }

    /// An index whose ride read holds until `release()`, reporting through `entered` once it has
    /// started.
    private static func heldRide(
        _ sink: RecordingSearchIndexSink,
        stamps: SearchIndexStampStore = .inMemory()
    ) -> (index: EntitySearchIndex, id: UUID, entered: AsyncStream<Void>, release: @Sendable () -> Void) {
        let id = UUID()
        let (entered, enteredContinuation) = AsyncStream<Void>.makeStream()
        let (release, releaseContinuation) = AsyncStream<Void>.makeStream()
        let ride = RideListSummary(id: id, title: "Held", startedAt: start, distanceMeters: 0, durationSeconds: 0)
        let index = EntitySearchIndex(
            readers: EntitySearchIndex.Readers(
                ride: { _ in
                    enteredContinuation.yield()
                    for await _ in release { break }
                    return ride
                },
                rides: { [] },
                route: { _ in nil },
                routes: { [] }
            ),
            sink: sink,
            stamps: stamps,
            now: { start }
        )
        return (index, id, entered, { releaseContinuation.yield() })
    }
}

/// Spotlight as a dictionary: what a search would find, by id.
actor RecordingSearchIndexSink: SearchIndexSink {
    private(set) var rides: [UUID: String] = [:]
    private(set) var routes: [UUID: String] = [:]
    /// Of the indexed rides that have one (#818).
    private(set) var elevationGains: [UUID: Measurement<UnitLength>] = [:]
    /// Of the indexed rides that have one (#819).
    private(set) var mapImages: [UUID: Data] = [:]
    private(set) var deleteAllCount = 0

    func index(rides new: [RideEntity]) async throws {
        for ride in new {
            rides[ride.id] = ride.title
            elevationGains[ride.id] = ride.elevationGain
            mapImages[ride.id] = ride.indexedMapImage
        }
    }

    func index(routes new: [RouteEntity]) async throws {
        for route in new { routes[route.id] = route.name }
    }

    func deleteRides(_ ids: [UUID]) async throws {
        for id in ids { rides[id] = nil }
    }

    func deleteRoutes(_ ids: [UUID]) async throws {
        for id in ids { routes[id] = nil }
    }

    func deleteAll() async throws {
        deleteAllCount += 1
        rides = [:]
        mapImages = [:]
        routes = [:]
    }

    func seed(ride id: UUID, title: String) { rides[id] = title }
    func seed(route id: UUID, name: String) { routes[id] = name }
}
