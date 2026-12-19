import Testing
import ComposableArchitecture
@preconcurrency import CoreBluetooth
@testable import Cyclometer

private let radarServiceUUID = CBUUID(string: "6A4E3200-667B-11E3-949A-0800200C9A66")
private let radarAlertUUID   = CBUUID(string: "6A4E3203-667B-11E3-949A-0800200C9A66")
private let batteryServiceUUID = CBUUID(string: "180F")
private let batteryLevelUUID   = CBUUID(string: "2A19")

// MARK: - Payload parsing

@Suite("VariaRadarClient — alert payload parsing")
struct VariaRadarParseTests {

    @Test("Header-only payload (no threats) parses to empty array")
    func headerOnlyIsEmpty() {
        let threats = VariaRadarClient.parseAlert(from: Data([0x00]))
        #expect(threats == [])
    }

    @Test("Single vehicle at or above the danger closing speed maps to danger")
    func singleVehicleDanger() throws {
        // header, threat id 0xFF, range 25m, closing speed 36 km/h (== 10 m/s)
        let threats = try #require(VariaRadarClient.parseAlert(from: Data([0x82, 0xFF, 25, 36])))
        #expect(threats.count == 1)
        #expect(threats[0].wireThreatID == 0xFF)
        #expect(threats[0].rangeMetres == 25)
        #expect(threats[0].relativeVelocityMPS == 10)
        #expect(threats[0].threatLevel == .danger)
    }

    @Test("Closing speed below the danger threshold maps to warning, not clear")
    func belowDangerThresholdMapsToWarning() throws {
        // header, threat id 0x01, range 50m, closing speed 18 km/h (== 5 m/s)
        let threats = try #require(VariaRadarClient.parseAlert(from: Data([0x02, 0x01, 50, 18])))
        #expect(threats[0].threatLevel == .warning)
        #expect(threats[0].relativeVelocityMPS == 5)
    }

    @Test("Closing speed exactly at the danger threshold is inclusive")
    func dangerThresholdIsInclusive() throws {
        let threats = try #require(VariaRadarClient.parseAlert(from: Data([0x02, 0x01, 50, 30])))
        #expect(threats[0].threatLevel == .danger)
    }

    @Test("Eight vehicles parse, keeping each one's own wire threat ID")
    func eightVehicles() throws {
        var bytes: [UInt8] = [0x00]
        for i in 0..<8 {
            bytes.append(UInt8(i))            // threat id
            bytes.append(UInt8(10 + i * 10))  // range
            bytes.append(UInt8(20 + i))       // closing speed, km/h
        }
        let threats = try #require(VariaRadarClient.parseAlert(from: Data(bytes)))
        #expect(threats.count == 8)
        for i in 0..<8 {
            #expect(threats[i].wireThreatID == UInt8(i))
            #expect(threats[i].rangeMetres == Double(10 + i * 10))
            #expect(threats[i].relativeVelocityMPS == Double(20 + i) / 3.6)
        }
    }

    @Test("A payload not shaped 1+3n returns nil rather than truncating")
    func misalignedLengthReturnsNil() {
        // A 3-byte record needs 3 more bytes past the header; only 1 is present.
        #expect(VariaRadarClient.parseAlert(from: Data([0x00, 0x01, 30])) == nil)
    }

    @Test("More than 8 threats returns nil")
    func countTooHigh() {
        var bytes: [UInt8] = [0x00]
        bytes.append(contentsOf: Array(repeating: 0, count: 27))  // 9 threats worth
        #expect(VariaRadarClient.parseAlert(from: Data(bytes)) == nil)
    }

    @Test("Empty payload returns nil")
    func tooShort() {
        #expect(VariaRadarClient.parseAlert(from: Data()) == nil)
    }
}

// MARK: - Reconnect backoff

@Suite("VariaRadarClient — reconnect backoff")
struct VariaRadarBackoffTests {

    @Test("Backoff ladder is 1, 2, 4, 8, 16 then capped at 30 seconds")
    func backoffLadder() {
        let expected: [Duration] = [
            .seconds(1), .seconds(2), .seconds(4), .seconds(8),
            .seconds(16), .seconds(30), .seconds(30), .seconds(30),
        ]
        for (attempt, delay) in expected.enumerated() {
            #expect(VariaRadarClient.reconnectDelay(attempt: attempt) == delay)
        }
    }
}

// MARK: - Integration (controllable BLEClient + SteppedClock)

/// Every assertion here awaits a broadcast stream that never finishes, so a client that
/// fails to emit hangs rather than fails. Individual tests run in ~1s.
///
/// **This suite carried `.timeLimit(.minutes(1))` from #97 until #98.** The trait was
/// meant to turn that hang into a readable failure, and on a healthy machine it did.
/// On CI it did the opposite: `main`, `feat/97` and `feat/98` each went red with a
/// *different* arbitrary test from this suite dying at exactly 60.000s, because a
/// deadline is subject to the same contention it guards against. #117 had already
/// reached this conclusion and written it down in `PermissionsClientTests` — a stalled
/// simulator clone made `isGranted()`, a pure enum switch with no I/O, take 90s once and
/// 544s on a *passing* run. No threshold is safe against that.
///
/// Two things make removal the right call rather than a capitulation. Nothing in this
/// path can hang on the environment: `Harness` injects a hand-built `BLEClient`, so
/// CoreBluetooth and the simulator's services are absent and a hang can only mean a
/// genuine missing emission. And a per-test deadline was the wrong altitude for the
/// backstop anyway — the CI job now carries `timeout-minutes`, which bounds a real hang
/// without killing a test that was merely delayed.
///
/// The cost, stated plainly: a regression that stops an emission now hangs CI until the
/// job timeout instead of failing in a minute. Locally it surfaces in ~1s.
@Suite("VariaRadarClient — live state machine")
struct VariaRadarIntegrationTests {

    /// One log across every transport endpoint the pairing gate touches. The ordering
    /// *between* connect and disconnect is what BLE.md §5.0 is about — a separate
    /// `LockIsolated` per endpoint can only show that each was called, which is what let
    /// two ordering races through review on #67.
    private enum BLECall: Equatable, Sendable {
        case startScanning([CBUUID])
        case stopScanning([CBUUID])
        case connect(UUID)
        case disconnect(UUID, String)
    }

    /// Controllable transport: events are injected by the test; every operation
    /// is recorded. `connectCalls` is a stream so backoff tests can await each
    /// reconnect attempt deterministically.
    private struct Harness {
        let client: VariaRadarClient
        let events: AsyncStream<BLEEvent>.Continuation
        let connectCalls: AsyncStream<UUID>
        let connectCount: LockIsolated<Int>
        let scanned: LockIsolated<[[CBUUID]]>
        let notified: LockIsolated<[(Bool, CBUUID)]>
        let servicesDiscovered: LockIsolated<[[CBUUID]?]>
        let reads: LockIsolated<[CBUUID]>
        let calls: LockIsolated<[BLECall]>
        let clock: SteppedClock
        /// Arm to hold the next `stopScanning` before the transport sees it (#586).
        let scanStopGate: CallGate
        /// The services the central would be scanning for, modelled as `BLECentral` keeps
        /// them: a start adds, a stop removes, whichever lands last wins.
        let requested: LockIsolated<Set<CBUUID>>

