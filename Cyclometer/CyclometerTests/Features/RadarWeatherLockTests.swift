import ComposableArchitecture
import Foundation
import Testing
@testable import Cyclometer

extension WeatherClient {
    /// Fails the test on any call: WeatherKit bills each one (#792).
    static var neverCalled: WeatherClient {
        WeatherClient(
            current: unimplemented("WeatherClient.current"),
            forecast: unimplemented("WeatherClient.forecast"),
            attribution: unimplemented("WeatherClient.attribution")
        )
    }
}

/// #792 in the ride: while Free it asks WeatherKit for nothing and its radar is silent, going by the
/// ride's own access rather than the app's.
@MainActor
@Suite("ActiveRideFeature — radar and weather locks")
struct RadarWeatherLockTests {

    private static let now = WeatherReading.fixtureNow
    private static let approaching = RadarTarget(
        id: VariaRadarClient.vehicleSlotIDs[0], relativeVelocityMPS: 15, rangeMetres: 30, threatLevel: .danger
    )
    private static let fix = LocationUpdate(
        coordinate: Coordinate(latitude: 36.05, longitude: -80),
        altitude: 100, speed: 6, horizontalAccuracy: 5, heading: 90, timestamp: now
    )

    private func state(hasFullAccess: Bool, route: Bool = false) throws -> ActiveRideFeature.State {
        var state = ActiveRideFeature.State(recordingState: .active)
        state.hasFullAccess = hasFullAccess
        state.isDashboardVisible = true
        if route {
            let path = RouteFixtures.path(legs: [(0, 100_000)], spacingMeters: 100)
            state.navigation.activeRoute = try #require(NavigationRoute(coordinates: path, maneuvers: []))
            state.route = RouteReference(id: UUID(0), name: "Out")
        }
        return state
    }

    /// `alerts` records every haptic and tone.
    private func makeStore(
        _ state: ActiveRideFeature.State,
        weather: WeatherClient = .testValue,
        clock: TestClock<Duration> = TestClock(),
        alerts: LockIsolated<[String]> = LockIsolated([])
    ) -> TestStoreOf<ActiveRideFeature> {
        var haptics = HapticsClient.testValue
        haptics.playAllClear = { alerts.withValue { $0.append("haptic all clear") } }
        haptics.playAdvisory = { alerts.withValue { $0.append("haptic advisory") } }
        haptics.playWarning = { alerts.withValue { $0.append("haptic warning") } }
        haptics.playDanger = { alerts.withValue { $0.append("haptic danger") } }
        var audio = AudioClient.testValue
        audio.playAllClear = { alerts.withValue { $0.append("tone all clear") } }
        audio.playWarning = { alerts.withValue { $0.append("tone warning") } }
        audio.playDanger = { alerts.withValue { $0.append("tone danger") } }
        let storage = FileStorage.inMemory
        let store = withDependencies {
            $0.defaultFileStorage = storage
        } operation: {
            TestStore(initialState: state) {
                ActiveRideFeature()
            } withDependencies: {
                $0.defaultFileStorage = storage
                $0.date = .constant(Self.now)
                $0.continuousClock = clock
                $0.weatherClient = weather
                $0.hapticsClient = haptics
                $0.audioClient = audio
                $0.persistenceClient = .mock()
            }
        }
        store.exhaustivity = .off
        return store
    }

    // MARK: Weather

    @Test("A Free ride's fixes ask WeatherKit for nothing, with a route or without", arguments: [false, true])
    func freeRideAsksForNoWeather(route: Bool) async throws {
        let store = makeStore(try state(hasFullAccess: false, route: route), weather: .neverCalled)
        await store.send(.locationUpdated(Self.fix))
        await store.skipInFlightEffects(strict: false)
        #expect(!store.state.weather.isFetching)
        #expect(store.state.weather.lastAttemptAt == nil)
    }

    /// The backstop: even with a forecast in hand, nothing along the route is asked about.
    @Test("A Free ride has no route to ask about")
    func freeRideHasNoWeatherRoute() throws {
        #expect(ActiveRideFeature.weatherRoute(try state(hasFullAccess: false, route: true)) == nil)
        #expect(ActiveRideFeature.weatherRoute(try state(hasFullAccess: true, route: true)) != nil)
    }

    /// A ride begun in the trial and one unlocked mid-ride are alike here: the ride has access.
    @Test("With the ride's access, the next fix fetches")
    func unlockedRideFetches() async throws {
        let store = makeStore(try state(hasFullAccess: true))
        await store.send(.locationUpdated(Self.fix))
        await store.receive(\.weather.forecastLoaded)
        #expect(store.state.weather.forecast(at: Self.now) == .fixture)
        await store.skipInFlightEffects(strict: false)
    }

    // MARK: Radar

