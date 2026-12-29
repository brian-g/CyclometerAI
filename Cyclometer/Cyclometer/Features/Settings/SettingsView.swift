import SwiftUI
import ComposableArchitecture

/// S12. Each section reads the store itself; the numeric fields are `NumericEntryRow`s, which own
/// their focus and commit on blur (#439). The zones are summary rows, each pushing its editor (#714).
struct SettingsView: View {
    @Bindable var store: StoreOf<SettingsFeature>

    var body: some View {
        Form {
            if store.showsUnlockRow {
                UnlockSection(store: store)
            }
            GeneralSection(store: store)
            ZonesSection(store: store)
            AccountsSection(store: store)
            AboutSection()
            if store.isDebugMenuShown {
                DebugSection(store: store)
            }
        }
        .navigationTitle("Settings")
        .sheet(item: $store.scope(state: \.paywall, action: \.paywall)) { paywall in
            PaywallView(store: paywall)
        }
        .task { await store.send(.task).finish() }
        // A dim preview the slider never ended gives the rider's brightness back (#471).
        .onDisappear { store.send(.dimPreviewEnded) }
    }
}

/// The Settings tab's stack, driven by `SettingsFeature.path` so S12.1's Disconnect can pop it
/// (#629). Shaped like the detail-column stacks of `RidesSplitView` and `RoutesSplitView`.
struct SettingsNavigationStack: View {
    @Bindable var store: StoreOf<SettingsFeature>
    /// Hides Start Ride while a ride records, as every tab does.
    var isStartRideHidden: Bool = false
    var onStartRide: () -> Void = {}

    var body: some View {
        NavigationStack(path: $store.scope(state: \.path, action: \.path)) {
            SettingsView(store: store)
                .startRideToolbarItem(isHidden: isStartRideHidden, action: onStartRide)
        } destination: { pathStore in
            switch pathStore.case {
            case .stravaAccount(let accountStore):
                AccountsView(store: accountStore)
            }
        }
    }
}

/// Unlock Acme Ride (#789), with what's left of the trial under it. A tap opens the paywall.
private struct UnlockSection: View {
    let store: StoreOf<SettingsFeature>

    var body: some View {
        Section {
            Button { store.send(.unlockRowTapped) } label: {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text("Unlock Acme Ride")
                    if case .trial(let daysRemaining) = store.entitlement {
                        Text(daysRemaining == 1 ? "1 day left in trial" : "\(daysRemaining) days left in trial")
                            .font(.subheadline)
                            .foregroundStyle(Color.cyTextSecondary)
                    }
                }
            }
        }
    }
}

private struct GeneralSection: View {
    @Bindable var store: StoreOf<SettingsFeature>

