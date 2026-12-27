import ComposableArchitecture
@preconcurrency import CoreBluetooth
import os

// Stream live: Console.app / Xcode console, filter subsystem "xyz.acmeapps.ride".
// Retrieve after an untethered ride: `log collect --device --last 1h` (notice level persists).
private let logger = Logger.cyclometer(.radar)

// Identifies this client to BLEClient's connection ref-count so disconnecting the
// radar never severs a peripheral another client shares (see BLEClient.connect).
private let radarOwnerID = "radar"

// radarServiceUUID matched Garmin's assumed numbering on the first RTL15451 tested
// against; radarAlertUUID and radarCapabilityUUID did not (confirmed against real
// hardware — see the "characteristics discovered" log from that session) and are
// corrected here. parseAlert's payload layout is now confirmed too, against a real
// vehicle pass on that same hardware — see parseAlert's doc comment.
private let radarServiceUUID    = CBUUID(string: "6A4E3200-667B-11E3-949A-0800200C9A66")
private let radarAlertUUID      = CBUUID(string: "6A4E3203-667B-11E3-949A-0800200C9A66")  // notify
// Read-only capability characteristic. `BLEClient.readValue` can fetch it now, but
// its payload is unvalidated until the developer-program application lands and no
// acceptance criterion needs it.
private let radarCapabilityUUID = CBUUID(string: "6A4E3205-667B-11E3-949A-0800200C9A66")

// MARK: - VariaRadarClient

/// TCA dependency for Garmin Varia RTL515 / RCT715 radar data over raw BLE.
/// Protocol: Garmin Radar Data BLE Program.
/// Reference: pycycling RDR module (open-source Python implementation).
/// Note: RearVue 820 excluded — secured BLE protocol.
/// Uses BLEClient as the CoreBluetooth transport.
struct VariaRadarClient: Sendable {
    /// Connection lifecycle, per PRD §9.1 state machine. `.active` means
    /// notifications are enabled and radar data is flowing.
    ///
    /// The enum itself moved to `Models/SensorConnectionState.swift` in #98, where
    /// `DiscoveredDevice` — shared with CSC and HR — could refer to it. It was already
    /// character-identical to `BLECSCClient.ConnectionState`; both keep the typealias so
    /// every existing call site and stream reads unchanged.
    typealias ConnectionState = SensorConnectionState

    /// Scan for radars and reconnect the one the rider has paired. Nothing is adopted
    /// speculatively: a peripheral is connected only if `setPairedSensor` has named it,
    /// so an unknown radar advertising nearby is listed and ignored (BLE.md §6).
    var startScanning:   @Sendable () async -> Void
    var stopScanning:    @Sendable () async -> Void
    var connect:         @Sendable (UUID) async -> Void   // explicit device selection (future settings UI)
    /// Stop using the radar for now; the pairing survives. This is what ride finish
    /// calls — contrast `setPairedSensor(nil)`, which forgets the radar entirely.
    var disconnect:      @Sendable () async -> Void
    /// The rider's durable radar pairing, or nil when none. The client holds no
    /// persistence; `AppPreferences` owns the record and pushes it here at launch and on
    /// every change, the same way wheel circumference is pushed to the CSC client. Only
    /// this peripheral is connected on discovery.
    ///
    /// Passing nil — or a different peripheral — tears the current connection down in
    /// the same call. The gate and the connection identity move in one critical section,
    /// so BLE.md §5.0's "records before teardown" holds without the caller having to
    /// order two calls. `BLECSCClient` needs the separate `unpair` only because its map
    /// covers several peripherals and one can shed a role yet stay connected; a
    /// single-slot client has no such ambiguity.
    var setPairedSensor: @Sendable (UUID?) async -> Void
    /// Every radar seen this session, paired or not. Replays on subscribe.
    var discoveredDevices: @Sendable () -> AsyncStream<[DiscoveredDevice]>
    /// Scan on behalf of the pairing UI. Refcounted and independent of the ambient
    /// dashboard scan, so it still scans while the radar is connected — unlike
    /// `startScanning`, which only starts from a cold state. Mirrors
    /// `BLECSCClient.beginPairingScan` (#68); the Sensors screen holds one of these
    /// open per client for as long as it is on screen (#98).
    var beginPairingScan: @Sendable () async -> Void
    /// Balance a `beginPairingScan`. The hardware scan stops only when no pairing
    /// scan and no ambient scan remain — `BLEClient.requestedServices` is a plain set
    /// with no per-caller refcount, so whoever releases last has to be the one to
    /// release the radio.
    var endPairingScan: @Sendable () async -> Void
    /// Take every open pairing scan off the radio while the app is in the background or the ride
    /// dashboard is up (#800), and put them back on return (#418). Mirrors `BLECSCClient.setPairingScansSuspended`.
    var setPairingScansSuspended: @Sendable (Bool) async -> Void
    /// Whether a ride is running (#585). With no ride, the last `endPairingScan` drops the
    /// connection and stops the reconnect ladder, keeping the pairing. Mirrors
    /// `BLECSCClient.setRideActive`; `isScanning` can't stand in, because `startScanning` skips
    /// when the Start sheet already connected the radar.
    var setRideActive: @Sendable (Bool) async -> Void
    var radarTargets:    @Sendable () -> AsyncStream<[RadarTarget]>
    var connectionState: @Sendable () -> AsyncStream<ConnectionState>
    /// Battery percentage of the connected radar, or `nil` when unknown — nothing
    /// connected, or a unit that doesn't expose the Battery Service. Replays the
    /// current value on subscribe.
    var batteryLevel:    @Sendable () -> AsyncStream<Int?>

    /// One threat record exactly as the wire reports it, before slot-identity
    /// resolution. `wireThreatID` is the hardware's own per-threat identifier —
    /// stable for as long as that vehicle stays tracked, which is the entire reason
    /// a threat-tracking radar protocol carries one. `RadarClientState.resolveTargets`
    /// is what turns this into a `RadarTarget` with a stable `UUID`; a stateless
    /// parser has no notion of "the previous packet" to resolve continuity against.
    struct RawThreat: Equatable, Sendable {
        let wireThreatID: UInt8
        let rangeMetres: Double
        let relativeVelocityMPS: Double
        let threatLevel: RadarTarget.ThreatLevel
    }

