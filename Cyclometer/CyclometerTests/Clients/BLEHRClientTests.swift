import Foundation
import Testing
import ComposableArchitecture
@preconcurrency import CoreBluetooth
@testable import Cyclometer

private let hrServiceUUID      = CBUUID(string: "180D")
private let hrMeasurementUUID  = CBUUID(string: "2A37")
private let batteryServiceUUID = CBUUID(string: "180F")
private let batteryLevelUUID   = CBUUID(string: "2A19")

@Suite("BLEHRClient")
struct BLEHRClientTests {

    // MARK: - BPM parsing

    @Test("uint8 BPM: flags 0x00 means value in byte 1")
    func parseBPMUInt8() {
        let data = Data([0x00, 75])
        #expect(BLEHRClient.parseBPM(from: data) == 75)
    }

    @Test("uint8 BPM: flags with other bits set, bit 0 clear still reads byte 1")
    func parseBPMUInt8OtherFlagBits() {
        let data = Data([0x04, 142])  // bit 2 set (energy expended), bit 0 clear → uint8
        #expect(BLEHRClient.parseBPM(from: data) == 142)
    }

    @Test("uint16 BPM: flags 0x01 means little-endian value in bytes 1-2")
    func parseBPMUInt16() {
        // 180 bpm = 0x00B4; LE bytes: 0xB4, 0x00
        let data = Data([0x01, 0xB4, 0x00])
        #expect(BLEHRClient.parseBPM(from: data) == 180)
    }

    @Test("uint16 BPM: high byte contributes to value")
    func parseBPMUInt16HighByte() {
        // 300 bpm = 0x012C; LE bytes: 0x2C, 0x01
        let data = Data([0x01, 0x2C, 0x01])
        #expect(BLEHRClient.parseBPM(from: data) == 300)
    }

    @Test("returns nil when data is empty")
    func parseBPMEmpty() {
        #expect(BLEHRClient.parseBPM(from: Data()) == nil)
    }

    @Test("returns nil when data has only flags byte")
    func parseBPMOneByte() {
        #expect(BLEHRClient.parseBPM(from: Data([0x00])) == nil)
    }

    @Test("returns nil for uint16 format with only 2 bytes total")
    func parseBPMUInt16TooShort() {
        let data = Data([0x01, 0xB4])  // uint16 flag but missing second value byte
        #expect(BLEHRClient.parseBPM(from: data) == nil)
    }

    @Test("uint8 parsing ignores trailing bytes beyond byte 1")
    func parseBPMUInt8IgnoresTrailing() {
        let data = Data([0x00, 95, 0xFF, 0xFF])
        #expect(BLEHRClient.parseBPM(from: data) == 95)
    }

    // MARK: - testValue behaviour

    @Test("testValue startScanning does not crash")
    func testValueStartScanning() async {
        let client = BLEHRClient.testValue
        await client.startScanning()
    }

    @Test("testValue stopScanning does not crash")
    func testValueStopScanning() async {
        let client = BLEHRClient.testValue
        await client.stopScanning()
    }

    @Test("testValue connect does not crash")
    func testValueConnect() async {
        let client = BLEHRClient.testValue
        await client.connect(UUID())
    }

    @Test("testValue disconnect does not crash")
    func testValueDisconnect() async {
        let client = BLEHRClient.testValue
        await client.disconnect()
    }

    @Test("testValue setPairedSensor does not crash")
    func testValueSetPairedSensor() async {
        let client = BLEHRClient.testValue
        await client.setPairedSensor(UUID())
        await client.setPairedSensor(nil)
    }

    @Test("testValue pairing scan endpoints do not crash")
    func testValuePairingScan() async {
        let client = BLEHRClient.testValue
        await client.beginPairingScan()
        await client.endPairingScan()
    }

    @Test("testValue discoveredDevices stream completes immediately")
    func testValueDiscoveredDevicesStream() async {
        let client = BLEHRClient.testValue
        var count = 0
        for await _ in client.discoveredDevices() { count += 1 }
        #expect(count == 0)
    }

    @Test("testValue heartRate stream completes immediately")
    func testValueHeartRateStream() async {
        let client = BLEHRClient.testValue
        var count = 0
        for await _ in client.heartRate() { count += 1 }
        #expect(count == 0)
    }

    @Test("testValue pairingStatus stream completes immediately")
    func testValuePairingStream() async {
        let client = BLEHRClient.testValue
        var count = 0
        for await _ in client.pairingStatus() { count += 1 }
        #expect(count == 0)
    }

    @Test("testValue batteryLevel stream completes immediately")
    func testValueBatteryStream() async {
        let client = BLEHRClient.testValue
        var count = 0
        for await _ in client.batteryLevel() { count += 1 }
        #expect(count == 0)
    }
}

// MARK: - Integration (controllable BLEClient)

/// These assertions await broadcast streams that never finish, so a missing emission
/// hangs rather than fails. This suite carried `.timeLimit(.minutes(1))` from #97 until
/// #98 for that reason — see the radar suite for why the deadline had to go, and what
/// replaced it.
@Suite("BLEHRClient — live state machine")
struct BLEHRIntegrationTests {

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

    /// Controllable transport: events are injected by the test, every operation is
    /// recorded. No clock — unlike the radar and CSC clients, the HR client has no
    /// reconnect backoff to drive; rescanning after a drop is its reconnect.
    private struct Harness {
        let client: BLEHRClient
        let events: AsyncStream<BLEEvent>.Continuation
        let servicesDiscovered: LockIsolated<[[CBUUID]?]>
        let notified: LockIsolated<[(Bool, CBUUID)]>
        let reads: LockIsolated<[CBUUID]>
        let calls: LockIsolated<[BLECall]>
        /// Arm to hold the next `stopScanning` before the transport sees it (#586).
        let scanStopGate: CallGate
        /// The services the central would be scanning for, modelled as `BLECentral` keeps
        /// them: a start adds, a stop removes, whichever lands last wins.
        let requested: LockIsolated<Set<CBUUID>>

