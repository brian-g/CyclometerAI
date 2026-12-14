import Testing
import ComposableArchitecture
import CoreLocation
@testable import Cyclometer

/// Fixed clock for SpeedFeature's timestamped samples in TestStores.
private let testDate = Date(timeIntervalSince1970: 1_000_000)

/// The `VehicleTrackingRecord` `VehiclePassDetector` produces for a single radar
/// sighting at `testDate` — the fixture every suite in this file uses, since none
/// of them send a `.locationUpdated` before their radar assertions (no GPS fix,
/// zero rider speed).
/// `range` mirrors the `rangeMetres` of whatever target the test sent — the detector
/// seeds `minimumRangeMetres` from it (#207). Most fixtures here use 40 m; the few at
/// 60 m pass it explicitly. None of these suites assert a *pass*, only the tracking
/// bookkeeping, so the value only has to match what was sent.
private func singleSighting(mps: Double, alertLevel: AlertLevel, range: Double = 40) -> VehicleTrackingRecord {
    VehicleTrackingRecord(
        firstSeenAt: testDate, lastSeenAt: testDate,
        sampleCount: 1, maxPositiveClosingMPS: max(mps, 0),
        minimumRangeMetres: range,
        lastKnownCoordinate: nil, lastRiderSpeedMPS: 0, alertLevelAtPeakClosing: alertLevel
    )
}

@MainActor
@Suite("ActiveRideFeature — radar wiring")
struct ActiveRideFeatureRadarTests {

    private func makeStore(
        clock: TestClock<Duration>,
        advisoryCount: LockIsolated<Int>
    ) -> TestStoreOf<ActiveRideFeature> {
        var haptics = HapticsClient.testValue
        haptics.playAdvisory = { advisoryCount.withValue { $0 += 1 } }
        return TestStore(initialState: ActiveRideFeature.State()) {
            ActiveRideFeature()
        } withDependencies: {
            $0.continuousClock = clock
            $0.date = .constant(testDate)
            $0.hapticsClient = haptics
            $0.variaRadarClient = .testValue
            $0.bleHRClient = .testValue
            $0.locationClient = .testValue
        }
    }

    @Test("Radar targets update state")
    func targetsUpdateState() async {
        let store = makeStore(clock: TestClock(), advisoryCount: LockIsolated(0))
        // Receding (negative velocity) so this purely state-focused test doesn't
        // also trip AlertLevel escalation — that's covered by its own suite.
        let targets = [
            RadarTarget(
                id: VariaRadarClient.vehicleSlotIDs[0],
                relativeVelocityMPS: -8,
                rangeMetres: 40,
                threatLevel: .danger
            )
        ]
        await store.send(.radarTargetsUpdated(targets)) {
            $0.radarTargets = targets
            $0.vehiclePassTracking = [VariaRadarClient.vehicleSlotIDs[0]: singleSighting(mps: -8, alertLevel: .clear)]
        }
    }

    @Test("Active connection sets paired badge")
    func activeSetsPaired() async {
        let store = makeStore(clock: TestClock(), advisoryCount: LockIsolated(0))
        await store.send(.radarConnectionChanged(.active)) {
            $0.isRadarPaired = true
            $0.radarConnectionState = .active
            $0.wasRadarEverPaired = true
            $0.vehiclePassCount = 0
        }
    }

    @Test("Disconnect during ride: badge flips and L1 advisory haptic fires once after 10s")
    func disconnectBadgeAndHaptic() async {
        let clock = TestClock()
        let advisoryCount = LockIsolated(0)
        let store = makeStore(clock: clock, advisoryCount: advisoryCount)

        await store.send(.radarConnectionChanged(.active)) {
            $0.isRadarPaired = true
            $0.radarConnectionState = .active
            $0.wasRadarEverPaired = true
            $0.vehiclePassCount = 0
        }
        // Receding (negative velocity) so this test stays focused on the disconnect
        // haptic path rather than also exercising AlertLevel escalation.
        await store.send(.radarTargetsUpdated([
            RadarTarget(
                id: VariaRadarClient.vehicleSlotIDs[0],
                relativeVelocityMPS: -5,
                rangeMetres: 60,
                threatLevel: .warning
            )
        ])) {
            $0.radarTargets = [
                RadarTarget(
                    id: VariaRadarClient.vehicleSlotIDs[0],
                    relativeVelocityMPS: -5,
                    rangeMetres: 60,
                    threatLevel: .warning
                )
            ]
            $0.vehiclePassTracking = [VariaRadarClient.vehicleSlotIDs[0]: singleSighting(mps: -5, alertLevel: .clear, range: 60)]
        }

        // Badge stays paired during the 10s grace window.
        await store.send(.radarConnectionChanged(.reconnecting)) {
            $0.radarConnectionState = .reconnecting
        }
        await clock.advance(by: .seconds(10))
        await store.receive(\.radarReconnectTimedOut) {
            $0.isRadarPaired = false
            $0.radarTargets = []
            $0.radarConnectionState = .disconnected
            $0.vehiclePassTracking = [:]
        }
        await store.receive(\.alertOrchestrator.alertLevelChanged) {
            $0.alertOrchestrator.activeAlertLevel = .advisory
            $0.alertOrchestrator.lastAlertDispatchAt = [.advisory: testDate]
        }
        #expect(advisoryCount.value == 1)

        // A second .reconnecting while unpaired does not re-arm the timer.
        await store.send(.radarConnectionChanged(.reconnecting)) {
            $0.radarConnectionState = .reconnecting
        }
        await clock.advance(by: .seconds(60))
        #expect(advisoryCount.value == 1)
    }

    @Test("Reconnection within 10s cancels the timer — no badge flip, no haptic")
    func recoveryWithinGraceWindow() async {
        let clock = TestClock()
        let advisoryCount = LockIsolated(0)
        let store = makeStore(clock: clock, advisoryCount: advisoryCount)

        await store.send(.radarConnectionChanged(.active)) {
            $0.isRadarPaired = true
            $0.radarConnectionState = .active
            $0.wasRadarEverPaired = true
            $0.vehiclePassCount = 0
        }
        await store.send(.radarConnectionChanged(.reconnecting)) {
            $0.radarConnectionState = .reconnecting
        }
        await clock.advance(by: .seconds(9))
        await store.send(.radarConnectionChanged(.active)) {
            $0.radarConnectionState = .active
        }
        await clock.advance(by: .seconds(60))
        #expect(advisoryCount.value == 0)
    }

    @Test("Terminal disconnect clears badge and targets immediately")
    func terminalDisconnect() async {
        let store = makeStore(clock: TestClock(), advisoryCount: LockIsolated(0))
        await store.send(.radarConnectionChanged(.active)) {
            $0.isRadarPaired = true
            $0.radarConnectionState = .active
            $0.wasRadarEverPaired = true
            $0.vehiclePassCount = 0
        }
        await store.send(.radarConnectionChanged(.disconnected)) {
            $0.isRadarPaired = false
            $0.radarTargets = []
            $0.radarConnectionState = .disconnected
        }
        await store.receive(\.alertOrchestrator.hardDisconnected)
    }

    @Test("Sidebar hidden until radar has ever paired this ride")
    func sidebarHiddenUntilEverPaired() async {
        let store = makeStore(clock: TestClock(), advisoryCount: LockIsolated(0))
        #expect(store.state.isRadarSidebarVisible == false)
        #expect(store.state.isRadarOffline == false)
    }

    @Test("Sidebar shows offline during the reconnect grace window, not stale targets")
    func sidebarOfflineDuringGraceWindow() async {
        let clock = TestClock()
        let store = makeStore(clock: clock, advisoryCount: LockIsolated(0))

        await store.send(.radarConnectionChanged(.active)) {
            $0.isRadarPaired = true
            $0.radarConnectionState = .active
            $0.wasRadarEverPaired = true
            $0.vehiclePassCount = 0
        }
        let targets = [
            RadarTarget(
                id: VariaRadarClient.vehicleSlotIDs[0],
                relativeVelocityMPS: -5,
                rangeMetres: 60,
                threatLevel: .warning
            )
        ]
        await store.send(.radarTargetsUpdated(targets)) {
            $0.radarTargets = targets
            $0.vehiclePassTracking = [VariaRadarClient.vehicleSlotIDs[0]: singleSighting(mps: -5, alertLevel: .clear, range: 60)]
        }

        await store.send(.radarConnectionChanged(.reconnecting)) {
            $0.radarConnectionState = .reconnecting
        }
        // Still "paired" for haptic-timer purposes, and radarTargets is untouched —
        // but the sidebar must already report offline rather than show these stale
        // colored targets (#137).
        #expect(store.state.isRadarPaired == true)
        #expect(store.state.radarTargets == targets)
        #expect(store.state.isRadarSidebarVisible == true)
        #expect(store.state.isRadarOffline == true)

        await clock.advance(by: .seconds(10))
        await store.receive(\.radarReconnectTimedOut) {
            $0.isRadarPaired = false
            $0.radarTargets = []
            $0.radarConnectionState = .disconnected
            $0.vehiclePassTracking = [:]
        }
        await store.receive(\.alertOrchestrator.alertLevelChanged) {
            $0.alertOrchestrator.activeAlertLevel = .advisory
            $0.alertOrchestrator.lastAlertDispatchAt = [.advisory: testDate]
        }
        // Sidebar stays visible (grayed), not hidden, past the grace window too.
        #expect(store.state.isRadarSidebarVisible == true)
        #expect(store.state.isRadarOffline == true)

        await store.send(.radarConnectionChanged(.active)) {
            $0.isRadarPaired = true
            $0.radarConnectionState = .active
        }
        #expect(store.state.isRadarOffline == false)
    }

    @Test("Hard disconnect keeps the sidebar visible (grayed), not hidden")
    func hardDisconnectKeepsSidebarVisible() async {
        let store = makeStore(clock: TestClock(), advisoryCount: LockIsolated(0))
        await store.send(.radarConnectionChanged(.active)) {
            $0.isRadarPaired = true
            $0.radarConnectionState = .active
            $0.wasRadarEverPaired = true
            $0.vehiclePassCount = 0
        }
        await store.send(.radarConnectionChanged(.disconnected)) {
            $0.isRadarPaired = false
            $0.radarTargets = []
            $0.radarConnectionState = .disconnected
        }
        await store.receive(\.alertOrchestrator.hardDisconnected)
        #expect(store.state.isRadarSidebarVisible == true)
        #expect(store.state.isRadarOffline == true)
    }
}

// MARK: - Alert escalation wiring

/// #155: thin wiring coverage confirming `ActiveRideFeature` correctly routes into
/// `AlertOrchestratorFeature` — the full L0-L3 dispatch mechanism (guards, haptic/audio
/// effects, the danger-repeat loop) has its own isolated coverage in
/// `AlertOrchestratorFeatureTests`, extracted from this suite in #155.
/// `RadarTarget.threatLevel` is pinned to `.allClear` throughout — that field only
/// drives `isCalibrationSuspended` (a separate concern, its own suite above), and
/// these tests care about `relativeVelocityMPS` only.
@MainActor
@Suite("ActiveRideFeature — alert escalation wiring")
struct ActiveRideFeatureAlertEscalationTests {

    private static func vehicle(mps: Double, slot: Int = 0) -> RadarTarget {
        RadarTarget(
            id: VariaRadarClient.vehicleSlotIDs[slot],
            relativeVelocityMPS: mps,
            rangeMetres: 40,
            threatLevel: .allClear
        )
    }

    private func makeStore(clock: TestClock<Duration>) -> TestStoreOf<ActiveRideFeature> {
        TestStore(initialState: ActiveRideFeature.State(recordingState: .active)) {
            ActiveRideFeature()
        } withDependencies: {
            $0.continuousClock = clock
            $0.date = .constant(testDate)
            $0.hapticsClient = .testValue
            $0.audioClient = .testValue
            $0.variaRadarClient = .testValue
            $0.bleHRClient = .testValue
            $0.locationClient = .testValue
        }
    }

    @Test("Radar targets that change the derived level forward .alertLevelChanged to the orchestrator")
    func radarTargetsUpdatedForwardsLevelChange() async {
        let store = makeStore(clock: TestClock())
        let targets = [Self.vehicle(mps: 2)]

        await store.send(.radarTargetsUpdated(targets)) {
            $0.radarTargets = targets
            $0.vehiclePassTracking = [VariaRadarClient.vehicleSlotIDs[0]: singleSighting(mps: 2, alertLevel: .advisory)]
        }
        await store.receive(\.alertOrchestrator.alertLevelChanged) {
            $0.alertOrchestrator.activeAlertLevel = .advisory
            $0.alertOrchestrator.lastAlertDispatchAt = [.advisory: testDate]
        }
    }

    @Test("Radar targets that don't change the derived level never reach the orchestrator")
    func radarTargetsUpdatedSkipsOrchestratorWhenLevelUnchanged() async {
        let store = makeStore(clock: TestClock())
        // Receding (negative velocity): derived level stays .clear, matching the
        // orchestrator's initial state, so the `!=` guard skips the send entirely.
        let targets = [Self.vehicle(mps: -8)]

        await store.send(.radarTargetsUpdated(targets)) {
            $0.radarTargets = targets
            $0.vehiclePassTracking = [VariaRadarClient.vehicleSlotIDs[0]: singleSighting(mps: -8, alertLevel: .clear)]
        }
    }

    @Test("Hard disconnect forwards .hardDisconnected to the orchestrator")
    func disconnectForwardsHardDisconnected() async {
        let store = makeStore(clock: TestClock())

        await store.send(.radarTargetsUpdated([Self.vehicle(mps: 20 / 3.6)])) {
            $0.radarTargets = [Self.vehicle(mps: 20 / 3.6)]
            $0.vehiclePassTracking = [VariaRadarClient.vehicleSlotIDs[0]: singleSighting(mps: 20 / 3.6, alertLevel: .caution)]
        }
        await store.receive(\.alertOrchestrator.alertLevelChanged) {
            $0.alertOrchestrator.activeAlertLevel = .caution
            $0.alertOrchestrator.lastAlertDispatchAt = [.caution: testDate]
        }

        await store.send(.radarConnectionChanged(.disconnected)) {
            $0.isRadarPaired = false
            $0.radarTargets = []
            $0.radarConnectionState = .disconnected
            $0.vehiclePassTracking = [:]
        }
        await store.receive(\.alertOrchestrator.hardDisconnected) {
            $0.alertOrchestrator.activeAlertLevel = .clear
            $0.alertOrchestrator.lastAlertDispatchAt = [:]
        }
    }

    @Test("Reconnect timeout forwards .alertLevelChanged(.advisory) to the orchestrator unconditionally")
    func reconnectTimeoutForwardsAdvisoryUnconditionally() async {
        let clock = TestClock()
        let store = makeStore(clock: clock)

        await store.send(.radarConnectionChanged(.active)) {
            $0.isRadarPaired = true
            $0.radarConnectionState = .active
            $0.wasRadarEverPaired = true
            $0.vehiclePassCount = 0
        }
        await store.send(.radarConnectionChanged(.reconnecting)) {
            $0.radarConnectionState = .reconnecting
        }
        await clock.advance(by: .seconds(10))
        await store.receive(\.radarReconnectTimedOut) {
            $0.isRadarPaired = false
            $0.radarTargets = []
            $0.radarConnectionState = .disconnected
        }
        await store.receive(\.alertOrchestrator.alertLevelChanged) {
            $0.alertOrchestrator.activeAlertLevel = .advisory
            $0.alertOrchestrator.lastAlertDispatchAt = [.advisory: testDate]
        }
    }
}

// MARK: - Location wiring

@MainActor
@Suite("ActiveRideFeature — location wiring")
struct ActiveRideFeatureLocationTests {

    private static let sampleUpdate = LocationUpdate(
        coordinate: Coordinate(latitude: 43.0731, longitude: -89.4012),
        altitude: 280.0,
        speed: 8.5,
        speedAccuracy: 0.3,
        horizontalAccuracy: 5.0,
        heading: 192.0,
        timestamp: Date(timeIntervalSince1970: 1_000_000)
    )

    private func makeStore(
        recordingState: RideRecordingState = .active
    ) -> TestStoreOf<ActiveRideFeature> {
        TestStore(initialState: ActiveRideFeature.State(recordingState: recordingState)) {
            ActiveRideFeature()
        } withDependencies: {
            $0.continuousClock = TestClock()
            $0.date = .constant(testDate)
            $0.hapticsClient = .testValue
            $0.variaRadarClient = .testValue
            $0.bleHRClient = .testValue
            $0.locationClient = .testValue
        }
    }

    /// #150: every fix also reaches the weather, which keeps the rider's course and, on the first,
    /// fetches the forecast (`WeatherClient.testValue`'s fixture). `course` is nil for a fix whose
    /// speed gives none.
    private func receiveWeather(
        _ store: TestStoreOf<ActiveRideFeature>, course: Double? = 192, fetches: Bool = true
    ) async {
        await store.receive(\.weather.locationUpdated) {
            $0.weather.course = course
            if fetches {
                $0.weather.isFetching = true
                $0.weather.lastAttemptAt = testDate
            }
        }
        guard fetches else { return }
        await store.receive(\.weather.forecastLoaded) {
            $0.weather.forecast = AttributedForecast(
                current: .fixture, hourly: WeatherReading.fixtureHourly, attribution: .fixture, fetchedAt: testDate
            )
            // Recorded for S15 (#151).
            $0.weather.samples = [RideWeatherSample(WeatherReading.fixture)!]
            $0.weather.isFetching = false
        }
    }

    @Test("Location update populates state")
    func locationUpdatePopulatesState() async {
        let store = makeStore()
        await store.send(.locationUpdated(Self.sampleUpdate)) {
            $0.hasUnwrittenFix = true
            $0.coordinate = Coordinate(latitude: 43.0731, longitude: -89.4012)
            $0.sunsetFix = SunsetFix(coordinate: Coordinate(latitude: 43.0731, longitude: -89.4012), takenAt: testDate)
            $0.trackSegments = [[Coordinate(latitude: 43.0731, longitude: -89.4012)]]
            $0.altitudeResolver.gpsFix(altitude: 280.0, verticalAccuracy: nil)
            $0.horizontalAccuracy = 5.0
            $0.lastGPSFixAt = testDate
            $0.speedAccuracy = 0.3
            $0.isFixRecordable = true
            $0.heading = 192.0
        }
        await store.receive(.speed(.gpsSpeedReceived(8.5))) {
            // The ride's first reading: shown, but with nothing before it, not a max (#540).
            $0.speed.speedMPS = 8.5
            $0.speed.activeSpeedSource = .gps
            $0.speed.latestGPSSpeedMPS = 8.5
            $0.speed.speedSamples = [SpeedSample(time: testDate, mps: 8.5)]
        }
        // Calibration tracks fix quality independently of whether it is accumulating.
        await store.receive(\.calibration.locationUpdated) {
            $0.calibration.isGPSUsable = true
            $0.calibration.lastFixTimestamp = Self.sampleUpdate.timestamp
        }
        await receiveWeather(store)
    }

    /// #197 review: with turn-by-turn off the route is drawn on the map but not followed, so — as
    /// for a free ride — a fix never reaches navigation. Exhaustive: a `.navigation` action fails it.
    /// The route starts where the fix is, so it is the toggle keeping the fix out, not distance.
    @Test("With turn-by-turn off, a fix never reaches navigation even with a route loaded")
    func turnByTurnOffKeepsFixesFromNavigation() async throws {
        let navigation = try #require(NavigationRoute(
            coordinates: RouteFixtures.path(
                from: RouteCoordinate(latitude: 43.0731, longitude: -89.4012, elevationMeters: nil),
                legs: [(0, 500)]
            ),
            maneuvers: []
        ))
        let storage = FileStorage.inMemory
        let store = withDependencies {
            $0.defaultFileStorage = storage
        } operation: {
            @Shared(.appPreferences) var preferences
            $preferences.withLock { $0.isTurnByTurnEnabled = false }
            var state = ActiveRideFeature.State(recordingState: .active)
            state.navigation.activeRoute = navigation
            return TestStore(initialState: state) {
                ActiveRideFeature()
            } withDependencies: {
                $0.continuousClock = TestClock()
                $0.date = .constant(testDate)
                $0.hapticsClient = .testValue
                $0.variaRadarClient = .testValue
                $0.bleHRClient = .testValue
                $0.locationClient = .testValue
                $0.defaultFileStorage = storage
            }
        }

        await store.send(.locationUpdated(Self.sampleUpdate)) {
            $0.hasUnwrittenFix = true
            $0.coordinate = Coordinate(latitude: 43.0731, longitude: -89.4012)
            $0.sunsetFix = SunsetFix(coordinate: Coordinate(latitude: 43.0731, longitude: -89.4012), takenAt: testDate)
            $0.trackSegments = [[Coordinate(latitude: 43.0731, longitude: -89.4012)]]
            $0.altitudeResolver.gpsFix(altitude: 280.0, verticalAccuracy: nil)
            $0.horizontalAccuracy = 5.0
            $0.lastGPSFixAt = testDate
            $0.speedAccuracy = 0.3
            $0.isFixRecordable = true
            $0.heading = 192.0
        }
        await store.receive(.speed(.gpsSpeedReceived(8.5))) {
            // The ride's first reading: shown, but with nothing before it, not a max (#540).
            $0.speed.speedMPS = 8.5
            $0.speed.activeSpeedSource = .gps
            $0.speed.latestGPSSpeedMPS = 8.5
            $0.speed.speedSamples = [SpeedSample(time: testDate, mps: 8.5)]
        }
        await store.receive(\.calibration.locationUpdated) {
            $0.calibration.isGPSUsable = true
            $0.calibration.lastFixTimestamp = Self.sampleUpdate.timestamp
        }
        await receiveWeather(store)
    }

    @Test("A poor-accuracy fix moves the marker but is kept out of the recorded track")
    func poorAccuracyFixIsNotRecorded() async {
        let store = makeStore()
        let poor = LocationUpdate(
            coordinate: Coordinate(latitude: 43.0731, longitude: -89.4012),
            altitude: 280.0,
            speed: 8.5,
            speedAccuracy: 0.3,
            // The accuracy the log archive recorded at 11:56:51 on 2026-09-06 (#210).
            horizontalAccuracy: 13.2,
            heading: 192.0,
            timestamp: testDate
        )
        await store.send(.locationUpdated(poor)) {
            $0.hasUnwrittenFix = true
            // Live position still follows the freshest fix — but no polyline vertex, and
            // `isFixRecordable` false means `.elapsedTick`'s point holds the last trusted
            // position rather than this one (`poorFixSecondRecordsUntrustedPoint`).
            $0.coordinate = Coordinate(latitude: 43.0731, longitude: -89.4012)
            $0.sunsetFix = SunsetFix(coordinate: Coordinate(latitude: 43.0731, longitude: -89.4012), takenAt: testDate)
            $0.horizontalAccuracy = 13.2
            $0.lastGPSFixAt = testDate
            $0.speedAccuracy = 0.3
            $0.altitudeResolver.gpsFix(altitude: 280.0, verticalAccuracy: nil)
            $0.heading = 192.0
        }
        #expect(store.state.trackSegments.flatMap { $0 }.isEmpty)
        #expect(!store.state.isFixRecordable)
        // The Doppler speed on that same fix is position-independent, and calibration runs
        // its own gate on the same data — both still see it.
        await store.receive(.speed(.gpsSpeedReceived(8.5))) {
            // The ride's first reading: shown, but with nothing before it, not a max (#540).
            $0.speed.speedMPS = 8.5
            $0.speed.activeSpeedSource = .gps
            $0.speed.latestGPSSpeedMPS = 8.5
            $0.speed.speedSamples = [SpeedSample(time: testDate, mps: 8.5)]
        }
        await store.receive(\.calibration.locationUpdated)
        await receiveWeather(store)
    }

    /// #462: W21 reads `sunsetFix`, so it re-renders once a minute rather than on every fix.
    @Test("W21's fix is the latest, taken at most once a minute")
    func sunsetFixIsTakenOnceAMinute() async {
        let store = makeStore()
        store.exhaustivity = .off
        let here = Coordinate(latitude: 43.0731, longitude: -89.4012)
        let there = Coordinate(latitude: 43.0800, longitude: -89.4100)
        func fix(_ coordinate: Coordinate) -> LocationUpdate {
            LocationUpdate(
                coordinate: coordinate, altitude: 280, speed: 8.5, horizontalAccuracy: 5, heading: 0, timestamp: testDate
            )
        }

        await store.send(.locationUpdated(fix(here)))
        #expect(store.state.sunsetFix == SunsetFix(coordinate: here, takenAt: testDate))

        let almost = testDate.addingTimeInterval(SunsetFix.refreshInterval - 1)
        store.dependencies.date.now = almost
        await store.send(.locationUpdated(fix(there)))
        #expect(store.state.coordinate == there)
        #expect(store.state.sunsetFix == SunsetFix(coordinate: here, takenAt: testDate))

        let minute = testDate.addingTimeInterval(SunsetFix.refreshInterval)
        store.dependencies.date.now = minute
        await store.send(.locationUpdated(fix(there)))
        #expect(store.state.sunsetFix == SunsetFix(coordinate: there, takenAt: minute))
        await store.skipReceivedActions(strict: false)
    }

    @Test("Altitude samples older than the history window are pruned")
    func altitudeSamplesArePruned() async {
        let stale = AltitudeSample(
            time: testDate.addingTimeInterval(-ActiveRideFeature.altitudeHistoryWindow - 1),
            meters: 100
        )
        let recent = AltitudeSample(time: testDate.addingTimeInterval(-60), meters: 110)
        var state = ActiveRideFeature.State(recordingState: .active)
        state.altitudeSamples = [stale, recent]
        let store = TestStore(initialState: state) {
            ActiveRideFeature()
        } withDependencies: {
            $0.continuousClock = TestClock()
            $0.date = .constant(testDate)
            $0.hapticsClient = .testValue
            $0.variaRadarClient = .testValue
            $0.bleHRClient = .testValue
            $0.locationClient = .testValue
        }
        store.exhaustivity = .off

        await store.send(.locationUpdated(Self.sampleUpdate))
        await store.send(.elapsedTick)

        #expect(store.state.altitudeSamples == [recent, AltitudeSample(time: testDate, meters: 280.0)])
    }

    @Test("A fix without a valid altitude adds no altitude sample")
    func invalidAltitudeAddsNoSample() async {
        let store = makeStore()
        store.exhaustivity = .off
        let noAltitude = LocationUpdate(
            coordinate: Coordinate(latitude: 43.0731, longitude: -89.4012),
            altitude: nil,
            speed: 8.5,
            horizontalAccuracy: 5.0,
            heading: 192.0,
            timestamp: testDate
        )

        await store.send(.locationUpdated(noAltitude))
        await store.send(.elapsedTick)

        #expect(store.state.altitudeSamples.isEmpty)
    }

    @Test("Location updates continue while paused")
    func locationContinuesWhilePaused() async {
        let store = makeStore()
        await store.send(.locationUpdated(Self.sampleUpdate)) {
            $0.hasUnwrittenFix = true
            $0.coordinate = Coordinate(latitude: 43.0731, longitude: -89.4012)
            $0.sunsetFix = SunsetFix(coordinate: Coordinate(latitude: 43.0731, longitude: -89.4012), takenAt: testDate)
            $0.trackSegments = [[Coordinate(latitude: 43.0731, longitude: -89.4012)]]
            $0.altitudeResolver.gpsFix(altitude: 280.0, verticalAccuracy: nil)
            $0.horizontalAccuracy = 5.0
            $0.lastGPSFixAt = testDate
            $0.speedAccuracy = 0.3
            $0.isFixRecordable = true
            $0.heading = 192.0
        }
        await store.receive(.speed(.gpsSpeedReceived(8.5))) {
            // The ride's first reading: shown, but with nothing before it, not a max (#540).
            $0.speed.speedMPS = 8.5
            $0.speed.activeSpeedSource = .gps
            $0.speed.latestGPSSpeedMPS = 8.5
            $0.speed.speedSamples = [SpeedSample(time: testDate, mps: 8.5)]
        }
        await store.receive(\.calibration.locationUpdated) {
            $0.calibration.isGPSUsable = true
            $0.calibration.lastFixTimestamp = Self.sampleUpdate.timestamp
        }
        await receiveWeather(store)
        await store.send(.pauseTapped) {
            $0.recordingState = .paused
            $0.pausedAt = testDate
            $0.pauses = [RidePause(startedAt: testDate, endedAt: nil, isAuto: false)]
        }
        await store.receive(\.trackRecorder.pauseRecording)
        await store.receive(\.calibration.suspensionChanged) {
            $0.calibration.isSuspended = true
        }

        let pausedUpdate = LocationUpdate(
            coordinate: Coordinate(latitude: 44.0, longitude: -90.0),
            altitude: 300.0,
            speed: 12.0,
            horizontalAccuracy: 3.0,
            heading: 45.0,
            timestamp: Date(timeIntervalSince1970: 1_000_001)
        )
        await store.send(.locationUpdated(pausedUpdate)) {
            $0.hasUnwrittenFix = true
            $0.coordinate = Coordinate(latitude: 44.0, longitude: -90.0)
            // The track does NOT grow while paused — it stays at the single point
            // recorded during the active update above.
            $0.altitudeResolver.gpsFix(altitude: 300.0, verticalAccuracy: nil)
            $0.horizontalAccuracy = 3.0
            $0.speedAccuracy = nil
            $0.heading = 45.0
        }
        await store.receive(.speed(.gpsSpeedReceived(12.0))) {
            // The live speed follows the fix, but the ride's average and max don't: paused
            // time is not part of the ride (#379). The max is pinned with readings a second
            // apart, which it needs (#540), in `ActiveRideFeatureTimerTests.pauseAndResumeRecover`.
            $0.speed.speedMPS = 12.0
            $0.speed.activeSpeedSource = .gps
            $0.speed.latestGPSSpeedMPS = 12.0
            $0.speed.speedSamples = [
                SpeedSample(time: testDate, mps: 8.5),
                SpeedSample(time: testDate, mps: 12.0)
            ]
        }
        await store.receive(\.calibration.locationUpdated) {
            $0.calibration.lastFixTimestamp = pausedUpdate.timestamp
        }
        await receiveWeather(store, course: 45, fetches: false)
    }

    @Test("Invalid location speed clears SpeedFeature state")
    func invalidLocationSpeedClearsSpeedFeature() async {
        let store = makeStore()
        await store.send(.speed(.gpsSpeedReceived(8.5))) {
            $0.speed.speedMPS = 8.5
            $0.speed.activeSpeedSource = .gps
            $0.speed.latestGPSSpeedMPS = 8.5
            $0.speed.speedSamples = [SpeedSample(time: testDate, mps: 8.5)]
            // The ride's first reading: nothing before it, so not a max (#540).
        }

        let invalidUpdate = LocationUpdate(
            coordinate: Coordinate(latitude: 43.0731, longitude: -89.4012),
            altitude: 280.0,
            speed: -1,
            horizontalAccuracy: 5.0,
            heading: 192.0,
            timestamp: Date(timeIntervalSince1970: 1_000_002)
        )

        await store.send(.locationUpdated(invalidUpdate)) {
            $0.hasUnwrittenFix = true
            $0.coordinate = Coordinate(latitude: 43.0731, longitude: -89.4012)
            $0.sunsetFix = SunsetFix(coordinate: Coordinate(latitude: 43.0731, longitude: -89.4012), takenAt: testDate)
            $0.trackSegments = [[Coordinate(latitude: 43.0731, longitude: -89.4012)]]
            $0.altitudeResolver.gpsFix(altitude: 280.0, verticalAccuracy: nil)
            $0.horizontalAccuracy = 5.0
            $0.lastGPSFixAt = testDate
            $0.isFixRecordable = true
            $0.heading = 192.0
        }
        await store.receive(.speed(.gpsSpeedReceived(-1))) {
            $0.speed.speedMPS = nil
            $0.speed.activeSpeedSource = .none
            $0.speed.latestGPSSpeedMPS = nil
        }
        // An invalid-speed fix is rejected outright, so nothing about the window moves.
        await store.receive(\.calibration.locationUpdated)
        await receiveWeather(store, course: nil)
    }

    @Test("Authorization denied sets isLocationAvailable false")
    func authDenied() async {
        let store = makeStore()
        await store.send(.locationAuthorizationResult(.denied))
    }

    @Test("Authorization granted sets isLocationAvailable true")
    func authGranted() async {
        let store = makeStore()
        await store.send(.locationAuthorizationResult(.granted)) {
            $0.isLocationAvailable = true
        }
    }

    @Test("Authorization grantedAlways also sets isLocationAvailable true")
    func authAlways() async {
        let store = makeStore()
        await store.send(.locationAuthorizationResult(.grantedAlways)) {
            $0.isLocationAvailable = true
        }
    }

    @Test("Finish ride calls stopUpdates")
    func finishCallsStop() async {
        let stopCalled = LockIsolated(false)
        let store = TestStore(
            initialState: ActiveRideFeature.State(recordingState: .active)
        ) {
            RideEndHost()
        } withDependencies: {
            $0.calendar = Calendar(identifier: .gregorian)
            $0.continuousClock = TestClock()
            $0.date = .constant(testDate)
            $0.hapticsClient = .testValue
            $0.variaRadarClient = .testValue
            $0.bleHRClient = .testValue
            $0.permissionsClient = .mock(initial: [.locationWhenInUse: .granted])
            $0.locationClient = LocationClient(
                startUpdates: { AsyncStream { $0.finish() } },
                stopUpdates: { stopCalled.setValue(true) },
                currentCoordinate: { nil }
            )
        }
        await store.send(.pauseTapped) {
            $0.recordingState = .paused
            $0.pausedAt = testDate
            $0.pauses = [RidePause(startedAt: testDate, endedAt: nil, isAuto: false)]
        }
        await store.receive(\.trackRecorder.pauseRecording)
        await store.receive(\.calibration.suspensionChanged) {
            $0.calibration.isSuspended = true
        }
        await store.send(.finishTapped) {
            $0.finishAlert = AlertState {
                TextState("Finish Ride")
            } actions: {
                ButtonState(role: .destructive, action: .confirmFinish) {
                    TextState("Finish")
                }
                ButtonState(role: .cancel) {
                    TextState("Cancel")
                }
            }
        }
        // One action: `DashboardFinishTransition` keeps the slide only while it sees the alert or
        // `.ended`, so a step between them would put the zoom back (#365, #524).
        await store.send(.finishAlert(.presented(.confirmFinish))) {
            $0.recordingState = .ended
            $0.finishAlert = nil
        }
        // `AppFeature` lets go of the devices on the delegate (#725).
        await store.receive(\.delegate.finished)
        await store.finish()
        #expect(stopCalled.value == true)
    }
}

