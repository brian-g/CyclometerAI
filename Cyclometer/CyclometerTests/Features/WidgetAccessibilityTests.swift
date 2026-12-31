import ComposableArchitecture
import CoreLocation
import Testing
import SwiftUI
import UIKit
@testable import Cyclometer

/// #361 — every widget whose tap opens a detail sheet is one VoiceOver button, reading its title and
/// what the card shows, and a double-tap opens the sheet a tap does.
///
/// Serialized: each element test owns a window and holds the process-wide automation switch, and
/// `Host.settle()` spins the main run loop, where a parallel test would otherwise run in between.
@MainActor
@Suite(.serialized)
struct WidgetAccessibilityTests {

    private let turn = Maneuver(
        coordinate: RouteCoordinate(latitude: 0, longitude: 0, elevationMeters: nil),
        direction: .right,
        name: "Turn right onto County Road S",
        distanceAlongRouteMeters: 1_000
    )

    // MARK: - Spoken text

    @Test func cadenceReadsWhatEachSizeShows() {
        let live = { (size: WidgetSize) in
            CadenceWidget(cadence: 92, cadenceHistory: [], averageCadence: 88, maxCadence: 110, size: size)
        }
        #expect(live(.oneByOne).accessibilityValue == "92 rpm, zone 3")
        #expect(live(.twoByOne).accessibilityValue == "92 rpm, zone 3, average 88, maximum 110")
    }

    /// A ride averaging 88 rpm, at `rpm` now.
    private func cadence(_ rpm: Int?, _ size: WidgetSize) -> String {
        CadenceWidget(cadence: rpm, cadenceHistory: [], averageCadence: 88, maxCadence: 110, size: size)
            .accessibilityValue
    }

    /// The ▲/▼ against the ride average, read as W1's is (#401).
    @Test func cadenceReadsItsTrend() {
        #expect(cadence(95, .oneByOne) == "95 rpm, zone 4, above average")
        #expect(cadence(95, .twoByOne) == "95 rpm, zone 4, above average, average 88, maximum 110")
        #expect(cadence(80, .oneByOne) == "80 rpm, zone 2, below average")
        #expect(cadence(80, .twoByOne) == "80 rpm, zone 2, below average, average 88, maximum 110")
    }

    /// No ▲/▼ to read: within 5 rpm of the average, coasting, with no reading, or before any pedalling.
    @Test func cadenceReadsNoTrendWhenEvenCoastingOrWithoutAReading() {
        let noAverage = CadenceWidget(cadence: 95, cadenceHistory: [], averageCadence: 0, maxCadence: 0, size: .oneByOne)
        #expect(noAverage.accessibilityValue == "95 rpm, zone 4")
        #expect(cadence(93, .oneByOne) == "93 rpm, zone 3")
        #expect(cadence(93, .twoByOne) == "93 rpm, zone 3, average 88, maximum 110")
        #expect(cadence(0, .oneByOne) == "0 rpm")
        #expect(cadence(0, .twoByOne) == "0 rpm, average 88, maximum 110")
        #expect(cadence(nil, .oneByOne) == "No reading")
        #expect(cadence(nil, .twoByOne) == "No reading, average 88, maximum 110")
    }

    @Test func cadenceNeverReadsADash() {
        let unpaired = CadenceWidget(cadence: nil, cadenceHistory: [], averageCadence: 0, maxCadence: 0, size: .twoByOne)
        #expect(unpaired.accessibilityValue == "No reading")
    }

    /// A ride averaging 8 m/s (28.8 km/h), at `mps` now.
    private func speed(_ mps: Double?, _ size: WidgetSize) -> String {
        SpeedWidget(
            speed: mps, speedHistory: [], activeSpeedSource: mps == nil ? .none : .gps,
            distance: 12_400, elapsed: 3_753, averageSpeed: 8, maxSpeed: 12,
            unit: .metric, size: size
        ).accessibilityValue
    }

    private let speedRest = ", average 28.8, maximum 43.2"
    private let speedRide = ", distance 12.4 kilometers, time 1 hour, 2 minutes, 33 seconds"

    /// Above the average, it reads the ▲ (#401).
    @Test func speedReadsWhatEachSizeShows() {
        #expect(speed(10, .oneByOne) == "36.0 kilometers per hour, above average")
        #expect(speed(10, .twoByOne) == "36.0 kilometers per hour, above average" + speedRest)
        #expect(speed(10, .twoByTwo) == "36.0 kilometers per hour, above average" + speedRest + speedRide)
    }

    @Test func speedReadsBelowAverage() {
        #expect(speed(6, .oneByOne) == "21.6 kilometers per hour, below average")
        #expect(speed(6, .twoByOne) == "21.6 kilometers per hour, below average" + speedRest)
        #expect(speed(6, .twoByTwo) == "21.6 kilometers per hour, below average" + speedRest + speedRide)
    }