    var body: some View {
        Section {
            Picker("Units", selection: $store.preferredUnit.sending(\.unitSelected)) {
                ForEach(UnitSystem.allCases, id: \.self) { unit in
                    Text(unit.displayName).tag(unit)
                }
            }
            Picker("Wheel Size", selection: $store.wheelSelection.sending(\.wheelSelectionChanged)) {
                ForEach(WheelPreset.allCases) { preset in
                    Text(preset.label).tag(WheelSelection.preset(preset))
                }
                Text("Custom").tag(WheelSelection.custom)
            }
            if store.wheelSelection == .custom {
                // The range sits in the field's own row (#424), and only while the entry is out of
                // range, like the HR overrides' errors (#429).
                NumericEntryRow(
                    "Circumference",
                    text: $store.customCircumferenceText.sending(\.customCircumferenceChanged),
                    placeholder: "mm",
                    unit: "mm",
                    errorMessage: store.isCustomCircumferenceInvalid ? Text(WheelPreset.outOfRangeMessage) : nil
                ) {
                    store.send(.customCircumferenceCommitted)
                }
            }
            Toggle("Auto-pause", isOn: $store.isAutoPauseEnabled.sending(\.autoPauseChanged))
            Toggle("Auto-dim", isOn: $store.isAutoDimEnabled.sending(\.autoDimChanged))
            if store.isAutoDimEnabled {
                // The level the dim drops to (#471). Dragging shows it on the real backlight.
                Slider(
                    value: $store.autoDimBrightness.sending(\.autoDimBrightnessChanged),
                    in: AppPreferences.autoDimBrightnessRange
                ) {
                    Text("Dimmed Brightness")
                } minimumValueLabel: {
                    Image(systemName: "sun.min")
                } maximumValueLabel: {
                    Image(systemName: "sun.max")
                } onEditingChanged: { isEditing in
                    store.send(isEditing ? .dimPreviewBegan : .dimPreviewEnded)
                }
                .accessibilityValue(store.autoDimBrightness.formatted(.percent.precision(.fractionLength(0))))
            }
            // The caption sits in the row, as Show Live Activity's does (#313 review), not in a footer
            // below Sensors (#267). In the label, so VoiceOver reads it with the toggle as a subtitle.
            Toggle(isOn: $store.isResumeWhenMovingEnabled.sending(\.resumeWhenMovingChanged)) {
                Text("Resume When Moving")
                Text("Also resumes a ride you paused yourself. Walking the bike counts as moving.")
            }
            // What each toggle does, in the label's subtitle like Resume When Moving's (#714).
            Toggle(isOn: $store.isPlaceNameLookupEnabled.sending(\.placeNameLookupChanged)) {
                Text("Place Names")
                Text("Starts a new ride's name with the town it began in, like “Fargo Morning Loop”. Finding the town sends the ride's start location to Apple.")
            }
            // Off in iOS Settings, the rider's own choice is kept but can't take effect, and the
            // row says why (#313), after what it does.
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Toggle(isOn: $store.isLiveActivityEnabled.sending(\.liveActivityChanged)) {
                    Text("Show Live Activity")
                    // One subtitle: a third `Text` in the label draws smaller than the second.
                    VStack(alignment: .leading, spacing: Spacing.xs) {
                        Text("Shows the ride's time, distance and speed on the Lock Screen and in the Dynamic Island.")
                        if !store.isSystemLiveActivityEnabled {
                            Text("Live Activities are turned off for Acme Ride in iOS Settings.")
                        }
                    }
                }
                .disabled(!store.isSystemLiveActivityEnabled)
                if !store.isSystemLiveActivityEnabled {
                    // Borderless, or the whole row — the toggle included — becomes the button.
                    Button("Open Settings") { store.send(.liveActivitySettingsTapped) }
                        .font(.subheadline)
                        .buttonStyle(.borderless)
                }
            }
            NavigationLink {
                DeviceManagementView(
                    store: store.scope(state: \.deviceManagement, action: \.deviceManagement)
                )
            } label: {
                LabeledContent("Sensors", value: "\(store.pairedSensorCount)")
            }
        }
    }
}

/// One summary row per set of zones (#714): the zones as a colour bar, pushing the page that edits
/// them. Resting HR, Max HR and each Reset live on the pages, not here.
private struct ZonesSection: View {
    let store: StoreOf<SettingsFeature>

    var body: some View {
        Section("Zones") {
            NavigationLink {
                HRZonesView(store: store)
            } label: {
                ZoneSummaryRow(
                    title: "HR Zones",
                    unit: "bpm",
                    colors: HeartRateZone.allCases.map { .hrZone($0.rawValue) },
                    widths: store.hrZoneScaleWidths,
                    boundaries: store.hrZoneScaleBoundaries,
                    spokenZones: store.hrZoneRows.map { "\($0.displayName), \($0.rangeText)" }
                )
            }
            NavigationLink {
                CadenceZonesView(store: store)
            } label: {
                ZoneSummaryRow(
                    title: "Cadence Zones",
                    unit: "rpm",
                    colors: CadenceZone.allCases.map(\.color),
                    widths: store.cadenceZoneScaleWidths,
                    boundaries: store.cadenceZoneScaleBoundaries,
                    spokenZones: store.cadenceZoneRows.map { "\($0.displayName), \($0.rangeText)" }
                )
            }
        }
    }
}