// MARK: - 1 Hz timer

@MainActor
@Suite("ActiveRideFeature — 1 Hz timer")
struct ActiveRideFeatureTimerTests {

    private func makeStore(
        speedMPS: Double = 0,
        persistenceClient: PersistenceClient = .testValue
    ) -> TestStoreOf<ActiveRideFeature> {
        var state = ActiveRideFeature.State(
            recordingState: .active,
            speed: SpeedFeature.State(
                speedMPS: speedMPS >= 0 ? speedMPS : nil,
                activeSpeedSource: speedMPS >= 0 ? .gps : .none
            )
        )
        // A good fix behind the GPS speed, so a reading sent straight to `.speed` can be a max (#540).
        state.speedAccuracy = 0.3
        return TestStore(initialState: state) {
            ActiveRideFeature()
        } withDependencies: {
            $0.continuousClock = TestClock()
            $0.date = .constant(testDate)
            $0.hapticsClient = .testValue
            $0.variaRadarClient = .testValue
            $0.bleHRClient = .testValue
            $0.locationClient = .testValue
            $0.persistenceClient = persistenceClient
        }
    }

    @Test("5 ticks increment elapsedSeconds to 5")
    func fiveTicksElapsed() async {
        let store = makeStore()
        for tick in 1...5 {
            await store.send(.elapsedTick) {
                $0.elapsedSeconds = tick
                $0.zeroSpeedSeconds = tick
            }
        }
    }

    @Test("Paused tick does not increment elapsedSeconds")
    func pausedTickNoElapsed() async {
        let store = makeStore()
        await store.send(.pauseTapped) {
            $0.recordingState = .paused
            $0.pausedAt = testDate
            $0.pauses = [RidePause(startedAt: testDate, endedAt: nil, isAuto: false)]
        }
        await store.receive(\.trackRecorder.pauseRecording)
        await store.receive(\.calibration.suspensionChanged) {
            $0.calibration.isSuspended = true
        }
        await store.send(.elapsedTick)
    }

    @Test("Distance accumulates from speedMPS per tick")
    func distanceAccumulates() async {
        let store = makeStore(speedMPS: 10.0)
        await store.send(.elapsedTick) {
            $0.elapsedSeconds = 1
            $0.distanceMeters = 10.0
            $0.speedSampleCount = 1
            $0.averageSpeedSamples.append(SpeedSample(time: testDate, mps: 10.0))
        }
        await store.send(.elapsedTick) {
            $0.elapsedSeconds = 2
            $0.distanceMeters = 20.0
            $0.speedSampleCount = 2
            $0.averageSpeedSamples.append(SpeedSample(time: testDate, mps: 10.0))
        }
    }

    @Test("A moving tick records the ride average for W2's trend line (#140)")
    func movingTickRecordsAverage() async {
        let store = makeStore(speedMPS: 10.0)
        await store.send(.elapsedTick) {
            $0.elapsedSeconds = 1
            $0.distanceMeters = 10.0
            $0.speedSampleCount = 1
            $0.averageSpeedSamples = [SpeedSample(time: testDate, mps: 10.0)]
        }
    }

    @Test("A stationary or paused tick leaves the average series alone (#140)")
    func stillTickRecordsNoAverage() async {
        let store = makeStore(speedMPS: 0)
        await store.send(.elapsedTick) {
            $0.elapsedSeconds = 1
            $0.zeroSpeedSeconds = 1
        }
        await store.send(.pauseTapped) {
            $0.recordingState = .paused
            $0.pausedAt = testDate
            $0.pauses = [RidePause(startedAt: testDate, endedAt: nil, isAuto: false)]
        }
        await store.receive(\.trackRecorder.pauseRecording)
        await store.receive(\.calibration.suspensionChanged) {
            $0.calibration.isSuspended = true
        }
        await store.send(.elapsedTick)
    }

    @Test("Average samples older than the watermark window are dropped (#140)")
    func averageSeriesPrunesToWindow() async {
        let stale = SpeedSample(time: testDate.addingTimeInterval(-SpeedFeature.historyWindow - 1), mps: 4)
        let edge = SpeedSample(time: testDate.addingTimeInterval(-SpeedFeature.historyWindow), mps: 5)
        let store = TestStore(
            initialState: ActiveRideFeature.State(
                recordingState: .active,
                speed: SpeedFeature.State(speedMPS: 10.0, activeSpeedSource: .gps),
                averageSpeedSamples: [stale, edge]
            )
        ) {
            ActiveRideFeature()
        } withDependencies: {
            $0.continuousClock = TestClock()
            $0.date = .constant(testDate)
            $0.hapticsClient = .testValue
            $0.variaRadarClient = .testValue
            $0.bleHRClient = .testValue
            $0.locationClient = .testValue
        }
        await store.send(.elapsedTick) {
            $0.elapsedSeconds = 1
            $0.distanceMeters = 10.0
            $0.speedSampleCount = 1
            $0.averageSpeedSamples = [edge, SpeedSample(time: testDate, mps: 10.0)]
        }
    }

    @Test("Distance does not accumulate while paused")
    func distanceDoesNotAccumulateWhilePaused() async {
        let store = makeStore(speedMPS: 10.0)
        await store.send(.pauseTapped) {
            $0.recordingState = .paused
            $0.pausedAt = testDate
            $0.pauses = [RidePause(startedAt: testDate, endedAt: nil, isAuto: false)]
        }
        await store.receive(\.trackRecorder.pauseRecording)
        await store.receive(\.calibration.suspensionChanged) {
            $0.calibration.isSuspended = true
        }
        await store.send(.elapsedTick)
        await store.send(.elapsedTick)
    }

    @Test("Negative speedMPS does not accumulate distance")
    func negativeSpeedIgnored() async {
        let store = makeStore(speedMPS: -1)
        await store.send(.elapsedTick) {
            $0.elapsedSeconds = 1
            $0.zeroSpeedSeconds = 1
        }
    }

    @Test("Resume after pause: elapsed and distance resume, no phantom distance during pause")
    func resumeAfterPause() async {
        let store = makeStore(speedMPS: 10.0)
        await store.send(.elapsedTick) {
            $0.elapsedSeconds = 1
            $0.distanceMeters = 10.0
            $0.speedSampleCount = 1
            $0.averageSpeedSamples.append(SpeedSample(time: testDate, mps: 10.0))
        }
        await store.send(.pauseTapped) {
            $0.recordingState = .paused
            $0.pausedAt = testDate
            $0.pauses = [RidePause(startedAt: testDate, endedAt: nil, isAuto: false)]
        }
        await store.receive(\.trackRecorder.pauseRecording)
        await store.receive(\.calibration.suspensionChanged) {
            $0.calibration.isSuspended = true
        }
        await store.send(.elapsedTick)
        await store.send(.resumeTapped) {
            $0.recordingState = .active
            $0.pausedAt = nil
            $0.pauses = [RidePause(startedAt: testDate, endedAt: testDate, isAuto: false)]
            $0.cadence.isRecording = true
            $0.sensorHealth.isRecording = true
            // A resume opens a new track segment, so the map and the export break the
            // line where the rider stopped instead of drawing across it (#263).
            $0.trackSegmentIndex = 1
            // The backstops wait from the resume (#624 review).
            $0.lastRecordablePositionAt = testDate
            $0.trackSegments.append([])
        }
        await store.receive(\.trackRecorder.resumeRecording) {
            $0.trackRecorder.isRecording = true
        }
        await store.receive(\.calibration.suspensionChanged) {
            $0.calibration.isSuspended = false
        }
        await store.send(.elapsedTick) {
            $0.elapsedSeconds = 2
            $0.distanceMeters = 20.0
            $0.speedSampleCount = 2
            $0.averageSpeedSamples.append(SpeedSample(time: testDate, mps: 10.0))
        }
    }

    @Test("Checkpoint fires exactly once per 30 ticks while active")
    func checkpointFiresEvery30Ticks() async {
        // Non-zero speed throughout, so zeroSpeedSeconds never accumulates far
        // enough to trip auto-pause (10s) or auto-end (300s) — this test is only
        // about the 30s checkpoint cadence.
        let checkpointCount = LockIsolated(0)
        let store = makeStore(speedMPS: 10.0, persistenceClient: .mock(
            onUpdateRideSummary: { _ in checkpointCount.withValue { $0 += 1 } }
        ))
        for tick in 1...29 {
            await store.send(.elapsedTick) {
                $0.elapsedSeconds = tick
                $0.distanceMeters = Double(tick) * 10.0
                $0.speedSampleCount = tick
                $0.averageSpeedSamples.append(SpeedSample(time: testDate, mps: 10.0))
            }
        }
        #expect(checkpointCount.value == 0)

        await store.send(.elapsedTick) {
            $0.elapsedSeconds = 30
            $0.distanceMeters = 300.0
            $0.speedSampleCount = 30
            $0.averageSpeedSamples.append(SpeedSample(time: testDate, mps: 10.0))
        }
        await store.receive(\.trackRecorder.checkpointFired)
        #expect(checkpointCount.value == 1)

        for tick in 31...59 {
            await store.send(.elapsedTick) {
                $0.elapsedSeconds = tick
                $0.distanceMeters = Double(tick) * 10.0
                $0.speedSampleCount = tick
                $0.averageSpeedSamples.append(SpeedSample(time: testDate, mps: 10.0))
            }
        }
        #expect(checkpointCount.value == 1)

        await store.send(.elapsedTick) {
            $0.elapsedSeconds = 60
            $0.distanceMeters = 600.0
            $0.speedSampleCount = 60
            $0.averageSpeedSamples.append(SpeedSample(time: testDate, mps: 10.0))
        }
        await store.receive(\.trackRecorder.checkpointFired)
        #expect(checkpointCount.value == 2)
    }

    @Test("No checkpoint fires while paused")
    func noCheckpointWhilePaused() async {
        let checkpointCount = LockIsolated(0)
        let store = makeStore(persistenceClient: .mock(
            onUpdateRideSummary: { _ in checkpointCount.withValue { $0 += 1 } }
        ))
        await store.send(.pauseTapped) {
            $0.recordingState = .paused
            $0.pausedAt = testDate
            $0.pauses = [RidePause(startedAt: testDate, endedAt: nil, isAuto: false)]
        }
        await store.receive(\.trackRecorder.pauseRecording)
        await store.receive(\.calibration.suspensionChanged) {
            $0.calibration.isSuspended = true
        }
        // pauseTapped itself persists the .paused transition (#171 review) — that's
        // the one write expected here; the 30 no-op ticks below must not add more.
        #expect(checkpointCount.value == 1)
        for _ in 0..<30 {
            await store.send(.elapsedTick)
        }
        #expect(checkpointCount.value == 1)
    }

    // MARK: - Avg/Max speed (#381)

    @Test("Avg/Max speed follow the displayed wheel speed, not the GPS behind it")
    func speedAggregatesFollowTheWheel() async {
        let wheelMPS = 40.0 / 3.6
        let store = TestStore(
            initialState: ActiveRideFeature.State(
                recordingState: .active,
                // Already riding: a wheel reading a second ago, for this one to be judged against (#540).
                speed: SpeedFeature.State(
                    activeSpeedSource: .bleWheel,
                    speedSamples: [SpeedSample(time: testDate.addingTimeInterval(-1), mps: wheelMPS)]
                )
            )
        ) {
            ActiveRideFeature()
        } withDependencies: {
            $0.continuousClock = TestClock()
            $0.date = .constant(testDate)
            $0.hapticsClient = .testValue
            $0.variaRadarClient = .testValue
            $0.bleHRClient = .testValue
            $0.locationClient = .testValue
            $0.persistenceClient = .testValue
        }
        store.exhaustivity = .off

        await store.send(.speed(.bleSpeedReceived(wheelMPS)))
        await store.send(.elapsedTick)
        #expect(store.state.maxSpeedMPS == wheelMPS)
        #expect(store.state.speedSampleCount == 1)
        #expect(store.state.averageSpeedMPS == wheelMPS)

        // GPS lagging on the descent: shown nowhere, counted nowhere.
        await store.send(.locationUpdated(LocationUpdate(
            coordinate: Coordinate(latitude: 43.0, longitude: -89.0), altitude: 280,
            speed: 36.0 / 3.6, horizontalAccuracy: 5, heading: 0, timestamp: testDate
        )))
        await store.send(.elapsedTick)
        #expect(store.state.speed.speedMPS == wheelMPS)
        // What the mini-player reads: the dashboard's speed, not the fix's (#383).
        #expect(store.state.speedMPS == wheelMPS)
        #expect(store.state.maxSpeedMPS == wheelMPS)
        #expect(store.state.averageSpeedMPS == wheelMPS)
    }

    @Test("A GPS fix at or below stationarySpeedMPS stays out of Avg/Max speed")
    func stoppedFixStaysOutOfSpeedAggregates() async {
        let store = makeStore()
        store.exhaustivity = .off
        // Through `.locationUpdated`, where the old rule counted any speed above zero.
        await store.send(.locationUpdated(LocationUpdate(
            coordinate: Coordinate(latitude: 43.0, longitude: -89.0), altitude: 280,
            speed: 0.4, horizontalAccuracy: 5, heading: 0, timestamp: testDate
        )))
        await store.send(.elapsedTick)
        #expect(store.state.speed.speedMPS == 0.4)
        #expect(store.state.speedSampleCount == 0)
        #expect(store.state.maxSpeedMPS == 0)
        #expect(store.state.distanceMeters == 0)
        #expect(store.state.zeroSpeedSeconds == 1)
    }

    @Test("Max speed catches a peak that is replaced before the next tick")
    func maxSpeedCatchesAPeakBetweenTicks() async {
        // Fixes a second apart, as GPS delivers them, so each is judged against the last (#540).
        let (store, now) = makeGatedStore()
        await fix(store, now, 48.0 / 3.6)
        await fix(store, now, 52.0 / 3.6)
        await fix(store, now, 49.0 / 3.6)
        await store.send(.elapsedTick)
        #expect(store.state.maxSpeedMPS == 52.0 / 3.6)
    }

    @Test("Average speed is the mean of the moving seconds")
    func averageSpeedIsMeanOfMovingSeconds() async {
        let store = makeStore()
        store.exhaustivity = .off
        let speeds = [5.0, 0.3, 8.0, 0.0, 12.0, ActiveRideFeature.stationarySpeedMPS, 6.5]
        for speed in speeds {
            await store.send(.speed(.gpsSpeedReceived(speed)))
            await store.send(.elapsedTick)
        }

        let moving = speeds.filter { $0 > ActiveRideFeature.stationarySpeedMPS }
        #expect(store.state.speedSampleCount == moving.count)
        #expect(abs(store.state.averageSpeedMPS - moving.reduce(0, +) / Double(moving.count)) < 1e-9)
        // No max here: these readings share one instant and jump from 0 to 12 m/s, which is what
        // `MaxSpeedGate` refuses (#540). The max has its own tests below.
    }

    // MARK: - What can become the max (#540)
    //
    // Synthetic, ride-shaped sequences: readings a second apart, as the sensors deliver them. GPS
    // goes through `.locationUpdated`, so its `speedAccuracy` takes the app's own path.
    //
    // The clock moves on every read, as the real one does: `SpeedFeature` stamps a reading's
    // sample and the ride reads the clock again a moment later. A clock frozen between steps hid
    // that a reading could count its own sample as the reference it needs (#540 review).

    private func makeGatedStore(
        source: SensorSource = .gps,
        state: ActiveRideFeature.State? = nil,
        clock: TestClock<Duration> = TestClock()
    ) -> (store: TestStoreOf<ActiveRideFeature>, now: LockIsolated<Date>) {
        let now = LockIsolated(testDate)
        let store = TestStore(
            initialState: state ?? ActiveRideFeature.State(
                recordingState: .active, speed: SpeedFeature.State(activeSpeedSource: source)
            )
        ) {
            ActiveRideFeature()
        } withDependencies: {
            $0.continuousClock = clock
            // A millisecond later on every read.
            $0.date = DateGenerator { now.withValue { $0 += 0.001; return $0 } }
            $0.hapticsClient = .testValue
            $0.variaRadarClient = .testValue
            $0.bleHRClient = .testValue
            $0.locationClient = .testValue
            $0.persistenceClient = .testValue
        }
        store.exhaustivity = .off
        return (store, now)
    }

    /// A GPS fix one second after the last reading.
    private func fix(
        _ store: TestStoreOf<ActiveRideFeature>, _ now: LockIsolated<Date>, _ mps: Double,
        accuracy: Double? = 0.3
    ) async {
        now.withValue { $0 += 1 }
        await store.send(.locationUpdated(LocationUpdate(
            coordinate: Coordinate(latitude: 43.0, longitude: -89.0), altitude: 280,
            speed: mps, speedAccuracy: accuracy, horizontalAccuracy: 5, heading: 0, timestamp: now.value
        )))
        await store.receive(\.speed.gpsSpeedReceived)
    }

    /// A wheel-sensor reading one second after the last.
    private func wheel(_ store: TestStoreOf<ActiveRideFeature>, _ now: LockIsolated<Date>, _ mps: Double) async {
        now.withValue { $0 += 1 }
        await store.send(.speed(.bleSpeedReceived(mps)))
    }

    @Test("A GPS spike well beyond the rider's speed never becomes the max", arguments: [1, 2, 4])
    func gpsSpikeIsRefused(seconds: Int) async {
        let (store, now) = makeGatedStore()
        for _ in 0..<5 { await fix(store, now, 8) }
        // Multipath reporting 33 m/s (119 km/h), with an accuracy that looks fine: the
        // acceleration bound is what refuses it, however many seconds it lasts up to the window.
        for _ in 0..<seconds {
            await fix(store, now, 33)
            // Shown as reported: only the max is gated.
            #expect(store.state.speed.speedMPS == 33)
            #expect(store.state.maxSpeedMPS == 8)
        }
        await fix(store, now, 8.2)
        #expect(store.state.maxSpeedMPS == 8.2)
    }

    @Test("A wheel-sensor spike is refused too, with no accuracy to go on")
    func wheelSpikeIsRefused() async {
        let (store, now) = makeGatedStore(source: .bleWheel)
        for _ in 0..<3 { await wheel(store, now, 8) }
        // Under `CSCCalculator`'s 15 rev/s cap (31 m/s on a 2096 mm wheel), so the client passes it.
        await wheel(store, now, 30)
        #expect(store.state.maxSpeedMPS == 8)
        // No fix has given an accuracy, and the wheel's readings count regardless.
        #expect(store.state.speedAccuracy == nil)
        await wheel(store, now, 8.3)
        #expect(store.state.maxSpeedMPS == 8.3)
    }

    @Test("A sprint from a standstill at the physical limit, then a long descent, raises the max")
    func sprintAndDescentRaiseTheMax() async {
        let (store, now) = makeGatedStore()
        for _ in 0..<3 { await fix(store, now, 0) }
        // 4 m/s more every second: as hard as a bicycle accelerates (`maxAccelerationMPS2`).
        for mps in [4.0, 8.0, 12.0] {
            await fix(store, now, mps)
            #expect(store.state.maxSpeedMPS == mps)
        }
        // Then a descent gaining 0.5 m/s a second, sustained to 20 m/s (72 km/h).
        var mps = 12.0
        while mps < 20 {
            mps += 0.5
            await fix(store, now, mps)
        }
        #expect(store.state.maxSpeedMPS == 20)
    }

    @Test("A GPS speed whose valid speedAccuracy is past the ceiling isn't counted")
    func untrustworthyAccuracyIsNotCounted() async {
        let (store, now) = makeGatedStore()
        // Two good fixes: the ride's first reading is never a max on its own.
        await fix(store, now, 8)
        await fix(store, now, 8)
        #expect(store.state.maxSpeedMPS == 8)

        // Valid, but wider than the GPS ceiling.
        await fix(store, now, 9.5, accuracy: MaxSpeedGate.maxGPSSpeedAccuracyMPS + 0.5)
        #expect(store.state.speed.speedMPS == 9.5)
        #expect(store.state.maxSpeedMPS == 8)

        await fix(store, now, 9.6)
        #expect(store.state.maxSpeedMPS == 9.6)
    }

    /// A fix with CoreLocation's own "invalid" −1 accuracy, through `LocationUpdate(CLLocation)`,
    /// one second after the last reading: what the simulator's simulated location sends.
    private func fixWithInvalidAccuracy(
        _ store: TestStoreOf<ActiveRideFeature>, _ now: LockIsolated<Date>, _ mps: Double
    ) async {
        now.withValue { $0 += 1 }
        await store.send(.locationUpdated(LocationUpdate(CLLocation(
            coordinate: CLLocationCoordinate2D(latitude: 43.0, longitude: -89.0), altitude: 280,
            horizontalAccuracy: 5, verticalAccuracy: 3, course: 0, courseAccuracy: 5,
            speed: mps, speedAccuracy: -1, timestamp: now.value
        ))))
        await store.receive(\.speed.gpsSpeedReceived)
    }

    @Test("A GPS speed with an invalid speedAccuracy is unknown: held to the acceleration bound, not refused")
    func unknownAccuracyIsHeldToTheBound() async {
        let (store, now) = makeGatedStore()
        // A ride whose every fix has no valid accuracy, as in the simulator, still sets a max.
        await fixWithInvalidAccuracy(store, now, 8)
        await fixWithInvalidAccuracy(store, now, 9)
        #expect(store.state.speedAccuracy == nil)
        #expect(store.state.maxSpeedMPS == 9)
        // And a spike among them is refused by the bound: 9 + 4 + 2.5 = 15.5.
        await fixWithInvalidAccuracy(store, now, 33)
        #expect(store.state.speed.speedMPS == 33)
        #expect(store.state.maxSpeedMPS == 9)
        await fixWithInvalidAccuracy(store, now, 9.4)
        #expect(store.state.maxSpeedMPS == 9.4)
    }

    @Test("A refused reading doesn't hold the max down, after a spike or after a low glitch")
    func refusalDoesNotLatch() async {
        let (store, now) = makeGatedStore(source: .bleWheel)
        for _ in 0..<3 { await wheel(store, now, 8) }
        await wheel(store, now, 30)
        // Judged against the readings before them, never against the refused one alone.
        for mps in [8.5, 9.0, 9.5, 12.0] {
            await wheel(store, now, mps)
            #expect(store.state.maxSpeedMPS == mps)
        }
        // A low glitch holds faster readings off only until a bicycle could have recovered from it.
        await wheel(store, now, 0)
        await wheel(store, now, 12.5)   // 0 + 4 + 2.5 = 6.5
        await wheel(store, now, 12.6)   // 0 + 8 + 2.5 = 10.5
        #expect(store.state.maxSpeedMPS == 12)
        await wheel(store, now, 12.7)   // 0 + 12 + 2.5 = 14.5
        #expect(store.state.maxSpeedMPS == 12.7)
    }

    /// A tunnel: fixes without a speed, then none at all, for 25 s.
    private func dropout(_ store: TestStoreOf<ActiveRideFeature>, _ now: LockIsolated<Date>) async {
        for _ in 0..<5 { await fix(store, now, -1, accuracy: nil) }
        now.withValue { $0 += 20 }
    }

    @Test("The ride's first reading doesn't set the max; the second, judged against it, does")
    func firstReadingOfARideWaits() async {
        let (store, now) = makeGatedStore()
        await fix(store, now, 8)
        #expect(store.state.speed.speedMPS == 8)
        #expect(store.state.maxSpeedMPS == 0)
        await fix(store, now, 8.4)
        #expect(store.state.maxSpeedMPS == 8.4)
    }

    @Test("After a GPS dropout, the first fix back waits and the next one raises the max")
    func dropoutRecovers() async {
        let (store, now) = makeGatedStore()
        for _ in 0..<3 { await fix(store, now, 8) }
        await dropout(store, now)
        // Nothing displayed in the last 5 s to measure it against.
        await fix(store, now, 11)
        #expect(store.state.maxSpeedMPS == 8)
        await fix(store, now, 11.2)
        #expect(store.state.maxSpeedMPS == 11.2)
    }

