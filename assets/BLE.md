# Cyclometer — BLE Integration Specification
**Version:** 1.2  
**Date:** 2026-05-21  
**Updated:** 2026-11-09 — §6.1: the reconnect ladder has no attempt cap. A sensor out of range for more than 3 min was dropped and never resubscribed when its pending connect completed  
**Updated:** 2026-08-18 — Unified discovery (#98): one `DiscoveredDevice` and one `SensorKind` tag across all three clients; the pairing scan is refcounted per client and held by S11 on all three  
**Updated:** 2026-05-22 — Sensor role model: speed/cadence split at pairing time; `SensorRole` replaces `SensorType.speedCadence`; `SpeedFeature` and `CadenceFeature` replace `SpeedCadenceFeature`  
**Status:** Draft — Pending M2 Engineering Spike Validation  
**Author:** Brian (UX Design) + Claude (Specification)  
**Companion Documents:** `PRD.md §9`, `DataModel.md`, `TCA.md`

---

## 1. Overview

Cyclometer communicates with all external sensors over **Bluetooth Low Energy (BLE)** via Apple's `CoreBluetooth` framework, wrapped in TCA-compatible `BluetoothClient` dependency clients. All BLE operations are abstracted behind protocol boundaries so that every feature is fully testable without physical hardware.

Four sensor roles are targeted for MVP. Speed and cadence use the same underlying BLE profile (CSC `0x1816`) but are treated as independent roles assigned by the rider at pairing time.

| Role | Protocol | Standard | Priority |
|---|---|---|---|
| Radar | Garmin Cycling Radar GATT | Garmin proprietary (publicly documented) | MVP |
| Heart Rate | Heart Rate Profile | Bluetooth SIG `0x180D` | MVP |
| Speed | Cycling Speed and Cadence (CSC) Profile | Bluetooth SIG `0x1816` | MVP |
| Cadence | Cycling Speed and Cadence (CSC) Profile | Bluetooth SIG `0x1816` | MVP |
| Power | Cycling Power Profile | Bluetooth SIG `0x1818` | Phase 3 |

**Speed and Cadence are separate roles, not a single combined sensor type.** A single physical device may serve both roles simultaneously (combo sensor), or a rider may use two separate CSC devices — one for each role. The underlying BLE profile (`0x1816`) and characteristic (`0x2A5B`) is the same in all cases; the CSC payload flags byte (`hasWheelData`, `hasCrankData`) determines which data fields are present in each notification.

---

## 2. Architecture — BLE in TCA

BLE in Cyclometer is structured as a **long-lived `AsyncStream` effect** within TCA, not a delegate callback pattern. Each sensor category has its own `DependencyClient`.

```
BluetoothClient (dependency)
    ├── scan() → AsyncStream<DiscoveredPeripheral>
    ├── connect(id:) → AsyncStream<ConnectionEvent>
    ├── notifications(for characteristicId:) → AsyncStream<Data>
    └── disconnect(id:)

Reducers consume these streams via .run { send in
    for await event in client.connect(peripheralId) { send(.connectionChanged(event)) }
}
```

### Why AsyncStream, not Combine?

- Composable Architecture uses structured concurrency natively
- `AsyncStream` integrates cleanly with `Effect.run` and TCA's `TestStore`
- No Combine cancellable management required — Task cancellation handles cleanup

---

## 3. Garmin Varia Radar — RTL515 / RCT715

### 3.1 GATT Service and Characteristic UUIDs

> **Validation required in M2 spike.** The UUIDs below are sourced from the Garmin BLE specification and open-source implementations (pycycling RDR module). They must be verified against physical hardware before M4 freeze.

| Name | UUID | Type |
|---|---|---|
| Cycling Radar Service | `6A4E3200-667B-11E3-949A-0800200C9A66` | Service |
| Radar Capability | `6A4E3201-667B-11E3-949A-0800200C9A66` | Characteristic — Read |
| Radar Alert | `6A4E3202-667B-11E3-949A-0800200C9A66` | Characteristic — Notify |

The unit may also expose the Battery Service (§14).

### 3.2 Alert Payload Parsing

The Radar Alert characteristic delivers notifications as a variable-length byte array.

```
Byte Layout:
┌────────┬─────────────┬───────────────────────────────────────────┐
│ Byte 0 │   Byte 1    │ Bytes 2–N (variable; 4 bytes per vehicle) │
│ Alert  │  Vehicle    │        Vehicle Records                    │
│ Level  │   Count     │                                           │
└────────┴─────────────┴───────────────────────────────────────────┘

Alert Level (Byte 0):
  0x00 = Clear (L0)
  0x01 = Advisory (L1)
  0x02 = Caution (L2)
  0x03 = Danger (L3)

Vehicle Count (Byte 1): 0x00–0x08

Vehicle Record (4 bytes each):
  Byte 0: Vehicle index (0-based)
  Byte 1: Distance (meters; 0–254; 255 = out of range)
  Byte 2: Closing speed (km/h; signed Int8; positive = approaching)
  Byte 3: Alert sub-level for this specific vehicle (0–3)
```

Swift parsing:
```swift
struct RadarAlertPayload: Sendable {
    let alertLevel: AlertLevel
    let vehicles: [RadarVehicle]

    init?(data: Data) {
        guard data.count >= 2 else { return nil }
        guard let level = AlertLevel(rawValue: Int(data[0])) else { return nil }
        self.alertLevel = level

        let vehicleCount = Int(data[1])
        guard data.count >= 2 + vehicleCount * 4 else { return nil }

        self.vehicles = (0..<vehicleCount).compactMap { i in
            let offset = 2 + i * 4
            guard offset + 3 < data.count else { return nil }
            let index = Int(data[offset])
            let distance = Double(data[offset + 1])
            let closingSpeed = Double(Int8(bitPattern: data[offset + 2]))
            guard let subLevel = AlertLevel(rawValue: Int(data[offset + 3])) else { return nil }
            return RadarVehicle(
                vehicleIndex: index,
                distanceMeters: distance,
                closingSpeedKph: closingSpeed,
                alertLevel: subLevel,
                estimatedSize: .unknown
            )
        }
    }
}
```

### 3.3 Radar Capability Characteristic

Read once on connect to determine device capabilities.

```swift
struct RadarCapabilityPayload: Sendable {
    let maximumVehicleCount: Int          // Typically 8 for RTL515/RCT715
    let supportsCameraControl: Bool       // true for RCT715 (has dashcam)
    let supportsAmplitudeData: Bool       // OQ11 — validate in M2 spike
    
    init?(data: Data) {
        guard data.count >= 1 else { return nil }
        self.maximumVehicleCount = Int(data[0] & 0x0F)
        self.supportsCameraControl = (data[0] & 0x10) != 0
        self.supportsAmplitudeData = (data[0] & 0x20) != 0  // Hypothetical; confirm in M2
    }
}
```

### 3.4 Alert Level → Cyclometer Level Mapping

| Varia Payload Byte 0 | Cyclometer AlertLevel | Action Trigger |
|---|---|---|
| `0x00` | `.clear` | All Clear tone (if prior state was L2/L3) |
| `0x01` | `.advisory` | L1 haptic |
| `0x02` | `.caution` | L2 haptic + Warning tone |
| `0x03` | `.danger` | L3 Core Haptics + Danger tone |

Alert level changes are debounced with a **3-second minimum re-trigger window** per level to prevent alert fatigue on busy roads.

---

## 4. BLE Heart Rate Profile

### 4.1 GATT

| Name | UUID | Type |
|---|---|---|
| Heart Rate Service | `0x180D` | Service |
| Heart Rate Measurement | `0x2A37` | Characteristic — Notify |
| Body Sensor Location | `0x2A38` | Characteristic — Read (optional) |

The strap may also expose the Battery Service (§14).

### 4.2 HR Measurement Payload

The HR Measurement characteristic uses a flags byte to indicate 8-bit vs 16-bit BPM encoding.

```swift
struct HRMeasurementPayload: Sendable {
    let bpm: Int
    let rrIntervals: [Double]             // milliseconds; present if bit 4 of flags set
    // RR intervals not used in MVP; parsed for potential Phase 2 HRV feature

    init?(data: Data) {
        guard data.count >= 2 else { return nil }
        let flags = data[0]
        let is16Bit = (flags & 0x01) != 0

        if is16Bit {
            guard data.count >= 3 else { return nil }
            self.bpm = Int(data[1]) | (Int(data[2]) << 8)
        } else {
            self.bpm = Int(data[1])
        }

        // Parse RR intervals if present (bits 4 set in flags)
        var intervals: [Double] = []
        if (flags & 0x10) != 0 {
            let startOffset = is16Bit ? 3 : 2
            var offset = startOffset
            while offset + 1 < data.count {
                let raw = UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
                intervals.append(Double(raw) / 1024.0 * 1000.0)  // Convert to ms
                offset += 2
            }
        }
        self.rrIntervals = intervals
    }
}
```

---

## 5. BLE Cycling Speed and Cadence (CSC) Profile

### 5.0 Role Assignment at Pairing (S11)

All CSC sensors (`0x1816`) go through role assignment when paired in S11 (Device Management) or S02 (Onboarding — Sensor Pairing).

**Pairing flow:**

```
1. App discovers peripheral advertising CSC service (0x1816)
2. App connects and reads CSC Feature characteristic (0x2A5C)
3. CSCCapabilities parsed from feature flags

   If requiresRoleSelection == true (supports both wheel + crank):
     → Present role sheet to rider:
         "What should this sensor do?"
         [Speed]   [Cadence]   [Both]
     → Rider selects role(s)

   If requiresRoleSelection == false (single capability):
     → Auto-assign: wheel-only → Speed; crank-only → Cadence
     → No prompt shown

4. Check each claimed role against the existing records:

   If a claimed role is already held by another peripheral:
     → Present the replace-or-cancel confirmation, naming the incumbent:
         "Speed is already assigned to Wahoo SPEED."
         [Replace]   [Cancel]
     → Two occupied roles claimed at once ("Both") raise one confirmation naming both
     → Cancel releases the interrogated peripheral and writes nothing

5. Store PairedSensor record(s) in AppPreferences — one per role:
   - Speed   → one record, role .speed
   - Cadence → one record, role .cadence
   - Both    → two records, same peripheralID, different role
```

> **Implemented (#67).** The `pairedSpeedSensorId` / `pairedCadenceSensorId` fields this step used to
> name were replaced by role-keyed `PairedSensor` records (OQDM6); "Both" is a button, not a stored
> value. Records live in the AppPreferences JSON document — DataModel.md §3.7.
>
> Two behaviours worth reading alongside the flow above:
>
> - **Pairing connects holding no roles.** Capabilities aren't known until 0x2A5C answers, and taking
>   roles before the rider has chosen would strip them off whichever sensor currently holds them —
>   knocking a working sensor offline to interrogate a new one. `pair` therefore connects with an
>   empty role set (`Slot.isInterrogating`), and the rider's answer commits via `setRoles`.
> - **The read can go unanswered.** A failed read produces no event at all, so a sensor that doesn't
>   expose 0x2A5C never reaches step 3. The measurement-flags inference survives as the fallback for
>   exactly that case — one pedal stroke later, and only while no authoritative capabilities exist.
> - **Capabilities correct the record, not just the connection.** If a sensor reports it cannot fill a
>   role it is persisted in — a pairing that outlived a firmware change — the client narrows its own
>   slot *and* `DeviceManagementFeature` drops the record. Without the second half every launch
>   reconnects, re-narrows, and the paired row goes on claiming a role the hardware refuses. A
>   peripheral that narrows to no roles at all is unpaired outright, since `setRoles` rejects an empty
>   set. Capabilities that were never read say nothing and correct nothing.

> **Role collision — replace or cancel (2026-08-14, M10).** Step 4 above. One sensor is paired per role
> (DataModel.md §3.7), so a second claimant on an occupied role is a decision the rider makes, not one the
> app makes silently. Three details the flow depends on:
>
> - **Role selection runs before the collision check.** Until 0x2A5C answers and the rider has chosen, the
>   app does not know which roles are being claimed, and so cannot name what would be displaced. A
>   single-capability sensor skips straight to the check.
> - **A partial collision replaces only the colliding role.** An incumbent combo holding Speed and Cadence,
>   displaced on Speed, keeps Cadence and stays connected under it. A peripheral left holding no roles is
>   unpaired outright — same rule as the narrowing case above.
> - **Cancel takes the interrogation path back out.** The peripheral is released rather than left connected
>   holding an empty role set, reusing the release path #68 built for a dismissed role sheet.
>
> The write ordering rule below applies unchanged: Replace pushes `setPairedSensors` first, then `setRoles`
> for both the incumbent and the new sensor.

> **Radar and heart rate pairing (#100).** The flow above is the CSC flow; the other two kinds take a shorter
> one, and the difference is that they have nothing to interrogate.
>
> - **No steps 1–3.** The advertised service *is* the role, so a Pair tap on a radar or a strap goes straight
>   to the collision check at step 4 and writes. Nothing is connected first, so there is no in-flight pairing
>   for Cancel to release — cancelling a radar collision simply leaves the incumbent alone.
> - **One call, not two.** `VariaRadarClient.setPairedSensor` and `BLEHRClient.setPairedSensor` move the gate
>   and the connection identity inside one critical section, so records-before-teardown holds structurally
>   and neither client has an `unpair`. Displacing an incumbent radar is a single `setPairedSensor(newID)`:
>   the same call that adopts the replacement tears the old connection down.
> - **A Pair tap claims every profile the peripheral advertises, in one write.** A device serving CSC as well
>   is still interrogated, and the role prompt still covers only speed and cadence; the unambiguous roles are
>   folded into the same commit, so the collision check runs once over the whole claim. Unpair is the mirror:
>   one row, one button, every record for that peripheral released on every client it reached.
> - **Every write stays scoped to the profiles it touches.** `apply` removes a peripheral's records only
>   within the kinds being claimed, which is #93's rule generalised — a CSC decision must not reach the radar
>   record behind the same UUID, and vice versa.

**Write ordering rule.** `pairedAssignments` inside `BLECSCClient` is the gate `.discovered` consults
before reconnecting anything, and the client drops its lock across every connect and disconnect. So
**`setPairedSensors` must be pushed before any teardown**, never after:

| Action | Correct order | What the other order does |
|---|---|---|
| Unpair | `setPairedSensors` → `unpair` | `unpair` drops the slot but leaves the peripheral in the assignment map; its next advertisement reconnects it holding roles, with no record behind it |
| Reassign a role | `setPairedSensors` → `setRoles` | `setRoles` strips the incumbent's last role and disconnects it; until the new map lands, its next advertisement reconnects it under the old one and takes the role straight back off the sensor the rider chose |

The window is about one advertising interval wide, and the pairing scan is running throughout — this
is a routine race, not a theoretical one. Tests must assert a single interleaved call log; one spy per
endpoint can only show that both were called, which is what let both orderings through review on #67.

**Key rules:**
- Exactly one sensor fills a given role at a time. A second claimant raises the replace-or-cancel confirmation above rather than being appended — there is no arbitration between two paired sensors of the same type, because that state is not reachable.
- The same physical device (same `CBPeripheral.identifier`) may fill both the Speed and Cadence roles simultaneously. Both `SpeedFeature` and `CadenceFeature` will connect to and subscribe to the same peripheral; each reads only its relevant data fields from the shared CSC notification stream.
- When a dedicated speed sensor and a combo sensor are both paired, and the combo is assigned Cadence-only, `SpeedFeature` connects to the dedicated sensor and `CadenceFeature` connects to the combo sensor. Both are active simultaneously.
- Role can be reassigned in S11 without re-pairing; the peripheral UUID is retained.

### 5.1 GATT

| Name | UUID | Type |
|---|---|---|
| Cycling Speed and Cadence Service | `0x1816` | Service |
| CSC Measurement | `0x2A5B` | Characteristic — Notify |
| CSC Feature | `0x2A5C` | Characteristic — Read |
| Sensor Location | `0x2A5D` | Characteristic — Read |

The sensor may also expose the Battery Service (§14).

### 5.2 CSC Measurement Payload

```swift
struct CSCMeasurementPayload: Sendable {
    // Wheel revolution data (speed)
    let cumulativeWheelRevolutions: UInt32?
    let lastWheelEventTime: UInt16?        // 1/1024s units

    // Crank revolution data (cadence)
    let cumulativeCrankRevolutions: UInt16?
    let lastCrankEventTime: UInt16?        // 1/1024s units

    init?(data: Data) {
        guard data.count >= 1 else { return nil }
        let flags = data[0]
        let hasWheelData = (flags & 0x01) != 0
        let hasCrankData = (flags & 0x02) != 0

        var offset = 1
        if hasWheelData {
            guard data.count >= offset + 6 else { return nil }
            cumulativeWheelRevolutions = UInt32(data[offset])
                | UInt32(data[offset + 1]) << 8
                | UInt32(data[offset + 2]) << 16
                | UInt32(data[offset + 3]) << 24
            lastWheelEventTime = UInt16(data[offset + 4]) | UInt16(data[offset + 5]) << 8
            offset += 6
        } else {
            cumulativeWheelRevolutions = nil
            lastWheelEventTime = nil
        }

        if hasCrankData {
            guard data.count >= offset + 4 else { return nil }
            cumulativeCrankRevolutions = UInt16(data[offset]) | UInt16(data[offset + 1]) << 8
            lastCrankEventTime = UInt16(data[offset + 2]) | UInt16(data[offset + 3]) << 8
        } else {
            cumulativeCrankRevolutions = nil
            lastCrankEventTime = nil
        }
    }
}
```

### 5.3 Speed and Cadence Calculation

Speed and cadence are derived from successive measurement pairs using cumulative revolution delta and time delta. Each calculator is independent — `SpeedFeature` maintains its own wheel calculator state; `CadenceFeature` maintains its own crank calculator state. When one peripheral serves both roles, each feature holds a separate calculator instance reading from the same notification stream.

```swift
/// Independent calculator instances — one per role, not one per peripheral.
/// SpeedFeature holds CSCSpeedCalculator.
/// CadenceFeature holds CSCCadenceCalculator.
struct CSCCalculator: Sendable {  // shared base — specialised below
    var previousWheelRevs: UInt32 = 0
    var previousWheelEventTime: UInt16 = 0
    var previousCrankRevs: UInt16 = 0
    var previousCrankEventTime: UInt16 = 0
    var wheelCircumferenceMM: Int                // From AppPreferences (DataModel.md §3.6)

    /// Returns speed in m/s. Returns nil if delta is invalid (sensor glitch, rollover edge case).
    mutating func updateSpeed(revs: UInt32, eventTime: UInt16) -> Double? {
        let revDelta = rolloverSafeSubtract32(revs, previousWheelRevs)
        let timeDelta = rolloverSafeSubtract16(eventTime, previousWheelEventTime)
        previousWheelRevs = revs
        previousWheelEventTime = eventTime

        guard timeDelta > 0, revDelta > 0 else { return nil }
        let timeSec = Double(timeDelta) / 1024.0
        let distanceM = Double(revDelta) * Double(wheelCircumferenceMM) / 1000.0
        return distanceM / timeSec
    }

    /// Returns cadence in RPM. Returns nil if delta is invalid.
    mutating func updateCadence(revs: UInt16, eventTime: UInt16) -> Double? {
        let revDelta = rolloverSafeSubtract16(revs, previousCrankRevs)
        let timeDelta = rolloverSafeSubtract16(eventTime, previousCrankEventTime)
        previousCrankRevs = revs
        previousCrankEventTime = eventTime

        guard timeDelta > 0 else { return nil }
        let timeSec = Double(timeDelta) / 1024.0
        return Double(revDelta) / timeSec * 60.0
    }

    private func rolloverSafeSubtract32(_ current: UInt32, _ previous: UInt32) -> UInt32 {
        current >= previous ? current - previous : UInt32.max - previous + current + 1
    }

    private func rolloverSafeSubtract16(_ current: UInt16, _ previous: UInt16) -> UInt16 {
        current >= previous ? current - previous : UInt16.max - previous + current + 1
    }
}
```

---

## 6. Connection State Machine

Each BLE peripheral (Radar, HR, CSC) manages its own connection state independently. The state machine is identical for all sensor types.

> **Discovery is not adoption (2026-08-14, M10).** `.discovered` connects only to a peripheral the rider has
> paired — the client consults its paired-record map first, and a device that is merely nearby is reported to
> the discovery stream and otherwise ignored. `BLECSCClient` works this way since #67 (`pairedAssignments`
> gates every reconnect).
>
> `VariaRadarClient` and `BLEHRClient` did not. Both connected to the first peripheral advertising
> their service whenever `targetPeripheralID` was nil, which is how M2 got data on screen before any pairing UI
> existed. It had two consequences worth naming, since neither is visible until a second device is in range:
> the app would adopt a stranger's Varia or a training-partner's strap at a group start, and there was no record
> behind the connection for S11 to show or the rider to unpair.

> **Implemented (#97).** Both clients now hold a `pairedPeripheralID` gate, pushed by `AppFeature` at launch
> from `AppPreferences.pairedSensor(for:)`, and report every peripheral they see on a `discoveredDevices`
> stream whether or not it is paired. Three details the shipped shape adds to the sketch above:
>
> - **`setPairedSensor` is one endpoint, and §5.0's ordering rule does not apply to it.** The rule exists
>   because `pairedAssignments` and the CSC teardown are separate calls the caller has to order. A
>   single-slot client has no partial-role case — "removed from the gate" and "should be disconnected" are
>   the same question — so `setPairedSensor(nil)` moves the gate and the connection identity in one
>   critical section. Records-before-teardown holds structurally, and there is no caller obligation to get
>   wrong. There is no `unpair` on either client.
> - **The gate is a separate field from `targetPeripheralID`.** Ride finish calls `disconnect()`, which
>   clears the connection identity; a pairing stored in the same field would silently die every ride. The
>   same split is why `.stateChanged(.poweredOff)` clears the target and leaves the gate alone.
> - **The launch push arms the gate; it does not connect.** `BLECentral.connect` is a no-op for a peripheral
>   CoreBluetooth has not discovered, and there is no retrieve-by-identifier or state restoration (§13). So
>   "reconnects with no screen open" means the next scan reconnects without the Sensors screen having to be
>   open — the same guarantee `BLECSCClient` gives. `setPairedSensor` connects immediately only when the
>   peripheral is already in the client's session inventory, which is what makes S11's Pair button act at
>   once instead of waiting for the next advertisement.
>
> Between this change and #100 both gates were permanently closed and neither sensor connected. That was the
> intended M10 sequencing, not a regression left standing: no migration was possible, because the auto-adopted
> peripheral was never persisted and inferring a record from "whatever is connected" would have reintroduced
> exactly the bug this removed. S11 now writes both records (#100), so the rider arms each gate deliberately.

> **Unified discovery (#98).** The gap above was wider than "no rows on S11": `BLECentral` issues a *filtered*
> scan, and the only pairing scan anyone started was `bleCSCClient.beginPairingScan()`. Radar and HR were
> therefore not scanned for at all outside a ride, so there was no route to a record of either even once #100
> could write one. `DeviceManagementFeature` now depends on all three clients and holds one pairing scan open
> per client. Three things the shape depends on:
>
> - **One `DiscoveredDevice` across all three clients.** `BLECSCClient.DiscoveredSensor` was folded into it —
>   a screen showing one flat list cannot hold two row types — and it gained `kinds: Set<SensorKind>`, the
>   service tag §8 below now names. Each client emits a single-element set; the feature unions them when it
>   dedupes by `CBPeripheral.identifier`, so a peripheral advertising two supported services is one row
>   carrying both tags rather than two rows each claiming half of what it can do. `ConnectionState` and
>   `Capabilities` moved to `Models/` to make that possible, with typealiases left inside the clients.
> - **`roles` is live tenancy; the durable record is `AppPreferences`.** The single-slot clients report
>   `[.radar]` / `[.heartRate]` whenever the peripheral matches their gate, which is what their old `isPaired`
>   flag meant; `BLECSCClient` reports the slot's roles, so a paired sensor out of range reports none. The
>   Paired section is therefore built from `pairedSensors`, never from the streams — that is what keeps an
>   out-of-range sensor listed and unpairable rather than dropping it into Available with a Pair button.
> - **`stopScanning` *and* `disconnect` are both refcounted now.** `BLEClient.requestedServices` is a plain
>   set with no per-caller refcount, and both endpoints on both single-slot clients released their service
>   UUID unconditionally. Ride finish would have silently blinded an open Sensors screen. Each client now
>   carries `pairingScanCount` beside an explicit `isScanning`, and only their sum releases the radio — the
>   pattern `BLECSCClient` has held since #68. Pull-to-refresh is `beginPairingScan` then `endPairingScan` per
>   client: `beginPairingScan` unconditionally re-issues the hardware scan, which is what makes CoreBluetooth
>   re-advertise peripherals it has already reported, and taking the extra reference first means the refcount
>   never reaches zero mid-refresh.
>
> Pairing spans all three kinds since #100. The radar and HR write path is §5.0's "Radar and heart rate
pairing" note; a radar or a strap needs no interrogation, so its Pair tap goes straight to the collision
check.

> **Battery has to re-broadcast the device list (2026-08-19).** `DiscoveredDevice.batteryPercent` is read
> from a client field, and 0x180F answers well *after* the connection that carried it — so a client that
> stores the level and tells only its `batteryLevel()` subscribers leaves the S11 row holding the `nil` it
> was built with, permanently. `BLECSCClient` never had the bug: its level lands in the slot and
> `recomputeRoleStatesLocked` broadcasts from there. Both single-slot clients did, for radar and heart rate
> alike, and now call `broadcastDiscoveredLocked()` from `setBattery`. The rule for any new field on
> `DiscoveredDevice`: whatever mutates it must broadcast, or the list silently pins the value it was born
> with.

> **Discovery has to expire (#98 follow-up).** `discoveredIDs` was an inventory that was never pruned, so a
> sensor switched off stayed in Available for the life of the process. There is no "lost peripheral" callback
> to react to: `BLECentral` scans without `CBCentralManagerScanOptionAllowDuplicatesKey`, so CoreBluetooth
> reports each peripheral **once per scan session** and a device that goes quiet simply stops arriving.
>
> Restarting the session is therefore the only way to re-establish what is still there — and `beginPairingScan`
> already restarts it. Each call now rotates a **scan generation**: whatever failed to re-advertise during the
> generation just ended is dropped. `DeviceManagementFeature` drives a `clock.timer` at
> `sweepInterval` (10s) while S11 is open, sending the same `.refreshRequested` the rider's pull sends, so a
> device leaves the list at worst two intervals after it actually went. Duplicate-allowed scanning was rejected:
> it would give per-second precision at a battery cost Apple explicitly warns against, for a screen the rider
> has open for seconds at a time.
>
> **A connected peripheral stops advertising.** That is normal BLE behaviour, not evidence it has gone, so the
> sweep exempts whatever the client currently holds — `slots.keys` for CSC, `targetPeripheralID` for the
> single-slot clients. Without that exemption the sweep would delete the row for the very sensor in use. A
> paired peripheral that is merely *absent* is not exempt: it has genuinely left, and the Paired section is
> rebuilt from `AppPreferences.pairedSensors` anyway, so it stays listed and unpairable regardless.

```
                    ┌──────────────┐
          ┌────────▶│ disconnected │◀────────────────────────┐
          │         └──────┬───────┘                         │
          │                │ scan()                          │
          │ timeout/       ▼                                 │
          │ user      ┌─────────┐                       connection
          │ unpair    │ scanning │                       permanently
          │           └────┬────┘                       lost / user
          │                │ peripheral discovered           unpaired
          │                ▼                                 │
          │         ┌────────────┐                           │
          │         │ connecting │                           │
          │         └─────┬──────┘                          │
          │ failed        │ connected                        │
          └───────────────┼──────────────────────────────────┘
                          ▼
                   ┌───────────┐
                   │ connected │ ──▶ enable notifications
                   └─────┬─────┘
                         │ notifications enabled
                         ▼
                  ┌─────────────┐
                  │   active    │ ──▶ data streaming
                  └──────┬──────┘
                         │ signal loss
                         ▼
                  ┌──────────────┐
                  │ reconnecting │ (exponential backoff)
                  └──────┬───────┘
                         │ reconnected
                         ▼
                  ┌─────────────┐
                  │   active    │
                  └─────────────┘
```

### 6.1 Reconnection Policy (Exponential Backoff)

```swift
// BLEReconnectLadder
static func reconnectDelay(attempt: Int) -> Duration {
    .seconds(min(1 << min(attempt, 5), 30))   // 1, 2, 4, 8, 16, then 30 s
}
```

`VariaRadarClient` and `BLECSCClient` both run this ladder through one helper, `BLEReconnectLadder.run(clock:isStillReconnecting:connect:)` (#558). Each client supplies only its own "still reconnecting?" check and its `connect` call. They used to carry near-identical copies of the loop, and the 2026-11-09 bug below came from the copies drifting apart: only CSC had the cap. `BLEHRClient` has no ladder; it reconnects by rescanning (§4). The ladder stops when its task is cancelled, when the check says the sensor is no longer reconnecting, or when the clock's sleep throws for any reason. The old loops used `try? await clock.sleep`, so a sleep that threw without the task being cancelled would have re-issued `connect` in a hot loop. **It has no attempt cap:** a paired sensor stays `.reconnecting` until it reconnects, the rider unpairs it or moves its roles to another sensor, Bluetooth turns off, or the ride finishes (Finish calls each client's `disconnect()`, #417). A drop leaves no connection request pending, because `BLECentral` connects without CoreBluetooth's auto-reconnect option. The ladder's first `connect()`, 1 s after the drop, places a request that never times out and completes whenever the peripheral comes back in range. That request usually restores the link. Later attempts are idempotent nudges for when it was cleared.

**Why no cap.** The spec used to give up after 10 attempts (~3 min) and drop the sensor to `.disconnected`. On the 2026-11-09 ride the rider walked out of range for ~3.5 min. `BLECSCClient` gave up and released the speed and cadence slots. The pending connect still completed when the rider came back, but a `.connected` event for a released slot is ignored. So the link came up with no notify subscription, and speed and cadence stayed dark for the rest of the ride. The radar, which never had the cap, reconnected. Stopping for longer than 3 minutes is normal on a ride, and how long a sensor stays out of range doesn't tell us it's lost.

**A CSC sensor with no roles is released on a drop, not reconnected (#558).** A slot holds no roles only while it is being interrogated: the rider tapped Pair and hasn't chosen a role yet (§5.0). Nothing on the dashboard depends on it, and with no cap the ladder would chase it forever, so a drop removes the slot and disconnects it. The rule keys on the empty role set, not on the interrogation flag, so a sensor that holds roles keeps reconnecting even while it is being re-read. If the rider goes on to choose a role, `setRoles` creates a fresh slot and connects it.

A drop before the 0x2A5C answer arrives means the answer never will. The Sensors screen, and onboarding S02, which runs the same `DeviceManagementFeature` reducer, watch for this. When the pending sensor's row in the CSC list goes from a connection state to none and has no capabilities, the screen ends the pairing in flight. The rider can then tap Pair again. Without that, the screen would wait forever, and with a pairing in flight every other Pair tap and reassignment is refused.

**Removing a CSC slot always releases its connection (#558).** Every path that removes a slot also calls `bleClient.disconnect(id, "csc")`: `unpair`, `disconnect()` (which ride finish calls, #417), the last pairing scan ending with no ride (#585), a role moved to another sensor, capabilities (read from 0x2A5C or inferred from a measurement) that leave a sensor no role, the no-role drop above, and standing down when Bluetooth is off, unauthorized or unsupported. In that last case CoreBluetooth has already dropped every link, and the call is there to keep `BLECentral`'s owner list true. `BLECentral` drops the "csc" owner and, if no other client still owns the peripheral, calls `cancelPeripheralConnection`. Apple's header says that call "cancels an active or pending connection". So on a powered-on central, a connect request this client placed *before* the release is cancelled along with it. On the stand-down path the central is not powered on, and the header doesn't say what a cancel does there. If a pending request survived the power-off and later completed, the no-slot `.connected` backstop in the next paragraph would let it go. A connect placed *after* the release is the exception, covered in the next paragraph. A `.connected` that was already queued when the slot went finds no slot and is let go (next paragraph), and the cancel queued behind it takes the link down. If another client (heart rate on a combo device) still owns the peripheral, the link stays up for that client, as it should.

**A link that comes up for a peripheral the client no longer holds is let go (#558).** Disconnecting on release can't close one window by itself. A ladder rung, or `setRoles`, checks its slot under the client's lock and calls `connect` only after the lock is dropped, because the transport call is async. A release that lands in between queues its cancel first, and the connect lands after it. So `.connected` for a peripheral with no CSC slot calls `bleClient.disconnect(id, "csc")`, and `VariaRadarClient` and `BLEHRClient` do the same for a peripheral that isn't their target (HR since #592: its `.discovered`, `connect(_:)` and `setPairedSensor` claim the target under the lock and connect after it is dropped, so an unpair or `disconnect()` can land in between). For a peripheral only another client wants, the call is a no-op, because `BLECentral` cancels only when no owner is left.

What this guarantees is narrower than "never": a link that comes up for a released slot is let go as soon as it comes up, whatever the ordering. Until then the stray request stays pending, with "csc" registered against the peripheral. If the peripheral never comes back in range, it can stay that way for the rest of the session. One narrow race also remains. A stray `.connected` handled just as `pair()` or `setRoles` creates a new slot for the same peripheral can release that slot's fresh connect. A slot with roles then comes back through the ladder. An interrogating slot is released by the no-role rule, and the rider taps Pair again. HR has the same race with a `setPairedSensor` that re-claims the strap, and no ladder: the cancel's `.disconnected` clears the target, and the rescan that follows reconnects it if a scan is wanted, or the next ride's scan does.

The alternative was to re-adopt a `.connected` for any peripheral in `pairedAssignments` that has no slot. It was rejected because the paired map outlives a slot on purpose: `disconnect()` (the all-sensors teardown ride finish runs) and Bluetooth-off both clear slots and keep the pairings, so re-adoption would bring a sensor back that was deliberately stood down. It would also leave the owner bookkeeping wrong for every link that never completes.

### 6.2 Disconnection During Active Ride

| Sensor Role | Consequence | Recovery |
|---|---|---|
| Radar | Sidebar shows "Radar offline" grayed state; L1 advisory haptic fires once | Auto-reconnect (backoff) |
| HR | Source switches to Apple Watch (if available); source badge updates; banner shown | Auto-reconnect (backoff) |
| Speed | Source switches to GPS-derived speed when readings stop (see below); source badge updates; banner shown, rate-limited | Auto-reconnect (backoff); the first reading switches back |
| Cadence | Cadence widget shows "--"; no fallback source available | Auto-reconnect (backoff) |

**Speed fallback is driven by data, not connection state (#390).** Every speed reading restarts a 5 s watchdog (`SpeedFeature.staleDataWindow`); when it expires, the display switches to GPS. `.reconnecting` and `.active` don't drive it. A link flapping every few seconds used to restart and cancel a connection timer on each event, which held the last reading for up to 58 s. A terminal `.disconnected` still switches at once.

- **Why 5 s.** Sensors notify at ~1 Hz, and `CSCCalculator` stays silent for at most 3 frames on an unbroken link. Two duplicates come before the 0 at a stop. The first moving frame after a stop re-primes it and resets the duplicate count, so one wheel turn at a stop (creeping at a light) is a re-prime plus two duplicates before the next 0: 4 s between readings. Each link drop resets the calculator, so a drop at a stop, or a reconnect over ~2 s while moving, falls back even on a healthy sensor.
- **Banner.** "Switched to GPS for speed — <sensor> not responding" for the watchdog, "… disconnected" for a terminal disconnect. A flapping sensor falls back every cycle, so the banner shows at most once per 5 min (`fallbackBannerCooldown`). A terminal disconnect is always announced.

**Shared peripheral disconnection:** If one peripheral serves both Speed and Cadence roles, disconnection triggers both consequences simultaneously — GPS speed fallback activates and cadence shows "--" — in a single banner: "Speed sensor disconnected — using GPS speed; cadence unavailable."

**Cadence clears on stale data, not connection state (#456).** Every cadence reading restarts a 5 s watchdog (`CadenceFeature.staleDataWindow`); when it expires, cadence shows "--". `.reconnecting` and `.active` don't drive it. A link flapping every few seconds used to restart and cancel a 10 s grace timer on each event, which held the last reading on screen and in the track. A terminal `.disconnected` still clears at once. Why 5 s: sensors notify at ~1 Hz, and `CSCCalculator` is silent for at most 3 frames on an unbroken link. The first stroke after a stop re-primes it and resets the duplicate count, so one crank turn mid-coast is a re-prime plus two duplicates before the next 0: 4 s between readings.

---

## 7. BluetoothClient Protocol — TCA Dependency

```swift
import Dependencies
import Foundation

/// TCA dependency client for all BLE operations.
/// The live implementation uses CoreBluetooth.
/// The test/preview implementation uses mock data generators.
@DependencyClient
struct BluetoothClient: Sendable {

    // MARK: - Scanning

    /// Start scanning for peripherals advertising the specified service UUIDs.
    var startScan: @Sendable ([CBUUID]) async -> Void = { _ in }

    /// Stop scanning.
    var stopScan: @Sendable () async -> Void = {}

    /// Stream of discovered peripherals. Emits on each new advertisement.
    var discoveredPeripherals: @Sendable () -> AsyncStream<DiscoveredPeripheral> = {
        AsyncStream { _ in }
    }

    // MARK: - Connection

    /// Connect to a peripheral by UUID. Returns a stream of connection events.
    var connect: @Sendable (UUID) -> AsyncStream<BLEConnectionEvent> = { _ in
        AsyncStream { _ in }
    }

    /// Disconnect from a peripheral.
    var disconnect: @Sendable (UUID) async -> Void = { _ in }

    // MARK: - Data

    /// Enable notifications for a characteristic and receive data stream.
    /// peripheralId: UUID of the connected peripheral.
    /// characteristicUUID: the CBUUID of the characteristic to subscribe to.
    var notifications: @Sendable (UUID, CBUUID) -> AsyncStream<Data> = { _, _ in
        AsyncStream { _ in }
    }

    /// One-time read of a characteristic (for capability reads on connect).
    var readCharacteristic: @Sendable (UUID, CBUUID) async throws -> Data = { _, _ in Data() }
}

struct DiscoveredPeripheral: Sendable, Identifiable {
    let id: UUID                          // CBPeripheral.identifier
    let name: String?
    let rssi: Int
    let advertisedServiceUUIDs: [CBUUID]
    var cscCapabilities: CSCCapabilities? // Non-nil for CSC sensors; drives role assignment UI
}

/// Capabilities read from CSC Feature characteristic (0x2A5C) on connect.
/// Shipped as `BLECSCClient.Capabilities` (#67), with two corrections to the sketch below:
/// the init is failable, and the field is read as 16-bit little-endian.
struct CSCCapabilities: Sendable {
    let supportsWheelRevolutions: Bool    // bit 0 — can serve Speed role
    let supportsCrankRevolutions: Bool    // bit 1 — can serve Cadence role

    /// Failable, not `featureData.first ?? 0`. An empty payload is a broken frame,
    /// not a sensor reporting "supports nothing" — defaulting it to zero would strip
    /// both roles off a working sensor.
    init?(featureData: Data) { … }

    /// Role assignment behavior based on capabilities:
    /// - Both true  → ask rider: Speed, Cadence, or Both
    /// - Wheel only → auto-assign Speed; no question asked
    /// - Crank only → auto-assign Cadence; no question asked
    var requiresRoleSelection: Bool { supportsWheelRevolutions && supportsCrankRevolutions }

    /// The roles this hardware can fill — what `setRoles` is validated against.
    var supportedRoles: Set<SensorRole> { … }
}

/// The role a BLE peripheral plays in Cyclometer.
/// Speed and Cadence are separate roles even when served by a single physical CSC device.
/// Shipped as `Models/SensorRole.swift` (#93), with two corrections to the sketch below:
/// `Hashable, CaseIterable` are required (Set<SensorRole> and the S11 subtitle order),
/// and `unknown` is gone — a role not representable in a PairedSensor has no persisted
/// raw value worth reserving. DataModel.md §3.7 is authoritative for the persisted
/// contract; `SensorRole.cscRoles` is what gates this client's half of it.
enum SensorRole: String, Codable, Hashable, CaseIterable, Sendable {
    case radar
    case heartRate
    case speed      // CSC profile — reads wheel revolution data only
    case cadence    // CSC profile — reads crank revolution data only
    case power      // Phase 3
}

enum BLEConnectionEvent: Sendable {
    case connected
    case notificationsEnabled
    case disconnected(reason: BLEDisconnectReason)
    case reconnecting(attempt: Int, delay: TimeInterval)
}

enum BLEDisconnectReason: Sendable {
    case signalLoss, userInitiated, pairingFailed, unknownError(code: Int)
}
```

### 7.1 TCA Dependency Registration

```swift
extension BluetoothClient: DependencyKey {
    static let liveValue = BluetoothClient.live   // CoreBluetooth implementation
    static let testValue = BluetoothClient.mock   // Mock streams for TestStore
    static let previewValue = BluetoothClient.preview // Pre-scripted scenarios for Xcode Previews
}

extension DependencyValues {
    var bluetooth: BluetoothClient {
        get { self[BluetoothClient.self] }
        set { self[BluetoothClient.self] = newValue }
    }
}
```

---

## 8. Sensor Discovery — Service UUID Lookup

During scan, Cyclometer advertises interest in all three sensor service UUIDs simultaneously. Discovered peripherals are classified by the services they advertise.

> **Implemented (#98)** as `SensorKind` (`Models/`) plus its `serviceUUID` mapping and
> `SensorKind.kinds(advertising:)` in `Clients/BLE/BLEServiceUUIDs.swift`, replacing the file-private copies
> each client used to keep. Two departures from the sketch below: the enum holds only the kinds the app
> actually scans for, so Phase 3 power is absent rather than filtered out at the call site; and the
> characteristic UUIDs stayed private to their clients, since nothing outside a client needs them. The
> classification result is the `kinds` tag on `DiscoveredDevice` — see §6.

```swift
extension BluetoothClient {
    enum ServiceUUIDs {
        static let radar = CBUUID(string: "6A4E3200-667B-11E3-949A-0800200C9A66")
        static let heartRate = CBUUID(string: "180D")
        static let cyclingSpeedCadence = CBUUID(string: "1816")
        static let cyclingPower = CBUUID(string: "1818")  // Phase 3

        static var allMVP: [CBUUID] { [radar, heartRate, cyclingSpeedCadence] }
    }

    enum CharacteristicUUIDs {
        // Radar
        static let radarCapability = CBUUID(string: "6A4E3201-667B-11E3-949A-0800200C9A66")
        static let radarAlert = CBUUID(string: "6A4E3202-667B-11E3-949A-0800200C9A66")

        // Heart Rate
        static let hrMeasurement = CBUUID(string: "2A37")
        static let bodySensorLocation = CBUUID(string: "2A38")

        // CSC
        static let cscMeasurement = CBUUID(string: "2A5B")
        static let cscFeature = CBUUID(string: "2A5C")
    }
}
```

---

## 9. Mock Client — Testing and Previews

```swift
extension BluetoothClient {
    /// Mock client with controllable event streams for TCA TestStore and Xcode Previews.
    static func mock(
        scenario: MockBLEScenario = .singleVehicleApproach
    ) -> BluetoothClient {
        var client = BluetoothClient()
        client.notifications = { peripheralId, characteristic in
            AsyncStream { continuation in
                Task {
                    for payload in scenario.payloadSequence(for: characteristic) {
                        try? await Task.sleep(for: .milliseconds(500))
                        continuation.yield(payload)
                    }
                    continuation.finish()
                }
            }
        }
        // ... connect, disconnect, scan mocks
        return client
    }
}

enum MockBLEScenario {
    case noVehicles             // L0 throughout; all clear tones only
    case singleVehicleApproach  // L1 → L2 → L3 → L0 sequence; primary testing scenario
    case multipleVehicles       // 4 simultaneous vehicles at varying distances
    case sensorDisconnect       // Connects, streams 10 points, then disconnects
    case reconnectSuccess       // Disconnects, then reconnects after 3 backoff attempts
    case hrOnlyRide             // HR only; no speed/cadence; GPS speed fallback
    case allSensorsActive       // All three sensor types simultaneously

    func payloadSequence(for characteristic: CBUUID) -> [Data] {
        // Returns pre-scripted Data payloads for the given characteristic
        // Used by TestStore and Previews
        switch (self, characteristic) {
        case (.singleVehicleApproach, BluetoothClient.CharacteristicUUIDs.radarAlert):
            return MockPayloads.singleVehicleApproach
        case (.noVehicles, BluetoothClient.CharacteristicUUIDs.radarAlert):
            return MockPayloads.noVehicles
        default:
            return []
        }
    }
}

enum MockPayloads {
    // L1: 1 vehicle at 80m, 20 km/h closing
    static let singleVehicleApproach: [Data] = [
        Data([0x01, 0x01, 0x00, 80, 20, 0x01]),  // L1, 1 vehicle, index 0, 80m, 20 km/h, advisory
        Data([0x02, 0x01, 0x00, 50, 35, 0x02]),  // L2, 1 vehicle, 50m, 35 km/h, caution
        Data([0x03, 0x01, 0x00, 20, 55, 0x03]),  // L3, 1 vehicle, 20m, 55 km/h, danger
        Data([0x00, 0x00]),                       // L0, 0 vehicles, clear
    ]

    static let noVehicles: [Data] = Array(repeating: Data([0x00, 0x00]), count: 20)
}
```

---

## 10. OQ2 — Garmin SDK Evaluation Criteria (M2 Spike)

During M2, the engineering team must evaluate whether Garmin's `ConnectIQ` mobile SDK (or any Garmin-specific iOS framework) provides a meaningful abstraction over raw CoreBluetooth for Varia integration.

**Evaluation matrix:**

| Criterion | Raw CoreBluetooth | Garmin SDK (if available) |
|---|---|---|
| UUID discovery validation | Manual hardware testing | SDK may provide correct UUIDs |
| Payload parsing documentation | pycycling + open-source reference | SDK may provide typed payloads |
| Reconnection handling | Custom implementation required | SDK may handle transparently |
| TestStore compatibility | Full (mock client wraps it) | May require adapter layer |
| Dependency footprint | Zero (framework built-in) | Adds third-party dependency |
| Garmin BLE Program requirement | May still be required for private chars | SDK access may require program membership |

**Recommendation trigger:** If the Garmin SDK provides validated UUID constants and typed payload parsing for the RTL515/RCT715, adoption is justified. If it's primarily a device management layer (ConnectIQ app distribution), raw CoreBluetooth remains the correct approach.

**M2 spike deliverable:** One-page SDK evaluation report with go/no-go recommendation, appended to this document.

---

## 11. BLE Permissions and Privacy

### Required Info.plist Keys

```xml
<key>NSBluetoothAlwaysUsageDescription</key>
<string>Cyclometer uses Bluetooth to connect to your cycling sensors including, heart rate sensor, speed, cadence, power, and radar.</string>
```

`NSBluetoothPeripheralUsageDescription` is **not** required. It was deprecated in iOS 13 and applies only to apps acting as a BLE *peripheral*; Cyclometer is central-only. An earlier revision of this spec listed it in error.

Background mode declarations are covered in §13.

### CBCentralManagerState Handling

```swift
switch centralManager.state {
case .poweredOn:
    // Begin scan or reconnect
case .poweredOff:
    // Inform user; suspend all BLE operations
case .unauthorized:
    // Direct user to Settings; show onboarding permission prompt
case .unsupported:
    // Device does not support BLE — should not occur on any supported iPhone
case .resetting, .unknown:
    // Wait for state update; retry
}
```

App must **not crash** when Bluetooth permission is denied. The `RadarFeature` gracefully shows "Radar not available — enable Bluetooth in Settings" when CBCentralManager reports `.unauthorized`.

---

## 12. Testing Acceptance Criteria

| Test | Assertion |
|---|---|
| Radar payload parses correctly for 0–8 vehicles | `RadarAlertPayload(data:)` returns correct `AlertLevel` and `[RadarVehicle]` for all vehicle counts |
| Malformed payload returns nil | Payloads with insufficient bytes return `nil` gracefully |
| CSC speed calculation correct | Known revolution/time pairs produce correct m/s (within 0.01 m/s) |
| CSC rollover handled | `UInt32.max` → `0x0000` revolution sequence computes correct positive delta |
| CSC cadence calculation correct | Known crank revolution/time pairs produce correct RPM |
| HR payload parses 8-bit BPM | Single byte BPM read correctly |
| HR payload parses 16-bit BPM | Two-byte BPM read correctly per flags |
| Reconnection backoff sequence | Delays follow 1s, 2s, 4s, 8s, 16s, 30s, 30s... pattern |
| Reconnection has no attempt cap | Past the old 10-attempt cap the role stays `.reconnecting`; a late connect resubscribes and the role returns to `.active` |
| Log gate admits the first sample | `LogSampleGate.admit` is true on its first call, whatever the uptime |
| Log gate holds one line per bucket | A 4 Hz stream over 10s admits exactly 10 lines |
| Log gate does not halve a jittering 1 Hz stream | Samples drifting either side of a 1s spacing all admit — the reason for bucketing over an interval gate |
| Log gate survives a backwards clock | A jump backwards admits rather than stalling the gate shut |
| Speed disconnection during ride | GPS fallback activates; source badge updates; banner shown |
| Speed readings stop on a live link | GPS fallback after `staleDataWindow`; a flapping link doesn't delay it; one wheel turn at a stop (0, nil, nil, nil, 0) doesn't fall back; one banner per cooldown |
| Cadence disconnection during ride | Cadence shows "--"; no fallback; banner shown |
| Cadence readings stop on a live link | Cadence shows "--" after `staleDataWindow`; a flapping link doesn't delay it; coasting (nil, nil, 0), or one crank turn mid-coast (0, nil, nil, nil, 0), doesn't clear |
| Shared peripheral disconnection | Both speed fallback and cadence "--" fire; single combined banner |
| CSC capabilities: wheel-only sensor | Auto-assigned Speed role; no role sheet shown |
| CSC capabilities: crank-only sensor | Auto-assigned Cadence role; no role sheet shown |
| CSC capabilities: combo sensor | Role sheet shown with Speed / Cadence / Both options |
| 0x2A5C read is issued | Requested against 0x1816 when the CSC characteristics are discovered, independently of whether 0x2A5B is present |
| Malformed 0x2A5C payload | Ignored — capabilities stay unknown and no role is released |
| Sensor never answers 0x2A5C | Measurement flags narrow the roles instead, once data flows |
| Pairing does not disturb a working sensor | Interrogating a new peripheral leaves the incumbent's roles and connection untouched |
| Role reassignment releases the old role | Both → Cadence strips Speed from the same peripheral (`setRoles` assigns, never unions) |
| Unpaired sensors are never connected | A discovered peripheral with no `PairedSensor` record is listed but not connected |
| Pairings survive relaunch | Records pushed via `setPairedSensors` at launch reconnect on the next advertisement |
| Unpair pushes before releasing | The call log is `setPairedSensors` then `unpair`, not merely both — see the ordering rule below |
| Reassignment pushes before moving the role | The call log is `setPairedSensors` then `setRoles` |
| Occupied role raises the confirmation | Claiming a role another peripheral holds writes nothing and presents replace-or-cancel; the call log is empty until the rider answers |
| A single-capability sensor still collides | Auto-assignment skips the role sheet but not the check — the confirmation is raised with no role prompt before it |
| One confirmation, never one per role | Both against two occupied roles raises a single prompt naming both incumbents |
| Replace pushes before moving the role | The call log is `setPairedSensors` then one `setRoles` for the claimant — the client subtracts the role from the incumbent's slot in the same lock |
| A partial collision keeps the other role | An incumbent combo displaced on Speed retains its Cadence record and stays connected under it |
| Cancel releases the interrogated peripheral | The call log is `unpair` alone — no `setPairedSensors`, because nothing was ever written for an in-flight pairing |
| Cancelling a reassignment releases nothing | With no pairing in flight the incumbent keeps what it had; the call log is empty |
| An out-of-range incumbent is still named | The confirmation names it from `PairedSensor.displayName`, since it appears on no discovery stream |
| Narrowed capabilities correct the record | A persisted role the hardware reports it cannot fill is dropped from `pairedSensors`, not only from the live slot |
| Narrowing to no roles releases the sensor | The last surviving role going away unpairs the peripheral outright |
| Narrowing is silent without a contradiction | Records inside the advertised capabilities, and peripherals that never answered the read, are left alone |
| Pairing a radar or a strap needs no interrogation | The record is written and `setPairedSensor(id)` pushed on the tap; no role sheet, nothing left in flight |
| A radar collides like any other role | A second radar raises replace-or-cancel; Replace is one `setPairedSensor(newID)` and the incumbent needs no release of its own |
| Cancelling a radar collision releases nothing | Nothing was connected to interrogate, so the incumbent is left exactly as it was and the call log is empty |
| A Pair tap claims every profile advertised | A peripheral serving CSC and radar writes both records from one answer, and only the CSC role reaches `BLECSCClient` |
| Unpair releases every role the peripheral holds | Records for all kinds are dropped and each client it reached is told — CSC as `setPairedSensors` then `unpair`, the single-slot clients as `setPairedSensor(nil)` |
| A write stays inside the profiles it claims | Reassigning a CSC role leaves the same peripheral's radar record intact, and the reverse |
| Pairing an undiscovered peripheral does nothing | With no row to read `kinds` from there is no evidence of what it is; nothing is written and nothing is connected |
| A battery reading refreshes the device list | The level arrives after the connection, so `setBattery` re-broadcasts — otherwise the S11 row keeps the nil it was built with |
| The Start sheet scans while it is open | One `beginPairingScan` per client on appear, so its Connected / Searching badge reports something the rider can act on |
| That scan is balanced on every exit | Cancel, swipe and Start Ride all release it. Owned by `AppFeature` around the presentation — a release sent from inside a `@Presents` child arrives after the state is nil and is dropped |
| The ride scans for a paired role the sheet didn't connect | `BLECSCClient.startScanning` skips only when it is already scanning, or a slot exists and every paired role holds one; with no slots it always scans. With separate speed and cadence sensors the sheet may connect only the one that is awake; the ride's scan keeps the radio on for the other after the sheet's scan ends (#417) |
| Scan calls land in decision order | Each client enqueues its scan start or stop on a `ScanCallSequence` inside the lock that decided it, so the calls reach the central in that order. The Start sheet's last pairing-scan stop can't land after the ride's start and drop the service (#586) |
| Pairing scans stop in the background and under the ride dashboard | At `.background`, and while the dashboard is up (#800), every client withdraws its pairing scan unless its own ambient scan (`isScanning`) holds the radio, and reissues it at `.active` or when the dashboard closes, without starting a new generation; `.inactive` alone moves nothing, and the refcount is never touched (§13.3, #418) |
| A dropped strap creates no scan | HR's `.disconnected` rescans only if its ambient scan or an unsuspended pairing scan already wants the radio, and never sets `isScanning` (§13.3, #418) |
| A pairing scan's connections end with it | When the last pairing scan ends with no ride, CSC and radar drop every connection and stop every reconnect ladder, keeping the pairings. `AppFeature` sets `setRideActive(true)` before it releases the Start sheet's scan, so Start Ride keeps the sheet's sensors (§13.3, #585) |
| Nothing auto-connects with nothing wanting it | CSC and radar connect a paired sensor on discovery, or from `setPairedSensor(s)`, only while a pairing scan is open, their ambient scan runs, or a ride is active; otherwise it is listed and left alone. Explicit `setRoles` / `pair` / `connect` aren't gated (§13.3, #585) |
| One pairing is interrogated at a time | A Pair tap while `pendingPairing` is set is refused, so a cancel cannot release the wrong peripheral |
| A CSC answer does not displace a strap | Unambiguous roles fold into the role prompt's answer only where unoccupied; an occupied one is left alone rather than raising a prompt about a role the rider never chose |
| Combo sensor assigned Both | SpeedFeature and CadenceFeature both connect to same peripheral UUID |
| Speed-only peripheral + combo Cadence-only | Both features active simultaneously on different peripherals |
| Radar sidebar hidden when no radar paired | `RadarFeature.State.isPaired == false` → sidebar absent |
| Radar sidebar shows offline state | `RadarFeature.State.connectionState == .reconnecting` → grayed offline indicator |
| All scenarios testable via MockBLEScenario | TestStore can run all 7 mock scenarios without hardware |

---

## 13. Background Execution and State Restoration

> **Decision note — issue #71 (M6 spike).** Recorded 2026-08-03. This section is the output of the
> spike; it is a decision record, not a design proposal. Later milestones may supersede it, but should
> do so explicitly rather than by drift.

### 13.1 Status of the evidence

The spike's questions were answered **by reasoning from documented platform behavior, not by
measurement on hardware.** No physical iPhone with a paired Varia / HR strap / CSC sensor was available
when this note was written. Q1–Q3 below are therefore marked *unverified* and each carries a concrete
test to run when hardware is available. The decisions in §13.3 are deliberately biased toward the
option that is safe if the reasoning turns out to be wrong.

### 13.2 Questions

**Q1 — With only the `location` background mode, do CoreBluetooth notifications keep arriving while the app is backgrounded?** *(unverified)*

Probably yes, for the duration of a ride. `LocationClient` sets `allowsBackgroundLocationUpdates = true`
and `pausesLocationUpdatesAutomatically = false`, so an active ride keeps the process *running* rather
than suspended, and CoreBluetooth delegate callbacks continue to be delivered to a running process.
The failure mode is not backgrounding but *suspension*, and location updates prevent suspension.

This is load-bearing but fragile: it means BLE liveness is a side effect of the GPS session. If a rider
denies location, or a future non-recording mode runs without GPS, BLE would silently stop working in the
background. That fragility is the reason §13.3 adopts `bluetooth-central` even though Q1 alone may not
require it.

> **To verify:** start a ride, lock the screen for 10+ minutes, then `log collect --device --last 1h`
> and filter subsystem `xyz.acmeapps.ride`. The sensor clients log one `csc` line and one `hr`
> line per sensor per second, so a continuous stream of them across the locked window confirms it.
> See §15 for why the rate is one a second and not one per notification.

> **Correction (#212, 2026-09-07).** Until #212 this paragraph read "the sensor clients log every
> notification", and the procedure could not have worked as written. Those lines were `logger.info`,
> which os_log holds in memory and never writes to the store — a `.logarchive` collected minutes
> after ride 2026-09-06 held 4,276 radar frames and not one speed, cadence or HR sample. The
> procedure is valid from #212 onward; any earlier attempt to run it was reading an absence that
> meant nothing.

**Q2 — Does scanning work while backgrounded without `bluetooth-central`?** *(unverified)*

No. Background scanning is gated on the `bluetooth-central` background mode independently of whether
the process is alive. This is the question that decides the milestone: a rider who starts a ride with a
sensor powered off, pockets the phone, and then powers the sensor on will never see it discovered.

Note that when background scanning *is* permitted, it operates under two restrictions the current
implementation already satisfies: an explicit service-UUID filter is required (`BLECentral.rescan`
always passes one), and `CBCentralManagerScanOptionAllowDuplicatesKey` is ignored (never set).

> **To verify:** start a ride with the CSC sensor powered off, lock the screen, power the sensor on,
> and watch for the `discovered "…"` log line.

**Q3 — Does reconnection work while backgrounded?** *(unverified)*

Yes, and it is the most robust of the three. `startReconnect` re-issues `connect(peripheralID:)` rather
than rescanning, and a pending connection request placed while the peripheral is out of range stays
pending and completes when it returns — iOS honors this even when the app is not running. `BLECentral`
retains discovered peripherals in `discovered`, so reconnect-by-UUID needs no fresh scan.

> **To verify:** with the screen locked, power-cycle a connected sensor and confirm the backoff-ladder
> log lines appear and the sensor returns to `.active`.

**Q4 — Does an `.ambient`-category tone play while backgrounded?**

No — and this is a real gap in the current audio design, not merely a background-mode question.
`AudioClient.liveValue` is still stubs, so nothing is broken *yet*, but Audio.md §"AVAudioSession
Configuration" specifies `.ambient` for the All Clear and Warning tones so they respect the silent
switch. The `.ambient` category is both silenced by the hardware switch *and* non-functional for
background playback. Under the spec as written, **a rider with the phone in a jersey pocket and the
screen locked would hear no Warning tone** — which is precisely the scenario Audio.md's
"jersey-pocket audible" requirement targets.

Adding the `audio` background mode is necessary but not sufficient to fix this: `.ambient` will still
not play backgrounded. The resolution requires an M4 decision about the L2 category, and iOS provides
no API to read the silent-switch position, so "respect the switch" and "play while backgrounded" cannot
both be satisfied by category choice alone. **Handed to M4 (#33) as an open design question.**

> **Resolved 2026-11-03.** Every tone plays on `.playback` with `.mixWithOthers` and rings through the
> Silent switch (`Audio.md §AVAudioSession Configuration`). The `audio` key had been dropped from
> `UIBackgroundModes` in #329, and that day's ride logged 42 radar tones refused while backgrounded
> ("does not have background entitlement"); it is back.

### 13.3 Decisions

**1. Adopt `bluetooth-central`. — Done, this issue.**

Q2 is the reason. The cost is one `Info.plist` key; the alternative is a category of silent mid-ride
failure that no test would catch. It also decouples BLE liveness from the GPS session, removing the
Q1 fragility.

**2. Adopt `audio`. — Done, this issue.**

Required for any ride-time alert tone to be audible with the screen locked. The plist key is claimed
here so M4 does not have to relitigate the background-mode question while designing tone playback;
the `.ambient` problem in Q4 is M4's to resolve.

**3. Defer `CBCentralManager` state restoration to M7. — Deferred.**

State restoration matters only when iOS *terminates* the app and later relaunches it into the
background on a BLE event. Today that relaunch would reconnect a radar into an app with no ride to
attach it to: `CoreDataStack` has no checkpointing, so PRD §12's "CoreData checkpoint every 30 seconds"
is unimplemented and a terminated ride is already lost. Restoring the BLE half of a state whose other
half is gone buys nothing a rider can perceive.

This is not a claim that restoration is unnecessary — it is a claim that it is **premature**. It is
also cheap to reverse, being one options dictionary at a single call site.

> **Revisit trigger:** M7, when TrackPoint recording and CoreData checkpointing land. Restoration
> becomes worthwhile at exactly the point where a terminated ride is recoverable.

**4. Pairing scans stop in the background. — Done, #418.**

`bluetooth-central` lets *any* scan run in the background, not just the ride's. A pairing scan exists to
feed a screen — the Start sheet's sensor rows, the Sensors list — and nobody sees a screen in the
background, so it has no business on the radio there. Before this, a Sensors list left open after a ride
kept all three clients scanning for 24 minutes with the phone pocketed, its 10 s sweep restarting the scan
each time the system woke the app.

The rule: **no pairing scan stays on the radio while the scene is in `.background`; a client's own ambient
scan, if one is running, is left alone.** `AppFeature.scenePhaseChanged` calls `setPairingScansSuspended(true)`
on all three clients at `.background` and `false` at `.active`. The ride dashboard does the
same (#800): it covers whatever screen holds the scan, and a ride started with the Sensors list open leaves the
list up beneath it, so opening the dashboard suspends and closing it resumes. A suspended client withdraws its service UUID
from the radio unless its ambient scan (`isScanning`) still wants it — it then logs that its ambient scan keeps
the radio — and on return reissues the scan if any pairing scan is still open, so a screen that was showing
sensor status shows it live again.

So what scans in the background is what holds an ambient flag, with one exception below, and each flag is
meant to belong to a ride:

| Client | `isScanning` set by | Cleared by |
|---|---|---|
| HR | `startScanning()`, from `ActiveRideFeature`'s `.task` | `stopScanning()`; `disconnect()` at ride finish |
| Radar | `startScanning()`, from `ActiveRideFeature`'s `.task`, only from `.disconnected` | `stopScanning()`; `disconnect()` at ride finish |
| CSC | `startScanning()`, from `SpeedFeature` / `CadenceFeature` at ride start, unless already scanning or a slot exists and every paired role holds one — so also beside a slot the Start sheet connected when another paired role has none (#417) | `stopScanning()`; `disconnect()` at ride finish (#417); the radio going off, unauthorized or unsupported |

Nothing else sets a flag. HR's `.disconnected` handler used to: a strap dropping set `isScanning` and rescanned,
ride or no ride, so a strap a pairing scan had connected after a ride left behind a scan nobody owned — it
outlived the Sensors screen and survived backgrounding as if it were ambient. Since #418 a drop restarts the
scan only if one is already wanted (the ambient scan, or a pairing scan that isn't suspended) and never sets the
flag; mid-ride nothing changes, because the ride's `startScanning` holds the flag until finish. The CSC and
radar reconnect ladders only `connect` and never scan.

All three flags are cleared at ride finish: `RideEnd.releaseDevices`, an `AppFeature` effect (#725), calls `disconnect()` on the HR,
radar and CSC clients (CSC since #417), and each `disconnect()` withdraws its service unless an unsuspended
pairing scan still wants it. So a ride leaves no ambient scan behind, and a Sensors list opened afterwards holds
the only scan — which backgrounding then takes off the radio.

The exception is CSC across a Bluetooth cycle. When the radio goes off, CSC clears its flag but leaves its
service in `BLECentral`'s requested set, and the central rescans that set on power-on. So after a Bluetooth
off/on mid-ride, CSC scans with no flag set until something withdraws the service — at the latest ride
finish's `disconnect()` — so it is a mid-ride edge only.

- **Suspended in the clients, not released by each holder.** `pairingScanCount` never moves, so every
  holder's begin/end pair — the Start sheet's in `AppFeature`, S11's `.task` / `.onDisappear`, its sweep —
  balances on every path, including a sheet closed or a ride started while backgrounded. Releasing and
  re-taking per holder would have put a "do I hold it right now?" flag on every release path.
- **`.background`, not `.inactive`.** Notification Centre, the app switcher, an incoming call and system
  alerts pass through `.inactive` and straight back; stopping and restarting every scan on each would be
  churn for nothing. Every real exit from the app reaches `.background`.
- While suspended, `beginPairingScan` only counts — it issues no scan and rotates no generation, which with
  no scan running would sweep away every row — and `stopScanning`, `disconnect` and `endPairingScan` treat a
  suspended pairing scan as not wanting the radio.
- **Resume restarts the scan without starting a new generation.** The generation open at backgrounding can be
  under a second old, and judging staleness over it would drop every row not re-sighted in that window, to
  reappear a moment later. It carries on through the suspension and the next sweep judges it.
- Connections are not touched. A sensor a pairing scan connected (the paired gate admits it on discovery)
  stays connected through the suspension, and if it drops the CSC and radar ladders keep reconnecting it by
  UUID, in the background too, until the screen holding the scan closes (decision 5).

**5. A pairing scan's connections end with it. — Done, #585.**

The paired gate connects whatever a pairing scan finds, and before this nothing outside a ride ever let go:
a sensor the Start sheet connected stayed connected after Cancel, and when it slept its ladder (uncapped since
#557) redialled it by UUID for the rest of the process, waking the app in the background.

The rule: **when the last pairing scan ends and no ride is running, the CSC and radar clients drop every
connection and stop every reconnect ladder; the pairings stay.** It lives in `endPairingScan`, on the count
reaching 0, and shares its teardown with `disconnect()`. HR is left out: it has no ladder, and since #418 a
dropped strap stays dropped with no scan wanting it.

- **No connection records why it exists**, so "what the scan made" is "everything, when no ride needs it". A
  slot from `setRoles`, `pair` or a ride scan looks the same as one from a pairing scan.
- **An explicit ride flag, not `isScanning`.** `setRideActive(Bool)` on both clients, set by `AppFeature`,
  which owns the ride. `isScanning` is false for a whole ride in exactly the case to protect: CSC's
  `startScanning` skips when the sheet already holds every paired role, and the radar's skips unless
  `.disconnected`.
- **Claim before release.** On Start Ride and on a resumed ride, `AppFeature` concatenates `setRideActive(true)`
  ahead of the sheet's three `endPairingScan`s. The ride's own `startScanning` runs in effects that
  `activeRide(.task)` spawns, unordered with the release, so it can't be what keeps the connections. Finish
  clears the flag. Ride finish's `disconnect()` has already dropped everything, so clearing it matters only
  to a Sensors list opened mid-ride and closed afterwards.
- **An interrogation in flight is safe while Sensors is open**, because its own hold keeps the count above 0
  and the 10 s sweep goes begin → end. Leaving the screen mid-interrogation drops it; on return, the replayed
  device list shows the row without a connection and `interrogationWasReleased` ends `pendingPairing`, so Pair
  works again.
- **Nothing auto-connects with nothing wanting it.** The drop runs once, on the count reaching 0, so a
  connection made after it would have nothing left to drop it. Examples: an advertisement already queued on
  the client's event loop, the power-on rescan, a Sensors refresh effect that runs begin → end after the
  screen closed, or `setPairedSensor(s)` re-adopting a sensor seen earlier. So the two auto-connect paths,
  `.discovered` and `setPairedSensor(s)`, connect a paired sensor only while a pairing scan is open
  (suspended or not), the client's ambient scan runs, or a ride is active. The sensor is still listed, and
  the pairing still cached, so the next scan connects it. Explicit requests (`setRoles`, `pair`, the radar's
  `connect`) are a caller's decision and aren't gated. The reconnect ladder only runs for an existing
  connection, which the drop cancels.
- **Onboarding ends its own scan.** S02's Next completes onboarding, and `AppFeature` nils `onboarding`
  straight away, so the device list's `.onDisappear` arrives at an absent child and `ifLet` drops it.
  `SensorPairingFeature` sends `.deviceManagement(.onDisappear)` before `.delegate(.next)`; before, every
  client's count stayed at 1 for the first session and no release reached 0.
- **Not at `.background`.** #577's review ruled out disconnecting there: it would take an interrogation slot
  from an open Sensors list, would have to be ordered against the suspension, and would race the launch-time
  resume. So a Sensors list left open as the phone is pocketed keeps its connections, and their ladders, until
  it closes.

### 13.4 What adopting restoration would require

Recorded now so the M7 issue can be written from it rather than re-derived.

| Change | Location |
|---|---|
| Pass `CBCentralManagerOptionRestoreIdentifierKey` at manager construction | `BLECentral.init` — `Clients/BLE/BLEClient.swift` |
| Implement `centralManager(_:willRestoreState:)`, rehydrating `discovered` from `CBCentralManagerRestoredStatePeripheralsKey` | `BLECentral` |
| Reassign `peripheral.delegate = self` on every restored peripheral — CoreBluetooth does not restore delegates | `BLECentral` |
| Rebuild `connectionOwners`, which is **not** restorable from CoreBluetooth — the owner set is Cyclometer's own ref-count and must be reconstructed from persisted `PairedSensor` records. **The data exists as of #67**: `AppPreferences.cscAssignments` gives peripheral → roles, and `BLECSCClient.setPairedSensors` is already the launch-time path that consumes it. Radar and HR owners come from the same records via their own clients (#97) | `BLECentral` + persistence |
| Rebuild per-client state: `CSCClientState.slots` (roles, calculators, names) and the radar client's target peripheral | `BLECSCClient`, `VariaRadarClient` |
| Re-establish notification subscriptions, or verify restored peripherals arrive with `isNotifying` already true | all three sensor clients |
| Decide restoration behavior when no ride is active — a relaunch that reconnects sensors with no ride running should stand down rather than hold connections open | `AppFeature` |

The fourth row is the substantive one and the reason this waits for #67: the connection ref-count is a
Cyclometer invariant with no CoreBluetooth equivalent, so restoration is not well-defined until paired
sensors are persisted.

### 13.5 Resulting `Info.plist`

```xml
<key>UIBackgroundModes</key>
<array>
    <string>audio</string>
    <string>bluetooth-central</string>
    <string>location</string>
</array>
```

No restore identifier is set, consistent with decision 3.

---

## 14. Battery Service (0x180F)

Every sensor profile in this spec sits on a device that may also expose the Bluetooth SIG
Battery Service. Battery level therefore belongs to the *peripheral*, not to the radar, HR or
CSC profile — all three clients run one shared handshake (`BatteryService` in
`Clients/BLE/BatteryService.swift`) rather than three copies of it.

### 14.1 GATT

| Name | UUID | Type |
|---|---|---|
| Battery Service | `0x180F` | Service |
| Battery Level | `0x2A19` | Characteristic — Read, optionally Notify |

Not advertised, so it does not join any scan filter: it is discovered after connect.

### 14.2 Payload

One byte, `0`–`100` percent. Values above 100 are rejected rather than clamped — a sensor
answering `0xFF` is reporting a fault, not a full charge, and a bogus "255%" on a sensor row is
worse than no battery label.

### 14.3 Read policy — read once per connection, notify where offered

On `.connected` the client includes `0x180F` in the same `discoverServices` call as its own
profile service. A second call would work, but `didDiscoverServices` broadcasts the peripheral's
*full* accumulated service list, so it would re-fire the profile characteristic's
discover → notify chain.

Once `0x2A19` is discovered the client issues both a `readValue` and a
`setNotifyValue(true, …)`. The read guarantees a level on sensors that only support reads; the
subscription keeps it live on the majority that push on change. A sensor that does not support
notify ignores the subscription and the connect-time reading stands. No polling: battery moves
slowly, and the Start sheet is opened at the point in a ride where a fresh value matters.

The level is cleared on disconnect. It is re-read on reconnect rather than held, so a row never
shows a level that predates the gap.

### 14.4 Exposure

| Client | Endpoint | Granularity |
|---|---|---|
| `VariaRadarClient` | `batteryLevel() -> AsyncStream<Int?>` | The one radar |
| `BLEHRClient` | `batteryLevel() -> AsyncStream<Int?>` | The one strap |
| `BLECSCClient` | `batteryLevel(SensorRole) -> AsyncStream<Int?>` | Per role — speed and cadence can be different devices |

All replay on subscribe, as the connection-state streams do. Replay matters more here: the level
is read once per connection, so a subscriber arriving afterwards would otherwise learn nothing
until the next reconnect. `nil` means unknown — disconnected, or a sensor without `0x180F`.

`BLECSCClient.DiscoveredSensor` also carries `batteryPercent` for the per-device rows on S11.

Rendered by `SensorBatteryLabel` (UX.md §S05.1 "the battery level if supported"), which picks the
SF Symbol by level and tints at or below `SensorHealthReport.lowBatteryPercent` (20%) with `cyRatingBad`.

### 14.5 Sensor health (#391)

At ride end, each paired device gets a verdict on the ride, built from data the clients already
receive. The code is `Models/SensorHealth.swift` (`SensorHealthReport`, `SensorHealthLog`), recorded by
`SensorHealthFeature`.

- **Battery:** the *lowest* level reported over the ride, ignoring the `nil` sent on every
  disconnect. A sagging coin cell reads high between transmissions and collapses under radio load,
  so the latest reading says nothing. It is low at or below 20%.
- **Link:** supervision-timeout disconnects (`CBError.connectionTimeout`, code 6) from a paired
  peripheral, from `BLEClient.linkTimeouts()`, counted only while the ride is recording. During a
  pause the phone may sit at the edge of range, where a healthy sensor times out too. The link is
  unreliable at 5 or more inside any 5-minute window, i.e. one a minute sustained.
- **Calibration:** on 2026-10-07 a Wahoo SPEED read 87 → 10 → 95 → 0 in its first two minutes and
  dropped 180 times in 21 minutes, about 43 per window. The cadence sensor beside it dropped none.
- A low battery outranks an unreliable link, because it is the more specific cause. An unreliable
  link alone names no cause.
- The verdict is per peripheral, saved in `AppPreferences.sensorHealth` and keyed by peripheral,
  not by role, so a role change on S11 leaves it alone.
- A device that reaches `.active` (HR: notifying) or reports a battery level gets a fresh verdict,
  so a sensor without `0x180F` is cleared by a clean ride. One that never shows up keeps its
  previous verdict, so a dead cell that never connects is not cleared.
- It is surfaced on S05.1 (the next ride's Start sheet) and S10 (UX.md).
  S05.1 hides a radar's low-battery verdict while the radar is connected and reads above 20% (#707):
  every supported Varia has a rechargeable Li-ion cell with a fuel gauge, which does not sag like a
  coin cell, so a high reading means it was charged. The saved verdict is left as it is, for S10.
- Mid-ride, `SensorHealthFeature` also keeps each role's live status (`.active`, HR: notifying), for
  S05's Sensors button and sheet (#464, #466): a device is missing while any of its roles isn't
  active, and low while connected once its ride minimum above is at or below 20%. Low latches for
  the ride on that minimum, for the reason the verdict uses it.

---

## 15. Logging and Diagnostics

Everything the app logs goes to one subsystem, `xyz.acmeapps.ride`, under a per-area category.
Stream it live with Console.app or the Xcode console; retrieve it after an untethered ride with
`log collect --device --last 1h`.

| Category | Written by |
|---|---|
| `ble` | `BLEClient`, `BatteryService` |
| `radar` | `VariaRadarClient` |
| `csc` | `BLECSCClient` |
| `hr` | `BLEHRClient` |
| `location`, `healthkit`, `permissions`, `persistence`, `audio`, `recording` | the non-BLE clients and `ActiveRideFeature` |

### 15.1 Level policy — `.notice` persists, `.info` does not

**`os_log` writes `.notice` and above to the persisted store. `.info` and `.debug` live in a memory
ring buffer and are gone by the time anyone runs `log collect`.** That is the whole policy, and it
decides every level in the BLE clients:

- **Anything needed to reconstruct a ride afterwards is `.notice`.** Per-sample sensor telemetry,
  connection lifecycle, parse failures, role changes. There is no `.info` anywhere under
  `Clients/BLE/`, and CI fails the build if one appears — nothing else can catch it, since no test
  can observe an `os.Logger`.
- **`.debug` is for what only helps while tethered.** Currently one call site: radar frames
  carrying no target.
- **A `.notice` on a per-notification path must be rate-limited.** `LogSampleGate` admits at most
  one line per whole second of `ProcessInfo.processInfo.systemUptime`. It buckets rather than
  measuring the interval since the last line, so a nominally-1 Hz sensor whose packets jitter
  either side of a second is not silently halved.
- **Build a raw-frame hex string inside the log interpolation, never into a `let` above it.**
  `OSLogMessage` takes its arguments as `@autoclosure`, so an interpolated `Data.loggableHex` costs
  nothing at a disabled level. A hoisted `let` runs on every notification whatever the level.

> **The gate has no bypass, deliberately (#212).** A draft admitted any frame whose emitted values
> changed shape, so a rate dropping out could never be the sample the gate discarded.
> `CSCCalculator.update` withholds a rate on five routine paths — priming, a stopped counter below
> `zeroThreshold`, a zero time delta, re-priming after a stop, and an over-cap spike — so the shape
> flips on every stop-and-go and the bound below would not hold. At one line a second a dropout is
> visible within a second anyway.

### 15.2 Persisted entry budget

Per riding hour, subsystem `xyz.acmeapps.ride`:

| Source | Level | Gate | Entries per hour |
|---|---|---|---|
| Radar frame, no target | `.debug` | — | 0 persisted |
| Radar frame, ≥1 target | `.notice` | none — 8 Hz while a vehicle is in range | 0 – 28,800; ~3,800 at the traffic measured on ride 2026-09-06 |
| Radar frame, parse failed | `.notice` | none | 0 in normal operation |
| Radar first frame of a connection | `.notice` | one per connection | a handful |
| Radar liveness summary | `.notice` | 1 / 60 s | 60 |
| CSC measurement | `.notice` | ≤1/s per peripheral | ≤3,600, or ≤7,200 with separate speed and cadence sensors |
| HR measurement | `.notice` | ≤1/s | ≤3,600 |
| Battery (0x180F) | `.notice` | sensor-driven, on change | typically <10 |
| Scan, discovery, connection, reconnect | `.notice` | per event | ~200 |
| **Typical ride** | | | **~11,000** |
| **Worst case** | | | **~40,000** |

Radar frames carrying a target are the one unbounded row, and deliberately so: at 8 Hz a vehicle
closing at 16 m/s is sampled every 2 m, and that resolution is what the vehicle-pass defects in
#207–#209 were diagnosed from. The volume is set by traffic, not by the app. Every other row is
bounded by the app.

> **Where these numbers come from (#212).** A `.logarchive` collected after ride 2026-09-06
> (11:55–12:10 EDT) held **4,330** persisted entries. **4,275** of them were `VariaRadarClient`
> alert frames at a sustained **8.01 Hz** — 98.7% of everything the app wrote — of which **3,710**
> carried no target at all. Parse failures, the reason the frame log exists: **zero**. Speed,
> cadence and HR samples: **zero**, all three logged at `.info`. A quiet hour therefore cost about
> 29,000 entries, all of them `alert frame [..] → 0 target(s)`, and bought no telemetry.
>
> Dropping empty frames to `.debug` is what removes that floor. It costs the evidence that the
> radar is alive at all, which is why two lines replace it: one raw frame per connection, and a
> summary a minute. `parseAlert` returns `[]` rather than nil for a frame it reads as empty, so a
> payload layout wrong in a way that yields no threats would otherwise log nothing at any level —
> and §3.1's alert characteristic numbering is still marked unvalidated.

---

*Cyclometer BLE Integration Spec v1.4 · 2026-09-07*
