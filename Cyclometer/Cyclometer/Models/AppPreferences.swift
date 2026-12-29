import ComposableArchitecture
import Foundation
import os

private let logger = Logger.cyclometer(.persistence)

/// Persisted, non-physiological rider preferences — the MVP slice of
/// DataModel.md §3.6.
///
/// Stored as a single JSON document rather than a SwiftData `@Model`: exactly one
/// record exists, so there is nothing to query and no relationship worth
/// traversing, and `@Shared` gives synchronous reads instead of an async load in
/// front of every consumer. SwiftData stays reserved for Ride / RadarEvent /
/// TrackPoint, which do need querying.
///
/// Further fields land with the features that consume them.
struct AppPreferences: Codable, Equatable, Sendable {
    /// Wheel rollout in millimetres. Drives the BLE speed and distance
    /// derivation; auto-calibration (#70) writes back here too.
    ///
    /// One global value, which assumes the rider has a single bike. That is an MVP
    /// scoping decision, not the end state — Phase 2 moves this onto the speed-role
    /// PairedSensor, because a CSC speed sensor reads one wheel at a time (on the
    /// hub, or on the chainstay with a spoke magnet), and bikes own their sensors.
    /// See DataModel.md §3.9 and the research note in PRD §8.9.1.
    var wheelCircumferenceMM: Int = WheelPreset.default.circumferenceMM

    /// Every pairing decision the rider has made, one record per sensor per role
    /// (DataModel.md §3.7). This is the source of truth for which peripherals the app
    /// connects to: `BLECSCClient` adopts nothing on its own, and is told what to
    /// reconnect via `setPairedSensors`.
    ///
    /// An `app-preferences.json` written before this field existed decodes to `[]`,
    /// so an existing install simply starts unpaired.
    var pairedSensors: [PairedSensor] = []

    /// Whether the dashboard dims itself after an idle period (#110, S12). Off by
    /// default (#748); the rider turns it on in Settings.
    ///
    /// Only gates the dim. The wake lock is not a preference: a bicycle computer that
    /// blanks mid-ride is broken, not configurable.
    var isAutoDimEnabled: Bool = false

    /// Backlight level the dim drops to, 0…1 (#471, S12's slider). 10% by default, the
    /// fixed level #110 shipped with.
    var autoDimBrightness: Double = 0.1

    /// The S12 slider's range. Above half, a dim would barely save anything.
    static let autoDimBrightnessRange: ClosedRange<Double> = 0...0.5

    /// What a dim sets the backlight to from the rider's own `level`. Clamped, so a rider
    /// already riding darker than the dim level is left there rather than *brightened*.
    /// The real dim and S12's preview both go through this, so the preview shows the dim.
    func dimmedBrightness(from level: Double) -> Double {
        min(level, autoDimBrightness)
    }

    /// Whether S10 looks up the town a free ride started in for its default name (#283) —
    /// "Fargo Morning Loop" rather than "Morning Loop". Off by default (#748); off, the start
    /// coordinate is never sent to Apple's geocoder (PRD §12, Privacy).
    var isPlaceNameLookupEnabled: Bool = false

    /// Whether a ride shows its Live Activity on the Lock Screen and in the Dynamic Island (#313,
    /// PRD §8.10). On by default. It sits behind the system's own setting for the app: both have to
    /// be on. `LiveActivityFeature` reads it when the ride starts and when S12 changes it mid-ride.
    var isLiveActivityEnabled: Bool = true

    /// Speed and distance display units (DataModel.md §3.6). Defaults to the device
    /// locale's measurement system, so a rider who never opens Settings still gets
    /// the units their phone is configured for.
    ///
    /// The S12 picker (`SettingsFeature.State.preferredUnit`) writes here, and
    /// `ActiveRideFeature.State.unitSystem` reads through to this same field (#8),
    /// so a Settings change propagates to the dashboard immediately.
    var preferredUnit: UnitSystem = .system

    /// Whether the ride recorder pauses itself when the rider stops (PRD §8.8, S12).
    /// On by default, matching the value the S12 toggle has carried since it was
    /// ephemeral feature state.
    ///
    /// Nothing reads this yet: `SettingsFeature` still toggles its own copy, and the
    /// stop detection the ride state machine needs lands with #102.
    var isAutoPauseEnabled: Bool = true

    /// Whether motion also resumes a ride the rider paused themselves (#267, S12). On by default
    /// (#748); off, only a pause auto-pause made auto-resumes. Independent of `isAutoPauseEnabled` —
    /// forgetting to tap Resume happens whether or not auto-pause is on.
    var isResumeWhenMovingEnabled: Bool = true