    @Test("A spike as the first fix after a dropout, with a good accuracy, doesn't become the max")
    func spikeAfterADropoutIsRefused() async {
        let (store, now) = makeGatedStore()
        for _ in 0..<3 { await fix(store, now, 8) }
        await dropout(store, now)
        // Reacquisition: 33 m/s with an accuracy that passes.
        await fix(store, now, 33, accuracy: 0.5)
        #expect(store.state.maxSpeedMPS == 8)
        // The honest fix after it is judged against the spike, which it can't exceed, and counts.
        await fix(store, now, 9)
        #expect(store.state.maxSpeedMPS == 9)
    }

    @Test("After a wheel-sensor reconnect, a spike as the first reading is refused and honest readings count from the second")
    func wheelReconnectWaitsOneReading() async {
        let (store, now) = makeGatedStore(source: .bleWheel)
        for _ in 0..<3 { await wheel(store, now, 8) }
        // The link drops and comes back 20 s later: `CSCCalculator` re-primes, nothing is shown.
        now.withValue { $0 += 20 }
        await wheel(store, now, 30)
        #expect(store.state.maxSpeedMPS == 8)
        await wheel(store, now, 9)
        #expect(store.state.maxSpeedMPS == 9)

        // And an honest first reading after another gap waits one reading too.
        now.withValue { $0 += 20 }
        await wheel(store, now, 10)
        #expect(store.state.maxSpeedMPS == 9)
        await wheel(store, now, 10.2)
        #expect(store.state.maxSpeedMPS == 10.2)
    }

    @Test("After the app is killed and the ride resumed, the stored max stands and the first new reading can't raise it alone")
    func resumeAfterKillKeepsTheMax() async {
        let summary = RideSummaryUpdate(
            rideId: UUID(), recordingState: .active, durationSeconds: 600, distanceMeters: 4_000,
            averageSpeedMPS: 6.5, maxSpeedMPS: 12
        )
        let (store, now) = makeGatedStore(state: ActiveRideFeature.State(resuming: summary))
        #expect(store.state.maxSpeedMPS == 12)
        await fix(store, now, 33, accuracy: 0.5)
        #expect(store.state.maxSpeedMPS == 12)
        await fix(store, now, 12.5)
        #expect(store.state.maxSpeedMPS == 12.5)
    }

    @Test("A stale-sensor fallback's promoted fix never counts; the max resumes on the second GPS reading")
    func staleFallbackWaitsForGPS() async {
        let clock = TestClock()
        let (store, now) = makeGatedStore(source: .bleWheel, clock: clock)
        await wheel(store, now, 8)
        await wheel(store, now, 8)
        await fix(store, now, 8.1)   // GPS behind the sensor: a silent shadow
        await wheel(store, now, 8)
        #expect(store.state.maxSpeedMPS == 8)
        // The sensor goes quiet. The watchdog wakes `staleDataWindow` after the last reading was
        // stamped, and a little later, as a real sleep does: the last wheel reading is out of the
        // window by then, so the promoted fix has nothing to be measured against.
        now.withValue { $0 += 5 }
        await clock.advance(by: SpeedFeature.staleDataWindow)
        await store.receive(\.speed.bleFallbackTimedOut)
        #expect(store.state.speed.activeSpeedSource == .gps)
        #expect(store.state.speed.speedMPS == 8.1)
        #expect(store.state.maxSpeedMPS == 8)
        // The fallback recorded no sample, so the first GPS reading waits too.
        await fix(store, now, 9)
        #expect(store.state.maxSpeedMPS == 8)
        await fix(store, now, 9.2)
        #expect(store.state.maxSpeedMPS == 9.2)
    }

    @Test("A disconnect after the stale fallback doesn't judge the fix on screen again, against itself")
    func disconnectAfterStaleFallbackDoesNotRejudge() async {
        let clock = TestClock()
        let (store, now) = makeGatedStore(source: .bleWheel, clock: clock)
        await wheel(store, now, 8)
        await wheel(store, now, 8)
        await fix(store, now, 8.1)
        await wheel(store, now, 8)
        now.withValue { $0 += 5 }
        await clock.advance(by: SpeedFeature.staleDataWindow)
        await store.receive(\.speed.bleFallbackTimedOut)
        // The first fix after the fallback is a spike: refused, with nothing recent before it.
        await fix(store, now, 33, accuracy: 0.5)
        #expect(store.state.maxSpeedMPS == 8)
        // The link then drops. GPS is already on screen, so there is nothing new to judge; judged
        // again a moment later, the spike's own sample would be its reference.
        await store.send(.speed(.bleConnectionChanged(.disconnected)))
        #expect(store.state.maxSpeedMPS == 8)
        await fix(store, now, 9)
        #expect(store.state.maxSpeedMPS == 9)
    }

    @Test("Across a pause, a hard start from a standstill after the resume raises the max")
    func pauseAndResumeRecover() async {
        let (store, now) = makeGatedStore()
        for _ in 0..<3 { await fix(store, now, 8) }
        await store.send(.pauseTapped)
        // Rolling on after Pause: shown, judged reachable, but paused time isn't the ride's (#379).
        await fix(store, now, 12)
        #expect(store.state.maxSpeedMPS == 8)
        for _ in 0..<20 { await fix(store, now, 0) }
        await store.send(.resumeTapped)
        #expect(store.state.recordingState == .active)
        await fix(store, now, 4)
        await fix(store, now, 8)
        #expect(store.state.maxSpeedMPS == 8)
        // 4 m/s more every second from the light, past the max set before the pause.
        await fix(store, now, 12)
        #expect(store.state.maxSpeedMPS == 12)
    }

    @Test("A switch from the wheel sensor to GPS isn't mistaken for a spike")
    func sourceSwitchIsNotASpike() async {
        let (store, now) = makeGatedStore(source: .bleWheel)
        for _ in 0..<3 { await wheel(store, now, 10) }
        // GPS behind the sensor is a silent shadow: neither shown nor judged.
        await fix(store, now, 12)
        #expect(store.state.maxSpeedMPS == 10)
        // The fallback shows that fix, 2 m/s over the sensor's last reading, and it counts (#381).
        await store.send(.speed(.bleConnectionChanged(.disconnected)))
        #expect(store.state.speed.activeSpeedSource == .gps)
        #expect(store.state.maxSpeedMPS == 12)
        await fix(store, now, 12.5)
        #expect(store.state.maxSpeedMPS == 12.5)
    }
}

// MARK: - State machine

@MainActor
@Suite("ActiveRideFeature — state machine")
struct ActiveRideFeatureStateMachineTests {

    private func makeStore(
        recordingState: RideRecordingState = .idle
    ) -> TestStoreOf<ActiveRideFeature> {
        TestStore(
            initialState: ActiveRideFeature.State(recordingState: recordingState)
        ) {
            ActiveRideFeature()
        } withDependencies: {
            $0.continuousClock = TestClock()
            $0.date = .constant(testDate)
            $0.uuid = .incrementing
            $0.hapticsClient = .testValue
            $0.variaRadarClient = .testValue
            $0.bleHRClient = .testValue
            $0.locationClient = .testValue
        }
    }

    /// Quarantines `AppPreferences` in its own in-memory storage, the same way
    /// `ActiveRideFeatureHeartRateTests` quarantines `RiderProfile` — otherwise
    /// `state.preferences.isAutoPauseEnabled` would read whatever
    /// `app-preferences.json` happens to exist on the machine running the suite.
    /// Needed only by tests that push `zeroSpeedSeconds` far enough for auto-pause
    /// (#102) to interact with what the test is actually isolating.
    ///
    /// `state` is an autoclosure, evaluated *inside* the dependency scope below —
    /// otherwise `ActiveRideFeature.State`'s `@Shared(.appPreferences)` would
    /// resolve against the ambient live storage before this function ever runs.
    private func makeStore(
        state: @autoclosure () -> ActiveRideFeature.State,
        isAutoPauseEnabled: Bool
    ) -> TestStoreOf<ActiveRideFeature> {
        let storage = FileStorage.inMemory
        return withDependencies {
            $0.defaultFileStorage = storage
        } operation: {
            @Shared(.appPreferences) var preferences
            $preferences.withLock { $0.isAutoPauseEnabled = isAutoPauseEnabled }
            return TestStore(initialState: state()) {
                ActiveRideFeature()
            } withDependencies: {
                $0.continuousClock = TestClock()
                $0.date = .constant(testDate)
                $0.hapticsClient = .testValue
                $0.variaRadarClient = .testValue
                $0.bleHRClient = .testValue
                $0.locationClient = .testValue
                $0.defaultFileStorage = storage
            }
        }
    }

    @Test("Initial state is idle")
    func initialStateIsIdle() async {
        let store = makeStore()
        #expect(store.state.recordingState == .idle)
    }

    /// The `idle → active` edge. `.task` merges seven long-lived effects (timer, HR,
    /// radar, location); `.testValue` clients hand back immediately-finishing streams
    /// and `TestClock` never advances, so nothing is emitted. Exhaustivity is off
    /// because the two `.send` child actions fire without being individually asserted.
    @Test("task transitions idle to active")
    func taskTransitionsIdleToActive() async {
        let store = makeStore(recordingState: .idle)
        store.exhaustivity = .off

        await store.send(.task) {
            $0.recordingState = .active
        }
        #expect(store.state.recordingState == .active)

        // The 1 Hz timer effect never completes on its own and `.task` returns no
        // cancellation ID, so in-flight effects must be dropped explicitly or the
        // TestStore fails on teardown.
        await store.skipInFlightEffects(strict: false)
    }

    /// #344: S05.1 writes the `Ride` row before the ride starts and hands over its id, so `.task`
    /// must record under that id and write no row of its own. The creation itself is
    /// `StartSheetFeatureTests`' (`startRideEmitsDelegate`, `startRideCarriesTheRoute`).
    @Test("task starts the ride on the id S05.1 wrote, and creates no Ride of its own")
    func taskKeepsTheHandedRideId() async {
        let rideId = UUID(7)
        let creates = LockIsolated(0)
        let store = TestStore(
            initialState: ActiveRideFeature.State(rideId: rideId, route: RouteSummary.previewRoutes[1].reference)
        ) {
            ActiveRideFeature()
        } withDependencies: {
            $0.continuousClock = TestClock()
            $0.date = .constant(testDate)
            $0.hapticsClient = .testValue
            $0.variaRadarClient = .testValue
            $0.bleHRClient = .testValue
            $0.locationClient = .testValue
            $0.persistenceClient = .mock(onCreateRide: { _, _, _ in creates.withValue { $0 += 1 } })
        }
        store.exhaustivity = .off

        await store.send(.task) {
            $0.recordingState = .active
        }
        #expect(store.state.rideId == rideId)

        await store.skipInFlightEffects(strict: false)
        #expect(creates.value == 0)
    }

    /// #197: the route a ride starts on is loaded into navigation by `.task` — fresh or resumed,
    /// since a resumed ride's route comes back through `State(resuming:)`.
    @Test("task loads the ride's route into navigation")
    func taskLoadsTheRideRoute() async throws {
        let route = RouteSummary.previewRoutes[1].reference
        let detail = RouteDetail(
            summary: .empty, coordinates: RouteFixtures.path(legs: [(0, 300), (90, 300)]), cuePoints: []
        )
        let store = TestStore(
            initialState: ActiveRideFeature.State(route: route)
        ) {
            ActiveRideFeature()
        } withDependencies: {
            $0.continuousClock = TestClock()
            $0.date = .constant(testDate)
            $0.uuid = .incrementing
            $0.hapticsClient = .testValue
            $0.variaRadarClient = .testValue
            $0.bleHRClient = .testValue
            $0.locationClient = .testValue
            $0.persistenceClient = .mock(routeDetails: [route.id: detail])
        }
        store.exhaustivity = .off

        await store.send(.task)
        await store.receive(\.navigation.routeLoaded) {
            $0.navigation.activeRoute = NavigationRoute(detail: detail)
        }

        await store.skipInFlightEffects(strict: false)
    }

    /// #197: what a relaunch mid-route reads back. Awaited for the same reason as
    /// `taskCreatesRide`.
    @Test("a checkpoint carries the route, how far along it the ride has got, and whether it has finished")
    func checkpointCarriesTheRouteAndProgress() async throws {
        let route = RouteSummary.previewRoutes[1].reference
        let (written, write) = AsyncStream<RideSummaryUpdate>.makeStream()
        var state = ActiveRideFeature.State(route: route, recordingState: .active)
        state.navigation.progressMeters = 1_234
        state.navigation.isRouteComplete = true
        let store = TestStore(initialState: state) {
            ActiveRideFeature()
        } withDependencies: {
            $0.continuousClock = TestClock()
            $0.date = .constant(testDate)
            $0.hapticsClient = .testValue
            $0.variaRadarClient = .testValue
            $0.bleHRClient = .testValue
            $0.locationClient = .testValue
            $0.persistenceClient = .mock(onUpdateRideSummary: { write.yield($0) })
        }
        store.exhaustivity = .off

        await store.send(.pauseTapped)
        var updates = written.makeAsyncIterator()
        let next = await updates.next()
        let update = try #require(next)
        #expect(update.route == route)
        #expect(update.routeProgressMeters == 1_234)
        #expect(update.isRouteComplete)

        await store.skipInFlightEffects(strict: false)
    }

    /// #340: what a relaunch reads back into W5's detail sheet. Same write path as the
    /// 30-tick checkpoint (`makeRideSummaryUpdate`), reached through a pause as above.
    @Test("a checkpoint carries the cadence zone and coasting tallies")
    func checkpointCarriesCadenceTallies() async throws {
        let (written, write) = AsyncStream<RideSummaryUpdate>.makeStream()
        var state = ActiveRideFeature.State(recordingState: .active)
        state.cadence.secondsByRPM = [78: 18, 90: 240]
        state.cadence.coastingSeconds = 33
        let store = TestStore(initialState: state) {
            ActiveRideFeature()
        } withDependencies: {
            $0.continuousClock = TestClock()
            $0.date = .constant(testDate)
            $0.hapticsClient = .testValue
            $0.variaRadarClient = .testValue
            $0.bleHRClient = .testValue
            $0.locationClient = .testValue
            $0.persistenceClient = .mock(onUpdateRideSummary: { write.yield($0) })
        }
        store.exhaustivity = .off

        await store.send(.pauseTapped)
        var updates = written.makeAsyncIterator()
        let next = await updates.next()
        let update = try #require(next)
        #expect(update.cadenceSecondsByRPM == [78: 18, 90: 240])
        #expect(update.cadenceCoastingSeconds == 33)

        await store.skipInFlightEffects(strict: false)
    }

    // MARK: - State(resuming:) (#175)

    @Test("State(resuming:) seeds cumulative aggregates from a persisted snapshot, weighted by the real sample counts")
    func stateResumingSeedsAggregates() {
        let rideId = UUID()
        // Realistic, unequal sample counts (#175 review) — proves the seeded
        // sum/count pair reconstructs the true prior weight, not a fabricated
        // single-sample average that would let one post-resume reading collapse
        // a long ride's running average toward itself. Speed is the exception: its
        // average is distance over moving seconds (#381), so 720 m over 120 s is 6 m/s.
        let summary = RideSummaryUpdate(
            rideId: rideId,
            recordingState: .active,
            durationSeconds: 145,
            distanceMeters: 720,
            averageSpeedMPS: 6.0,
            maxSpeedMPS: 12.0,
            averageHeartRateBPM: 140,
            maxHeartRateBPM: 172,
            averageCadenceRPM: 78,
            maxCadenceRPM: 105,
            vehiclePassCount: 2,
            speedSampleCount: 120,
            hrSampleCount: 90,
            cadenceSampleCount: 60,
            cadenceSecondsByRPM: [65: 12, 90: 40, 120: 3],
            cadenceCoastingSeconds: 25
        )

        let state = ActiveRideFeature.State(resuming: summary)

        #expect(state.rideId == rideId)
        #expect(state.recordingState == .active)
        #expect(state.elapsedSeconds == 145)
        #expect(state.distanceMeters == 720)
        #expect(state.maxSpeedMPS == 12.0)
        #expect(state.speedSampleCount == 120)
        #expect(state.averageSpeedMPS == 6.0)
        #expect(state.maxHeartRateBPM == 172)
        #expect(state.hrSampleCount == 90)
        #expect(state.hrSampleSum == 140 * 90)
        #expect(state.cadence.maxCadenceRPM == 105)
        #expect(state.cadence.pedalingSampleCount == 60)
        #expect(state.cadence.cadenceSum == 78 * 60)
        #expect(state.cadence.averageCadenceRPM == 78)
        // W5's zone and coasting tallies (#340), so the detail sheet still covers the whole ride.
        #expect(state.cadence.secondsByRPM == [65: 12, 90: 40, 120: 3])
        #expect(state.cadence.zoneSeconds == [.zone1: 12, .zone3: 40, .zone5: 3])
        #expect(state.cadence.coastingSeconds == 25)
        #expect(state.vehiclePassCount == 2)
    }

    @Test("State(resuming:) leaves every sample-averaged field at zero when the persisted ride never had a sample")
    func stateResumingLeavesUnsampledAveragesAtZero() {
        let summary = RideSummaryUpdate(
            rideId: UUID(),
            recordingState: .active,
            durationSeconds: 10,
            distanceMeters: 20,
            averageSpeedMPS: 0,
            maxSpeedMPS: 0,
            averageHeartRateBPM: nil,
            maxHeartRateBPM: nil,
            averageCadenceRPM: nil,
            maxCadenceRPM: nil,
            vehiclePassCount: nil
            // speedSampleCount/hrSampleCount/cadenceSampleCount default to 0.
        )

        let state = ActiveRideFeature.State(resuming: summary)

        #expect(state.speedSampleCount == 0)
        #expect(state.averageSpeedMPS == 0)
        #expect(state.hrSampleCount == 0)
        #expect(state.hrSampleSum == 0)
        #expect(state.maxHeartRateBPM == 0)
        #expect(state.cadence.pedalingSampleCount == 0)
        #expect(state.cadence.cadenceSum == 0)
        #expect(state.cadence.maxCadenceRPM == 0)
        #expect(state.cadence.secondsByRPM.isEmpty)
        #expect(state.cadence.coastingSeconds == 0)
        // No radar before the kill means still no radar, not a measured 0 (#285).
        #expect(state.vehiclePassCount == nil)
    }

    @Test("a resumed ride keeps adding to its restored cadence zone and coasting tallies (#340)")
    func resumedRideAddsToRestoredCadenceTallies() async {
        let summary = RideSummaryUpdate(
            rideId: UUID(), recordingState: .active,
            durationSeconds: 600, distanceMeters: 4_000, averageSpeedMPS: 6.5, maxSpeedMPS: 11,
            averageCadenceRPM: 88, maxCadenceRPM: 104, cadenceSampleCount: 500,
            cadenceSecondsByRPM: [65: 30, 90: 400], cadenceCoastingSeconds: 70
        )
        let clock = LockIsolated(testDate)
        let store = TestStore(initialState: ActiveRideFeature.State(resuming: summary)) {
            ActiveRideFeature()
        } withDependencies: {
            $0.date = DateGenerator { clock.value }
            // Each reading arms cadence's stale-data watchdog (#456); never advanced here.
            $0.continuousClock = TestClock()
            $0.bleCSCClient = .testValue
        }
        store.exhaustivity = .off

        await store.send(.cadence(.cadenceReceived(90)))    // zone 3
        clock.withValue { $0 = $0.addingTimeInterval(2) }
        await store.send(.cadence(.cadenceReceived(0)))     // credits 2s to 90 rpm
        clock.withValue { $0 = $0.addingTimeInterval(3) }
        await store.send(.cadence(.cadenceReceived(60)))    // credits 3s to coasting

        // Added to the restored totals, not counted from zero beside them.
        #expect(store.state.cadence.secondsByRPM == [65: 30, 90: 402])
        #expect(store.state.cadence.coastingSeconds == 73)
    }

    @Test("State(resuming:) preserves .paused, doesn't force .active")
    func stateResumingPreservesPaused() {
        let summary = RideSummaryUpdate(
            rideId: UUID(), recordingState: .paused,
            durationSeconds: 60, distanceMeters: 100, averageSpeedMPS: 3, maxSpeedMPS: 5
        )

        let state = ActiveRideFeature.State(resuming: summary)

        #expect(state.recordingState == .paused)
    }

    @Test("State(resuming:) restores the route, how far along it the ride had got (#197), and whether it had finished (#406)")
    func stateResumingRestoresTheRoute() {
        let route = RouteSummary.previewRoutes[1].reference
        let summary = RideSummaryUpdate(
            rideId: UUID(), recordingState: .active,
            durationSeconds: 60, distanceMeters: 500, averageSpeedMPS: 8, maxSpeedMPS: 10,
            route: route, routeProgressMeters: 1_234, isRouteComplete: true
        )

        let state = ActiveRideFeature.State(resuming: summary)

        #expect(state.route == route)
        #expect(state.navigation.progressMeters == 1_234)
        #expect(state.navigation.isRouteComplete)
        // Loaded by `.task`, as for a fresh ride, not seeded here.
        #expect(state.navigation.activeRoute == nil)
    }

    @Test("State(resuming:) restores isAutoPaused and zeroSpeedSeconds from the persisted snapshot")
    func stateResumingRestoresAutoPauseState() {
        let summary = RideSummaryUpdate(
            rideId: UUID(), recordingState: .paused,
            durationSeconds: 60, distanceMeters: 100, averageSpeedMPS: 0, maxSpeedMPS: 5,
            isAutoPaused: true, zeroSpeedSeconds: 8
        )

        let state = ActiveRideFeature.State(resuming: summary)

        #expect(state.recordingState == .paused)
        #expect(state.isAutoPaused == true)
        #expect(state.zeroSpeedSeconds == 8)
    }

    @Test("task on a resumed state does not call createRide and preserves rideId")
    func taskOnResumedStateSkipsCreateRide() async {
        let rideId = UUID()
        let created = LockIsolated<(UUID, Date, RouteReference?)?>(nil)
        let summary = RideSummaryUpdate(
            rideId: rideId, recordingState: .active,
            durationSeconds: 60, distanceMeters: 100, averageSpeedMPS: 3, maxSpeedMPS: 5
        )
        let store = TestStore(
            initialState: ActiveRideFeature.State(resuming: summary)
        ) {
            ActiveRideFeature()
        } withDependencies: {
            $0.continuousClock = TestClock()
            $0.date = .constant(testDate)
            $0.uuid = .incrementing
            $0.hapticsClient = .testValue
            $0.variaRadarClient = .testValue
            $0.bleHRClient = .testValue
            $0.locationClient = .testValue
            $0.persistenceClient = .mock(onCreateRide: { created.setValue(($0, $1, $2)) })
        }
        store.exhaustivity = .off

        await store.send(.task)
        #expect(store.state.rideId == rideId)
        #expect(store.state.recordingState == .active)
        #expect(created.value == nil)

        await store.skipInFlightEffects(strict: false)
    }

    @Test("task on a resumed .paused state does not start the track recorder")
    func taskOnResumedPausedStateSkipsStartRecording() async {
        let summary = RideSummaryUpdate(
            rideId: UUID(), recordingState: .paused,
            durationSeconds: 60, distanceMeters: 100, averageSpeedMPS: 0, maxSpeedMPS: 5
        )
        let store = TestStore(
            initialState: ActiveRideFeature.State(resuming: summary)
        ) {
            ActiveRideFeature()
        } withDependencies: {
            $0.continuousClock = TestClock()
            $0.date = .constant(testDate)
            $0.uuid = .incrementing
            $0.hapticsClient = .testValue
            $0.variaRadarClient = .testValue
            $0.bleHRClient = .testValue
            $0.locationClient = .testValue
            $0.persistenceClient = .testValue
        }
        store.exhaustivity = .off

        await store.send(.task)
        // Sending .trackRecorder(.startRecording) here would desync
        // trackRecorder.isRecording from recordingState == .paused (#175 review).
        #expect(store.state.trackRecorder.isRecording == false)

        await store.skipInFlightEffects(strict: false)
    }

    /// The other half of the test above: `.task` leaves the recorder off for a ride that comes
    /// back paused, so the auto-resume is what has to turn it on. It didn't, and every tick
    /// after it was dropped by the recorder's own `isRecording` guard (#392).
    @Test("A resumed auto-paused ride records track points once motion resumes it")
    func resumedAutoPausedRideRecordsAfterAutoResume() async {
        let summary = RideSummaryUpdate(
            rideId: UUID(), recordingState: .paused,
            durationSeconds: 60, distanceMeters: 100, averageSpeedMPS: 0, maxSpeedMPS: 5,
            isAutoPaused: true, zeroSpeedSeconds: ActiveRideFeature.autoPauseZeroSpeedSeconds
        )
        let store = TestStore(
            initialState: ActiveRideFeature.State(resuming: summary)
        ) {
            ActiveRideFeature()
        } withDependencies: {
            $0.continuousClock = TestClock()
            $0.date = .constant(testDate)
            $0.uuid = .incrementing
            $0.hapticsClient = .testValue
            $0.variaRadarClient = .testValue
            $0.bleHRClient = .testValue
            $0.locationClient = .testValue
            $0.persistenceClient = .testValue
        }
        store.exhaustivity = .off

        await store.send(.task)
        await store.send(.locationUpdated(LocationUpdate(
            coordinate: Coordinate(latitude: 37.0, longitude: -122.0), altitude: 10,
            speed: ActiveRideFeature.movingSpeedMPS, horizontalAccuracy: 5,
            heading: 90, timestamp: testDate
        )))
        await store.receive(\.speed.gpsSpeedReceived)
        #expect(store.state.recordingState == .active)
        await store.receive(\.trackRecorder.resumeRecording)
        #expect(store.state.trackRecorder.isRecording)

        await store.send(.elapsedTick)
        await store.skipInFlightEffects(strict: false)

        let recorded = await store.dependencies.rideDataBuffer.drainForFlush()
        #expect(recorded.count == 1)
        // A segment past the one the ride was killed in, so the track doesn't join across the pause (#263).
        #expect(recorded.first?.segmentIndex == summary.trackSegmentIndex + 1)
    }

    @Test("pauseTapped only transitions from active")
    func pauseOnlyFromActive() async {
        let store = makeStore(recordingState: .active)
        await store.send(.pauseTapped) {
            $0.recordingState = .paused
            $0.pausedAt = testDate
            $0.pauses = [RidePause(startedAt: testDate, endedAt: nil, isAuto: false)]
        }
        await store.receive(\.trackRecorder.pauseRecording)
        await store.receive(\.calibration.suspensionChanged) {
            $0.calibration.isSuspended = true
        }
    }

    @Test("pauseTapped persists the paused recordingState")
    func pauseTappedPersistsPausedState() async {
        let updatedSummary = LockIsolated<RideSummaryUpdate?>(nil)
        let rideId = UUID()
        let store = TestStore(
            initialState: ActiveRideFeature.State(rideId: rideId, recordingState: .active, distanceMeters: 250)
        ) {
            ActiveRideFeature()
        } withDependencies: {
            $0.continuousClock = TestClock()
            $0.date = .constant(testDate)
            $0.hapticsClient = .testValue
            $0.variaRadarClient = .testValue
            $0.bleHRClient = .testValue
            $0.locationClient = .testValue
            $0.persistenceClient = .mock(onUpdateRideSummary: { updatedSummary.setValue($0) })
        }
        await store.send(.pauseTapped) {
            $0.recordingState = .paused
            $0.pausedAt = testDate
            $0.pauses = [RidePause(startedAt: testDate, endedAt: nil, isAuto: false)]
        }
        await store.receive(\.trackRecorder.pauseRecording)
        await store.receive(\.calibration.suspensionChanged) {
            $0.calibration.isSuspended = true
        }
        #expect(updatedSummary.value?.rideId == rideId)
        #expect(updatedSummary.value?.recordingState == .paused)
        #expect(updatedSummary.value?.distanceMeters == 250)
    }

    @Test("pauseTapped ignored when idle")
    func pauseIgnoredWhenIdle() async {
        let store = makeStore(recordingState: .idle)
        await store.send(.pauseTapped)
    }

    @Test("pauseTapped ignored when already paused")
    func pauseIgnoredWhenPaused() async {
        let store = makeStore(recordingState: .paused)
        await store.send(.pauseTapped)
    }

    @Test("resumeTapped only transitions from paused")
    func resumeOnlyFromPaused() async {
        let store = makeStore(recordingState: .paused)
        await store.send(.resumeTapped) {
            $0.recordingState = .active
            $0.cadence.isRecording = true
            $0.sensorHealth.isRecording = true
            // A resume opens a new track segment, so the map and the export break the
            // line where the rider stopped instead of drawing across it (#263).
            $0.trackSegmentIndex = 1
            // The backstops wait from the resume (#624 review).
            $0.lastRecordablePositionAt = testDate
            $0.trackSegments.append([])
        }
        await store.receive(\.trackRecorder.resumeRecording) {
            $0.trackRecorder.isRecording = true
        }
        // A store built directly at .paused never ran the .idle → .active transition,
        // so the child is still on its unsuspended default and this lands as a no-op.
        await store.receive(\.calibration.suspensionChanged)
    }