        init() {
            let (eventStream, eventContinuation) = AsyncStream<BLEEvent>.makeStream()
            let scanStopGate = CallGate()
            let requested = LockIsolated<Set<CBUUID>>([])
            let servicesDiscovered = LockIsolated<[[CBUUID]?]>([])
            let notified = LockIsolated<[(Bool, CBUUID)]>([])
            let reads = LockIsolated<[CBUUID]>([])
            let calls = LockIsolated<[BLECall]>([])

            let bleClient = BLEClient(
                startScanning: { uuids in
                    calls.withValue { $0.append(.startScanning(uuids)) }
                    requested.withValue { $0.formUnion(uuids) }
                },
                stopScanning: { uuids in
                    await scanStopGate.pass()
                    calls.withValue { $0.append(.stopScanning(uuids)) }
                    requested.withValue { $0.subtract(uuids) }
                },
                connect: { id, _ in calls.withValue { $0.append(.connect(id)) } },
                disconnect: { id, owner in calls.withValue { $0.append(.disconnect(id, owner)) } },
                discoverServices: { _, uuids in
                    servicesDiscovered.withValue { $0.append(uuids) }
                },
                discoverCharacteristics: { _, _, _ in },
                setNotifyValue: { enabled, _, _, charUUID in
                    notified.withValue { $0.append((enabled, charUUID)) }
                },
                readValue: { _, _, charUUID in reads.withValue { $0.append(charUUID) } },
                events: { eventStream },
                authorization: { .allowedAlways },
                requestAuthorization: { .allowedAlways }
            )

            self.client = BLEHRClient.live(bleClient: bleClient)
            self.events = eventContinuation
            self.servicesDiscovered = servicesDiscovered
            self.notified = notified
            self.reads = reads
            self.calls = calls
            self.scanStopGate = scanStopGate
            self.requested = requested
        }

        /// Tell the client this strap is paired, the way `AppFeature` does at launch.
        func pair(_ id: UUID?) async {
            await client.setPairedSensor(id)
        }

        /// Drive a discovered strap all the way to notifying.
        func bringToPaired(_ id: UUID, name: String = "HRM-Dual") {
            events.yield(.discovered(id: id, name: name, rssi: -55, services: [hrServiceUUID]))
            events.yield(.connected(id: id))
            events.yield(.servicesDiscovered(peripheralID: id, serviceUUIDs: [hrServiceUUID]))
            events.yield(.characteristicsDiscovered(
                peripheralID: id, serviceUUID: hrServiceUUID, characteristicUUIDs: [hrMeasurementUUID]
            ))
        }

        /// Wait until the device list satisfies `predicate`, and return it.
        ///
        /// Events are handled on the client's own task, so yielding one and reading the
        /// list on the next line is a race. Tests that assert on pairing status get a
        /// sync point for free from that stream; device-list assertions need this.
        func devices(
            matching predicate: @Sendable ([DiscoveredDevice]) -> Bool
        ) async -> [DiscoveredDevice] {
            for await list in client.discoveredDevices() where predicate(list) { return list }
            return []
        }
    }

    @Test("Discovery pairs the strap and subscribes to measurements")
    func discoveryPairs() async {
        let harness = Harness()
        let id = UUID()

        var paired = harness.client.pairingStatus().makeAsyncIterator()
        #expect(await paired.next() == false)   // replayed: nothing paired yet

        await harness.pair(id)
        harness.bringToPaired(id)

        #expect(await paired.next() == true)
        #expect(harness.notified.value.contains { $0.0 && $0.1 == hrMeasurementUUID })
    }

    /// The Start sheet hides unpaired rows, so without replay a strap that paired
    /// before the sheet opened would show no row — and therefore no battery.
    @Test("A late pairing subscriber gets the current state replayed")
    func pairingReplaysForLateSubscriber() async {
        let harness = Harness()
        let id = UUID()

        var early = harness.client.pairingStatus().makeAsyncIterator()
        _ = await early.next()

        await harness.pair(id)
        harness.bringToPaired(id)
        #expect(await early.next() == true)   // sync point

        var late = harness.client.pairingStatus().makeAsyncIterator()
        #expect(await late.next() == true)
    }

    @Test("Connecting discovers the battery service alongside the HR service")
    func connectDiscoversBatteryService() async {
        let harness = Harness()
        let id = UUID()

        var paired = harness.client.pairingStatus().makeAsyncIterator()
        _ = await paired.next()

        await harness.pair(id)
        harness.bringToPaired(id)
        #expect(await paired.next() == true)   // sync point: discoverServices has run

        #expect(harness.servicesDiscovered.value.count == 1)
        #expect(harness.servicesDiscovered.value[0]?.contains(hrServiceUUID) == true)
        #expect(harness.servicesDiscovered.value[0]?.contains(batteryServiceUUID) == true)
    }

    @Test("Battery level is read on connect and published, then cleared on disconnect")
    func batteryLevelReadAndCleared() async {
        let harness = Harness()
        let id = UUID()

        var battery = harness.client.batteryLevel().makeAsyncIterator()
        #expect(await battery.next() == Int?.none)   // replayed: nothing read yet

        await harness.pair(id)
        harness.events.yield(.discovered(id: id, name: "HRM-Dual", rssi: -55, services: [hrServiceUUID]))
        harness.events.yield(.connected(id: id))
        harness.events.yield(.servicesDiscovered(
            peripheralID: id, serviceUUIDs: [hrServiceUUID, batteryServiceUUID]
        ))
        harness.events.yield(.characteristicsDiscovered(
            peripheralID: id, serviceUUID: batteryServiceUUID,
            characteristicUUIDs: [batteryLevelUUID]
        ))
        // Stands in for the peripheral answering the read.
        harness.events.yield(.characteristicValueUpdated(
            peripheralID: id, characteristicUUID: batteryLevelUUID, value: Data([0x2D])
        ))

        #expect(await battery.next() == 45)
        #expect(harness.reads.value == [batteryLevelUUID])

        harness.events.yield(.disconnected(id: id, error: nil))
        #expect(await battery.next() == Int?.none)
    }