    /// No ▲/▼ to read: within the 0.5 km/h threshold of the average, with no reading, or with no average yet.
    @Test func speedReadsNoTrendWhenEvenOrWithoutAReading() {
        let noAverage = SpeedWidget(
            speed: 10, speedHistory: [], activeSpeedSource: .gps,
            distance: 0, elapsed: 0, averageSpeed: 0, maxSpeed: 0, unit: .metric, size: .oneByOne
        )
        #expect(noAverage.accessibilityValue == "36.0 kilometers per hour")
        #expect(speed(8.1, .oneByOne) == "29.2 kilometers per hour")
        #expect(speed(8.1, .twoByOne) == "29.2 kilometers per hour" + speedRest)
        #expect(speed(8.1, .twoByTwo) == "29.2 kilometers per hour" + speedRest + speedRide)
        #expect(speed(nil, .oneByOne) == "No reading")
        #expect(speed(nil, .twoByOne) == "No reading" + speedRest)
        #expect(speed(nil, .twoByTwo) == "No reading" + speedRest + speedRide)
    }

    @Test func speedNeverReadsADash() {
        let noFix = SpeedWidget(
            speed: nil, speedHistory: [], activeSpeedSource: .none,
            distance: 0, elapsed: 0, averageSpeed: 0, maxSpeed: 0, size: .oneByOne
        )
        #expect(noFix.accessibilityValue == "No reading")
    }

    @Test func paceReadsMinutesAndSeconds() {
        #expect(PaceWidget(speedMPS: 3, unit: .metric).accessibilityValue == "5 minutes, 33 seconds per kilometer")
        #expect(PaceWidget(speedMPS: 3, unit: .imperial).accessibilityValue == "8 minutes, 56 seconds per mile")
    }

    @Test func paceNeverReadsADash() {
        #expect(PaceWidget(speedMPS: 0, unit: .metric).accessibilityValue == "No reading")
    }

    @Test func directionsReadsItsThreeStates() {
        let withTurn = DirectionsWidget(hasRoute: true, nextTurn: turn, distanceMeters: 347, unit: .metric)
        let noTurn = DirectionsWidget(hasRoute: true, nextTurn: nil, distanceMeters: nil, unit: .metric)
        let noRoute = DirectionsWidget(hasRoute: false, nextTurn: nil, distanceMeters: nil, unit: .metric)
        #expect(withTurn.accessibilityValue == "Turn right onto County Road S in 350 meters")
        #expect(noTurn.accessibilityValue == "No turn ahead")
        #expect(noRoute.accessibilityValue == "No route")
    }

