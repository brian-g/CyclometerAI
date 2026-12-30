import ComposableArchitecture
@preconcurrency import CoreBluetooth
import os

// Stream live: Console.app / Xcode console, filter subsystem "xyz.acmeapps.ride".
// Retrieve after an untethered ride: `log collect --device --last 1h` (notice level persists).
private let logger = Logger.cyclometer(.csc)

private let cscServiceUUID     = CBUUID(string: "1816")
private let cscMeasurementUUID = CBUUID(string: "2A5B")  // notify
private let cscFeatureUUID     = CBUUID(string: "2A5C")  // read

// Identifies this client to BLEClient's connection ref-count, so disconnecting a
// CSC peripheral never tears down a connection a different client (HR/radar) shares
// with the same physical device.
private let cscOwnerID = "csc"

// Default 700c × 23mm tyre. Parameterised so M6 can supply the user-configured or
// GPS-auto-calibrated value via setWheelCircumference.
private let defaultWheelCircumferenceMM = 2096

// MARK: - BLECSCClient

/// TCA dependency for the Bluetooth SIG standard BLE Cycling Speed and Cadence
/// (CSC) Profile (0x1816). Connects to any compliant sensor (Garmin GSC-10, Wahoo
/// RPM, etc.) and derives speed from cumulative wheel revolutions and cadence from
/// cumulative crank revolutions. Uses BLEClient as the CoreBluetooth transport.
///
/// Speed and cadence are independent *roles*, not a single combined sensor type
/// (BLE.md §5.0). One physical device may serve both roles, or a rider may pair a
/// dedicated speed sensor and use a combo device for cadence only. Each role reads
/// only its relevant fields from the shared CSC notification stream, so the client
/// supports up to one peripheral per role simultaneously.
struct BLECSCClient: Sendable {
    /// Connection lifecycle per BLE.md §6. State is tracked per role: a role's state
    /// is the state of the peripheral fulfilling it, or `.disconnected` / `.scanning`
    /// when no peripheral holds it.
    ///
    /// The enum itself moved to `Models/SensorConnectionState.swift` in #98, where
    /// `DiscoveredDevice` — shared with radar and HR — could refer to it. Kept spelled
    /// this way so every existing call site and stream reads unchanged.
    typealias ConnectionState = SensorConnectionState

    /// Decoded 0x2A5C payload. Moved to `Models/CSCCapabilities.swift` in #98 for the
    /// same reason as `ConnectionState`.
    typealias Capabilities = CSCCapabilities

    /// Scan for CSC sensors and reconnect the ones the rider has paired. Nothing is
    /// adopted speculatively: a peripheral is connected only if `setPairedSensors`
    /// has named it, so an unknown sensor advertising nearby is listed and ignored.
    var startScanning:         @Sendable () async -> Void
    var stopScanning:          @Sendable () async -> Void
    /// Set the roles a peripheral holds, replacing whatever it held before — passing
    /// `[.cadence]` to a device that held both *releases* speed. Roles currently held
    /// by another peripheral are reassigned to this one, and a peripheral left with
    /// no roles is disconnected. The same peripheral may hold both roles.
    ///
    /// An empty set is rejected: releasing a sensor entirely is `unpair`, which also
    /// tears down its connection.
    var setRoles:              @Sendable (UUID, Set<SensorRole>) async -> Void
    /// The rider's durable pairings, peripheral → roles. The client holds no
    /// persistence of its own; `AppPreferences` owns the records and pushes them here
    /// at launch and on every change, the same way wheel circumference is pushed.
    /// Only peripherals in this map are connected on discovery.
    var setPairedSensors:      @Sendable ([UUID: Set<SensorRole>]) async -> Void
    /// Disconnect every CSC peripheral. For releasing a single device from the
    /// pairing UI, use `unpair`.
    var disconnect:            @Sendable () async -> Void
    /// Every CSC peripheral seen this session, paired or not, tagged
    /// `.speedCadence`. Replays on subscribe.
    var discoveredDevices:     @Sendable () -> AsyncStream<[DiscoveredDevice]>
    /// Scan on behalf of the pairing UI. Refcounted and independent of the ambient
    /// dashboard scan, so it still scans while sensors are connected — unlike
    /// `startScanning`, which only starts from a cold state.
    var beginPairingScan:      @Sendable () async -> Void
    /// Balance a `beginPairingScan`. The hardware scan stops only when no pairing
    /// scan and no ambient scan remain.
    var endPairingScan:        @Sendable () async -> Void
    /// Take every open pairing scan off the radio while the app is in the background or the ride
    /// dashboard is up (#800), and put them back on return (#418). A pairing scan exists to feed
    /// a screen, and nobody sees one then. The refcount is untouched, so every holder's begin/end
    /// pair stays balanced whatever happens while suspended — a sheet dismissed or a ride
    /// started meanwhile needs no special case — and this client's own ambient scan
    /// (`startScanning`, which a ride makes) is never stopped by it (BLE.md §13.3).
    var setPairingScansSuspended: @Sendable (Bool) async -> Void
    /// Whether a ride is running (#585). `AppFeature`, which owns the ride, sets it before it
    /// releases the Start sheet's pairing scan and clears it when the ride finishes. With no
    /// ride, the last `endPairingScan` drops every connection and stops every reconnect ladder,
    /// keeping the pairings. `isScanning` can't tell a ride is running: `startScanning` skips
    /// when the sheet already holds every paired role, which is exactly the handoff to keep.
    var setRideActive:         @Sendable (Bool) async -> Void
    /// The rider tapped Pair. Connects the peripheral holding *no* roles, purely to
    /// read its capabilities — taking roles here would strip them off whichever
    /// sensor currently holds them, before the rider has decided anything. The
    /// capabilities surface on `discoveredDevices()`; the caller then commits the
    /// decision with `setRoles`, or abandons it with `unpair`.
    var pair:                  @Sendable (UUID) async -> Void
    /// Release one peripheral: drop its roles and disconnect it. The caller is
    /// responsible for removing the corresponding `PairedSensor` records and pushing
    /// the new set via `setPairedSensors` — otherwise it is reconnected on its next
    /// advertisement.
    var unpair:                @Sendable (UUID) async -> Void
    /// Wheel circumference in millimetres; affects subsequent speed calculations.
    var setWheelCircumference: @Sendable (Int) async -> Void
    var speed:                 @Sendable () -> AsyncStream<Double>            // m/s
    var cadence:               @Sendable () -> AsyncStream<Double>            // rpm
    /// Wheel revolutions travelled since the previous emission, for the peripheral
    /// holding the speed role. Circumference-independent by design: GPS
    /// auto-calibration divides GPS distance by revolutions (PRD §8.9), so the
    /// stored circumference cancels out of the result and a mid-window change to it
    /// cannot corrupt the answer — which `speed()`, already scaled, cannot offer.
    ///
    /// Emits on every measurement carrying genuine travel, *including* ones that
    /// produce no speed value (see `CSCCalculator.lastCountedRevolutions`). A
    /// reconnect gap shows up as revolutions that are simply never emitted, so
    /// consumers must also watch `connectionState(.speed)` and discard any window
    /// spanning a gap.
    var wheelRevolutions:      @Sendable () -> AsyncStream<Double>            // revolutions
    var connectionState:       @Sendable (SensorRole) -> AsyncStream<ConnectionState>
    /// Advertised name of the peripheral currently holding this role, or nil if
    /// unheld or the peripheral didn't advertise one. Replays on subscribe, same
    /// as `connectionState`.
    var sensorName:            @Sendable (SensorRole) -> AsyncStream<String?>
    /// Battery percentage of the peripheral currently holding this role, or nil if
    /// unheld or the sensor doesn't expose the Battery Service. Per role rather than
    /// per client because speed and cadence can be two different devices. Replays on
    /// subscribe, same as `connectionState`.
    var batteryLevel:          @Sendable (SensorRole) -> AsyncStream<Int?>