    @Test("A Free ride's radar connects, but shows, counts and alerts nothing")
    func freeRadarIsSilent() async throws {
        let alerts = LockIsolated<[String]>([])
        let store = makeStore(try state(hasFullAccess: false), alerts: alerts)
        await store.send(.radarConnectionChanged(.active))
        await store.send(.radarTargetsUpdated([Self.approaching]))
        await store.finish()

        #expect(store.state.isRadarSidebarVisible, "the lock has a lane to show in")
        #expect(store.state.radarTargets.isEmpty)
        #expect(store.state.vehiclePassTracking.isEmpty)
        #expect(store.state.vehiclePassCount == nil, "no radar, rather than a radar that saw no cars")
        #expect(alerts.value.isEmpty)
    }

    @Test("A Free ride losing its radar is silent; a ride with access gets the advisory", arguments: [false, true])
    func linkLoss(hasFullAccess: Bool) async throws {
        let alerts = LockIsolated<[String]>([])
        let clock = TestClock()
        let store = makeStore(try state(hasFullAccess: hasFullAccess), clock: clock, alerts: alerts)
        await store.send(.radarConnectionChanged(.active))
        await store.send(.radarConnectionChanged(.reconnecting))
        await clock.advance(by: .seconds(10))
        await store.receive(\.radarReconnectTimedOut)
        await store.finish()
        #expect(alerts.value == (hasFullAccess ? ["haptic advisory"] : []))
    }

    /// A resumed ride assumes access until the entitlement answers. The Danger tone repeats until
    /// another level replaces it, and no later frame would.
    @Test("Access resolving to Free clears a car already on screen and stops its tone")
    func accessResolvedToFreeStopsTheAlert() async throws {
        let alerts = LockIsolated<[String]>([])
        let clock = TestClock()
        var initial = try state(hasFullAccess: false)
        initial.radarTargets = [Self.approaching]
        initial.alertOrchestrator.activeAlertLevel = .danger
        let store = makeStore(initial, clock: clock, alerts: alerts)

        await store.send(.radarTargetsUpdated([Self.approaching]))
        await store.receive(\.alertOrchestrator.hardDisconnected)
        #expect(store.state.radarTargets.isEmpty)
        #expect(store.state.alertOrchestrator.activeAlertLevel == .clear)
        // Once cleared, later frames do nothing.
        await store.send(.radarTargetsUpdated([Self.approaching]))
        await store.finish()
        #expect(alerts.value.isEmpty)
    }

    /// The radar can connect before the launch's guess of full access is corrected.
    @Test("Access resolving to Free takes back a count that hadn't started, and keeps one that had", arguments: [0, 3])
    func accessResolvedToFreeCount(passes: Int) async throws {
        var initial = try state(hasFullAccess: true)
        initial.vehiclePassCount = passes == 0 ? nil : passes
        let store = makeStore(initial)
        await store.send(.radarConnectionChanged(.active))
        #expect(store.state.vehiclePassCount == passes)

        var resolved = store.state
        resolved.hasFullAccess = false
        let free = makeStore(resolved)
        await free.send(.radarTargetsUpdated([]))
        #expect(free.state.vehiclePassCount == (passes == 0 ? nil : passes))
    }

    @Test("With access and the radar already up, the next frame shows the car, alerts, and counts from zero")
    func unlockMidRideStartsTheRadar() async throws {
        let alerts = LockIsolated<[String]>([])
        // As an unlock leaves it: connected while Free, so nothing counted yet.
        var initial = try state(hasFullAccess: true)
        initial.isRadarPaired = true
        initial.wasRadarEverPaired = true
        initial.radarConnectionState = .active
        let store = makeStore(initial, alerts: alerts)

        await store.send(.radarTargetsUpdated([Self.approaching]))
        await store.receive(\.alertOrchestrator.alertLevelChanged)
        #expect(store.state.radarTargets == [Self.approaching])
        #expect(store.state.vehiclePassCount == 0)
        await store.skipInFlightEffects(strict: false)
        #expect(!alerts.value.isEmpty)
    }

    // MARK: Locks

    @Test("Each lock opens the paywall on its own feature", arguments: [GatedFeature.radar, .weather])
    func lockOpensPaywall(_ feature: GatedFeature) async throws {
        let store = makeStore(try state(hasFullAccess: false))
        await store.send(.unlockTapped(feature))
        #expect(store.state.paywall == PaywallFeature.State(feature: feature))
    }

    @Test("While Free the Sensors button and sheet lock the radar, and only the radar", arguments: [false, true])
    func sensorRows(hasFullAccess: Bool) throws {
        let storage = FileStorage.inMemory
        try withDependencies {
            $0.defaultFileStorage = storage
        } operation: {
            let state = try state(hasFullAccess: hasFullAccess)
            state.$preferences.withLock {
                $0.pairedSensors = [
                    PairedSensor(peripheralID: UUID(0), role: .radar, displayName: "Varia RTL515"),
                    PairedSensor(peripheralID: UUID(1), role: .heartRate, displayName: "HRM-Pro"),
                ]
            }
            let devices = state.sensorDevices
            #expect(devices.count == 2)
            #expect(devices.filter(\.isLocked).map(\.name) == (hasFullAccess ? [] : ["Varia RTL515"]))
            // Neither is connected; a locked radar isn't the rider's to fix.
            #expect(devices.filter(\.needsAttention).map(\.name).contains("Varia RTL515") == hasFullAccess)
        }
    }
}