    /// Parse vehicle threats from a Radar Alert characteristic value.
    ///
    /// Confirmed against real RTL15451 hardware — a school bus pass captured on
    /// 2026-08-25 produced a 4-byte payload with a steadily counting-down range
    /// byte, matching this layout exactly — and cross-checked against pycycling's
    /// independent reverse-engineering of the same characteristic (rear_view_radar.py):
    /// - byte 0: packet/sequence identifier, not vehicle data — ignored
    /// - per threat, 3 bytes: threat ID, uint8 range in whole metres, uint8
    ///   closing speed in whole km/h
    ///
    /// The threat ID used to be discarded in favor of assigning identity by each
    /// threat's position in the array (`vehicleSlotIDs[i]`). That reuses a SwiftUI
    /// glyph's identity for whichever vehicle currently ranks *i*-th closest, so
    /// when the nearest vehicle passed the rider and dropped off the list, the
    /// glyph that had been tracking it snapped onto the new nearest vehicle
    /// instead — a visible jump between two unrelated cars. The wire's own threat
    /// ID exists specifically so a consumer doesn't have to infer identity from
    /// rank; this parser now keeps it, and `RadarClientState.resolveTargets`
    /// resolves it into a stable per-vehicle `UUID` across packets.
    ///
    /// No byte carries an alert level. `RadarTarget.ThreatLevel` is derived from
    /// closing speed instead, reusing `AlertLevel.dangerClosingSpeedKPH` so the
    /// per-vehicle dot and the ride-level escalation agree on what "danger" means.
    /// `.allClear` is intentionally never produced here — a vehicle only appears in
    /// this payload while it's being tracked as a threat, so "no threats" is an
    /// empty array rather than a `.allClear`-tagged one. `RadarTarget.ThreatLevel`
    /// keeps the case anyway: it's still constructible directly (previews, tests)
    /// and PRD §8.2/UX.md describe it as a real per-vehicle dot state, so removing
    /// it would be a model change beyond what this parser needs to make.
    ///
    /// The exact `1 + 3n` length is required — a payload with a stray trailing
    /// byte is dropped whole rather than parsed up to the misalignment. Only one
    /// real hardware capture (a single-vehicle frame) has validated this layout;
    /// silently tolerating an unexplained extra byte would risk exactly the kind
    /// of unverified guess this file's header comment already disavows. A rejected
    /// frame is loud (logged with its raw hex below) rather than quietly wrong.
    ///
    /// Returns nil for malformed payloads (drop the notification, keep last good state).
    /// A frame with two threats sharing a `wireThreatID` is malformed too: `resolveTargets`
    /// keys slot identity off that field, so a duplicate within one frame would collapse
    /// both threats onto the same slot UUID — an `Identifiable` collision downstream.
    static func parseAlert(from data: Data) -> [RawThreat]? {
        guard !data.isEmpty, (data.count - 1).isMultiple(of: 3) else { return nil }
        let count = (data.count - 1) / 3
        guard count <= vehicleSlotIDs.count else { return nil }

        let threats = (0..<count).map { i in
            let base = 1 + i * 3
            let closingSpeedKPH = Double(data[base + 2])
            return RawThreat(
                wireThreatID: data[base],
                rangeMetres: Double(data[base + 1]),
                relativeVelocityMPS: closingSpeedKPH / AlertLevel.kphPerMPS,
                threatLevel: closingSpeedKPH >= AlertLevel.dangerClosingSpeedKPH ? .danger : .warning
            )
        }
        guard Set(threats.map(\.wireThreatID)).count == threats.count else { return nil }
        return threats
    }

    /// Fixed pool of 8 UUIDs — matches the hardware's 8-target cap. Not indexed by
    /// position: `RadarClientState.resolveTargets` hands one of these out to each
    /// distinct `RawThreat.wireThreatID` currently in the packet, keeping the same
    /// UUID assigned for as long as that wire ID keeps appearing (so its SwiftUI
    /// glyph identity — and therefore its position animation — carries over
    /// correctly between notifications), and frees it once that wire ID drops out.
    static let vehicleSlotIDs: [UUID] = [
        UUID(uuidString: "C0000000-0000-0000-0000-000000000001")!,
        UUID(uuidString: "C0000000-0000-0000-0000-000000000002")!,
        UUID(uuidString: "C0000000-0000-0000-0000-000000000003")!,
        UUID(uuidString: "C0000000-0000-0000-0000-000000000004")!,
        UUID(uuidString: "C0000000-0000-0000-0000-000000000005")!,
        UUID(uuidString: "C0000000-0000-0000-0000-000000000006")!,
        UUID(uuidString: "C0000000-0000-0000-0000-000000000007")!,
        UUID(uuidString: "C0000000-0000-0000-0000-000000000008")!,
    ]

    /// Reconnection backoff ladder: 1s, 2s, 4s, 8s, 16s, then capped at 30s. The shared
    /// `BLEReconnectLadder` owns it (BLE.md §6.1); this names the timing this client runs.
    static func reconnectDelay(attempt: Int) -> Duration {
        BLEReconnectLadder.reconnectDelay(attempt: attempt)
    }
}

// MARK: - DependencyKey

extension VariaRadarClient: DependencyKey {
    /// Factory with injectable transport and clock so tests can drive BLE events
    /// and control reconnect-backoff time deterministically.
    static func live(bleClient: BLEClient, clock: any Clock<Duration>) -> VariaRadarClient {
        let state = RadarClientState(bleClient: bleClient, clock: clock)
        return VariaRadarClient(
            startScanning:     { await state.startScanning() },
            stopScanning:      { await state.stopScanning() },
            connect:           { id in await state.connect(peripheralID: id) },
            disconnect:        { await state.disconnect() },
            setPairedSensor:   { id in await state.setPairedSensor(id) },
            discoveredDevices: { state.makeDiscoveredDevicesStream() },
            beginPairingScan:  { await state.beginPairingScan() },
            endPairingScan:    { await state.endPairingScan() },
            setPairingScansSuspended: { await state.setPairingScansSuspended($0) },
            setRideActive:   { await state.setRideActive($0) },
            radarTargets:    { state.makeTargetsStream() },
            connectionState: { state.makeConnectionStateStream() },
            batteryLevel:    { state.makeBatteryStream() }
        )
    }