    /// Reconnection backoff ladder: 1s, 2s, 4s, 8s, 16s, then capped at 30s. The shared
    /// `BLEReconnectLadder` owns it (BLE.md §6.1); this names the timing this client runs.
    static func reconnectDelay(attempt: Int) -> Duration {
        BLEReconnectLadder.reconnectDelay(attempt: attempt)
    }
}

// MARK: - Measurement parsing

extension BLECSCClient {
    /// Decoded CSC Measurement (0x2A5B) payload. Wheel and crank fields are present
    /// independently per the flags byte, so a sensor may report one, both, or
    /// neither. See BLE.md §5.2.
    struct Measurement: Equatable, Sendable {
        var cumulativeWheelRevolutions: UInt32?
        var lastWheelEventTime: UInt16?         // 1/1024 s units
        var cumulativeCrankRevolutions: UInt16?
        var lastCrankEventTime: UInt16?         // 1/1024 s units

        /// Returns nil for malformed payloads (drop the notification).
        init?(data: Data) {
            // Index from a copied byte array — Data slices need not be zero-based.
            let bytes = [UInt8](data)
            guard let flags = bytes.first else { return nil }
            let hasWheelData = flags & 0x01 != 0
            let hasCrankData = flags & 0x02 != 0
            var offset = 1

            if hasWheelData {
                guard bytes.count >= offset + 6 else { return nil }
                cumulativeWheelRevolutions =
                    UInt32(bytes[offset])
                    | UInt32(bytes[offset + 1]) << 8
                    | UInt32(bytes[offset + 2]) << 16
                    | UInt32(bytes[offset + 3]) << 24
                lastWheelEventTime = UInt16(bytes[offset + 4]) | UInt16(bytes[offset + 5]) << 8
                offset += 6
            }

            if hasCrankData {
                guard bytes.count >= offset + 4 else { return nil }
                cumulativeCrankRevolutions = UInt16(bytes[offset]) | UInt16(bytes[offset + 1]) << 8
                lastCrankEventTime = UInt16(bytes[offset + 2]) | UInt16(bytes[offset + 3]) << 8
            }
        }
    }
}

// MARK: - Calculator

/// Derives a revolution rate (revs/second) from successive cumulative-count samples.
/// One instance per role: the wheel calculator (`Revs == UInt32`) drives speed, the
/// crank calculator (`Revs == UInt16`) drives cadence. See BLE.md §5.3.
///
/// Returns `nil` for "no emission" (priming, glitches, sub-threshold duplicates) and
/// `0` once the wheel/crank is confirmed stopped. The caller scales the rate into
/// m/s (× circumference) or rpm (× 60).
struct CSCCalculator<Revs: FixedWidthInteger & UnsignedInteger & Sendable>: Sendable {
    /// Plausibility cap. A backwards counter (sensor reset/replacement) wraps to a
    /// huge positive delta; anything above this is rejected and re-primes the state.
    let maxRevsPerSecond: Double

    /// Revolutions this call counted as genuine travel — 0 when it counted none.
    /// Rewritten by every `update`, so callers read it immediately afterwards.
    ///
    /// Deliberately *not* folded into `update`'s return value: distance accounting
    /// and rate emission disagree about which samples matter. The first moving
    /// sample after a stop yields no rate — the 16-bit event time wrapped, so the
    /// interval is unknowable — but its revolutions are exact and were really
    /// ridden. Dropping them costs ~10 m per stop, and three stops inside
    /// auto-calibration's 500 m window fabricate a 6% discrepancy in the direction
    /// that inflates the rider's wheel size (PRD §8.9, #70).
    private(set) var lastCountedRevolutions: Double = 0

    private var previous: (revs: Revs, time: UInt16)?
    private var duplicateCount = 0

    /// Rejects a counter reset on the re-prime path, where no event-time interval
    /// exists to sanity-check the delta against. 64 s is the 16-bit event-time wrap,
    /// so this is the most revolutions a legitimate stop could possibly hide.
    private var maxRevsPerRePrime: Double { maxRevsPerSecond * 64 }

    /// Consecutive unchanged samples before emitting 0. Sensors notify ~1 Hz; the
    /// threshold stops slow pedalling from flickering to zero between strokes.
    private static var zeroThreshold: Int { 3 }

    init(maxRevsPerSecond: Double) {
        self.maxRevsPerSecond = maxRevsPerSecond
    }

    /// Discard accumulated state. Called on disconnect so a stale sample from before
    /// the gap can't produce a bogus rate after reconnection.
    mutating func reset() {
        previous = nil
        duplicateCount = 0
        lastCountedRevolutions = 0
    }

    mutating func update(revs: Revs, eventTime: UInt16) -> Double? {
        lastCountedRevolutions = 0

        guard let prev = previous else {
            previous = (revs, eventTime)   // prime; no rate from a single sample
            return nil
        }

        // Wrapping subtraction handles 16/32-bit counter rollover via modular
        // arithmetic — no explicit max-value conditional needed.
        let revDelta = revs &- prev.revs
        let timeDelta = eventTime &- prev.time

        if revDelta == 0 {
            // Unchanged counter: wheel/crank stopped. Emit 0 only after a few
            // duplicates so a slow cadence doesn't read zero between strokes.
            duplicateCount += 1
            return duplicateCount >= Self.zeroThreshold ? 0 : nil
        }

        if timeDelta == 0 {
            // Revolutions advanced but event time didn't — a glitch. Drop without
            // updating state so the next valid pair averages across the gap. The
            // revolutions aren't lost: `previous` still holds the earlier sample,
            // so the next valid pair counts the whole span.
            return nil
        }

        // First moving sample after a confirmed stop: the pre-stop event time (16-bit,
        // wraps every 64s) makes this delta meaningless. Re-prime and skip one sample.
        // The revolution *count* is unaffected by the wrap and is still counted —
        // see `lastCountedRevolutions`.
        if duplicateCount >= Self.zeroThreshold {
            previous = (revs, eventTime)
            duplicateCount = 0
            if Double(revDelta) <= maxRevsPerRePrime { lastCountedRevolutions = Double(revDelta) }
            return nil
        }

        let rps = Double(revDelta) / (Double(timeDelta) / 1024.0)
        previous = (revs, eventTime)
        duplicateCount = 0
        guard rps <= maxRevsPerSecond else { return nil }   // reset spike — re-primed above
        lastCountedRevolutions = Double(revDelta)
        return rps
    }
}

// MARK: - DependencyKey

extension BLECSCClient: DependencyKey {
    /// Factory with injectable transport and clock so tests can drive BLE events
    /// and control reconnect-backoff time deterministically.
    static func live(bleClient: BLEClient, clock: any Clock<Duration>) -> BLECSCClient {
        let state = CSCClientState(bleClient: bleClient, clock: clock)
        return BLECSCClient(
            startScanning:         { await state.startScanning() },
            stopScanning:          { await state.stopScanning() },
            setRoles:              { id, roles in await state.setRoles(peripheralID: id, roles: roles) },
            setPairedSensors:      { assignments in await state.setPairedSensors(assignments) },
            disconnect:            { await state.disconnect() },
            discoveredDevices:     { state.makeDiscoveredDevicesStream() },
            beginPairingScan:      { await state.beginPairingScan() },
            endPairingScan:        { await state.endPairingScan() },
            setPairingScansSuspended: { await state.setPairingScansSuspended($0) },
            setRideActive:         { await state.setRideActive($0) },
            pair:                  { id in await state.pair(peripheralID: id) },
            unpair:                { id in await state.unpair(peripheralID: id) },
            setWheelCircumference: { mm in await state.setWheelCircumference(mm) },
            speed:                 { state.makeSpeedStream() },
            cadence:               { state.makeCadenceStream() },
            wheelRevolutions:      { state.makeWheelRevolutionsStream() },
            connectionState:       { role in state.makeConnectionStateStream(role: role) },
            sensorName:            { role in state.makeSensorNameStream(role: role) },
            batteryLevel:          { role in state.makeBatteryStream(role: role) }
        )
    }

