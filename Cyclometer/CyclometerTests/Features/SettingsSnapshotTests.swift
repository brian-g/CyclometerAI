import XCTest
import SnapshotTesting
import SwiftUI
import ComposableArchitecture
@testable import Cyclometer

/// S12 — Settings, at the width `Design.sketch` draws the frame at.
///
/// What these pin is the *layout*: the General section (units, wheel size, auto-pause,
/// auto-dim, sensor count), one screen capture per state rather than one per section, the
/// Zones summary rows on the full-height captures below it, then the HR Zones and Cadence
/// Zones pages those rows push (#714).
/// The behaviour behind them belongs to `SettingsFeatureTests`.
///
/// Skipped in CI along with the other snapshot suites — the references were recorded
/// against a local simulator (see `.github/workflows/tests.yml`).
@MainActor
final class SettingsSnapshotTests: XCTestCase {

    /// Same device config as `DeviceManagementSnapshotTests` — the iPhone 17 Pro
    /// `Design.sketch` draws every screen at, 402x874pt.
    private let device = ViewImageConfig(
        safeArea: UIEdgeInsets(top: 62, left: 0, bottom: 34, right: 0),
        size: CGSize(width: 402, height: 874),
        traits: UITraitCollection { traits in
            traits.horizontalSizeClass = .compact
            traits.verticalSizeClass = .regular
            traits.displayScale = 3
        }
    )

    /// The same device stretched tall enough to hold the whole list, so sections below the
    /// first screen, such as Cadence Zones (#79), are on the reference too.
    private lazy var fullHeightDevice = ViewImageConfig(
        safeArea: device.safeArea,
        size: CGSize(width: device.size!.width, height: 2_200),
        traits: device.traits
    )

    // MARK: Harness

    /// S12 itself.
    private func screen(
        wheelCircumferenceMM: Int = WheelPreset.default.circumferenceMM,
        pairedSensors: [PairedSensor] = [],
        riderProfile profile: RiderProfile = RiderProfile(),
        isSystemLiveActivityEnabled: Bool = true,
        isAutoDimEnabled: Bool = true,
        customCircumferenceDraft: String? = nil,
        connectedServices: [ConnectedService] = [],
        deferredHealthRideCount: Int = 0,
        entitlement: EntitlementState = .unlocked
    ) -> some View {
        let store = makeStore(
            wheelCircumferenceMM: wheelCircumferenceMM,
            pairedSensors: pairedSensors,
            riderProfile: profile,
            isSystemLiveActivityEnabled: isSystemLiveActivityEnabled,
            isAutoDimEnabled: isAutoDimEnabled,
            customCircumferenceDraft: customCircumferenceDraft,
            connectedServices: connectedServices,
            deferredHealthRideCount: deferredHealthRideCount,
            entitlement: entitlement
        )
        // The app's own stack, so the Accounts row's `NavigationLink(state:)` has its destination
        // and draws as it does in the app (#629). Start Ride is hidden, as before the stack moved.
        return SettingsNavigationStack(store: store, isStartRideHidden: true)
        // Explicit rather than ambient: a reference recorded against whatever the host
        // bundle resolved would silently encode that instead of the token.
        .tint(Color.cyPrimary)
    }

    /// A page S12 pushes (#714), in a stack of its own so it draws its title as it does pushed.
    private func page(_ content: some View) -> some View {
        NavigationStack { content }
            .tint(Color.cyPrimary)
    }