/// A zones row's label: its title and unit over the `ZoneScale`. VoiceOver reads each zone's
/// name and range, which the bar only draws.
private struct ZoneSummaryRow: View {
    let title: LocalizedStringKey
    let unit: LocalizedStringKey
    let colors: [Color]
    let widths: [Double]
    let boundaries: [String]
    let spokenZones: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            LabeledContent(title) { Text(unit) }
            ZoneScale(colors: colors, widths: widths, boundaries: boundaries)
        }
        .padding(.vertical, Spacing.xs)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityValue(spokenZones.joined(separator: "; "))
    }
}

/// The HR zones editor (#714), pushed from S12: what S12's HR Zones section held before.
struct HRZonesView: View {
    @Bindable var store: StoreOf<SettingsFeature>

    var body: some View {
        Form {
            Section {
                // One field per HR override (#162).
                NumericEntryRow(
                    "Resting HR",
                    text: $store.restingOverrideText.sending(\.restingOverrideChanged),
                    placeholder: store.restingOverridePlaceholder,
                    unit: "bpm",
                    errorMessage: store.restingOverrideValidationError.map { Text($0.message) }
                ) {
                    store.send(.restingOverrideCommitted)
                }
                NumericEntryRow(
                    "Max HR",
                    text: $store.maxOverrideText.sending(\.maxOverrideChanged),
                    placeholder: store.maxOverridePlaceholder,
                    unit: "bpm",
                    errorMessage: store.maxOverrideValidationError.map { Text($0.message) }
                ) {
                    store.send(.maxOverrideCommitted)
                }
                ForEach(store.hrZoneRows) { row in
                    if row.isSteppable {
                        Stepper {
                            ZoneEditorRowLabel(color: .hrZone(row.zone.rawValue), name: row.displayName, range: row.rangeText)
                        } onIncrement: {
                            store.send(.hrZoneBoundaryStepped(zone: row.zone, delta: 1))
                        } onDecrement: {
                            store.send(.hrZoneBoundaryStepped(zone: row.zone, delta: -1))
                        }
                    } else {
                        ZoneEditorRowLabel(color: .hrZone(row.zone.rawValue), name: row.displayName, range: row.rangeText)
                    }
                }
                Button("Reset HR Zones to Defaults") {
                    store.send(.hrZoneResetTapped)
                }
            } footer: {
                Text("HR Zone data is derived from data collected by Apple Health.")
            }
        }
        .navigationTitle("HR Zones")
        // Health's resting HR, max HR and zones, which the rows and every step resolve against.
        // S12's own `.task` reads them too, but it ends when this page covers S12, so a read still
        // in flight there would never land.
        .task { await store.send(.task).finish() }
        // Back with a field still focused takes its row away, and the row's commit on blur with it.
        // Each commit does nothing without a draft, and leaves an invalid one as typed.
        .onDisappear {
            store.send(.restingOverrideCommitted)
            store.send(.maxOverrideCommitted)
        }
    }
}

/// A zone page's row (#753): the zone's colour dot, keying it to the charts' bands and the sheets'
/// rows, then its name, with its range trailing. The dot is decorative: VoiceOver reads the name.
private struct ZoneEditorRowLabel: View {
    let color: Color
    let name: String
    let range: String

    var body: some View {
        LabeledContent {
            Text(range)
        } label: {
            HStack(spacing: Spacing.sm) {
                ZoneDot(color: color)
                Text(name)
            }
        }
    }
}

/// The cadence zones editor (#79, #714), pushed from S12: what S12's Cadence Zones section held before.
struct CadenceZonesView: View {
    let store: StoreOf<SettingsFeature>