    static let liveValue = BLECSCClient.live(bleClient: .liveValue, clock: ContinuousClock())

    static let testValue = BLECSCClient(
        startScanning:         { },
        stopScanning:          { },
        setRoles:              { _, _ in },
        setPairedSensors:      { _ in },
        disconnect:            { },
        discoveredDevices:     { AsyncStream { $0.finish() } },
        beginPairingScan:      { },
        endPairingScan:        { },
        setPairingScansSuspended: { _ in },
        setRideActive:         { _ in },
        pair:                  { _ in },
        unpair:                { _ in },
        setWheelCircumference: { _ in },
        speed:                 { AsyncStream { $0.finish() } },
        cadence:               { AsyncStream { $0.finish() } },
        wheelRevolutions:      { AsyncStream { $0.finish() } },
        connectionState:       { _ in AsyncStream { $0.finish() } },
        sensorName:            { _ in AsyncStream { $0.finish() } },
        batteryLevel:          { _ in AsyncStream { $0.finish() } }
    )
}

extension DependencyValues {
    var bleCSCClient: BLECSCClient {
        get { self[BLECSCClient.self] }
        set { self[BLECSCClient.self] = newValue }
    }
}

// MARK: - Live implementation

/// Manages CSC connection lifecycle across up to two peripherals (one per role),
/// reconnecting each independently with exponential backoff on unexpected drop.
///
/// `@unchecked Sendable`, guarded by hand (checked for #728): `lock` guards every `var`, the
/// slots and their reconnect tasks included, and `...Locked` members must be called holding it.
/// `bleClient` and `clock` are immutable Sendable `let`s.
private final class CSCClientState: @unchecked Sendable {

    /// Per-peripheral connection and calculator state. A peripheral may hold one or
    /// both roles; its calculators only consume the fields for the roles it holds.
    private struct Slot {
        var roles: Set<SensorRole>
        var connectionState: BLECSCClient.ConnectionState = .connecting
        var name: String?
        var wheel = CSCCalculator<UInt32>(maxRevsPerSecond: 15)   // ~120 km/h on a 700c wheel
        var crank = CSCCalculator<UInt16>(maxRevsPerSecond: 5)    // 300 rpm
        var reconnectTask: Task<Void, Never>?
        /// Last Battery Service reading, or nil until one arrives. Cleared on
        /// disconnect so a reconnect re-reads rather than showing a stale level.
        var batteryPercent: Int?
        /// Rate limit for this peripheral's per-sample telemetry line. Per-slot rather than
        /// per-client: a combo sensor and a dedicated speed sensor are independent frame
        /// sources, and one must not throttle the other.
        var logGate = LogSampleGate()
        /// Connected solely to read 0x2A5C, holding no roles until the rider decides.
        /// An interrogating slot is exempt from the "no roles means gone" rule that
        /// otherwise reaps a peripheral the moment it holds nothing — but not from a drop:
        /// a slot with no roles is released when its link drops, never reconnected.
        var isInterrogating = false
    }

    /// What one CSC measurement frame produced. Replaces the tuple this used to return
    /// once the log gate — which needs `roles`, and lives on the `Slot` — joined it.
    private struct MeasurementOutcome {
        var speed: Double?
        var cadence: Double?
        var wheelRevolutions: Double = 0
        /// The frame's raw wheel counter and event time, for the log line only (#419). The
        /// counter is a cumulative `UInt32`, so any two log lines give the exact revolutions
        /// between them, however many frames the log gate skipped. The event time is a
        /// `UInt16` in 1/1024 s and wraps every 64 s: it gives the sensor's elapsed time only
        /// between lines under 64 s apart, summed modulo 65536, and never across a stop,
        /// where the calculator itself treats the delta as unknowable.
        var wheelCounter: (revolutions: UInt32, eventTime: UInt16)?
        /// The roles this peripheral holds, so the log line names only the values this
        /// sensor was ever going to produce. Empty on the paths that emit nothing.
        var roles: Set<SensorRole> = []
        var shouldLog = false
        var emptiedSlot = false
    }

    private let bleClient: BLEClient
    private let clock: any Clock<Duration>

    private var slots: [UUID: Slot] = [:]   // ≤ 2 entries in practice
    private var isScanning = false
    /// Every hardware scan call goes through this, enqueued under the lock that decided it (#586).
    private var scanCalls: ScanCallSequence
    private var wheelCircumferenceMM = defaultWheelCircumferenceMM
    private var roleState: [SensorRole: BLECSCClient.ConnectionState] = [
        .speed: .disconnected, .cadence: .disconnected,
    ]
    /// Last battery level published per role; an absent key means nil was published.
    /// Deduped like `roleState` rather than broadcast unconditionally like names —
    /// the radar and HR clients only emit changes, and this keeps all three alike.
    private var roleBattery: [SensorRole: Int] = [:]
    /// Advertised names seen via `.discovered`, keyed by peripheral — looked up when
    /// a `Slot` is created so a sensor's name survives even though `setRoles()` (the
    /// public entry point) doesn't take one.
    private var discoveredNames: [UUID: String] = [:]
    /// Every CSC peripheral seen this session. Separate from `discoveredNames`
    /// because that dictionary can't represent a peripheral that advertised no name
    /// (assigning nil removes the key), and the pairing list still needs a row for it.
    private var discoveredIDs: Set<UUID> = []
    /// Peripherals that have advertised since the current scan generation began.
    ///
    /// CoreBluetooth reports a peripheral once per scan session, so "still there" can
    /// only be re-established by restarting the session — which `beginPairingScan`
    /// already does. Each restart rotates the generation: whatever failed to re-report
    /// during the one just ended is gone and leaves the list (#98 follow-up).
    private var sightedThisGeneration: Set<UUID> = []
    /// What each peripheral told us via 0x2A5C. Keyed separately from `slots` because
    /// it must outlive the connection: the Sensors screen still wants to know a
    /// sensor can do both roles after it has gone out of range.
    private var capabilities: [UUID: BLECSCClient.Capabilities] = [:]
    /// The rider's durable pairings, pushed in by the feature layer. The client owns
    /// no persistence — this is a cache of `AppPreferences.cscAssignments`, and it
    /// is the entire basis on which `.discovered` decides whether to connect.
    private var pairedAssignments: [UUID: Set<SensorRole>] = [:]
    /// Open pairing scans. Deliberately separate from `isScanning`: the pairing UI
    /// must be able to scan while sensors are connected, and its scan must not make
    /// dashboard role tiles read `.scanning` (see `recomputeRoleStatesLocked`).
    private var pairingScanCount = 0
    /// The app is in the background, or the ride dashboard is up (#800), so the open pairing
    /// scans are off the radio (#418).
    /// They stay counted — only the hardware request is withdrawn — so the holders'
    /// begin/end pairs balance whatever happens meanwhile.
    private var pairingScansSuspended = false
    /// A ride is running, so the connections it inherited from the Start sheet must outlive
    /// the sheet's pairing scan (#585). Set by the feature layer; nothing here infers it.
    private var rideActive = false
    /// Whether an open pairing scan currently wants the radio. Must hold the lock.
    private var pairingScanWantsRadioLocked: Bool { pairingScanCount > 0 && !pairingScansSuspended }
    /// Whether anything wants connections: an open pairing scan (suspended or not), this client's
    /// ambient scan, or a ride. A paired sensor is connected *on its own* — on discovery, or when
    /// `setPairedSensors` finds it already seen — only while this holds; otherwise a connection
    /// made after the last pairing scan's drop would have nothing left to drop it (#585).
    /// Explicit requests (`setRoles`, `pair`) are the caller's decision and aren't gated. Must hold
    /// the lock.
    private var wantsConnectionsLocked: Bool { pairingScanCount > 0 || isScanning || rideActive }

