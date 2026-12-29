import Testing
import Foundation
import UIKit
import ComposableArchitecture
@testable import Cyclometer

@MainActor
@Suite("SettingsFeature")
struct SettingsFeatureTests {

    /// Collects every circumference pushed to the CSC client, so tests can assert
    /// the stored value and the value driving the speed derivation stay in step.
    private func makeSpyClient(
        applied: LockIsolated<[Int]>
    ) -> BLECSCClient {
        var client = BLECSCClient.testValue
        client.setWheelCircumference = { mm in applied.withValue { $0.append(mm) } }
        return client
    }

    /// Each store gets its own in-memory file system (`.inMemory` builds a fresh
    /// one per access), so the persisted circumference cannot leak between tests
    /// when the suite runs repeatedly or in parallel. Seeding happens inside the
    /// same scope, otherwise the seed and the store would read different storage.
    private func makeStore(
        circumferenceMM: Int = WheelPreset.default.circumferenceMM,
        riderProfile: RiderProfile = RiderProfile(),
        cadenceZones: CadenceZoneBoundaries = .default,
        bleCSCClient: BLECSCClient = .testValue,
        healthKitClient: HealthKitClient = .testValue,
        liveActivityClient: LiveActivityClient = .testValue,
        screenClient: ScreenClient = .testValue
    ) -> TestStoreOf<SettingsFeature> {
        let storage = FileStorage.inMemory
        return withDependencies {
            $0.defaultFileStorage = storage
        } operation: {
            @Shared(.appPreferences) var preferences
            $preferences.withLock {
                $0.wheelCircumferenceMM = circumferenceMM
                $0.cadenceZones = cadenceZones
            }
            @Shared(.riderProfile) var profile
            $profile.withLock { $0 = riderProfile }
            return TestStore(initialState: SettingsFeature.State()) {
                SettingsFeature()
            } withDependencies: {
                $0.bleCSCClient = bleCSCClient
                $0.healthKitClient = healthKitClient
                $0.liveActivityClient = liveActivityClient
                $0.screenClient = screenClient
                $0.date = .constant(Date(timeIntervalSince1970: 1_800_000_000))
                $0.defaultFileStorage = storage
            }
        }
    }

    @Test("Selecting a preset persists its circumference and pushes it to the CSC client")
    func presetSelectionPersistsAndPushes() async {
        let applied = LockIsolated<[Int]>([])
        let store = makeStore(bleCSCClient: makeSpyClient(applied: applied))

        await store.send(.wheelSelectionChanged(.preset(.c700x32))) {
            $0.$preferences.withLock { $0.wheelCircumferenceMM = 2155 }
        }
        await store.finish()

        #expect(applied.value == [2155])
        #expect(store.state.wheelSelection == .preset(.c700x32))
        // No draft in flight, so the field falls back to the persisted value.
        #expect(store.state.customCircumferenceText == "2155")
    }

    @Test("Manual entry inside the sanity bounds is applied and pushed")
    func customEntryWithinBoundsIsApplied() async {
        let applied = LockIsolated<[Int]>([])
        let store = makeStore(bleCSCClient: makeSpyClient(applied: applied))

        await store.send(.wheelSelectionChanged(.custom)) {
            $0.userChoseCustom = true
        }
        // The field shows the persisted value with no draft and no lifecycle action.
        #expect(store.state.customCircumferenceText == "2096")

        await store.send(.customCircumferenceChanged("2140")) {
            $0.customCircumferenceDraft = "2140"
        }
        await store.send(.customCircumferenceCommitted) {
            $0.$preferences.withLock { $0.wheelCircumferenceMM = 2140 }
            $0.customCircumferenceDraft = nil
        }
        await store.finish()

        #expect(applied.value == [2140])
    }

    @Test("Manual entry outside 1,500–3,000 mm is rejected and reverts", arguments: ["1200", "3100", "abc"])
    func customEntryOutOfBoundsIsRejected(_ entry: String) async {
        let applied = LockIsolated<[Int]>([])
        let store = makeStore(bleCSCClient: makeSpyClient(applied: applied))

        await store.send(.wheelSelectionChanged(.custom)) {
            $0.userChoseCustom = true
        }
        await store.send(.customCircumferenceChanged(entry)) {
            $0.customCircumferenceDraft = entry
        }
        #expect(store.state.isCustomCircumferenceInvalid)

        await store.send(.customCircumferenceCommitted) {
            $0.customCircumferenceDraft = nil
        }
        await store.finish()

        #expect(store.state.preferences.wheelCircumferenceMM == 2096)
        #expect(store.state.customCircumferenceText == "2096")
        #expect(applied.value.isEmpty)
    }