        init() {
            let (eventStream, eventContinuation) = AsyncStream<BLEEvent>.makeStream()
            let scanStopGate = CallGate()
            let requested = LockIsolated<Set<CBUUID>>([])
            let (connectStream, connectContinuation) = AsyncStream<UUID>.makeStream()
            let connectCount = LockIsolated(0)
            let scanned = LockIsolated<[[CBUUID]]>([])
            let notified = LockIsolated<[(Bool, CBUUID)]>([])
            let servicesDiscovered = LockIsolated<[[CBUUID]?]>([])
            let reads = LockIsolated<[CBUUID]>([])
            let calls = LockIsolated<[BLECall]>([])
            let clock = SteppedClock()

            let bleClient = BLEClient(
                startScanning: { uuids in
                    scanned.withValue { $0.append(uuids) }
                    calls.withValue { $0.append(.startScanning(uuids)) }
                    requested.withValue { $0.formUnion(uuids) }
                },
                stopScanning: { uuids in
                    await scanStopGate.pass()
                    calls.withValue { $0.append(.stopScanning(uuids)) }
                    requested.withValue { $0.subtract(uuids) }
                },
                connect: { id, _ in
                    connectCount.withValue { $0 += 1 }
                    calls.withValue { $0.append(.connect(id)) }
                    connectContinuation.yield(id)
                },
                disconnect: { id, owner in
                    calls.withValue { $0.append(.disconnect(id, owner)) }
                },
                discoverServices: { _, uuids in
                    servicesDiscovered.withValue { $0.append(uuids) }
                },
                discoverCharacteristics: { _, _, _ in },
                setNotifyValue: { enabled, _, _, charUUID in
                    notified.withValue { $0.append((enabled, charUUID)) }
                },
                readValue: { _, _, charUUID in
                    reads.withValue { $0.append(charUUID) }
                },
                events: { eventStream },
                authorization: { .allowedAlways },
                requestAuthorization: { .allowedAlways }
            )

            self.client = VariaRadarClient.live(bleClient: bleClient, clock: clock)
            self.events = eventContinuation
            self.connectCalls = connectStream
            self.connectCount = connectCount
            self.scanned = scanned
            self.notified = notified
            self.servicesDiscovered = servicesDiscovered
            self.reads = reads
            self.calls = calls
            self.clock = clock
            self.scanStopGate = scanStopGate
            self.requested = requested
        }

        /// Tell the client this radar is paired, the way `AppFeature` does at launch.
        func pair(_ id: UUID?) async {
            await client.setPairedSensor(id)
        }

        /// Wait until the device list satisfies `predicate`, and return it.
        ///
        /// Events are handled on the client's own task, so yielding one and reading the
        /// list on the next line is a race. Tests that assert on connection state get a
        /// sync point for free from the state stream; device-list assertions need this.
        func devices(
            matching predicate: @Sendable ([DiscoveredDevice]) -> Bool
        ) async -> [DiscoveredDevice] {
            for await list in client.discoveredDevices() where predicate(list) { return list }
            return []
        }
    }

    @Test("Discovery sequence drives state machine to active and enables notifications")
    func discoveryToActive() async {
        let harness = Harness()
        let peripheralID = UUID()

        var states = harness.client.connectionState().makeAsyncIterator()
        #expect(await states.next() == .disconnected)  // replayed current state

        await harness.pair(peripheralID)
        await harness.client.startScanning()
        #expect(await states.next() == .scanning)
        #expect(harness.scanned.value == [[radarServiceUUID]])

        harness.events.yield(.discovered(
            id: peripheralID, name: "Varia RTL515", rssi: -60, services: [radarServiceUUID]
        ))
        #expect(await states.next() == .connecting)

        harness.events.yield(.connected(id: peripheralID))
        #expect(await states.next() == .connected)

        harness.events.yield(.servicesDiscovered(peripheralID: peripheralID, serviceUUIDs: [radarServiceUUID]))
        harness.events.yield(.characteristicsDiscovered(
            peripheralID: peripheralID, serviceUUID: radarServiceUUID, characteristicUUIDs: [radarAlertUUID]
        ))
        #expect(await states.next() == .active)

        // Event loop is sequential: by the time .active was broadcast, all
        // earlier transport calls have completed.
        #expect(harness.connectCount.value == 1)
        #expect(harness.notified.value.count == 1)
        #expect(harness.notified.value[0].0 == true)
        #expect(harness.notified.value[0].1 == radarAlertUUID)
    }

    @Test("Connecting discovers the battery service alongside the radar service")
    func connectDiscoversBatteryService() async {
        let harness = Harness()
        let peripheralID = UUID()

        var states = harness.client.connectionState().makeAsyncIterator()
        _ = await states.next()  // .disconnected
        await harness.client.connect(peripheralID)
        _ = await states.next()  // .connecting

        harness.events.yield(.connected(id: peripheralID))
        #expect(await states.next() == .connected)

        // One call carrying both. A second call for 0x180F would re-emit the full
        // service list and re-fire the alert characteristic's discover → notify chain.
        // The `.connected` state lands before that call is made, so it has to be
        // waited for rather than read on the next line.
        await expectEventually { harness.servicesDiscovered.value.count == 1 }
        #expect(harness.servicesDiscovered.value.first??.contains(radarServiceUUID) == true)
        #expect(harness.servicesDiscovered.value.first??.contains(batteryServiceUUID) == true)
    }

    @Test("Battery level is read on connect and published, then cleared on disconnect")
    func batteryLevelReadAndCleared() async {
        let harness = Harness()
        let peripheralID = UUID()

        var states = harness.client.connectionState().makeAsyncIterator()
        _ = await states.next()  // .disconnected
        await harness.client.connect(peripheralID)
        _ = await states.next()  // .connecting

        var battery = harness.client.batteryLevel().makeAsyncIterator()
        #expect(await battery.next() == Int?.none)  // replayed: nothing read yet

        harness.events.yield(.connected(id: peripheralID))
        _ = await states.next()  // .connected — the handshake below follows it
        harness.events.yield(.servicesDiscovered(
            peripheralID: peripheralID, serviceUUIDs: [radarServiceUUID, batteryServiceUUID]
        ))
        harness.events.yield(.characteristicsDiscovered(
            peripheralID: peripheralID, serviceUUID: batteryServiceUUID,
            characteristicUUIDs: [batteryLevelUUID]
        ))
        // Stands in for the peripheral answering the read.
        harness.events.yield(.characteristicValueUpdated(
            peripheralID: peripheralID, characteristicUUID: batteryLevelUUID, value: Data([0x52])
        ))

        #expect(await battery.next() == 82)
        #expect(harness.reads.value == [batteryLevelUUID])

        // A stale level next to a reconnecting radar would read as current.
        harness.events.yield(.disconnected(id: peripheralID, error: nil))
        #expect(await battery.next() == Int?.none)
    }

    /// The S11 row reads its level from `DiscoveredDevice.batteryPercent`, and 0x180F
    /// answers well *after* the connection that carried it. Telling only the
    /// `batteryLevel()` subscribers left that row holding the nil it was built with, so
    /// a paired radar never showed a battery at all.
    @Test("A battery reading refreshes the discovered device list, not just the level stream")
    func batteryReadRefreshesTheDeviceList() async {
        let harness = Harness()
        let peripheralID = UUID()

        await harness.client.setPairedSensor(peripheralID)
        await harness.client.beginPairingScan()   // the Sensors list, which wants connections (#585)
        harness.events.yield(.discovered(
            id: peripheralID, name: "Varia RTL515", rssi: -50, services: [radarServiceUUID]
        ))
        let before = await harness.devices { $0.count == 1 }
        #expect(before.first?.batteryPercent == nil)

        harness.events.yield(.connected(id: peripheralID))
        harness.events.yield(.servicesDiscovered(
            peripheralID: peripheralID, serviceUUIDs: [radarServiceUUID, batteryServiceUUID]
        ))
        harness.events.yield(.characteristicsDiscovered(
            peripheralID: peripheralID, serviceUUID: batteryServiceUUID,
            characteristicUUIDs: [batteryLevelUUID]
        ))
        harness.events.yield(.characteristicValueUpdated(
            peripheralID: peripheralID, characteristicUUID: batteryLevelUUID, value: Data([0x52])
        ))

        // The list has to be re-sent for the row to learn the level; without that
        // broadcast this waits forever, which is the failure.
        let after = await harness.devices { $0.first?.batteryPercent != nil }
        #expect(after.first?.batteryPercent == 82)
    }