    private var speedContinuations: [Int: AsyncStream<Double>.Continuation] = [:]
    private var cadenceContinuations: [Int: AsyncStream<Double>.Continuation] = [:]
    private var wheelRevolutionContinuations: [Int: AsyncStream<Double>.Continuation] = [:]
    private var stateContinuations: [Int: (role: SensorRole, continuation: AsyncStream<BLECSCClient.ConnectionState>.Continuation)] = [:]
    private var nameContinuations: [Int: (role: SensorRole, continuation: AsyncStream<String?>.Continuation)] = [:]
    private var batteryContinuations: [Int: (role: SensorRole, continuation: AsyncStream<Int?>.Continuation)] = [:]
    private var discoveredContinuations: [Int: AsyncStream<[DiscoveredDevice]>.Continuation] = [:]
    private var nextID = 0
    private let lock = NSLock()

    init(bleClient: BLEClient, clock: any Clock<Duration>) {
        self.bleClient = bleClient
        self.clock = clock
        self.scanCalls = ScanCallSequence(bleClient: bleClient, serviceUUID: cscServiceUUID)
        startEventLoop()
    }

    // MARK: Subscriber streams

    func makeSpeedStream() -> AsyncStream<Double> {
        let id = lock.withLock { () -> Int in let current = nextID; nextID += 1; return current }
        let (stream, continuation) = AsyncStream<Double>.makeStream()
        lock.withLock { speedContinuations[id] = continuation }
        continuation.onTermination = { [weak self] _ in
            _ = self?.lock.withLock { self?.speedContinuations.removeValue(forKey: id) }
        }
        return stream
    }

    func makeCadenceStream() -> AsyncStream<Double> {
        let id = lock.withLock { () -> Int in let current = nextID; nextID += 1; return current }
        let (stream, continuation) = AsyncStream<Double>.makeStream()
        lock.withLock { cadenceContinuations[id] = continuation }
        continuation.onTermination = { [weak self] _ in
            _ = self?.lock.withLock { self?.cadenceContinuations.removeValue(forKey: id) }
        }
        return stream
    }

    func makeWheelRevolutionsStream() -> AsyncStream<Double> {
        let id = lock.withLock { () -> Int in let current = nextID; nextID += 1; return current }
        let (stream, continuation) = AsyncStream<Double>.makeStream()
        lock.withLock { wheelRevolutionContinuations[id] = continuation }
        continuation.onTermination = { [weak self] _ in
            _ = self?.lock.withLock { self?.wheelRevolutionContinuations.removeValue(forKey: id) }
        }
        return stream
    }

    func makeDiscoveredDevicesStream() -> AsyncStream<[DiscoveredDevice]> {
        let id = lock.withLock { () -> Int in let current = nextID; nextID += 1; return current }
        let (stream, continuation) = AsyncStream<[DiscoveredDevice]>.makeStream()
        // Replay + register in one critical section, same as the state streams. The
        // replay matters more here: CoreBluetooth won't redeliver `.discovered` for a
        // peripheral already seen this session, so a sheet opened after discovery
        // would otherwise show an empty list until something changed.
        lock.withLock {
            continuation.yield(discoveredDevicesLocked())
            discoveredContinuations[id] = continuation
        }
        continuation.onTermination = { [weak self] _ in
            _ = self?.lock.withLock { self?.discoveredContinuations.removeValue(forKey: id) }
        }
        return stream
    }

    func makeConnectionStateStream(role: SensorRole) -> AsyncStream<BLECSCClient.ConnectionState> {
        let id = lock.withLock { () -> Int in let current = nextID; nextID += 1; return current }
        let (stream, continuation) = AsyncStream<BLECSCClient.ConnectionState>.makeStream()
        // Replay current state so late subscribers see truth immediately. Replay and
        // registration happen in one critical section so no transition can slip
        // between the replayed value and this continuation joining the broadcast set.
        lock.withLock {
            continuation.yield(roleState[role] ?? .disconnected)
            stateContinuations[id] = (role, continuation)
        }
        continuation.onTermination = { [weak self] _ in
            _ = self?.lock.withLock { self?.stateContinuations.removeValue(forKey: id) }
        }
        return stream
    }

    func makeSensorNameStream(role: SensorRole) -> AsyncStream<String?> {
        let id = lock.withLock { () -> Int in let current = nextID; nextID += 1; return current }
        let (stream, continuation) = AsyncStream<String?>.makeStream()
        lock.withLock {
            continuation.yield(nameForRoleLocked(role))
            nameContinuations[id] = (role, continuation)
        }
        continuation.onTermination = { [weak self] _ in
            _ = self?.lock.withLock { self?.nameContinuations.removeValue(forKey: id) }
        }
        return stream
    }

    func makeBatteryStream(role: SensorRole) -> AsyncStream<Int?> {
        let id = lock.withLock { () -> Int in let current = nextID; nextID += 1; return current }
        let (stream, continuation) = AsyncStream<Int?>.makeStream()
        lock.withLock {
            continuation.yield(batteryForRoleLocked(role))
            batteryContinuations[id] = (role, continuation)
        }
        continuation.onTermination = { [weak self] _ in
            _ = self?.lock.withLock { self?.batteryContinuations.removeValue(forKey: id) }
        }
        return stream
    }

    /// Must be called with the lock held.
    private func nameForRoleLocked(_ role: SensorRole) -> String? {
        slots.values.first(where: { $0.roles.contains(role) })?.name
    }

    /// Must be called with the lock held.
    private func batteryForRoleLocked(_ role: SensorRole) -> Int? {
        slots.values.first(where: { $0.roles.contains(role) })?.batteryPercent
    }

    // MARK: Public control

    func startScanning() async {
        // Start a ride scan unless one is already running, or a slot exists and every
        // paired role holds one. With no slots it always scans, paired or not. Re-entering (a feature's .task re-running on view re-appear,
        // while this object is process-global) is a no-op. Scanning beside a live slot
        // is safe: recompute flips only unheld roles to .scanning, and the scan request
        // doesn't touch connections — `beginPairingScan` already does the same.
        //
        // A slot alone isn't enough to skip: with separate speed and cadence sensors,
        // the Start sheet's pairing scan may have connected only the one that was awake.
        // Skipping here let that scan's end stop the radio, and the other sensor was
        // never seen for the whole ride (#417).
        let call = lock.withLock { () -> Task<Void, Never>? in
            let pairedRoles = pairedAssignments.values.reduce(into: Set<SensorRole>()) { $0.formUnion($1) }
            let heldRoles = slots.values.reduce(into: Set<SensorRole>()) { $0.formUnion($1.roles) }
            guard !isScanning, slots.isEmpty || !pairedRoles.isSubset(of: heldRoles) else { return nil }
            isScanning = true
            recomputeRoleStatesLocked()
            return scanCalls.enqueue(.start)
        }
        guard let call else {
            logger.notice("startScanning skipped — already scanning, or a slot exists and every paired role holds one")
            return
        }
        await call.value
    }

    func stopScanning() async {
        let call = lock.withLock { () -> Task<Void, Never>? in
            isScanning = false
            recomputeRoleStatesLocked()
            // `BLEClient.requestedServices` is a plain set with no per-caller refcount,
            // so dropping the CSC UUID here would cancel a pairing scan too.
            return pairingScanWantsRadioLocked ? nil : scanCalls.enqueue(.stop)
        }
        guard let call else {
            logger.notice("stopScanning kept alive — \(self.pairingScanCountSnapshot) pairing scan(s) open")
            return
        }
        await call.value
    }

    // MARK: Pairing UI support (S11 subset)