    @Test func heartRateReadsItsThreeStates() {
        #expect(HeartRateWidget(bpm: 156, zone: 3, source: .bleStrap).accessibilityValue
            == "156 beats per minute, zone 3")
        #expect(HeartRateWidget(bpm: 0, zone: 0, source: .bleStrap).accessibilityValue == "No reading")
        #expect(HeartRateWidget(bpm: 0, zone: 0, source: .none).accessibilityValue == "No HR source")
    }

    @Test func heartRateReadsTrendAndTwoByOneStats() {
        let rising = HeartRateWidget(bpm: 156, zone: 3, source: .bleStrap, trend: .up,
                                     averageBPM: 148, maxBPM: 171, size: .twoByOne)
        #expect(rising.accessibilityValue == "156 beats per minute, zone 3, rising, average 148, maximum 171")
        let falling = HeartRateWidget(bpm: 156, zone: 3, source: .bleStrap, trend: .down, averageBPM: 148)
        #expect(falling.accessibilityValue == "156 beats per minute, zone 3, falling")
    }

    /// Time recorded before a dropout is still read; only a ride with no source and no time is empty.
    @Test func hrZonesReadsTimeInZone() {
        let live = HRZonesWidget(zone: 3, source: .bleStrap, zoneSeconds: [0, 125, 60, 0, 0])
        #expect(live.accessibilityValue == "Zone 3; zone 2 2 minutes, 5 seconds; zone 3 1 minute")
        let dropped = HRZonesWidget(zone: 0, source: .none, zoneSeconds: [0, 125, 0, 0, 0])
        #expect(dropped.accessibilityValue == "No reading; zone 2 2 minutes, 5 seconds")
    }

    @Test func hrZonesReadsItsThreeStates() {
        #expect(HRZonesWidget(zone: 3, source: .healthKit).accessibilityValue == "Zone 3")
        #expect(HRZonesWidget(zone: 0, source: .bleStrap).accessibilityValue == "No reading")
        #expect(HRZonesWidget(zone: 0, source: .none).accessibilityValue == "No HR source")
    }

    @Test func elevationReadsInWordsWithNoDash() {
        #expect(ElevationTotalWidget(title: "Ascent", symbol: "arrow.up.forward", meters: 412, unit: .imperial).accessibilityValue == "1,352 feet")
        #expect(GradeWidget(percent: 4.4).accessibilityValue == "4 percent")
        #expect(GradeWidget(percent: nil).accessibilityValue == "No reading")
        #expect(ElevationWidget(altitude: nil, gradePercent: nil, history: [], unit: .metric).accessibilityValue
            == "No reading")
        #expect(ElevationWidget(altitude: 284, gradePercent: nil, history: [], unit: .metric).accessibilityValue
            == "284 meters")
    }

    // MARK: - Element shape and activation

    /// Map's run in `MapWidgetAccessibilityTests`, which CI skips.
    @Test(arguments: TappableWidget.withoutMap)
    func widgetIsOneButton(_ widget: TappableWidget) throws {
        try ElementChecks.isOneButton(widget)
    }

    @Test(arguments: TappableWidget.withoutMap)
    func doubleTapOpensTheSheet(_ widget: TappableWidget) throws {
        try ElementChecks.doubleTapOpensTheSheet(widget)
    }

    /// An obscured page (#791) reads as the unlock offer: none of the readings blurred under it.
    @Test func obscuredPageReadsOnlyTheOffer() throws {
        let page = DashboardPage(placements: [
            WidgetPlacement(SpeedDashboardWidget.self, size: .twoByTwo, row: 0, column: 0),
            WidgetPlacement(PaceDashboardWidget.self, size: .oneByOne, row: 2, column: 0),
        ])
        let store = withDependencies {
            $0.defaultFileStorage = .inMemory
            $0.persistenceClient = .mock()
        } operation: {
            Store(initialState: ActiveRideFeature.State(recordingState: .active)) { EmptyReducer<ActiveRideFeature.State, ActiveRideFeature.Action>() }
        }
        let host = try Host(ObscuredDashboardPage(page: page, store: store), height: 600)
        defer { host.tearDown() }

        let readings = try host.readings().map { $0.trimmingCharacters(in: .whitespaces) }
        #expect(readings == [
            "More Dashboard Pages",
            "This page is saved. Unlock Acme Ride to use it again.",
            "Unlock",
        ])
    }

    /// W10's lock (#792) is one button, and in edit mode, where a tap belongs to the controls, none.
    @Test(arguments: [false, true])
    func lockedWidgetIsOneButton(isEditing: Bool) throws {
        let unlocks = LockIsolated(0)
        let host = try Host(LockedWidget(title: "Weather") { unlocks.withValue { $0 += 1 } }
            .environment(\.isEditingDashboard, isEditing))
        defer { host.tearDown() }

        let element = try host.onlyElement()
        #expect(element.accessibilityLabel == "Weather")
        #expect(element.accessibilityValue == "Unlock to use")
        #expect(element.accessibilityTraits.contains(.button) == !isEditing)
        _ = element.accessibilityActivate()
        #expect(unlocks.value == (isEditing ? 0 : 1))
    }

    /// W7's lock (#792), on the dashboard: the lane is one button to the radar's paywall.
    @Test func lockedRadarLaneIsAButton() throws {
        let sent = LockIsolated<[ActiveRideFeature.Action]>([])
        let store = withDependencies {
            $0.defaultFileStorage = .inMemory
            $0.persistenceClient = .mock()
        } operation: {
            var state = ActiveRideFeature.State(recordingState: .active)
            state.$preferences.withLock {
                $0.dashboardLayout = DashboardLayout(pages: [
                    DashboardPage(placements: [WidgetPlacement(PaceDashboardWidget.self, size: .oneByOne, row: 0, column: 0)]),
                ])
            }
            state.hasFullAccess = false
            state.wasRadarEverPaired = true
            return Store(initialState: state) {
                Reduce<ActiveRideFeature.State, ActiveRideFeature.Action> { _, action in
                    sent.withValue { $0.append(action) }
                    return .none
                }
            }
        }
        let host = try Host(RideDashboardView(store: store), height: 600)
        defer { host.tearDown() }

        let lane = try host.element(labeled: "Radar")
        #expect(lane.accessibilityValue == "Unlock to use")
        #expect(lane.accessibilityTraits.contains(.button))
        sent.setValue([])
        #expect(lane.accessibilityActivate())
        #expect(sent.value == [.unlockTapped(.radar)])
    }

    /// #791: a dashboard left on an obscured page 2, then unfolded, shows page 1 live beside it, so
    /// Add is for page 1. One-up, only the obscured page is on screen, and Add is for that.
    @Test(arguments: [
        (200, [.dashboardPageChanged(0), .addWidgetTapped]),
        (600, [.dashboardPageChanged(1), .addWidgetTapped]),
    ] as [(CGFloat, [ActiveRideFeature.Action])])
    func addIsForTheLivePageOnScreen(height: CGFloat, expected: [ActiveRideFeature.Action]) throws {
        let sent = LockIsolated<[ActiveRideFeature.Action]>([])
        let store = withDependencies {
            $0.defaultFileStorage = .inMemory
            $0.persistenceClient = .mock()
        } operation: {
            var state = ActiveRideFeature.State(recordingState: .active)
            state.$preferences.withLock {
                $0.dashboardLayout = DashboardLayout(pages: [
                    DashboardPage(placements: [WidgetPlacement(PaceDashboardWidget.self, size: .oneByOne, row: 0, column: 0)]),
                    DashboardPage(placements: [WidgetPlacement(SpeedDashboardWidget.self, size: .oneByOne, row: 0, column: 0)]),
                ])
            }
            state.hasFullAccess = false
            state.isEditingDashboard = true
            state.dashboardPage = 1
            // Records what the button sends and changes nothing, so S08 never opens over the host.
            return Store(initialState: state) {
                Reduce<ActiveRideFeature.State, ActiveRideFeature.Action> { _, action in
                    sent.withValue { $0.append(action) }
                    return .none
                }
            }
        }
        // 393 pt wide: two-up at 200 pt tall, one-up at 600.
        let host = try Host(RideDashboardView(store: store), height: height)
        defer { host.tearDown() }

        sent.setValue([])
        #expect(try host.element(labeled: "Add Widget").accessibilityActivate())
        #expect(sent.value == expected)
    }

    @Test(arguments: TappableWidget.withoutMap)
    func editModeIsNotAButton(_ widget: TappableWidget) throws {
        try ElementChecks.editModeIsNotAButton(widget)
    }

    /// #144: the open Ride Metrics sheet follows the ride by itself, not only when the card that
    /// opened it redraws. W3's card here never changes, as while stopped. With the metrics read in
    /// the `.sheet` builder this failed about one fresh run in seven: the builder re-ran with the
    /// new value, but the open sheet kept the old one. Checked on the top row:
    /// rows below the medium detent aren't in the accessibility tree.
    @Test func rideMetricsSheetFollowsTheRideWhileOpen() throws {
        let ride = LiveRide()
        let host = try Host(DurationWidget(movingSeconds: 0, metrics: { ride.metrics }))
        defer { host.tearDown() }

        #expect(try host.onlyElement().accessibilityActivate())
        host.settle()
        #expect(host.presentedText().contains("Current No reading"))

        ride.metrics.speedMPS = 10
        host.settle { host.presentedText().contains("36.0 kilometers per hour") }
        #expect(host.presentedText().contains("Current 36.0 kilometers per hour"))
    }

    /// #145: the same for the Heart Rate sheet, opened from W12, whose card here never changes.
    /// With no source, the reason is read once, in the section's footer (#494).
    @Test func heartRateSheetFollowsTheRideWhileOpen() throws {
        let ride = LiveRide()
        let host = try Host(HRZonesWidget(zone: 0, source: .none, metrics: { ride.heartRate }))
        defer { host.tearDown() }

        #expect(try host.onlyElement().accessibilityActivate())
        host.settle()
        #expect(host.presentedText().contains("Heart Rate No reading"))
        #expect(host.presentedText().contains("No HR Source"), "read \(host.presentedText())")

        ride.heartRate = .sample
        host.settle { host.presentedText().contains("156 beats per minute") }
        #expect(host.presentedText().contains("Heart Rate 156 beats per minute"))
        #expect(!host.presentedText().contains("No HR Source"), "read \(host.presentedText())")
    }

    /// #389: the same for the Cadence sheet, whose card here never changes, as while coasting. W5
    /// calls its `detail` closure in its `.widgetDetail` builder, so this pins `.widgetDetail` building
    /// the sheet in the sheet's own body.
    @Test func cadenceSheetFollowsTheRideWhileOpen() throws {
        let ride = LiveRide()
        let host = try Host(CadenceWidget(
            cadence: nil, cadenceHistory: [], averageCadence: 0, maxCadence: 0, detail: { ride.cadence }
        ))
        defer { host.tearDown() }

        #expect(try host.onlyElement().accessibilityActivate())
        host.settle { host.presentedText().contains("Pedaling vs Coasting") }
        #expect(host.presentedText().contains("Pedaling vs Coasting, —"), "read \(host.presentedText())")

        ride.cadence = CadenceDetail(zoneSeconds: [.zone3: 60], coastingSeconds: 60)
        host.settle { host.presentedText().contains("50% / 50%") }
        #expect(host.presentedText().contains("Pedaling vs Coasting, 50% / 50%"), "read \(host.presentedText())")
    }

    /// #389: the same for the map sheet W9 opens, whose card never reads the sheet's orientation.
    /// W9 hands its `detail` closure to `.widgetDetail` as the sheet itself.
    @Test func directionsMapSheetFollowsTheRideWhileOpen() throws {
        let ride = LiveRide()
        let host = try Host(DirectionsWidget(
            hasRoute: false, nextTurn: nil, distanceMeters: nil, unit: .metric,
            detail: {
                LiveMapSheet(trackSegments: [[]], route: [], orientation: ride.mapOrientation, onOrientationToggle: {})
            }
        ))
        defer { host.tearDown() }

        #expect(try host.onlyElement().accessibilityActivate())
        host.settle { host.presentedText().contains("Heading up") }
        #expect(host.presentedText().contains("Heading up"))

        ride.mapOrientation = .northUp
        host.settle { host.presentedText().contains("North up") }
        #expect(host.presentedText().contains("North up"))
    }

    // MARK: - Ride banner

    /// #568: the banner is one element, its icon silent, reading its words with units spelled out;
    /// one without a spoken version reads its text as shown.
    @Test func rideBannerReadsItsWords() throws {
        let rain = RideBanner(
            text: "Rain 70% · 18.4 km ahead", icon: "cloud.rain.fill",
            spokenText: "Rain, 70% chance, 18.4 kilometers ahead"
        )
        let offRoute = RideBanner(text: NavigationFeature.offRouteBannerText, icon: "exclamationmark.triangle")
        for (banner, spoken) in [(rain, "Rain, 70% chance, 18.4 kilometers ahead"), (offRoute, NavigationFeature.offRouteBannerText)] {
            let host = try Host(banner, height: 60)
            defer { host.tearDown() }
            let element = try host.onlyElement()
            #expect(element.accessibilityLabel == spoken)
        }
    }

    // MARK: - S05.3 mini-player

    /// #404: the strip is one button, and its ring reads as route progress rather than a bare
    /// percent. With no route the bicycle glyph is silent and the stats lead.
    @Test(arguments: [
        (0.42, "Route 42 percent complete, 39:00"),
        (1, "Route 100 percent complete, 39:00"),
        (nil, "39:00"),
    ] as [(Double?, String)])
    func accessoryReadsRouteProgress(_ progress: Double?, _ opening: String) throws {
        let host = try Host(ActiveRideAccessoryView(
            progress: progress, distanceMeters: 12_300, speedMPS: 7.89, elapsedSeconds: 2340,
            unit: .metric, onOpen: {}
        ))
        defer { host.tearDown() }

        let element = try host.onlyElement()
        let label = element.accessibilityLabel ?? ""
        #expect(label.hasPrefix(opening + ","), "read \(label)")
        #expect(element.isButton == true)
    }
}