    /// Battery is read once per connection, so a subscriber that arrives afterwards —
    /// the Start sheet's `.task`, typically — only learns anything by replay.
    @Test("A late battery subscriber gets the current level replayed")
    func batteryReplaysForLateSubscriber() async {
        let harness = Harness()
        let peripheralID = UUID()

        var states = harness.client.connectionState().makeAsyncIterator()
        _ = await states.next()
        await harness.client.connect(peripheralID)
        _ = await states.next()

        var early = harness.client.batteryLevel().makeAsyncIterator()
        _ = await early.next()

        harness.events.yield(.characteristicValueUpdated(
            peripheralID: peripheralID, characteristicUUID: batteryLevelUUID, value: Data([0x2A])
        ))
        #expect(await early.next() == 42)   // sync point: the reading has landed

        var late = harness.client.batteryLevel().makeAsyncIterator()
        #expect(await late.next() == 42)
    }

    /// Same asymmetry as the HR client: `disconnect()` clears the target, so the
    /// `.disconnected` branch that would clear the level can no longer match.
    @Test("User disconnect clears the battery level for later subscribers")
    func userDisconnectClearsReplayedBattery() async {
        let harness = Harness()
        let peripheralID = UUID()

        var states = harness.client.connectionState().makeAsyncIterator()
        _ = await states.next()
        await harness.client.connect(peripheralID)
        _ = await states.next()

        var battery = harness.client.batteryLevel().makeAsyncIterator()
        _ = await battery.next()
        harness.events.yield(.characteristicValueUpdated(
            peripheralID: peripheralID, characteristicUUID: batteryLevelUUID, value: Data([0x52])
        ))
        #expect(await battery.next() == 82)   // sync point

        await harness.client.disconnect()
        harness.events.yield(.disconnected(id: peripheralID, error: nil))

        var late = harness.client.batteryLevel().makeAsyncIterator()
        #expect(await late.next() == Int?.none)
    }

    @Test("Alert notification yields parsed targets; malformed payloads are dropped")
    func notificationYieldsTargets() async {
        let harness = Harness()
        let peripheralID = UUID()

        var states = harness.client.connectionState().makeAsyncIterator()
        _ = await states.next()
        await harness.client.connect(peripheralID)
        _ = await states.next()  // .connecting

        var targets = harness.client.radarTargets().makeAsyncIterator()

        // Malformed first (dropped — no emission), then a valid 2-vehicle payload.
        harness.events.yield(.characteristicValueUpdated(
            peripheralID: peripheralID, characteristicUUID: radarAlertUUID, value: Data([0x00, 0x01])
        ))
        harness.events.yield(.characteristicValueUpdated(
            peripheralID: peripheralID, characteristicUUID: radarAlertUUID,
            value: Data([0x00, 0xFF, 20, 36, 0xFE, 80, 10])
        ))

        let received = await targets.next()
        #expect(received?.count == 2)
        #expect(received?[0].rangeMetres == 20)
        #expect(received?[0].threatLevel == .danger)
        #expect(received?[1].rangeMetres == 80)
        #expect(received?[1].threatLevel == .warning)
    }

    /// The reported bug: the nearest vehicle passes the rider and drops off the
    /// list, and the previously-second vehicle becomes nearest. Identity used to
    /// be assigned by array position (`vehicleSlotIDs[i]`), so the glyph that had
    /// been tracking the departed vehicle was reassigned to the new nearest one —
    /// visibly animating from the old vehicle's position to the new one's, even
    /// though they are two different cars. Identity must instead follow each
    /// vehicle's own wire threat ID, so a departed vehicle's glyph simply
    /// disappears and the surviving vehicle keeps its own identity throughout.
    @Test("A departing lead vehicle's slot is not inherited by the new nearest vehicle")
    func departingVehicleDoesNotHandOffItsSlotToTheSurvivor() async {
        let harness = Harness()
        let peripheralID = UUID()

        var states = harness.client.connectionState().makeAsyncIterator()
        _ = await states.next()
        await harness.client.connect(peripheralID)
        _ = await states.next()  // .connecting

        var targets = harness.client.radarTargets().makeAsyncIterator()

        // Wire threat 5 (lead, about to pass) and wire threat 9 (trailing).
        harness.events.yield(.characteristicValueUpdated(
            peripheralID: peripheralID, characteristicUUID: radarAlertUUID,
            value: Data([0x00, 5, 8, 20, 9, 60, 10])
        ))
        let firstFrame = await targets.next()
        let leadID = firstFrame?.first { $0.rangeMetres == 8 }?.id
        let trailingID = firstFrame?.first { $0.rangeMetres == 60 }?.id
        #expect(leadID != nil)
        #expect(trailingID != nil)
        #expect(leadID != trailingID)

        // The lead vehicle (wire threat 5) has passed and is no longer reported;
        // the trailing vehicle (wire threat 9) is now the sole, nearest vehicle.
        harness.events.yield(.characteristicValueUpdated(
            peripheralID: peripheralID, characteristicUUID: radarAlertUUID,
            value: Data([0x00, 9, 12, 10])
        ))
        let secondFrame = await targets.next()
        #expect(secondFrame?.count == 1)
        // The survivor keeps its own identity — it does not inherit the departed
        // vehicle's slot just because it now ranks first.
        #expect(secondFrame?.first?.id == trailingID)
        #expect(secondFrame?.first?.id != leadID)

        // A brand-new vehicle (wire threat 12) can reuse the now-freed slot that
        // belonged to wire threat 5 — recycling a slot is fine; handing it to an
        // already-tracked different vehicle is the bug.
        harness.events.yield(.characteristicValueUpdated(
            peripheralID: peripheralID, characteristicUUID: radarAlertUUID,
            value: Data([0x00, 9, 5, 10, 12, 90, 8])
        ))
        let thirdFrame = await targets.next()
        let newTrailingID = thirdFrame?.first { $0.rangeMetres == 5 }?.id
        let newVehicleID = thirdFrame?.first { $0.rangeMetres == 90 }?.id
        #expect(newTrailingID == trailingID)   // wire threat 9 is still tracked continuously
        #expect(newVehicleID == leadID)        // recycled the slot wire threat 5 freed
    }

    @Test("Unexpected disconnect clears targets, enters reconnecting, retries on backoff ladder")
    func unexpectedDisconnectReconnects() async {
        let harness = Harness()
        let peripheralID = UUID()

        var states = harness.client.connectionState().makeAsyncIterator()
        _ = await states.next()  // .disconnected
        await harness.client.connect(peripheralID)
        _ = await states.next()  // .connecting

        var targets = harness.client.radarTargets().makeAsyncIterator()
        var connects = harness.connectCalls.makeAsyncIterator()
        _ = await connects.next()  // initial connect from connect()

        harness.events.yield(.disconnected(id: peripheralID, error: nil))
        #expect(await targets.next() == [])               // stale vehicles cleared
        #expect(await states.next() == .reconnecting)

        #expect(await harness.clock.advanceToNextSleep() == .seconds(1))
        #expect(await connects.next() == peripheralID)    // attempt 1 after 1s
        #expect(await harness.clock.advanceToNextSleep() == .seconds(2))
        #expect(await connects.next() == peripheralID)    // attempt 2 after 2s
        #expect(await harness.clock.advanceToNextSleep() == .seconds(4))
        #expect(await connects.next() == peripheralID)    // attempt 3 after 4s

        // Reconnection succeeds — backoff task is cancelled before `.connected` is
        // published, so nothing is left sleeping.
        harness.events.yield(.connected(id: peripheralID))
        #expect(await states.next() == .connected)
        #expect(harness.clock.isIdle)
    }

    @Test("User-initiated disconnect does not trigger reconnection")
    func userDisconnectNoReconnect() async {
        let harness = Harness()
        let peripheralID = UUID()

        var states = harness.client.connectionState().makeAsyncIterator()
        _ = await states.next()
        await harness.client.connect(peripheralID)
        _ = await states.next()  // .connecting

        await harness.client.disconnect()
        #expect(await states.next() == .disconnected)

        // The BLE disconnect event arrives afterwards — target was cleared, so no match.
        harness.events.yield(.disconnected(id: peripheralID, error: nil))
        let countBefore = harness.connectCount.value
        await harness.clock.advance(by: .seconds(120))
        await Task.yield()
        #expect(harness.connectCount.value == countBefore)
    }