    @Test("resumeTapped persists the active recordingState")
    func resumeTappedPersistsActiveState() async {
        let updatedSummary = LockIsolated<RideSummaryUpdate?>(nil)
        let rideId = UUID()
        let store = TestStore(
            initialState: ActiveRideFeature.State(rideId: rideId, recordingState: .paused)
        ) {
            ActiveRideFeature()
        } withDependencies: {
            $0.continuousClock = TestClock()
            // Resume closes the open pause at this time (#537).
            $0.date = .constant(testDate)
            $0.hapticsClient = .testValue
            $0.variaRadarClient = .testValue
            $0.bleHRClient = .testValue
            $0.locationClient = .testValue
            $0.persistenceClient = .mock(onUpdateRideSummary: { updatedSummary.setValue($0) })
        }
        await store.send(.resumeTapped) {
            $0.recordingState = .active
            $0.cadence.isRecording = true
            $0.sensorHealth.isRecording = true
            // A resume opens a new track segment, so the map and the export break the
            // line where the rider stopped instead of drawing across it (#263).
            $0.trackSegmentIndex = 1
            // The backstops wait from the resume (#624 review).
            $0.lastRecordablePositionAt = testDate
            $0.trackSegments.append([])
        }
        await store.receive(\.trackRecorder.resumeRecording) {
            $0.trackRecorder.isRecording = true
        }
        await store.receive(\.calibration.suspensionChanged)
        #expect(updatedSummary.value?.rideId == rideId)
        #expect(updatedSummary.value?.recordingState == .active)
    }

    /// #379: cadence Avg/Max count only while `cadence.isRecording`, a mirror of
    /// `recordingState` that is synced on transition. A fresh ride must reach it through
    /// its own `.idle` → `.active`; a store built straight at `.active` never does.
    @Test("A fresh ride's start counts its cadence readings toward the average")
    func freshRideCountsCadence() async {
        let store = TestStore(initialState: ActiveRideFeature.State(recordingState: .idle)) {
            ActiveRideFeature()
        } withDependencies: {
            $0.continuousClock = TestClock()
            $0.date = .constant(testDate)
            $0.uuid = .incrementing
            $0.hapticsClient = .testValue
            $0.variaRadarClient = .testValue
            $0.bleHRClient = .testValue
            $0.locationClient = .testValue
            $0.persistenceClient = .mock()
        }
        store.exhaustivity = .off

        await store.startFreshRide()
        #expect(store.state.recordingState == .active)
        #expect(store.state.cadence.isRecording)

        await store.send(.cadence(.cadenceReceived(88)))
        #expect(store.state.cadence.pedalingSampleCount == 1)
        #expect(store.state.cadence.maxCadenceRPM == 88)

        await store.skipInFlightEffects(strict: false)
    }

    @Test("Pause and resume drive the cadence tally's recording flag")
    func recordingStateDrivesCadenceRecording() async {
        let store = makeStore(recordingState: .paused)
        store.exhaustivity = .off

        await store.send(.resumeTapped)
        #expect(store.state.cadence.isRecording)

        await store.send(.pauseTapped)
        #expect(!store.state.cadence.isRecording)
    }

    @Test("resumeTapped ignored when active")
    func resumeIgnoredWhenActive() async {
        let store = makeStore(recordingState: .active)
        await store.send(.resumeTapped)
    }

    @Test("finishTapped presents alert when paused")
    func finishPresentsAlert() async {
        let store = makeStore(recordingState: .paused)
        await store.send(.finishTapped) {
            $0.finishAlert = AlertState {
                TextState("Finish Ride")
            } actions: {
                ButtonState(role: .destructive, action: .confirmFinish) {
                    TextState("Finish")
                }
                ButtonState(role: .cancel) {
                    TextState("Cancel")
                }
            }
        }
    }

    @Test("finishTapped ignored when active")
    func finishIgnoredWhenActive() async {
        let store = makeStore(recordingState: .active)
        await store.send(.finishTapped)
    }

    @Test("finishConfirmed transitions to ended and disconnects sensors")
    func finishConfirmedEndsRide() async {
        let disconnectCalled = LockIsolated(false)
        let disconnectedSensors = LockIsolated<Set<String>>([])
        let finalizedRide = LockIsolated<(UUID, Date, RideSummaryUpdate, URL?)?>(nil)
        let rideId = UUID()
        let store = TestStore(
            initialState: ActiveRideFeature.State(rideId: rideId, recordingState: .paused, distanceMeters: 500)
        ) {
            RideEndHost()
        } withDependencies: {
            $0.continuousClock = TestClock()
            $0.date = .constant(testDate)
            $0.hapticsClient = .testValue
            $0.variaRadarClient = .testValue
            $0.variaRadarClient.disconnect = { disconnectedSensors.withValue { _ = $0.insert("radar") } }
            $0.bleHRClient = .testValue
            $0.bleHRClient.disconnect = { disconnectedSensors.withValue { _ = $0.insert("hr") } }
            // Left connected, a sleeping speed/cadence sensor runs the reconnect ladder
            // in the background after the ride is over (#417).
            $0.bleCSCClient = .testValue
            $0.bleCSCClient.disconnect = { disconnectedSensors.withValue { _ = $0.insert("csc") } }
            $0.permissionsClient = .mock(initial: [.locationWhenInUse: .granted])
            $0.locationClient = LocationClient(
                startUpdates: { AsyncStream { $0.finish() } },
                stopUpdates: { disconnectCalled.setValue(true) },
                currentCoordinate: { nil }
            )
            $0.persistenceClient = .mock(
                onFinalizeRide: { id, endedAt, summary, url, _ in finalizedRide.setValue((id, endedAt, summary, url)) }
            )
        }
        await store.send(.finishTapped) {
            $0.finishAlert = AlertState {
                TextState("Finish Ride")
            } actions: {
                ButtonState(role: .destructive, action: .confirmFinish) {
                    TextState("Finish")
                }
                ButtonState(role: .cancel) {
                    TextState("Cancel")
                }
            }
        }
        await store.send(.finishAlert(.presented(.confirmFinish))) {
            $0.recordingState = .ended
            $0.finishAlert = nil
        }
        await store.receive(\.delegate.finished)
        await store.finish()
        #expect(disconnectCalled.value == true)
        #expect(disconnectedSensors.value == ["hr", "radar", "csc"])
        #expect(finalizedRide.value?.0 == rideId)
        #expect(finalizedRide.value?.1 == testDate)
        #expect(finalizedRide.value?.2.rideId == rideId)
        #expect(finalizedRide.value?.2.distanceMeters == 500)
        #expect(finalizedRide.value?.2.recordingState == .ended)
        #expect(finalizedRide.value?.3 == nil)
    }

    // MARK: Finish stats (#460)

    /// Two minutes up a steady 0.5 m/s climb at 7 m/s with a strap: altitude, heart rate, and a
    /// track for the energy estimate.
    private static func climbTrack(_ rideId: UUID, altitude: Bool = true) -> [TrackPointDTO] {
        (0..<120).map { second in
            TrackPointDTO(
                rideId: rideId, timestamp: testDate.addingTimeInterval(Double(second)),
                latitude: 43.07 + Double(second) * 0.00006, longitude: -89.4,
                altitudeMeters: altitude ? 260 + Double(second) * 0.5 : nil,
                horizontalAccuracyMeters: 5, speedMPS: 7, speedSource: .gps,
                heartRateBPM: 150, heartRateSource: .bleHR
            )
        }
    }

    /// A paused ride as the live dashboard has it at the finish: the tracker fed the track's
    /// altitudes, W23's track, and Health's rider.
    private static func finishingState(_ rideId: UUID, altitude: Bool = true,
                                       energyRider: EnergyRiderStatus) -> ActiveRideFeature.State {
        var state = ActiveRideFeature.State(rideId: rideId, recordingState: .paused, distanceMeters: 840)
        state.elapsedSeconds = 120
        state.calorieTrack = climbTrack(rideId, altitude: altitude)
        for (second, point) in state.calorieTrack.enumerated() {
            guard let meters = point.altitudeMeters else { continue }
            state.elevation.record(altitude: meters, distanceMeters: Double(second) * 7, source: .barometric)
        }
        state.energyRider = energyRider
        return state
    }

    /// Finishes the ride and returns the summary `finalizeRide` was handed. The ride is owed its
    /// finish stats when that summary carried none, as `RidePersistenceActor` has it, and
    /// `backfilled` collects the rides whose stats the backfill then stored.
    private func finish(
        _ state: ActiveRideFeature.State, backfilled: LockIsolated<[UUID]> = LockIsolated([])
    ) async -> RideSummaryUpdate? {
        let finalized = LockIsolated<RideSummaryUpdate?>(nil)
        var persistenceClient = PersistenceClient.mock(
            onFinalizeRide: { _, _, summary, _, _ in finalized.setValue(summary) },
            onSaveRideFinishStats: { id, _ in backfilled.withValue { $0.append(id) } }
        )
        persistenceClient.fetchRidesOwedFinishStats = {
            guard let summary = finalized.value, summary.finish == nil else { return [] }
            return [OwedFinishStats(rideId: summary.rideId, startedAt: testDate,
                                    distanceMeters: summary.distanceMeters, movingSeconds: summary.durationSeconds)]
        }
        let store = TestStore(initialState: state) {
            RideEndHost()
        } withDependencies: {
            $0.continuousClock = TestClock()
            $0.date = .constant(testDate)
            $0.hapticsClient = .testValue
            $0.variaRadarClient = .testValue
            $0.bleHRClient = .testValue
            $0.permissionsClient = .mock(initial: [.locationWhenInUse: .granted])
            $0.locationClient = LocationClient(
                startUpdates: { AsyncStream { $0.finish() } }, stopUpdates: {}, currentCoordinate: { nil }
            )
            $0.persistenceClient = persistenceClient
        }
        store.exhaustivity = .off
        await store.send(.finishTapped)
        await store.send(.finishAlert(.presented(.confirmFinish)))
        await store.finish()
        return finalized.value
    }

    private static let rider = RideEnergy.Rider(kilograms: 75, age: 45, sex: .male)

    @Test("Finish stores the dashboard's ascent and descent and W23's estimate on the ride (#460)")
    func finishStoresLiveFinishStats() async throws {
        let rideId = UUID()
        let state = Self.finishingState(rideId, energyRider: .rider(Self.rider))
        let backfilled = LockIsolated<[UUID]>([])
        let finish = try #require(await finish(state, backfilled: backfilled)?.finish)

        // Stored with the finalize, so the backfill that follows finds it settled.
        #expect(backfilled.value.isEmpty)
        #expect(try #require(finish.ascentMeters) > 0)
        #expect(finish.ascentMeters == state.elevation.ascentMeters)
        #expect(finish.descentMeters == state.elevation.descentMeters)
        // W23's minute-tick arguments: the live track, the recording seconds, the distance.
        #expect(finish.activeKilocalories == RideEnergy.activeKilocalories(
            trackPoints: state.calorieTrack, movingSeconds: 120, distanceMeters: 840, rider: Self.rider
        ).kilocalories)
    }

    @Test("Finish with no altitude and no body mass stores nil for each, as a result rather than owed (#460)")
    func finishStoresNilFinishStats() async throws {
        let state = Self.finishingState(UUID(), altitude: false, energyRider: .noBodyMass)
        let finish = try #require(await finish(state)?.finish)
        #expect(finish == RideFinishStats(ascentMeters: nil, descentMeters: nil, activeKilocalories: nil))
    }

    @Test("Finish leaves the stats to the backfill while the live state doesn't cover the whole ride, and runs it (#460)",
          arguments: ["saved track pending", "saved track missing", "Health rider loading", "body mass read failed"])
    func finishWithPartialLiveStateIsOwed(_ gap: String) async {
        let rideId = UUID()
        var state = Self.finishingState(rideId, energyRider: .rider(Self.rider))
        switch gap {
        case "saved track pending": state.isSavedTrackPending = true
        case "saved track missing": state.isSavedTrackMissing = true
        case "body mass read failed":
            // As `.bodyMassReadFailed` then `.energyRiderFetched(nil)` leave it.
            state.energyRider = .noBodyMass
            state.isBodyMassReadFailed = true
        default: state.energyRider = .loading
        }
        let backfilled = LockIsolated<[UUID]>([])
        let summary = await finish(state, backfilled: backfilled)
        #expect(summary != nil)
        #expect(summary?.finish == nil)
        // Worked out from the saved track right after the finalize, not at some later launch.
        #expect(backfilled.value == [rideId])
    }

    @Test("Alert cancel does not change recording state")
    func alertCancelKeepsPaused() async {
        let store = makeStore(recordingState: .paused)
        await store.send(.finishTapped) {
            $0.finishAlert = AlertState {
                TextState("Finish Ride")
            } actions: {
                ButtonState(role: .destructive, action: .confirmFinish) {
                    TextState("Finish")
                }
                ButtonState(role: .cancel) {
                    TextState("Cancel")
                }
            }
        }
        await store.send(.finishAlert(.dismiss)) {
            $0.finishAlert = nil
        }
        #expect(store.state.recordingState == .paused)
    }

    /// PRD §8.8: auto-end after 5 minutes at zero speed. Seeded one tick below the
    /// threshold rather than ticking up to it — the counter arithmetic is covered by
    /// the timer suite, so looping here would only make the test slow. Auto-pause
    /// (#102) is disabled so this test isolates auto-end — otherwise the same
    /// zero-speed counter would trip auto-pause first, long before 300s.
    @Test("Auto-end triggers on the tick that reaches the zero-speed threshold")
    func autoEndTriggersAtThreshold() async {
        let threshold = ActiveRideFeature.autoEndZeroSpeedSeconds
        let store = makeStore(
            state: ActiveRideFeature.State(
                recordingState: .active,
                zeroSpeedSeconds: threshold - 1
            ),
            isAutoPauseEnabled: false
        )

        await store.send(.elapsedTick) {
            $0.elapsedSeconds = 1
            $0.zeroSpeedSeconds = threshold
        }
        await store.receive(.autoEndTriggered) {
            $0.recordingState = .paused
            $0.pausedAt = testDate
            $0.pauses = [RidePause(startedAt: testDate, endedAt: nil, isAuto: false)]
        }
        // .autoEndTriggered's own effects (the pause, then .finishTapped) are merged ahead of
        // the suspension notice that `onChange` appends for the same state change.
        await store.receive(\.trackRecorder.pauseRecording)
        await store.receive(.finishTapped) {
            $0.finishAlert = AlertState {
                TextState("Finish Ride")
            } actions: {
                ButtonState(role: .destructive, action: .confirmFinish) {
                    TextState("Finish")
                }
                ButtonState(role: .cancel) {
                    TextState("Cancel")
                }
            }
        }
        await store.receive(\.calibration.suspensionChanged) {
            $0.calibration.isSuspended = true
        }
    }

    /// #700: a widget's detail sheet is the widget's own, so the Finish alert can't close it or
    /// show over it. Auto-end waits rather than pause the ride behind an alert nobody sees, and
    /// goes ahead on the first tick after the sheet closes.
    @Test("Auto-end waits for a widget's detail sheet to close")
    func autoEndWaitsForWidgetDetailSheet() async {
        let threshold = ActiveRideFeature.autoEndZeroSpeedSeconds
        // Built inside `makeStore`'s autoclosure, so its preferences are the quarantined ones.
        let store = makeStore(
            state: {
                var state = ActiveRideFeature.State(recordingState: .active, zeroSpeedSeconds: threshold - 1)
                state.isWidgetDetailPresented = true
                return state
            }(),
            isAutoPauseEnabled: false
        )

        await store.send(.elapsedTick) {
            $0.elapsedSeconds = 1
            $0.zeroSpeedSeconds = threshold
        }
        // Held: the ride stays active and no alert is raised.
        await store.receive(.autoEndTriggered)

        await store.send(.widgetDetailPresentationChanged(false)) {
            $0.isWidgetDetailPresented = false
        }
        await store.send(.elapsedTick) {
            $0.elapsedSeconds = 2
            $0.zeroSpeedSeconds = threshold + 1
        }
        await store.receive(.autoEndTriggered) {
            $0.recordingState = .paused
            $0.pausedAt = testDate
            $0.pauses = [RidePause(startedAt: testDate, endedAt: nil, isAuto: false)]
        }
        await store.receive(\.trackRecorder.pauseRecording)
        await store.receive(.finishTapped) {
            $0.finishAlert = AlertState {
                TextState("Finish Ride")
            } actions: {
                ButtonState(role: .destructive, action: .confirmFinish) {
                    TextState("Finish")
                }
                ButtonState(role: .cancel) {
                    TextState("Cancel")
                }
            }
        }
        await store.receive(\.calibration.suspensionChanged) {
            $0.calibration.isSuspended = true
        }
    }

    @Test("Auto-end does not trigger one tick below the threshold")
    func autoEndDoesNotTriggerBelowThreshold() async {
        let threshold = ActiveRideFeature.autoEndZeroSpeedSeconds
        let store = makeStore(
            state: ActiveRideFeature.State(
                recordingState: .active,
                zeroSpeedSeconds: threshold - 2
            ),
            isAutoPauseEnabled: false
        )

        // Reaches threshold - 1: no .autoEndTriggered follows, and an exhaustive
        // TestStore fails the test if one did.
        await store.send(.elapsedTick) {
            $0.elapsedSeconds = 1
            $0.zeroSpeedSeconds = threshold - 1
        }
    }

    @Test("Threshold matches the PRD's 5-minute rule")
    func autoEndThresholdIsFiveMinutes() {
        #expect(ActiveRideFeature.autoEndZeroSpeedSeconds == 300)
    }

    @Test("Zero-speed counter resets on non-zero speed")
    func zeroSpeedCounterResetsOnSpeed() async {
        let store = TestStore(
            initialState: ActiveRideFeature.State(
                recordingState: .active,
                zeroSpeedSeconds: 100
            )
        ) {
            ActiveRideFeature()
        } withDependencies: {
            $0.continuousClock = TestClock()
            $0.date = .constant(testDate)
            $0.hapticsClient = .testValue
            $0.variaRadarClient = .testValue
            $0.bleHRClient = .testValue
            $0.locationClient = .testValue
        }

        let update = LocationUpdate(
            coordinate: Coordinate(latitude: 43.0, longitude: -89.0),
            altitude: 280.0,
            speed: 8.0,
            speedAccuracy: 0.3,
            horizontalAccuracy: 5.0,
            heading: 0,
            timestamp: testDate
        )
        await store.send(.locationUpdated(update)) {
            $0.hasUnwrittenFix = true
            $0.coordinate = Coordinate(latitude: 43.0, longitude: -89.0)
            $0.sunsetFix = SunsetFix(coordinate: Coordinate(latitude: 43.0, longitude: -89.0), takenAt: testDate)
            $0.trackSegments = [[Coordinate(latitude: 43.0, longitude: -89.0)]]
            $0.altitudeResolver.gpsFix(altitude: 280.0, verticalAccuracy: nil)
            $0.horizontalAccuracy = 5.0
            $0.lastGPSFixAt = testDate
            $0.speedAccuracy = 0.3
            $0.isFixRecordable = true
            $0.heading = 0
        }
        await store.receive(.speed(.gpsSpeedReceived(8.0))) {
            // The ride's first reading: not a max (#540).
            $0.speed.speedMPS = 8.0
            $0.speed.activeSpeedSource = .gps
            $0.speed.latestGPSSpeedMPS = 8.0
            $0.speed.speedSamples = [SpeedSample(time: testDate, mps: 8.0)]
        }
        await store.receive(\.calibration.locationUpdated) {
            $0.calibration.isGPSUsable = true
            $0.calibration.lastFixTimestamp = update.timestamp
        }

        // The recorded point also joins W23's track (#465), and its id is a fresh `UUID()` no
        // expectation can name. So this one step skips that field, and the point is checked after.
        // Assignments, not appends: a non-exhaustive closure runs on the new state.
        store.exhaustivity = .off(showSkippedAssertions: false)
        await store.send(.elapsedTick) {
            $0.elapsedSeconds = 1
            $0.distanceMeters = 8.0
            $0.zeroSpeedSeconds = 0
            // Avg/Max speed are sampled here, not from the fix above (#381).
            $0.speedSampleCount = 1
            $0.averageSpeedSamples = [SpeedSample(time: testDate, mps: 8.0)]
            // The fix's altitude, sampled once a recorded second (#387).
            $0.altitudeSamples = [AltitudeSample(time: testDate, meters: 280.0)]
            $0.elevation.record(altitude: 280.0, distanceMeters: 8.0, source: .gps)
        }
        store.exhaustivity = .on
        #expect(store.state.calorieTrack.map(\.speedMPS) == [8.0])
        await store.receive(\.trackRecorder.timerTick)
    }

    @Test("Auto-end disabled skips trigger")
    func autoEndDisabledSkipsTrigger() async {
        let store = makeStore(
            state: ActiveRideFeature.State(
                recordingState: .active,
                zeroSpeedSeconds: ActiveRideFeature.autoEndZeroSpeedSeconds - 1,
                isAutoEndEnabled: false
            ),
            isAutoPauseEnabled: false
        )

        await store.send(.elapsedTick) {
            $0.elapsedSeconds = 1
            $0.zeroSpeedSeconds = ActiveRideFeature.autoEndZeroSpeedSeconds
        }
    }

    @Test("elapsedTick ignored when paused")
    func elapsedTickIgnoredWhenPaused() async {
        let store = makeStore(recordingState: .paused)
        await store.send(.elapsedTick)
    }

    @Test("elapsedTick ignored when idle")
    func elapsedTickIgnoredWhenIdle() async {
        let store = makeStore(recordingState: .idle)
        await store.send(.elapsedTick)
    }
}

// MARK: - Auto-pause

/// S12/#102: auto-pause fires at a much shorter zero-speed threshold than
/// auto-end, so a rider stopped at a light pauses rather than waiting five
/// minutes. Only a pause auto-pause itself triggered is eligible to auto-resume —
/// a manual Pause tap requires a manual Resume unless Resume When Moving is on (#267).
@MainActor
@Suite("ActiveRideFeature — auto-pause")
struct ActiveRideFeatureAutoPauseTests {

    /// Quarantines `AppPreferences` in its own in-memory storage — see the same
    /// helper on `ActiveRideFeatureStateMachineTests` for why this is necessary,
    /// and why `state` is an autoclosure.
    private func makeStore(
        state: @autoclosure () -> ActiveRideFeature.State,
        isAutoPauseEnabled: Bool = true,
        isResumeWhenMovingEnabled: Bool = false,
        clock: TestClock<Duration> = TestClock(),
        date: DateGenerator = .constant(testDate)
    ) -> TestStoreOf<ActiveRideFeature> {
        let storage = FileStorage.inMemory
        return withDependencies {
            $0.defaultFileStorage = storage
        } operation: {
            @Shared(.appPreferences) var preferences
            $preferences.withLock {
                $0.isAutoPauseEnabled = isAutoPauseEnabled
                $0.isResumeWhenMovingEnabled = isResumeWhenMovingEnabled
            }
            return TestStore(initialState: state()) {
                ActiveRideFeature()
            } withDependencies: {
                $0.continuousClock = clock
                $0.date = date
                $0.hapticsClient = .testValue
                $0.variaRadarClient = .testValue
                $0.bleHRClient = .testValue
                $0.locationClient = .testValue
                $0.defaultFileStorage = storage
            }
        }
    }

    /// A wall clock the test moves by hand, for the grace that times a manual pause (#504).
    private final class ManualDate: Sendable {
        let now = LockIsolated(testDate)
        var generator: DateGenerator { DateGenerator { [now] in now.value } }
        func advance(by seconds: TimeInterval) { now.withValue { $0.addTimeInterval(seconds) } }
    }

    /// Sends one GPS reading a second, `seconds` times, moving `date` along with them.
    private func ride(
        _ store: TestStoreOf<ActiveRideFeature>, at speedMPS: Double, for seconds: Int, date: ManualDate
    ) async {
        for _ in 0..<seconds {
            date.advance(by: 1)
            await store.send(.speed(.gpsSpeedReceived(speedMPS)))
        }
    }

    @Test("Auto-pause triggers on the tick that reaches the zero-speed threshold")
    func autoPauseTriggersAtThreshold() async {
        let threshold = ActiveRideFeature.autoPauseZeroSpeedSeconds
        let store = makeStore(
            state: ActiveRideFeature.State(recordingState: .active, zeroSpeedSeconds: threshold - 1)
        )

        await store.send(.elapsedTick) {
            $0.elapsedSeconds = 1
            $0.zeroSpeedSeconds = threshold
        }
        await store.receive(.autoPauseTriggered) {
            $0.recordingState = .paused
            $0.pausedAt = testDate
            $0.pauses = [RidePause(startedAt: testDate, endedAt: nil, isAuto: true)]
            $0.isAutoPaused = true
        }
        await store.receive(\.trackRecorder.pauseRecording)
        await store.receive(\.calibration.suspensionChanged) {
            $0.calibration.isSuspended = true
        }
    }

    @Test("A flapping wheel sensor's last zero hands over to GPS before auto-pause (#390)")
    func flappingSensorZeroDoesNotAutoPauseAMovingRide() async {
        let clock = TestClock()
        var state = ActiveRideFeature.State(recordingState: .active)
        state.speed = SpeedFeature.State(
            speedMPS: 0,
            activeSpeedSource: .bleWheel,
            connectionState: .active,
            latestGPSSpeedMPS: 0,
            pairedSensorName: "Wahoo SPEED"
        )
        let store = makeStore(state: state, clock: clock)
        store.exhaustivity = .off

        // Ride 2026-10-07, one entry a second from 19:02:49. The stopped rider's sensor
        // reads 0 until they pull away at :52; then its link drops every 1–5 s with no
        // readings, and GPS climbs to 6.9 m/s while the 0 is still on screen.
        typealias Second = (ble: Double?, link: BLECSCClient.ConnectionState?, gps: Double)
        let seconds: [Second] = [
            (0, nil, 0), (0, nil, 0), (0, nil, 0), (0, nil, 0.4),
            (nil, .reconnecting, 1.5), (nil, .active, 2.8), (nil, nil, 4.0),
            (nil, .reconnecting, 5.1), (nil, .active, 6.0), (nil, .reconnecting, 6.9),
            (nil, nil, 6.9), (nil, .active, 6.9), (nil, .reconnecting, 6.9), (nil, nil, 6.9),
        ]
        for second in seconds {
            if let ble = second.ble { await store.send(.speed(.bleSpeedReceived(ble))) }
            if let link = second.link { await store.send(.speed(.bleConnectionChanged(link))) }
            await store.send(.speed(.gpsSpeedReceived(second.gps)))
            await store.send(.elapsedTick)
            // `autoPauseTriggered` sets both; on the connection-driven timer, the 10th tick did.
            #expect(!store.state.isAutoPaused)
            #expect(store.state.recordingState == .active)
            await clock.advance(by: .seconds(1))
        }
        #expect(store.state.speed.activeSpeedSource == .gps)
        #expect(store.state.speed.speedMPS == 6.9)
    }

    @Test("Auto-pause checkpoints isAutoPaused and zeroSpeedSeconds immediately (#175)")
    func autoPauseTriggeredPersistsImmediately() async {
        // Unlike the periodic 30s checkpoint (which only fires while .active),
        // nothing else ever persists a .paused state reached via auto-pause —
        // without this immediate write, a kill before the next manual action
        // would resume from a stale .active snapshot (#175 review).
        let updatedSummary = LockIsolated<RideSummaryUpdate?>(nil)
        let threshold = ActiveRideFeature.autoPauseZeroSpeedSeconds
        let rideId = UUID()
        let storage = FileStorage.inMemory
        let store = withDependencies {
            $0.defaultFileStorage = storage
        } operation: {
            @Shared(.appPreferences) var preferences
            $preferences.withLock { $0.isAutoPauseEnabled = true }
            return TestStore(
                initialState: ActiveRideFeature.State(
                    rideId: rideId, recordingState: .active, zeroSpeedSeconds: threshold - 1
                )
            ) {
                ActiveRideFeature()
            } withDependencies: {
                $0.continuousClock = TestClock()
                $0.date = .constant(testDate)
                $0.hapticsClient = .testValue
                $0.variaRadarClient = .testValue
                $0.bleHRClient = .testValue
                $0.locationClient = .testValue
                $0.defaultFileStorage = storage
                $0.persistenceClient = .mock(onUpdateRideSummary: { updatedSummary.setValue($0) })
            }
        }

        await store.send(.elapsedTick) {
            $0.elapsedSeconds = 1
            $0.zeroSpeedSeconds = threshold
        }
        await store.receive(.autoPauseTriggered) {
            $0.recordingState = .paused
            $0.pausedAt = testDate
            $0.pauses = [RidePause(startedAt: testDate, endedAt: nil, isAuto: true)]
            $0.isAutoPaused = true
        }
        await store.receive(\.trackRecorder.pauseRecording)
        await store.receive(\.calibration.suspensionChanged) {
            $0.calibration.isSuspended = true
        }

        #expect(updatedSummary.value?.rideId == rideId)
        #expect(updatedSummary.value?.recordingState == .paused)
        #expect(updatedSummary.value?.isAutoPaused == true)
        #expect(updatedSummary.value?.zeroSpeedSeconds == threshold)
    }

    @Test("Auto-pause does not trigger one tick below the threshold")
    func autoPauseDoesNotTriggerBelowThreshold() async {
        let threshold = ActiveRideFeature.autoPauseZeroSpeedSeconds
        let store = makeStore(
            state: ActiveRideFeature.State(recordingState: .active, zeroSpeedSeconds: threshold - 2)
        )

        await store.send(.elapsedTick) {
            $0.elapsedSeconds = 1
            $0.zeroSpeedSeconds = threshold - 1
        }
    }