/// #536: S15's metric sections read as the dashboard sheets they come from. Checked on Heart Rate,
/// whose readings carry units and whose zone rows read a range and a time: every line the Heart
/// Rate sheet reads, apart from its current reading and its no-source footer, S15 reads too.
@MainActor
@Suite(.serialized)
struct RideDetailAccessibilityTests {
    @Test func heartRateSectionsReadAsTheSheet() throws {
        let points = RideDetailFeatureTests.track(count: 600, heartRate: { 110 + $0 / 10 }, cadence: nil)
        let stats = RideStats(averageSpeedMPS: 6, maxSpeedMPS: 9, averageHeartRateBPM: 140, maxHeartRateBPM: 169,
                              movingSeconds: 600)
        let storage = FileStorage.inMemory
        let state = withDependencies { $0.defaultFileStorage = storage } operation: {
            var state = RideDetailFeature.State(summary: RideListSummary(
                id: UUID(), title: "River Loop", startedAt: .now, distanceMeters: 3_600, durationSeconds: 600
            ))
            state.track = RideDetailTrack(points: points, altitudeSource: .barometric)
            state.stats = stats
            return state
        }
        let metrics = try #require(state.heartRateMetrics)

        // Torn down at the end of this scope, thrown or not, before S15's host acquires the switch.
        let sheetLines: [String]
        do {
            let sheet = try Host(HeartRateList(metrics: metrics), height: 900)
            defer { sheet.tearDown() }
            sheetLines = try sheet.readings()
        }
        let store = Store(initialState: state) { RideDetailFeature() } withDependencies: {
            $0.defaultFileStorage = storage
        }
        let screen = try Host(RideDetailList(store: store, screenHeight: 874, toolbarBottom: 62) {
            Color.cyBgTertiary
        }, height: 2_400)  // Tall enough that the lazy list builds the zone rows under the Summary.
        defer { screen.tearDown() }
        let screenLines = Set(try screen.readings())

        // The current reading and its zone, the footer naming the missing source, and the zones
        // header, which S15 names after its section (checked below).
        let dropped: Set = ["Heart Rate No reading", "Zone No reading", "No HR Source ", "Time in Zones "]
        #expect(sheetLines.contains("Time in Zones "))
        #expect(screenLines.contains("Heart Rate Zones "))
        let shared = sheetLines.filter { !dropped.contains($0) }
        #expect(shared.contains("Average 140 beats per minute"), "sheet read \(sheetLines)")
        #expect(shared.contains { $0.hasPrefix("Z1 ") }, "sheet read \(sheetLines)")
        for line in shared {
            #expect(screenLines.contains(line), "S15 doesn't read \"\(line)\"")
        }
        #expect(!screenLines.contains("Heart Rate No reading"))

        // The Summary's values read with their units in words (#538).
        #expect(screenLines.contains("Avg Heart Rate 140 beats per minute"), "S15 read \(screenLines)")
        #expect(screenLines.contains { $0.hasPrefix("Avg Speed ") && $0.contains(" per hour") }, "S15 read \(screenLines)")
    }
}