    /// Each store gets its own in-memory file system, and the seed happens in the same
    /// scope — otherwise the seed and the store read different storage. Same idiom as
    /// `SettingsFeatureTests.makeStore` / `DeviceManagementSnapshotTests.screen`.
    private func makeStore(
        wheelCircumferenceMM: Int = WheelPreset.default.circumferenceMM,
        pairedSensors: [PairedSensor] = [],
        riderProfile profile: RiderProfile = RiderProfile(),
        isSystemLiveActivityEnabled: Bool = true,
        isAutoDimEnabled: Bool = true,
        customCircumferenceDraft: String? = nil,
        restingOverrideDraft: String? = nil,
        maxOverrideDraft: String? = nil,
        connectedServices: [ConnectedService] = [],
        deferredHealthRideCount: Int = 0,
        entitlement: EntitlementState = .unlocked
    ) -> StoreOf<SettingsFeature> {
        let storage = FileStorage.inMemory
        return withDependencies {
            $0.defaultFileStorage = storage
        } operation: {
            @Shared(.appPreferences) var preferences
            $preferences.withLock {
                // Pinned rather than left at `.system`: the fallback reads
                // `Locale.current`, and a reference recorded on a machine with a
                // different locale would silently differ (#108's "no test depends
                // on the host machine's locale" criterion, applied to a pixel
                // reference rather than an assertion).
                $0.preferredUnit = .imperial
                $0.wheelCircumferenceMM = wheelCircumferenceMM
                $0.pairedSensors = pairedSensors
                $0.isAutoDimEnabled = isAutoDimEnabled
                $0.connectedServices = connectedServices
            }
            @Shared(.riderProfile) var riderProfile
            $riderProfile.withLock { $0 = profile }
            // Seeded as well as stubbed: the snapshot doesn't wait for `.task` to read it.
            var state = SettingsFeature.State()
            state.entitlement = entitlement
            state.isSystemLiveActivityEnabled = isSystemLiveActivityEnabled
            state.deferredHealthRideCount = deferredHealthRideCount
            state.customCircumferenceDraft = customCircumferenceDraft
            state.restingOverrideDraft = restingOverrideDraft
            state.maxOverrideDraft = maxOverrideDraft
            // Debug builds only: no rider sees it, so no reference does either.
            state.isDebugMenuShown = false
            var liveActivityClient = LiveActivityClient.testValue
            liveActivityClient.isEnabled = { isSystemLiveActivityEnabled }
            return Store(initialState: state) {
                SettingsFeature()
            } withDependencies: {
                $0.bleCSCClient = .testValue
                $0.variaRadarClient = .testValue
                $0.bleHRClient = .testValue
                $0.healthKitClient = .testValue
                $0.liveActivityClient = liveActivityClient
                $0.persistenceClient = .mock(deferredHealthRideCount: deferredHealthRideCount)
                $0.date = .constant(Date(timeIntervalSince1970: 1_000_000))
                $0.continuousClock = TestClock()
                $0.defaultFileStorage = storage
            }
        }
    }

    /// `testName` defaults to the *caller's* `#function` — Swift evaluates a magic
    /// literal default at the call site — so references are filed under the test that
    /// asked for them rather than under this helper.
    private func assertBothSchemes(
        _ view: some View,
        named name: String,
        on config: ViewImageConfig? = nil,
        file: StaticString = #filePath,
        testName: String = #function,
        line: UInt = #line
    ) {
        assertSnapshot(
            of: UIHostingController(rootView: view.preferredColorScheme(.light)),
            as: .image(on: config ?? device, traits: .snapshot()),
            named: "\(name)-light", file: file, testName: testName, line: line
        )
        assertSnapshot(
            of: UIHostingController(rootView: view.preferredColorScheme(.dark)),
            as: .image(on: config ?? device, traits: .snapshot(.dark)),
            named: "\(name)-dark", file: file, testName: testName, line: line
        )
    }

    // MARK: Tests

    /// Default preferences and rider profile — a preset wheel size, nothing paired. The
    /// frame ends at Sensors; `testSettingsFullHeight` reaches the zones.
    func testDefault() {
        assertBothSchemes(screen(), named: "default")
    }

    /// Unlock Acme Ride (#789), with the days left in the trial and, once Free, without. Every other
    /// reference is of the unlocked app, which has no row.
    func testUnlockRow() {
        assertBothSchemes(screen(entitlement: .trial(daysRemaining: 10)), named: "trial")
        assertBothSchemes(screen(entitlement: .free), named: "free")
    }

