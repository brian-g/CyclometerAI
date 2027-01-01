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
/// An index failure is logged and dropped: the store write it follows has already succeeded. It
/// leaves the index unstamped, so the next launch's `refresh()` rebuilds it.
///
/// The stamp is what lets a launch skip the rebuild. It records the build, units and locale the
/// index was written in, and is cleared the moment an operation is queued, before it runs, and
/// written again only once the queue is idle with nothing failed. A kill mid-write, a failed write,
/// an update or a units change therefore all leave a stamp that doesn't match.
///
/// A matching stamp is trusted for a week after the last full rebuild (#819). It can't tell that
/// the index itself was lost, as after a restore, or was built from history's stand-in (#206).
actor EntitySearchIndex {
    /// The store reads the index runs. `ride` is nil for an unknown id and for a ride still in
    /// progress, which is never indexed.
    struct Readers: Sendable {
        var ride: @Sendable (UUID) async throws -> RideListSummary?
        var rides: @Sendable () async throws -> [RideListSummary]
        var route: @Sendable (UUID) async throws -> RouteSummary?
        var routes: @Sendable () async throws -> [RouteSummary]
        /// A ride's map image, light appearance (#819). Nil for a ride without one.
        var rideMapImage: @Sendable (UUID) async throws -> Data? = { _ in nil }

        /// A failed image read (logged by the store) costs the image, never the ride's entry.
        func entity(_ ride: RideListSummary, unitSystem: UnitSystem) async -> RideEntity {
            let image = try? await rideMapImage(ride.id)
            return RideEntity(ride, unitSystem: unitSystem, indexedMapImage: image)
        }
    }

    /// Rides a rebuild indexes at a time, so it never holds a whole history's images at once.
    private static let rebuildBatchSize = 50

    /// How long after a full rebuild a launch still trusts a matching stamp.
    static let maxRebuildAge: TimeInterval = 7 * 24 * 60 * 60

    private let readers: Readers
    private let sink: any SearchIndexSink
    private let stamps: SearchIndexStampStore
    private let now: @Sendable () -> Date
    /// When the index was last rebuilt in full. Kept here because a single ride's write clears the
    /// stamp and must put the same date back. Nil when unknown, which the next `refresh()` rebuilds.
    private var rebuiltAt: Date?
    /// The last operation queued. Each new one waits for it, so operations run one at a time in
    /// the order they were asked for, as Core Spotlight requires of an index.
    private var tail: Task<Void, Never>?
    /// Operations queued and not yet finished.
    private var pending = 0
    /// An operation failed since the last rebuild that succeeded: the index can't be stamped.
    private var failedSinceRebuild = false

    init(
        readers: Readers,
        sink: any SearchIndexSink,
        stamps: SearchIndexStampStore = .inMemory(),
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.readers = readers
        self.sink = sink
        self.stamps = stamps
        self.now = now
        rebuiltAt = stamps.load()?.rebuiltAt
    }

    func rideChanged(_ id: UUID) {
        enqueue("rideChanged") { readers, sink in
            if let ride = try await readers.ride(id) {
                try await sink.index(rides: [readers.entity(ride, unitSystem: Self.unitSystem())])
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

    /// Rebuilds only when the index's stamp doesn't match the build, units and locale it would be
    /// written in now, or its last rebuild is over a week old: at launch, and when the rider
    /// changes units.
    func refresh() {
        guard let rebuiltAt,
              stamps.load() == .current(unitSystem: Self.unitSystem(), rebuiltAt: rebuiltAt),
              // A date in the future means the clock was set back: its age is unknown.
              (0..<Self.maxRebuildAge).contains(now().timeIntervalSince(rebuiltAt))
        else { return rebuild() }
    }

    /// Clears both entity types and indexes everything the stores hold: after a store reset
    /// (#206), when the system asks for a reindex, and from `refresh()`.
    ///
    /// Both lists are read before anything is cleared: a read that throws leaves the index as it
    /// was, rather than empty until the next rebuild.
    func rebuild() {
        enqueue("rebuild") { readers, sink in
            let unitSystem = Self.unitSystem()
            let rides = try await readers.rides()
            let routes = try await readers.routes().map { RouteEntity($0, unitSystem: unitSystem) }
            try await sink.deleteAll()
            for start in stride(from: 0, to: rides.count, by: Self.rebuildBatchSize) {
                var batch: [RideEntity] = []
                for ride in rides[start..<min(start + Self.rebuildBatchSize, rides.count)] {
                    batch.append(await readers.entity(ride, unitSystem: unitSystem))
                }
                try await sink.index(rides: batch)
            }
            try await sink.index(routes: routes)
            await self.rebuildSucceeded()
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
        // Cleared here, not when the operation runs: the store write this follows has already
        // landed, and a kill before the index catches up must leave the stamp gone.
        if pending == 0 { stamps.save(nil) }
        pending += 1
        let previous = tail
        let task = Task { [readers, sink] in
            await previous?.value
            do {
                try await operation(readers, sink)
            } catch {
                logger.error("search index \(name, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
                self.operationFailed()
            }
            self.operationFinished()
        }
        tail = task
    }

    private func rebuildSucceeded() {
        failedSinceRebuild = false
        rebuiltAt = now()
    }

    private func operationFailed() {
        failedSinceRebuild = true
    }

    /// Stamps the index once the queue is idle and everything since the last rebuild landed.
    private func operationFinished() {
        pending -= 1
        guard pending == 0, !failedSinceRebuild else { return }
        stamps.save(.current(unitSystem: Self.unitSystem(), rebuiltAt: rebuiltAt))
    }

    /// The rider's units at indexing time, which the entities' subtitles are written in.
    private static func unitSystem() -> UnitSystem {
        @SharedReader(.appPreferences) var preferences
        return preferences.preferredUnit
    }
}

/// What an index was last written in, and when it was last rebuilt in full. An entity's subtitle
/// carries the rider's units and the locale's date format, and a new build can change how either is
/// written.
struct SearchIndexStamp: Codable, Equatable, Sendable {
    var build: String
    var unitSystem: UnitSystem
    var locale: String
    /// Nil in a stamp saved before this was recorded.
    var rebuiltAt: Date?

    static func current(unitSystem: UnitSystem, rebuiltAt: Date?) -> Self {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? ""
        let build = info?["CFBundleVersion"] as? String ?? ""
        return SearchIndexStamp(
            build: "\(version) (\(build))",
            unitSystem: unitSystem,
            locale: Locale.current.identifier,
            rebuiltAt: rebuiltAt
        )
    }
}

/// Where `EntitySearchIndex` keeps its stamp. Synchronous, so it is cleared before a queued
/// operation can be killed.
struct SearchIndexStampStore: Sendable {
    var load: @Sendable () -> SearchIndexStamp?
    var save: @Sendable (SearchIndexStamp?) -> Void

    /// The app's: it lasts across launches and kills.
    static let userDefaults = SearchIndexStampStore(
        load: {
            UserDefaults.standard.data(forKey: key)
                .flatMap { try? JSONDecoder().decode(SearchIndexStamp.self, from: $0) }
        },
        save: { stamp in
            if let stamp, let data = try? JSONEncoder().encode(stamp) {
                UserDefaults.standard.set(data, forKey: key)
            } else {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
    )

    /// The tests'. Starts unstamped unless given one.
    static func inMemory(_ initial: SearchIndexStamp? = nil) -> SearchIndexStampStore {
        let stamp = LockIsolated(initial)
        return SearchIndexStampStore(load: { stamp.value }, save: { stamp.setValue($0) })
    }

    private static let key = "xyz.acmeapps.ride.searchIndexStamp"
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
///
/// A struct holding only the name, not an actor holding a `CSSearchableIndex`: the handle isn't
/// `Sendable`, so each call makes its own (#728). Handles are cheap; the index is the name's.
/// `EntitySearchIndex` already runs the calls one at a time.
struct SpotlightSearchIndexSink: SearchIndexSink {
    private var index: CSSearchableIndex { CSSearchableIndex(name: "xyz.acmeapps.ride.entities") }

    func index(rides: [RideEntity]) async throws {
        try await write(rides)
    }

    func index(routes: [RouteEntity]) async throws {
        try await write(routes)
    }

    /// As items, not `indexAppEntities`, whose entries expire after a month with no way to say
    /// otherwise. Only a launch rebuilds, so the rides of someone who hasn't opened the app for a
    /// month would leave Spotlight while the app still held them (#819). `deleteAppEntities`
    /// finds these entries all the same.
    private func write(_ entities: [some IndexedEntity]) async throws {
        guard !entities.isEmpty else { return }
        var items: [CSSearchableItem] = []
        for entity in entities { items.append(await Self.item(for: entity)) }
        try await index.indexSearchableItems(items)
    }

    /// An entity's index entry, kept until the app deletes it.
    static func item(for entity: some IndexedEntity) async -> CSSearchableItem {
        let item = await CSSearchableItem(appEntity: entity)
        item.expirationDate = .distantFuture
        return item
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
