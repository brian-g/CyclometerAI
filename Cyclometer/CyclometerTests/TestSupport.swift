import ComposableArchitecture
import Foundation
import SwiftData
import Testing
@testable import Cyclometer

/// Waits until `condition` holds, and records an issue if it never does.
///
/// The BLE clients publish a state change *before* making the transport call that
/// follows it. `BLECSCClient.swift`'s `.connected` handler sets
/// `connectionState = .connected` — which wakes any test awaiting the state stream —
/// and only on the next line calls `discoverServices`. `VariaRadarClient` and
/// `BLEHRClient` have the same shape.
///
/// So awaiting the state stream is a sync point for the **state**, not for the call
/// the handler makes next. Asserting on the harness's call log immediately after one
/// is a race, and it is the kind that hides: on an idle machine the handler always
/// wins, so the suite is green locally and green in six consecutive runs, then fails
/// on a contended CI runner. `Harness.devices(matching:)` already solves this for the
/// device list, whose stream *is* a sync point for itself; this covers everything the
/// harness records out of band — call logs, counters, discovered-service lists.
///
/// The timeout is deliberately far longer than the wait ever legitimately needs (the
/// whole suite is ~8 seconds of work). It is not a performance assertion, and it is
/// not the `.timeLimit` trait that was tried and reverted twice — those capped a
/// whole test and so tripped on contention alone. This bounds one specific wait, so
/// exceeding it means the call is not coming, and the alternative to a bound is
/// hanging until the 30-minute job timeout with nothing to show for it.
func expectEventually(
    _ comment: @autoclosure () -> Comment? = nil,
    within timeout: Duration = .seconds(10),
    sourceLocation: SourceLocation = #_sourceLocation,
    _ condition: @Sendable () -> Bool
) async {
    if condition() { return }

    // Cooperative yields first. When the client's handler is merely queued behind
    // this task — the overwhelmingly common case — it runs on the very next yield
    // and the wait costs nothing measurable.
    for _ in 0..<100 {
        await Task.yield()
        if condition() { return }
    }

    // Still not there, so the handler is genuinely delayed rather than just behind
    // us. Back off to sleeping: continuing to spin would compete for the very core
    // the handler needs, which is precisely the contention that got us here.
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: timeout)
    while clock.now < deadline {
        try? await Task.sleep(for: .milliseconds(5))
        if condition() { return }
    }

    #expect(condition(), comment() ?? "Condition never held within \(timeout).", sourceLocation: sourceLocation)
}

/// How long a `TestStore` drain may take before it counts as a hang.
///
/// `TestStore.finish(timeout:)` counts **real** nanoseconds, not `TestClock` time, so
/// any value here is coupled to how loaded the machine is. That is the same coupling
/// that got per-test `.timeLimit` traits reverted twice — see the note in
/// `.github/workflows/tests.yml` — and it applies just as much to a drain deadline.
///
/// The two suites that use this (`RideRecordingTests`, `RideEndFailureTests`) are also
/// exactly the two that failed on CI on 2026-09-07 while passing on every local run.
/// They had 5 seconds against a suite that executes in ~8, which is not a lot of room
/// on a contended runner.
///
/// Generous on purpose. A longer deadline cannot mask a failure — it only delays
/// reporting a genuine hang, and this is still a small fraction of the 30-minute job
/// timeout that exists to catch exactly that.
let effectDrainTimeout: Duration = .seconds(30)