    @Test("Auto-pause disabled skips trigger")
    func autoPauseDisabledSkipsTrigger() async {
        let threshold = ActiveRideFeature.autoPauseZeroSpeedSeconds
        let store = makeStore(
            state: ActiveRideFeature.State(recordingState: .active, zeroSpeedSeconds: threshold - 1),
            isAutoPauseEnabled: false
        )

        await store.send(.elapsedTick) {
            $0.elapsedSeconds = 1
            $0.zeroSpeedSeconds = threshold
        }
    }

    /// Both thresholds are eligible on the same tick when a ride sits idle long
    /// enough; auto-pause is checked first, so it wins and auto-end's own 5-minute
    /// counter never gets the chance to run (it only advances from `.active`).
    @Test("Auto-pause preempts auto-end when both thresholds are reached together")
    func autoPausePreemptsAutoEnd() async {
        let store = makeStore(
            state: ActiveRideFeature.State(
                recordingState: .active,
                zeroSpeedSeconds: ActiveRideFeature.autoEndZeroSpeedSeconds - 1
            )
        )

        await store.send(.elapsedTick) {
            $0.elapsedSeconds = 1
            $0.zeroSpeedSeconds = ActiveRideFeature.autoEndZeroSpeedSeconds
        }
        await store.receive(.autoPauseTriggered) {
            $0.recordingState = .paused
            $0.pausedAt = testDate
            $0.pauses = [RidePause(startedAt: testDate, endedAt: nil, isAuto: true)]
            $0.isAutoPaused = true
        }
        await store.receive(\.trackRecorder.pauseRecording)
        await store.receive(\.calibration.suspensionChanged) {
            $0.calibration.isSuspended = true
        }
    }

    @Test("Motion resumes a ride that auto-pause itself paused, whatever Resume When Moving says",
          arguments: [false, true])
    func motionResumesAnAutoPausedRide(isResumeWhenMovingEnabled: Bool) async {
        let store = makeStore(
            state: ActiveRideFeature.State(
                recordingState: .paused,
                zeroSpeedSeconds: ActiveRideFeature.autoPauseZeroSpeedSeconds,
                isAutoPaused: true
            ),
            isResumeWhenMovingEnabled: isResumeWhenMovingEnabled
        )
        store.exhaustivity = .off

        await store.send(.speed(.gpsSpeedReceived(5.0)))

        #expect(store.state.recordingState == .active)
        #expect(store.state.isAutoPaused == false)
        #expect(store.state.zeroSpeedSeconds == 0)
    }

    /// The auto-pause checkpointed `isAutoPaused: true`; without a checkpoint here a kill in the
    /// next 30 s would bring a ride the rider is riding back paused.
    @Test("An auto-resume checkpoints the ride like a manual resume")
    func autoResumeCheckpoints() async {
        let updatedSummary = LockIsolated<RideSummaryUpdate?>(nil)
        let rideId = UUID()
        let store = TestStore(
            initialState: ActiveRideFeature.State(
                rideId: rideId, recordingState: .paused, isAutoPaused: true
            )
        ) {
            ActiveRideFeature()
        } withDependencies: {
            $0.continuousClock = TestClock()
            $0.date = .constant(testDate)
            $0.hapticsClient = .testValue
            $0.variaRadarClient = .testValue
            $0.bleHRClient = .testValue
            $0.locationClient = .testValue
            $0.persistenceClient = .mock(onUpdateRideSummary: { updatedSummary.setValue($0) })
        }
        store.exhaustivity = .off

        await store.send(.speed(.gpsSpeedReceived(ActiveRideFeature.movingSpeedMPS)))
        await store.receive(\.trackRecorder.resumeRecording)

        #expect(updatedSummary.value?.rideId == rideId)
        #expect(updatedSummary.value?.recordingState == .active)
        #expect(updatedSummary.value?.isAutoPaused == false)
        #expect(updatedSummary.value?.trackSegmentIndex == 1)
    }

    @Test("Motion does not resume a ride the rider paused manually")
    func motionDoesNotResumeAManuallyPausedRide() async {
        let store = makeStore(
            state: ActiveRideFeature.State(recordingState: .paused, isAutoPaused: false)
        )
        store.exhaustivity = .off

        await store.send(.speed(.gpsSpeedReceived(5.0)))

        #expect(store.state.recordingState == .paused)
        #expect(store.state.isAutoPaused == false)
    }

    /// With the preference off, even a stop and a ride-off leave a manual pause alone.
    @Test("Without Resume When Moving, a manual pause holds through a stop and a ride-off")
    func manualPauseHoldsWithoutThePreferenceAfterAStop() async {
        let store = makeStore(state: ActiveRideFeature.State(recordingState: .paused))
        store.exhaustivity = .off

        await store.send(.speed(.gpsSpeedReceived(0)))
        await store.send(.speed(.gpsSpeedReceived(5.0)))

        #expect(store.state.recordingState == .paused)
    }

    /// #267's case: the rider paused at the café and rode off without tapping Resume. Goes through
    /// the same `resume` as `.resumeTapped`, so the map breaks at the stop (#263).
    @Test("With Resume When Moving, a manual pause resumes once the rider stops and rides off")
    func resumeWhenMovingResumesAManualPause() async {
        let store = makeStore(
            state: ActiveRideFeature.State(recordingState: .paused),
            isResumeWhenMovingEnabled: true
        )
        store.exhaustivity = .off

        await store.send(.speed(.gpsSpeedReceived(0)))
        #expect(store.state.recordingState == .paused)
        #expect(store.state.hasStoppedWhilePaused)

        await store.send(.speed(.gpsSpeedReceived(ActiveRideFeature.movingSpeedMPS)))
        await store.receive(\.trackRecorder.resumeRecording)

        #expect(store.state.recordingState == .active)
        #expect(store.state.hasStoppedWhilePaused == false)
        #expect(store.state.trackSegmentIndex == 1)
        #expect(store.state.trackSegments.count == 2)
    }

    /// The reading after a Pause tapped while coasting is still above `movingSpeedMPS`. Without the
    /// stop in between, it would undo the pause a second after the tap. The clock never moves here,
    /// so `manualPauseGraceSeconds` (#504) never passes.
    @Test("With Resume When Moving, a Pause tapped while coasting holds, within the grace, until the ride has stopped")
    func pauseTappedWhileCoastingHolds() async {
        let store = makeStore(
            state: ActiveRideFeature.State(recordingState: .active),
            isResumeWhenMovingEnabled: true
        )
        store.exhaustivity = .off

        await store.send(.speed(.gpsSpeedReceived(3.0)))
        await store.send(.pauseTapped)
        await store.send(.speed(.gpsSpeedReceived(3.0)))
        await store.send(.speed(.gpsSpeedReceived(ActiveRideFeature.stationarySpeedMPS + 0.1)))
        #expect(store.state.recordingState == .paused)

        await store.send(.speed(.gpsSpeedReceived(ActiveRideFeature.stationarySpeedMPS)))
        await store.send(.speed(.gpsSpeedReceived(3.0)))
        #expect(store.state.recordingState == .active)
    }

    /// A negative GPS speed is an invalid fix and clears the displayed speed to nil. That says
    /// nothing about whether the rider stopped, so it must not count as the stop.
    @Test("An invalid GPS fix is not a stop")
    func invalidFixDoesNotCountAsAStop() async {
        let store = makeStore(
            state: ActiveRideFeature.State(recordingState: .paused),
            isResumeWhenMovingEnabled: true
        )
        store.exhaustivity = .off

        await store.send(.speed(.gpsSpeedReceived(-1)))
        await store.send(.speed(.gpsSpeedReceived(5.0)))

        #expect(store.state.hasStoppedWhilePaused == false)
        #expect(store.state.recordingState == .paused)
    }

    /// A rider at the Finish alert didn't forget to resume: walking the bike away from it must not
    /// restart the ride behind the alert. Cancel hands the pause back to Resume When Moving.
    @Test("With Resume When Moving, a pending Finish alert holds a manual pause")
    func finishAlertHoldsAManualPause() async {
        let store = makeStore(
            state: ActiveRideFeature.State(recordingState: .paused),
            isResumeWhenMovingEnabled: true
        )
        store.exhaustivity = .off

        await store.send(.speed(.gpsSpeedReceived(0)))
        await store.send(.finishTapped)
        await store.send(.speed(.gpsSpeedReceived(ActiveRideFeature.movingSpeedMPS)))
        #expect(store.state.recordingState == .paused)

        await store.send(.finishAlert(.dismiss))
        await store.send(.speed(.gpsSpeedReceived(ActiveRideFeature.movingSpeedMPS)))
        #expect(store.state.recordingState == .active)
    }

    /// #686: the same rule holds for a pause auto-pause made. Before it, walking the bike away from
    /// the alert resumed the ride behind it, and moving time and distance counted until a tap.
    @Test("A pending Finish alert holds an auto-pause on a moving wheel; Cancel hands it back")
    func finishAlertHoldsAnAutoPause() async {
        let store = makeStore(
            state: ActiveRideFeature.State(recordingState: .paused, isAutoPaused: true)
        )
        store.exhaustivity = .off

        await store.send(.finishTapped)
        await store.send(.speed(.bleSpeedReceived(ActiveRideFeature.movingSpeedMPS)))
        #expect(store.state.recordingState == .paused)
        #expect(store.state.isAutoPaused)
        #expect(store.state.finishAlert != nil)

        await store.send(.finishAlert(.dismiss))
        await store.send(.speed(.bleSpeedReceived(ActiveRideFeature.movingSpeedMPS)))
        #expect(store.state.recordingState == .active)
        await store.skipInFlightEffects(strict: false)
    }

    /// End Ride (#524) at a stop raises the same alert over an auto-paused ride.
    @Test("End Ride's Finish alert holds an auto-pause while the rider moves")
    func endRequestedAlertHoldsAnAutoPause() async {
        let store = makeStore(
            state: ActiveRideFeature.State(recordingState: .paused, isAutoPaused: true)
        )
        store.exhaustivity = .off

        await store.send(.endRequested)
        await store.send(.speed(.bleSpeedReceived(ActiveRideFeature.movingSpeedMPS)))

        #expect(store.state.recordingState == .paused)
        #expect(store.state.finishAlert != nil)
        await store.skipInFlightEffects(strict: false)
    }

    /// Ride 2026-10-30 (#504): a Pause at 3.2 m/s, and the rider rode on for 6.5 minutes with the
    /// ride paused, because a manual pause waited for a stop the rider never made.
    @Test("With Resume When Moving, a Pause tapped while riding resumes once the grace has passed")
    func pauseTappedWhileRidingResumesAfterTheGrace() async {
        let date = ManualDate()
        let store = makeStore(
            state: ActiveRideFeature.State(recordingState: .active),
            isResumeWhenMovingEnabled: true,
            date: date.generator
        )
        store.exhaustivity = .off
        let grace = Int(ActiveRideFeature.manualPauseGraceSeconds)

        await store.send(.speed(.gpsSpeedReceived(3.2)))
        await store.send(.pauseTapped)
        await ride(store, at: 3.2, for: grace - 1, date: date)
        #expect(store.state.recordingState == .paused)

        await ride(store, at: 3.2, for: 1, date: date)
        await store.receive(\.trackRecorder.resumeRecording)
        #expect(store.state.recordingState == .active)
        #expect(store.state.pausedAt == nil)
    }

    /// `pausedAt` isn't persisted: a ride brought back paused after a kill times its grace from the
    /// first `.speed` action the relaunched app sees. In the app that is `.task`'s `.startListening`;
    /// here it is a reading.
    @Test("With Resume When Moving, a ride restored paused times its grace from the first reading")
    func restoredPausedRideTimesTheGraceFromTheFirstReading() async {
        let date = ManualDate()
        let store = makeStore(
            state: ActiveRideFeature.State(recordingState: .paused),
            isResumeWhenMovingEnabled: true,
            date: date.generator
        )
        store.exhaustivity = .off
        let grace = Int(ActiveRideFeature.manualPauseGraceSeconds)

        await store.send(.speed(.gpsSpeedReceived(3.2)))
        #expect(store.state.pausedAt == testDate)
        await ride(store, at: 3.2, for: grace - 1, date: date)
        #expect(store.state.recordingState == .paused)

        await ride(store, at: 3.2, for: 1, date: date)
        #expect(store.state.recordingState == .active)
    }

    @Test("With Resume When Moving, a pending Finish alert holds a manual pause past the grace")
    func finishAlertHoldsPastTheGrace() async {
        let date = ManualDate()
        let store = makeStore(
            state: ActiveRideFeature.State(recordingState: .active),
            isResumeWhenMovingEnabled: true,
            date: date.generator
        )
        store.exhaustivity = .off

        await store.send(.pauseTapped)
        await store.send(.finishTapped)
        await ride(store, at: 3.2, for: Int(ActiveRideFeature.manualPauseGraceSeconds) * 4, date: date)

        #expect(store.state.recordingState == .paused)
    }

    @Test("Without Resume When Moving, a manual pause holds past the grace")
    func manualPauseHoldsPastTheGraceWithoutThePreference() async {
        let date = ManualDate()
        let store = makeStore(
            state: ActiveRideFeature.State(recordingState: .active),
            date: date.generator
        )
        store.exhaustivity = .off

        await store.send(.pauseTapped)
        await ride(store, at: 3.2, for: Int(ActiveRideFeature.manualPauseGraceSeconds) * 4, date: date)

        #expect(store.state.recordingState == .paused)
    }
}

@MainActor
@Suite("ActiveRideFeature — heart rate")
struct ActiveRideFeatureHeartRateTests {

    /// The fixed `@Dependency(\.date)` every store in this suite is built with.
    nonisolated private static let fixedNow = Date(timeIntervalSince1970: 1_800_000_000)

    /// Storage is quarantined per store because the zone now derives from the shared
    /// `RiderProfile` (#96) — without this the assertions would depend on whatever
    /// `rider-profile.json` happens to exist on the machine. The state is built
    /// inside the same scope as the seed, since `@SharedReader` resolves when the
    /// state is constructed.
    private func makeStore(
        profile: RiderProfile = RiderProfile(),
        healthKitClient: HealthKitClient = .testValue,
        _ state: @autoclosure () -> ActiveRideFeature.State
            = ActiveRideFeature.State(recordingState: .active)
    ) -> TestStoreOf<ActiveRideFeature> {
        let storage = FileStorage.inMemory
        return withDependencies {
            $0.defaultFileStorage = storage
        } operation: {
            @Shared(.riderProfile) var stored
            $stored.withLock { $0 = profile }
            return TestStore(initialState: state()) {
                ActiveRideFeature()
            } withDependencies: {
                $0.continuousClock = TestClock()
                $0.hapticsClient = .testValue
                $0.variaRadarClient = .testValue
                $0.bleHRClient = .testValue
                $0.locationClient = .testValue
                $0.healthKitClient = healthKitClient
                $0.date = .constant(Self.fixedNow)
                $0.uuid = .incrementing
                $0.defaultFileStorage = storage
            }
        }
    }

    @Test("heartRateUpdated stores bpm and derives the Karvonen zone")
    func heartRateUpdatesZone() async {
        let store = makeStore()
        // An empty profile resolves to maxHR 190 / restingHR 60 → HRR 130.
        // (150 − 60) / 130 = 0.692 → zone 2 (endurance, 60–70% HRR).
        await store.send(.heartRateUpdated(150)) {
            $0.heartRateBPM = 150
            $0.heartRateProvenance = .bleHR
            $0.hrZone = 2
            $0.hrSampleCount = 1
            $0.hrSampleSum = 150
            $0.maxHeartRateBPM = 150
            $0.heldHR = HeldHeartRate(bpm: 150, zone: 2, heldSince: Self.fixedNow)
            $0.hrSamples.append(HeartRateSample(time: Self.fixedNow, bpm: 150))
        }
    }

    /// The wiring #96 added: the dashboard reads the rider's profile rather than a
    /// hardcoded pair, so the same bpm lands in a different zone for a fitter rider.
    @Test("An override moves the same reading into a different zone")
    func overrideChangesDerivedZone() async {
        let store = makeStore(
            profile: RiderProfile(restingOverrideBPM: 45, maxOverrideBPM: 200)
        )
        // HRR 155 → (165 − 45) / 155 = 0.774 → zone 3. The same reading is zone 4
        // under the defaults ((165 − 60) / 130 = 0.808), which is the point.
        await store.send(.heartRateUpdated(165)) {
            $0.heartRateBPM = 165
            $0.heartRateProvenance = .bleHR
            $0.hrZone = 3
            $0.hrSampleCount = 1
            $0.hrSampleSum = 165
            $0.maxHeartRateBPM = 165
            $0.heldHR = HeldHeartRate(bpm: 165, zone: 3, heldSince: Self.fixedNow)
            $0.hrSamples.append(HeartRateSample(time: Self.fixedNow, bpm: 165))
        }
        #expect(store.state.riderProfile.resolvedMaxBPM() == 200)
        #expect(store.state.riderProfile.resolvedRestingBPM() == 45)
    }

    @Test("Unpairing clears both bpm and zone")
    func unpairClearsHeartRate() async {
        let store = makeStore(
            ActiveRideFeature.State(
                recordingState: .active,
                heartRateBPM: 150,
                hrZone: 3,
                isHRPaired: true
            )
        )
        await store.send(.hrPairingChanged(false)) {
            $0.isHRPaired = false
            $0.heartRateBPM = 0
            $0.hrZone = 0
        }
    }

    @Test("Pairing alone does not synthesise a reading")
    func pairDoesNotSetHeartRate() async {
        let store = makeStore()
        await store.send(.hrPairingChanged(true)) {
            $0.isHRPaired = true
            $0.hrWarmUpEndsAt = Self.fixedNow + ActiveRideFeature.hrWarmUpWindow
        }
    }

    // MARK: - HealthKit-sourced resting/max (#160)

    @Test("A HealthKit-scripted resting HR and date of birth resolve the zone, not the 60/190 defaults")
    func healthKitTermsResolveZone() async {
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
        // HRR 135 → (150 − 48) / 135 = 0.756 → zone 3, not the zone 2 the 60/190
        // defaults would give the same reading.
        await store.send(.heartRateUpdated(150)) {
            $0.heartRateBPM = 150
            $0.hrZone = 3
        }
        await store.skipInFlightEffects(strict: false)
    }

    @Test("A manual override still wins over a HealthKit-scripted value")
    func overrideBeatsHealthKitTerm() async {
        let store = makeStore(
            profile: RiderProfile(restingOverrideBPM: 45, maxOverrideBPM: 200),
            healthKitClient: .mock(restingHeartRate: 48, dateOfBirth: DateComponents(year: 1990, month: 1, day: 1))
        )
        store.exhaustivity = .off

        await store.send(.task)
        await store.receive(\.healthProfileFetched) {
            $0.healthRestingBPM = 48
            $0.healthMaxBPM = 183
        }
        // Same case as `overrideChangesDerivedZone`: HRR 155 → (165 − 45) / 155 =
        // 0.774 → zone 3, using the override pair rather than the fetched 48/183.
        await store.send(.heartRateUpdated(165)) {
            $0.heartRateBPM = 165
            $0.hrZone = 3
        }
        await store.skipInFlightEffects(strict: false)
    }

    @Test("No date of birth on file falls back to the 190 default, not a crash or placeholder")
    func noDateOfBirthFallsBackToDefaultMax() async {
        let store = makeStore(healthKitClient: .mock(restingHeartRate: 48))
        store.exhaustivity = .off

        await store.send(.task)
        await store.receive(\.healthProfileFetched) {
            $0.healthRestingBPM = 48
            $0.healthMaxBPM = nil
        }
        #expect(store.state.riderProfile.resolvedMaxBPM(healthMax: store.state.healthMaxBPM) == 190)
        await store.skipInFlightEffects(strict: false)
    }

    @Test("Health's preferred zones classify the dashboard's zone (#238)")
    func healthZonesClassifyTheDashboardZone() async {
        let store = makeStore(healthKitClient: .mock(heartRateZoneCeilings: [120, 140, 160, 175]))
        store.exhaustivity = .off

        await store.send(.task)
        await store.receive(\.healthProfileFetched) {
            $0.healthZoneCeilingsBPM = [120, 140, 160, 175]
        }
        // Zone 1 under the 60/190 Karvonen defaults (its ceiling is 137); zone 2 under Health's.
        await store.send(.heartRateUpdated(130)) {
            $0.heartRateBPM = 130
            $0.hrZone = 2
        }
        await store.skipInFlightEffects(strict: false)
    }

    // MARK: - BLE → HealthKit fallback (#161)

    @Test("A live HealthKit BPM reaches the dashboard when nothing is paired")
    func healthKitStreamFeedsDashboardWhenUnpaired() async {
        let store = makeStore(healthKitClient: .mock(heartRateSamples: [72]))
        store.exhaustivity = .off

        await store.send(.task)
        // An empty profile resolves to maxHR 190 / restingHR 60 → HRR 130.
        // (72 − 60) / 130 = 0.092 → zone 1.
        await store.receive(\.healthKitHeartRateUpdated) {
            $0.healthKitHRSample = HealthKitHRSample(bpm: 72, receivedAt: Self.fixedNow)
            $0.heartRateBPM = 72
            $0.hrZone = 1
        }
        #expect(store.state.hrSource == .healthKit)
        await store.skipInFlightEffects(strict: false)
    }

    @Test("BLE takes precedence over a concurrent HealthKit reading")
    func bleTakesPrecedenceOverConcurrentHealthKit() async {
        let store = makeStore(
            ActiveRideFeature.State(recordingState: .active, heartRateBPM: 150, hrZone: 2, isHRPaired: true)
        )
        // Recorded only as the shadow value — the displayed bpm/zone don't move.
        await store.send(.healthKitHeartRateUpdated(72)) {
            $0.healthKitHRSample = HealthKitHRSample(bpm: 72, receivedAt: Self.fixedNow)
        }
        #expect(store.state.heartRateBPM == 150)
        #expect(store.state.hrZone == 2)
        #expect(store.state.hrSource == .bleStrap)
    }

    @Test("Disconnecting the BLE strap falls back to the last known HealthKit reading")
    func disconnectFallsBackToHealthKitShadowValue() async {
        let store = makeStore(
            ActiveRideFeature.State(recordingState: .active, heartRateBPM: 150, hrZone: 2, isHRPaired: true)
        )
        await store.send(.healthKitHeartRateUpdated(72)) {
            $0.healthKitHRSample = HealthKitHRSample(bpm: 72, receivedAt: Self.fixedNow)
        }
        // Same zone math as `healthKitStreamFeedsDashboardWhenUnpaired`: 72 → zone 1.
        await store.send(.hrPairingChanged(false)) {
            $0.isHRPaired = false
            $0.heartRateBPM = 72
            $0.heartRateProvenance = .appleWatch
            $0.hrZone = 1
            $0.hrSampleCount = 1
            $0.hrSampleSum = 72
            $0.maxHeartRateBPM = 72
            $0.heldHR = HeldHeartRate(bpm: 72, zone: 1, heldSince: Self.fixedNow)
            $0.hrSamples.append(HeartRateSample(time: Self.fixedNow, bpm: 72))
        }
        #expect(store.state.hrSource == .healthKit)
    }

    @Test("A HealthKit reading older than the staleness window is not promoted on disconnect")
    func staleHealthKitSampleIsNotPromotedOnDisconnect() async {
        let store = makeStore(
            ActiveRideFeature.State(
                recordingState: .active,
                heartRateBPM: 150,
                hrZone: 2,
                isHRPaired: true,
                healthKitHRSample: HealthKitHRSample(
                    bpm: 72,
                    receivedAt: Self.fixedNow.addingTimeInterval(-ActiveRideFeature.healthKitHRStalenessWindow)
                )
            )
        )
        await store.send(.hrPairingChanged(false)) {
            $0.isHRPaired = false
            $0.healthKitHRSample = nil
            $0.heartRateBPM = 0
            $0.hrZone = 0
        }
        #expect(store.state.hrSource == .none)
    }

    @Test("A HealthKit reading expires on its own once it goes stale as the active source")
    func staleHealthKitSampleExpiresOnElapsedTick() async {
        let store = makeStore(
            ActiveRideFeature.State(
                recordingState: .active,
                heartRateBPM: 72,
                hrZone: 1,
                isHRPaired: false,
                healthKitHRSample: HealthKitHRSample(
                    bpm: 72,
                    receivedAt: Self.fixedNow.addingTimeInterval(-ActiveRideFeature.healthKitHRStalenessWindow)
                )
            )
        )
        await store.send(.elapsedTick) {
            $0.healthKitHRSample = nil
            $0.heartRateBPM = 0
            $0.hrZone = 0
            $0.elapsedSeconds = 1
            $0.zeroSpeedSeconds = 1
        }
        #expect(store.state.hrSource == .none)
    }

    @Test("Reconnecting the BLE strap switches back over HealthKit immediately")
    func reconnectingSwitchesBackToBLE() async {
        let store = makeStore(
            ActiveRideFeature.State(
                recordingState: .active,
                heartRateBPM: 72,
                hrZone: 1,
                isHRPaired: false,
                healthKitHRSample: HealthKitHRSample(bpm: 72, receivedAt: Self.fixedNow)
            )
        )
        #expect(store.state.hrSource == .healthKit)
        // `hrSource` is computed, so this flips the instant pairing does — no new
        // BLE sample has to arrive first.
        await store.send(.hrPairingChanged(true)) {
            $0.isHRPaired = true
            $0.hrWarmUpEndsAt = Self.fixedNow + ActiveRideFeature.hrWarmUpWindow
        }
        #expect(store.state.hrSource == .bleStrap)
    }

    @Test("With neither source available, the dashboard reports no HR source")
    func noSourceShowsNoHRSource() async {
        let store = makeStore()
        #expect(store.state.hrSource == .none)
        #expect(store.state.heartRateBPM == 0)
        #expect(store.state.hrZone == 0)
    }

    // MARK: - Ride aggregate tracking (#171)

    @Test("heartRateUpdated accumulates into HR sample sum/count/max")
    func heartRateAccumulatesAggregates() async {
        let store = makeStore()
        await store.send(.heartRateUpdated(140)) {
            $0.heartRateBPM = 140
            $0.heartRateProvenance = .bleHR
            $0.hrZone = 2
            $0.hrSampleCount = 1
            $0.hrSampleSum = 140
            $0.maxHeartRateBPM = 140
            $0.heldHR = HeldHeartRate(bpm: 140, zone: 2, heldSince: Self.fixedNow)
            $0.hrSamples.append(HeartRateSample(time: Self.fixedNow, bpm: 140))
        }
        await store.send(.heartRateUpdated(160)) {
            $0.heartRateBPM = 160
            $0.hrZone = 3
            $0.hrSampleCount = 2
            $0.hrSampleSum = 300
            $0.maxHeartRateBPM = 160
            $0.heldHR = HeldHeartRate(bpm: 160, zone: 3, heldSince: Self.fixedNow)
            $0.hrSamples.append(HeartRateSample(time: Self.fixedNow, bpm: 160))
        }
        // A drop below the running max doesn't move maxHeartRateBPM.
        await store.send(.heartRateUpdated(120)) {
            $0.heartRateBPM = 120
            $0.hrZone = 1
            $0.hrSampleCount = 3
            $0.hrSampleSum = 420
            $0.maxHeartRateBPM = 160
            $0.heldHR = HeldHeartRate(bpm: 120, zone: 1, heldSince: Self.fixedNow)
            $0.hrSamples.append(HeartRateSample(time: Self.fixedNow, bpm: 120))
        }
    }

    /// #379: a café stop with the strap still on. The rider still sees their heart rate, but
    /// the paused minutes are not part of the ride, so they must not pull Avg HR toward resting.
    @Test("A reading while paused shows, but stays out of the HR average and max")
    func pausedReadingStaysOutOfAggregates() async {
        let store = makeStore(ActiveRideFeature.State(recordingState: .paused))
        await store.send(.heartRateUpdated(140)) {
            $0.heartRateBPM = 140
            $0.heartRateProvenance = .bleHR
            $0.hrZone = 2
            $0.heldHR = HeldHeartRate(bpm: 140, zone: 2, heldSince: Self.fixedNow)
            $0.hrSamples.append(HeartRateSample(time: Self.fixedNow, bpm: 140))
            // No hrSampleCount/hrSampleSum/maxHeartRateBPM change.
        }
        // The Apple Watch source goes through the same path and is gated the same way.
        await store.send(.healthKitHeartRateUpdated(150)) {
            $0.healthKitHRSample = HealthKitHRSample(bpm: 150, receivedAt: Self.fixedNow)
            $0.heartRateBPM = 150
            $0.heartRateProvenance = .appleWatch
            $0.heldHR = HeldHeartRate(bpm: 150, zone: 2, heldSince: Self.fixedNow)
            $0.hrSamples.append(HeartRateSample(time: Self.fixedNow, bpm: 150))
        }
    }

    @Test("Zero bpm does not count toward the HR average")
    func zeroBPMDoesNotAccumulate() async {
        let store = makeStore()
        // A contact-loss zero is not a reading: it moves no aggregate, and — since
        // nothing was on screen to begin with — no displayed field either (#221).
        // Before #221 it also landed in Karvonen zone 1, tinting both HR widgets
        // green while the hero number read "—".
        await store.send(.heartRateUpdated(0))
        #expect(store.state.hrSampleCount == 0)
        #expect(store.state.hrSampleSum == 0)
        #expect(store.state.maxHeartRateBPM == 0)
        #expect(store.state.hrZone == 0)
        #expect(store.state.displayHRZone == 0)
    }
}