    static let defaultTurnLeadDistanceMeters = 100.0

    /// How far before a turn the rider is told about it, in metres (PRD §8.6: "at configurable
    /// distance from turn"). `NavigationFeature` reads it on every fix. A preference rather than a
    /// constant because PRD calls it configurable, though no S12 row sets it yet (#197).
    var turnLeadDistanceMeters: Double = Self.defaultTurnLeadDistanceMeters

    /// Whether a ride on a route is followed turn by turn (#197 review): the turn overlay and the
    /// off-route banner. Chosen on S05.1 for each ride and remembered as the next ride's starting
    /// point — on until the rider first turns it off. Off, the route is only drawn on the map.
    var isTurnByTurnEnabled: Bool = true

    /// Which way up the full-screen map sheet opens (#199). Toggled on the sheet and remembered, so it
    /// opens the same way next ride and after a relaunch.
    ///
    /// The sheet only: the W8 widget is always heading-up and offers no way out of it (#62).
    var mapOrientation: MapOrientation = .headingUp

    /// The base map S15's full-screen map opens on (#537), the rider's last pick in its options.
    var rideMapBasemap: MapBasemap = .standard

    /// The rider's own dashboard layout, or nil while they're on the factory one (#139). Only
    /// the override is stored, so a rider who never customises follows `.factory` when it changes.
    var dashboardLayoutOverride: DashboardLayout?

    /// The rider's cadence zone boundaries (#79), set in S12. W5 classifies and draws its bands
    /// against them, so a change applies to a ride already in progress.
    var cadenceZones: CadenceZoneBoundaries = .default

    /// Each device's verdict from the last ride it showed up on (#391), for the Start sheet's
    /// warning and the Ride Summary's Sensors section. Keyed by peripheral rather than kept on
    /// `PairedSensor`: the battery and radio belong to the device, not to its roles, so a role
    /// change on S11 — which rebuilds the role records — leaves it alone.
    var sensorHealth: [UUID: SensorHealthReport] = [:]

    /// Which widgets sit where on each dashboard page. S07/S08 (#141, #142) set it; setting the
    /// factory layout, page ids aside, clears the override.
    var dashboardLayout: DashboardLayout {
        get { dashboardLayoutOverride ?? .factory }
        set { dashboardLayoutOverride = newValue.isFactory ? nil : newValue }
    }

    /// The S08 picker sections the rider has collapsed (#517). The collapsed set rather than the
    /// expanded one, so every section — a newly added one too — starts expanded.
    var collapsedWidgetCategories: Set<WidgetCategory> = []

    /// Whether the rider has finished onboarding (S01→S02) at least once (#105). Gates
    /// `AppFeature`'s launch presentation — once true, onboarding never reappears, even
    /// if a permission it once checked is later revoked.
    var hasCompletedOnboarding: Bool = false

    /// Whether the rider has passed the Welcome step specifically, so a relaunch
    /// mid-flow resumes at Sensor Pairing rather than restarting at Welcome (#105).
    /// Meaningless once `hasCompletedOnboarding` is true.
    var hasCompletedWelcomeStep: Bool = false

    /// The rider's connected accounts, one record per service (DataModel.md §3.8, PRD §8.12).
    /// `StravaAuthClient` (#626) writes it: connect adds the record, a refused refresh flags it,
    /// disconnect removes it. The tokens it names stay in the Keychain, never here.
    var connectedServices: [ConnectedService] = []

    /// S10 Sync To's remembered toggles, the rider's last choice per destination (#631). A
    /// destination with no entry has never been chosen. Encodes as a JSON object keyed by
    /// `SyncDestination.rawValue`.
    var syncDestinationDefaults: [SyncDestination: Bool] = [:]

    /// Whether the rider has answered "Add N rides to Apple Health?" since they unlocked (#793,
    /// Monetization.md §4.1): it's asked once, and every launch reports the unlock again. Cleared
    /// when the app goes back to Free, so unlocking after a refund asks about the rides since.
    var hasAnsweredHealthBackfillOffer: Bool = false

    /// Whether the rider has put away the Rides tab's trial banner (#789): it stays away.
    var hasDismissedTrialBanner: Bool = false

    /// Whether the day-29 sheet has been shown and closed (#789): it's shown once.
    var hasSeenTrialEnded: Bool = false