    static let liveValue = VariaRadarClient.live(bleClient: .liveValue, clock: ContinuousClock())

    static let testValue = VariaRadarClient(
        startScanning:     { },
        stopScanning:      { },
        connect:           { _ in },
        disconnect:        { },
        setPairedSensor:   { _ in },
        discoveredDevices: { AsyncStream { $0.finish() } },
        beginPairingScan:  { },
        endPairingScan:    { },
        setPairingScansSuspended: { _ in },
        setRideActive:   { _ in },
        radarTargets:    { AsyncStream { $0.finish() } },
        connectionState: { AsyncStream { $0.finish() } },
        batteryLevel:    { AsyncStream { $0.finish() } }
    )
}

extension DependencyValues {
    var variaRadarClient: VariaRadarClient {
        get { self[VariaRadarClient.self] }
        set { self[VariaRadarClient.self] = newValue }
    }
}

// MARK: - Live implementation

/// Manages the BLE connection lifecycle for a single Varia radar peripheral,
/// including reconnection with exponential backoff on unexpected disconnect.
///
/// `@unchecked Sendable`, guarded by hand (checked for #728): `lock` guards every `var`, the frame
/// counters, `slotByWireID` and `reconnectTask` included, and `...Locked` members must be called
/// holding it. `bleClient` and `clock` are immutable Sendable `let`s.
private final class RadarClientState: @unchecked Sendable {
    private let bleClient: BLEClient
    private let clock: any Clock<Duration>

    /// Who we are currently talking to. Cleared by `disconnect()` and by `.stateChanged`
    /// so the `.disconnected` event that follows can't match and start a reconnect.
    private var targetPeripheralID: UUID?
    /// The rider's durable pairing, and the entire basis on which `.discovered` decides
    /// whether to connect. Deliberately *not* the same field as `targetPeripheralID`:
    /// ride finish calls `disconnect()`, which clears the connection identity, and a
    /// pairing that died with it would never reconnect for the next ride.
    private var pairedPeripheralID: UUID?
    private var connectionState: VariaRadarClient.ConnectionState = .disconnected
    private var batteryPercent: Int?
    private var reconnectTask: Task<Void, Never>?

    /// This connection's live mapping from wire threat ID to the stable slot UUID
    /// it was handed. Reset whenever `broadcastTargets([])` fires for a real
    /// connection loss — a wire ID recycled by the hardware after a gap must not
    /// silently inherit a departed vehicle's identity. See `resolveTargets`.
    private var slotByWireID: [UInt8: UUID] = [:]

    /// Once-a-minute liveness counters for the radar frame stream.
    ///
    /// Empty frames log at `.debug` and so never reach a collected archive (#212). Without a
    /// periodic summary a quiet radar and one that stayed connected but silently stopped
    /// sending would be indistinguishable there — a distinction the old 8 Hz `.notice` stream
    /// gave away for free.
    private var frameSummaryGate = LogSampleGate(bucketSeconds: 60)
    /// Cleared with the rest of the per-connection frame state, so each connection
    /// contributes exactly one raw frame to the persisted log.
    private var loggedFirstFrameThisConnection = false
    /// The gate admits its first call, which for a summary is one frame into a window that
    /// has not elapsed yet. Flipped once so that call only establishes the bucket.
    private var frameSummaryPrimed = false
    private var framesThisMinute = 0
    private var targetFramesThisMinute = 0
    private var unparsedFramesThisMinute = 0

    /// An ambient (dashboard) scan is running. Tracked separately from
    /// `connectionState` because a pairing scan must not move that state — see
    /// `beginPairingScan`.
    private var isScanning = false
    /// Every hardware scan call goes through this, enqueued under the lock that decided it (#586).
    private var scanCalls: ScanCallSequence
    /// How many pairing scans are open. Deliberately not folded into `isScanning`:
    /// the two answer different questions, and only their sum decides whether the
    /// radio may be released. Mirrors `BLECSCClient.pairingScanCount`.
    private var pairingScanCount = 0
    /// The app is in the background, or the ride dashboard is up (#800), so the open pairing
    /// scans are off the radio (#418).
    /// They stay counted — only the hardware request is withdrawn. Mirrors `CSCClientState`.
    private var pairingScansSuspended = false
    /// A ride is running, so a connection the Start sheet made must outlive its pairing scan
    /// (#585). Set by the feature layer. Mirrors `CSCClientState`.
    private var rideActive = false
    /// Whether an open pairing scan currently wants the radio. Must hold the lock.
    private var pairingScanWantsRadioLocked: Bool { pairingScanCount > 0 && !pairingScansSuspended }
    /// Whether anything wants a connection: an open pairing scan (suspended or not), the ambient
    /// scan, or a ride. The paired radar is connected *on its own* — on discovery, or when
    /// `setPairedSensor` finds it already seen — only while this holds (#585). Mirrors
    /// `CSCClientState.wantsConnectionsLocked`. Must hold the lock.
    private var wantsConnectionsLocked: Bool { pairingScanCount > 0 || isScanning || rideActive }

    /// Every radar seen this session. The inventory the pairing list is built from, and
    /// what lets `setPairedSensor` connect a device discovered before it was paired —
    /// CoreBluetooth won't redeliver `.discovered` for a peripheral already seen.
    private var discoveredIDs: Set<UUID> = []
    /// Peripherals that have advertised since the current scan generation began.
    ///
    /// CoreBluetooth reports a peripheral once per scan session, so "still there" can
    /// only be re-established by restarting the session — which `beginPairingScan`
    /// already does. Each restart rotates the generation: whatever failed to re-report
    /// during the one just ended is gone and leaves the list (#98 follow-up).
    private var sightedThisGeneration: Set<UUID> = []
    /// Separate from `discoveredIDs` because a nil name can't be stored in a dictionary,
    /// and an unnamed radar still needs a row.
    private var discoveredNames: [UUID: String] = [:]

    private var targetsContinuations: [Int: AsyncStream<[RadarTarget]>.Continuation] = [:]
    private var stateContinuations: [Int: AsyncStream<VariaRadarClient.ConnectionState>.Continuation] = [:]
    private var batteryContinuations: [Int: AsyncStream<Int?>.Continuation] = [:]
    private var discoveredContinuations: [Int: AsyncStream<[DiscoveredDevice]>.Continuation] = [:]
    private var nextID = 0
    private let lock = NSLock()