    /// Picking a preset while the manual field has focus tears the field down,
    /// which fires a commit for the value the preset just wrote.
    @Test("Committing an unchanged value does not push to the CSC client again")
    func commitOfUnchangedValueIsNoop() async {
        let applied = LockIsolated<[Int]>([])
        let store = makeStore(bleCSCClient: makeSpyClient(applied: applied))

        await store.send(.wheelSelectionChanged(.preset(.c700x28))) {
            $0.$preferences.withLock { $0.wheelCircumferenceMM = 2136 }
        }
        await store.send(.customCircumferenceCommitted)
        await store.finish()

        #expect(applied.value == [2136])
    }

    /// The manual field is populated on a cold launch with no lifecycle action:
    /// with no draft in flight it reads straight through to the persisted value.
    @Test("A persisted non-preset circumference reads as Custom and populates the field")
    func nonPresetValueResolvesToCustom() {
        let store = makeStore(circumferenceMM: 2140)

        #expect(store.state.wheelSelection == .custom)
        #expect(store.state.userChoseCustom == false)
        #expect(store.state.customCircumferenceText == "2140")
        #expect(store.state.isCustomCircumferenceInvalid == false)
    }

    @Test("A persisted preset circumference selects that preset on a cold launch")
    func presetValueResolvesToPreset() {
        let store = makeStore()

        #expect(store.state.wheelSelection == .preset(.c700x23))
        #expect(store.state.customCircumferenceText == "2096")
    }

    /// The toggle writes through to storage rather than to feature state, because
    /// `AppFeature` reads the same document to decide whether to run the auto-dim
    /// countdown (#110) — and because it has to survive a relaunch.
    @Test("Auto-dim toggles persist rather than living in feature state")
    func autoDimTogglePersists() async {
        let store = makeStore()
        // Off by default (#748).
        #expect(store.state.isAutoDimEnabled == false)

        await store.send(.autoDimChanged(true)) {
            $0.$preferences.withLock { $0.isAutoDimEnabled = true }
        }
        await store.send(.autoDimChanged(true))
        #expect(store.state.isAutoDimEnabled)

        await store.send(.autoDimChanged(false)) {
            $0.$preferences.withLock { $0.isAutoDimEnabled = false }
        }
        #expect(store.state.isAutoDimEnabled == false)
    }

    // MARK: - Auto-dim level (#471)

    /// A `ScreenClient` reporting the rider's backlight as `brightness` and recording every write.
    private func backlightClient(brightness: Double, writes: LockIsolated<[Double]>) -> ScreenClient {
        var client = ScreenClient.testValue
        client.brightness = { brightness }
        client.setBrightness = { level in writes.withValue { $0.append(level) } }
        return client
    }

    @Test("The dim level persists, and moving it outside a drag leaves the backlight alone")
    func autoDimBrightnessPersists() async {
        let writes = LockIsolated<[Double]>([])
        let store = makeStore(screenClient: backlightClient(brightness: 0.8, writes: writes))
        #expect(store.state.autoDimBrightness == 0.1)

        await store.send(.autoDimBrightnessChanged(0.3)) {
            $0.$preferences.withLock { $0.autoDimBrightness = 0.3 }
        }
        #expect(writes.value.isEmpty)
    }

    /// A drag shows the dim on the real backlight, through the same clamp a ride's dim uses,
    /// follows the slider, and gives the rider's own level back when it ends.
    @Test("Dragging previews the dim and the end restores the rider's brightness")
    func dragPreviewsAndRestores() async {
        let writes = LockIsolated<[Double]>([])
        let store = makeStore(screenClient: backlightClient(brightness: 0.8, writes: writes))

        await store.send(.dimPreviewBegan)
        await store.receive(\.dimPreviewBrightnessCaptured) { $0.dimPreviewRestoreBrightness = 0.8 }
        await store.send(.autoDimBrightnessChanged(0.4)) {
            $0.$preferences.withLock { $0.autoDimBrightness = 0.4 }
        }
        await store.send(.dimPreviewEnded) { $0.dimPreviewRestoreBrightness = nil }
        await store.finish()

        #expect(writes.value == [0.1, 0.4, 0.8])
    }

    /// As a ride's dim (`AppScreenPowerTests.dimNeverBrightens`): a rider darker than the
    /// level isn't brightened by the preview either.
    @Test("The preview never brightens a rider already below the level")
    func previewNeverBrightens() async {
        let writes = LockIsolated<[Double]>([])
        let store = makeStore(screenClient: backlightClient(brightness: 0.05, writes: writes))

        await store.send(.dimPreviewBegan)
        await store.receive(\.dimPreviewBrightnessCaptured) { $0.dimPreviewRestoreBrightness = 0.05 }
        await store.send(.autoDimBrightnessChanged(0.3)) {
            $0.$preferences.withLock { $0.autoDimBrightness = 0.3 }
        }
        await store.send(.dimPreviewEnded) { $0.dimPreviewRestoreBrightness = nil }
        await store.finish()

        #expect(writes.value == [0.05, 0.05, 0.05])
    }