    /// Scan on behalf of the pairing UI, bypassing `startScanning`'s cold-state
    /// guard — the rider must be able to look for a second sensor while the first
    /// is connected. Deliberately does not touch `isScanning`, so dashboard role
    /// tiles don't flip to `.scanning` behind a settings screen.
    func beginPairingScan() async {
        let call = lock.withLock { () -> Task<Void, Never>? in
            pairingScanCount += 1
            // No scan runs while suspended, so a new generation would only sweep away
            // everything still listed. The current one carries on through the suspension.
            guard !pairingScansSuspended else { return nil }
            rotateDiscoveryGenerationLocked()
            // Re-issuing the scan restarts the CoreBluetooth session, so peripherals
            // already seen are re-advertised to us rather than being suppressed as
            // duplicates. Subscribers also get the existing inventory replayed on
            // subscribe, so the list is never empty just because discovery was earlier.
            return scanCalls.enqueue(.start)
        }
        // Counted, and issued on return to the foreground. `.debug`: the Sensors screen's
        // sweep lands here every 10 s whenever the backgrounded app is awake.
        guard let call else {
            logger.debug("pairing scan deferred (\(self.pairingScanCountSnapshot) open) — app in background or under the dashboard")
            return
        }
        await call.value
        logger.notice("pairing scan started (\(self.pairingScanCountSnapshot) open)")
    }

    func endPairingScan() async {
        let (call, dropped) = lock.withLock { () -> (Task<Void, Never>?, [UUID]) in
            pairingScanCount = max(0, pairingScanCount - 1)
            // The last holder is gone and no ride will use what it connected (#585): drop
            // it all, ladders included, or a sleeping sensor is redialled by UUID for the
            // rest of the process, in the background too.
            let dropped = pairingScanCount == 0 && !rideActive && !slots.isEmpty ? dropAllSlotsLocked() : []
            // Suspended: the radio was already given back by `setPairingScansSuspended`,
            // or the ambient scan is holding it.
            let shouldStop = pairingScanCount == 0 && !isScanning && !pairingScansSuspended
            return (shouldStop ? scanCalls.enqueue(.stop) : nil, dropped)
        }
        for id in dropped { await bleClient.disconnect(id, cscOwnerID) }
        if !dropped.isEmpty {
            logger.notice("pairing scan ended — no ride, dropped \(dropped.count) connection(s)")
        }
        guard let call else { return }
        await call.value
        logger.notice("pairing scan stopped")
    }

    func setRideActive(_ active: Bool) async {
        let changed = lock.withLock { () -> Bool in
            defer { rideActive = active }
            return rideActive != active
        }
        if changed { logger.notice("ride \(active ? "active" : "ended", privacy: .public)") }
    }

    /// Withdraw the open pairing scans from the radio, or reissue them (#418). Only the
    /// hardware request moves; the count is the holders' business. An ambient scan
    /// (`isScanning`) keeps the radio on through a suspension, and connections are left alone.
    func setPairingScansSuspended(_ suspended: Bool) async {
        let change: PairingScanSuspension = lock.withLock {
            guard pairingScansSuspended != suspended else { return .none }
            pairingScansSuspended = suspended
            guard pairingScanCount > 0 else { return .none }
            if suspended { return isScanning ? .keptByAmbientScan : .stop(scanCalls.enqueue(.stop)) }
            // No rotation: the generation open at backgrounding may be well under a second
            // old (a sweep can land just before), and judging staleness over that window
            // would drop every row not re-sighted in it, only for it to reappear a moment
            // after the restarted scan reports it. The generation carries on, and the next
            // sweep judges it over its full interval (#418).
            return .start(scanCalls.enqueue(.start))
        }
        switch change {
        case .none:
            return
        case .keptByAmbientScan:
            logger.notice("pairing scan suspended — app in background or under the dashboard, this client's ambient scan keeps the radio")
        case .stop(let call):
            await call.value
            logger.notice("pairing scan stopped — app in background or under the dashboard, \(self.pairingScanCountSnapshot) held")
        case .start(let call):
            await call.value
            logger.notice("pairing scan started (\(self.pairingScanCountSnapshot) open) — its screen is showing again")
        }
    }

    /// The rider tapped Pair. Connects holding *no* roles: capabilities aren't known
    /// until 0x2A5C is read, and claiming roles in the meantime would strip them off
    /// whichever sensor currently holds them — a second sensor being paired would
    /// knock the first one offline before the rider had chosen anything.
    ///
    /// The slot survives with an empty role set because `isInterrogating` exempts it
    /// from the reaping rule. It leaves that state via `setRoles` or `unpair`, or by
    /// dropping: a slot with no roles is released on a drop, not reconnected (#558).
    func pair(peripheralID: UUID) async {
        lock.withLock {
            if var slot = slots[peripheralID] {
                slot.isInterrogating = true
                slots[peripheralID] = slot
            } else {
                slots[peripheralID] = Slot(
                    roles: [], name: discoveredNames[peripheralID], isInterrogating: true
                )
            }
            recomputeRoleStatesLocked()
        }
        await bleClient.connect(peripheralID, cscOwnerID)
        logger.notice("interrogating \(peripheralID, privacy: .public) for capabilities")
    }

    /// Release one peripheral without touching the others or the scan — unlike
    /// `disconnect()`, which tears down everything and stops scanning.
    ///
    /// Nothing here stops the sensor being reconnected on its next advertisement:
    /// that is governed by `pairedAssignments`. The caller must drop its `PairedSensor`
    /// records and push the reduced set via `setPairedSensors` **before** calling this
    /// — the lock is dropped across the disconnect below, so pushing afterwards leaves
    /// a window in which `.discovered` reconnects the sensor under the old map.
    func unpair(peripheralID: UUID) async {
        lock.withLock {
            slots[peripheralID]?.reconnectTask?.cancel()
            slots.removeValue(forKey: peripheralID)
            recomputeRoleStatesLocked()
        }
        // Releases only the "csc" owner: a combo device the HR client also holds
        // stays physically connected.
        await bleClient.disconnect(peripheralID, cscOwnerID)
        logger.notice("unpaired \(peripheralID, privacy: .public)")
    }

    /// Cache the rider's durable pairings and connect any of them already in range.
    /// Called at launch and after every pairing change.
    func setPairedSensors(_ assignments: [UUID: Set<SensorRole>]) async {
        let toConnect: [(UUID, Set<SensorRole>)] = lock.withLock {
            pairedAssignments = assignments
            // Only peripherals already seen this session can be connected now; the
            // rest are picked up by `.discovered` when they next advertise.
            // And only while something wants connections (#585); the map is cached either way,
            // so the next scan connects them.
            guard wantsConnectionsLocked else { return [] }
            return assignments
                .filter { discoveredIDs.contains($0.key) && slots[$0.key] == nil }
                .map { ($0.key, $0.value) }
        }
        for (id, roles) in toConnect {
            await setRoles(peripheralID: id, roles: roles)
        }
        logger.notice("paired sensors → \(assignments.count) peripheral(s)")
    }

    /// A read under the lock, for log interpolation only.
    private var pairingScanCountSnapshot: Int { lock.withLock { pairingScanCount } }

    /// Close the current scan generation and drop whatever stopped advertising.
    ///
    /// Peripherals holding a slot are exempt, and that exemption is the whole reason
    /// this can't just clear the inventory: **a connected peripheral stops advertising**.
    /// Sweeping it would delete the row for the very sensor the rider is using.
    ///
    /// Must hold the lock.
    private func rotateDiscoveryGenerationLocked() {
        let stale = discoveredIDs
            .subtracting(sightedThisGeneration)
            .subtracting(slots.keys)
        sightedThisGeneration = []
        guard !stale.isEmpty else { return }
        discoveredIDs.subtract(stale)
        for id in stale { discoveredNames.removeValue(forKey: id) }
        // Capabilities survive deliberately: 0x2A5C describes the hardware, so a sensor
        // that walks away and comes back has not changed what it can do, and keeping the
        // answer saves re-reading it.
        logger.notice("discovery sweep dropped \(stale.count) stale peripheral(s)")
        broadcastDiscoveredLocked()
    }