    init(bleClient: BLEClient, clock: any Clock<Duration>) {
        self.bleClient = bleClient
        self.clock = clock
        self.scanCalls = ScanCallSequence(bleClient: bleClient, serviceUUID: radarServiceUUID)
        startEventLoop()
    }

    // MARK: Subscriber streams

    func makeTargetsStream() -> AsyncStream<[RadarTarget]> {
        let id = lock.withLock { () -> Int in
            let current = nextID; nextID += 1; return current
        }
        let (stream, continuation) = AsyncStream<[RadarTarget]>.makeStream()
        lock.withLock { targetsContinuations[id] = continuation }
        continuation.onTermination = { [weak self] _ in
            _ = self?.lock.withLock { self?.targetsContinuations.removeValue(forKey: id) }
        }
        return stream
    }

    func makeConnectionStateStream() -> AsyncStream<VariaRadarClient.ConnectionState> {
        let id = lock.withLock { () -> Int in
            let current = nextID; nextID += 1; return current
        }
        let (stream, continuation) = AsyncStream<VariaRadarClient.ConnectionState>.makeStream()
        // Replay current state so late subscribers (the feature's .task) see truth
        // immediately. Replay and registration happen in one critical section so
        // no transition can slip between the replayed value and this continuation
        // joining the broadcast set.
        lock.withLock {
            continuation.yield(connectionState)
            stateContinuations[id] = continuation
        }
        continuation.onTermination = { [weak self] _ in
            _ = self?.lock.withLock { self?.stateContinuations.removeValue(forKey: id) }
        }
        return stream
    }

    func makeBatteryStream() -> AsyncStream<Int?> {
        let id = lock.withLock { () -> Int in
            let current = nextID; nextID += 1; return current
        }
        let (stream, continuation) = AsyncStream<Int?>.makeStream()
        // Replay for the same reason the state stream does, and more urgently: battery
        // is read once per connection, so a subscriber arriving after that read would
        // otherwise wait until the next reconnect to learn anything.
        lock.withLock {
            continuation.yield(batteryPercent)
            batteryContinuations[id] = continuation
        }
        continuation.onTermination = { [weak self] _ in
            _ = self?.lock.withLock { self?.batteryContinuations.removeValue(forKey: id) }
        }
        return stream
    }

    func makeDiscoveredDevicesStream() -> AsyncStream<[DiscoveredDevice]> {
        let id = lock.withLock { () -> Int in
            let current = nextID; nextID += 1; return current
        }
        let (stream, continuation) = AsyncStream<[DiscoveredDevice]>.makeStream()
        // Replay + register in one critical section, same as the state streams. The
        // replay matters more here: CoreBluetooth won't redeliver `.discovered` for a
        // peripheral already seen this session, so a sheet opened after discovery would
        // otherwise show an empty list until something changed.
        lock.withLock {
            continuation.yield(discoveredDevicesLocked())
            discoveredContinuations[id] = continuation
        }
        continuation.onTermination = { [weak self] _ in
            _ = self?.lock.withLock { self?.discoveredContinuations.removeValue(forKey: id) }
        }
        return stream
    }

    // MARK: Scanning

    func startScanning() async {
        // Only start a fresh scan from a cold state. Re-entering (the dashboard's
        // .task re-runs when the view re-appears, while this state object is
        // process-global) must not stomp a live connection back to .scanning.
        let call = lock.withLock { () -> Task<Void, Never>? in
            guard connectionState == .disconnected else { return nil }
            isScanning = true
            // In the acquisition that issues the start, which can land as soon as it is
            // enqueued (#586). Published after the lock, `.scanning` could overwrite the
            // `.connecting` or `.connected` of a radar that start had already found.
            _ = setConnectionStateLocked(.scanning)
            return scanCalls.enqueue(.start)
        }
        guard let call else {
            logger.notice("startScanning skipped — not in disconnected state")
            return
        }
        logConnectionState(.scanning)
        await call.value
    }

    func stopScanning() async {
        let call = lock.withLock { () -> Task<Void, Never>? in
            isScanning = false
            // `BLEClient.requestedServices` is a plain set with no per-caller refcount, so
            // dropping the radar UUID here would cancel the Sensors screen's scan too.
            return pairingScanWantsRadioLocked ? nil : scanCalls.enqueue(.stop)
        }
        guard let call else {
            logger.notice("stopScanning kept alive — \(self.pairingScanCountSnapshot) pairing scan(s) open")
            return
        }
        await call.value
    }

    // MARK: Pairing UI support (S11)

    /// Scan on behalf of the pairing UI, bypassing `startScanning`'s cold-state guard —
    /// the rider must be able to look for a radar while one is already connected.
    /// Deliberately does not touch `connectionState`, so the ride sidebar doesn't flip
    /// to "Searching" behind a settings screen.
    func beginPairingScan() async {
        let call = lock.withLock { () -> Task<Void, Never>? in
            pairingScanCount += 1
            // No scan runs while suspended — see `CSCClientState.beginPairingScan`.
            guard !pairingScansSuspended else { return nil }
            rotateDiscoveryGenerationLocked()
            // Re-issuing the scan restarts the CoreBluetooth session, so peripherals
            // already seen are re-advertised to us rather than suppressed as duplicates.
            // That is also what makes pull-to-refresh work (#98).
            return scanCalls.enqueue(.start)
        }
        guard let call else {
            logger.debug("pairing scan deferred (\(self.pairingScanCountSnapshot) open) — app in background or under the dashboard")
            return
        }
        await call.value
        logger.notice("pairing scan started (\(self.pairingScanCountSnapshot) open)")
    }

    func endPairingScan() async {
        let (call, dropped) = lock.withLock { () -> (Task<Void, Never>?, DroppedConnection?) in
            pairingScanCount = max(0, pairingScanCount - 1)
            // The last holder is gone and no ride will use what it connected (#585), the same
            // rule as `CSCClientState.endPairingScan`. Only when there is something to drop:
            // `release` publishes `.disconnected`, which must not overwrite an ambient `.scanning`.
            let hasConnection = targetPeripheralID != nil || reconnectTask != nil
            let dropped = pairingScanCount == 0 && !rideActive && hasConnection ? takeConnectionLocked() : nil
            // Suspended: the radio was already given back, or the ambient scan holds it.
            let shouldStop = pairingScanCount == 0 && !isScanning && !pairingScansSuspended
            return (shouldStop ? scanCalls.enqueue(.stop) : nil, dropped)
        }
        if let dropped {
            await release(dropped)
            logger.notice("pairing scan ended — no ride, dropped the connection")
        }
        guard let call else { return }
        await call.value
        logger.notice("pairing scan stopped")
    }