    /// Whether `destination` starts chosen in S10's Sync To: the rider's last choice. Never chosen,
    /// Apple Health is on and a service is off: nothing uploads without the rider choosing it
    /// (PRD §8.12, #631). `finalizeRide` reads Apple Health's, so a ride whose S10 never closed
    /// follows it.
    func isSyncChosen(_ destination: SyncDestination) -> Bool {
        syncDestinationDefaults[destination] ?? (destination == .appleHealth)
    }

    /// The sensor filling `role`, or nil when the role is unpaired. Role-keyed rather
    /// than peripheral-keyed because that is how every consumer asks: one sensor per
    /// role, app-wide, for MVP (DataModel.md §3.9 gives roles a bike dimension in
    /// Phase 2).
    func pairedSensor(for role: SensorRole) -> PairedSensor? {
        pairedSensors.first { $0.role == role }
    }

    /// The CSC-role records grouped the way `BLECSCClient.setPairedSensors` wants them
    /// — one entry per peripheral, so a combo device assigned Both is connected once
    /// holding two roles rather than connected twice.
    ///
    /// Filtered to `SensorRole.cscRoles` because the collection is no longer CSC-only:
    /// radar and heart rate records live here too (#93), and handing their peripheral
    /// IDs to the CSC client would have it connect to a radar looking for 0x1816.
    var cscAssignments: [UUID: Set<SensorRole>] {
        Dictionary(grouping: pairedSensors.filter(\.isCSC), by: \.peripheralID)
            .mapValues { Set($0.map(\.role)) }
    }

    /// Peripherals holding at least one CSC role — the membership test the CSC pairing
    /// screen means when it asks whether a device is already paired. A peripheral
    /// paired only for radar or heart rate is *not* in here, so the screen still offers
    /// it a speed or cadence role.
    var cscPairedIDs: Set<UUID> { Set(cscAssignments.keys) }

    /// Every pairing grouped by peripheral, radar and heart rate included — what the
    /// Sensors screen asks now that it lists all three kinds in one list (#98).
    ///
    /// Unfiltered, unlike `cscAssignments`: that one exists to keep non-CSC peripherals
    /// away from a client that only speaks 0x1816, whereas the screen has to show a
    /// paired device whatever profile it serves, including one that is out of range and
    /// so appears on no discovery stream at all.
    var pairedRoles: [UUID: Set<SensorRole>] {
        Dictionary(grouping: pairedSensors, by: \.peripheralID)
            .mapValues { Set($0.map(\.role)) }
    }

    init() {}