// MARK: - HR dropout handling (#221)

/// Ride 2026-09-08 is the worked example behind every number in this suite. A healthy
/// TICKR notifying at a steady 1 Hz sent `bpm 0` — its no-contact sentinel, not a
/// measurement — on 134 of 491 packets, and the dashboard mirrored each one straight
/// into a `—`. Six of the twenty zero-runs were a single sample long.
@MainActor
@Suite("ActiveRideFeature — HR dropout handling")
struct ActiveRideFeatureHRDropoutTests {

    nonisolated private static let fixedNow = Date(timeIntervalSince1970: 1_800_000_000)

    /// An empty profile resolves to maxHR 190 / restingHR 60 → HRR 130, so
    /// (150 − 60) / 130 = 0.692 → zone 2. Every reading below is read against that.
    private static let heldAt150 = HeldHeartRate(bpm: 150, zone: 2, heldSince: fixedNow)

    /// Unlike the sibling HR suite's `.constant` generator, this one is advanceable:
    /// both windows under test are expiries, and an expiry can only be observed by
    /// moving the clock the reducer reads. Storage is quarantined per store for the
    /// same reason it is there — the zone derives from the shared `RiderProfile`.
    private func makeStore(
        now: LockIsolated<Date>,
        healthKitClient: HealthKitClient = .testValue,
        _ state: @autoclosure () -> ActiveRideFeature.State
            = ActiveRideFeature.State(recordingState: .active, isHRPaired: true)
    ) -> TestStoreOf<ActiveRideFeature> {
        let storage = FileStorage.inMemory
        return withDependencies {
            $0.defaultFileStorage = storage
        } operation: {
            @Shared(.riderProfile) var stored
            $stored.withLock { $0 = RiderProfile() }
            return TestStore(initialState: state()) {
                ActiveRideFeature()
            } withDependencies: {
                $0.continuousClock = TestClock()
                $0.hapticsClient = .testValue
                $0.variaRadarClient = .testValue
                $0.bleHRClient = .testValue
                $0.locationClient = .testValue
                $0.healthKitClient = healthKitClient
                $0.date = DateGenerator { now.value }
                $0.uuid = .incrementing
                $0.defaultFileStorage = storage
            }
        }
    }

    // MARK: Hold window

    @Test("A single contact-loss zero leaves the hero number unchanged")
    func singleZeroDoesNotBlankTheDisplay() async {
        let now = LockIsolated(Self.fixedNow)
        let store = makeStore(now: now)

        await store.send(.heartRateUpdated(150)) {
            $0.heartRateBPM = 150
            $0.heartRateProvenance = .bleHR
            $0.hrZone = 2
            $0.hrSampleCount = 1
            $0.hrSampleSum = 150
            $0.maxHeartRateBPM = 150
            $0.heldHR = Self.heldAt150
            $0.hrSamples.append(HeartRateSample(time: Self.fixedNow, bpm: 150))
        }
        // The live reading is gone — nothing may be recorded for this second — but the
        // held one carries the display, which is the whole point of the window.
        await store.send(.heartRateUpdated(0)) {
            $0.heartRateBPM = 0
            $0.heartRateProvenance = .none
            $0.hrZone = 0
        }
        #expect(store.state.displayHeartRateBPM == 150)
        #expect(store.state.displayHRZone == 2)
    }

    @Test("A zero-run inside the hold window survives an elapsed tick")
    func holdSurvivesWithinTheWindow() async {
        let now = LockIsolated(Self.fixedNow)
        let store = makeStore(now: now)
        store.exhaustivity = .off

        await store.send(.heartRateUpdated(150))
        await store.send(.heartRateUpdated(0))
        now.setValue(Self.fixedNow + ActiveRideFeature.hrHoldWindow - 1)
        await store.send(.elapsedTick)

        #expect(store.state.heldHR == Self.heldAt150)
        #expect(store.state.displayHeartRateBPM == 150)
    }

    @Test("A zero-run past the hold window falls to no reading")
    func holdExpiresPastTheWindow() async {
        let now = LockIsolated(Self.fixedNow)
        let store = makeStore(now: now)
        store.exhaustivity = .off

        await store.send(.heartRateUpdated(150))
        await store.send(.heartRateUpdated(0))
        now.setValue(Self.fixedNow + ActiveRideFeature.hrHoldWindow)
        await store.send(.elapsedTick)

        #expect(store.state.heldHR == nil)
        #expect(store.state.displayHeartRateBPM == 0)
        #expect(store.state.displayHRZone == 0)
        // Still a connected strap, so the widget shows "—" rather than "No HR Source".
        #expect(store.state.hrSource == .bleStrap)
    }

    @Test("A disconnect blanks immediately rather than riding out the hold")
    func disconnectClearsTheHold() async {
        let now = LockIsolated(Self.fixedNow)
        let store = makeStore(now: now)
        store.exhaustivity = .off

        await store.send(.heartRateUpdated(150))
        #expect(store.state.heldHR == Self.heldAt150)
        // The hold exists for a strap that is still there and momentarily not reading.
        // A disconnect is not that, and holding through one would be a lie about a
        // sensor that has left.
        await store.send(.hrPairingChanged(false))

        #expect(store.state.heldHR == nil)
        #expect(store.state.displayHeartRateBPM == 0)
        #expect(store.state.hrSource == .none)
    }

    // MARK: Post-connect warm-up

    @Test("The reconnect ramp reaches neither the display nor the ride average")
    func warmUpDiscardsTheReconnectRamp() async {
        let now = LockIsolated(Self.fixedNow)
        let store = makeStore(now: now, ActiveRideFeature.State(recordingState: .active))
        store.exhaustivity = .off

        await store.send(.hrPairingChanged(true))
        #expect(store.state.hrWarmUpEndsAt == Self.fixedNow + ActiveRideFeature.hrWarmUpWindow)

        // The strap's own words after the 2026-09-08 reconnect, one per second. `41`
        // while climbing at 17 kph is its averaging window refilling, not the rider.
        for (offset, bpm) in [41, 70, 67, 77, 85, 85, 98, 113].enumerated() {
            now.setValue(Self.fixedNow + Double(offset + 1))
            await store.send(.heartRateUpdated(bpm))
        }
        #expect(store.state.hrSampleCount == 0)
        #expect(store.state.hrSampleSum == 0)
        #expect(store.state.maxHeartRateBPM == 0)
        #expect(store.state.displayHeartRateBPM == 0)

        // Past the window the strap is trusted again, on the very next packet.
        now.setValue(Self.fixedNow + ActiveRideFeature.hrWarmUpWindow)
        await store.send(.heartRateUpdated(135))
        #expect(store.state.hrWarmUpEndsAt == nil)
        #expect(store.state.heartRateBPM == 135)
        #expect(store.state.hrSampleCount == 1)
        #expect(store.state.maxHeartRateBPM == 135)
    }

    @Test("A ride whose strap paired before recording began is not warmed up mid-ride")
    func warmUpDoesNotPenaliseANormalRideStart() async {
        let now = LockIsolated(Self.fixedNow)
        // Pairing completes during the start sheet — on 2026-09-08, 14 s before the
        // first track point. `State(recordingState: .active, isHRPaired: true)` is that
        // ride: already paired, no warm-up deadline outstanding.
        let store = makeStore(now: now)
        store.exhaustivity = .off

        await store.send(.heartRateUpdated(150))
        #expect(store.state.heartRateBPM == 150)
        #expect(store.state.hrSampleCount == 1)
    }

    // MARK: HealthKit covering a silent strap (#161 extended)

    @Test("A paired but silent strap is covered by HealthKit once the hold expires")
    func healthKitCoversASilentStrap() async {
        let now = LockIsolated(Self.fixedNow)
        let store = makeStore(now: now)
        store.exhaustivity = .off

        await store.send(.heartRateUpdated(150))
        await store.send(.healthKitHeartRateUpdated(72))
        await store.send(.heartRateUpdated(0))
        // Inside the hold the strap's own 1-second-old reading still beats a HealthKit
        // sample that may be minutes old, so nothing is promoted yet.
        #expect(store.state.displayHeartRateBPM == 150)

        now.setValue(Self.fixedNow + ActiveRideFeature.hrHoldWindow)
        await store.send(.elapsedTick)

        // (72 − 60) / 130 = 0.092 → zone 1.
        #expect(store.state.displayHeartRateBPM == 72)
        #expect(store.state.displayHRZone == 1)
        #expect(store.state.heartRateProvenance == .appleWatch)
        // The rider is still wearing a connected strap; telling them to pair one would
        // be wrong, so `hrSource` — which reports connectivity — does not move.
        #expect(store.state.hrSource == .bleStrap)
    }

    @Test("A HealthKit cover is not re-counted into the average once per second")
    func healthKitCoverIsCountedOnce() async {
        let now = LockIsolated(Self.fixedNow)
        let store = makeStore(now: now)
        store.exhaustivity = .off

        await store.send(.healthKitHeartRateUpdated(72))
        await store.send(.heartRateUpdated(0))
        now.setValue(Self.fixedNow + ActiveRideFeature.hrHoldWindow)
        await store.send(.elapsedTick)
        #expect(store.state.hrSampleCount == 1)

        // The strap keeps sending its zeros at 1 Hz while the cover stands. Each one
        // must leave the cover alone: knocking it down and re-promoting would count the
        // same single sample into the ride average once every second.
        for offset in 1...5 {
            now.setValue(Self.fixedNow + ActiveRideFeature.hrHoldWindow + Double(offset))
            await store.send(.heartRateUpdated(0))
            await store.send(.elapsedTick)
        }
        #expect(store.state.hrSampleCount == 1)
        #expect(store.state.hrSampleSum == 72)
        #expect(store.state.displayHeartRateBPM == 72)
    }

    @Test("A cover that goes stale clears, rather than sitting on screen as current")
    func staleCoverClears() async {
        let now = LockIsolated(Self.fixedNow)
        let store = makeStore(now: now)
        store.exhaustivity = .off

        await store.send(.healthKitHeartRateUpdated(72))
        await store.send(.heartRateUpdated(0))
        now.setValue(Self.fixedNow + ActiveRideFeature.hrHoldWindow)
        await store.send(.elapsedTick)
        #expect(store.state.displayHeartRateBPM == 72)

        now.setValue(Self.fixedNow + ActiveRideFeature.healthKitHRStalenessWindow)
        await store.send(.elapsedTick)

        #expect(store.state.healthKitHRSample == nil)
        #expect(store.state.displayHeartRateBPM == 0)
        #expect(store.state.heartRateProvenance == .none)
    }

    // MARK: Recorded track points

    /// PRD §8.7: fields must be "correctly absent (not zero) for seconds with no active
    /// sensor", which `SensorSource.none`'s own doc comment repeats. Ride 2026-09-08
    /// exported 162 `<gpxtpx:hr>0</gpxtpx:hr>` elements across 572 track points, pulling
    /// a consumer's mean HR from the real 98 bpm down to 70.
    @Test("A second with no live reading records absent HR, not zero")
    func noReadingRecordsAbsentHR() async {
        let now = LockIsolated(Self.fixedNow)
        let store = makeStore(now: now)
        store.exhaustivity = .off

        await store.send(.trackRecorder(.startRecording))
        await store.send(.locationUpdated(Self.goodFix))
        await store.send(.heartRateUpdated(150))
        await store.send(.elapsedTick)
        now.setValue(Self.fixedNow + 1)
        await store.send(.heartRateUpdated(0))
        await store.send(.elapsedTick)
        await store.skipInFlightEffects(strict: false)

        let recorded = await store.dependencies.rideDataBuffer.drainForFlush()
        #expect(recorded.count == 2)
        #expect(recorded[0].heartRateBPM == 150)
        #expect(recorded[0].heartRateSource == .bleHR)
        // Absent, not 0 — and specifically not the 150 still on screen: a held value is
        // a display affordance, and repeating it here would fabricate a measurement the
        // strap never took.
        #expect(recorded[1].heartRateBPM == nil)
        #expect(recorded[1].heartRateSource == .none)
        #expect(store.state.displayHeartRateBPM == 150)
    }

    /// Ride 2026-09-08's 37-second strap outage exported a frozen
    /// `<gpxtpx:hr>103</gpxtpx:hr>` on 37 consecutive track points — one HealthKit
    /// reading wearing 37 timestamps, because #161's fallback promoted it to the
    /// displayed value and every tick then recorded whatever was displayed.
    @Test("A covering HealthKit sample is recorded once, not once per second")
    func healthKitSampleIsRecordedOnce() async {
        let now = LockIsolated(Self.fixedNow)
        let store = makeStore(now: now)
        store.exhaustivity = .off

        await store.send(.trackRecorder(.startRecording))
        await store.send(.locationUpdated(Self.goodFix))
        await store.send(.healthKitHeartRateUpdated(72))
        await store.send(.hrPairingChanged(false))
        for offset in 1...5 {
            now.setValue(Self.fixedNow + Double(offset))
            await store.send(.elapsedTick)
        }
        await store.skipInFlightEffects(strict: false)

        let recorded = await store.dependencies.rideDataBuffer.drainForFlush()
        let watchRows = recorded.filter { $0.heartRateSource == .appleWatch }
        #expect(watchRows.count == 1)
        #expect(watchRows.first?.heartRateBPM == 72)
        #expect(recorded.dropFirst().allSatisfy { $0.heartRateBPM == nil })
        // It is still the best reading available, so it stays on screen throughout.
        #expect(store.state.displayHeartRateBPM == 72)
    }

    /// #145: the Heart Rate sheet's time in zone counts the seconds S10 will count from the
    /// saved track, by the same rule, so it reads the same at finish.
    @Test("The live HR tally counts the recorded track's seconds, not paused ones")
    func hrTallyMatchesRecordedTrack() async {
        let now = LockIsolated(Self.fixedNow)
        let store = makeStore(now: now)
        store.exhaustivity = .off
        // The pause writes the buffer out (#505), so the recorded track is what was written plus
        // whatever is still buffered.
        let written = LockIsolated<[TrackPointDTO]>([])
        store.dependencies.persistenceClient = .mock(onFlush: { batch in written.withValue { $0 += batch } })

        await store.send(.trackRecorder(.startRecording))
        await store.send(.locationUpdated(Self.goodFix))
        await store.send(.heartRateUpdated(150))
        await store.send(.elapsedTick)
        now.setValue(Self.fixedNow + 1)
        await store.send(.elapsedTick)
        now.setValue(Self.fixedNow + 2)
        await store.send(.heartRateUpdated(0))   // a strap dropout counts for nothing
        await store.send(.elapsedTick)
        await store.send(.pauseTapped)
        now.setValue(Self.fixedNow + 3)
        await store.send(.heartRateUpdated(160))
        await store.send(.elapsedTick)
        await store.skipInFlightEffects(strict: false)

        let recorded = written.value + (await store.dependencies.rideDataBuffer.drainForFlush())
        #expect(store.state.hrSecondsTally.secondsByBPM == [150: 2])
        #expect(store.state.hrSecondsTally.secondsByBPM == RideDetailSeries.secondsByBPM(recorded))
    }

    @Test("The live HR tally holds an Apple Watch sample forward, as S10 does")
    func hrTallyHoldsWatchSample() async {
        let now = LockIsolated(Self.fixedNow)
        let store = makeStore(now: now)
        store.exhaustivity = .off

        await store.send(.trackRecorder(.startRecording))
        await store.send(.locationUpdated(Self.goodFix))
        await store.send(.healthKitHeartRateUpdated(72))
        await store.send(.hrPairingChanged(false))
        for offset in 1...5 {
            now.setValue(Self.fixedNow + Double(offset))
            await store.send(.elapsedTick)
        }
        await store.skipInFlightEffects(strict: false)

        let recorded = await store.dependencies.rideDataBuffer.drainForFlush()
        #expect(store.state.hrSecondsTally.secondsByBPM == [72: 5])
        #expect(store.state.hrSecondsTally.secondsByBPM == RideDetailSeries.secondsByBPM(recorded))
    }

    /// #393: after a kill and resume, the sheet counts the whole ride, as S10 does at finish.
    @Test("A resumed ride's HR tally adds its saved track's seconds")
    func hrTallySeededOnResume() async {
        // Before the kill: a strap at 150 with a dropout, then a Watch sample held for 2 s.
        let saved = RideSummaryFeatureTests.track(count: 6) { [150, 150, nil, 72, nil, nil][$0] }.map {
            var point = $0
            if point.heartRateBPM == 72 { point.heartRateSource = .appleWatch }
            return point
        }
        let rideId = saved[0].rideId
        var resumed = ActiveRideFeature.State(resuming: RideSummaryUpdate(
            rideId: rideId, recordingState: .active,
            durationSeconds: 6, distanceMeters: 66, averageSpeedMPS: 11, maxSpeedMPS: 11
        ))
        resumed.isHRPaired = true
        let now = LockIsolated(Self.fixedNow)
        let store = makeStore(now: now, resumed)
        store.dependencies.persistenceClient = .mock(trackPoints: [rideId: saved])
        store.exhaustivity = .off

        await store.send(.task)
        await store.receive(\.heartRateSeeded)
        #expect(store.state.hrSecondsTally.secondsByBPM == [150: 2, 72: 3])

        await store.send(.locationUpdated(Self.goodFix))
        await store.send(.heartRateUpdated(160))
        await store.send(.elapsedTick)
        now.setValue(Self.fixedNow + 1)
        await store.send(.elapsedTick)
        await store.skipInFlightEffects(strict: false)

        let recorded = await store.dependencies.rideDataBuffer.drainForFlush()
        #expect(store.state.hrSecondsTally.secondsByBPM == [150: 2, 72: 3, 160: 2])
        #expect(store.state.hrSecondsTally.secondsByBPM == RideDetailSeries.secondsByBPM(saved + recorded))
    }

    @Test("A resume seed that lands after the first live seconds adds to them")
    func hrTallySeedAddsToLiveSeconds() async {
        let now = LockIsolated(Self.fixedNow)
        let store = makeStore(now: now)
        store.exhaustivity = .off

        await store.send(.trackRecorder(.startRecording))
        await store.send(.locationUpdated(Self.goodFix))
        await store.send(.heartRateUpdated(160))
        await store.send(.elapsedTick)
        await store.send(.heartRateSeeded([150: 2, 160: 3]))
        await store.skipInFlightEffects(strict: false)

        #expect(store.state.hrSecondsTally.secondsByBPM == [150: 2, 160: 4])
    }

    /// #145: W4's watermark and the sheet's chart are cadence's history for heart rate: every live
    /// reading, recording or not, over the last `CadenceFeature.historyWindow`.
    @Test("HR history keeps the last hour of live readings, through a pause")
    func hrHistoryIsCadencesWindow() async {
        let now = LockIsolated(Self.fixedNow)
        let store = makeStore(now: now)
        store.exhaustivity = .off

        await store.send(.trackRecorder(.startRecording))
        await store.send(.heartRateUpdated(150))
        await store.send(.heartRateUpdated(0))          // no reading: not history
        await store.send(.pauseTapped)
        now.setValue(Self.fixedNow + 60)
        await store.send(.heartRateUpdated(120))        // paused, still shown, still history
        #expect(store.state.hrSamples == [
            HeartRateSample(time: Self.fixedNow, bpm: 150),
            HeartRateSample(time: Self.fixedNow + 60, bpm: 120),
        ])

        now.setValue(Self.fixedNow + CadenceFeature.historyWindow + 30)
        await store.send(.heartRateUpdated(130))
        #expect(store.state.hrSamples.map(\.bpm) == [120, 130])
        await store.skipInFlightEffects(strict: false)
    }

    /// The same rule for position's third axis (#303): a fix CoreLocation gave no valid
    /// altitude is recorded without one — not as the 0 m it reported, and not as the
    /// altitude before it, which would fabricate a measurement exactly as a held HR does.
    @Test("A fix with no valid altitude records absent altitude, not zero or the last one")
    func invalidAltitudeRecordsAbsentAltitude() async {
        let now = LockIsolated(Self.fixedNow)
        let store = makeStore(now: now)
        store.exhaustivity = .off

        await store.send(.trackRecorder(.startRecording))
        await store.send(.locationUpdated(Self.goodFix))
        await store.send(.elapsedTick)
        now.setValue(Self.fixedNow + 1)
        await store.send(.locationUpdated(LocationUpdate(
            coordinate: Self.goodFix.coordinate, altitude: nil, speed: 8.5,
            horizontalAccuracy: 5.0, heading: 192.0, timestamp: Self.fixedNow + 1
        )))
        await store.send(.elapsedTick)
        await store.skipInFlightEffects(strict: false)

        let recorded = await store.dependencies.rideDataBuffer.drainForFlush()
        #expect(recorded.map(\.altitudeMeters) == [280.0, nil])
    }

    /// #582: a 1 s timer that wakes more than an interval late fires one extra tick at once
    /// (swift-clocks' `nextDeadline` rounds to a deadline already past). The reducer sees a
    /// multi-second gap, then a second tick a few ms later.
    @Test("A catch-up tick right after a late one records no second track point")
    func catchUpTickRecordsNoPoint() async {
        let now = LockIsolated(Self.fixedNow)
        let store = makeStore(now: now)
        store.exhaustivity = .off

        await store.send(.trackRecorder(.startRecording))
        await store.send(.locationUpdated(Self.goodFix))
        await store.send(.elapsedTick)
        now.setValue(Self.fixedNow + 4.511)     // the late tick, after a suspension
        await store.send(.elapsedTick)
        now.setValue(Self.fixedNow + 4.517)     // the catch-up tick, 6 ms later
        await store.send(.elapsedTick)
        now.setValue(Self.fixedNow + 5.030)     // the timer's next scheduled tick
        await store.send(.elapsedTick)
        await store.skipInFlightEffects(strict: false)

        let recorded = await store.dependencies.rideDataBuffer.drainForFlush()
        #expect(recorded.map(\.timestamp) == [Self.fixedNow, Self.fixedNow + 4.511, Self.fixedNow + 5.030])
        #expect(zip(recorded, recorded.dropFirst()).allSatisfy {
            $1.timestamp.timeIntervalSince($0.timestamp) >= ActiveRideFeature.minimumTrackPointSpacing
        })
        #expect(store.state.calorieTrack.map(\.timestamp) == recorded.map(\.timestamp))
        // The tick itself still counts: elapsed time and distance are not this guard's business.
        #expect(store.state.elapsedSeconds == 4)
    }

    @Test("Ticks a second apart, early or late by a fraction, each record a point")
    func oneHertzRecordsEveryTick() async {
        let now = LockIsolated(Self.fixedNow)
        let store = makeStore(now: now)
        store.exhaustivity = .off

        await store.send(.trackRecorder(.startRecording))
        await store.send(.locationUpdated(Self.goodFix))
        let offsets: [TimeInterval] = [0, 1.031, 2.064, 3.054, 4.011, 5.040]
        for offset in offsets {
            now.setValue(Self.fixedNow + offset)
            await store.send(.elapsedTick)
        }
        await store.skipInFlightEffects(strict: false)

        let recorded = await store.dependencies.rideDataBuffer.drainForFlush()
        #expect(recorded.map(\.timestamp) == offsets.map { Self.fixedNow + $0 })
    }

    /// #582's guard reads the wall clock, which can be set back mid-ride: by hand, or by automatic
    /// time correcting a clock that ran ahead. A negative gap isn't a catch-up tick.
    @Test("A wall clock set back keeps recording rather than waiting for it to catch up")
    func clockSetBackKeepsRecording() async {
        let now = LockIsolated(Self.fixedNow)
        let store = makeStore(now: now)
        store.exhaustivity = .off

        await store.send(.trackRecorder(.startRecording))
        await store.send(.locationUpdated(Self.goodFix))
        await store.send(.elapsedTick)
        now.setValue(Self.fixedNow - 59)     // the clock goes back a minute
        await store.send(.elapsedTick)
        now.setValue(Self.fixedNow - 58)
        await store.send(.elapsedTick)
        await store.skipInFlightEffects(strict: false)

        let recorded = await store.dependencies.rideDataBuffer.drainForFlush()
        #expect(recorded.map(\.timestamp) == [Self.fixedNow, Self.fixedNow - 59, Self.fixedNow - 58])
    }

    /// A fix past `GPSFixFilter.maxBackstopAccuracy`, as under the 2026-11-21 canopy.
    private static func poorFix(latitude: Double, at offset: TimeInterval) -> LocationUpdate {
        LocationUpdate(
            coordinate: Coordinate(latitude: latitude, longitude: -89.4012), altitude: 281.0, speed: 6.0,
            horizontalAccuracy: 35.0, heading: 192.0, timestamp: fixedNow + offset
        )
    }

    @Test("A second under a poor fix keeps its readings, at the last trusted position, marked untrusted")
    func poorFixSecondRecordsUntrustedPoint() async {
        let now = LockIsolated(Self.fixedNow)
        let store = makeStore(now: now)
        store.exhaustivity = .off

        await store.send(.trackRecorder(.startRecording))
        await store.send(.locationUpdated(Self.goodFix))
        await store.send(.elapsedTick)
        now.setValue(Self.fixedNow + 1)
        await store.send(.heartRateUpdated(140))
        await store.send(.locationUpdated(Self.poorFix(latitude: 43.0740, at: 1)))
        await store.send(.elapsedTick)
        await store.skipInFlightEffects(strict: false)

        let recorded = await store.dependencies.rideDataBuffer.drainForFlush()
        #expect(recorded.map(\.isPositionTrusted) == [true, false])
        // The position the filter rejected is nowhere in the record; the trusted one is held.
        #expect(recorded.map(\.latitude) == [43.0731, 43.0731])
        #expect(recorded.last?.horizontalAccuracyMeters == 35.0)
        #expect(recorded.last?.heartRateBPM == 140)
        // HR time in zone and calories count the second too.
        #expect(store.state.calorieTrack.count == 2)
        // The live map still draws only what the filter let through.
        #expect(store.state.trackSegments.flatMap { $0 } == [Self.goodFix.coordinate])
    }

    @Test("Two poor fixes delivered back to back at the last resort record the newer, not neither")
    func backToBackFixesAtLastResortRecordOne() async {
        let now = LockIsolated(Self.fixedNow)
        let store = makeStore(now: now)
        store.exhaustivity = .off

        await store.send(.trackRecorder(.startRecording))
        await store.send(.locationUpdated(Self.goodFix))
        await store.send(.elapsedTick)
        let lastResort = GPSFixFilter.lastResortInterval
        now.setValue(Self.fixedNow + lastResort)
        // One batch from CoreLocation: both fixes land before the next tick.
        await store.send(.locationUpdated(Self.poorFix(latitude: 43.0790, at: lastResort - 0.5)))
        await store.send(.locationUpdated(Self.poorFix(latitude: 43.0795, at: lastResort)))
        await store.send(.elapsedTick)
        await store.skipInFlightEffects(strict: false)

        let recorded = await store.dependencies.rideDataBuffer.drainForFlush()
        #expect(recorded.last?.isPositionTrusted == true)
        #expect(recorded.last?.latitude == 43.0795)
        #expect(store.state.lastRecordablePositionAt == Self.fixedNow + lastResort)
    }

    /// The 2026-10-16 freeze: iOS sent no fix for 19 s while the rider kept moving. Re-writing the
    /// frozen fix as trusted each second drew a stop that never happened, then a jump, and kept
    /// restarting the backstop's wait.
    @Test("Seconds with no new fix are untrusted and don't restart the backstop's wait")
    func frozenFixIsNotRewrittenAsTrusted() async {
        let now = LockIsolated(Self.fixedNow)
        let store = makeStore(now: now)
        store.exhaustivity = .off

        await store.send(.trackRecorder(.startRecording))
        await store.send(.locationUpdated(Self.goodFix))
        await store.send(.elapsedTick)
        for second in 1...4 {
            now.setValue(Self.fixedNow + TimeInterval(second))
            await store.send(.elapsedTick)
        }
        #expect(store.state.lastRecordablePositionAt == Self.fixedNow)
        now.setValue(Self.fixedNow + 5)
        let resumed = LocationUpdate(
            coordinate: Coordinate(latitude: 43.0741, longitude: -89.4012), altitude: 280.0, speed: 8.5,
            horizontalAccuracy: 5.0, heading: 192.0, timestamp: Self.fixedNow + 5
        )
        await store.send(.locationUpdated(resumed))
        await store.send(.elapsedTick)
        await store.skipInFlightEffects(strict: false)

        let recorded = await store.dependencies.rideDataBuffer.drainForFlush()
        #expect(recorded.map(\.isPositionTrusted) == [true, false, false, false, false, true])
        // Read back, the frozen seconds land on the line to the next fix, not stacked on the frozen one.
        let read = TrackPointDTO.interpolatingUntrustedPositions(recorded).map(\.latitude)
        for (latitude, expected) in zip(read, stride(from: 43.0731, through: 43.0741, by: 0.0002)) {
            #expect(abs(latitude - expected) < 1e-9)
        }
        #expect(store.state.lastRecordablePositionAt == Self.fixedNow + 5)
    }

    @Test("A poor fix let through during a long pause isn't the resumed stretch's first trusted point")
    func poorFixFromPauseIsJudgedAgainAtResume() async {
        let now = LockIsolated(Self.fixedNow)
        let store = makeStore(now: now)
        store.exhaustivity = .off

        await store.send(.trackRecorder(.startRecording))
        await store.send(.locationUpdated(Self.goodFix))
        await store.send(.elapsedTick)
        await store.send(.pauseTapped)
        // Long enough into the pause that the last resort takes even a 35 m fix.
        now.setValue(Self.fixedNow + 2 * GPSFixFilter.lastResortInterval)
        await store.send(.locationUpdated(Self.poorFix(latitude: 43.0800, at: 2 * GPSFixFilter.lastResortInterval)))
        await store.send(.resumeTapped)
        now.setValue(Self.fixedNow + 2 * GPSFixFilter.lastResortInterval + 1)
        await store.send(.elapsedTick)
        await store.skipInFlightEffects(strict: false)

        let recorded = await store.dependencies.rideDataBuffer.drainForFlush()
        #expect(recorded.last?.isPositionTrusted == false)
        #expect(recorded.last?.latitude == 43.0731)
    }

    private static let goodFix = LocationUpdate(
        coordinate: Coordinate(latitude: 43.0731, longitude: -89.4012),
        altitude: 280.0,
        speed: 8.5,
        horizontalAccuracy: 5.0,
        heading: 192.0,
        timestamp: fixedNow
    )
}