/// Fetch a `Ride` row without asserting on its absence.
///
/// `expectEventually` predicates run while the ride-end pipeline is still in flight, so
/// "no row yet" is the expected intermediate state there, not a failure. The suites'
/// own `fetchRide` helpers use `#require` and would record an issue on every poll.
func fetchRideIfPresent(_ id: UUID, from swiftDataStack: SwiftDataStack) -> Ride? {
    let context = ModelContext(swiftDataStack.container)
    var descriptor = FetchDescriptor<Ride>(predicate: #Predicate { $0.id == id })
    descriptor.fetchLimit = 1
    return try? context.fetch(descriptor).first
}

// MARK: - SwiftData store helpers

/// Runs `body` against a unique on-disk store URL, then removes the store and everything
/// SwiftData put beside it.
///
/// On disk rather than `isStoredInMemoryOnly` by necessity: an in-memory store has nothing
/// to migrate *from*, and it never spills an `.externalStorage` attribute to its own file,
/// so neither migration nor blob fidelity is observable there.
///
/// The cleanup covers the `_SUPPORT` directory as well as the SQLite sidecars. That
/// directory is where `.externalStorage` payloads actually land, so a suite that writes a
/// large polyline to force externalization leaks real bytes per run without it — dozens of
/// orphaned `_SUPPORT` directories had already accumulated in the simulator container from
/// the earlier version of this helper, which only deleted the three SQLite files.
///
/// Either overload records an issue if `body` leaves the store open: deleting a database SQLite
/// still has open is what `vnode unlinked while in use` reports (#242).
func withTemporaryStoreURL(
    prefix: String,
    sourceLocation: SourceLocation = #_sourceLocation,
    _ body: (URL) throws -> Void
) throws {
    let url = temporaryStoreURL(prefix: prefix)
    defer { removeStore(at: url) }
    try body(url)
    // Blocking waits, because this overload's callers are synchronous. The wait is for a
    // container the closure has already dropped, so nothing it holds needs this thread.
    var open = openStoreFiles(at: url)
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: .seconds(10))
    while !open.isEmpty, clock.now < deadline {
        sweepReleasedDependencies()
        usleep(5_000)
        open = openStoreFiles(at: url)
    }
    #expect(open.isEmpty, "the store is still open at cleanup: \(open)", sourceLocation: sourceLocation)
}

/// `withTemporaryStoreURL`'s async twin, for suites whose work goes through an actor.
func withTemporaryStoreURL(
    prefix: String,
    sourceLocation: SourceLocation = #_sourceLocation,
    _ body: (URL) async throws -> Void
) async throws {
    let url = temporaryStoreURL(prefix: prefix)
    defer { removeStore(at: url) }
    try await body(url)
    await expectStoreClosed(at: url, sourceLocation: sourceLocation)
}

/// Waits until nothing in the process has the store at `url` open, and records an issue if
/// something still does.
///
/// A container handed to a `TestStore` outlives the store. swift-dependencies keeps the
/// `DependencyValues` of every object a `withDependencies` operation returns in a global table
/// (`DependencyObjects` in its `WithDependencies.swift`), weak on the object but strong on the
/// values, and `TestStore.init` returns its `TestReducer` from one. An entry whose object is gone
/// is only swept by a `Task` that the *next* such call starts. So the last test store's
/// `persistenceClient`, and the container its actors hold, stay open until something else makes
/// that call — which is what `sweepReleasedDependencies` is (#242).
///
/// Call it before opening a new container on a store a test store has used: two containers
/// open on one file at once is the lock-contention flake 31edca0 removed.
func expectStoreClosed(at url: URL, sourceLocation: SourceLocation = #_sourceLocation) async {
    var open = openStoreFiles(at: url)
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: .seconds(10))
    while !open.isEmpty, clock.now < deadline {
        sweepReleasedDependencies()
        try? await Task.sleep(for: .milliseconds(5))
        open = openStoreFiles(at: url)
    }
    #expect(open.isEmpty, "the store is still open: \(open)", sourceLocation: sourceLocation)
}

/// Starts swift-dependencies' sweep of the values it holds for objects that are now gone, by
/// making the one call that schedules it.
private func sweepReleasedDependencies() {
    final class Sweep {}
    _ = withDependencies { _ in } operation: { Sweep() }
}

/// The names of the store's files this process has a descriptor open on.
///
/// Both shapes SwiftData puts on disk: the SQLite files at `<name>.store*`, and the
/// external-storage payloads under the sibling `.<name>*_SUPPORT` directory that `removeStore`
/// deletes — a blob file held open would be unlinked just as a `.store-wal` would.
private func openStoreFiles(at url: URL) -> [String] {
    let directory = url.deletingLastPathComponent().resolvingSymlinksInPath().path
    let name = url.deletingPathExtension().lastPathComponent
    let prefixes = ["\(directory)/\(name)", "\(directory)/.\(name)"]
    var path = [CChar](repeating: 0, count: Int(MAXPATHLEN))
    return (0..<getdtablesize()).compactMap { descriptor in
        guard fcntl(descriptor, F_GETPATH, &path) != -1 else { return nil }
        let open = URL(fileURLWithFileSystemRepresentation: path, isDirectory: false, relativeTo: nil)
            .resolvingSymlinksInPath().path
        guard prefixes.contains(where: open.hasPrefix) else { return nil }
        return (open as NSString).lastPathComponent
    }
}

private func temporaryStoreURL(prefix: String) -> URL {
    FileManager.default.temporaryDirectory
        .appendingPathComponent("\(prefix)-\(UUID().uuidString)")
        .appendingPathExtension("store")
}