    /// A ladder rung reads the target and calls `connect` once the lock is dropped, so a
    /// `disconnect()` in between leaves that connect landing after the cancel (#558).
    /// Whatever placed it, a link that completes for a radar this client no longer
    /// targets must have its "radar" owner released, or it stays up with nothing reading it.
    @Test("A connect that completes for a radar no longer targeted is let go")
    func strayConnectIsLetGo() async {
        let harness = Harness()
        let peripheralID = UUID()

        var states = harness.client.connectionState().makeAsyncIterator()
        _ = await states.next()  // .disconnected
        await harness.client.connect(peripheralID)
        _ = await states.next()  // .connecting
        await harness.client.disconnect()
        #expect(await states.next() == .disconnected)

        harness.events.yield(.connected(id: peripheralID))
        // Events are handled in order: once a later discovery is listed, the `.connected`
        // handler has finished, transport calls included.
        let marker = UUID()
        harness.events.yield(.discovered(id: marker, name: nil, rssi: -90, services: [radarServiceUUID]))
        _ = await harness.devices { $0.contains { $0.id == marker } }

        let disconnects = harness.calls.value.filter {
            if case .disconnect = $0 { return true } else { return false }
        }
        #expect(disconnects == [.disconnect(peripheralID, "radar"), .disconnect(peripheralID, "radar")])
        #expect(harness.servicesDiscovered.value.isEmpty)
    }

    @Test("Discovery of a non-radar peripheral is ignored")
    func nonRadarDiscoveryIgnored() async {
        let harness = Harness()
        let hrStrapID = UUID()
        let radarID = UUID()
        let hrServiceUUID = CBUUID(string: "180D")

        var states = harness.client.connectionState().makeAsyncIterator()
        _ = await states.next()  // .disconnected
        await harness.pair(radarID)
        await harness.client.startScanning()
        _ = await states.next()  // .scanning

        var connects = harness.connectCalls.makeAsyncIterator()

        // An HR strap discovered on the shared central must not be claimed.
        harness.events.yield(.discovered(
            id: hrStrapID, name: "Polar H10", rssi: -50, services: [hrServiceUUID]
        ))
        harness.events.yield(.discovered(
            id: radarID, name: "Varia RTL515", rssi: -60, services: [radarServiceUUID]
        ))

        #expect(await states.next() == .connecting)
        #expect(await connects.next() == radarID)   // first connect is the radar, not the strap
        #expect(harness.connectCount.value == 1)
    }

    @Test("startScanning while connected does not regress connection state")
    func startScanningWhileActiveKeepsState() async {
        let harness = Harness()
        let peripheralID = UUID()

        var states = harness.client.connectionState().makeAsyncIterator()
        _ = await states.next()  // .disconnected
        await harness.pair(peripheralID)
        await harness.client.startScanning()
        _ = await states.next()  // .scanning

        harness.events.yield(.discovered(
            id: peripheralID, name: "Varia RTL515", rssi: -60, services: [radarServiceUUID]
        ))
        _ = await states.next()  // .connecting
        harness.events.yield(.connected(id: peripheralID))
        _ = await states.next()  // .connected
        harness.events.yield(.servicesDiscovered(peripheralID: peripheralID, serviceUUIDs: [radarServiceUUID]))
        harness.events.yield(.characteristicsDiscovered(
            peripheralID: peripheralID, serviceUUID: radarServiceUUID, characteristicUUIDs: [radarAlertUUID]
        ))
        #expect(await states.next() == .active)

        // Re-entry (dashboard .task re-running on view re-appear) must be a no-op.
        let scansBefore = harness.scanned.value.count
        await harness.client.startScanning()
        #expect(harness.scanned.value.count == scansBefore)

        // A fresh subscriber replays the true state, not a stomped .scanning.
        var freshStates = harness.client.connectionState().makeAsyncIterator()
        #expect(await freshStates.next() == .active)
    }

    @Test("Bluetooth permission denied stands down without crashing")
    func permissionDenied() async {
        let harness = Harness()
        let peripheralID = UUID()

        var states = harness.client.connectionState().makeAsyncIterator()
        _ = await states.next()
        await harness.client.connect(peripheralID)
        _ = await states.next()  // .connecting

        harness.events.yield(.stateChanged(.unauthorized))
        #expect(await states.next() == .disconnected)

        // Scanning after denial is a no-op at the transport layer; client must not crash.
        await harness.client.startScanning()
        #expect(await states.next() == .scanning)
    }

    // MARK: Paired-record gate (#97)

    @Test("Two unpaired radars in range: neither is connected, both are listed")
    func unpairedRadarsAreListedButNotConnected() async {
        let harness = Harness()
        let strangerA = UUID()
        let strangerB = UUID()

        await harness.client.startScanning()
        harness.events.yield(.discovered(
            id: strangerA, name: "Varia A", rssi: -50, services: [radarServiceUUID]
        ))
        harness.events.yield(.discovered(
            id: strangerB, name: "Varia B", rssi: -70, services: [radarServiceUUID]
        ))

        let listed = await harness.devices { $0.count == 2 }   // sync point
        #expect(listed.allSatisfy { !$0.isPaired && !$0.isConnected })
        #expect(listed.map(\.name) == ["Varia A", "Varia B"])
        #expect(harness.connectCount.value == 0)

        // Nothing was adopted, so the client is still looking.
        var states = harness.client.connectionState().makeAsyncIterator()
        #expect(await states.next() == .scanning)
    }

    @Test("With one radar paired, a stranger advertising alongside it is listed but not connected")
    func onlyThePairedRadarIsConnected() async {
        let harness = Harness()
        let paired = UUID()
        let stranger = UUID()

        var states = harness.client.connectionState().makeAsyncIterator()
        _ = await states.next()  // .disconnected
        await harness.pair(paired)
        await harness.client.startScanning()
        _ = await states.next()  // .scanning

        // The stranger advertises first — under the old rule it would have been adopted.
        harness.events.yield(.discovered(
            id: stranger, name: "Someone else's Varia", rssi: -40, services: [radarServiceUUID]
        ))
        harness.events.yield(.discovered(
            id: paired, name: "My Varia", rssi: -80, services: [radarServiceUUID]
        ))

        #expect(await states.next() == .connecting)
        await expectEventually { harness.calls.value.contains(.connect(paired)) }
        #expect(!harness.calls.value.contains(.connect(stranger)))
        #expect(harness.connectCount.value == 1)

        let listed = await harness.devices { $0.count == 2 }
        #expect(listed.first { $0.id == paired }?.isPaired == true)
        #expect(listed.first { $0.id == stranger }?.isPaired == false)
        // Paired sorts first regardless of advertisement order or name.
        #expect(listed.first?.id == paired)
    }

