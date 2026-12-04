import AppIntents
import ComposableArchitecture
import CoreSpotlight
import Foundation
import os

private let logger = Logger.cyclometer(.persistence)

/// Keeps Spotlight's index of rides and routes equal to what the stores hold (PRD §8.11, #529).
///
/// `PersistenceClient`'s live layer drives it after each write, so every writer is covered,
/// including ones added later. It is told *which* row changed, never what the row now holds:
/// each operation reads the store itself, inside one serial chain, and writes what it read. Two
/// renames in quick succession, or a rename racing the launch rebuild, therefore always end on the
/// store's current title, whatever order their writes landed in.
///
/// Each call queues its operation and returns: a store write never waits for Spotlight, nor for the
/// launch rebuild queued ahead of it. The queue order is set as the call enters the actor, and
/// `drain()` waits for everything queued so far.
///
/// An index failure is logged and dropped: the store write it follows has already succeeded, and
/// the next launch's rebuild repairs the index.
actor EntitySearchIndex {
    /// The store reads the index runs. `ride` is nil for an unknown id and for a ride still in
    /// progress, which is never indexed.
    struct Readers: Sendable {
        var ride: @Sendable (UUID) async throws -> RideListSummary?
        var rides: @Sendable () async throws -> [RideListSummary]
        var route: @Sendable (UUID) async throws -> RouteSummary?
        var routes: @Sendable () async throws -> [RouteSummary]
    }

    private let readers: Readers
    private let sink: any SearchIndexSink
    /// The last operation queued. Each new one waits for it, so operations run one at a time in
    /// the order they were asked for, as Core Spotlight requires of an index.
    private var tail: Task<Void, Never>?

    init(readers: Readers, sink: any SearchIndexSink) {
        self.readers = readers
        self.sink = sink
    }

    func rideChanged(_ id: UUID) {
        enqueue("rideChanged") { readers, sink in
            if let ride = try await readers.ride(id) {
                try await sink.index(rides: [RideEntity(ride, unitSystem: Self.unitSystem())])
            } else {
                // Unfinished, or gone since the write: either way it must not be in Spotlight.
                try await sink.deleteRides([id])
            }
        }
    }

    func rideDeleted(_ id: UUID) {
        enqueue("rideDeleted") { _, sink in try await sink.deleteRides([id]) }
    }

    func routeChanged(_ id: UUID) {
        enqueue("routeChanged") { readers, sink in
            if let route = try await readers.route(id) {
                try await sink.index(routes: [RouteEntity(route, unitSystem: Self.unitSystem())])
            } else {
                try await sink.deleteRoutes([id])
            }
        }
    }

    func routeDeleted(_ id: UUID) {
        enqueue("routeDeleted") { _, sink in try await sink.deleteRoutes([id]) }
    }

    /// Clears both entity types and indexes everything the stores hold: at launch, after a store
    /// reset (#206), and when the system asks for a reindex.
    ///
    /// Both lists are read before anything is cleared: a read that throws leaves the index as it
    /// was, rather than empty until the next rebuild.
    func rebuild() {
        enqueue("rebuild") { readers, sink in
            let unitSystem = Self.unitSystem()
            let rides = try await readers.rides().map { RideEntity($0, unitSystem: unitSystem) }
            let routes = try await readers.routes().map { RouteEntity($0, unitSystem: unitSystem) }
            try await sink.deleteAll()
            try await sink.index(rides: rides)
            try await sink.index(routes: routes)
        }
    }

    /// Returns once every operation queued before it has run.
    func drain() async {
        await tail?.value
    }

    private func enqueue(
        _ name: String,
        _ operation: @escaping @Sendable (Readers, any SearchIndexSink) async throws -> Void
    ) {
        let previous = tail
        let task = Task { [readers, sink] in
            await previous?.value
            do {
                try await operation(readers, sink)
            } catch {
                logger.error("search index \(name, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        tail = task
    }

    /// The rider's units at indexing time, which the entities' subtitles are written in.
    private static func unitSystem() -> UnitSystem {
        @SharedReader(.appPreferences) var preferences
        return preferences.preferredUnit
    }
}

/// Where `EntitySearchIndex` writes. Core Spotlight in the app; a recording sink in tests, and
/// nothing at all for the persistence tests that don't look at the index.
protocol SearchIndexSink: Sendable {
    func index(rides: [RideEntity]) async throws
    func index(routes: [RouteEntity]) async throws
    func deleteRides(_ ids: [UUID]) async throws
    func deleteRoutes(_ ids: [UUID]) async throws
    /// Every ride and route, before a rebuild.
    func deleteAll() async throws
}

/// The app's own named index. Apple keeps the default index for prototyping: a named one takes
/// the app's data protection and supports batches.
actor SpotlightSearchIndexSink: SearchIndexSink {
    private let index = CSSearchableIndex(name: "xyz.acmeapps.ride.entities")

    func index(rides: [RideEntity]) async throws {
        guard !rides.isEmpty else { return }
        try await index.indexAppEntities(rides)
    }

    func index(routes: [RouteEntity]) async throws {
        guard !routes.isEmpty else { return }
        try await index.indexAppEntities(routes)
    }

    func deleteRides(_ ids: [UUID]) async throws {
        try await index.deleteAppEntities(identifiedBy: ids, ofType: RideEntity.self)
    }

    func deleteRoutes(_ ids: [UUID]) async throws {
        try await index.deleteAppEntities(identifiedBy: ids, ofType: RouteEntity.self)
    }

    func deleteAll() async throws {
        try await index.deleteAppEntities(ofType: RideEntity.self)
        try await index.deleteAppEntities(ofType: RouteEntity.self)
    }
}

/// For the persistence tests that don't look at the index: they must never write the real one.
struct NoSearchIndexSink: SearchIndexSink {
    func index(rides: [RideEntity]) async throws {}
    func index(routes: [RouteEntity]) async throws {}
    func deleteRides(_ ids: [UUID]) async throws {}
    func deleteRoutes(_ ids: [UUID]) async throws {}
    func deleteAll() async throws {}
}