    /// Set the roles this peripheral holds, replacing whatever it held before.
    ///
    /// Assignment, not union: passing `[.cadence]` to a device that held both must
    /// *release* speed, which is what "reassign a role without re-pairing"
    /// (BLE.md §5.0) means. An empty set is rejected — releasing a sensor entirely is
    /// `unpair`, which also tears the connection down.
    func setRoles(peripheralID: UUID, roles: Set<SensorRole>) async {
        guard !roles.isEmpty else {
            logger.notice("setRoles ignored — empty role set; use unpair")
            return
        }
        let toDisconnect: [UUID] = lock.withLock {
            var removed: [UUID] = []
            // Reassign the requested roles away from any other peripheral holding them.
            for (id, var slot) in slots where id != peripheralID {
                let before = slot.roles
                slot.roles.subtract(roles)
                guard slot.roles != before else { continue }
                if slot.roles.isEmpty, !slot.isInterrogating {
                    slot.reconnectTask?.cancel()
                    slots.removeValue(forKey: id)
                    removed.append(id)
                } else {
                    // The slot keeps another role, so it survives — but the stripped
                    // role's calculator would otherwise retain its pre-reassignment
                    // sample and compute a bogus rate if the role is later returned.
                    resetCalculators(for: before.subtracting(slot.roles), on: &slot)
                    slots[id] = slot
                }
            }
            // Upsert the target with exactly the requested roles, resetting the
            // calculator for anything it just gave up for the same reason as above.
            if var slot = slots[peripheralID] {
                resetCalculators(for: slot.roles.subtracting(roles), on: &slot)
                slot.roles = roles
                slot.isInterrogating = false
                slots[peripheralID] = slot
            } else {
                slots[peripheralID] = Slot(roles: roles, name: discoveredNames[peripheralID])
            }
            recomputeRoleStatesLocked()
            return removed
        }
        for id in toDisconnect { await bleClient.disconnect(id, cscOwnerID) }
        await bleClient.connect(peripheralID, cscOwnerID)
        logger.notice("roles for \(peripheralID, privacy: .public) → \(String(describing: roles), privacy: .public)")
    }

    /// Discard the sample history for roles a slot has just given up. Must hold the lock.
    private func resetCalculators(for stripped: Set<SensorRole>, on slot: inout Slot) {
        if stripped.contains(.speed) { slot.wheel.reset() }
        if stripped.contains(.cadence) { slot.crank.reset() }
    }

    /// Strip any role this peripheral turns out not to support. Returns true if that
    /// left it holding nothing and its slot was removed, in which case the caller must
    /// disconnect it. Interrogating slots are never removed — holding no roles is
    /// their normal state. Must hold the lock.
    private func narrowRolesLocked(_ id: UUID, to supported: Set<SensorRole>) -> Bool {
        guard var slot = slots[id] else { return false }
        let unsupported = slot.roles.subtracting(supported)
        guard !unsupported.isEmpty else { return false }
        slot.roles.subtract(unsupported)
        resetCalculators(for: unsupported, on: &slot)
        logger.notice("""
            \(id, privacy: .public) doesn't support \
            \(String(describing: unsupported), privacy: .public) — role released
            """)
        if slot.roles.isEmpty, !slot.isInterrogating {
            slot.reconnectTask?.cancel()
            slots.removeValue(forKey: id)
            return true
        }
        slots[id] = slot
        return false
    }

    func disconnect() async {
        let (ids, call): ([UUID], Task<Void, Never>?) = lock.withLock {
            isScanning = false
            // Leave the radio scanning if the pairing UI still wants it — the shared
            // requested-services set has no per-caller refcount.
            return (dropAllSlotsLocked(), pairingScanWantsRadioLocked ? nil : scanCalls.enqueue(.stop))
        }
        for id in ids { await bleClient.disconnect(id, cscOwnerID) }
        await call?.value
    }

    func setWheelCircumference(_ mm: Int) async {
        lock.withLock { wheelCircumferenceMM = mm }
        logger.notice("wheel circumference → \(mm)mm")
    }

    // MARK: Event loop

    private func startEventLoop() {
        Task { [weak self] in
            guard let self else { return }
            for await event in bleClient.events() {
                await self.handle(event)
            }
        }
    }