    /// The backlight read is async. A drag ending before it lands cancels it, so no preview
    /// starts after its drag, and with nothing to restore the end writes nothing.
    @Test("A drag that ends before the backlight read never dims")
    func endBeforeCaptureNeverDims() async {
        let writes = LockIsolated<[Double]>([])
        var client = backlightClient(brightness: 0.8, writes: writes)
        // A read that hasn't landed when the drag ends. Cancelling the effect ends the sleep,
        // and a cancelled effect's send is dropped.
        client.brightness = {
            try? await Task.sleep(for: .seconds(60))
            return 0.8
        }
        let store = makeStore(screenClient: client)

        await store.send(.dimPreviewBegan)
        await store.send(.dimPreviewEnded)
        await store.finish()

        #expect(store.state.dimPreviewRestoreBrightness == nil)
        #expect(writes.value.isEmpty)
    }

    /// Read by S10 off the same document when it names a ride (#283).
    @Test("Place names toggle persists, off by default (#748)")
    func placeNameLookupTogglePersists() async {
        let store = makeStore()
        #expect(store.state.isPlaceNameLookupEnabled == false)

        await store.send(.placeNameLookupChanged(true)) {
            $0.$preferences.withLock { $0.isPlaceNameLookupEnabled = true }
        }
        await store.send(.placeNameLookupChanged(true))
        #expect(store.state.isPlaceNameLookupEnabled)

        await store.send(.placeNameLookupChanged(false)) {
            $0.$preferences.withLock { $0.isPlaceNameLookupEnabled = false }
        }
        #expect(store.state.isPlaceNameLookupEnabled == false)
    }

    /// Read by `LiveActivityFeature` off the same document; the delegate is how a ride already
    /// running hears of it (#313).
    @Test("Show Live Activity persists, on by default, and tells the app")
    func liveActivityTogglePersists() async {
        let store = makeStore()
        #expect(store.state.isLiveActivityEnabled)

        await store.send(.liveActivityChanged(false)) {
            $0.$preferences.withLock { $0.isLiveActivityEnabled = false }
        }
        await store.receive(\.delegate.liveActivityToggled)
        // Unchanged, so the app hears nothing.
        await store.send(.liveActivityChanged(false))
        #expect(store.state.isLiveActivityEnabled == false)
    }

    /// The rider turns Live Activities on in iOS Settings and comes back; the explainer goes.
    @Test("The system's Live Activities setting is read on appearance and on coming forward")
    func systemLiveActivitySettingIsRead() async {
        let isEnabled = LockIsolated(false)
        var client = LiveActivityClient.testValue
        client.isEnabled = { isEnabled.value }
        let store = makeStore(liveActivityClient: client)
        store.exhaustivity = .off  // `.task`'s HealthKit fetch

        await store.send(.task) { $0.isSystemLiveActivityEnabled = false }
        isEnabled.setValue(true)
        await store.send(.appBecameActive) { $0.isSystemLiveActivityEnabled = true }
    }

    @Test("Open Settings opens the app's page in iOS Settings")
    func liveActivitySettingsOpensSettings() async {
        let opened = LockIsolated<[URL]>([])
        let store = makeStore()
        store.dependencies.openURL = OpenURLEffect { url in opened.withValue { $0.append(url) }; return true }

        await store.send(.liveActivitySettingsTapped)
        await store.finish()
        #expect(opened.value == [URL(string: UIApplication.openSettingsURLString)!])
    }

    /// Auto-pause used to be a feature-local `Bool` nobody else could read; #102
    /// moves it through the same document `ActiveRideFeature` consults.
    @Test("Auto-pause toggles persist rather than living in feature state")
    func autoPauseTogglePersists() async {
        let store = makeStore()
        #expect(store.state.isAutoPauseEnabled)

        await store.send(.autoPauseChanged(false)) {
            $0.$preferences.withLock { $0.isAutoPauseEnabled = false }
        }
        await store.send(.autoPauseChanged(false))
        #expect(store.state.isAutoPauseEnabled == false)

        await store.send(.autoPauseChanged(true)) {
            $0.$preferences.withLock { $0.isAutoPauseEnabled = true }
        }
        #expect(store.state.isAutoPauseEnabled)
    }