private func removeStore(at url: URL) {
    let directory = url.deletingLastPathComponent()
    let name = url.deletingPathExtension().lastPathComponent
    for path in [url.path, url.path + "-wal", url.path + "-shm", url.path + "-journal"] {
        try? FileManager.default.removeItem(atPath: path)
    }
    // SwiftData writes external-storage payloads into a sibling dot-directory.
    try? FileManager.default.removeItem(at: directory.appendingPathComponent(".\(name)_SUPPORT"))
    try? FileManager.default.removeItem(at: directory.appendingPathComponent(".\(name).store_SUPPORT"))
}

/// Opens `url` with exactly the schema production loads, so a test can never drift from it.
func openStore(at url: URL) throws -> ModelContainer {
    try ModelContainer(
        for: SwiftDataStack.schema,
        configurations: [ModelConfiguration(schema: SwiftDataStack.schema, url: url)]
    )
}

/// A write that fails, for tests that make a persistence endpoint throw.
struct WriteFailed: Error {}

/// `unsavedTrack` as a store with these dependencies sees it (#345): its own in-memory storage,
/// not the test's.
func unsavedTrack(in dependencies: DependencyValues) -> Shared<[UUID: ClosedRange<Date>]> {
    withDependencies {
        $0.defaultInMemoryStorage = dependencies.defaultInMemoryStorage
    } operation: {
        Shared(.unsavedTrack)
    }
}

extension TestStore where State == ActiveRideFeature.State, Action == ActiveRideFeature.Action {
    /// Starts a fresh ride the way S05.1 does: its `Ride` row first, then `.task` (#344).
    /// For suites on the real persistence stack, whose writes need that row to exist.
    func startFreshRide() async {
        do {
            try await dependencies.persistenceClient.createRide(state.rideId, dependencies.date.now, state.route)
        } catch {
            Issue.record(error, "createRide failed")
        }
        await send(.task)
    }
}

extension Array where Element == Double {
    /// These values a second apart as one unbroken watermark run — the evenly spaced history the
    /// widget snapshots draw.
    var asWatermark: [WatermarkPoint] {
        enumerated().map { WatermarkPoint(time: Date(timeIntervalSinceReferenceDate: Double($0.offset)), value: $0.element, run: 0) }
    }
}

/// Gives a call that must *not* happen yet a window to happen in, before asserting that it hasn't.
///
/// The work under test runs on other threads, so cooperative yields on the test's own task don't
/// give it a turn. Only a real-time wait does. The window only decides how reliably the
/// regression is caught; the passing path never depends on its length, so contention can make it
/// miss, never fail.
func allowStrayCallsToLand() async {
    try? await Task.sleep(for: .milliseconds(100))
}

// MARK: - Transport call gate

/// Holds one transport call between a client's decision and the transport receiving it: the
/// window a BLE client has after deciding under its lock and before the call lands. The CSC
/// suite holds a `connect` there (a ladder rung or `setRoles` racing a slot change); the scan
/// ordering tests hold a `stopScanning` (#586). Unarmed it passes every call straight through.
///
/// `@unchecked Sendable`: `lock` guards `armed`, `opened` and `held`; the rest are Sendable `let`s.
final class CallGate: @unchecked Sendable {
    private let lock = NSLock()
    private var armed = false
    private var opened = false
    private var held: CheckedContinuation<Void, Never>?
    /// Yields once when a call reaches the armed gate.
    let reached: AsyncStream<Void>
    private let reachedContinuation: AsyncStream<Void>.Continuation

    init() { (reached, reachedContinuation) = AsyncStream<Void>.makeStream() }

    func arm() { lock.withLock { armed = true; opened = false } }

    func pass() async {
        // Catch one call and disarm: there is one `held` slot, so a second call caught while
        // armed would overwrite it and leak the first one's continuation, hanging its caller.
        let caught = lock.withLock { () -> Bool in
            defer { armed = false }
            return armed
        }
        guard caught else { return }
        reachedContinuation.yield()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let resumeNow = lock.withLock { () -> Bool in
                if opened { return true }
                held = continuation
                return false
            }
            if resumeNow { continuation.resume() }
        }
    }

    func open() {
        let continuation = lock.withLock { () -> CheckedContinuation<Void, Never>? in
            armed = false
            opened = true
            defer { held = nil }
            return held
        }
        continuation?.resume()
    }
}