    private func handle(_ event: BLEEvent) async {
        // Battery is a device concern, not a CSC one — the shared handshake drives its
        // own discover → read and only ever claims 0x2A19 value updates. A reading is
        // not a lifecycle event, so it has to ask for the fan-out explicitly.
        if let reading = await BatteryService.handle(event, bleClient: bleClient, owns: { [weak self] id in
            self?.lock.withLock { self?.slots[id] != nil } ?? false
        }) {
            lock.withLock {
                guard slots[reading.peripheralID]?.batteryPercent != reading.level else { return }
                slots[reading.peripheralID]?.batteryPercent = reading.level
                recomputeRoleStatesLocked()
            }
        }

        switch event {
        case .discovered(let id, let name, _, let services):
            // Reconnect only what the rider has paired. Nothing is adopted
            // speculatively: an unknown sensor is listed for the pairing UI and
            // otherwise left alone, so it can never take a role — or drive a
            // persistent change like wheel auto-calibration — without being chosen.
            // The shared central may be scanning several sensor types, so filter on
            // the service first.
            guard services.contains(cscServiceUUID) else { return }
            let roles: Set<SensorRole>? = lock.withLock {
                // Record every CSC peripheral seen, named or not — the pairing list
                // is built from this inventory, and an unnamed sensor still needs a
                // row.
                discoveredIDs.insert(id)
                sightedThisGeneration.insert(id)
                if let name { discoveredNames[id] = name }
                broadcastDiscoveredLocked()
                // Listed either way; connected only while something wants it (#585).
                guard slots[id] == nil, let roles = pairedAssignments[id], wantsConnectionsLocked else {
                    return nil
                }
                return roles
            }
            guard let roles else { return }
            await setRoles(peripheralID: id, roles: roles)

        case .connected(let id):
            guard lock.withLock({ slots[id] != nil }) else {
                // A link came up for a peripheral this client holds no slot for. Releasing a
                // slot disconnects it, but a connect can still be placed *after* that: a
                // ladder rung, or `setRoles`, checks the slot under the lock and calls
                // `connect` once the lock is dropped, and a release can land in between.
                // That connect leaves "csc" registered with nothing subscribing, which is how
                // the 2026-11-09 link stayed dark. Releasing the owner here closes the gap
                // whatever the ordering (#558). It is a no-op for a peripheral another client
                // owns: `BLECentral` cancels only when no owner is left.
                await bleClient.disconnect(id, cscOwnerID)
                return
            }
            lock.withLock {
                slots[id]?.reconnectTask?.cancel()
                slots[id]?.reconnectTask = nil
                slots[id]?.connectionState = .connected
                recomputeRoleStatesLocked()
            }
            // One call for both services: didDiscoverServices reports the peripheral's
            // full service list, so a second call for 0x180F would re-fire the
            // measurement characteristic's discover → notify chain.
            await bleClient.discoverServices(id, [cscServiceUUID, BatteryService.serviceUUID])

        case .servicesDiscovered(let id, let uuids):
            guard lock.withLock({ slots[id] != nil }) else { return }
            // A wrong assumed service/characteristic UUID would otherwise fail
            // silently here — see VariaRadarClient's identical fix (a wrong assumed
            // radar UUID left notify never enabled for an entire ride with nothing
            // in the log to show why) and the breadcrumb it left to catch this.
            logger.notice("services discovered on \(id, privacy: .public): \(uuids.map(\.uuidString).joined(separator: ", "), privacy: .public)")
            guard uuids.contains(cscServiceUUID) else {
                logger.notice("CSC service \(cscServiceUUID.uuidString, privacy: .public) not in that list — characteristic discovery never starts")
                return
            }
            await bleClient.discoverCharacteristics(
                id, cscServiceUUID, [cscMeasurementUUID, cscFeatureUUID]
            )

        case .characteristicsDiscovered(let id, let serviceUUID, let uuids):
            guard lock.withLock({ slots[id] != nil }), serviceUUID == cscServiceUUID else { return }
            logger.notice("characteristics discovered on \(id, privacy: .public) for CSC service: \(uuids.map(\.uuidString).joined(separator: ", "), privacy: .public)")
            // Read capabilities independently of the measurement subscription. A
            // discovery result missing 0x2A5B would otherwise skip the read too, and
            // the read is what the pairing UI is waiting on.
            if uuids.contains(cscFeatureUUID) {
                await bleClient.readValue(id, cscServiceUUID, cscFeatureUUID)
            }
            guard uuids.contains(cscMeasurementUUID) else {
                logger.notice("CSC measurement characteristic \(cscMeasurementUUID.uuidString, privacy: .public) not in that list — notify never enabled")
                return
            }
            await bleClient.setNotifyValue(true, id, cscServiceUUID, cscMeasurementUUID)
            lock.withLock {
                slots[id]?.connectionState = .active
                recomputeRoleStatesLocked()
            }

        case .characteristicValueUpdated(let id, let charUUID, let data):
            if charUUID == cscFeatureUUID {
                guard let parsed = BLECSCClient.Capabilities(featureData: data) else {
                    logger.notice("csc feature [\(data.loggableHex, privacy: .public)] → parse FAILED")
                    return
                }
                let emptied = lock.withLock { () -> Bool in
                    capabilities[id] = parsed
                    // An already-assigned sensor gets its roles narrowed to what it
                    // can actually do — a persisted pairing that outlived a firmware
                    // change shouldn't keep a role the hardware can't fill.
                    let emptied = narrowRolesLocked(id, to: parsed.supportedRoles)
                    recomputeRoleStatesLocked()
                    return emptied
                }
                logger.notice("""
                    \(id, privacy: .public) capabilities → wheel \(parsed.supportsWheelRevolutions), \
                    crank \(parsed.supportsCrankRevolutions)
                    """)
                if emptied { await bleClient.disconnect(id, cscOwnerID) }
                return
            }
            guard charUUID == cscMeasurementUUID else { return }
            guard let measurement = BLECSCClient.Measurement(data: data) else {
                logger.notice("csc frame [\(data.loggableHex, privacy: .public)] → parse FAILED")
                return
            }
            // Role gating: feed wheel data to the calculator only if this peripheral
            // holds the speed role, crank data only if it holds cadence. This is what
            // lets a combo sensor be used for cadence only while a dedicated sensor
            // supplies speed. Compute under the lock to keep calculator state and the
            // circumference read consistent.
            let outcome: MeasurementOutcome = lock.withLock {
                var outcome = MeasurementOutcome()
                // Fallback for a sensor that never answered the 0x2A5C read: which
                // fields the measurement actually carries reveals what it supports.
                // Only runs while no authoritative capabilities have arrived, and
                // costs a pedal stroke of latency — which is exactly why 0x2A5C is
                // preferred rather than this being the mechanism (BLE.md §5.0).
                if capabilities[id] == nil {
                    let inferred = BLECSCClient.Capabilities(
                        supportsWheelRevolutions: measurement.cumulativeWheelRevolutions != nil,
                        supportsCrankRevolutions: measurement.cumulativeCrankRevolutions != nil
                    )
                    capabilities[id] = inferred
                    outcome.emptiedSlot = narrowRolesLocked(id, to: inferred.supportedRoles)
                    // A released role has to be republished, or its tile stays stuck
                    // on the state it held before the sensor gave it up.
                    recomputeRoleStatesLocked()
                }
                // `narrowRolesLocked` above can have removed the slot outright. Nothing to
                // measure, nothing to log — `emptiedSlot` is already set and the caller is
                // about to disconnect the peripheral.
                guard var slot = slots[id] else { return outcome }
                var s: Double?
                var c: Double?
                var revolutions: Double = 0
                if slot.roles.contains(.speed),
                   let revs = measurement.cumulativeWheelRevolutions,
                   let time = measurement.lastWheelEventTime {
                    // Rate and revolutions are read separately: `update` withholds a
                    // rate on samples whose revolutions still count as travel (#70).
                    let rps = slot.wheel.update(revs: revs, eventTime: time)
                    revolutions = slot.wheel.lastCountedRevolutions
                    outcome.wheelCounter = (revs, time)
                    if let rps { s = rps * Double(wheelCircumferenceMM) / 1000.0 }
                }
                if slot.roles.contains(.cadence),
                   let revs = measurement.cumulativeCrankRevolutions,
                   let time = measurement.lastCrankEventTime,
                   let rps = slot.crank.update(revs: revs, eventTime: time) {
                    c = rps * 60.0
                }
                outcome.speed = s
                outcome.cadence = c
                outcome.wheelRevolutions = revolutions
                outcome.roles = slot.roles
                // These samples used to log at `.info`, which os_log keeps in memory and never
                // writes to the store — not one survived into the archive collected minutes
                // after ride 2026-09-06 (#212). `.notice` persists them; the gate is what keeps
                // that affordable for a sensor notifying faster than once a second.
                if !slot.roles.isEmpty {
                    outcome.shouldLog = slot.logGate.admit(uptime: ProcessInfo.processInfo.systemUptime)
                }

                if slot.roles.isEmpty, !slot.isInterrogating {
                    slots.removeValue(forKey: id)
                    outcome.emptiedSlot = true
                    recomputeRoleStatesLocked()
                } else {
                    slots[id] = slot   // write back mutated calculator state and log gate
                }
                return outcome
            }
            // One line per frame rather than one per value: speed and cadence off the same
            // frame belong together, and a role that produced nothing this frame is the
            // interesting half. Built outside the lock — os_log allocates and this is the
            // same lock every role-state broadcast takes.
            if outcome.shouldLog {
                var parts: [String] = []
                if outcome.roles.contains(.speed) {
                    parts.append(outcome.speed.map { String(format: "speed %.2f m/s", $0) }
                        ?? "speed —")
                    // #419: lets a collected log compare the sensor's event-time clock with the
                    // log's wall clock over moving stretches (see `wheelCounter`).
                    if let counter = outcome.wheelCounter {
                        parts.append("wheel \(counter.revolutions) rev @ \(counter.eventTime)/1024 s")
                    }
                }
                if outcome.roles.contains(.cadence) {
                    parts.append(outcome.cadence.map { String(format: "cadence %.0f rpm", $0) }
                        ?? "cadence —")
                }
                logger.notice("""
                    csc \(id, privacy: .public) — \(parts.joined(separator: ", "), privacy: .public)
                    """)
            }
            if let speedVal = outcome.speed {
                broadcastSpeed(speedVal)
            }
            if outcome.wheelRevolutions > 0 {
                broadcastWheelRevolutions(outcome.wheelRevolutions)
            }
            if let cadenceVal = outcome.cadence {
                broadcastCadence(cadenceVal)
            }
            if outcome.emptiedSlot { await bleClient.disconnect(id, cscOwnerID) }

        case .disconnected(let id, _):
            enum Drop { case notOurs, release, reconnect }
            // Only unexpected disconnects match — user disconnect() removes the slot first.
            let drop = lock.withLock { () -> Drop in
                guard let slot = slots[id] else { return .notOurs }
                // A slot holding no roles was connected only to read 0x2A5C — the rider
                // tapped Pair and hasn't chosen a role. Nothing on the dashboard depends on
                // it, and with no attempt cap the ladder would chase it forever, so it is
                // released instead (#558). Keyed on the role set, not `isInterrogating`: a
                // sensor re-interrogated while it holds roles still reconnects. If the rider
                // then chooses a role, `setRoles` makes a new slot and connects it.
                if slot.roles.isEmpty {
                    slot.reconnectTask?.cancel()
                    slots.removeValue(forKey: id)
                    recomputeRoleStatesLocked()
                    return .release
                }
                slots[id]?.connectionState = .reconnecting
                // Reset calculators: a sample from before the gap would yield a bogus
                // rate against the first post-reconnect sample.
                slots[id]?.wheel.reset()
                slots[id]?.crank.reset()
                // Same reasoning for battery: re-read on reconnect rather than
                // publish a level that may be hours old.
                slots[id]?.batteryPercent = nil
                recomputeRoleStatesLocked()
                return .reconnect
            }
            switch drop {
            case .notOurs:
                return
            case .release:
                // Every path that removes a slot releases the "csc" owner, so `BLECentral`
                // never lists this client against a peripheral it no longer holds (BLE.md
                // §6.1). The release cancels a pending connect only when no other client owns
                // the peripheral, and a connect placed after it can still complete; the
                // `.connected` no-slot guard releases that link when it comes up (#558).
                logger.notice("interrogating \(id, privacy: .public) dropped before a role was chosen — released")
                await bleClient.disconnect(id, cscOwnerID)
            case .reconnect:
                startReconnect(peripheralID: id)
            }

        case .stateChanged(let managerState):
            switch managerState {
            case .poweredOff, .unauthorized, .unsupported:
                // Permission denied / radio off: stand down cleanly, never crash.
                let released: [UUID] = lock.withLock {
                    isScanning = false
                    return dropAllSlotsLocked()
                }
                // CoreBluetooth has already dropped the links, but `BLECentral` still lists
                // "csc" as an owner of each. Releasing them keeps the rule every other slot
                // removal follows: a slot never goes without its owner going too (#558).
                for id in released { await bleClient.disconnect(id, cscOwnerID) }
            default:
                break
            }

        default:
            break
        }
    }