// MARK: - Calibration suspension

/// PRD §8.9 suspends wheel auto-calibration during radar alerts. The parent derives
/// that from `isCalibrationSuspended` and forwards it on the transition (the
/// `.onChange(of: \.isCalibrationSuspended)` forwarders in `ActiveRideFeature.body`).
///
/// The pause/resume half of that `||` is already asserted incidentally by the state
/// machine suite. The radar half was not reachable there: those stores start from
/// `ActiveRideFeature.State()`, whose `recordingState` defaults to `.idle`, so
/// suspension is already on before a target ever lands. These stores start recording,
/// except the #610 ones, which start from a ride resumed after a kill.
@MainActor
@Suite("ActiveRideFeature — calibration suspension")
struct ActiveRideFeatureCalibrationSuspensionTests {

    private static func target(
        _ threatLevel: RadarTarget.ThreatLevel, slot: Int = 0
    ) -> RadarTarget {
        // Receding (negative velocity): this suite varies threatLevel to drive
        // isCalibrationSuspended, a concern independent of AlertLevel — pinning
        // velocity negative keeps every fixture here at AlertLevel.clear so these
        // tests don't also pick up unasserted alert-escalation state changes.
        RadarTarget(
            id: VariaRadarClient.vehicleSlotIDs[slot],
            relativeVelocityMPS: -8,
            rangeMetres: 40,
            threatLevel: threatLevel
        )
    }

    /// A clean fix one second apart from its predecessor at 10 m/s — inside the
    /// accuracy, moving-speed and gap gates, so it opens and holds the GPS gate.
    private static func fix(at second: TimeInterval) -> LocationUpdate {
        LocationUpdate(
            coordinate: Coordinate(latitude: 43.0731, longitude: -89.4012),
            altitude: 280,
            speed: 10,
            horizontalAccuracy: 5,
            heading: 192,
            timestamp: testDate.addingTimeInterval(second)
        )
    }

    /// The state is an autoclosure so `TestStore` builds it inside its own dependency
    /// scope, as the other parameterized helpers in this file do: `@Shared` resolves when
    /// the state is constructed.
    private func makeStore(
        state: @autoclosure () -> ActiveRideFeature.State
            = ActiveRideFeature.State(recordingState: .active)
    ) -> TestStoreOf<ActiveRideFeature> {
        TestStore(initialState: state()) {
            ActiveRideFeature()
        } withDependencies: {
            $0.continuousClock = TestClock()
            $0.date = .constant(testDate)
            $0.hapticsClient = .testValue
            $0.variaRadarClient = .testValue
            $0.bleHRClient = .testValue
            $0.locationClient = .testValue
            $0.bleCSCClient = .testValue
        }
    }

    @Test("A radar target above all-clear suspends calibration mid-ride")
    func radarAlertSuspendsCalibration() async {
        let store = makeStore()
        let targets = [Self.target(.danger)]

        await store.send(.radarTargetsUpdated(targets)) {
            $0.radarTargets = targets
            $0.vehiclePassTracking = [VariaRadarClient.vehicleSlotIDs[0]: singleSighting(mps: -8, alertLevel: .clear)]
        }
        await store.receive(\.calibration.suspensionChanged) {
            $0.calibration.isSuspended = true
        }
    }

    @Test("Returning to all-clear resumes calibration")
    func allClearResumesCalibration() async {
        let store = makeStore()
        let approaching = [Self.target(.warning)]

        await store.send(.radarTargetsUpdated(approaching)) {
            $0.radarTargets = approaching
            $0.vehiclePassTracking = [VariaRadarClient.vehicleSlotIDs[0]: singleSighting(mps: -8, alertLevel: .clear)]
        }
        await store.receive(\.calibration.suspensionChanged) {
            $0.calibration.isSuspended = true
        }

        // The vehicle going missing this tick doesn't change vehiclePassTracking —
        // fixed `.constant(testDate)` clock, so VehiclePassDetector's disappearance
        // grace period never elapses; the record is left tracked untouched pending
        // a reappearance or an explicit radar reset.
        await store.send(.radarTargetsUpdated([])) {
            $0.radarTargets = []
        }
        await store.receive(\.calibration.suspensionChanged) {
            $0.calibration.isSuspended = false
        }
    }

    /// #197: PRD §8.9 suspends calibration during turn alerts too. Navigation sets one inside its
    /// own `Scope`, where the `.onChange` on `Reduce` cannot see it — this is the test that
    /// catches that forward going missing.
    @Test("A turn alert suspends calibration until the turn is made")
    func turnAlertSuspendsCalibration() async throws {
        let legs: [RouteFixtures.Leg] = [(0, 600), (90, 100)]
        let navigation = try #require(NavigationRoute(
            coordinates: RouteFixtures.path(legs: legs),
            maneuvers: [Maneuver(
                coordinate: RouteFixtures.point(along: legs, at: 600),
                direction: .right,
                name: nil,
                distanceAlongRouteMeters: 600
            )]
        ))
        // In its own storage: whether turn-by-turn is on is a preference, and the machine's own
        // `app-preferences.json` must not decide this test.
        let storage = FileStorage.inMemory
        let store = withDependencies {
            $0.defaultFileStorage = storage
        } operation: {
            var state = ActiveRideFeature.State(recordingState: .active)
            state.navigation.activeRoute = navigation
            return TestStore(initialState: state) {
                ActiveRideFeature()
            } withDependencies: {
                $0.continuousClock = TestClock()
                $0.date = .constant(testDate)
                $0.hapticsClient = .testValue
                $0.variaRadarClient = .testValue
                $0.bleHRClient = .testValue
                $0.locationClient = .testValue
                $0.bleCSCClient = .testValue
                $0.defaultFileStorage = storage
            }
        }
        store.exhaustivity = .off(showSkippedAssertions: false)

        // 100 m out: the turn is announced.
        await store.send(.locationUpdated(RouteFixtures.fix(
            RouteFixtures.point(along: legs, at: 500), speed: 10, at: testDate, course: 0
        )))
        await store.receive(\.calibration.suspensionChanged) {
            $0.calibration.isSuspended = true
        }

        // Round the corner: the turn is made.
        await store.send(.locationUpdated(RouteFixtures.fix(
            RouteFixtures.point(along: legs, at: 620), speed: 10, at: testDate.addingTimeInterval(12), course: 90
        )))
        await store.receive(\.calibration.suspensionChanged) {
            $0.calibration.isSuspended = false
        }

        await store.skipInFlightEffects(strict: false)
    }

    /// #198: a turn's tone goes from navigation, through this reducer, to the orchestrator — the one
    /// place that knows whether radar has the speaker.
    @Test("A turn's tone sounds once, through the orchestrator, and leaves the radar level alone")
    func turnToneSoundsOnceThroughTheOrchestrator() async throws {
        let turns = LockIsolated<[Maneuver.Direction]>([])
        let store = try leftTurnStore(radarLevel: .clear, turns: turns)

        // 100 m out: announced, handed on, and played.
        await store.send(.locationUpdated(fixOnLeftTurn(at: 500)))
        await store.receive(.navigation(.delegate(.turnAnnounced(.left))))
        await store.receive(.alertOrchestrator(.turnAnnounced(.left)))
        #expect(turns.value == [.left])

        // On to the corner and round it: the same turn is not played again.
        for meters in [550.0, 590, 610, 650] {
            await store.send(.locationUpdated(fixOnLeftTurn(at: meters)))
        }
        #expect(turns.value == [.left])
        // A turn is no threat: the radar sidebar and calibration suspension read this level.
        #expect(store.state.alertOrchestrator.activeAlertLevel == .clear)
        #expect(store.state.alertOrchestrator.lastAlertDispatchAt.isEmpty)

        await store.skipInFlightEffects(strict: false)
    }

    @Test("During an L3 alert a turn's tone is held, and the alert level is untouched")
    func turnToneIsHeldDuringDanger() async throws {
        let turns = LockIsolated<[Maneuver.Direction]>([])
        let store = try leftTurnStore(radarLevel: .danger, turns: turns)

        await store.send(.locationUpdated(fixOnLeftTurn(at: 500)))
        await store.receive(.alertOrchestrator(.turnAnnounced(.left)))
        #expect(turns.value.isEmpty)
        #expect(store.state.alertOrchestrator.activeAlertLevel == .danger)
        // The turn is still announced — only its tone is held.
        #expect(store.state.navigation.turnInstruction?.direction == .left)

        await store.skipInFlightEffects(strict: false)
    }

    /// 600 m north, then left — the ride both turn-tone tests take.
    private let leftTurnLegs: [RouteFixtures.Leg] = [(0, 600), (270, 100)]

    /// A fix `meters` along `leftTurnLegs`, at 10 m/s and timed to match.
    private func fixOnLeftTurn(at meters: Double) -> LocationUpdate {
        RouteFixtures.fix(
            RouteFixtures.point(along: leftTurnLegs, at: meters),
            speed: 10,
            at: testDate.addingTimeInterval(meters / 10),
            course: RouteFixtures.bearing(along: leftTurnLegs, at: meters)
        )
    }

    /// A ride following `leftTurnLegs` with radar at `radarLevel`, recording every turn tone played.
    private func leftTurnStore(
        radarLevel: AlertLevel, turns: LockIsolated<[Maneuver.Direction]>
    ) throws -> TestStoreOf<ActiveRideFeature> {
        let navigation = try #require(NavigationRoute(
            coordinates: RouteFixtures.path(legs: leftTurnLegs),
            maneuvers: [Maneuver(
                coordinate: RouteFixtures.point(along: leftTurnLegs, at: 600),
                direction: .left,
                name: nil,
                distanceAlongRouteMeters: 600
            )]
        ))
        var audio = AudioClient.testValue
        audio.playTurn = { direction in turns.withValue { $0.append(direction) } }
        // In its own storage, as `turnAlertSuspendsCalibration`: turn-by-turn is a preference.
        let storage = FileStorage.inMemory
        let store = withDependencies {
            $0.defaultFileStorage = storage
        } operation: {
            var state = ActiveRideFeature.State(recordingState: .active)
            state.navigation.activeRoute = navigation
            state.alertOrchestrator.activeAlertLevel = radarLevel
            return TestStore(initialState: state) {
                ActiveRideFeature()
            } withDependencies: {
                $0.continuousClock = TestClock()
                $0.date = .constant(testDate)
                $0.hapticsClient = .testValue
                $0.audioClient = audio
                $0.variaRadarClient = .testValue
                $0.bleHRClient = .testValue
                $0.locationClient = .testValue
                $0.bleCSCClient = .testValue
                $0.defaultFileStorage = storage
            }
        }
        store.exhaustivity = .off(showSkippedAssertions: false)
        return store
    }

    @Test("Suspension is forwarded on the transition, not on every radar update")
    func suspensionForwardedOnlyOnTransition() async {
        let store = makeStore()
        let approaching = [Self.target(.warning)]

        await store.send(.radarTargetsUpdated(approaching)) {
            $0.radarTargets = approaching
            $0.vehiclePassTracking = [VariaRadarClient.vehicleSlotIDs[0]: singleSighting(mps: -8, alertLevel: .clear)]
        }
        await store.receive(\.calibration.suspensionChanged) {
            $0.calibration.isSuspended = true
        }

        // Radar notifies continuously. The threat escalating, or the vehicle closing,
        // must not re-send a flag that has not changed — the whole point of routing
        // this through `.onChange` rather than the target handler itself.
        let closing = [Self.target(.danger)]
        await store.send(.radarTargetsUpdated(closing)) {
            $0.radarTargets = closing
            // Same tracked vehicle (same slot id), not a new or disappeared one — a
            // second closing-velocity sample is folded into its existing record.
            $0.vehiclePassTracking = [
                VariaRadarClient.vehicleSlotIDs[0]: VehicleTrackingRecord(
                    firstSeenAt: testDate, lastSeenAt: testDate,
                    sampleCount: 2, maxPositiveClosingMPS: 0,
                    minimumRangeMetres: 40,
                    lastKnownCoordinate: nil, lastRiderSpeedMPS: 0, alertLevelAtPeakClosing: .clear
                )
            ]
        }
        // No second .calibration(.suspensionChanged) fires — an unasserted receive
        // fails the test.
    }

    @Test("A radar alert pauses the window; clearing it resumes from the preserved totals")
    func radarAlertPausesAndResumesTheWindow() async {
        let store = makeStore()

        // Open both gates: the speed sensor is delivering, and a first clean fix
        // seeds the integration interval.
        await store.send(.calibration(.bleConnectionChanged(.active))) {
            $0.calibration.isSensorActive = true
        }
        await store.send(.calibration(.locationUpdated(Self.fix(at: 0)))) {
            $0.calibration.isGPSUsable = true
            $0.calibration.lastFixTimestamp = Self.fix(at: 0).timestamp
        }

        // One second of riding: 5 wheel revolutions, then the fix closing the interval
        // brings them into the window with its 10 m of GPS distance.
        await store.send(.calibration(.wheelRevolutionsReceived(5))) {
            $0.calibration.intervalRevolutions = 5
        }
        await store.send(.calibration(.locationUpdated(Self.fix(at: 1)))) {
            $0.calibration.gpsMeters = 10
            $0.calibration.revolutions = 5
            $0.calibration.intervalRevolutions = 0
            $0.calibration.lastFixTimestamp = Self.fix(at: 1).timestamp
        }

        let targets = [Self.target(.danger)]
        await store.send(.radarTargetsUpdated(targets)) {
            $0.radarTargets = targets
            $0.vehiclePassTracking = [VariaRadarClient.vehicleSlotIDs[0]: singleSighting(mps: -8, alertLevel: .clear)]
        }
        await store.receive(\.calibration.suspensionChanged) {
            $0.calibration.isSuspended = true
        }

        // Both accumulators freeze together — suppressing only one would manufacture
        // exactly the discrepancy this feature exists to detect. Only the fix
        // timestamp advances.
        await store.send(.calibration(.wheelRevolutionsReceived(5)))
        await store.send(.calibration(.locationUpdated(Self.fix(at: 2)))) {
            $0.calibration.lastFixTimestamp = Self.fix(at: 2).timestamp
        }

        // Fixed clock — the disappearance grace period never elapses, so this
        // doesn't touch vehiclePassTracking; the record stays as tracked above.
        await store.send(.radarTargetsUpdated([])) {
            $0.radarTargets = []
        }
        // The alert cleared partway through an interval, whose revolutions before that
        // point were never counted, so the next fix re-seeds rather than closing it (#587).
        await store.receive(\.calibration.suspensionChanged) {
            $0.calibration.isSuspended = false
            $0.calibration.lastFixTimestamp = nil
        }
        await store.send(.calibration(.locationUpdated(Self.fix(at: 3)))) {
            $0.calibration.lastFixTimestamp = Self.fix(at: 3).timestamp
        }

        // The road clears and the window carries on from where it stopped rather than
        // starting over: a rider in traffic would otherwise never complete one, and
        // that is exactly the rider who uses radar most (PRD §8.9).
        await store.send(.calibration(.wheelRevolutionsReceived(5))) {
            $0.calibration.intervalRevolutions = 5
        }
        await store.send(.calibration(.locationUpdated(Self.fix(at: 4)))) {
            $0.calibration.gpsMeters = 20
            $0.calibration.revolutions = 10
            $0.calibration.intervalRevolutions = 0
            $0.calibration.lastFixTimestamp = Self.fix(at: 4).timestamp
        }
    }

    private static func resumed(_ recordingState: Ride.RecordingState) -> ActiveRideFeature.State {
        ActiveRideFeature.State(resuming: RideSummaryUpdate(
            rideId: UUID(), recordingState: recordingState,
            durationSeconds: 600, distanceMeters: 4_000, averageSpeedMPS: 6.5, maxSpeedMPS: 11
        ))
    }

    /// #610: a paused resume starts with the parent already suspended, so neither
    /// `.onChange` forwarder sees a transition — the child has to be seeded. And the
    /// Resume tap has to reopen what the seed shut, or calibration stays off all ride.
    @Test("A ride resumed while paused keeps calibration suspended until the rider resumes")
    func pausedResumeSuspendsCalibration() async {
        let store = makeStore(state: Self.resumed(.paused))
        #expect(store.state.calibration.isSuspended)

        // Every other gate opens: the sensor delivers and the fixes are clean.
        await store.send(.calibration(.bleConnectionChanged(.active))) {
            $0.calibration.isSensorActive = true
        }
        await store.send(.calibration(.locationUpdated(Self.fix(at: 0)))) {
            $0.calibration.isGPSUsable = true
            $0.calibration.lastFixTimestamp = Self.fix(at: 0).timestamp
        }

        // Walking the bike while paused: neither the revolutions nor the fix's
        // distance reach the window.
        await store.send(.calibration(.wheelRevolutionsReceived(5)))
        await store.send(.calibration(.locationUpdated(Self.fix(at: 1)))) {
            $0.calibration.lastFixTimestamp = Self.fix(at: 1).timestamp
        }
        #expect(store.state.calibration.gpsMeters == 0)
        #expect(store.state.calibration.revolutions == 0)

        // The rider taps Resume. Its segment, recorder and checkpoint changes are other
        // suites' business; here only the gate matters. It reopens on the transition, and
        // the interval in progress is forgotten so the next fix re-seeds (#587).
        store.exhaustivity = .off
        await store.send(.resumeTapped)
        await store.receive(\.calibration.suspensionChanged) {
            $0.calibration.isSuspended = false
            $0.calibration.lastFixTimestamp = nil
        }
        store.exhaustivity = .on

        await store.send(.calibration(.locationUpdated(Self.fix(at: 2)))) {
            $0.calibration.lastFixTimestamp = Self.fix(at: 2).timestamp
        }
        await store.send(.calibration(.wheelRevolutionsReceived(5))) {
            $0.calibration.intervalRevolutions = 5
        }
        await store.send(.calibration(.locationUpdated(Self.fix(at: 3)))) {
            $0.calibration.gpsMeters = 10
            $0.calibration.revolutions = 5
            $0.calibration.intervalRevolutions = 0
            $0.calibration.lastFixTimestamp = Self.fix(at: 3).timestamp
        }
    }

    @Test("A ride resumed while recording starts with calibration unsuspended")
    func activeResumeLeavesCalibrationUnsuspended() {
        #expect(!Self.resumed(.active).calibration.isSuspended)
    }
}

// MARK: - Shared CSC peripheral

/// One combo sensor assigned Both holds the Speed and Cadence roles at once
/// (BLE.md §5.0). Nothing at the feature layer correlates them — `SpeedFeature` and
/// `CadenceFeature` watch separate `connectionState(role:)` streams and never learn
/// they are watching the same device — so a single unplug reaches the ride as two
/// role-scoped events. These tests pin what that produces today.
@MainActor
@Suite("ActiveRideFeature — shared CSC peripheral")
struct ActiveRideFeatureSharedPeripheralTests {

    /// Mid-ride on one combo sensor: BLE speed on screen with a GPS shadow behind it,
    /// a live cadence reading, and a calibration window part-accumulated with one
    /// confirming measurement already banked.
    private static var midRide: ActiveRideFeature.State {
        var state = ActiveRideFeature.State(recordingState: .active)
        state.speed = SpeedFeature.State(
            speedMPS: 6.0,
            activeSpeedSource: .bleWheel,
            latestGPSSpeedMPS: 5.0,
            pairedSensorName: "Wahoo SPEED"
        )
        // The fix behind `latestGPSSpeedMPS`, good enough for its speed to be a max, and the wheel
        // reading on screen, displayed a second ago, for the fallback's GPS speed to be judged
        // against (#540).
        state.speedAccuracy = 0.3
        state.speed.speedSamples = [SpeedSample(time: testDate.addingTimeInterval(-1), mps: 6.0)]
        state.cadence = CadenceFeature.State(cadenceRPM: 82)
        state.calibration.isSensorActive = true
        state.calibration.isGPSUsable = true
        state.calibration.gpsMeters = 400
        state.calibration.revolutions = 195
        state.calibration.lastFixTimestamp = testDate
        state.calibration.pendingOverReading = true
        state.calibration.pendingMeasurements = [2051]
        return state
    }

    private func makeStore(clock: TestClock<Duration>) -> TestStoreOf<ActiveRideFeature> {
        TestStore(initialState: Self.midRide) {
            ActiveRideFeature()
        } withDependencies: {
            $0.continuousClock = clock
            $0.date = .constant(testDate)
            $0.hapticsClient = .testValue
            $0.variaRadarClient = .testValue
            $0.bleHRClient = .testValue
            $0.locationClient = .testValue
            $0.bleCSCClient = .testValue
        }
    }

    @Test("A combo sensor disconnecting fires speed fallback and cadence \"--\" together")
    func comboDisconnectFiresBothConsequences() async {
        let clock = TestClock()
        let store = makeStore(clock: clock)

        await store.send(.speed(.bleConnectionChanged(.disconnected))) {
            $0.speed.connectionState = .disconnected
            $0.speed.speedMPS = 5.0
            // The GPS fallback is now the displayed speed, so it is the ride's max (#381).
            $0.maxSpeedMPS = 5.0
            $0.speed.activeSpeedSource = .gps
            $0.speed.sourceSwitchBanner =
                SpeedFeature.gpsFallbackBannerText(sensorName: "Wahoo SPEED", isTerminal: true)
            $0.speed.lastFallbackBannerAt = testDate
        }
        await store.send(.cadence(.bleConnectionChanged(.disconnected))) {
            $0.cadence.connectionState = .disconnected
            $0.cadence.cadenceRPM = nil
        }

        await clock.advance(by: SpeedFeature.bannerDismissDelay)
        await store.receive(\.speed.bannerDismissed) {
            $0.speed.sourceSwitchBanner = nil
        }

        // Cadence cleared on the spot and had no timer to fire: there is no fallback source
        // to switch to (BLE.md §6.2), and no reading armed a stale-data watchdog (disarming
        // is `CadenceFeatureTests.terminalDisconnectClearsImmediately`). Nothing arrives
        // here — an unasserted receive fails the test.
        await clock.advance(by: CadenceFeature.staleDataWindow)
    }

    @Test("One banner, not two, across a shared disconnect")
    func sharedDisconnectArmsASingleBanner() async {
        let clock = TestClock()
        let store = makeStore(clock: clock)

        await store.send(.speed(.bleConnectionChanged(.disconnected))) {
            $0.speed.connectionState = .disconnected
            $0.speed.speedMPS = 5.0
            // The GPS fallback is now the displayed speed, so it is the ride's max (#381).
            $0.maxSpeedMPS = 5.0
            $0.speed.activeSpeedSource = .gps
            $0.speed.sourceSwitchBanner =
                SpeedFeature.gpsFallbackBannerText(sensorName: "Wahoo SPEED", isTerminal: true)
            $0.speed.lastFallbackBannerAt = testDate
        }
        await store.send(.cadence(.bleConnectionChanged(.disconnected))) {
            $0.cadence.connectionState = .disconnected
            $0.cadence.cadenceRPM = nil
        }
        await store.send(.calibration(.bleConnectionChanged(.disconnected))) {
            $0.calibration.isSensorActive = false
            $0.calibration.gpsMeters = 0
            $0.calibration.revolutions = 0
            $0.calibration.lastFixTimestamp = nil
            $0.calibration.pendingOverReading = nil
            $0.calibration.pendingMeasurements = []
        }

        // All three children reacted, and exactly one banner is armed —
        // `DashboardTopBar.activeBanner` resolves the slot to a single capsule, so
        // a second armed banner would be silently dropped rather than stacked.
        //
        // Shipping behaviour, not the spec's: BLE.md §6.2 asks for one *combined*
        // notice, "Speed sensor disconnected — using GPS speed; cadence unavailable."
        // Cadence has no banner state at all today, and neither feature knows the two
        // roles share a peripheral. Tracked separately; asserted here so the gap is
        // visible at the assertion rather than only in a tracker.
        #expect(store.state.speed.sourceSwitchBanner != nil)
        #expect(store.state.calibration.bannerMM == nil)

        await clock.advance(by: SpeedFeature.bannerDismissDelay)
        await store.receive(\.speed.bannerDismissed) {
            $0.speed.sourceSwitchBanner = nil
        }
    }

    @Test("A combo sensor disconnecting also voids the calibration window")
    func sharedDisconnectVoidsTheCalibrationWindow() async {
        let store = makeStore(clock: TestClock())

        // The speed role leaving `.active` discards the window outright, streak and
        // all — unlike a suspension, which pauses both accumulators together. A
        // reconnect gap loses revolutions that GPS kept counting through, and the
        // calculator will never replay them, so the window would read long (PRD §8.9).
        await store.send(.calibration(.bleConnectionChanged(.disconnected))) {
            $0.calibration.isSensorActive = false
            $0.calibration.gpsMeters = 0
            $0.calibration.revolutions = 0
            $0.calibration.lastFixTimestamp = nil
            $0.calibration.pendingOverReading = nil
            $0.calibration.pendingMeasurements = []
        }
    }
}

@MainActor
@Suite("ActiveRideFeature — units")
struct ActiveRideFeatureUnitsTests {

    /// Quarantines `AppPreferences` in its own in-memory storage, same as
    /// `ActiveRideFeatureStateMachineTests` — otherwise `state.unitSystem` would
    /// read whatever `app-preferences.json` happens to exist on the machine
    /// running the suite. `preferredUnit` is seeded inside the dependency scope
    /// so the `@SharedReader` in `ActiveRideFeature.State` resolves against it.
    private func makeStore(preferredUnit: UnitSystem) -> TestStoreOf<ActiveRideFeature> {
        let storage = FileStorage.inMemory
        return withDependencies {
            $0.defaultFileStorage = storage
        } operation: {
            @Shared(.appPreferences) var preferences
            $preferences.withLock { $0.preferredUnit = preferredUnit }
            return TestStore(initialState: ActiveRideFeature.State()) {
                ActiveRideFeature()
            } withDependencies: {
                $0.continuousClock = TestClock()
                $0.hapticsClient = .testValue
                $0.variaRadarClient = .testValue
                $0.bleHRClient = .testValue
                $0.locationClient = .testValue
                $0.defaultFileStorage = storage
            }
        }
    }

    @Test("unitSystem reads through to AppPreferences.preferredUnit", arguments: [
        UnitSystem.metric, .imperial
    ])
    func unitSystemReflectsPreferredUnit(preferredUnit: UnitSystem) {
        let store = makeStore(preferredUnit: preferredUnit)
        #expect(store.state.unitSystem == preferredUnit)
    }

    /// The dashboard reads `state.unitSystem` off the same shared document
    /// `SettingsFeature` writes to (#8) — a Settings toggle mid-ride must not
    /// need a lifecycle action to be picked up here.
    @Test("A Settings unit change propagates without a lifecycle action")
    func unitSystemPropagatesLiveWithNoAction() {
        let storage = FileStorage.inMemory
        withDependencies {
            $0.defaultFileStorage = storage
        } operation: {
            @Shared(.appPreferences) var preferences
            $preferences.withLock { $0.preferredUnit = .metric }
            let store = TestStore(initialState: ActiveRideFeature.State()) {
                ActiveRideFeature()
            } withDependencies: {
                $0.continuousClock = TestClock()
                $0.hapticsClient = .testValue
                $0.variaRadarClient = .testValue
                $0.bleHRClient = .testValue
                $0.locationClient = .testValue
                $0.defaultFileStorage = storage
            }
            #expect(store.state.unitSystem == .metric)

            $preferences.withLock { $0.preferredUnit = .imperial }
            #expect(store.state.unitSystem == .imperial)
        }
    }
}

// MARK: - Vehicle pass persistence

/// #172 code review: `vehiclePassCount` must advance only once a pass event is
/// actually confirmed persisted, not the moment `VehiclePassDetector` detects one —
/// otherwise a save failure leaves the in-memory count permanently ahead of what's
/// really in the SwiftData store, with no later checkpoint able to correct it (unlike
/// distanceMeters/durationSeconds, which get fully resent every checkpoint).
@MainActor
@Suite("ActiveRideFeature — vehicle pass persistence")
struct ActiveRideFeatureVehiclePassPersistenceTests {
    nonisolated private static let coordinate = Coordinate(latitude: 43.0731, longitude: -89.4012)

