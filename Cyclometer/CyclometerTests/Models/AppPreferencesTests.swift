import Testing
import Foundation
@testable import Cyclometer

@Suite("AppPreferences")
struct AppPreferencesTests {

    private static let comboID = UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")!
    private static let cadenceID = UUID(uuidString: "00000000-0000-0000-0000-0000000000B2")!
    private static let radarID = UUID(uuidString: "00000000-0000-0000-0000-0000000000C3")!
    private static let hrID = UUID(uuidString: "00000000-0000-0000-0000-0000000000D4")!

    @Test("Each role resolves to the sensor holding it")
    func lookupPerRole() {
        var preferences = AppPreferences()
        preferences.pairedSensors = [
            PairedSensor(peripheralID: Self.comboID, role: .speed, displayName: "Wahoo RPM"),
            PairedSensor(peripheralID: Self.cadenceID, role: .cadence, displayName: "GSC-10")
        ]

        #expect(preferences.pairedSensor(for: .speed)?.peripheralID == Self.comboID)
        #expect(preferences.pairedSensor(for: .cadence)?.peripheralID == Self.cadenceID)
    }

    @Test("An unpaired role resolves to nil")
    func lookupMissingRole() {
        var preferences = AppPreferences()
        preferences.pairedSensors = [
            PairedSensor(peripheralID: Self.comboID, role: .speed, displayName: "Wahoo RPM")
        ]

        #expect(preferences.pairedSensor(for: .cadence) == nil)
    }

    /// A combo device assigned Both is two records sharing one peripheral — the shape
    /// DataModel.md §3.7 specifies, and what makes role-keyed lookup work unchanged.
    @Test("A combo sensor fills both roles from two records")
    func comboSensorAtTwoRoles() {
        var preferences = AppPreferences()
        preferences.pairedSensors = [
            PairedSensor(peripheralID: Self.comboID, role: .speed, displayName: "Wahoo RPM"),
            PairedSensor(peripheralID: Self.comboID, role: .cadence, displayName: "Wahoo RPM")
        ]

        #expect(preferences.pairedSensor(for: .speed)?.peripheralID == Self.comboID)
        #expect(preferences.pairedSensor(for: .cadence)?.peripheralID == Self.comboID)
        // One peripheral, two roles — not two connections.
        #expect(preferences.cscAssignments == [Self.comboID: [.speed, .cadence]])
    }