    /// Written by hand because the synthesised `init(from:)` does *not* fall back to
    /// a property's default when its key is absent — it throws `keyNotFound`. A
    /// document written before a field was added would fail to decode entirely, and
    /// `.fileStorage` would hand back a fresh `AppPreferences()`, silently resetting
    /// every *other* preference too. Decoding each field with `decodeIfPresent` is
    /// what actually makes "adding a field is free" (DataModel.md §9) true.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        wheelCircumferenceMM = try container.decodeIfPresent(
            Int.self, forKey: .wheelCircumferenceMM
        ) ?? WheelPreset.default.circumferenceMM
        pairedSensors = try container.decodeIfPresent(
            [PairedSensor].self, forKey: .pairedSensors
        ) ?? []
        isAutoDimEnabled = try container.decodeIfPresent(
            Bool.self, forKey: .isAutoDimEnabled
        ) ?? false
        autoDimBrightness = try container.decodeIfPresent(
            Double.self, forKey: .autoDimBrightness
        ) ?? 0.1
        isPlaceNameLookupEnabled = try container.decodeIfPresent(
            Bool.self, forKey: .isPlaceNameLookupEnabled
        ) ?? false
        isLiveActivityEnabled = try container.decodeIfPresent(
            Bool.self, forKey: .isLiveActivityEnabled
        ) ?? true
        preferredUnit = try container.decodeIfPresent(
            UnitSystem.self, forKey: .preferredUnit
        ) ?? .system
        isAutoPauseEnabled = try container.decodeIfPresent(
            Bool.self, forKey: .isAutoPauseEnabled
        ) ?? true
        isResumeWhenMovingEnabled = try container.decodeIfPresent(
            Bool.self, forKey: .isResumeWhenMovingEnabled
        ) ?? true
        hasCompletedOnboarding = try container.decodeIfPresent(
            Bool.self, forKey: .hasCompletedOnboarding
        ) ?? false
        hasCompletedWelcomeStep = try container.decodeIfPresent(
            Bool.self, forKey: .hasCompletedWelcomeStep
        ) ?? false
        hasAnsweredHealthBackfillOffer = try container.decodeIfPresent(
            Bool.self, forKey: .hasAnsweredHealthBackfillOffer
        ) ?? false
        hasDismissedTrialBanner = try container.decodeIfPresent(
            Bool.self, forKey: .hasDismissedTrialBanner
        ) ?? false
        hasSeenTrialEnded = try container.decodeIfPresent(
            Bool.self, forKey: .hasSeenTrialEnded
        ) ?? false
        turnLeadDistanceMeters = try container.decodeIfPresent(
            Double.self, forKey: .turnLeadDistanceMeters
        ) ?? Self.defaultTurnLeadDistanceMeters
        isTurnByTurnEnabled = try container.decodeIfPresent(
            Bool.self, forKey: .isTurnByTurnEnabled
        ) ?? true
        mapOrientation = try container.decodeIfPresent(
            MapOrientation.self, forKey: .mapOrientation
        ) ?? .headingUp
        // `try?`: a basemap this build doesn't have falls back alone.
        rideMapBasemap = (try? container.decodeIfPresent(
            MapBasemap.self, forKey: .rideMapBasemap
        )) ?? .standard
        // `try?`: boundaries that no longer validate fall back to the defaults rather than
        // throwing and resetting every other preference with them.
        cadenceZones = (try? container.decodeIfPresent(
            CadenceZoneBoundaries.self, forKey: .cadenceZones
        )) ?? .default
        // `try?` for the same reason: a verdict this build can't read is a lost warning, not a
        // reason to reset every preference.
        sensorHealth = (try? container.decodeIfPresent(
            [UUID: SensorHealthReport].self, forKey: .sensorHealth
        )) ?? [:]
        // `try?`, unlike the fields above: an unreadable layout must not throw and reset every
        // other preference with it. A placement that breaks a rule — naming a widget this build
        // doesn't have, or overlapping another — is dropped and the rest kept. Empty pages exist
        // only during S07 edit mode, so one saved by a launch that ended mid-edit is pruned. A
        // layout still invalid after that falls back to the factory one, and one that turns out to
        // be the factory layout is dropped so the rider follows it.
        dashboardLayoutOverride = (try? container.decodeIfPresent(
            DashboardLayout.self, forKey: .dashboardLayoutOverride
        ))
        .map { $0.keepingValidPlacements().prunedEmptyPages() }
        .flatMap { DashboardLayoutValidator.isValid($0) && !$0.isFactory ? $0 : nil }
        // Decoded as names, so one this build doesn't have — from a newer build, or renamed — is
        // dropped alone: the rest stay collapsed, and nothing throws to reset other preferences.
        let collapsedNames = (try? container.decodeIfPresent([String].self, forKey: .collapsedWidgetCategories)) ?? []
        collapsedWidgetCategories = Set(collapsedNames.compactMap(WidgetCategory.init(rawValue:)))
        // Each record decodes on its own, like `DashboardPage`'s placements: one this build can't
        // read — a service a newer build added, say — loses that connection alone, which Reconnect
        // restores, not the rider's other accounts or every other preference.
        connectedServices = ((try? container.decodeIfPresent(
            [LossyConnectedService].self, forKey: .connectedServices
        )) ?? []).compactMap(\.service)
        // Decoded as names, like the collapsed categories: a destination this build doesn't have
        // is dropped alone, and the rest of the rider's choices are kept. Not
        // `uniqueKeysWithValues`, which traps if two names ever read as one destination.
        let syncDefaults = (try? container.decodeIfPresent([String: Bool].self, forKey: .syncDestinationDefaults)) ?? [:]
        syncDestinationDefaults = Dictionary(
            syncDefaults.compactMap { name, isOn in
                SyncDestination(rawValue: name).map { ($0, isOn) }
            },
            uniquingKeysWith: { first, _ in first }
        )
    }

    /// One `connectedServices` record, nil when this build can't read it. Logged, so a rider who
    /// finds Strava disconnected after an update has a reason on record.
    private struct LossyConnectedService: Decodable {
        let service: ConnectedService?

        init(from decoder: any Decoder) throws {
            do {
                service = try ConnectedService(from: decoder)
            } catch {
                logger.error("dropped a connected account this build can't read: \(String(describing: error), privacy: .public)")
                service = nil
            }
        }
    }
}

extension SharedReaderKey where Self == FileStorageKey<AppPreferences>.Default {
    /// Type-safe key so call sites read `@Shared(.appPreferences)` and cannot
    /// accidentally point two features at different storage.
    static var appPreferences: Self {
        Self[
            .fileStorage(AppStateFiles.appPreferences),
            default: AppPreferences()
        ]
    }
}