    /// 4 m — inside `VehiclePassDetector.passProximityMetres`, so `sendOvertake` below
    /// describes a vehicle that actually reached the rider. At the 40 m this used to
    /// sit at, no overtake in this suite would confirm at all (#207).
    private static func vehicle(mps: Double) -> RadarTarget {
        RadarTarget(id: VariaRadarClient.vehicleSlotIDs[0], relativeVelocityMPS: mps, rangeMetres: 4, threatLevel: .allClear)
    }

    private func makeStore(
        initialState: ActiveRideFeature.State = .init(recordingState: .active, coordinate: Self.coordinate),
        persistenceClient: PersistenceClient
    ) -> TestStoreOf<ActiveRideFeature> {
        let store = TestStore(initialState: initialState) {
            RideEndHost()
        } withDependencies: {
            $0.continuousClock = TestClock()
            $0.date = .constant(testDate)
            $0.hapticsClient = .testValue
            $0.audioClient = .testValue
            $0.variaRadarClient = .testValue
            $0.bleHRClient = .testValue
            $0.locationClient = .testValue
            $0.persistenceClient = persistenceClient
        }
        // This suite is about vehiclePassCount specifically — the alert-escalation
        // haptic/audio wiring these ticks also trigger has its own coverage above.
        store.exhaustivity = .off
        return store
    }

    /// Drives one full overtake through the real reducer: two sightings 2s apart
    /// (satisfying the tracked-duration minimum), then a confirmation tick 2s past
    /// the last sighting (satisfying the disappearance grace period).
    private func sendOvertake(on store: TestStoreOf<ActiveRideFeature>) async {
        await store.send(.radarConnectionChanged(.active))
        await store.send(.radarTargetsUpdated([Self.vehicle(mps: 8)]))
        store.dependencies.date.now = testDate.addingTimeInterval(2)
        await store.send(.radarTargetsUpdated([Self.vehicle(mps: 8)]))
        store.dependencies.date.now = testDate.addingTimeInterval(4)
        await store.send(.radarTargetsUpdated([]))
    }

    @Test("vehiclePassCount increments once appendVehiclePassEvents succeeds")
    func vehiclePassCountIncrementsOnConfirmedPersistence() async {
        let appended = LockIsolated<[VehiclePassEventDTO]>([])
        let store = makeStore(persistenceClient: .mock(onAppendVehiclePassEvents: { appended.setValue($0) }))

        await sendOvertake(on: store)
        await store.receive(\.vehiclePassEventsPersisted)

        #expect(appended.value.count == 1)
        #expect(store.state.vehiclePassCount == 1)
    }

    @Test("A failed appendVehiclePassEvents write does not increment vehiclePassCount")
    func failedPersistenceDoesNotIncrementCount() async {
        struct WriteFailed: Error {}
        var persistenceClient = PersistenceClient.testValue
        persistenceClient.appendVehiclePassEvents = { _ in throw WriteFailed() }
        let store = makeStore(persistenceClient: persistenceClient)

        await sendOvertake(on: store)

        #expect(store.state.vehiclePassCount == 0)
    }

    @Test("vehiclePassCount flows into the checkpoint's RideSummaryUpdate")
    func vehiclePassCountReachesRideSummaryUpdate() async {
        let updatedSummary = LockIsolated<RideSummaryUpdate?>(nil)
        let store = makeStore(persistenceClient: .mock(
            onUpdateRideSummary: { updatedSummary.setValue($0) }
        ))

        await sendOvertake(on: store)
        await store.receive(\.vehiclePassEventsPersisted)
        #expect(store.state.vehiclePassCount == 1)

        await store.send(.pauseTapped)
        #expect(updatedSummary.value?.vehiclePassCount == 1)
    }

    // MARK: #285 — nil means "no radar"

    /// Pause, Finish, confirm. `finalizeRide` runs at the end of the ride-end save, an effect of
    /// the delegate the confirm sends, so callers wait for it with `expectEventually` rather than reading it here.
    private func endRide(_ store: TestStoreOf<ActiveRideFeature>) async {
        await store.send(.pauseTapped)
        await store.send(.finishTapped)
        await store.send(.finishAlert(.presented(.confirmFinish)))
    }

    @Test("A ride that never had a radar paired finalizes with a nil vehiclePassCount")
    func noRadarFinalizesNil() async {
        let finalized = LockIsolated<RideSummaryUpdate?>(nil)
        let store = makeStore(persistenceClient: .mock(onFinalizeRide: { _, _, summary, _, _ in finalized.setValue(summary) }))

        await endRide(store)
        await expectEventually { finalized.value != nil }

        #expect(store.state.vehiclePassCount == nil)
        #expect(finalized.value != nil)
        #expect(finalized.value?.vehiclePassCount == nil)
    }

    @Test("A ride with a radar paired and no passes finalizes with 0")
    func radarWithoutPassesFinalizesZero() async {
        let finalized = LockIsolated<RideSummaryUpdate?>(nil)
        let store = makeStore(persistenceClient: .mock(onFinalizeRide: { _, _, summary, _, _ in finalized.setValue(summary) }))

        await store.send(.radarConnectionChanged(.active))
        // Losing the radar afterwards doesn't un-measure the ride.
        await store.send(.radarConnectionChanged(.disconnected))
        await endRide(store)
        await expectEventually { finalized.value != nil }

        #expect(finalized.value?.vehiclePassCount == 0)
    }

    @Test("Resuming keeps a nil vehiclePassCount nil and a real count intact")
    func resumeKeepsNilAndCount() async {
        func resumed(_ vehiclePassCount: Int?) -> ActiveRideFeature.State {
            ActiveRideFeature.State(resuming: RideSummaryUpdate(
                rideId: UUID(), recordingState: .active, durationSeconds: 60, distanceMeters: 100,
                averageSpeedMPS: 2, maxSpeedMPS: 3, averageHeartRateBPM: nil, maxHeartRateBPM: nil,
                averageCadenceRPM: nil, maxCadenceRPM: nil, vehiclePassCount: vehiclePassCount
            ))
        }
        #expect(resumed(nil).vehiclePassCount == nil)
        #expect(resumed(0).vehiclePassCount == 0)

        // The radar reconnecting after the resume keeps counting from the restored
        // value rather than resetting it to 0 (no vehiclePassCount change below).
        let store = TestStore(initialState: resumed(3)) { ActiveRideFeature() }
        await store.send(.radarConnectionChanged(.active)) {
            $0.isRadarPaired = true
            $0.radarConnectionState = .active
            $0.wasRadarEverPaired = true
        }
    }

    /// #298: a ride killed after a pass and before its first checkpoint resumes with the
    /// count `fetchResumableRide` rebuilt from its saved events. A radar that never
    /// reconnects after the resume must not finalize that ride as "no radar".
    @Test("A resumed ride with saved passes finalizes with its count when the radar never reconnects")
    func resumedPassesFinalizeWithoutRadarReconnect() async {
        let finalized = LockIsolated<RideSummaryUpdate?>(nil)
        var resumed = ActiveRideFeature.State(resuming: RideSummaryUpdate(
            rideId: UUID(), recordingState: .active, durationSeconds: 20, distanceMeters: 100,
            averageSpeedMPS: 5, maxSpeedMPS: 6, vehiclePassCount: 1
        ))
        resumed.coordinate = Self.coordinate
        let store = makeStore(
            initialState: resumed,
            persistenceClient: .mock(onFinalizeRide: { _, _, summary, _, _ in finalized.setValue(summary) })
        )

        await endRide(store)
        await expectEventually { finalized.value != nil }

        #expect(store.state.wasRadarEverPaired == false)
        #expect(finalized.value?.vehiclePassCount == 1)
    }
}

@MainActor
@Suite("ActiveRideFeature — map orientation")
struct ActiveRideFeatureMapOrientationTests {

    /// The sheet's orientation button writes the preference itself, not a copy (#199), so the
    /// next ride's sheet, and one reopened after a relaunch, open the way the rider left it.
    /// Mirrors `StartSheetFeatureTests.turnByTurnToggleWritesThePreference`.
    @Test("The map sheet's orientation toggle writes the saved preference")
    func mapOrientationToggleWritesThePreference() async {
        let storage = FileStorage.inMemory
        let store = withDependencies {
            $0.defaultFileStorage = storage
        } operation: {
            TestStore(initialState: ActiveRideFeature.State(recordingState: .active)) {
                ActiveRideFeature()
            } withDependencies: {
                $0.defaultFileStorage = storage
            }
        }

        await store.send(.mapOrientationToggled) {
            $0.$preferences.withLock { $0.mapOrientation = .northUp }
        }
        await store.send(.mapOrientationToggled) {
            $0.$preferences.withLock { $0.mapOrientation = .headingUp }
        }
    }
}

@MainActor
@Suite("ActiveRideFeature — S07 dashboard edit mode")
struct ActiveRideFeatureDashboardEditTests {
    private let storage = FileStorage.inMemory
    /// `UUIDGenerator.incrementing`'s first id: the page S08's "Empty page" inserts.
    private let insertedPageID = UUID(0)

    private func makeStore(layout: DashboardLayout? = nil) -> TestStoreOf<ActiveRideFeature> {
        withDependencies {
            $0.defaultFileStorage = storage
        } operation: {
            @Shared(.appPreferences) var preferences
            if let layout { $preferences.withLock { $0.dashboardLayout = layout } }
            return TestStore(initialState: ActiveRideFeature.State(recordingState: .active)) {
                ActiveRideFeature()
            } withDependencies: {
                $0.defaultFileStorage = storage
                $0.date = .constant(testDate)
                $0.uuid = .incrementing
            }
        }
    }

    private static let pace = WidgetPlacement(PaceDashboardWidget.self, size: .oneByOne, row: 0, column: 0)
    private static let speed = WidgetPlacement(SpeedDashboardWidget.self, size: .twoByTwo, row: 0, column: 0)

    /// New pages come only from S08's "Empty page" (UX.md §S05 "Customization" 5).
    @Test("A long press enters edit mode without adding a page")
    func longPressEntersEditMode() async {
        let store = makeStore()

        await store.send(.dashboardLongPressed) {
            $0.isEditingDashboard = true
        }
        #expect(store.state.dashboardLayout.pages.count == DashboardLayout.factory.pages.count)
        // A second long press while editing changes nothing.
        await store.send(.dashboardLongPressed)
    }

    @Test("Removing a widget saves the layout at once")
    func removeWidgetPersists() async {
        let first = DashboardPage(placements: [Self.pace, WidgetPlacement(HeartRateDashboardWidget.self, size: .oneByOne, row: 0, column: 1)])
        let store = makeStore(layout: DashboardLayout(pages: [first]))

        await store.send(.dashboardLongPressed) {
            $0.isEditingDashboard = true
        }
        await store.send(.removeWidgetTapped(pageID: first.id, widgetID: HeartRateDashboardWidget.id)) {
            $0.$preferences.withLock {
                $0.dashboardLayout = DashboardLayout(pages: [DashboardPage(id: first.id, placements: [Self.pace])])
            }
        }
    }

    @Test("Outside edit mode, a remove is ignored")
    func removeOutsideEditModeIsIgnored() async {
        let page = DashboardPage(placements: [Self.pace])
        let store = makeStore(layout: DashboardLayout(pages: [page]))

        await store.send(.removeWidgetTapped(pageID: page.id, widgetID: PaceDashboardWidget.id))
    }

    /// Pruning shifts later pages down; the rider stays on the page they were looking at, by id.
    @Test("Done prunes empty pages and keeps the rider on the same page")
    func donePrunesAndKeepsPage() async {
        let first = DashboardPage(placements: [Self.pace])
        let second = DashboardPage(placements: [Self.pace])
        let third = DashboardPage(placements: [Self.speed])
        let store = makeStore(layout: DashboardLayout(pages: [first, second, third]))

        await store.send(.dashboardLongPressed) {
            $0.isEditingDashboard = true
        }
        await store.send(.removeWidgetTapped(pageID: second.id, widgetID: PaceDashboardWidget.id)) {
            $0.$preferences.withLock {
                $0.dashboardLayout = DashboardLayout(pages: [first, DashboardPage(id: second.id, placements: []), third])
            }
        }
        await store.send(.dashboardPageChanged(2)) {
            $0.dashboardPage = 2
        }
        await store.send(.dashboardEditingDoneTapped) {
            $0.isEditingDashboard = false
            $0.$preferences.withLock { $0.dashboardLayout = DashboardLayout(pages: [first, third]) }
            $0.dashboardPage = 1
        }
    }

    /// Done from an empty last page prunes the page the rider is on. The index must land on a real
    /// page, not stay past the end — or a page added later takes it over and the rider is thrown
    /// onto it (#141 review).
    @Test("Done from an empty last page leaves the rider on the last real page")
    func doneFromEmptyLastPage() async {
        let first = DashboardPage(placements: [Self.pace])
        let second = DashboardPage(placements: [Self.speed])
        let store = makeStore(layout: DashboardLayout(pages: [first, second]))
        let inserted = DashboardPage(id: insertedPageID, placements: [])

        await store.send(.dashboardLongPressed) {
            $0.isEditingDashboard = true
        }
        await store.send(.dashboardPageChanged(1)) {
            $0.dashboardPage = 1
        }
        await store.send(.addWidgetTapped) {
            $0.isAddWidgetPresented = true
        }
        await store.send(.addEmptyPageTapped) {
            $0.isAddWidgetPresented = false
            $0.dashboardPage = 2
            $0.$preferences.withLock { $0.dashboardLayout = DashboardLayout(pages: [first, second, inserted]) }
        }
        await store.send(.dashboardEditingDoneTapped) {
            $0.isEditingDashboard = false
            $0.$preferences.withLock { $0.dashboardLayout = DashboardLayout(pages: [first, second]) }
            $0.dashboardPage = 1
        }
        await store.send(.dashboardLongPressed) {
            $0.isEditingDashboard = true
        }
        #expect(store.state.visibleDashboardPage == 1)
    }

    /// Removing every widget leaves one blank page, not a layout with no pages — which would be
    /// refused, and on the next launch replaced with the factory layout.
    @Test("Removing every widget and tapping Done leaves one blank page")
    func removeAllLeavesOnePage() async {
        let only = DashboardPage(placements: [Self.pace])
        let store = makeStore(layout: DashboardLayout(pages: [only]))

        await store.send(.dashboardLongPressed) {
            $0.isEditingDashboard = true
        }
        let emptied = DashboardPage(id: only.id, placements: [])
        await store.send(.removeWidgetTapped(pageID: only.id, widgetID: PaceDashboardWidget.id)) {
            $0.$preferences.withLock { $0.dashboardLayout = DashboardLayout(pages: [emptied]) }
        }
        await store.send(.dashboardEditingDoneTapped) {
            $0.isEditingDashboard = false
        }
        #expect(store.state.dashboardLayout == DashboardLayout(pages: [emptied]))
    }

    /// Entering edit mode and Done both save the layout; it equals the factory one, so the rider
    /// keeps following `.factory` rather than a saved copy of it (#139 review).
    @Test("Entering and leaving edit mode without changes keeps the rider on the factory layout")
    func noChangesKeepsFactory() async {
        let store = makeStore()

        await store.send(.dashboardLongPressed) {
            $0.isEditingDashboard = true
        }
        await store.send(.dashboardEditingDoneTapped) {
            $0.isEditingDashboard = false
        }
        #expect(store.state.preferences.dashboardLayoutOverride == nil)
    }

    /// A ride that ends mid-edit never reaches Done. Its empty pages stay in the saved layout
    /// until the next Done or launch, but the dashboard doesn't show them, and edit mode starts
    /// from what the rider sees so the page index still means the same page.
    @Test("Outside edit mode, empty pages are hidden, and edit mode doesn't bring them back")
    func emptyPagesHiddenOutsideEditMode() async {
        let filled = DashboardPage(placements: [Self.pace])
        let store = makeStore(layout: DashboardLayout(pages: [DashboardPage(placements: []), filled]))

        #expect(store.state.dashboardLayout == DashboardLayout(pages: [filled]))
        await store.send(.dashboardLongPressed) {
            $0.isEditingDashboard = true
            $0.$preferences.withLock { $0.dashboardLayout = DashboardLayout(pages: [filled]) }
        }
    }

    // ── S08 Add Widget (#142) ──────────────────────────────────────────────────

    @Test("Add opens the picker only in edit mode")
    func addOpensPickerOnlyWhileEditing() async {
        let store = makeStore(layout: DashboardLayout(pages: [DashboardPage(placements: [Self.pace])]))

        await store.send(.addWidgetTapped)
        await store.send(.addWidgetPresentationChanged(true))
        await store.send(.dashboardLongPressed) {
            $0.isEditingDashboard = true
        }
        await store.send(.addWidgetTapped) {
            $0.isAddWidgetPresented = true
        }
        await store.send(.addWidgetPresentationChanged(false)) {
            $0.isAddWidgetPresented = false
        }
    }

    @Test("Picking a widget adds it to the page the rider is on, saved, and closes the picker")
    func pickingAddsToVisiblePage() async {
        let first = DashboardPage(placements: [Self.pace])
        let second = DashboardPage(placements: [Self.pace])
        let store = makeStore(layout: DashboardLayout(pages: [first, second]))

        await store.send(.dashboardLongPressed) {
            $0.isEditingDashboard = true
        }
        await store.send(.dashboardPageChanged(1)) {
            $0.dashboardPage = 1
        }
        await store.send(.addWidgetTapped) {
            $0.isAddWidgetPresented = true
        }
        let heartRate = WidgetPlacement(HeartRateDashboardWidget.self, size: .oneByOne, row: 0, column: 1)
        await store.send(.addWidgetSelected(widgetID: HeartRateDashboardWidget.id, size: .oneByOne)) {
            $0.isAddWidgetPresented = false
            $0.$preferences.withLock {
                $0.dashboardLayout = DashboardLayout(pages: [first, DashboardPage(id: second.id, placements: [Self.pace, heartRate])])
            }
        }
    }

    /// The picker dims these; a tap that lands anyway (a stale view) must not touch the layout.
    @Test("Picking a widget the page can't take changes nothing")
    func pickingUnplaceableIsIgnored() async {
        let page = DashboardPage(placements: [Self.pace])
        let store = makeStore(layout: DashboardLayout(pages: [page]))

        await store.send(.dashboardLongPressed) {
            $0.isEditingDashboard = true
        }
        await store.send(.addWidgetTapped) {
            $0.isAddWidgetPresented = true
        }
        await store.send(.addWidgetSelected(widgetID: PaceDashboardWidget.id, size: .oneByOne))
        await store.send(.addWidgetSelected(widgetID: MapDashboardWidget.id, size: .oneByOne))
    }

    @Test("Without the picker up, a pick or Empty page is ignored")
    func pickWithoutPickerIsIgnored() async {
        let store = makeStore(layout: DashboardLayout(pages: [DashboardPage(placements: [Self.pace])]))

        await store.send(.dashboardLongPressed) {
            $0.isEditingDashboard = true
        }
        await store.send(.addWidgetSelected(widgetID: HeartRateDashboardWidget.id, size: .oneByOne))
        await store.send(.addEmptyPageTapped)
    }

    @Test("Empty page goes after the page the rider is on, takes them to it, and Done prunes it unused")
    func emptyPageInsertsAfterVisiblePage() async {
        let first = DashboardPage(placements: [Self.pace])
        let second = DashboardPage(placements: [Self.speed])
        let store = makeStore(layout: DashboardLayout(pages: [first, second]))
        let inserted = DashboardPage(id: insertedPageID, placements: [])

        await store.send(.dashboardLongPressed) {
            $0.isEditingDashboard = true
        }
        await store.send(.addWidgetTapped) {
            $0.isAddWidgetPresented = true
        }
        await store.send(.addEmptyPageTapped) {
            $0.isAddWidgetPresented = false
            $0.dashboardPage = 1
            $0.$preferences.withLock { $0.dashboardLayout = DashboardLayout(pages: [first, inserted, second]) }
        }
        // Back to the page it was inserted from, not on to the page after it (#142 review).
        await store.send(.dashboardEditingDoneTapped) {
            $0.isEditingDashboard = false
            $0.$preferences.withLock { $0.dashboardLayout = DashboardLayout(pages: [first, second]) }
            $0.dashboardPage = 0
        }
    }

    /// SwiftUI won't show the finish alert from a dashboard already showing the picker, and
    /// auto-end fires only once (#142 review).
    @Test("Auto-end closes the Add Widget sheet so its finish alert can show")
    func autoEndClosesPicker() async {
        let store = makeStore(layout: DashboardLayout(pages: [DashboardPage(placements: [Self.pace])]))

        await store.send(.dashboardLongPressed) {
            $0.isEditingDashboard = true
        }
        await store.send(.addWidgetTapped) {
            $0.isAddWidgetPresented = true
        }
        store.exhaustivity = .off(showSkippedAssertions: false)
        await store.send(.autoEndTriggered)
        await store.receive(\.finishTapped) {
            $0.isAddWidgetPresented = false
        }
        #expect(store.state.finishAlert != nil)
    }

    @Test("Empty page from an empty page adds nothing")
    func emptyPageFromEmptyPageIsIgnored() async {
        let only = DashboardPage(placements: [Self.pace])
        let store = makeStore(layout: DashboardLayout(pages: [only]))

        await store.send(.dashboardLongPressed) {
            $0.isEditingDashboard = true
        }
        await store.send(.removeWidgetTapped(pageID: only.id, widgetID: PaceDashboardWidget.id)) {
            $0.$preferences.withLock { $0.dashboardLayout = DashboardLayout(pages: [DashboardPage(id: only.id, placements: [])]) }
        }
        await store.send(.addWidgetTapped) {
            $0.isAddWidgetPresented = true
        }
        await store.send(.addEmptyPageTapped)
    }

    // ── S08 from an empty cell (#368) ──────────────────────────────────────────

    @Test("An empty cell opens the picker only in edit mode, and only when it's empty")
    func emptyCellOpensPickerOnlyWhileEditing() async {
        let page = DashboardPage(placements: [Self.pace])
        let other = DashboardPage(placements: [Self.pace])
        let store = makeStore(layout: DashboardLayout(pages: [page, other]))

        await store.send(.emptyCellTapped(pageID: page.id, cell: DashboardGrid.Cell(row: 3, column: 1)))
        await store.send(.dashboardLongPressed) {
            $0.isEditingDashboard = true
        }
        await store.send(.emptyCellTapped(pageID: page.id, cell: DashboardGrid.Cell(row: 0, column: 0)))
        // A tap from a page the rider isn't on: the sheet would add to the wrong page.
        await store.send(.emptyCellTapped(pageID: other.id, cell: DashboardGrid.Cell(row: 3, column: 1)))
        await store.send(.emptyCellTapped(pageID: page.id, cell: DashboardGrid.Cell(row: 3, column: 1))) {
            $0.addWidgetCell = DashboardGrid.Cell(row: 3, column: 1)
            $0.isAddWidgetPresented = true
        }
        // The cell stays set as the sheet slides away, so it doesn't redraw as Add's sheet.
        await store.send(.addWidgetPresentationChanged(false)) {
            $0.isAddWidgetPresented = false
        }
    }

    @Test("Picking from an empty cell puts the widget's top-left there, saved, and closes the picker")
    func pickingFromCellAddsThere() async {
        let page = DashboardPage(placements: [Self.pace])
        let store = makeStore(layout: DashboardLayout(pages: [page]))

        await store.send(.dashboardLongPressed) {
            $0.isEditingDashboard = true
        }
        await store.send(.emptyCellTapped(pageID: page.id, cell: DashboardGrid.Cell(row: 4, column: 0))) {
            $0.addWidgetCell = DashboardGrid.Cell(row: 4, column: 0)
            $0.isAddWidgetPresented = true
        }
        // At the tapped cell, not Add's first open spot, which a 2×1 would find at row 1.
        let cadence = WidgetPlacement(CadenceDashboardWidget.self, size: .twoByOne, row: 4, column: 0)
        await store.send(.addWidgetSelected(widgetID: CadenceDashboardWidget.id, size: .twoByOne)) {
            $0.isAddWidgetPresented = false
            $0.$preferences.withLock {
                $0.dashboardLayout = DashboardLayout(pages: [DashboardPage(id: page.id, placements: [Self.pace, cadence])])
            }
        }
    }

    /// The picker hides what doesn't fit at the cell; a tap that lands anyway must not shift it.
    @Test("From a right-hand cell, a 2×1 is refused rather than shifted left")
    func pickingFromCellRefusesWhatDoesNotFit() async {
        let page = DashboardPage(placements: [Self.pace])
        let store = makeStore(layout: DashboardLayout(pages: [page]))

        await store.send(.dashboardLongPressed) {
            $0.isEditingDashboard = true
        }
        await store.send(.emptyCellTapped(pageID: page.id, cell: DashboardGrid.Cell(row: 2, column: 1))) {
            $0.addWidgetCell = DashboardGrid.Cell(row: 2, column: 1)
            $0.isAddWidgetPresented = true
        }
        await store.send(.addWidgetSelected(widgetID: CadenceDashboardWidget.id, size: .twoByOne))
    }

    @Test("Add after an empty cell goes back to the first open spot, and Empty page isn't offered from a cell")
    func addAfterCellResetsTarget() async {
        let page = DashboardPage(placements: [Self.pace])
        let store = makeStore(layout: DashboardLayout(pages: [page]))

        await store.send(.dashboardLongPressed) {
            $0.isEditingDashboard = true
        }
        await store.send(.emptyCellTapped(pageID: page.id, cell: DashboardGrid.Cell(row: 2, column: 1))) {
            $0.addWidgetCell = DashboardGrid.Cell(row: 2, column: 1)
            $0.isAddWidgetPresented = true
        }
        await store.send(.addEmptyPageTapped)
        await store.send(.addWidgetTapped) {
            $0.addWidgetCell = nil
        }
    }

    // ── S07 move by drag (#367) ────────────────────────────────────────────────

    @Test("A move to an empty spot, and a swap with a same-size widget, save at once")
    func moveAndSwapSave() async {
        let heartRate = WidgetPlacement(HeartRateDashboardWidget.self, size: .oneByOne, row: 0, column: 1)
        let page = DashboardPage(placements: [Self.pace, heartRate])
        let store = makeStore(layout: DashboardLayout(pages: [page]))

        await store.send(.dashboardLongPressed) {
            $0.isEditingDashboard = true
        }
        await store.send(.moveWidget(pageID: page.id, widgetID: PaceDashboardWidget.id, to: DashboardGrid.Cell(row: 4, column: 0))) {
            $0.$preferences.withLock {
                $0.dashboardLayout = DashboardLayout(pages: [DashboardPage(id: page.id, placements: [
                    WidgetPlacement(PaceDashboardWidget.self, size: .oneByOne, row: 4, column: 0), heartRate,
                ])])
            }
        }
        await store.send(.moveWidget(pageID: page.id, widgetID: HeartRateDashboardWidget.id, to: DashboardGrid.Cell(row: 4, column: 0))) {
            $0.$preferences.withLock {
                $0.dashboardLayout = DashboardLayout(pages: [DashboardPage(id: page.id, placements: [
                    WidgetPlacement(PaceDashboardWidget.self, size: .oneByOne, row: 0, column: 1),
                    WidgetPlacement(HeartRateDashboardWidget.self, size: .oneByOne, row: 4, column: 0),
                ])])
            }
        }
    }

    @Test("A refused drop leaves the layout as it was, and outside edit mode a move is ignored")
    func refusedOrOutsideEditModeMoveIsIgnored() async {
        let cadence = WidgetPlacement(CadenceDashboardWidget.self, size: .twoByOne, row: 1, column: 0)
        let page = DashboardPage(placements: [Self.pace, cadence])
        let store = makeStore(layout: DashboardLayout(pages: [page]))

        await store.send(.moveWidget(pageID: page.id, widgetID: PaceDashboardWidget.id, to: DashboardGrid.Cell(row: 4, column: 0)))
        await store.send(.dashboardLongPressed) {
            $0.isEditingDashboard = true
        }
        // A 1×1 onto a 2×1, and off the grid.
        await store.send(.moveWidget(pageID: page.id, widgetID: PaceDashboardWidget.id, to: DashboardGrid.Cell(row: 1, column: 0)))
        await store.send(.moveWidget(pageID: page.id, widgetID: PaceDashboardWidget.id, to: DashboardGrid.Cell(row: 7, column: 0)))
    }

    /// S08's sections reopen as the rider left them (#517): collapsing one writes the preference,
    /// so the next sheet, ride and launch see it too.
    @Test("Collapsing or expanding an Add Widget section writes the saved preference")
    func addWidgetCollapsedCategoriesWritePreference() async {
        let store = makeStore()

        await store.send(.addWidgetCollapsedCategoriesChanged([.route])) {
            $0.$preferences.withLock { $0.collapsedWidgetCategories = [.route] }
        }
        await store.send(.addWidgetCollapsedCategoriesChanged([])) {
            $0.$preferences.withLock { $0.collapsedWidgetCategories = [] }
        }
    }
}

@MainActor
@Suite("ActiveRideFeature — bell (#492)")
struct ActiveRideBellTests {

    @Test("The Bell button rings the bell once and changes nothing else")
    func bellTappedRingsTheBell() async {
        let rings = LockIsolated(0)
        var audio = AudioClient.testValue
        audio.playBell = { rings.withValue { $0 += 1 } }
        let store = TestStore(initialState: ActiveRideFeature.State(recordingState: .active)) {
            ActiveRideFeature()
        } withDependencies: {
            $0.audioClient = audio
        }

        await store.send(.bellTapped)
        await store.finish()
        #expect(rings.value == 1)
    }
}
