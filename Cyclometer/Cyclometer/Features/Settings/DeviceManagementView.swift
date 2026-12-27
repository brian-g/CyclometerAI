import SwiftUI
import ComposableArchitecture

/// S11 — the Manage Sensors screen pushed from Settings.
///
/// Nothing but the title: everything that is the list lives in `DeviceListView`, so
/// S02 — Add Sensors (#107) can present the same list under its own title and helper
/// text without copying it.
struct DeviceManagementView: View {
    let store: StoreOf<DeviceManagementFeature>

    var body: some View {
        DeviceListView(store: store)
            .navigationTitle("Manage Sensors")
    }
}

/// The device list itself — one flat grouped list of everything discovered or paired,
/// mixing radar, heart rate and CSC (UX.md §S11, `Design.sketch` — S11).
///
/// Flat rather than sectioned by role: role is established at pairing time and shown in
/// the subtitle, and a role-keyed list would have had to invent somewhere to put an
/// unpaired device whose 0x2A5C read has not returned yet. Paired sensors sort to the
/// top, which `listedDevices` already does.
struct DeviceListView: View {
    @Bindable var store: StoreOf<DeviceManagementFeature>

    var body: some View {
        let paired = store.pairedRoles
        let reassignable = store.reassignableIDs
        let locked = store.lockedIDs
        List {
            Section {
                ForEach(store.listedDevices) { device in
                    let roles = paired[device.id] ?? []
                    let isLocked = locked.contains(device.id)
                    DeviceRow(device: device, pairedRoles: roles, isLocked: isLocked) {
                        store.send(
                            roles.isEmpty
                                ? .pairButtonTapped(device.id)
                                : .unpairButtonTapped(device.id)
                        )
                    }
                    // Tapping a combo sensor re-opens the role prompt —
                    // BLE.md §5.0's "reassignable without re-pairing" — and
                    // tapping a locked radar opens the paywall (#790). Rows
                    // with nothing to choose carry no row gesture at all, so the
                    // Pair button is their only tap target: a whole-row gesture
                    // layered over it in a list that re-sorts every sweep is the
                    // suspected route to the pairing nobody tapped (#180).
                    .contentShape(.rect)
                    .gesture(
                        TapGesture().onEnded { store.send(.rowTapped(device.id)) },
                        isEnabled: reassignable.contains(device.id) || isLocked
                    )
                    // VoiceOver doesn't announce a tap gesture, so the unlock is an action.
                    .accessibilityActions {
                        if isLocked {
                            Button("Unlock") { store.send(.rowTapped(device.id)) }
                        }
                    }
                }

                // Always last, and always present: the scan runs for as long as this
                // screen is open, so there is no state in which it has finished. With
                // nothing found this row *is* the empty state, which is why the empty
                // case needs no separate branch — only the footer's extra hint.
                //
                // Except with Bluetooth refused (#596): the scan can never find anything,
                // so "Searching" would be a lie. The row says why, and how to fix it.
                if store.isBluetoothBlocked {
                    BluetoothBlockedRow { store.send(.openSettingsTapped) }
                } else {
                    HStack(spacing: Spacing.sm) {
                        Spacer()
                        ProgressView().controlSize(.small)
                        Text("Searching for sensors…")
                            .font(.subheadline)
                            .foregroundStyle(Color.cyTextSecondary)
                        Spacer()
                    }
                }
            } footer: {
                if store.listedDevices.isEmpty && !store.isBluetoothBlocked {
                    Text("Make sure your sensors are awake and within range.")
                }
            }
        }
        .confirmationDialog($store.scope(state: \.roleDialog, action: \.roleDialog))
        // A separate modifier from the role sheet on purpose: the two are raised back
        // to back on a collision, and one `.confirmationDialog` cannot present the
        // second while the first is still dismissing.
        .alert($store.scope(state: \.collisionAlert, action: \.collisionAlert))
        .sheet(item: $store.scope(state: \.paywall, action: \.paywall)) { paywall in
            PaywallView(store: paywall)
        }
        .refreshable { await store.send(.refreshRequested).finish() }
        .task { await store.send(.task).finish() }
        .onDisappear { store.send(.onDisappear) }
    }
}