    var body: some View {
        Form {
            Section {
                ForEach(store.cadenceZoneRows) { row in
                    if row.isSteppable {
                        Stepper {
                            ZoneEditorRowLabel(color: row.zone.color, name: row.displayName, range: row.rangeText)
                        } onIncrement: {
                            store.send(.cadenceZoneBoundaryStepped(zone: row.zone, delta: 1))
                        } onDecrement: {
                            store.send(.cadenceZoneBoundaryStepped(zone: row.zone, delta: -1))
                        }
                    } else {
                        ZoneEditorRowLabel(color: row.zone.color, name: row.displayName, range: row.rangeText)
                    }
                }
                Button("Reset Cadence Zones to Defaults") {
                    store.send(.cadenceZoneResetTapped)
                }
            }
        }
        .navigationTitle("Cadence Zones")
    }
}

/// One row per supported service (#629), connected or not: just Strava for now. The row pushes
/// S12.1, which shows Connect or the account. After Zones, which Design.sketch predates.
private struct AccountsSection: View {
    let store: StoreOf<SettingsFeature>

    var body: some View {
        Section("Accounts") {
            NavigationLink(state: store.stravaAccount) {
                LabeledContent {
                    if store.stravaNeedsReconnect { Text("Reconnect") }
                } label: {
                    Label {
                        Text("Strava")
                    } icon: {
                        // Strava's mark in the label colour, as Design.sketch draws it: no orange
                        // outside Strava's own assets.
                        Image(.stravaMark)
                            .resizable()
                            .scaledToFit()
                            .foregroundStyle(Color.cyTextPrimary)
                    }
                }
            }
            // The way back to the unlock's offer after Not Now (#793); gone once none wait.
            if store.showsAddDeferredRides {
                Button(store.deferredHealthRideCount == 1
                    ? "Add 1 Ride to Apple Health"
                    : "Add \(store.deferredHealthRideCount) Rides to Apple Health"
                ) {
                    store.send(.addDeferredRidesTapped)
                }
            }
        }
    }
}

private struct AboutSection: View {
    private var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build   = Bundle.main.infoDictionary?["CFBundleVersion"] as? String
        if let build, !build.isEmpty, build != version { return "\(version) (\(build))" }
        return version
    }

    var body: some View {
        Section("About") {
            LabeledContent("Version", value: appVersion)
            // Opens the published policy in Safari (#598). A `Link`, so VoiceOver reads it
            // as one; offline, Safari shows its own error page.
            Link("Privacy Policy", destination: AppLinks.privacyPolicy)
        }
    }
}

/// Settings → Debug (Monetization.md §7), debug builds only: moves the trial so its states can be
/// seen without waiting 28 days. Verbatim text, so none of it reaches the String Catalog.
private struct DebugSection: View {
    let store: StoreOf<SettingsFeature>

    var body: some View {
        Section {
            LabeledContent {
                Text(verbatim: entitlementDescription)
            } label: {
                Text(verbatim: "Entitlement")
            }
            Menu {
                ForEach(1...TrialClock.length, id: \.self) { day in
                    Button { store.send(.debugTrialDaySet(day)) } label: { Text(verbatim: "Day \(day)") }
                }
            } label: {
                Text(verbatim: "Set Trial Day")
            }
            Button { store.send(.debugTrialDaySet(TrialClock.length + 1)) } label: {
                Text(verbatim: "Expire Trial")
            }
            Button(role: .destructive) { store.send(.debugTrialDaySet(nil)) } label: {
                Text(verbatim: "Reset Trial")
            }
            Menu {
                ForEach(GatedFeature.allCases, id: \.self) { feature in
                    Button { store.send(.debugPaywallTapped(feature)) } label: {
                        Text(verbatim: feature.paywallHeadline)
                    }
                }
            } label: {
                Text(verbatim: "Show Paywall")
            }
        } header: {
            Text(verbatim: "Debug")
        } footer: {
            Text(verbatim: "Reset clears the trial start in iCloud, for every device on this Apple ID. The next ride starts a new trial.")
        }
    }