/// The element checks for W8 Map. `MapWidget` follows the rider's location, and when the test host has
/// no location decision on the simulator, MapKit loops forever between setting user tracking and
/// checking authorization, so the first `Host` never returns. That was the CI hang that hit the
/// 30-minute job timeout (#361), and the local one after the bundle ID changed (2026-11-04). Each test
/// therefore requires a decision first and fails at once, saying how to make one. CI grants it before
/// the run (`.github/workflows/tests.yml`).
@MainActor
@Suite(.serialized)
struct MapWidgetAccessibilityTests {
    @Test func mapIsOneButton() throws {
        try Self.requireLocationDecision()
        try ElementChecks.isOneButton(.map)
    }

    @Test func mapDoubleTapOpensTheSheet() throws {
        try Self.requireLocationDecision()
        try ElementChecks.doubleTapOpensTheSheet(.map)
    }

    @Test func mapInEditModeIsNotAButton() throws {
        try Self.requireLocationDecision()
        try ElementChecks.editModeIsNotAButton(.map)
    }

    private static func requireLocationDecision() throws {
        let bundleID = Bundle.main.bundleIdentifier ?? "<app bundle ID>"
        try #require(
            CLLocationManager().authorizationStatus != .notDetermined,
            """
            \(bundleID) has no location decision on this simulator, and MapWidget hangs without one. \
            With the app installed, run: xcrun simctl privacy <simulator UDID> grant location \(bundleID). \
            Parallel runs clone the base simulator, so grant it there.
            """
        )
    }
}