    /// A rider finishing a ride calls `disconnect()`, which nils the target before the
    /// `.disconnected` event arrives — so that event's clearing branch guard-fails and
    /// never runs. Without clearing here, the next Start sheet replays "paired, 45%"
    /// for a strap that is powered off.
    @Test("User disconnect clears pairing and battery for later subscribers")
    func userDisconnectClearsReplayedState() async {
        let harness = Harness()
        let id = UUID()

        var paired = harness.client.pairingStatus().makeAsyncIterator()
        _ = await paired.next()
        // Subscribed before the events, so the 45 below is a sync point rather than a
        // replay. `paired.next() == true` alone is not one: pairing is published by the
        // HR `characteristicsDiscovered` handler, two events ahead of the battery frame,
        // so it can resolve while that frame is still queued. `disconnect()` then clears
        // the battery, the queued frame sets it back to 45, and the late subscriber
        // replays 45 instead of nil. That is a real ordering, not a hypothetical: it
        // failed this way twice in twelve runs under load.
        var battery = harness.client.batteryLevel().makeAsyncIterator()
        #expect(await battery.next() == Int?.none)   // replayed: nothing read yet

        await harness.pair(id)
        harness.events.yield(.discovered(id: id, name: "HRM-Dual", rssi: -55, services: [hrServiceUUID]))
        harness.events.yield(.connected(id: id))
        harness.events.yield(.servicesDiscovered(
            peripheralID: id, serviceUUIDs: [hrServiceUUID, batteryServiceUUID]
        ))
        harness.events.yield(.characteristicsDiscovered(
            peripheralID: id, serviceUUID: hrServiceUUID, characteristicUUIDs: [hrMeasurementUUID]
        ))
        harness.events.yield(.characteristicsDiscovered(
            peripheralID: id, serviceUUID: batteryServiceUUID, characteristicUUIDs: [batteryLevelUUID]
        ))
        harness.events.yield(.characteristicValueUpdated(
            peripheralID: id, characteristicUUID: batteryLevelUUID, value: Data([0x2D])
        ))
        #expect(await paired.next() == true)      // sync point: fully connected
        #expect(await battery.next() == 45)       // sync point: the battery frame is handled

        await harness.client.disconnect()
        // The transport answers after the fact, as it does on hardware.
        harness.events.yield(.disconnected(id: id, error: nil))

        var latePaired = harness.client.pairingStatus().makeAsyncIterator()
        var lateBattery = harness.client.batteryLevel().makeAsyncIterator()
        #expect(await latePaired.next() == false)
        #expect(await lateBattery.next() == Int?.none)
    }

    /// The strap keeps notifying BPM whatever the battery does; a battery frame must
    /// not be mistaken for a measurement, or vice versa.
    @Test("Battery and heart-rate values stay on their own streams")
    func batteryDoesNotDisturbHeartRate() async {
        let harness = Harness()
        let id = UUID()

        var paired = harness.client.pairingStatus().makeAsyncIterator()
        _ = await paired.next()
        await harness.pair(id)
        harness.bringToPaired(id)
        #expect(await paired.next() == true)

        var bpms = harness.client.heartRate().makeAsyncIterator()
        harness.events.yield(.characteristicValueUpdated(
            peripheralID: id, characteristicUUID: batteryLevelUUID, value: Data([0x50])
        ))
        harness.events.yield(.characteristicValueUpdated(
            peripheralID: id, characteristicUUID: hrMeasurementUUID, value: Data([0x00, 142])
        ))

        #expect(await bpms.next() == 142)   // the battery frame produced no BPM
    }

    // MARK: Paired-record gate (#97)

    @Test("Two unpaired straps in range: neither is connected, both are listed")
    func unpairedStrapsAreListedButNotConnected() async {
        let harness = Harness()
        let strangerA = UUID()
        let strangerB = UUID()

        await harness.client.startScanning()
        harness.events.yield(.discovered(id: strangerA, name: "Strap A", rssi: -50, services: [hrServiceUUID]))
        harness.events.yield(.discovered(id: strangerB, name: "Strap B", rssi: -70, services: [hrServiceUUID]))

        let listed = await harness.devices { $0.count == 2 }   // sync point
        #expect(listed.allSatisfy { !$0.isPaired && !$0.isConnected })
        #expect(listed.map(\.name) == ["Strap A", "Strap B"])
        #expect(!harness.calls.value.contains { if case .connect = $0 { true } else { false } })
    }

    @Test("With one strap paired, a training partner's strap is listed but not connected")
    func onlyThePairedStrapIsConnected() async {
        let harness = Harness()
        let paired = UUID()
        let stranger = UUID()

        var status = harness.client.pairingStatus().makeAsyncIterator()
        _ = await status.next()

        await harness.pair(paired)
        await harness.client.startScanning()

        // The stranger advertises first — under the old rule it would have been adopted.
        harness.events.yield(.discovered(id: stranger, name: "Partner", rssi: -40, services: [hrServiceUUID]))
        harness.bringToPaired(paired, name: "Mine")
        #expect(await status.next() == true)   // sync point

        #expect(harness.calls.value.contains(.connect(paired)))
        #expect(!harness.calls.value.contains(.connect(stranger)))

        let listed = await harness.devices { $0.count == 2 }
        #expect(listed.first?.id == paired)               // paired sorts first
        #expect(listed.first?.isConnected == true)
        #expect(listed.last?.isPaired == false)
    }