    private var entitlementDescription: String {
        switch store.entitlement {
        case .trial(let daysRemaining):
            "Trial day \(TrialClock.length - daysRemaining + 1), \(daysRemaining) left"
        case .free:
            "Free"
        case .unlocked:
            "Unlocked"
        }
    }
}

// MARK: - Previews

// HealthKit and ActivityKit are stubbed: neither has a `previewValue`, and `.task` reads both.
// The CSC client is too: committing a circumference pushes it to the sensor. And the screen
// client: dragging the Auto-dim slider sets the backlight.
@MainActor
private func previewStore(
    isSystemLiveActivityEnabled: Bool = true,
    isAutoDimEnabled: Bool = true,
    isCustomWheel: Bool = false,
    customCircumferenceDraft: String? = nil,
    restingOverrideDraft: String? = nil,
    maxOverrideDraft: String? = nil,
    isStravaDisconnected: Bool = false,
    entitlement: EntitlementState = .trial(daysRemaining: TrialClock.length),
    deferredHealthRideCount: Int = 0
) -> StoreOf<SettingsFeature> {
    var state = SettingsFeature.State()
    state.entitlement = entitlement
    state.deferredHealthRideCount = deferredHealthRideCount
    state.isSystemLiveActivityEnabled = isSystemLiveActivityEnabled
    state.$preferences.withLock {
        $0.isAutoDimEnabled = isAutoDimEnabled
        $0.connectedServices = isStravaDisconnected ? [
            ConnectedService(
                serviceType: .strava,
                keychainIdentifier: StravaConfig.keychainAccount,
                athleteID: "134815",
                grantedScopes: Set(StravaConfig.requestedScopes),
                connectedAt: Date(timeIntervalSince1970: 1_795_996_800),
                isDisconnected: true
            ),
        ] : []
    }
    state.userChoseCustom = isCustomWheel
    state.customCircumferenceDraft = customCircumferenceDraft
    state.restingOverrideDraft = restingOverrideDraft
    state.maxOverrideDraft = maxOverrideDraft
    return Store(initialState: state) {
        SettingsFeature()
    } withDependencies: {
        $0.bleCSCClient = .testValue
        $0.healthKitClient = .testValue
        var liveActivity = LiveActivityClient.testValue
        liveActivity.isEnabled = { isSystemLiveActivityEnabled }
        $0.liveActivityClient = liveActivity
        $0.screenClient = .testValue
        // `.task` counts again, so the client has to agree.
        $0.persistenceClient = .mock(deferredHealthRideCount: deferredHealthRideCount)
    }
}

#Preview("Default") {
    SettingsNavigationStack(store: previewStore(isSystemLiveActivityEnabled: true))
}

#Preview("Trial expired") {
    SettingsNavigationStack(store: previewStore(entitlement: .free))
}

#Preview("Unlocked, rides to add to Health") {
    SettingsNavigationStack(store: previewStore(entitlement: .unlocked, deferredHealthRideCount: 3))
}

#Preview("Live Activities off in iOS") {
    SettingsNavigationStack(store: previewStore(isSystemLiveActivityEnabled: false))
}

#Preview("Auto-dim off") {
    SettingsNavigationStack(store: previewStore(isAutoDimEnabled: false))
}

#Preview("Custom wheel size") {
    SettingsNavigationStack(store: previewStore(isCustomWheel: true))
}

#Preview("Custom wheel size, out of range") {
    SettingsNavigationStack(store: previewStore(isCustomWheel: true, customCircumferenceDraft: "900"))
}

#Preview("Strava needs reconnecting") {
    SettingsNavigationStack(store: previewStore(isStravaDisconnected: true))
}

#Preview("HR Zones") {
    NavigationStack { HRZonesView(store: previewStore()) }
}

#Preview("HR Zones, overrides out of range") {
    NavigationStack { HRZonesView(store: previewStore(restingOverrideDraft: "20", maxOverrideDraft: "50")) }
}

#Preview("Cadence Zones") {
    NavigationStack { CadenceZonesView(store: previewStore()) }
}