/// One widget's VoiceOver element, checked in a `Host`.
@MainActor
private enum ElementChecks {
    /// One element per widget, a button, labelled with its title and carrying its spoken value.
    static func isOneButton(_ widget: TappableWidget) throws {
        let host = try Host(widget.view)
        defer { host.tearDown() }

        let element = try host.onlyElement()
        #expect(element.accessibilityLabel == widget.title)
        #expect((element.accessibilityValue ?? "") == widget.value)
        #expect(element.isButton == true)
    }

    static func doubleTapOpensTheSheet(_ widget: TappableWidget) throws {
        let host = try Host(widget.view)
        defer { host.tearDown() }

        let element = try host.onlyElement()
        #expect(element.accessibilityActivate())
        host.settle()
        #expect(host.controller.presentedViewController != nil)
    }

    /// S07: a tap does nothing while editing, so the widget isn't a button and a double-tap opens nothing.
    static func editModeIsNotAButton(_ widget: TappableWidget) throws {
        let host = try Host(widget.view.environment(\.isEditingDashboard, true))
        defer { host.tearDown() }

        let element = try host.onlyElement()
        #expect(element.isButton == false)
        _ = element.accessibilityActivate()
        host.settle()
        #expect(host.controller.presentedViewController == nil)
    }
}

/// Ride state as the store holds it: observable, read through a widget's `metrics` or `detail` closure.
@Observable
private final class LiveRide {
    var metrics = RideMetrics()
    var heartRate = HeartRateMetrics()
    var cadence = CadenceDetail()
    var mapOrientation = MapOrientation.headingUp
}

/// The widgets that adopt `.widgetDetail`.
enum TappableWidget: CaseIterable, CustomTestStringConvertible {
    case map, cadence, speed, speedGauge, averageSpeed, duration, distance, pace, directions, heartRate, hrZones
    case ascent, descent, grade, elevation, routeElevation, routeElevationWithoutRoute
    case distanceRemaining, eta, sunset, climb, activeCalories, weather, weatherRain

    var testDescription: String { title }

    /// Every widget but the live map, which CI can't render (see `MapWidgetAccessibilityTests`).
    static let withoutMap = allCases.filter { $0 != .map }

    var title: String {
        switch self {
        case .map: "Map"
        case .cadence: "Cadence"
        case .speed: "Speed"
        case .speedGauge: "Speed Gauge"
        case .averageSpeed: "Average Speed"
        case .duration: "Duration"
        case .distance: "Distance"
        case .pace: "Pace"
        case .directions: "Directions"
        case .heartRate: "Heart Rate"
        case .hrZones: "HR Zones"
        case .ascent: "Ascent"
        case .descent: "Descent"
        case .grade: "Grade"
        case .elevation: "Elevation"
        case .routeElevation, .routeElevationWithoutRoute: "Route Elevation"
        case .distanceRemaining: "Distance Remaining"
        // Read as a word, not the card's "ETA" (#461).
        case .eta: "Arrival"
        case .sunset: "Sunset"
        case .climb: "Climb"
        case .activeCalories: "Active Calories"
        case .weather, .weatherRain: "Weather"
        }
    }

    /// What `view` reads after its title.
    var value: String {
        switch self {
        case .map: ""
        case .cadence: "92 rpm, zone 3, average 88, maximum 110"
        case .speed, .speedGauge: "36.0 kilometers per hour, above average, average 28.8, maximum 43.2, distance 12.4 kilometers, time 1 hour, 2 minutes, 33 seconds"
        case .averageSpeed: "28.8 kilometers per hour"
        case .duration: "1 hour, 2 minutes, 33 seconds"
        case .distance: "12.4 kilometers"
        case .pace: "5 minutes, 33 seconds per kilometer"
        case .directions: "No route"
        case .heartRate: "156 beats per minute, zone 3"
        case .hrZones: "Zone 3"
        case .ascent: "412 meters"
        case .descent: "368 meters"
        case .grade: "-3 percent"
        case .elevation: "284 meters, grade 4 percent"
        case .routeElevation, .routeElevationWithoutRoute: "284 meters, grade 4 percent"
        case .distanceRemaining: "12.4 kilometers"
        case .eta: "3:42\u{202F}PM"
        case .sunset: "in 1 hour, 12 minutes"
        case .climb: "category 3, 1.2 kilometers to the top, 84 meters to climb, average 7 percent"
        case .activeCalories: "412 kilocalories"
        case .weather: "14 kilometers per hour, tailwind, 18 degrees Celsius"
        case .weatherRain: "Rain, 70% chance, from 15:00"
        }
    }

    /// Rain forecast for the fixture forecast's second hour, 15:00 UTC.
    private static var rainAtThree: RainOutlook? {
        var forecast = AttributedForecast.fixture
        forecast.hourly[1].precipitationChance = 0.7
        forecast.hourly[1].condition = .rain
        return RainOutlook(forecast, now: WeatherReading.fixtureNow)
    }