/// The scan row's stand-in while Bluetooth is refused (#596): the cause, and the one place
/// the rider can fix it. Settings, because iOS never re-prompts after a refusal.
private struct BluetoothBlockedRow: View {
    let onOpenSettings: () -> Void

    var body: some View {
        VStack(spacing: Spacing.sm) {
            Text("Bluetooth Not Allowed")
                .font(.headline)
                .foregroundStyle(Color.cyTextPrimary)
            Text("Allow Bluetooth for Acme Ride in Settings to find and connect your sensors.")
                .font(.subheadline)
                .foregroundStyle(Color.cyTextSecondary)
                .multilineTextAlignment(.center)
            Button("Open Settings", action: onOpenSettings)
                .tint(.cyPrimary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Spacing.sm)
    }
}

/// One discovered peripheral. The row skeleton is `SensorListRowView`, shared with
/// the Start sheet's Sensors group; what differs is what fills it — this models a
/// *device* that appears and disappears as scanning proceeds and carries a
/// pair/unpair action, rather than a fixed sensor category.
private struct DeviceRow: View {
    let device: DiscoveredDevice
    /// The rider's durable record for this peripheral, empty when it is merely
    /// discovered. Not `device.roles`, which is live tenancy in the reporting client
    /// and so is empty for a paired sensor that is out of range.
    let pairedRoles: Set<SensorRole>
    /// A paired radar while Free (#790).
    let isLocked: Bool
    let onAction: () -> Void

    private var isPaired: Bool { !pairedRoles.isEmpty }

    var body: some View {
        // Shared with the Start sheet, so a sensor type keeps its colour across both
        // lists — heart rate is red wherever the rider meets it.
        let style = SensorRowStyle.device(roles: pairedRoles, kinds: device.kinds)
        return SensorListRowView(
            icon: style.symbol,
            iconTint: style.tint,
            title: device.name ?? "Unknown Sensor",
            subtitle: subtitle
        ) {
            // Battery only for a device that is actually up: a reconnecting sensor's last
            // known level would sit next to a "Reconnecting…" subtitle and read as
            // current. The lock is hidden from VoiceOver because the subtitle says it.
            if isLocked {
                Image(systemName: "lock")
                    .foregroundStyle(Color.cyTextSecondary)
                    .accessibilityHidden(true)
            } else if let battery = device.batteryPercent, device.isConnected {
                SensorBatteryLabel(percent: battery)
            }
            SensorRowButton(isPaired ? "Unpair" : "Pair",
                            tint: isPaired ? .cyDestructive : .cyPrimary,
                            action: onAction)
        }
    }