    // MARK: Reconnection

    private func startReconnect(peripheralID: UUID) {
        // A drop leaves no connect() pending: BLECentral connects without CoreBluetooth's
        // auto-reconnect option. This ladder's first connect() places a request that
        // never times out and completes whenever the peripheral reappears — that request
        // is what usually restores the connection. Later attempts are idempotent nudges
        // that matter when it was cleared; the BLE.md §6.1 ladder bounds how often they
        // are re-issued. BLECentral retains discovered peripherals, so reconnect-by-UUID
        // works without rescanning.
        //
        // The ladder never gives up while the slot is reconnecting, same as
        // VariaRadarClient. It used to release the slot after 10 attempts (~3 min), but
        // the pending connect still completed when the rider walked back into range,
        // and `.connected` for a released slot is ignored — so the link came up with no
        // notify subscription and the sensors stayed dark for the rest of the ride.
        let task = Task { [weak self, clock] in
            await BLEReconnectLadder.run(
                clock: clock,
                isStillReconnecting: { [weak self] in
                    self?.lock.withLock { self?.slots[peripheralID]?.connectionState == .reconnecting } ?? false
                },
                connect: { [weak self] attempt in
                    guard let self else { return }
                    logger.notice("reconnect attempt \(attempt) for \(peripheralID, privacy: .public)")
                    await self.bleClient.connect(peripheralID, cscOwnerID)
                }
            )
        }
        lock.withLock {
            slots[peripheralID]?.reconnectTask?.cancel()
            slots[peripheralID]?.reconnectTask = task
        }
    }

    // MARK: Broadcast helpers

    /// Every CSC peripheral seen this session, role-holders first then the rest, each
    /// group alphabetical so the list doesn't reshuffle as advertisements arrive.
    /// Built from `discoveredIDs`, an inventory that is never pruned. Must hold the
    /// lock.
    private func discoveredDevicesLocked() -> [DiscoveredDevice] {
        let ids = discoveredIDs.union(slots.keys)
        return ids.map { id in
            let slot = slots[id]
            return DiscoveredDevice(
                id: id,
                name: slot?.name ?? discoveredNames[id],
                // Every peripheral on this stream reached it through the 0x1816 scan
                // filter, so the tag is constant here. The set only ever gains a second
                // member once `DeviceManagementFeature` merges this stream with the
                // radar and HR ones (#98).
                kinds: [.speedCadence],
                roles: slot?.roles ?? [],
                connectionState: slot?.connectionState,
                batteryPercent: slot?.batteryPercent,
                capabilities: capabilities[id]
            )
        }
        .sorted {
            if $0.isPaired != $1.isPaired { return $0.isPaired }
            return ($0.name ?? "").localizedCaseInsensitiveCompare($1.name ?? "") == .orderedAscending
        }
    }

    /// Fan the device list out to pairing-UI subscribers. Must hold the lock.
    /// Called wherever `slots` or `discoveredNames` change.
    private func broadcastDiscoveredLocked() {
        guard !discoveredContinuations.isEmpty else { return }
        let devices = discoveredDevicesLocked()
        for continuation in discoveredContinuations.values { continuation.yield(devices) }
    }

    /// Cancel every reconnect ladder and remove every slot, interrogating ones too, returning
    /// the peripherals to release with `bleClient.disconnect` once the lock is dropped. Shared by
    /// `disconnect()`, the last `endPairingScan` with no ride (#585), and standing down when
    /// Bluetooth goes away, so the three can't drift.
    /// A ladder rung already in flight is caught by `.connected`'s no-slot safety net. Pairings
    /// are untouched. Must hold the lock.
    private func dropAllSlotsLocked() -> [UUID] {
        for slot in slots.values { slot.reconnectTask?.cancel() }
        let ids = Array(slots.keys)
        slots.removeAll()
        recomputeRoleStatesLocked()
        return ids
    }

    /// Recompute each role's published state from the slots and broadcast changes.
    /// A role's state is the state of the peripheral holding it; an unheld role is
    /// `.scanning` while scanning, else `.disconnected`. Must be called with the lock held.
    private func recomputeRoleStatesLocked() {
        for role in [SensorRole.speed, .cadence] {
            let slot = slots.values.first(where: { $0.roles.contains(role) })
            let newState: BLECSCClient.ConnectionState = slot?.connectionState ?? (isScanning ? .scanning : .disconnected)

            if roleState[role] != newState {
                roleState[role] = newState
                for entry in stateContinuations.values where entry.role == role {
                    entry.continuation.yield(newState)
                }
                logger.notice("\(String(describing: role), privacy: .public) state → \(String(describing: newState), privacy: .public)")
            }

            // Broadcast unconditionally (unlike state above) — recompute only runs on
            // discrete lifecycle events, not per-notification, so this isn't hot-path.
            for entry in nameContinuations.values where entry.role == role {
                entry.continuation.yield(slot?.name)
            }
            let newBattery = slot?.batteryPercent
            if roleBattery[role] != newBattery {
                roleBattery[role] = newBattery   // assigning nil removes the key
                for entry in batteryContinuations.values where entry.role == role {
                    entry.continuation.yield(newBattery)
                }
            }
        }

        // The pairing list is derived from the same slots, so it changes whenever
        // role state does. Broadcasting from here rather than from each of the ten
        // call sites means a new slot mutation can't forget to refresh the list.
        // Name-only changes (a `.discovered` for an unpaired peripheral) don't reach
        // here and broadcast at that site instead.
        broadcastDiscoveredLocked()
    }

    private func broadcastSpeed(_ speed: Double) {
        let active = lock.withLock { Array(speedContinuations.values) }
        for continuation in active { continuation.yield(speed) }
    }

    private func broadcastCadence(_ cadence: Double) {
        let active = lock.withLock { Array(cadenceContinuations.values) }
        for continuation in active { continuation.yield(cadence) }
    }

    private func broadcastWheelRevolutions(_ revolutions: Double) {
        let active = lock.withLock { Array(wheelRevolutionContinuations.values) }
        for continuation in active { continuation.yield(revolutions) }
    }
}