    @MainActor
    var view: AnyView {
        switch self {
        case .map:
            AnyView(MapWidget(trackSegments: [[]]))
        case .cadence:
            AnyView(CadenceWidget(cadence: 92, cadenceHistory: [], averageCadence: 88, maxCadence: 110))
        case .speed:
            AnyView(SpeedWidget(
                speed: 10, speedHistory: [], activeSpeedSource: .gps,
                distance: 12_400, elapsed: 3_753, averageSpeed: 8, maxSpeed: 12
            ))
        case .speedGauge:
            AnyView(SpeedGaugeWidget(
                speed: 10, speedHistory: [], averageHistory: [],
                distance: 12_400, elapsed: 3_753, averageSpeed: 8, maxSpeed: 12
            ))
        case .averageSpeed:
            AnyView(AverageSpeedWidget(averageSpeed: 8, speedHistory: [], averageHistory: []))
        case .duration:
            AnyView(DurationWidget(movingSeconds: 3_753))
        case .distance:
            AnyView(DistanceWidget(distance: 12_400, unit: .metric))
        case .pace:
            AnyView(PaceWidget(speedMPS: 3, unit: .metric))
        case .directions:
            AnyView(DirectionsWidget(hasRoute: false, nextTurn: nil, distanceMeters: nil, unit: .metric))
        case .heartRate:
            AnyView(HeartRateWidget(bpm: 156, zone: 3, source: .bleStrap))
        case .hrZones:
            AnyView(HRZonesWidget(zone: 3, source: .bleStrap))
        case .ascent:
            AnyView(ElevationTotalWidget(title: "Ascent", symbol: "arrow.up.forward", meters: 412, unit: .metric))
        case .descent:
            AnyView(ElevationTotalWidget(title: "Descent", symbol: "arrow.down.forward", meters: 368, unit: .metric))
        case .grade:
            AnyView(GradeWidget(percent: -3.2))
        case .elevation:
            AnyView(ElevationWidget(altitude: 284, gradePercent: 4.4, history: [], unit: .metric))
        case .routeElevation:
            AnyView(RouteElevationWidget(
                altitude: 284, gradePercent: 4.4, routeProfile: [250, 300, 260], routeProgress: 0.5,
                history: [], unit: .metric
            ))
        case .routeElevationWithoutRoute:
            // W17's face, still named for W18.
            AnyView(RouteElevationWidget(
                altitude: 284, gradePercent: 4.4, routeProfile: nil, routeProgress: nil, history: [], unit: .metric
            ))
        case .distanceRemaining:
            AnyView(DistanceRemainingWidget(remainingMeters: 12_400, unit: .metric))
        case .eta:
            // 15:42 UTC, on a US 12-hour clock.
            AnyView(ETAWidget(arrival: Date(timeIntervalSince1970: 15 * 3_600 + 42 * 60))
                .environment(\.locale, Locale(identifier: "en_US"))
                .environment(\.timeZone, TimeZone(identifier: "UTC")!))
        case .sunset:
            AnyView(SunsetWidget(countdown: .minutesLeft(72)))
        case .climb:
            AnyView(ClimbWidget(reading: .climbing(
                RouteClimb.sample, metersToTop: 1_200, metersToClimb: 84, fraction: 0.43
            ), unit: .metric))
        case .activeCalories:
            AnyView(CaloriesWidget(kilocalories: 412.3, rider: .rider(RideEnergy.Rider(kilograms: 75))))
        case .weather:
            // A westerly on a rider heading east. en_GB reads the temperature in Celsius.
            AnyView(WeatherWidget(reading: .fixture, course: 90, unit: .metric)
                .environment(\.locale, Locale(identifier: "en_GB")))
        case .weatherRain:
            // The 1×1 in rain reads the rain alone; 15:00 UTC on a 24-hour clock.
            AnyView(WeatherWidget(reading: .fixture, course: 90, unit: .metric, rain: Self.rainAtThree)
                .environment(\.locale, Locale(identifier: "en_GB"))
                .environment(\.timeZone, TimeZone(identifier: "UTC")!))
        }
    }
}

/// A widget in a visible window, so its accessibility tree is built and its sheet can present.
///
/// SwiftUI builds no accessibility tree until an assistive technology asks for one, so in a plain
/// unit test every widget has zero elements. `AccessibilityAutomation` turns on the switch that
/// VoiceOver and XCUITest flip, for the life of the host only.
///
/// The window is shown but never made key: `settle()` spins the main run loop, where other suites'
/// tests run, and key-window snapshot tests (`drawHierarchyInKeyWindow`) must not find this one.
@MainActor
private final class Host {
    let window: UIWindow
    let controller: UIHostingController<AnyView>