    /// Roles held, or the connection state while it is still settling — a paired
    /// sensor that hasn't delivered a measurement yet would otherwise look idle.
    private var subtitle: String? {
        guard isPaired else { return nil }
        if isLocked { return "Unlock to use" }
        switch device.connectionState {
        case .active, .connected, .none:
            // Declaration order (radar, HR, speed, then cadence), not alphabetical — it
            // matches how roles are named everywhere else in the app and the specs.
            return SensorRole.allCases
                .filter(pairedRoles.contains)
                .map(\.displayName)
                .joined(separator: " · ")
        case .connecting:    return "Connecting…"
        case .reconnecting:  return "Reconnecting…"
        case .scanning:      return "Searching…"
        case .disconnected:  return "Disconnected"
        }
    }
}

// MARK: - Previews

// All three clients must be overridden. Previews resolve dependencies to `liveValue`
// — there is no `previewValue` on any of them — so without an override the screen
// spins up a real CBCentralManager, and each live stream's empty replay clears its
// slice of the list on appear. Seeding `State.sources` alone cannot survive that.
//
// The populated preview does both: the stub streams are what actually feed the screen
// once `.task` runs, and the seeded state means the rows are still there in any host
// that renders without running `.task` (an image snapshot, for one).

private func stubbedDevices<Client>(
    _ client: inout Client,
    _ keyPath: WritableKeyPath<Client, @Sendable () -> AsyncStream<[DiscoveredDevice]>>,
    _ devices: [DiscoveredDevice]
) {
    client[keyPath: keyPath] = {
        AsyncStream { continuation in
            continuation.yield(devices)
            continuation.finish()
        }
    }
}

#Preview("Manage Sensors") {
    NavigationStack {
        DeviceManagementView(
            store: Store(
                initialState: DeviceManagementFeature.State(sources: [
                    .speedCadence: DeviceDemoData.cscSensors,
                    .radar: DeviceDemoData.radarDevices,
                    .heartRate: DeviceDemoData.hrDevices
                ])
            ) {
                DeviceManagementFeature()
            } withDependencies: {
                var csc = BLECSCClient.testValue
                stubbedDevices(&csc, \.discoveredDevices, DeviceDemoData.cscSensors)
                $0.bleCSCClient = csc

                var radar = VariaRadarClient.testValue
                stubbedDevices(&radar, \.discoveredDevices, DeviceDemoData.radarDevices)
                $0.variaRadarClient = radar

                var hr = BLEHRClient.testValue
                stubbedDevices(&hr, \.discoveredDevices, DeviceDemoData.hrDevices)
                $0.bleHRClient = hr

                $0.permissionsClient = .mock(initial: [.bluetooth: .granted])
            }
        )
    }
}

/// The trial is over (#790): the paired radar is locked, the paired strap isn't.
#Preview("Manage Sensors — radar locked") {
    let store = withDependencies {
        $0.defaultFileStorage = .inMemory
        $0.defaultInMemoryStorage = InMemoryStorage()
    } operation: {
        @Shared(.appPreferences) var preferences
        @Shared(.entitlement) var entitlement
        $entitlement.withLock { $0 = .free }
        $preferences.withLock {
            $0.pairedSensors = [
                PairedSensor(peripheralID: UUID(), role: .radar, displayName: "Varia RTL515"),
                PairedSensor(peripheralID: UUID(), role: .heartRate, displayName: "Polar H10")
            ]
        }
        return Store(initialState: DeviceManagementFeature.State()) {
            DeviceManagementFeature()
        } withDependencies: {
            $0.bleCSCClient = .testValue
            $0.variaRadarClient = .testValue
            $0.bleHRClient = .testValue
            $0.permissionsClient = .mock(initial: [.bluetooth: .granted])
            $0.entitlements = .free
        }
    }
    NavigationStack {
        DeviceManagementView(store: store)
    }
}

#Preview("Manage Sensors — searching") {
    NavigationStack {
        DeviceManagementView(
            store: Store(initialState: DeviceManagementFeature.State()) {
                DeviceManagementFeature()
            } withDependencies: {
                // Every testValue stream finishes without yielding — the empty case.
                $0.bleCSCClient = .testValue
                $0.variaRadarClient = .testValue
                $0.bleHRClient = .testValue
                $0.permissionsClient = .mock(initial: [.bluetooth: .granted])
            }
        )
    }
}

#Preview("Manage Sensors — Bluetooth not allowed") {
    NavigationStack {
        DeviceManagementView(
            store: Store(initialState: DeviceManagementFeature.State(bluetoothPermission: .denied)) {
                DeviceManagementFeature()
            } withDependencies: {
                $0.bleCSCClient = .testValue
                $0.variaRadarClient = .testValue
                $0.bleHRClient = .testValue
                $0.permissionsClient = .mock(initial: [.bluetooth: .denied])
            }
        )
    }
}