    /// Withdraw the open pairing scans from the radio, or reissue them (#418). Same
    /// decision as `CSCClientState.setPairingScansSuspended`.
    func setPairingScansSuspended(_ suspended: Bool) async {
        let change: PairingScanSuspension = lock.withLock {
            guard pairingScansSuspended != suspended else { return .none }
            pairingScansSuspended = suspended
            guard pairingScanCount > 0 else { return .none }
            if suspended { return isScanning ? .keptByAmbientScan : .stop(scanCalls.enqueue(.stop)) }
            // No rotation — see `CSCClientState.setPairingScansSuspended`.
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

    func setRideActive(_ active: Bool) async {
        let changed = lock.withLock { () -> Bool in
            defer { rideActive = active }
            return rideActive != active
        }
        if changed { logger.notice("ride \(active ? "active" : "ended", privacy: .public)") }
    }

    private var pairingScanCountSnapshot: Int { lock.withLock { pairingScanCount } }

    /// Close the current scan generation and drop whatever stopped advertising.
    ///
    /// The peripheral this client is connected to is exempt, and that exemption is the
    /// whole reason this can't just clear the inventory: **a connected peripheral stops
    /// advertising**. Sweeping it would delete the row for the very radar the rider is using.
    ///
    /// A paired-but-absent peripheral is *not* exempt — it has genuinely gone out of
    /// range, and `DeviceManagementFeature` rebuilds its row from the durable record so
    /// it stays listed and unpairable regardless.
    ///
    /// Must hold the lock.
    private func rotateDiscoveryGenerationLocked() {
        var stale = discoveredIDs.subtracting(sightedThisGeneration)
        if let targetPeripheralID { stale.remove(targetPeripheralID) }
        sightedThisGeneration = []
        guard !stale.isEmpty else { return }
        discoveredIDs.subtract(stale)
        for id in stale { discoveredNames.removeValue(forKey: id) }
        logger.notice("discovery sweep dropped \(stale.count) stale peripheral(s)")
        broadcastDiscoveredLocked()
    }

    // MARK: Connection control

    func connect(peripheralID: UUID) async {
        lock.withLock { targetPeripheralID = peripheralID }
        setConnectionState(.connecting)
        await bleClient.connect(peripheralID, radarOwnerID)
    }

    /// User-initiated disconnect: clears the target first so the resulting
    /// `.disconnected` BLE event won't match and trigger reconnection.
    func disconnect() async {
        await release(lock.withLock { takeConnectionLocked() })
        // Ride finish must not silently kill a pairing scan the Sensors screen is
        // holding open — same shared-`requestedServices` hazard as `stopScanning`.
        let call = lock.withLock { () -> Task<Void, Never>? in
            isScanning = false
            return pairingScanWantsRadioLocked ? nil : scanCalls.enqueue(.stop)
        }
        await call?.value
    }

    /// Cache the rider's durable pairing, tearing down whatever no longer matches it and
    /// connecting the new radar if it has already been seen this session.
    ///
    /// Deliberately does not start a scan. `BLEClient.connect` is a no-op for a
    /// peripheral CoreBluetooth hasn't discovered, so at launch this call only *arms*
    /// the gate; the reconnect happens on the next scan. Scanning from here would leave
    /// the radio running from launch to termination and paper over the real gap, which
    /// is state restoration plus retrieve-by-identifier (BLE.md §13, M7).
    func setPairedSensor(_ id: UUID?) async {
        // Outside the critical section below: it takes the lock.
        cancelReconnect()

        // The gate and the connection identity move together in one acquisition, so a
        // `.discovered` racing on the event-loop task sees either both old or both new
        // and can never act on an open gate with a stale target. The state broadcasts
        // and transport calls that follow are consequences, not inputs to that decision,
        // and every broadcast helper takes this same non-recursive lock anyway.
        let (toDisconnect, toConnect): (UUID?, UUID?) = lock.withLock {
            guard pairedPeripheralID != id else { return (nil, nil) }
            pairedPeripheralID = id

            // Both halves, not either/or: swapping A for B has to release A *and* pick
            // up B. Returning after the teardown would leave the rider's new radar
            // unconnected until it next advertised.
            var toDisconnect: UUID?
            if let current = targetPeripheralID, current != id {
                targetPeripheralID = nil
                toDisconnect = current
            }
            // The new radar is already in the session inventory: connect it now rather
            // than waiting for an advertisement that won't come.
            var toConnect: UUID?
            // Only while something wants a connection (#585); otherwise the pairing is cached and
            // the next scan connects it.
            if let id, targetPeripheralID == nil, discoveredIDs.contains(id), wantsConnectionsLocked {
                targetPeripheralID = id
                toConnect = id
            }
            broadcastDiscoveredLocked()
            return (toDisconnect, toConnect)
        }

        if let toDisconnect {
            setConnectionState(.disconnected)
            broadcastTargets([])   // clear stale vehicles from the sidebar
            lock.withLock { resetConnectionFrameStateLocked() }
            setBattery(nil)
            await bleClient.disconnect(toDisconnect, radarOwnerID)
        }
        if let toConnect {
            setConnectionState(.connecting)
            await bleClient.connect(toConnect, radarOwnerID)
        }
        logger.notice("paired radar → \(id?.uuidString ?? "none", privacy: .public)")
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
        // Battery is a device concern, not a radar one — the shared handshake drives
        // its own discover → read and only ever claims 0x2A19 value updates.
        if let reading = await BatteryService.handle(event, bleClient: bleClient, owns: { [weak self] id in
            self?.lock.withLock { self?.targetPeripheralID } == id
        }) {
            setBattery(reading.level)
        }

        switch event {
        case .discovered(let id, let name, _, let services):
            // Reconnect only what the rider has paired. Nothing is adopted
            // speculatively: an unknown radar is listed for the pairing UI and otherwise
            // left alone, so a stranger's Varia at a group start can never take over the
            // sidebar. The shared central may be scanning several sensor types, so
            // filter on the service first.
            guard services.contains(radarServiceUUID) else { return }
            let (verdict, firstSighting): (DiscoveryVerdict, Bool) = lock.withLock {
                // Record every radar seen, named or not — the pairing list is built from
                // this inventory, and an unnamed unit still needs a row.
                let firstSighting = discoveredIDs.insert(id).inserted
                sightedThisGeneration.insert(id)
                if let name { discoveredNames[id] = name }
                broadcastDiscoveredLocked()
                // `targetPeripheralID == nil` is load-bearing, not defensive:
                // `BLECentral.rescan` re-issues the scan for the whole requested union,
                // which restarts the CoreBluetooth session and redelivers peripherals
                // every client has already seen — HR's `.disconnected` branch triggers
                // exactly that. Claiming the target here rather than in `connect` keeps
                // the check and the claim in one acquisition, so two redeliveries can't
                // both pass it.
                guard targetPeripheralID == nil, pairedPeripheralID == id else {
                    return (.notPaired, firstSighting)
                }
                // Listed either way; connected only while something wants it (#585).
                guard wantsConnectionsLocked else { return (.nothingWantsIt, firstSighting) }
                targetPeripheralID = id
                return (.connect, firstSighting)
            }
            // Announce the gate's verdict, once per peripheral per scan session. Without
            // this an ignored radar is indistinguishable from one that never advertised:
            // before the gate existed, "connecting" was the only evidence discovery had
            // happened at all, and gating it away took the diagnostic with it.
            if firstSighting {
                logger.notice("""
                    discovered "\(name ?? "?", privacy: .public)" \(id, privacy: .public) — \
                    \(verdict.logDescription, privacy: .public)
                    """)
            }
            guard verdict == .connect else { return }
            setConnectionState(.connecting)
            await bleClient.connect(id, radarOwnerID)

        case .connected(let id):
            guard lock.withLock({ targetPeripheralID }) == id else {
                // Not our target, but possibly our connect: a ladder rung reads the target and
                // then calls `connect` after the lock is dropped, so `disconnect()` or a gate
                // change can clear the target in between and the connect lands after the
                // cancel. Releasing the "radar" owner here closes that gap whatever the
                // ordering (#558). It is a no-op for a peripheral another client owns.
                await bleClient.disconnect(id, radarOwnerID)
                return
            }
            cancelReconnect()
            setConnectionState(.connected)
            // One call for both services: didDiscoverServices reports the peripheral's
            // full service list, so a second call for 0x180F would re-fire the alert
            // characteristic's discover → notify chain.
            await bleClient.discoverServices(id, [radarServiceUUID, BatteryService.serviceUUID])

        case .servicesDiscovered(let id, let uuids):
            guard lock.withLock({ targetPeripheralID }) == id else { return }
            // Both prior guard branches (wrong peripheral, service not reported) used
            // to return silently — if the radar service UUID (#18, unvalidated) is
            // wrong, this was the only place that would ever have shown it.
            logger.notice("services discovered on \(id, privacy: .public): \(uuids.map(\.uuidString).joined(separator: ", "), privacy: .public)")
            guard uuids.contains(radarServiceUUID) else {
                logger.notice("radar service \(radarServiceUUID.uuidString, privacy: .public) not in that list — characteristic discovery never starts")
                return
            }
            // Discover everything under the service rather than filtering to the
            // assumed alert UUID (#18, unvalidated) — CoreBluetooth silently returns
            // an empty list for a filtered discovery that matches nothing, which is
            // indistinguishable from "no characteristics at all" without this.
            await bleClient.discoverCharacteristics(id, radarServiceUUID, nil)

        case .characteristicsDiscovered(let id, let serviceUUID, let uuids):
            guard lock.withLock({ targetPeripheralID }) == id,
                  serviceUUID == radarServiceUUID else { return }
            logger.notice("characteristics discovered on \(id, privacy: .public) for radar service: \(uuids.map(\.uuidString).joined(separator: ", "), privacy: .public)")
            guard uuids.contains(radarAlertUUID) else {
                logger.notice("radar alert characteristic \(radarAlertUUID.uuidString, privacy: .public) not in that list — notify never enabled")
                return
            }
            await bleClient.setNotifyValue(true, id, radarServiceUUID, radarAlertUUID)
            setConnectionState(.active)

        case .characteristicValueUpdated(let id, let charUUID, let data):
            guard lock.withLock({ targetPeripheralID }) == id,
                  charUUID == radarAlertUUID else { return }
            // Raw frame hex is the ground truth for validating the payload-layout
            // assumption in parseAlert — keep failed parses visible.
            //
            // And keep one good frame per connection visible too. `parseAlert` returns []
            // rather than nil for a frame it reads as empty, so a layout that is wrong in a
            // way that yields no threats logs no failures — and with empty frames at `.debug`
            // it would now leave nothing behind at all. One line per connection is a cheap
            // hedge on an alert characteristic whose numbering is still called out as
            // unvalidated above.
            if lock.withLock({ () -> Bool in
                guard !loggedFirstFrameThisConnection else { return false }
                loggedFirstFrameThisConnection = true
                return true
            }) {
                logger.notice("first alert frame this connection [\(data.loggableHex, privacy: .public)]")
            }
            guard let raw = VariaRadarClient.parseAlert(from: data) else {
                logger.notice("alert frame [\(data.loggableHex, privacy: .public)] → parse FAILED — layout assumption likely wrong")
                if let summary = noteFrame(hasTargets: false, parseFailed: true) {
                    logger.notice("\(summary, privacy: .public)")
                }
                return
            }
            let targets = resolveTargets(raw)
            if targets.isEmpty {
                // A radar with nothing in range still streams ~8 frames a second, and at
                // `.notice` those were 3,710 of the 4,330 entries a 9-minute ride persisted
                // (#212). `.debug` keeps them on a tethered Console stream and out of a
                // collected archive.
                //
                // What used to cost something here was the `let hex = …` hoisted above the
                // branch, which ran at every level. Interpolated instead, it is an autoclosure
                // os_log never invokes while debug is off. The explicit isEnabled check buys
                // only the OSLogMessage construction around it — small, but this is 8 Hz on
                // the CoreBluetooth callback path.
                if logger.isEnabled(type: .debug) {
                    logger.debug("alert frame [\(data.loggableHex, privacy: .public)] → 0 target(s)")
                }
            } else {
                // Deliberately ungated. At 8 Hz a vehicle closing at 16 m/s is sampled every
                // 2 m, and that resolution is what the vehicle-pass defects in #207-#209 were
                // diagnosed from. The volume is set by traffic, not by the app.
                let summary = targets
                    .map { "(\(Int($0.rangeMetres))m, \(Int($0.relativeVelocityMPS))m/s)" }
                    .joined(separator: " ")
                logger.notice("alert frame [\(data.loggableHex, privacy: .public)] → \(targets.count) target(s) \(summary, privacy: .public)")
            }
            if let summary = noteFrame(hasTargets: !targets.isEmpty) {
                logger.notice("\(summary, privacy: .public)")
            }
            broadcastTargets(targets)

        case .disconnected(let id, _):
            // Only unexpected disconnects match — user disconnect() nils the target first.
            guard lock.withLock({ targetPeripheralID }) == id else { return }
            broadcastTargets([])   // clear stale vehicles from the sidebar
            lock.withLock { resetConnectionFrameStateLocked() }
            setBattery(nil)        // re-read on reconnect rather than show a stale level
            setConnectionState(.reconnecting)
            startReconnect()

        case .stateChanged(let managerState):
            switch managerState {
            case .poweredOff, .unauthorized, .unsupported:
                // Permission denied / radio off: stand down cleanly, never crash. The
                // pairing survives — the rider didn't unpair, the radio went off — so
                // only the connection identity is cleared. CoreBluetooth has already
                // dropped the link, but `BLECentral` still lists "radar" as its owner;
                // `release` lets that go too, as every other path clearing the target
                // does (#591, CSC's equivalent in #578).
                let dropped = lock.withLock { takeConnectionLocked() }
                broadcastTargets([])
                await release(dropped)
            default:
                break
            }

        default:
            break
        }
    }

    // MARK: Reconnection

    private func startReconnect() {
        cancelReconnect()
        // On iOS the first connect() is a pending request that never times out
        // and completes whenever the peripheral reappears — that pending request,
        // not this ladder, is what usually restores the connection. Re-issuing
        // connect() is an idempotent nudge that matters when the pending request
        // was cleared (e.g. the radio cycled off and on); the PRD §9.1 ladder
        // bounds how often it is re-issued. BLECentral retains discovered
        // peripherals, so reconnect-by-UUID works without rescanning.
        let task = Task { [weak self, clock] in
            await BLEReconnectLadder.run(
                clock: clock,
                isStillReconnecting: { [weak self] in
                    self?.lock.withLock { self?.targetPeripheralID } != nil
                },
                connect: { [weak self] attempt in
                    guard let self, let id = self.lock.withLock({ self.targetPeripheralID }) else { return }
                    logger.notice("reconnect attempt \(attempt)")
                    await self.bleClient.connect(id, radarOwnerID)
                }
            )
        }
        lock.withLock { reconnectTask = task }
    }

    /// What `.discovered` decided about a radar, for its once-per-session log line.
    private enum DiscoveryVerdict {
        case connect, notPaired, nothingWantsIt

        var logDescription: String {
            switch self {
            case .connect: "paired, connecting"
            case .notPaired: "not paired, ignoring"
            case .nothingWantsIt: "paired, nothing wants a connection, ignoring"
            }
        }
    }

    /// A connection taken out of the client's state, still to be released on the transport.
    private struct DroppedConnection {
        var peripheralID: UUID?
        var ladder: Task<Void, Never>?
    }

    /// Take the connection identity and the reconnect ladder in one acquisition. Read and clear
    /// atomically: a `.disconnected` processed between a separate read and clear would still
    /// match the target and start an unwanted reconnect. Shared by `disconnect()`, the last
    /// `endPairingScan` with no ride (#585), and Bluetooth going off (#591). Must hold the lock.
    private func takeConnectionLocked() -> DroppedConnection {
        let dropped = DroppedConnection(peripheralID: targetPeripheralID, ladder: reconnectTask)
        reconnectTask = nil
        targetPeripheralID = nil
        resetConnectionFrameStateLocked()
        return dropped
    }

    /// Finish what `takeConnectionLocked` started: stop the ladder, publish `.disconnected`, and
    /// release the transport. A ladder rung already in flight is caught by `.connected`'s
    /// non-target safety net.
    private func release(_ dropped: DroppedConnection) async {
        dropped.ladder?.cancel()
        setConnectionState(.disconnected)
        // The `.disconnected` branch would clear the battery, but it can't run for this
        // connection: the target has already been cleared.
        setBattery(nil)
        if let id = dropped.peripheralID {
            await bleClient.disconnect(id, radarOwnerID)
        }
    }

    private func cancelReconnect() {
        let task = lock.withLock { () -> Task<Void, Never>? in
            let current = reconnectTask
            reconnectTask = nil
            return current
        }
        task?.cancel()
    }

    // MARK: Broadcast helpers

    private func setConnectionState(_ newState: VariaRadarClient.ConnectionState) {
        // Mutate and broadcast in one critical section so subscribers observe
        // transitions in order and replay-on-subscribe can't miss one. Yielding
        // to an AsyncStream never blocks, so holding the lock here is safe.
        if lock.withLock({ setConnectionStateLocked(newState) }) {
            logConnectionState(newState)
        }
    }

    /// Store and broadcast a state change, returning whether it changed. The caller logs it
    /// with `logConnectionState` once the lock is dropped. Must hold the lock.
    private func setConnectionStateLocked(_ newState: VariaRadarClient.ConnectionState) -> Bool {
        guard connectionState != newState else { return false }
        connectionState = newState
        for continuation in stateContinuations.values { continuation.yield(newState) }
        // `DiscoveredDevice.isConnected` is derived from this, and every transition
        // in and out of a connection runs through here.
        broadcastDiscoveredLocked()
        return true
    }

    private func logConnectionState(_ newState: VariaRadarClient.ConnectionState) {
        logger.notice("connection state → \(String(describing: newState), privacy: .public)")
    }

    /// Store and publish the battery level. Same single-critical-section discipline as
    /// `setConnectionState`, so replay-on-subscribe can never miss a change.
    private func setBattery(_ level: Int?) {
        lock.withLock {
            guard batteryPercent != level else { return }
            batteryPercent = level
            for continuation in batteryContinuations.values { continuation.yield(level) }
            // The device list carries the level too, and 0x180F answers well after the
            // connection that carried it — so without this the radar's S11 row keeps the
            // nil it was built with and never shows a battery at all. `BLECSCClient`
            // never had the bug: its level lands in the slot, and
            // `recomputeRoleStatesLocked` broadcasts from there.
            broadcastDiscoveredLocked()
        }
    }

    private func broadcastTargets(_ targets: [RadarTarget]) {
        lock.withLock {
            for continuation in targetsContinuations.values { continuation.yield(targets) }
        }
    }

    /// Resolves this packet's raw wire threats into `RadarTarget`s with a stable
    /// per-vehicle `UUID`, keyed off `wireThreatID` rather than array position —
    /// see `VariaRadarClient.parseAlert`'s doc comment for why position was wrong.
    /// A wire ID keeps the slot it was already given; a wire ID no longer present
    /// frees its slot back to the pool **starting the packet after** this one (see
    /// `reservedSlots` below); a new wire ID is handed the first slot not currently
    /// in use or just-freed. `count <= vehicleSlotIDs.count` is already enforced by
    /// `parseAlert`, so a free slot always exists for a wire ID seeing it for the
    /// first time.
    /// Frame bookkeeping scoped to one connection, cleared whenever that connection ends.
    /// A wire ID recycled by the hardware on the next ride must not inherit this ride's stale
    /// slot — see `slotByWireID`'s doc comment — and the next connection logs its own first
    /// raw frame. Must hold the lock.
    private func resetConnectionFrameStateLocked() {
        slotByWireID.removeAll()
        loggedFirstFrameThisConnection = false
    }

    /// Counts one frame toward the liveness summary, returning the line to log when the
    /// minute rolls over. Takes the lock itself rather than folding into `resolveTargets`,
    /// which never runs for a frame that failed to parse.
    private func noteFrame(hasTargets: Bool, parseFailed: Bool = false) -> String? {
        lock.withLock { () -> String? in
            framesThisMinute += 1
            if hasTargets { targetFramesThisMinute += 1 }
            if parseFailed { unparsedFramesThisMinute += 1 }
            guard frameSummaryGate.admit(uptime: ProcessInfo.processInfo.systemUptime) else {
                return nil
            }
            defer {
                framesThisMinute = 0
                targetFramesThisMinute = 0
                unparsedFramesThisMinute = 0
            }
            // "since last summary" rather than "in the last minute": every window but the
            // first is a minute wide, and the first runs from the first frame to whenever
            // the next minute boundary falls.
            guard frameSummaryPrimed else {
                frameSummaryPrimed = true
                return nil
            }
            return """
                radar \(framesThisMinute) frame(s), \(targetFramesThisMinute) with targets, \
                \(unparsedFramesThisMinute) unparsed since last summary
                """
        }
    }

    private func resolveTargets(_ raw: [VariaRadarClient.RawThreat]) -> [RadarTarget] {
        lock.withLock {
            let liveWireIDs = Set(raw.map(\.wireThreatID))
            let slotsBeforeThisPacket = Set(slotByWireID.values)
            slotByWireID = slotByWireID.filter { liveWireIDs.contains($0.key) }

            // A slot a wire id vacates in *this* packet is held back from reuse for
            // one more packet, rather than handed to a brand-new wire id in the same
            // packet — otherwise a departing vehicle's slot could pass straight to
            // an arriving one with zero tick where `RadarTarget.id` was ever absent,
            // silently merging two different vehicles' history in
            // `VehiclePassDetector` (code review, #172).
            var reservedSlots = slotsBeforeThisPacket
            reservedSlots.formUnion(slotByWireID.values)

            return raw.map { threat in
                let slot: UUID
                if let existing = slotByWireID[threat.wireThreatID] {
                    slot = existing
                } else {
                    slot = VariaRadarClient.vehicleSlotIDs.first { !reservedSlots.contains($0) }!
                    slotByWireID[threat.wireThreatID] = slot
                    reservedSlots.insert(slot)
                }
                return RadarTarget(
                    id: slot,
                    relativeVelocityMPS: threat.relativeVelocityMPS,
                    rangeMetres: threat.rangeMetres,
                    threatLevel: threat.threatLevel
                )
            }
        }
    }

    /// Every radar seen this session, paired first then the rest, each group alphabetical
    /// so the list doesn't reshuffle as advertisements arrive. Built from `discoveredIDs`,
    /// an inventory that is never pruned — and a `Set`, so without this sort the order
    /// would be nondeterministic. Must hold the lock.
    private func discoveredDevicesLocked() -> [DiscoveredDevice] {
        discoveredIDs.map { id in
            DiscoveredDevice(
                id: id,
                name: discoveredNames[id],
                kinds: [.radar],
                // A single-slot client has one role and one gate, so "holds the role"
                // and "is the paired radar" are the same question — which is what
                // `isPaired` meant here before the shape was unified (#98).
                roles: pairedPeripheralID == id ? [.radar] : [],
                // The lifecycle belongs to whoever we are actually talking to. A gated
                // radar we aren't connected to reads `.disconnected` rather than nil,
                // so the row can say so; a stranger's radar gets nil, because this
                // client tracks nothing about it.
                connectionState: targetPeripheralID == id
                    ? connectionState
                    : (pairedPeripheralID == id ? .disconnected : nil),
                // Client-scoped, so it belongs only to the peripheral it was read from.
                batteryPercent: targetPeripheralID == id ? batteryPercent : nil
            )
        }
        .sorted {
            if $0.isPaired != $1.isPaired { return $0.isPaired }
            return ($0.name ?? "").localizedCaseInsensitiveCompare($1.name ?? "") == .orderedAscending
        }
    }

    /// Fan the device list out to pairing-UI subscribers. Must hold the lock.
    private func broadcastDiscoveredLocked() {
        guard !discoveredContinuations.isEmpty else { return }
        let devices = discoveredDevicesLocked()
        for continuation in discoveredContinuations.values { continuation.yield(devices) }
    }
}