    @Test("Resume When Moving toggles persist (#267), on by default (#748)")
    func resumeWhenMovingTogglePersists() async {
        let store = makeStore()
        #expect(store.state.isResumeWhenMovingEnabled)

        await store.send(.resumeWhenMovingChanged(false)) {
            $0.$preferences.withLock { $0.isResumeWhenMovingEnabled = false }
        }
        #expect(store.state.isResumeWhenMovingEnabled == false)

        await store.send(.resumeWhenMovingChanged(true)) {
            $0.$preferences.withLock { $0.isResumeWhenMovingEnabled = true }
        }
        #expect(store.state.isResumeWhenMovingEnabled)
    }

    @Test("Selecting a unit persists it and asks Spotlight to refresh")
    func unitSelectionPersists() async {
        let store = makeStore()
        let refreshes = LockIsolated(0)
        store.dependencies.persistenceClient.refreshSearchIndex = { refreshes.withValue { $0 += 1 } }
        #expect(store.state.preferredUnit == .system)

        await store.send(.unitSelected(.imperial)) {
            $0.$preferences.withLock { $0.preferredUnit = .imperial }
        }
        #expect(store.state.preferredUnit == .imperial)

        await store.send(.unitSelected(.metric)) {
            $0.$preferences.withLock { $0.preferredUnit = .metric }
        }
        #expect(store.state.preferredUnit == .metric)
        #expect(refreshes.value == 2)
    }

    /// A combo sensor holding both the Speed and Cadence roles is one physical
    /// device — the count must not double it (S12: "count of paired sensors").
    @Test("Sensor count is deduped by peripheral, not by role record")
    func pairedSensorCountDedupesByPeripheral() {
        let comboID = UUID()
        let radarID = UUID()
        let store = makeStore()
        store.state.$preferences.withLock {
            $0.pairedSensors = [
                PairedSensor(peripheralID: comboID, role: .speed, displayName: "Combo"),
                PairedSensor(peripheralID: comboID, role: .cadence, displayName: "Combo"),
                PairedSensor(peripheralID: radarID, role: .radar, displayName: "Varia")
            ]
        }
        #expect(store.state.pairedSensorCount == 2)
    }

    // MARK: - HR Zones (#103)