    @Test("Assignments group by peripheral")
    func assignmentsGroupByPeripheral() {
        var preferences = AppPreferences()
        preferences.pairedSensors = [
            PairedSensor(peripheralID: Self.comboID, role: .speed, displayName: "Wahoo RPM"),
            PairedSensor(peripheralID: Self.cadenceID, role: .cadence, displayName: "GSC-10")
        ]

        #expect(preferences.cscAssignments == [
            Self.comboID: [.speed],
            Self.cadenceID: [.cadence]
        ])
    }

    @Test("No pairings means nothing to connect")
    func emptyAssignments() {
        #expect(AppPreferences().cscAssignments.isEmpty)
        #expect(AppPreferences().pairedSensor(for: .speed) == nil)
    }

    /// Every field is set away from its default, so a field left out of the hand-written
    /// `init(from:)` fails here instead of passing because both sides happen to hold the
    /// default.
    @Test("Preferences round-trip through JSON")
    func jsonRoundTrip() throws {
        var preferences = AppPreferences()
        preferences.wheelCircumferenceMM = 2155
        // Default false since #748.
        preferences.isAutoDimEnabled = true
        // Added by #471.
        preferences.autoDimBrightness = 0.3
        preferences.isAutoPauseEnabled = false
        // Added by #267, default true since #748.
        preferences.isResumeWhenMovingEnabled = false
        // Whichever unit the machine's locale is not — a literal would be the default
        // on half of all machines, and prove nothing there.
        preferences.preferredUnit = UnitSystem.system == .metric ? .imperial : .metric
        preferences.pairedSensors = [
            PairedSensor(peripheralID: Self.comboID, role: .speed, displayName: "Wahoo RPM"),
            PairedSensor(peripheralID: Self.cadenceID, role: .cadence, displayName: nil)
        ]
        // Added by #105, both default false — set away from default like every
        // other field, or a broken decodeIfPresent line for either would pass here.
        preferences.hasCompletedOnboarding = true
        preferences.hasCompletedWelcomeStep = true
        // Added by #197.
        preferences.turnLeadDistanceMeters = 150
        preferences.isTurnByTurnEnabled = false
        // Added by #199.
        preferences.mapOrientation = .northUp
        // Added by #537.
        preferences.rideMapBasemap = .hybrid
        // Added by #283, default false since #748.
        preferences.isPlaceNameLookupEnabled = true
        // Added by #313.
        preferences.isLiveActivityEnabled = false
        // Added by #139.
        preferences.dashboardLayout = DashboardLayout(pages: [
            DashboardPage(placements: [WidgetPlacement(PaceDashboardWidget.self, size: .oneByOne, row: 6, column: 1)])
        ])
        // Added by #517, default empty.
        preferences.collapsedWidgetCategories = [.route, .heartRate]
        // Added by #628, both default empty.
        preferences.connectedServices = [Self.stravaAccount]
        preferences.syncDestinationDefaults = [.appleHealth: false, .service(.strava): true]
        // Added by #789, both default false.
        preferences.hasDismissedTrialBanner = true
        preferences.hasSeenTrialEnded = true

        let data = try JSONEncoder().encode(preferences)
        #expect(try JSONDecoder().decode(AppPreferences.self, from: data) == preferences)
    }

    /// An `app-preferences.json` written before #67 has no `pairedSensors` key.
    /// Decoding must fall back to the property default rather than throw, otherwise
    /// an upgrading rider loses their wheel circumference too (DataModel.md §9).
    @Test("A document written before pairings existed still decodes")
    func decodesDocumentWithoutPairedSensors() throws {
        let legacy = Data(#"{"wheelCircumferenceMM":2136}"#.utf8)

        let decoded = try JSONDecoder().decode(AppPreferences.self, from: legacy)

        #expect(decoded.wheelCircumferenceMM == 2136)
        #expect(decoded.pairedSensors.isEmpty)
        // Added by #110, so an older document has no key — auto-dim starts off (#748).
        #expect(decoded.isAutoDimEnabled == false)
        // Added by #471; dims to #110's fixed 10%.
        #expect(decoded.autoDimBrightness == 0.1)
        // Added by #793: an unlock's offer hasn't been answered.
        #expect(decoded.hasAnsweredHealthBackfillOffer == false)
        // Added by #789: neither has been shown.
        #expect(decoded.hasDismissedTrialBanner == false)
        #expect(decoded.hasSeenTrialEnded == false)
        // Added by #94, likewise absent from an older document.
        #expect(decoded.isAutoPauseEnabled)
        // Added by #267; motion also resumes a manual pause (#748).
        #expect(decoded.isResumeWhenMovingEnabled)
        // Compared against `.system` rather than a literal because the decode fallback
        // reads `Locale.current` and has no seam to stub — asserting `.imperial` here
        // would only pass on a US/UK machine. `UnitSystemTests` covers the mapping
        // itself against named locales; this pins that the fallback is the locale
        // default rather than a hardcoded case.
        #expect(decoded.preferredUnit == .system)
        // Added by #197, likewise absent from an older document.
        #expect(decoded.turnLeadDistanceMeters == AppPreferences.defaultTurnLeadDistanceMeters)
        // Added by #197's review; turn-by-turn starts on.
        #expect(decoded.isTurnByTurnEnabled)
        // Added by #283; place names start off (#748).
        #expect(decoded.isPlaceNameLookupEnabled == false)
        // Added by #313; the Live Activity starts on.
        #expect(decoded.isLiveActivityEnabled)
        // Added by #199; the map sheet starts heading-up.
        #expect(decoded.mapOrientation == .headingUp)
        // Added by #537; S15's map starts on the standard map.
        #expect(decoded.rideMapBasemap == .standard)
        // Added by #139; the dashboard starts on the factory layout.
        #expect(decoded.dashboardLayout == .factory)
        // Added by #517; every Add Widget section starts expanded.
        #expect(decoded.collapsedWidgetCategories.isEmpty)
        // Added by #628; no account connected, and no Sync To choice made yet.
        #expect(decoded.connectedServices.isEmpty)
        #expect(decoded.syncDestinationDefaults.isEmpty)
    }

    private static let stravaAccount = ConnectedService(
        serviceType: .strava,
        keychainIdentifier: "strava",
        athleteID: "12345",
        grantedScopes: ["read", "activity:write"],
        connectedAt: Date(timeIntervalSince1970: 1_800_000_000),
        isDisconnected: true
    )

    /// Keyed by raw value, so the file reads as a plain object rather than the alternating
    /// `[key, value, …]` array a dictionary keyed by the synthesized enum encoding would be.
    @Test("Sync To defaults are stored as an object keyed by destination name")
    func syncDefaultsEncodeAsAnObject() throws {
        var preferences = AppPreferences()
        preferences.syncDestinationDefaults = [.appleHealth: true, .service(.strava): false]

        let data = try JSONEncoder().encode(preferences)
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])

        #expect(object["syncDestinationDefaults"] as? [String: Bool] == ["appleHealth": true, "strava": false])
    }

    /// A destination added by a newer build, read by this one.
    @Test("An unknown Sync To destination is dropped; the rest are kept")
    func unknownSyncDestinationIsDropped() throws {
        let json = Data(#"{"wheelCircumferenceMM":2136,"syncDestinationDefaults":{"strava":true,"garminConnect":true}}"#.utf8)
        let decoded = try JSONDecoder().decode(AppPreferences.self, from: json)
        #expect(decoded.syncDestinationDefaults == [.service(.strava): true])
        #expect(decoded.wheelCircumferenceMM == 2136)
    }

    /// A record this build can't read, such as a service it doesn't have, loses that connection
    /// alone (Reconnect restores it), not the rider's other accounts or preferences. The unknown
    /// record is complete apart from its service, so the service is what this tests.
    @Test("An unreadable connected account is dropped; the rest are kept")
    func unreadableConnectedServiceIsDropped() throws {
        let strava = #"{"serviceType":"strava","keychainIdentifier":"strava","athleteID":"12345","grantedScopes":["read"],"connectedAt":0,"isDisconnected":false}"#
        let garmin = strava.replacingOccurrences(of: #""serviceType":"strava""#, with: #""serviceType":"garminConnect""#)
        let json = Data(#"{"wheelCircumferenceMM":2136,"connectedServices":[\#(garmin),\#(strava)]}"#.utf8)
        let decoded = try JSONDecoder().decode(AppPreferences.self, from: json)
        #expect(decoded.connectedServices.map(\.serviceType) == [.strava])
        #expect(decoded.wheelCircumferenceMM == 2136)
    }

    /// Records saved before #629 carry the athlete's name, which is no longer kept (PRD §8.12). The
    /// account must survive it: a record that failed to decode would silently disconnect the rider.
    @Test("A record saved with the athlete's name still decodes")
    func recordWithStoredNameDecodes() throws {
        let strava = #"{"serviceType":"strava","keychainIdentifier":"strava","athleteID":"12345","accountDisplayName":"Ada Lovelace","grantedScopes":["read"],"connectedAt":0,"isDisconnected":false}"#
        let json = Data(#"{"wheelCircumferenceMM":2136,"connectedServices":[\#(strava)]}"#.utf8)
        let decoded = try JSONDecoder().decode(AppPreferences.self, from: json)
        #expect(decoded.connectedServices.map(\.athleteID) == ["12345"])
    }

    /// `imagery`, offered while #537 was built and then dropped, or a basemap from a newer build.
    @Test("A basemap this build doesn't have falls back to Standard and keeps the rest")
    func unknownBasemapFallsBack() throws {
        let json = Data(#"{"wheelCircumferenceMM":2136,"rideMapBasemap":"imagery"}"#.utf8)
        let decoded = try JSONDecoder().decode(AppPreferences.self, from: json)
        #expect(decoded.rideMapBasemap == .standard)
        #expect(decoded.wheelCircumferenceMM == 2136)
    }

    /// A layout naming a widget this build doesn't have — written by a newer version, or holding
    /// one since removed — drops that widget and keeps the rest of the rider's layout.
    @Test("A layout with an unknown widget keeps its other widgets")
    func unknownWidgetIsDropped() throws {
        let json = Data(#"""
        {"wheelCircumferenceMM":2155,
         "dashboardLayoutOverride":{"pages":[{"placements":[
           {"widgetID":"noSuchWidget","size":"oneByOne","row":0,"column":0},
           {"widgetID":"pace","size":"oneByOne","row":0,"column":1}]}]}}
        """#.utf8)

        let decoded = try JSONDecoder().decode(AppPreferences.self, from: json)

        #expect(decoded.dashboardLayout.pages.map(\.placements) == [
            [WidgetPlacement(PaceDashboardWidget.self, size: .oneByOne, row: 0, column: 1)]
        ])
        #expect(decoded.wheelCircumferenceMM == 2155)
    }

    /// A layout that doesn't decode at all must not throw: a throw resets every other preference.
    @Test("An unreadable layout falls back to the factory layout")
    func unreadableLayoutFallsBackToFactory() throws {
        let json = Data(#"{"wheelCircumferenceMM":2155,"dashboardLayoutOverride":{"pages":"nope"}}"#.utf8)

        let decoded = try JSONDecoder().decode(AppPreferences.self, from: json)

        #expect(decoded.dashboardLayout == .factory)
        #expect(decoded.wheelCircumferenceMM == 2155)
    }

    /// A collapsed section this build doesn't have (#517) is dropped alone: the known ones stay
    /// collapsed, and no other preference resets.
    @Test("An unknown collapsed category is dropped; the rest are kept")
    func unknownCollapsedCategoryFallsBack() throws {
        let json = Data(#"{"wheelCircumferenceMM":2155,"collapsedWidgetCategories":["route","force"]}"#.utf8)

        let decoded = try JSONDecoder().decode(AppPreferences.self, from: json)

        #expect(decoded.collapsedWidgetCategories == [.route])
        #expect(decoded.wheelCircumferenceMM == 2155)
    }

    /// Only a rider's own layout is stored (#139 review). A copy of `.factory` written on the
    /// first save would pin every rider to today's factory layout when it later changes.
    @Test("The factory layout is never written to the preferences file")
    func factoryLayoutIsNotPersisted() throws {
        var preferences = AppPreferences()
        let json = String(decoding: try JSONEncoder().encode(preferences), as: UTF8.self)
        #expect(!json.contains("dashboardLayout"))

        preferences.dashboardLayout = DashboardLayout(pages: [
            DashboardPage(placements: [WidgetPlacement(PaceDashboardWidget.self, size: .oneByOne, row: 0, column: 0)])
        ])
        #expect(preferences.dashboardLayoutOverride != nil)
        preferences.dashboardLayout = .factory
        #expect(preferences.dashboardLayoutOverride == nil)
    }

    /// A copy of the factory layout with other page ids — one saved by an earlier launch, whose
    /// `.factory` minted different ones — is still the factory layout (#141 review).
    @Test("Setting or decoding a copy of the factory layout keeps no override")
    func factoryCopyIsNotAnOverride() throws {
        let copy = DashboardLayout(pages: DashboardLayout.factory.pages.map { DashboardPage(placements: $0.placements) })
        var preferences = AppPreferences()
        preferences.dashboardLayout = copy
        #expect(preferences.dashboardLayoutOverride == nil)

        let json = Data(#"{"dashboardLayoutOverride":"#.utf8) + (try JSONEncoder().encode(copy)) + Data("}".utf8)
        let decoded = try JSONDecoder().decode(AppPreferences.self, from: json)
        #expect(decoded.dashboardLayoutOverride == nil)
    }

    /// Once riders have their own layouts, one bad placement mustn't cost them the rest (#139
    /// review): the overlap drops the later widget only.
    @Test("A layout with an overlapping widget keeps its other widgets")
    func overlappingWidgetIsDropped() throws {
        var preferences = AppPreferences()
        preferences.wheelCircumferenceMM = 2155
        let pace = WidgetPlacement(PaceDashboardWidget.self, size: .oneByOne, row: 0, column: 0)
        let layout = DashboardLayout(pages: [
            DashboardPage(placements: [
                pace,
                WidgetPlacement(HeartRateDashboardWidget.self, size: .oneByOne, row: 0, column: 0),
            ])
        ])
        preferences.dashboardLayout = layout

        let decoded = try JSONDecoder().decode(AppPreferences.self, from: JSONEncoder().encode(preferences))

        #expect(decoded.dashboardLayout == DashboardLayout(pages: [DashboardPage(id: layout.pages[0].id, placements: [pace])]))
        #expect(decoded.wheelCircumferenceMM == 2155)
    }

    /// Empty pages only exist during S07 edit mode (#141). A launch that ended mid-edit — the app
    /// killed before Done — leaves them in the file; the next launch doesn't show them.
    @Test("A saved layout's empty pages are pruned on decode")
    func emptyPagesArePrunedOnDecode() throws {
        var preferences = AppPreferences()
        let filled = DashboardPage(placements: [WidgetPlacement(PaceDashboardWidget.self, size: .oneByOne, row: 0, column: 0)])
        preferences.dashboardLayout = DashboardLayout(pages: [DashboardPage(placements: []), filled, DashboardPage(placements: [])])

        let decoded = try JSONDecoder().decode(AppPreferences.self, from: JSONEncoder().encode(preferences))

        #expect(decoded.dashboardLayout == DashboardLayout(pages: [filled]))
    }

    @Test("A layout with no pages falls back to the factory layout")
    func pagelessLayoutFallsBackToFactory() throws {
        let json = Data(#"{"wheelCircumferenceMM":2155,"dashboardLayoutOverride":{"pages":[]}}"#.utf8)

        let decoded = try JSONDecoder().decode(AppPreferences.self, from: json)

        #expect(decoded.dashboardLayout == .factory)
        #expect(decoded.wheelCircumferenceMM == 2155)
    }

    /// #93 moved `SensorRole` out of `BLECSCClient` and added `.radar` / `.heartRate`.
    /// The `speed` and `cadence` raw values did not change, so a document written
    /// before the move must still decode with its pairings intact (DataModel.md §3.7).
    @Test("A document written before the role enum moved still decodes")
    func decodesDocumentWrittenBeforeRoleMove() throws {
        let legacy = Data(#"""
        {"wheelCircumferenceMM":2096,"pairedSensors":[\#
        {"peripheralID":"00000000-0000-0000-0000-0000000000A1",\#
        "role":"speed","displayName":"Wahoo RPM"},\#
        {"peripheralID":"00000000-0000-0000-0000-0000000000A1",\#
        "role":"cadence","displayName":"Wahoo RPM"}]}
        """#.utf8)

        let decoded = try JSONDecoder().decode(AppPreferences.self, from: legacy)

        #expect(decoded.pairedSensor(for: .speed)?.peripheralID == Self.comboID)
        #expect(decoded.pairedSensor(for: .cadence)?.displayName == "Wahoo RPM")
        #expect(decoded.cscAssignments == [Self.comboID: [.speed, .cadence]])
    }

    /// The CSC client is told what to reconnect via this map, and it only speaks
    /// 0x1816 — a radar or HR peripheral reaching it would have it chase a service the
    /// device does not advertise (#93).
    @Test("Radar and heart rate records stay out of the CSC assignments")
    func cscAssignmentsExcludeNonCSCRoles() {
        var preferences = AppPreferences()
        preferences.pairedSensors = [
            PairedSensor(peripheralID: Self.radarID, role: .radar, displayName: "RTL515"),
            PairedSensor(peripheralID: Self.hrID, role: .heartRate, displayName: "HRM-Dual"),
            PairedSensor(peripheralID: Self.comboID, role: .speed, displayName: "Wahoo RPM")
        ]

        #expect(preferences.cscAssignments == [Self.comboID: [.speed]])
        // Still reachable by role — the filter is about who gets connected, not what
        // is persisted.
        #expect(preferences.pairedSensor(for: .radar)?.peripheralID == Self.radarID)
    }

    /// The raw values are what land in the file, so renaming a case silently orphans
    /// every record that used it.
    @Test("Role raw values are stable", arguments: [
        (SensorRole.radar, "radar"),
        (SensorRole.heartRate, "heartRate"),
        (SensorRole.speed, "speed"),
        (SensorRole.cadence, "cadence"),
        (SensorRole.power, "power")
    ])
    func roleRawValues(role: SensorRole, raw: String) {
        #expect(role.rawValue == raw)
    }

    /// `roleRawValues` hardcodes its rows, so a case added without one would go
    /// unpinned. This is the test that fails when that happens. It also pins
    /// declaration order, which `allCases` exposes to the S11 row subtitle and to the
    /// order records are written in (`DeviceManagementFeature.apply`).
    @Test("Every role is pinned, in DataModel §3.7 order")
    func roleCasesAreExhaustive() {
        #expect(SensorRole.allCases.map(\.rawValue) == [
            "radar", "heartRate", "speed", "cadence", "power"
        ])
    }

    /// `cscRoles` is what keeps radar, HR and power peripherals away from a client that
    /// only speaks 0x1816. Pinned because the set is written out by hand, so a role
    /// added to the enum does not join it automatically.
    @Test("Only speed and cadence are CSC roles")
    func cscRolesMembership() {
        #expect(SensorRole.cscRoles == [.speed, .cadence])
        // `PairedSensor.isCSC` is the predicate every write site on the Sensors screen
        // scopes itself with, so it has to agree with the set for all five roles.
        for role in SensorRole.allCases {
            let record = PairedSensor(peripheralID: Self.comboID, role: role, displayName: nil)
            #expect(record.isCSC == SensorRole.cscRoles.contains(role))
        }
    }
}