    @Test("Unpairing disconnects, and the next advertisement does not reconnect")
    func unpairDisconnectsAndDoesNotReadopt() async {
        let harness = Harness()
        let id = UUID()

        var status = harness.client.pairingStatus().makeAsyncIterator()
        _ = await status.next()
        await harness.pair(id)
        await harness.client.startScanning()
        harness.bringToPaired(id)
        #expect(await status.next() == true)

        await harness.pair(nil)
        #expect(await status.next() == false)

        // One interleaved log, not one spy per endpoint: the point is that nothing
        // reconnects *after* the teardown, which separate counters cannot show.
        #expect(harness.calls.value == [
            .startScanning([hrServiceUUID]),
            .connect(id),
            .disconnect(id, "hr"),
        ])

        // The transport answers after the fact, as it does on hardware. The target was
        // already cleared, so this must not restart the scan either.
        harness.events.yield(.disconnected(id: id, error: nil))
        harness.events.yield(.discovered(id: id, name: "HRM-Dual", rssi: -55, services: [hrServiceUUID]))
        harness.events.yield(.discovered(id: id, name: "HRM-Dual", rssi: -50, services: [hrServiceUUID]))
        _ = await harness.devices { $0.contains { !$0.isPaired } }   // sync point

        #expect(harness.calls.value.filter { $0 == .connect(id) }.count == 1)
        #expect(harness.calls.value.filter { $0 == .startScanning([hrServiceUUID]) }.count == 1)
    }

    /// `.discovered` claims the target under the lock and calls `connect` once it is
    /// dropped, so a `disconnect()` in between leaves that connect landing after the
    /// cancel (#592). A link that completes for a strap this client no longer targets
    /// must have its "hr" owner released, or it stays up with nothing reading it.
    @Test("A connect that completes for a strap no longer targeted is let go")
    func strayConnectIsLetGo() async {
        let harness = Harness()
        let id = UUID()

        await harness.pair(id)
        await harness.client.startScanning()
        harness.events.yield(.discovered(id: id, name: "HRM-Dual", rssi: -55, services: [hrServiceUUID]))
        // The target is claimed in the same lock acquisition that lists the strap.
        _ = await harness.devices { $0.contains { $0.id == id } }

        await harness.client.disconnect()
        harness.events.yield(.connected(id: id))
        // Events are handled in order: once a later discovery is listed, the `.connected`
        // handler has finished, transport calls included.
        let marker = UUID()
        harness.events.yield(.discovered(id: marker, name: nil, rssi: -90, services: [hrServiceUUID]))
        _ = await harness.devices { $0.contains { $0.id == marker } }

        let disconnects = harness.calls.value.filter {
            if case .disconnect = $0 { return true } else { return false }
        }
        #expect(disconnects == [.disconnect(id, "hr"), .disconnect(id, "hr")])
        #expect(harness.servicesDiscovered.value.isEmpty)
    }

    /// CoreBluetooth won't redeliver `.discovered` for a peripheral already seen this
    /// session, so without this path S11's Pair button does nothing until the strap
    /// next advertises.
    @Test("Pairing a strap already seen this session connects it without a new advertisement")
    func pairingConnectsAStrapAlreadySeen() async {
        let harness = Harness()
        let id = UUID()

        await harness.client.startScanning()
        harness.events.yield(.discovered(id: id, name: "HRM-Dual", rssi: -55, services: [hrServiceUUID]))
        _ = await harness.devices { $0.count == 1 }   // sync point: seen, not connected
        #expect(!harness.calls.value.contains(.connect(id)))

        await harness.pair(id)
        // Waited for, not sampled: `pair` returning is not the connect being recorded. The
        // `!contains` above is what makes this a real transition rather than earlier history.
        await expectEventually { harness.calls.value.contains(.connect(id)) }
    }

    @Test("Switching the gate tears the old strap down before connecting the new one")
    func switchingTheGateTearsDownFirst() async {
        let harness = Harness()
        let first = UUID()
        let second = UUID()

        var status = harness.client.pairingStatus().makeAsyncIterator()
        _ = await status.next()
        await harness.pair(first)
        await harness.client.startScanning()
        harness.bringToPaired(first, name: "A")
        #expect(await status.next() == true)

        // The replacement has been seen, so the switch both disconnects and connects.
        harness.events.yield(.discovered(id: second, name: "B", rssi: -55, services: [hrServiceUUID]))
        _ = await harness.devices { $0.count == 2 }

        await harness.pair(second)
        #expect(await status.next() == false)

        let tail = harness.calls.value.suffix(2)
        #expect(Array(tail) == [.disconnect(first, "hr"), .connect(second)])
    }

    /// Rescanning *is* this client's reconnect — it has no backoff ladder. Once gated,
    /// the rescan can no longer adopt whoever advertises first.
    @Test("An unexpected drop rescans and readmits only the paired strap")
    func unexpectedDropReadmitsOnlyThePairedStrap() async {
        let harness = Harness()
        let paired = UUID()
        let stranger = UUID()

        var status = harness.client.pairingStatus().makeAsyncIterator()
        _ = await status.next()
        await harness.pair(paired)
        await harness.client.startScanning()
        harness.bringToPaired(paired)
        #expect(await status.next() == true)

        harness.events.yield(.disconnected(id: paired, error: nil))
        #expect(await status.next() == false)
        // The handler publishes `false` before it calls `startScanning`, so the status is
        // no sync point for the rescan (failed on CI, PR #377 run 37160465778).
        await expectEventually { harness.calls.value.filter { $0 == .startScanning([hrServiceUUID]) }.count == 2 }

        // The rescan redelivers everything in range. Only the paired strap gets back in.
        harness.events.yield(.discovered(id: stranger, name: "Partner", rssi: -40, services: [hrServiceUUID]))
        harness.bringToPaired(paired)
        #expect(await status.next() == true)

        #expect(!harness.calls.value.contains(.connect(stranger)))
        #expect(harness.calls.value.filter { $0 == .connect(paired) }.count == 2)
    }

    /// An explicit `connect(_:)` selection that drops has no record behind it, so
    /// rescanning would leave the radio looking for a strap the gate would refuse.
    @Test("A drop with nothing paired does not restart the scan")
    func dropWithNothingPairedDoesNotRescan() async {
        let harness = Harness()
        let id = UUID()

        var status = harness.client.pairingStatus().makeAsyncIterator()
        _ = await status.next()

        await harness.client.connect(id)
        harness.events.yield(.connected(id: id))
        harness.events.yield(.servicesDiscovered(peripheralID: id, serviceUUIDs: [hrServiceUUID]))
        harness.events.yield(.characteristicsDiscovered(
            peripheralID: id, serviceUUID: hrServiceUUID, characteristicUUIDs: [hrMeasurementUUID]
        ))
        #expect(await status.next() == true)

        harness.events.yield(.disconnected(id: id, error: nil))
        #expect(await status.next() == false)

        #expect(!harness.calls.value.contains(.startScanning([hrServiceUUID])))
    }

    /// A ride that finished with no strap connected still has to stop the scan, or the
    /// radio keeps looking for a strap this client will now refuse to adopt anyway.
    @Test("Disconnect stops the scan even when nothing was connected")
    func disconnectStopsTheScanWithNothingConnected() async {
        let harness = Harness()

        await harness.client.startScanning()
        await harness.client.disconnect()

        #expect(harness.calls.value == [
            .startScanning([hrServiceUUID]),
            .stopScanning([hrServiceUUID]),
        ])
    }

    /// Ride finish calls `disconnect()`. If that cleared the pairing too, the strap
    /// would need re-pairing before every ride.
    @Test("Ride-finish disconnect keeps the pairing")
    func rideFinishDisconnectKeepsThePairing() async {
        let harness = Harness()
        let id = UUID()

        var status = harness.client.pairingStatus().makeAsyncIterator()
        _ = await status.next()
        await harness.pair(id)
        await harness.client.startScanning()
        harness.bringToPaired(id)
        #expect(await status.next() == true)

        await harness.client.disconnect()
        #expect(await status.next() == false)
        harness.events.yield(.disconnected(id: id, error: nil))

        // Next ride.
        await harness.client.startScanning()
        harness.bringToPaired(id)
        #expect(await status.next() == true)
        #expect(harness.calls.value.filter { $0 == .connect(id) }.count == 2)
    }

    @Test("A late discovery subscriber gets the current device list replayed")
    func discoveredDevicesReplaysForALateSubscriber() async {
        let harness = Harness()
        let id = UUID()

        await harness.client.startScanning()
        harness.events.yield(.discovered(id: id, name: "HRM-Dual", rssi: -55, services: [hrServiceUUID]))
        _ = await harness.devices { $0.count == 1 }   // sync point

        var late = harness.client.discoveredDevices().makeAsyncIterator()
        let replayed = await late.next()
        #expect(replayed?.map(\.id) == [id])
        #expect(replayed?.first?.name == "HRM-Dual")
    }

    // MARK: - Pairing scan (S11, #98)

    /// This client has no cold-state guard to bypass — `startScanning` is
    /// unconditional — but it still needs the refcount, because `stopScanning` and
    /// `disconnect` release the HR UUID from a set the whole app shares.
    @Test("Ending a pairing scan leaves the ambient dashboard scan running")
    func endPairingScanRespectsAmbientScan() async {
        let harness = Harness()
        await harness.client.startScanning()
        await harness.client.beginPairingScan()

        await harness.client.endPairingScan()
        #expect(!harness.calls.value.contains(.stopScanning([hrServiceUUID])))

        await harness.client.beginPairingScan()
        await harness.client.stopScanning()
        #expect(!harness.calls.value.contains(.stopScanning([hrServiceUUID])))

        await harness.client.endPairingScan()
        // `contains`, not `.last`: the assertion above proves the stop had not happened yet,
        // so its arrival is the transition under test — while `.last` also demands nothing
        // else the client does asynchronously lands afterwards, which is not what this is
        // about, and is what broke the radar twin on CI (#225).
        #expect(harness.calls.value.contains(.stopScanning([hrServiceUUID])))
    }

    /// The one that bites. `BLEClient.requestedServices` is a plain set with no
    /// per-caller refcount, so ride finish releasing the HR UUID would silently blind
    /// an open Sensors screen.
    @Test("Finishing a ride does not kill an open pairing scan")
    func disconnectRespectsPairingScan() async {
        let harness = Harness()
        let id = UUID()
        await harness.pair(id)
        await harness.client.startScanning()
        harness.bringToPaired(id)
        _ = await harness.devices { $0.contains { $0.id == id } }
        // The device list is broadcast from the `.discovered` handler *before* it awaits
        // `connect`, so the list appearing does not mean the connect has been issued. Left
        // in flight it lands after `endPairingScan`, which is what made the `.last`
        // assertion below flaky. Observed once in twelve runs under load.
        await expectEventually { harness.calls.value.contains(.connect(id)) }

        await harness.client.beginPairingScan()
        await harness.client.disconnect()
        #expect(!harness.calls.value.contains(.stopScanning([hrServiceUUID])))

        await harness.client.endPairingScan()
        // The drain above removes the known racer; `contains` means a new one would not
        // silently break this again.
        #expect(harness.calls.value.contains(.stopScanning([hrServiceUUID])))
    }

    // MARK: - Pairing scans in the background (#418)

    private func starts(_ harness: Harness) -> Int {
        harness.calls.value.filter { $0 == .startScanning([hrServiceUUID]) }.count
    }

    private func stops(_ harness: Harness) -> Int {
        harness.calls.value.filter { $0 == .stopScanning([hrServiceUUID]) }.count
    }

    /// The reported bug: a Sensors screen or Start sheet left up as the app went to the
    /// background kept the radio scanning for as long as it stayed there.
    @Test("Backgrounding withdraws an open pairing scan and returning reissues it")
    func suspensionWithdrawsAndReissuesThePairingScan() async {
        let harness = Harness()
        await harness.client.beginPairingScan()
        #expect(starts(harness) == 1)

        await harness.client.setPairingScansSuspended(true)
        #expect(stops(harness) == 1)

        await harness.client.setPairingScansSuspended(false)
        #expect(starts(harness) == 2)

        // The holder's own release still balances: the refcount never moved.
        await harness.client.endPairingScan()
        #expect(stops(harness) == 2)
    }

    @Test("Backgrounding with no pairing scan open touches nothing")
    func suspensionWithNothingOpenIsSilent() async {
        let harness = Harness()
        await harness.client.setPairingScansSuspended(true)
        await harness.client.setPairingScansSuspended(false)
        #expect(harness.calls.value.isEmpty)
    }

    /// BLE.md §13.3: a ride scans in the background on purpose. A pairing scan open
    /// alongside it must not take it down when it is suspended.
    @Test("A ride's scan stays on through a suspension")
    func suspensionLeavesTheAmbientScan() async {
        let harness = Harness()
        await harness.client.startScanning()
        await harness.client.beginPairingScan()

        await harness.client.setPairingScansSuspended(true)
        #expect(stops(harness) == 0)

        await harness.client.endPairingScan()
        #expect(stops(harness) == 0)
        await harness.client.setPairingScansSuspended(false)
        #expect(stops(harness) == 0)
    }

    /// A ride ended in the background — from the Lock Screen — while a suspended pairing
    /// scan is still counted: the pairing scan doesn't want the radio, so it goes.
    @Test("A ride ending in the background releases a radio only a suspended pairing scan holds")
    func ambientStopWhileSuspendedReleasesTheRadio() async {
        let harness = Harness()
        await harness.client.startScanning()
        await harness.client.beginPairingScan()
        await harness.client.setPairingScansSuspended(true)

        await harness.client.stopScanning()
        #expect(stops(harness) == 1)

        // Back in the foreground, the screen still holding its scan gets it back.
        await harness.client.setPairingScansSuspended(false)
        #expect(starts(harness) == 3)
    }

    /// A holder that lets go while backgrounded (the Start sheet closed by a resumed
    /// ride) must not leave a scan to be reissued on return, nor stop the radio twice.
    @Test("A pairing scan ended while backgrounded is not reissued on return")
    func endWhileSuspendedIsNotReissued() async {
        let harness = Harness()
        await harness.client.beginPairingScan()
        await harness.client.setPairingScansSuspended(true)

        await harness.client.endPairingScan()
        await harness.client.setPairingScansSuspended(false)

        #expect(starts(harness) == 1)
        #expect(stops(harness) == 1)
    }

    @Test("A pairing scan taken while backgrounded waits for the foreground")
    func beginWhileSuspendedWaits() async {
        let harness = Harness()
        await harness.client.setPairingScansSuspended(true)

        await harness.client.beginPairingScan()
        #expect(starts(harness) == 0)

        await harness.client.setPairingScansSuspended(false)
        #expect(starts(harness) == 1)
    }

    /// The Sensors screen's 10 s sweep keeps arriving whenever the backgrounded app is
    /// awake. With no scan running, a new generation would see nothing and empty the list.
    @Test("A sweep while backgrounded leaves the list alone")
    func sweepWhileSuspendedKeepsTheList() async {
        let harness = Harness()
        let id = UUID()
        await harness.client.beginPairingScan()
        harness.events.yield(.discovered(id: id, name: "HRM-Dual", rssi: -55, services: [hrServiceUUID]))
        _ = await harness.devices { $0.map(\.id) == [id] }

        await harness.client.setPairingScansSuspended(true)
        for _ in 0..<2 {
            await harness.client.beginPairingScan()
            await harness.client.endPairingScan()
        }

        var late = harness.client.discoveredDevices().makeAsyncIterator()
        #expect(await late.next()?.map(\.id) == [id])
        #expect(starts(harness) == 1)
    }

    /// Resume restarts the scan without starting a new generation. The one open at
    /// backgrounding may be under a second old — the issue's log has a sweep 0.7 s before —
    /// and judging staleness over it would drop every row not re-sighted in that window,
    /// only for it to reappear a moment after return: a flicker on the Sensors list.
    @Test("Returning to the foreground keeps the list; the next sweep still judges it")
    func resumeKeepsTheListForTheNextSweep() async {
        let harness = Harness()
        let id = UUID()
        await harness.client.beginPairingScan()
        harness.events.yield(.discovered(id: id, name: "HRM-Dual", rssi: -55, services: [hrServiceUUID]))
        _ = await harness.devices { $0.map(\.id) == [id] }
        // A sweep just before backgrounding: a new generation the strap hasn't re-reported in.
        await harness.client.beginPairingScan()
        await harness.client.endPairingScan()

        await harness.client.setPairingScansSuspended(true)
        await harness.client.setPairingScansSuspended(false)

        var late = harness.client.discoveredDevices().makeAsyncIterator()
        #expect(await late.next()?.map(\.id) == [id])

        // Staleness still works: a full sweep in which it never re-reports drops it.
        await harness.client.beginPairingScan()
        await harness.client.endPairingScan()
        _ = await harness.devices { $0.isEmpty }
    }

    // MARK: - A drop with no ride creates no scan (#418)

    /// The event loop handles events in order, so a stranger's discovery yielded after a
    /// drop is listed only once the drop's handler — including any rescan it issues — has
    /// finished. That is what lets the tests below assert a rescan did *not* happen.
    private func drainEvents(_ harness: Harness) async {
        let stranger = UUID()
        harness.events.yield(.discovered(id: stranger, name: "Partner", rssi: -70, services: [hrServiceUUID]))
        _ = await harness.devices { $0.contains { $0.id == stranger } }
    }

    /// No ride; the Sensors list is open, its pairing scan connected the paired strap, and
    /// the strap drops in the foreground. The pairing scan wants the radio, so the rescan
    /// happens — but it must not turn into an ambient scan, or backgrounding finds
    /// `isScanning` set and keeps HR scanning with no ride, as in the issue's log.
    @Test("No ride, Sensors open: a drop rescans, and backgrounding still stops the scan")
    func dropWithOnlyAPairingScanStaysAPairingScan() async {
        let harness = Harness()
        let id = UUID()
        await harness.pair(id)
        await harness.client.beginPairingScan()
        harness.bringToPaired(id)
        await expectEventually { harness.calls.value.contains(.connect(id)) }

        harness.events.yield(.disconnected(id: id, error: nil))
        await expectEventually {
            harness.calls.value.filter { $0 == .startScanning([hrServiceUUID]) }.count == 2
        }

        await harness.client.setPairingScansSuspended(true)
        #expect(stops(harness) == 1)

        // And the holder's own release, back in the foreground, is the last word.
        await harness.client.setPairingScansSuspended(false)
        await harness.client.endPairingScan()
        #expect(stops(harness) == 2)
    }

    /// No ride and nothing holding a scan — the strap was connected by a Start sheet since
    /// cancelled, or a Sensors list since closed. Before #418 the drop started a scan nobody
    /// owned, and it rescanned and reconnected for the rest of the process.
    @Test("No ride, no pairing scan: a drop starts no scan")
    func dropWithNothingWantingTheRadioDoesNotRescan() async {
        let harness = Harness()
        let id = UUID()
        await harness.pair(id)
        await harness.client.beginPairingScan()
        harness.bringToPaired(id)
        await expectEventually { harness.calls.value.contains(.connect(id)) }
        await harness.client.endPairingScan()
        #expect(stops(harness) == 1)

        harness.events.yield(.disconnected(id: id, error: nil))
        await drainEvents(harness)

        #expect(starts(harness) == 1)
        let scanCalls = harness.calls.value.filter {
            $0 == .startScanning([hrServiceUUID]) || $0 == .stopScanning([hrServiceUUID])
        }
        #expect(scanCalls.last == .stopScanning([hrServiceUUID]))

        // Nothing is left holding the radio: a later pairing scan opens and closes cleanly.
        await harness.client.beginPairingScan()
        await harness.client.endPairingScan()
        #expect(stops(harness) == 2)
    }

    /// No ride; the app is backgrounded with the Sensors list open and the strap drops
    /// there. The suspended pairing scan doesn't want the radio, so nothing scans until the
    /// rider returns — and then the pairing scan comes back and can find the strap again.
    @Test("No ride, backgrounded: a drop starts no scan, and return reissues the pairing scan")
    func dropWhileSuspendedWaitsForTheForeground() async {
        let harness = Harness()
        let id = UUID()
        await harness.pair(id)
        await harness.client.beginPairingScan()
        harness.bringToPaired(id)
        await expectEventually { harness.calls.value.contains(.connect(id)) }
        await harness.client.setPairingScansSuspended(true)
        #expect(stops(harness) == 1)

        harness.events.yield(.disconnected(id: id, error: nil))
        await drainEvents(harness)
        #expect(starts(harness) == 1)

        await harness.client.setPairingScansSuspended(false)
        #expect(starts(harness) == 2)
    }

    /// Notification Centre and the app switcher can fire repeated transitions; only a
    /// real change of state moves the radio.
    @Test("Repeated suspensions and resumptions act once")
    func suspensionIsIdempotent() async {
        let harness = Harness()
        await harness.client.beginPairingScan()

        await harness.client.setPairingScansSuspended(true)
        await harness.client.setPairingScansSuspended(true)
        #expect(stops(harness) == 1)

        await harness.client.setPairingScansSuspended(false)
        await harness.client.setPairingScansSuspended(false)
        #expect(starts(harness) == 2)
    }

    /// A strap that drops mid-ride reconnects by rescanning, and that rescan bypasses
    /// `startScanning()`. If it did not register as an ambient scan, closing the Sensors
    /// screen would release the radio and strand the reconnect.
    @Test("A reconnect rescan survives the Sensors screen closing")
    func reconnectRescanCountsAsAmbient() async {
        let harness = Harness()
        let id = UUID()
        await harness.pair(id)
        // Mid-ride: the ride's own scan, as `ActiveRideFeature` starts it. Without it this
        // pinned the no-ride rescan #418 removed — a drop no longer creates a scan.
        await harness.client.startScanning()
        await harness.client.beginPairingScan()
        harness.bringToPaired(id)
        _ = await harness.devices { $0.contains { $0.id == id } }

        harness.events.yield(.disconnected(id: id, error: nil))
        // The reconnect *is* a rescan (`BLEHRClient.swift`'s `.disconnected` case), so
        // the **third** `startScanning` (after the ride's and the pairing scan's) is the
        // sync point. Waiting for the last call to merely be a `startScanning` — what this
        // did before — is satisfied by an opening call already in the log before the
        // disconnect is handled at all: the wait then returned instantly, `endPairingScan`
        // released a radio the reconnect still needed, and the assertion below failed.
        await expectEventually {
            harness.calls.value.filter { $0 == .startScanning([hrServiceUUID]) }.count == 3
        }

        await harness.client.endPairingScan()
        #expect(!harness.calls.value.contains(.stopScanning([hrServiceUUID])))
    }

    /// Start sheet → Start, in the bad order (#586) — `BLECSCClientTests` has the full story. The
    /// sheet's last `endPairingScan` decides to stop; the ride's `startScanning` decides to start
    /// before that stop has landed. The start must not land first.
    @Test("A pairing scan's stop still in flight can't drop the ride's scan")
    func pairingScanStopInFlightKeepsRideScan() async {
        let harness = Harness()
        await harness.client.beginPairingScan()

        harness.scanStopGate.arm()
        var reached = harness.scanStopGate.reached.makeAsyncIterator()
        let sheetCloses = Task { await harness.client.endPairingScan() }
        await reached.next()                                  // the stop is decided and in flight

        // This client publishes nothing when its ambient scan starts, so there's no stream to
        // sync on: the window lets the ride's start decide, and run ahead if it could.
        let rideStarts = Task { await harness.client.startScanning() }
        await allowStrayCallsToLand()
        #expect(harness.calls.value == [.startScanning([hrServiceUUID])])

        harness.scanStopGate.open()
        await sheetCloses.value
        await rideStarts.value
        #expect(harness.requested.value == [hrServiceUUID])
    }

    @Test("A pairing scan re-issues the hardware scan, which is what refresh restarts")
    func pairingScanReissuesTheScan() async {
        let harness = Harness()
        await harness.client.beginPairingScan()
        await harness.client.beginPairingScan()
        #expect(harness.calls.value == [.startScanning([hrServiceUUID]), .startScanning([hrServiceUUID])])

        await harness.client.endPairingScan()
        #expect(!harness.calls.value.contains(.stopScanning([hrServiceUUID])))
    }

    /// The reported bug: a strap switched off stayed in Available for the life of the
    /// process, because `discoveredIDs` was never pruned.
    @Test("A strap that stops advertising leaves the list on the next sweep")
    func staleStrapIsSweptAway() async {
        let harness = Harness()
        let staying = UUID()
        let leaving = UUID()

        await harness.client.beginPairingScan()
        harness.events.yield(.discovered(id: staying, name: "Polar H10", rssi: -55, services: [hrServiceUUID]))
        harness.events.yield(.discovered(id: leaving, name: "Wahoo TICKR", rssi: -70, services: [hrServiceUUID]))
        _ = await harness.devices { $0.count == 2 }

        // The name change is the sync point — see the radar twin for why `count == 2`
        // cannot serve as one here.
        await harness.client.beginPairingScan()
        harness.events.yield(.discovered(id: staying, name: "Polar H10 v2", rssi: -55, services: [hrServiceUUID]))
        _ = await harness.devices { list in
            list.first { $0.id == staying }?.name == "Polar H10 v2"
        }

        await harness.client.beginPairingScan()

        let devices = await harness.devices { $0.map(\.id) == [staying] }
        #expect(devices.map(\.name) == ["Polar H10 v2"])
    }

    /// A connected peripheral stops advertising — normal BLE behaviour, not a sign it
    /// has gone. Sweeping it would delete the row for the strap in use.
    @Test("A connected strap survives a sweep even though it stops advertising")
    func connectedStrapSurvivesSweep() async {
        let harness = Harness()
        let id = UUID()
        await harness.pair(id)

        var status = harness.client.pairingStatus().makeAsyncIterator()
        #expect(await status.next() == false)
        await harness.client.beginPairingScan()
        harness.bringToPaired(id, name: "Polar H10")
        #expect(await status.next() == true)

        await harness.client.beginPairingScan()
        await harness.client.beginPairingScan()

        let devices = await harness.devices { $0.count == 1 }
        #expect(devices[0].id == id)
        #expect(devices[0].name == "Polar H10")
    }

    @Test("Discovery rows carry the heart-rate tag, its role and its lifecycle")
    func discoveryRowsAreTagged() async {
        let harness = Harness()
        let paired = UUID()
        let stranger = UUID()
        await harness.pair(paired)

        harness.events.yield(.discovered(id: stranger, name: "Training partner", rssi: -70, services: [hrServiceUUID]))
        harness.bringToPaired(paired, name: "Polar H10")

        let devices = await harness.devices { list in
            list.first { $0.id == paired }?.connectionState == .active && list.count == 2
        }
        let mine = devices.first { $0.id == paired }!
        #expect(mine.kinds == [.heartRate])
        #expect(mine.roles == [.heartRate])
        #expect(mine.isPaired)

        let theirs = devices.first { $0.id == stranger }!
        #expect(theirs.kinds == [.heartRate])
        #expect(theirs.roles.isEmpty)
        // Nothing is tracked about a strap this client will not adopt.
        #expect(theirs.connectionState == nil)
    }

    /// The S11 row reads its level from `DiscoveredDevice.batteryPercent`, and 0x180F
    /// answers well *after* the connection that carried it. Telling only the
    /// `batteryLevel()` subscribers left that row holding the nil it was built with, so
    /// a paired strap never showed a battery at all.
    @Test("A battery reading refreshes the discovered device list, not just the level stream")
    func batteryReadRefreshesTheDeviceList() async {
        let harness = Harness()
        let peripheralID = UUID()

        await harness.client.setPairedSensor(peripheralID)
        harness.events.yield(.discovered(
            id: peripheralID, name: "Wahoo TICKR", rssi: -50, services: [hrServiceUUID]
        ))
        let before = await harness.devices { $0.count == 1 }
        #expect(before.first?.batteryPercent == nil)

        harness.events.yield(.connected(id: peripheralID))
        harness.events.yield(.servicesDiscovered(
            peripheralID: peripheralID, serviceUUIDs: [hrServiceUUID, batteryServiceUUID]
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

}