    /// A non-preset circumference, which is the only thing that reveals the manual
    /// entry field, plus a couple of paired sensors so the Sensors row's trailing
    /// count reads something other than zero. The value is in range, so the row
    /// shows no message (#429).
    func testCustomWheelCircumference() {
        assertBothSchemes(
            screen(
                wheelCircumferenceMM: 2140,
                pairedSensors: [
                    PairedSensor(peripheralID: UUID(), role: .speed, displayName: "Wahoo RPM"),
                    PairedSensor(peripheralID: UUID(), role: .radar, displayName: "Varia RTL515")
                ]
            ),
            named: "customWheelCircumference"
        )
    }

    /// An out-of-range draft in the manual field: the range message appears under
    /// Circumference, in that row (#424), in `cyRatingBad` (#429).
    func testCustomWheelCircumferenceInvalid() {
        assertBothSchemes(
            screen(wheelCircumferenceMM: 2140, customCircumferenceDraft: "900"),
            named: "customWheelCircumferenceInvalid"
        )
    }

    /// The HR Zones page at its defaults (#714): the Resting and Max HR placeholders, steppers on
    /// Z1–Z4, Reset, and the Apple Health footer.
    func testHRZonesEditor() {
        assertBothSchemes(page(HRZonesView(store: makeStore())), named: "hrZonesEditor")
    }

    /// Both HR overrides set (#162) — the two fields show real committed numbers rather than the
    /// placeholder hint `testHRZonesEditor` exercises — and the zones moved to match. S12's bar
    /// sits below the first screen, so `SettingsFeatureTests` pins that it follows them.
    func testHRZoneOverridesSet() {
        let profile = RiderProfile(restingOverrideBPM: 52, maxOverrideBPM: 185)
        assertBothSchemes(page(HRZonesView(store: makeStore(riderProfile: profile))), named: "hrZoneOverridesSet")
    }

    /// Both HR override drafts out of range — the inputs `SettingsFeatureTests` pins to
    /// `.restingOutOfRange` / `.maxOutOfRange` — so each row's error shows in
    /// `cyRatingBad` (#429).
    func testHRZoneOverridesInvalid() {
        assertBothSchemes(
            page(HRZonesView(store: makeStore(restingOverrideDraft: "20", maxOverrideDraft: "50"))),
            named: "hrZoneOverridesInvalid"
        )
    }

    /// The Cadence Zones page at its defaults (#79, #714): the issue's default ranges, steppers on
    /// Z1–Z4, and Reset.
    func testCadenceZonesEditor() {
        assertBothSchemes(page(CadenceZonesView(store: makeStore())), named: "cadenceZonesEditor")
    }

    /// The whole list at its defaults, down to About — the Accounts section's Strava row with
    /// nothing connected (#629) sits below the first screen.
    func testSettingsFullHeight() {
        assertBothSchemes(screen(), named: "fullHeight", on: fullHeightDevice)
    }

    /// Rides finished while Free wait to be added (#793): the button that ends Accounts.
    func testSettingsDeferredHealthRides() {
        assertBothSchemes(screen(deferredHealthRideCount: 3), named: "deferredHealthRides", on: fullHeightDevice)
    }

    /// Strava revoked access (#629): the Accounts row reads "Reconnect". Full height, as Accounts
    /// sits below the first screen.
    func testStravaNeedsReconnect() {
        assertBothSchemes(
            screen(connectedServices: [
                ConnectedService(
                    serviceType: .strava,
                    keychainIdentifier: StravaConfig.keychainAccount,
                    athleteID: "134815",
                    grantedScopes: Set(StravaConfig.requestedScopes),
                    connectedAt: Date(timeIntervalSince1970: 1_795_996_800),
                    isDisconnected: true
                ),
            ]),
            named: "stravaNeedsReconnect",
            on: fullHeightDevice
        )
    }

    /// Auto-dim off: the Dimmed Brightness slider under its toggle is gone (#471).
    func testAutoDimOff() {
        assertBothSchemes(screen(isAutoDimEnabled: false), named: "autoDimOff")
    }

    /// Live Activities turned off for the app in iOS Settings (#313): the Show Live Activity
    /// toggle is disabled, and its row explains and links to iOS Settings.
    func testLiveActivitiesOffInIOS() {
        assertBothSchemes(screen(isSystemLiveActivityEnabled: false), named: "liveActivitiesOffInIOS")
    }
}