    /// `height` is the view's; a widget's 200 pt by default. A screen asks for room for every row
    /// it reads, since a List builds no element for a row it hasn't laid out.
    init<V: View>(_ view: V, height: CGFloat = 200) throws {
        try #require(AccessibilityAutomation.isAvailable, AccessibilityAutomation.missingSymbol)
        AccessibilityAutomation.acquire()
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 393, height: height * 2)
        controller = UIHostingController(rootView: AnyView(view.frame(width: 393, height: height)))
        window.rootViewController = controller
        window.isHidden = false
        settle()
    }

    /// The widget's one accessibility element. No elements at all is the signature of the automation
    /// switch no longer working, so that failure names it rather than reading as a widget bug.
    func onlyElement() throws -> NSObject {
        let elements = Self.elements(in: controller.view)
        try #require(!elements.isEmpty, AccessibilityAutomation.emptyTree)
        try #require(elements.count == 1, "\(elements.count) accessibility elements; a tappable widget must be one")
        return elements[0]
    }

    /// The first element labelled `label`, on a screen with others.
    func element(labeled label: String) throws -> NSObject {
        let elements = Self.elements(in: controller.view)
        try #require(!elements.isEmpty, AccessibilityAutomation.emptyTree)
        return try #require(elements.first { $0.accessibilityLabel == label })
    }

    /// Every element's label and value, one line each, as VoiceOver reads them.
    func readings() throws -> [String] {
        let elements = Self.elements(in: controller.view)
        try #require(!elements.isEmpty, AccessibilityAutomation.emptyTree)
        return elements.map { "\($0.accessibilityLabel ?? "") \($0.accessibilityValue ?? "")" }
    }

    /// Every label and value in the presented sheet, joined.
    func presentedText() -> String {
        guard let sheet = controller.presentedViewController else { return "" }
        return Self.elements(in: sheet.view)
            .map { "\($0.accessibilityLabel ?? "") \($0.accessibilityValue ?? "")" }
            .joined(separator: "\n")
    }

    /// Lets layout, the accessibility tree and any presentation catch up.
    func settle() {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.5))
    }

    /// Settles until `condition` holds, or `limit` passes. Under a loaded run an update can reach
    /// the accessibility tree after `settle()`'s fixed half second.
    func settle(limit: TimeInterval = 5, until condition: () -> Bool) {
        let deadline = Date(timeIntervalSinceNow: limit)
        while !condition(), Date() < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
        }
    }

    func tearDown() {
        controller.presentedViewController?.dismiss(animated: false)
        window.isHidden = true
        AccessibilityAutomation.release()
    }

    private static func elements(in node: NSObject) -> [NSObject] {
        // VoiceOver skips a hidden view's elements, and so does this: a List keeps a footer it has
        // dropped, hidden, for reuse, with its old text still in it (#494).
        if let view = node as? UIView, view.isHidden || view.accessibilityElementsHidden { return [] }
        if node.isAccessibilityElement { return [node] }
        let children: [NSObject]
        if let listed = node.accessibilityElements as? [NSObject] {
            children = listed
        } else {
            let count = node.accessibilityElementCount()
            children = count == NSNotFound || count == 0
                ? ((node as? UIView)?.subviews ?? [])
                : (0..<count).compactMap { node.accessibilityElement(at: $0) as? NSObject }
        }
        return children.flatMap { elements(in: $0) }
    }
}

/// libAccessibility's automation switch, `_AXSSetAutomationEnabled(Int32)`. **Private Apple API,
/// test target only, never linked into the app.** It is the switch VoiceOver and XCUITest turn on;
/// with it on, SwiftUI builds its accessibility tree in-process, and `accessibilityActivate()` runs a
/// view's default action exactly as a VoiceOver double-tap does. Added in #361 (iOS 27, Xcode 27) and
/// kept deliberately over an XCUITest, which can't perform a VoiceOver activation.
///
/// When an iOS release breaks it, the element tests fail in one of two ways, each naming this type:
/// - The symbol is gone: `Host.init` fails with `missingSymbol`.
/// - The symbol is there but no longer builds SwiftUI's tree: every widget has zero elements, and
///   `Host.onlyElement()` fails with `emptyTree`.
///
/// Then: look for a renamed symbol (`nm -gU` on the simulator runtime's `libAccessibility.dylib`),
/// or move the element checks to `CyclometerUITests` (`app.buttons["Cadence"]` and its `value`). That
/// keeps label/value/trait coverage but loses activation, which then needs a VoiceOver check on a device.
/// The spoken-text tests above don't use the switch and keep running either way.
@MainActor
private enum AccessibilityAutomation {
    private typealias SetEnabled = @convention(c) (Int32) -> Void

    private static let symbolName = "_AXSSetAutomationEnabled"

    private static let setEnabled: SetEnabled? = {
        guard let library = dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW),
              let symbol = dlsym(library, symbolName) else { return nil }
        return unsafeBitCast(symbol, to: SetEnabled.self)
    }()

    static var isAvailable: Bool { setEnabled != nil }

    /// Hosts alive now. Counted rather than a flag, so one host's teardown can't switch automation
    /// off under another.
    private static var holders = 0

    static func acquire() {
        holders += 1
        if holders == 1 { setEnabled?(1) }
    }

    static func release() {
        holders -= 1
        if holders == 0 { setEnabled?(0) }
    }

    static let missingSymbol: Comment = """
        Private API \(symbolName) not found in libAccessibility.dylib. This iOS dropped or renamed it; \
        see AccessibilityAutomation in WidgetAccessibilityTests.swift.
        """

    static let emptyTree: Comment = """
        No accessibility elements at all. Either the widget exposes none, or the private \
        \(symbolName) switch no longer makes SwiftUI build its tree on this iOS; see \
        AccessibilityAutomation in WidgetAccessibilityTests.swift.
        """
}

private extension NSObject {
    /// Through a plain `Bool`: `#expect(!element.accessibilityTraits.contains(.button))` failed while
    /// its own expansion showed `contains → false`, so the macro's reading of the traits can't be trusted.
    @MainActor var isButton: Bool { accessibilityTraits.contains(.button) }
}