    @Test("Unpairing disconnects, and the next advertisement does not reconnect")
    func unpairDisconnectsAndDoesNotReadopt() async {
        let harness = Harness()
        let peripheralID = UUID()

        var states = harness.client.connectionState().makeAsyncIterator()
        _ = await states.next()  // .disconnected
        await harness.pair(peripheralID)
        await harness.client.startScanning()
        _ = await states.next()  // .scanning

        harness.events.yield(.discovered(
            id: peripheralID, name: "Varia RTL515", rssi: -60, services: [radarServiceUUID]
        ))
        _ = await states.next()  // .connecting
        harness.events.yield(.connected(id: peripheralID))
        #expect(await states.next() == .connected)

        await harness.pair(nil)
        #expect(await states.next() == .disconnected)

        // One interleaved log, not one spy per endpoint: the point is that nothing
        // reconnects *after* the teardown, which separate counters cannot show.
        #expect(harness.calls.value == [
            .startScanning([radarServiceUUID]),
            .connect(peripheralID),
            .disconnect(peripheralID, "radar"),
        ])

        harness.events.yield(.discovered(
            id: peripheralID, name: "Varia RTL515", rssi: -60, services: [radarServiceUUID]
        ))
        harness.events.yield(.discovered(
            id: peripheralID, name: "Varia RTL515", rssi: -55, services: [radarServiceUUID]
        ))
        _ = await harness.devices { $0.contains { !$0.isPaired } }   // sync point
        #expect(harness.calls.value.filter { $0 == .connect(peripheralID) }.count == 1)

        // The backoff ladder must not resurrect it either.
        await harness.clock.advance(by: .seconds(120))
        await Task.yield()
        #expect(harness.connectCount.value == 1)
    }

    /// CoreBluetooth won't redeliver `.discovered` for a peripheral already seen this
    /// session, so without this path S11's Pair button does nothing until the radar
    /// next advertises.
    @Test("Pairing a radar already seen this session connects it without a new advertisement")
    func pairingConnectsARadarAlreadySeen() async {
        let harness = Harness()
        let peripheralID = UUID()

        var states = harness.client.connectionState().makeAsyncIterator()
        _ = await states.next()  // .disconnected
        await harness.client.startScanning()
        _ = await states.next()  // .scanning

        harness.events.yield(.discovered(
            id: peripheralID, name: "Varia RTL515", rssi: -60, services: [radarServiceUUID]
        ))
        _ = await harness.devices { $0.count == 1 }   // sync point: seen, not connected
        #expect(harness.connectCount.value == 0)

        await harness.pair(peripheralID)
        #expect(await states.next() == .connecting)
        // Waited for, not sampled: `.connecting` is a sync point for the *state*, not for
        // the `connect` the client issues alongside it, so the tail of `calls` may not hold
        // it yet. `contains` rather than `.last` for the same reason as the pairing-scan
        // tests below — `connectCount == 0` above is what makes its arrival a real
        // transition, and nothing here cares what the client does after it.
        await expectEventually { harness.calls.value.contains(.connect(peripheralID)) }
    }

    @Test("Switching the gate tears the old radar down before connecting the new one")
    func switchingTheGateTearsDownFirst() async {
        let harness = Harness()
        let first = UUID()
        let second = UUID()

        var states = harness.client.connectionState().makeAsyncIterator()
        _ = await states.next()  // .disconnected
        await harness.pair(first)
        await harness.client.startScanning()
        _ = await states.next()  // .scanning

        harness.events.yield(.discovered(id: first, name: "A", rssi: -60, services: [radarServiceUUID]))
        _ = await states.next()  // .connecting
        harness.events.yield(.connected(id: first))
        #expect(await states.next() == .connected)

        // The replacement has been seen, so the switch both disconnects and connects.
        harness.events.yield(.discovered(id: second, name: "B", rssi: -60, services: [radarServiceUUID]))
        _ = await harness.devices { $0.count == 2 }

        await harness.pair(second)
        #expect(await states.next() == .disconnected)
        #expect(await states.next() == .connecting)

        let tail = harness.calls.value.suffix(2)
        #expect(Array(tail) == [.disconnect(first, "radar"), .connect(second)])
    }

    /// Ride finish calls `disconnect()`. If that cleared the pairing too, the radar
    /// would need re-pairing before every ride.
    @Test("Ride-finish disconnect keeps the pairing")
    func rideFinishDisconnectKeepsThePairing() async {
        let harness = Harness()
        let peripheralID = UUID()

        var states = harness.client.connectionState().makeAsyncIterator()
        _ = await states.next()  // .disconnected
        await harness.pair(peripheralID)
        await harness.client.startScanning()
        _ = await states.next()  // .scanning

        harness.events.yield(.discovered(
            id: peripheralID, name: "Varia RTL515", rssi: -60, services: [radarServiceUUID]
        ))
        _ = await states.next()  // .connecting
        harness.events.yield(.connected(id: peripheralID))
        _ = await states.next()  // .connected

        await harness.client.disconnect()
        #expect(await states.next() == .disconnected)

        // Next ride.
        await harness.client.startScanning()
        _ = await states.next()  // .scanning
        harness.events.yield(.discovered(
            id: peripheralID, name: "Varia RTL515", rssi: -60, services: [radarServiceUUID]
        ))
        #expect(await states.next() == .connecting)
        await expectEventually { harness.connectCount.value == 2 }
    }

    /// The rider didn't unpair — the radio went off.
    @Test("Standing down for a permission denial keeps the pairing")
    func permissionDenialKeepsThePairing() async {
        let harness = Harness()
        let peripheralID = UUID()

        var states = harness.client.connectionState().makeAsyncIterator()
        _ = await states.next()  // .disconnected
        await harness.pair(peripheralID)
        await harness.client.connect(peripheralID)
        _ = await states.next()  // .connecting

        harness.events.yield(.stateChanged(.unauthorized))
        #expect(await states.next() == .disconnected)

        await harness.client.startScanning()
        _ = await states.next()  // .scanning
        harness.events.yield(.discovered(
            id: peripheralID, name: "Varia RTL515", rssi: -60, services: [radarServiceUUID]
        ))
        #expect(await states.next() == .connecting)
    }

    /// CoreBluetooth drops the link itself when the radio goes off, but `BLECentral` keeps
    /// "radar" listed as the peripheral's owner until the client releases it (#591).
    @Test("Bluetooth turning off releases the radar's owner, and the radar reconnects when it returns")
    func bluetoothOffReleasesTheOwner() async {
        let harness = Harness()
        let id = UUID()

        var states = harness.client.connectionState().makeAsyncIterator()
        _ = await states.next()  // .disconnected
        var connects = harness.connectCalls.makeAsyncIterator()
        await harness.pair(id)
        await harness.client.startScanning()
        _ = await states.next()  // .scanning
        harness.events.yield(.discovered(id: id, name: "Varia RTL515", rssi: -60, services: [radarServiceUUID]))
        _ = await states.next()  // .connecting
        #expect(await connects.next() == id)
        harness.events.yield(.connected(id: id))
        _ = await states.next()  // .connected

        harness.events.yield(.stateChanged(.poweredOff))
        #expect(await states.next() == .disconnected)
        // `release` publishes the state before it calls the transport.
        await settle(harness)
        #expect(disconnects(harness) == [.disconnect(id, "radar")])
        // The ride's scan stays requested, so `BLECentral` has something to re-issue on power-on.
        #expect(harness.requested.value.contains(radarServiceUUID))

        // The radio returns: `BLECentral` re-issues the ride's scan and the radar re-advertises.
        harness.events.yield(.stateChanged(.poweredOn))
        harness.events.yield(.discovered(id: id, name: "Varia RTL515", rssi: -60, services: [radarServiceUUID]))
        #expect(await states.next() == .connecting)
        #expect(await connects.next() == id)
    }

    @Test("A late discovery subscriber gets the current device list replayed")
    func discoveredDevicesReplaysForALateSubscriber() async {
        let harness = Harness()
        let peripheralID = UUID()

        await harness.client.startScanning()
        harness.events.yield(.discovered(
            id: peripheralID, name: "Varia RTL515", rssi: -60, services: [radarServiceUUID]
        ))
        _ = await harness.devices { $0.count == 1 }   // sync point

        var late = harness.client.discoveredDevices().makeAsyncIterator()
        let replayed = await late.next()
        #expect(replayed?.map(\.id) == [peripheralID])
        #expect(replayed?.first?.name == "Varia RTL515")
    }
    // MARK: - Pairing scan (S11, #98)

    /// The Sensors screen holds one pairing scan open per client. Radar's ambient
    /// `startScanning` refuses once anything is connected — deliberately, so a
    /// re-entered dashboard `.task` can't stomp a live connection back to `.scanning`
    /// — which is exactly the guard a pairing scan has to get past.
    @Test("Pairing scan runs even with a radar already connected")
    func pairingScanBypassesColdStateGuard() async {
        let harness = Harness()
        let id = UUID()
        var states = harness.client.connectionState().makeAsyncIterator()
        #expect(await states.next() == .disconnected)

        await harness.pair(id)
        await harness.client.startScanning()
        #expect(await states.next() == .scanning)
        harness.events.yield(.discovered(id: id, name: "Varia", rssi: -60, services: [radarServiceUUID]))
        #expect(await states.next() == .connecting)
        harness.events.yield(.connected(id: id))
        #expect(await states.next() == .connected)

        harness.scanned.withValue { $0.removeAll() }
        await harness.client.startScanning()
        #expect(harness.scanned.value.isEmpty)   // ambient guard holds

        await harness.client.beginPairingScan()
        #expect(harness.scanned.value == [[radarServiceUUID]])
    }

    @Test("A pairing scan does not move the radar's connection state")
    func pairingScanDoesNotAffectConnectionState() async {
        let harness = Harness()
        let id = UUID()
        var states = harness.client.connectionState().makeAsyncIterator()
        #expect(await states.next() == .disconnected)

        await harness.pair(id)
        await harness.client.beginPairingScan()
        harness.events.yield(.discovered(id: id, name: "Varia", rssi: -60, services: [radarServiceUUID]))

        // `.connecting` because the gate admitted it — never `.scanning`, which would
        // read as "Searching" on the ride sidebar behind a settings screen.
        #expect(await states.next() == .connecting)
    }

    @Test("Ending a pairing scan leaves the ambient dashboard scan running")
    func endPairingScanRespectsAmbientScan() async {
        let harness = Harness()
        await harness.client.startScanning()      // ambient, from a cold state
        await harness.client.beginPairingScan()

        await harness.client.endPairingScan()
        #expect(!harness.calls.value.contains(.stopScanning([radarServiceUUID])))

        // ...and the ambient stop is likewise deferred while a pairing scan is open.
        await harness.client.beginPairingScan()
        await harness.client.stopScanning()
        #expect(!harness.calls.value.contains(.stopScanning([radarServiceUUID])))

        await harness.client.endPairingScan()
        // `contains`, not `.last`: the assertion above proves the stop had not happened yet,
        // so its arrival is a real transition — while `.last` also asserts that nothing else
        // the client does asynchronously lands afterwards, which is not what this is about.
        #expect(harness.calls.value.contains(.stopScanning([radarServiceUUID])))
    }

    /// The one that bites. `BLEClient.requestedServices` is a plain set with no
    /// per-caller refcount, so ride finish releasing the radar UUID would silently
    /// blind an open Sensors screen.
    @Test("Finishing a ride does not kill an open pairing scan")
    func disconnectRespectsPairingScan() async {
        let harness = Harness()
        let id = UUID()
        await harness.pair(id)
        await harness.client.startScanning()
        harness.events.yield(.discovered(id: id, name: "Varia", rssi: -60, services: [radarServiceUUID]))
        _ = await harness.devices { $0.contains { $0.id == id } }
        // The device list is broadcast from the `.discovered` handler *before* it awaits
        // `connect`, so the list appearing does not mean the connect has been issued. Left
        // in flight it lands after `endPairingScan`. `BLEHRClientTests` drains it here for
        // exactly this reason (#219); the radar twin never got the same treatment, and that
        // is what failed CI on #225.
        await expectEventually { harness.calls.value.contains(.connect(id)) }

        await harness.client.beginPairingScan()
        await harness.client.disconnect()
        #expect(!harness.calls.value.contains(.stopScanning([radarServiceUUID])))

        await harness.client.endPairingScan()
        // Same reason as above, and here it is not hypothetical: `pair` + `.discovered` sets
        // a fire-and-forget auto-connect going, and `devices { ... }` syncs on the device
        // reaching state, not on the connect that follows it. Under load that `.connect`
        // lands after this stop and `.last` reads it instead (CI on #225, twice).
        #expect(harness.calls.value.contains(.stopScanning([radarServiceUUID])))
    }

    /// Start sheet → Start, in the bad order (#586) — `BLECSCClientTests` has the full story. The
    /// sheet's last `endPairingScan` decides to stop; the ride's `startScanning` decides to start
    /// before that stop has landed. The start must not land first.
    @Test("A pairing scan's stop still in flight can't drop the ride's scan")
    func pairingScanStopInFlightKeepsRideScan() async {
        let harness = Harness()
        var states = harness.client.connectionState().makeAsyncIterator()
        #expect(await states.next() == .disconnected)        // replay
        await harness.client.beginPairingScan()

        harness.scanStopGate.arm()
        var reached = harness.scanStopGate.reached.makeAsyncIterator()
        let sheetCloses = Task { await harness.client.endPairingScan() }
        await reached.next()                                  // the stop is decided and in flight

        let rideStarts = Task { await harness.client.startScanning() }
        #expect(await states.next() == .scanning)            // the ride's start is decided
        // Give the start every chance to run ahead of the held stop. It waits behind it.
        await allowStrayCallsToLand()
        #expect(harness.scanned.value.count == 1)

        harness.scanStopGate.open()
        await sheetCloses.value
        await rideStarts.value
        #expect(harness.requested.value == [radarServiceUUID])
    }

    @Test("A pairing scan re-issues the hardware scan, which is what refresh restarts")
    func pairingScanReissuesTheScan() async {
        let harness = Harness()
        await harness.client.beginPairingScan()
        await harness.client.beginPairingScan()
        #expect(harness.scanned.value == [[radarServiceUUID], [radarServiceUUID]])

        // Balanced back down to one holder: the radio stays up.
        await harness.client.endPairingScan()
        #expect(!harness.calls.value.contains(.stopScanning([radarServiceUUID])))
    }

    // MARK: - Pairing scans in the background (#418)
    // `BLEHRClientTests` covers every ordering; these pin the same decision here.

    private func count(_ call: BLECall, in harness: Harness) -> Int {
        harness.calls.value.filter { $0 == call }.count
    }

    @Test("Backgrounding withdraws an open pairing scan and returning reissues it")
    func suspensionWithdrawsAndReissuesThePairingScan() async {
        let harness = Harness()
        await harness.client.beginPairingScan()

        await harness.client.setPairingScansSuspended(true)
        #expect(count(.stopScanning([radarServiceUUID]), in: harness) == 1)

        await harness.client.setPairingScansSuspended(false)
        #expect(count(.startScanning([radarServiceUUID]), in: harness) == 2)

        await harness.client.endPairingScan()
        #expect(count(.stopScanning([radarServiceUUID]), in: harness) == 2)
    }

    @Test("Backgrounding with no pairing scan open touches nothing")
    func suspensionWithNothingOpenIsSilent() async {
        let harness = Harness()
        await harness.client.setPairingScansSuspended(true)
        await harness.client.setPairingScansSuspended(false)
        #expect(harness.calls.value.isEmpty)
    }

    @Test("A ride's scan stays on through a suspension, and its stop is not held up by one")
    func suspensionLeavesTheAmbientScan() async {
        let harness = Harness()
        await harness.client.startScanning()      // ambient, from a cold state
        await harness.client.beginPairingScan()

        await harness.client.setPairingScansSuspended(true)
        #expect(count(.stopScanning([radarServiceUUID]), in: harness) == 0)

        // The ride ends while backgrounded: the suspended pairing scan doesn't want the radio.
        await harness.client.disconnect()
        #expect(count(.stopScanning([radarServiceUUID]), in: harness) == 1)
    }

    /// Resume starts no new generation — see the HR twin for the flicker it prevents.
    @Test("Returning to the foreground keeps the list; the next sweep still judges it")
    func resumeKeepsTheListForTheNextSweep() async {
        let harness = Harness()
        let id = UUID()
        await harness.client.beginPairingScan()
        harness.events.yield(.discovered(id: id, name: "Varia", rssi: -60, services: [radarServiceUUID]))
        _ = await harness.devices { $0.map(\.id) == [id] }
        await harness.client.beginPairingScan()   // a sweep just before backgrounding
        await harness.client.endPairingScan()

        await harness.client.setPairingScansSuspended(true)
        await harness.client.setPairingScansSuspended(false)

        var late = harness.client.discoveredDevices().makeAsyncIterator()
        #expect(await late.next()?.map(\.id) == [id])

        await harness.client.beginPairingScan()
        await harness.client.endPairingScan()
        _ = await harness.devices { $0.isEmpty }
    }

    /// The reported bug: a radar switched off stayed in Available for the life of the
    /// process, because `discoveredIDs` was never pruned.
    @Test("A radar that stops advertising leaves the list on the next sweep")
    func staleRadarIsSweptAway() async {
        let harness = Harness()
        let staying = UUID()
        let leaving = UUID()

        await harness.client.beginPairingScan()
        harness.events.yield(.discovered(id: staying, name: "Varia A", rssi: -60, services: [radarServiceUUID]))
        harness.events.yield(.discovered(id: leaving, name: "Varia B", rssi: -70, services: [radarServiceUUID]))
        _ = await harness.devices { $0.count == 2 }

        // Rotate the generation, then let only A re-advertise. The name change is the
        // sync point: events are handled on the client's own task, and `count == 2` is
        // already true here, so it would prove nothing about A's report having landed —
        // and rotating again too early would sweep A away with B.
        await harness.client.beginPairingScan()
        harness.events.yield(.discovered(id: staying, name: "Varia A2", rssi: -60, services: [radarServiceUUID]))
        _ = await harness.devices { list in
            list.first { $0.id == staying }?.name == "Varia A2"
        }

        // B stayed silent through that whole generation, so this sweep drops it.
        await harness.client.beginPairingScan()

        let devices = await harness.devices { $0.map(\.id) == [staying] }
        #expect(devices.map(\.name) == ["Varia A2"])
    }

    /// A connected peripheral stops advertising — that is normal BLE behaviour, not a
    /// sign it has gone. Sweeping it would delete the row for the radar in use.
    @Test("A connected radar survives a sweep even though it stops advertising")
    func connectedRadarSurvivesSweep() async {
        let harness = Harness()
        let id = UUID()
        await harness.pair(id)

        var states = harness.client.connectionState().makeAsyncIterator()
        #expect(await states.next() == .disconnected)
        await harness.client.beginPairingScan()
        harness.events.yield(.discovered(id: id, name: "Varia RTL515", rssi: -60, services: [radarServiceUUID]))
        #expect(await states.next() == .connecting)
        harness.events.yield(.connected(id: id))
        #expect(await states.next() == .connected)

        // Two full generations with no advertisement at all.
        await harness.client.beginPairingScan()
        await harness.client.beginPairingScan()

        let devices = await harness.devices { $0.count == 1 }
        #expect(devices[0].id == id)
        #expect(devices[0].name == "Varia RTL515")
    }

    @Test("Discovery rows carry the radar tag, its role and its lifecycle")
    func discoveryRowsAreTagged() async {
        let harness = Harness()
        let paired = UUID()
        let stranger = UUID()
        await harness.pair(paired)
        await harness.client.beginPairingScan()   // the Sensors list, which wants connections (#585)

        harness.events.yield(.discovered(id: stranger, name: "Someone else's Varia", rssi: -70, services: [radarServiceUUID]))
        harness.events.yield(.discovered(id: paired, name: "Varia RTL515", rssi: -60, services: [radarServiceUUID]))
        harness.events.yield(.connected(id: paired))
        harness.events.yield(.servicesDiscovered(peripheralID: paired, serviceUUIDs: [radarServiceUUID]))
        harness.events.yield(.characteristicsDiscovered(
            peripheralID: paired, serviceUUID: radarServiceUUID, characteristicUUIDs: [radarAlertUUID]
        ))

        let devices = await harness.devices { list in
            list.first { $0.id == paired }?.connectionState == .active && list.count == 2
        }
        let mine = devices.first { $0.id == paired }!
        #expect(mine.kinds == [.radar])
        #expect(mine.roles == [.radar])
        #expect(mine.isPaired)

        let theirs = devices.first { $0.id == stranger }!
        #expect(theirs.kinds == [.radar])
        #expect(theirs.roles.isEmpty)
        // Nothing is tracked about a radar this client will not adopt, so it has no
        // lifecycle to report — not even `.disconnected`.
        #expect(theirs.connectionState == nil)
    }

    // MARK: - Pairing-scan connections (#585)

    /// A pairing scan (the Start sheet, Sensors) connects the paired radar if it is awake.
    /// Bring `id` up that way, to `.active`, with the scan still open.
    private func connectUnderPairingScan(
        _ harness: Harness,
        _ id: UUID,
        states: inout AsyncStream<VariaRadarClient.ConnectionState>.Iterator,
        connects: inout AsyncStream<UUID>.Iterator
    ) async {
        harness.events.yield(.discovered(id: id, name: "Varia RTL515", rssi: -60, services: [radarServiceUUID]))
        #expect(await states.next(isolation: #isolation) == .connecting)
        #expect(await connects.next(isolation: #isolation) == id)
        harness.events.yield(.connected(id: id))
        #expect(await states.next(isolation: #isolation) == .connected)
        harness.events.yield(.servicesDiscovered(peripheralID: id, serviceUUIDs: [radarServiceUUID]))
        harness.events.yield(.characteristicsDiscovered(
            peripheralID: id, serviceUUID: radarServiceUUID, characteristicUUIDs: [radarAlertUUID]
        ))
        #expect(await states.next(isolation: #isolation) == .active)
    }

    /// The connection state right now, from a fresh subscription's replay. Never waits on a
    /// transition, so a missing drop fails rather than hangs.
    private func currentState(_ harness: Harness) async -> VariaRadarClient.ConnectionState? {
        var states = harness.client.connectionState().makeAsyncIterator()
        return await states.next()
    }

    private func disconnects(_ harness: Harness) -> [BLECall] {
        harness.calls.value.filter { if case .disconnect = $0 { true } else { false } }
    }

    @Test("The last pairing scan to end with no ride drops the connection and keeps the pairing")
    func lastReleaseWithNoRideDropsTheConnection() async throws {
        let harness = Harness()
        let id = UUID()
        await harness.pair(id)
        var states = harness.client.connectionState().makeAsyncIterator()
        #expect(await states.next() == .disconnected)   // replay
        var connects = harness.connectCalls.makeAsyncIterator()

        await harness.client.beginPairingScan()
        await connectUnderPairingScan(harness, id, states: &states, connects: &connects)

        await harness.client.endPairingScan()
        // `release` runs inside `endPairingScan`, so the replay shows the drop at once.
        try #require(await currentState(harness) == .disconnected)
        // Either order: the stop is enqueued under the lock that decided it and can land
        // before `release` sends the disconnect (#586).
        let tail = Array(harness.calls.value.suffix(2))
        #expect(tail.contains(.disconnect(id, "radar")))
        #expect(tail.contains(.stopScanning([radarServiceUUID])))

        // Still paired: the next pairing scan reconnects it.
        #expect(await states.next() == .disconnected)
        await harness.client.beginPairingScan()
        harness.events.yield(.discovered(id: id, name: "Varia RTL515", rssi: -60, services: [radarServiceUUID]))
        #expect(await states.next() == .connecting)
        #expect(await connects.next() == id)
    }

    /// The issue's symptom: a radar the Start sheet connected goes to sleep after Cancel, and
    /// its ladder keeps dialling it by UUID, in the background too.
    @Test("The last pairing scan to end with no ride stops the reconnect ladder")
    func lastReleaseStopsTheLadder() async throws {
        let harness = Harness()
        let id = UUID()
        await harness.pair(id)
        var states = harness.client.connectionState().makeAsyncIterator()
        #expect(await states.next() == .disconnected)   // replay
        var connects = harness.connectCalls.makeAsyncIterator()

        await harness.client.beginPairingScan()
        await connectUnderPairingScan(harness, id, states: &states, connects: &connects)
        harness.events.yield(.disconnected(id: id, error: nil))
        #expect(await states.next() == .reconnecting)
        #expect(await harness.clock.advanceToNextSleep() == .seconds(1))
        #expect(await connects.next() == id)            // first rung, still in flight

        await harness.client.endPairingScan()
        // `release` runs inside `endPairingScan`, so the replay shows the drop at once.
        try #require(await currentState(harness) == .disconnected)
        #expect(harness.clock.isIdle)
        let connectsAfterRelease = harness.connectCount.value
        await harness.clock.advance(by: .seconds(120))
        #expect(harness.connectCount.value == connectsAfterRelease)

        // The rung in flight completes after the drop: released again, not adopted.
        harness.events.yield(.connected(id: id))
        await expectEventually { disconnects(harness).count == 2 }
        #expect(disconnects(harness) == [.disconnect(id, "radar"), .disconnect(id, "radar")])
    }

    /// Start sheet → Start. AppFeature flags the ride before the sheet's scan ends; the ride's
    /// `startScanning` skips, because the radar is no longer `.disconnected`.
    @Test("A running ride keeps the pairing scan's connection when it ends")
    func rideActiveKeepsTheConnectionAcrossRelease() async {
        let harness = Harness()
        let id = UUID()
        await harness.pair(id)
        var states = harness.client.connectionState().makeAsyncIterator()
        #expect(await states.next() == .disconnected)   // replay
        var connects = harness.connectCalls.makeAsyncIterator()

        await harness.client.beginPairingScan()
        await connectUnderPairingScan(harness, id, states: &states, connects: &connects)

        await harness.client.setRideActive(true)
        await harness.client.startScanning()
        await harness.client.endPairingScan()
        #expect(await currentState(harness) == .active)
        #expect(disconnects(harness).isEmpty)
    }

    @Test("A pairing scan ending while another is open keeps the connection")
    func releaseWithAnotherHolderKeepsTheConnection() async throws {
        let harness = Harness()
        let id = UUID()
        await harness.pair(id)
        var states = harness.client.connectionState().makeAsyncIterator()
        #expect(await states.next() == .disconnected)   // replay
        var connects = harness.connectCalls.makeAsyncIterator()

        await harness.client.beginPairingScan()
        await harness.client.beginPairingScan()
        await connectUnderPairingScan(harness, id, states: &states, connects: &connects)

        await harness.client.endPairingScan()
        #expect(disconnects(harness).isEmpty)

        await harness.client.endPairingScan()
        // `release` runs inside `endPairingScan`, so the replay shows the drop at once.
        try #require(await currentState(harness) == .disconnected)
        #expect(disconnects(harness) == [.disconnect(id, "radar")])
    }

    /// A Sensors list opened mid-ride and closed after Finish.
    @Test("Once the ride ends, the last pairing scan to end drops the connection")
    func rideEndThenReleaseDrops() async throws {
        let harness = Harness()
        let id = UUID()
        await harness.pair(id)
        var states = harness.client.connectionState().makeAsyncIterator()
        #expect(await states.next() == .disconnected)   // replay
        var connects = harness.connectCalls.makeAsyncIterator()

        await harness.client.setRideActive(true)
        await harness.client.beginPairingScan()
        await connectUnderPairingScan(harness, id, states: &states, connects: &connects)

        await harness.client.setRideActive(false)
        await harness.client.endPairingScan()
        // `release` runs inside `endPairingScan`, so the replay shows the drop at once.
        try #require(await currentState(harness) == .disconnected)
        #expect(disconnects(harness) == [.disconnect(id, "radar")])
    }

    /// Nothing to drop: an ambient scan's `.scanning` must not be overwritten.
    @Test("The last pairing scan to end with nothing connected leaves the state alone")
    func releaseWithNothingConnectedLeavesTheState() async {
        let harness = Harness()
        var states = harness.client.connectionState().makeAsyncIterator()
        #expect(await states.next() == .disconnected)   // replay
        await harness.client.startScanning()
        #expect(await states.next() == .scanning)

        await harness.client.beginPairingScan()
        await harness.client.endPairingScan()
        #expect(await currentState(harness) == .scanning)
        #expect(disconnects(harness).isEmpty)
    }

    // MARK: Nothing auto-connects with nothing wanting it (#585 review)

    /// Events are handled one at a time on the client's own task, so once a stranger yielded after
    /// the event under test is listed, that event's handler — transport calls included — is done.
    private func settle(_ harness: Harness) async {
        let marker = UUID()
        harness.events.yield(.discovered(id: marker, name: nil, rssi: -90, services: [radarServiceUUID]))
        _ = await harness.devices { $0.contains { $0.id == marker } }
    }

    @Test("The paired radar discovered with nothing wanting a connection is listed, not connected")
    func discoveryWithNothingWantingConnectionsIsListedNotConnected() async {
        let harness = Harness()
        let id = UUID()
        await harness.pair(id)

        harness.events.yield(.discovered(id: id, name: "Varia RTL515", rssi: -60, services: [radarServiceUUID]))
        await settle(harness)
        let listed = await harness.devices { $0.contains { $0.id == id } }
        #expect(listed.first { $0.id == id }?.isPaired == true)
        #expect(harness.connectCount.value == 0)
        #expect(await currentState(harness) == .disconnected)
    }

    @Test("The paired radar re-advertising after the last release is not reconnected")
    func discoveryAfterTheLastReleaseDoesNotReconnect() async throws {
        let harness = Harness()
        let id = UUID()
        await harness.pair(id)
        var states = harness.client.connectionState().makeAsyncIterator()
        #expect(await states.next() == .disconnected)   // replay
        var connects = harness.connectCalls.makeAsyncIterator()

        await harness.client.beginPairingScan()
        await connectUnderPairingScan(harness, id, states: &states, connects: &connects)
        await harness.client.endPairingScan()
        try #require(await currentState(harness) == .disconnected)

        harness.events.yield(.discovered(id: id, name: "Varia RTL515", rssi: -60, services: [radarServiceUUID]))
        await settle(harness)
        #expect(harness.connectCount.value == 1)
        #expect(await currentState(harness) == .disconnected)
    }

    @Test("Pairing a radar already seen, with nothing wanting a connection, connects nothing until the next scan")
    func setPairedSensorWithNothingWantingConnectionsDoesNotConnect() async {
        let harness = Harness()
        let id = UUID()
        await harness.client.beginPairingScan()
        harness.events.yield(.discovered(id: id, name: "Varia RTL515", rssi: -60, services: [radarServiceUUID]))
        _ = await harness.devices { $0.contains { $0.id == id } }
        await harness.client.endPairingScan()

        await harness.pair(id)
        #expect(harness.connectCount.value == 0)
        #expect(await currentState(harness) == .disconnected)

        var connects = harness.connectCalls.makeAsyncIterator()
        await harness.client.beginPairingScan()
        harness.events.yield(.discovered(id: id, name: "Varia RTL515", rssi: -60, services: [radarServiceUUID]))
        #expect(await connects.next() == id)
    }
}

// MARK: - Test value

@Suite("VariaRadarClient — test value")
struct VariaRadarTestValueTests {

    @Test("Test value methods do not crash")
    func methodsNoOp() async {
        let client = VariaRadarClient.testValue
        await client.startScanning()
        await client.stopScanning()
        await client.connect(UUID())
        await client.disconnect()
        await client.setPairedSensor(UUID())
        await client.setPairedSensor(nil)
        await client.beginPairingScan()
        await client.endPairingScan()
    }

    @Test("Test value streams complete immediately")
    func streamsComplete() async {
        let client = VariaRadarClient.testValue
        var targetCount = 0
        for await _ in client.radarTargets() { targetCount += 1 }
        #expect(targetCount == 0)
        var stateCount = 0
        for await _ in client.connectionState() { stateCount += 1 }
        #expect(stateCount == 0)
    }
}