    @Test("HR zone rows default to the Karvonen worked example, and only rows 1-4 are steppable")
    func hrZoneRowsDefaultToKarvonen() {
        let store = makeStore()

        let ranges = store.state.hrZoneRows.map(\.range)
        #expect(ranges == [60...137, 138...150, 151...163, 164...176, 177...190])
        #expect(store.state.hrZoneRows.map(\.isSteppable) == [true, true, true, true, false])
        #expect(store.state.hrZoneRows.map(\.displayName) == [
            "Recovery/Light", "Endurance", "Aerobic", "Threshold", "Anaerobic"
        ])
    }

    @Test("Stepping a row's boundary persists the override into the shared rider profile")
    func steppingBoundaryPersists() async {
        let store = makeStore()

        await store.send(.hrZoneBoundaryStepped(zone: .zone1, delta: 1)) {
            $0.$riderProfile.withLock { $0.zone1CeilingOverrideBPM = 138 }
        }

        #expect(store.state.hrZoneRows[0].range == 60...138)
        #expect(store.state.hrZoneRows[1].range == 139...150)
    }

    @Test("Stepping past a neighbouring boundary is a no-op")
    func steppingPastNeighbourIsNoop() async {
        let profile = try! RiderProfile().settingBoundaryOverride(149, afterZone: .zone1)
        let store = makeStore(riderProfile: profile)

        // zone2's boundary defaults to 150 — stepping zone1 past it would cross.
        await store.send(.hrZoneBoundaryStepped(zone: .zone1, delta: 1))

        #expect(store.state.riderProfile.zone1CeilingOverrideBPM == 149)
    }

    @Test("`.task` fetches HealthKit terms and hrZoneRows reflect them, not the 60/190 defaults (#160)")
    func taskPopulatesHRZoneRowsFromHealthKit() async {
        let store = makeStore(healthKitClient: .mock(
            restingHeartRate: 48,
            dateOfBirth: DateComponents(year: 1990, month: 1, day: 1)
        ))
        store.exhaustivity = .off

        await store.send(.task)
        await store.receive(\.healthProfileFetched) {
            $0.healthRestingBPM = 48
            // Fixed test clock is 2027-01-15; already 37 by 1990-01-01 → 220 − 37 = 183.
            $0.healthMaxBPM = 183
        }

        #expect(store.state.hrZoneRows.map(\.range) == [48...128, 129...142, 143...155, 156...169, 170...183])
    }

    @Test("The rows show Health's preferred zones, and a step starts from Health's boundary (#238)")
    func hrZoneRowsFollowHealthZones() async {
        let store = makeStore(healthKitClient: .mock(heartRateZoneCeilings: [120, 140, 160, 175]))
        store.exhaustivity = .off

        await store.send(.task)
        await store.receive(\.healthProfileFetched) {
            $0.healthZoneCeilingsBPM = [120, 140, 160, 175]
        }
        #expect(store.state.hrZoneRows.map(\.range) == [60...120, 121...140, 141...160, 161...175, 176...190])

        await store.send(.hrZoneBoundaryStepped(zone: .zone1, delta: 1))
        #expect(store.state.riderProfile.zone1CeilingOverrideBPM == 121)
        #expect(store.state.hrZoneRows.map(\.range) == [60...121, 122...140, 141...160, 161...175, 176...190])
    }

    @Test(".hrZoneResetTapped clears every manual boundary override")
    func resetClearsManualBoundaries() async {
        var profile = RiderProfile()
        profile = try! profile.settingBoundaryOverride(130, afterZone: .zone1)
        profile = try! profile.settingBoundaryOverride(180, afterZone: .zone4)
        let store = makeStore(riderProfile: profile)

        await store.send(.hrZoneResetTapped) {
            $0.$riderProfile.withLock { $0 = RiderProfile() }
        }

        #expect(store.state.hrZoneRows.map(\.range) == [60...137, 138...150, 151...163, 164...176, 177...190])
    }

    @Test(".hrZoneResetTapped clears resting and max too, so the table goes back to Health's zones (#767)")
    func resetClearsRestingAndMaxBackToHealthZones() async {
        var profile = RiderProfile(restingOverrideBPM: 50, maxOverrideBPM: 170)
        profile = try! profile.settingBoundaryOverride(115, afterZone: .zone1)
        let store = makeStore(
            riderProfile: profile,
            healthKitClient: .mock(restingHeartRate: 52, heartRateZoneCeilings: [120, 140, 160, 175])
        )
        store.exhaustivity = .off

        await store.send(.task)
        await store.receive(\.healthProfileFetched)
        // Any override switches Health's zones off: Karvonen from 50/170, zone 1 pinned at 115.
        #expect(store.state.hrZoneRows.first?.range == 50...115)

        // A half-typed value in each field, which the reset must not leave behind.
        await store.send(.restingOverrideChanged("4"))
        await store.send(.maxOverrideChanged("17"))

        await store.send(.hrZoneResetTapped) {
            $0.$riderProfile.withLock { $0 = RiderProfile() }
            $0.restingOverrideDraft = nil
            $0.maxOverrideDraft = nil
        }

        #expect(store.state.hrZoneRows.map(\.range) == [52...120, 121...140, 141...160, 161...175, 176...190])
        #expect(store.state.restingOverrideText == "")
        #expect(store.state.maxOverrideText == "")
        #expect(store.state.restingOverridePlaceholder == "52")
        #expect(!store.state.riderProfile.hasZoneOverride)
    }

    // MARK: - Zone summary rows (#714)

    @Test("S12's HR bar reads each zone's start, then Anaerobic's top, and follows a step")
    func hrZoneScaleBoundaries() async {
        let store = makeStore()
        #expect(store.state.hrZoneScaleBoundaries == ["60", "138", "151", "164", "177", "190"])
        #expect(store.state.hrZoneRows.map(\.rangeText) == [
            "60-137 bpm", "138-150 bpm", "151-163 bpm", "164-176 bpm", "177-190 bpm"
        ])

        await store.send(.hrZoneBoundaryStepped(zone: .zone1, delta: 1)) {
            $0.$riderProfile.withLock { $0.zone1CeilingOverrideBPM = 138 }
        }
        #expect(store.state.hrZoneScaleBoundaries == ["60", "139", "151", "164", "177", "190"])
    }

    /// The numbers the HR Zones page's rows show for these overrides (`testHRZoneOverridesSet`).
    @Test("S12's HR bar follows the Resting and Max HR overrides")
    func hrZoneScaleBoundariesFollowOverrides() {
        let store = makeStore(riderProfile: RiderProfile(restingOverrideBPM: 52, maxOverrideBPM: 185))
        #expect(store.state.hrZoneScaleBoundaries == ["52", "132", "146", "159", "172", "185"])
    }

    @Test("S12's cadence bar reads each zone's start, Sprint's open-ended, and follows a step")
    func cadenceZoneScaleBoundaries() async {
        let store = makeStore()
        #expect(store.state.cadenceZoneScaleBoundaries == ["60", "70", "85", "95", "110+"])

        await store.send(.cadenceZoneBoundaryStepped(zone: .zone4, delta: -1)) {
            $0.$preferences.withLock { $0.cadenceZones = CadenceZoneBoundaries(lowerBoundsRPM: [70, 85, 95, 109])! }
        }
        #expect(store.state.cadenceZoneScaleBoundaries == ["60", "70", "85", "95", "109+"])
    }

    @Test("S12's HR bar draws each zone as wide as its count of whole bpm, and follows a step (#746)")
    func hrZoneScaleWidths() async {
        let store = makeStore()
        #expect(store.state.hrZoneScaleWidths == [78, 13, 13, 13, 14])

        await store.send(.hrZoneBoundaryStepped(zone: .zone1, delta: 1)) {
            $0.$riderProfile.withLock { $0.zone1CeilingOverrideBPM = 138 }
        }
        #expect(store.state.hrZoneScaleWidths == [79, 12, 13, 13, 14])
    }

    @Test("S12's cadence bar draws each zone by its rpm, and Sprint as wide as Zone 4 (#746)")
    func cadenceZoneScaleWidths() async {
        let store = makeStore()
        #expect(store.state.cadenceZoneScaleWidths == [10, 15, 10, 15, 15])

        await store.send(.cadenceZoneBoundaryStepped(zone: .zone4, delta: -1)) {
            $0.$preferences.withLock { $0.cadenceZones = CadenceZoneBoundaries(lowerBoundsRPM: [70, 85, 95, 109])! }
        }
        #expect(store.state.cadenceZoneScaleWidths == [10, 15, 10, 14, 14])
    }

    // MARK: - Cadence zones (#79)

    @Test("The Cadence Zones rows show the issue's defaults, with every row but Z5 steppable")
    func cadenceZoneRowsDefault() {
        let store = makeStore()

        #expect(store.state.cadenceZoneRows.map(\.displayName) == [
            "Recovery", "Endurance", "Steady State", "Race Pace", "Sprint"
        ])
        #expect(store.state.cadenceZoneRows.map(\.rangeText) == [
            "60–69 rpm", "70–84 rpm", "85–94 rpm", "95–109 rpm", "110+ rpm"
        ])
        #expect(store.state.cadenceZoneRows.map(\.isSteppable) == [true, true, true, true, false])
    }

    @Test("Stepping a cadence boundary persists it to the shared preferences")
    func steppingCadenceBoundaryPersists() async {
        let store = makeStore()

        await store.send(.cadenceZoneBoundaryStepped(zone: .zone2, delta: 1)) {
            $0.$preferences.withLock { $0.cadenceZones = CadenceZoneBoundaries(lowerBoundsRPM: [70, 86, 95, 110])! }
        }

        #expect(store.state.cadenceZoneRows[1].rangeText == "70–85 rpm")
        #expect(store.state.cadenceZoneRows[2].rangeText == "86–94 rpm")
    }

    @Test("Stepping a cadence boundary into its neighbour is a no-op")
    func steppingCadenceBoundaryPastNeighbourIsNoop() async {
        let tight = CadenceZoneBoundaries(lowerBoundsRPM: [70, 85, 86, 110])!
        let store = makeStore(cadenceZones: tight)

        // Z3 is one rpm wide: moving its upper boundary down would empty it.
        await store.send(.cadenceZoneBoundaryStepped(zone: .zone3, delta: -1))
        // Nothing follows Z5.
        await store.send(.cadenceZoneBoundaryStepped(zone: .zone5, delta: 1))

        #expect(store.state.preferences.cadenceZones == tight)
    }

    @Test(".cadenceZoneResetTapped restores the default cadence zones")
    func cadenceZoneResetRestoresDefaults() async {
        let store = makeStore(cadenceZones: CadenceZoneBoundaries(lowerBoundsRPM: [65, 80, 100, 130])!)

        await store.send(.cadenceZoneResetTapped) {
            $0.$preferences.withLock { $0.cadenceZones = .default }
        }
    }

    // MARK: - Resting/max HR overrides (#162)

    @Test("A valid resting HR override is applied and immediately reflected in the zone table")
    func restingOverrideWithinRangeIsAppliedAndPersists() async {
        let store = makeStore()

        await store.send(.restingOverrideChanged("52")) {
            $0.restingOverrideDraft = "52"
        }
        #expect(store.state.restingOverrideValidationError == nil)

        await store.send(.restingOverrideCommitted) {
            $0.$riderProfile.withLock { $0.restingOverrideBPM = 52 }
            $0.restingOverrideDraft = nil
        }

        #expect(store.state.hrZoneRows[0].range.lowerBound == 52)
    }

    @Test("A valid max HR override is applied and immediately reflected in the zone table")
    func maxOverrideWithinRangeIsAppliedAndPersists() async {
        let store = makeStore()

        await store.send(.maxOverrideChanged("200")) {
            $0.maxOverrideDraft = "200"
        }
        #expect(store.state.maxOverrideValidationError == nil)

        await store.send(.maxOverrideCommitted) {
            $0.$riderProfile.withLock { $0.maxOverrideBPM = 200 }
            $0.maxOverrideDraft = nil
        }

        #expect(store.state.hrZoneRows[4].range.upperBound == 200)
    }

    @Test("An out-of-range resting entry is rejected with a specific error, and the draft is not dropped")
    func restingOverrideOutOfRangeShowsSpecificError() async {
        let store = makeStore()

        await store.send(.restingOverrideChanged("20")) {
            $0.restingOverrideDraft = "20"
        }
        #expect(store.state.restingOverrideValidationError == .restingOutOfRange)

        await store.send(.restingOverrideCommitted)   // rejected — no state mutation at all

        #expect(store.state.restingOverrideDraft == "20")
        #expect(store.state.riderProfile.restingOverrideBPM == nil)
        #expect(store.state.restingOverrideValidationError == .restingOutOfRange)
    }

    @Test("An out-of-range max entry is rejected with a specific error, and the draft is not dropped")
    func maxOverrideOutOfRangeShowsSpecificError() async {
        let store = makeStore()

        await store.send(.maxOverrideChanged("50")) {
            $0.maxOverrideDraft = "50"
        }
        #expect(store.state.maxOverrideValidationError == .maxOutOfRange)

        await store.send(.maxOverrideCommitted)

        #expect(store.state.maxOverrideDraft == "50")
        #expect(store.state.riderProfile.maxOverrideBPM == nil)
    }

    @Test("A resting entry that leaves too small a reserve against max is rejected with the reserve-specific error")
    func restingOverrideTooCloseToMaxShowsReserveError() async {
        // 95 is within restingValidRange (30-100) on its own; only incoherent
        // against this profile's overridden max of 100 (reserve of 5 < 8).
        let store = makeStore(riderProfile: RiderProfile(maxOverrideBPM: 100))

        await store.send(.restingOverrideChanged("95")) {
            $0.restingOverrideDraft = "95"
        }
        #expect(store.state.restingOverrideValidationError == .reserveTooSmall)

        await store.send(.restingOverrideCommitted)

        #expect(store.state.riderProfile.restingOverrideBPM == nil)
    }

    @Test("A max entry that leaves too small a reserve against resting is rejected with the reserve-specific error")
    func maxOverrideTooCloseToRestingShowsReserveError() async {
        // 100 is within maxValidRange (100-230) on its own; only incoherent
        // against this profile's overridden resting of 95 (reserve of 5 < 8).
        let store = makeStore(riderProfile: RiderProfile(restingOverrideBPM: 95))

        await store.send(.maxOverrideChanged("100")) {
            $0.maxOverrideDraft = "100"
        }
        #expect(store.state.maxOverrideValidationError == .reserveTooSmall)

        await store.send(.maxOverrideCommitted)

        #expect(store.state.riderProfile.maxOverrideBPM == nil)
    }

    @Test("Clearing a resting override reverts the field and zone table to the resolved default")
    func clearingRestingOverrideReverts() async {
        let store = makeStore(riderProfile: RiderProfile(restingOverrideBPM: 52))
        #expect(store.state.restingOverrideText == "52")

        await store.send(.restingOverrideChanged("")) {
            $0.restingOverrideDraft = ""
        }
        await store.send(.restingOverrideCommitted) {
            $0.$riderProfile.withLock { $0.restingOverrideBPM = nil }
            $0.restingOverrideDraft = nil
        }

        #expect(store.state.restingOverrideText == "")
        #expect(store.state.restingOverridePlaceholder == "60")
        #expect(store.state.hrZoneRows.map(\.range) == [60...137, 138...150, 151...163, 164...176, 177...190])
    }

    @Test("Clearing a max override reverts the field and zone table to the resolved default")
    func clearingMaxOverrideReverts() async {
        let store = makeStore(riderProfile: RiderProfile(maxOverrideBPM: 200))
        #expect(store.state.maxOverrideText == "200")

        await store.send(.maxOverrideChanged("")) {
            $0.maxOverrideDraft = ""
        }
        await store.send(.maxOverrideCommitted) {
            $0.$riderProfile.withLock { $0.maxOverrideBPM = nil }
            $0.maxOverrideDraft = nil
        }

        #expect(store.state.maxOverrideText == "")
        #expect(store.state.maxOverridePlaceholder == "190")
        #expect(store.state.hrZoneRows.map(\.range) == [60...137, 138...150, 151...163, 164...176, 177...190])
    }

    @Test("Placeholders reflect HealthKit-fetched resting HR and the age-based max estimate when no override is set")
    func placeholdersReflectHealthKitValues() async {
        let store = makeStore(healthKitClient: .mock(
            restingHeartRate: 48,
            dateOfBirth: DateComponents(year: 1990, month: 1, day: 1)
        ))
        store.exhaustivity = .off

        await store.send(.task)
        await store.receive(\.healthProfileFetched) {
            $0.healthRestingBPM = 48
            // Fixed test clock is 2027-01-15; already 37 by 1990-01-01 → 220 − 37 = 183.
            $0.healthMaxBPM = 183
        }

        #expect(store.state.restingOverridePlaceholder == "48")
        #expect(store.state.maxOverridePlaceholder == "183")
        #expect(store.state.restingOverrideText == "")
        #expect(store.state.maxOverrideText == "")
    }

    // MARK: - Accounts (#629)

    private static func stravaRecord(isDisconnected: Bool) -> ConnectedService {
        ConnectedService(
            serviceType: .strava,
            keychainIdentifier: StravaConfig.keychainAccount,
            athleteID: "134815",
            grantedScopes: Set(StravaConfig.requestedScopes),
            connectedAt: Date(timeIntervalSince1970: 1_795_996_800),
            isDisconnected: isDisconnected
        )
    }

    @Test("The Strava row reads Reconnect only for an account Strava revoked")
    func stravaRowReconnect() {
        let storage = FileStorage.inMemory
        withDependencies {
            $0.defaultFileStorage = storage
        } operation: {
            let state = SettingsFeature.State()
            #expect(!state.stravaNeedsReconnect)
            state.$preferences.withLock { $0.connectedServices = [Self.stravaRecord(isDisconnected: false)] }
            #expect(!state.stravaNeedsReconnect)
            state.$preferences.withLock { $0.connectedServices = [Self.stravaRecord(isDisconnected: true)] }
            #expect(state.stravaNeedsReconnect)
        }
    }

    /// S12.1 hands Disconnect up so the revoke outlives the screen it pops (#629).
    @Test("A confirmed Disconnect pops S12.1 and disconnects", arguments: [false, true])
    func disconnectPopsAndDisconnects(disconnectThrows: Bool) async {
        let store = makeStore()
        let disconnects = LockIsolated(0)
        store.dependencies.stravaAuth.disconnect = {
            disconnects.withValue { $0 += 1 }
            if disconnectThrows { throw StravaAuthError.notConnected }
        }

        await store.send(.path(.push(id: 0, state: .stravaAccount(AccountsFeature.State())))) {
            $0.path[id: 0] = .stravaAccount(AccountsFeature.State())
        }
        await store.send(.path(.element(id: 0, action: .stravaAccount(.delegate(.disconnectConfirmed))))) {
            $0.path.pop(from: 0)
        }
        await store.finish()
        #expect(disconnects.value == 1)
    }

    /// `StravaSession` writes the record outside any reducer, so the app learns of a connect from
    /// S12.1, not from watching the preferences (#630).
    @Test("A connect in S12.1 tells the app, which resumes the upload queue")
    func connectTellsApp() async {
        let store = makeStore()

        await store.send(.path(.push(id: 0, state: .stravaAccount(AccountsFeature.State())))) {
            $0.path[id: 0] = .stravaAccount(AccountsFeature.State())
        }
        await store.send(.path(.element(id: 0, action: .stravaAccount(.delegate(.connected)))))
        await store.receive(\.delegate.stravaConnected)
    }

    @Test("Retry in S12.1's Uploads section reaches the app, which queues the ride (#632)")
    func uploadRetryTellsApp() async {
        let store = makeStore()
        let rideId = UUID()

        await store.send(.path(.push(id: 0, state: .stravaAccount(AccountsFeature.State())))) {
            $0.path[id: 0] = .stravaAccount(AccountsFeature.State())
        }
        await store.send(.path(.element(id: 0, action: .stravaAccount(.delegate(.uploadToStrava(rideId: rideId))))))
        await store.receive(.delegate(.uploadToStrava(rideId: rideId)))
    }

    // MARK: Unlock Acme Ride (#789)

    @Test("The row shows until the app is unlocked", arguments: [
        (EntitlementState.trial(daysRemaining: 28), true), (.trial(daysRemaining: 1), true), (.free, true), (.unlocked, false),
    ])
    func unlockRowShown(_ entitlement: EntitlementState, _ isShown: Bool) {
        var state = SettingsFeature.State()
        state.entitlement = entitlement
        #expect(state.showsUnlockRow == isShown)
    }

    /// App Review's way to the purchase, so it can't depend on the Debug menu.
    @Test("The row opens the paywall with the Debug menu hidden, as in a release build")
    func unlockRowOpensPaywall() async {
        var state = SettingsFeature.State()
        state.isDebugMenuShown = false
        let store = TestStore(initialState: state) { SettingsFeature() }
        await store.send(.unlockRowTapped) { $0.paywall = PaywallFeature.State(feature: nil) }
        await store.send(.paywall(.dismiss)) { $0.paywall = nil }
    }
}
