#if DEBUG && targetEnvironment(simulator)
import ComposableArchitecture
import Foundation

extension Replay {
    /// Replaces every client that reaches a sensor, the network, the disk or the rider's accounts.
    func install() {
        let stores = PersistenceClient.live(
            coreDataContainer: CoreDataStack(inMemory: true).container,
            modelContainer: SwiftDataStack(inMemory: true).container
        )
        let seeding = Task { try await seed(stores) }
        var persistence = stores
        // The app asks for these as it launches; the ride has to be there first.
        persistence.fetchResumableRide = {
            try await seeding.value
            return try await stores.fetchResumableRide()
        }
        persistence.fetchRides = {
            try await seeding.value
            return try await stores.fetchRides()
        }
        persistence.fetchRoutes = {
            try await seeding.value
            return try await stores.fetchRoutes()
        }

        prepareDependencies { [persistence] in
            $0.defaultFileStorage = .inMemory
            $0.gpxDocumentsDirectory = .temporaryDirectory.appending(component: "Replay", directoryHint: .isDirectory)
            $0.persistenceClient = persistence
            $0.continuousClock = clock
            $0.date = DateGenerator { [clock] in clock.date }
            $0.entitlements = .unlocked
            $0.permissionsClient = .mock(
                initial: Dictionary(uniqueKeysWithValues: PermissionDomain.allCases.map { ($0, .granted) })
            )
            $0.healthKitClient = .mock(
                restingHeartRate: 54, dateOfBirth: DateComponents(year: 1986, month: 6, day: 1),
                bodyMassKilograms: 75, biologicalSex: .male
            )
            $0.weatherClient = weather
            $0.locationClient = location
            $0.altimeterClient = altimeter
            $0.bleHRClient = heartRate
            $0.bleCSCClient = speedAndCadence
            $0.variaRadarClient = radar
            $0.rideEndIntentClient = .inMemory()
            $0.liveActivityClient = .testValue
            $0.audioClient = .testValue
            $0.hapticsClient = .testValue
            $0.screenClient = .testValue
            $0.keychain = .inMemory()
            $0.stravaAuth = .testValue
            $0.strava = .testValue
            $0.overpassClient = .testValue
            $0.geocodingClient = .testValue
            $0.networkStatus = .testValue
            $0.weatherNarrativeClient = .testValue
            $0.routeNarrativeClient = .testValue
            $0.sharedRouteInbox = .testValue
        }

        @Shared(.appPreferences) var preferences
        $preferences.withLock {
            $0.hasCompletedOnboarding = true
            $0.hasCompletedWelcomeStep = true
            $0.preferredUnit = .imperial
            $0.dashboardLayoutOverride = layout
            $0.pairedSensors = Self.sensors
        }
    }

    // MARK: - Stores

    /// The ride: up to the moment and still going, for the app to resume, or over and in the history.
    private func seed(_ stores: PersistenceClient) async throws {
        let route = try await stores.importRoute(ImportedRoute(
            name: Self.rideName, terrainDescription: nil, coordinates: ride.routeCoordinates, cuePoints: []
        ))
        let id = screen.isRiding ? Self.rideId : Self.finishedRideId
        let recorded = screen.isRiding ? ride.before(startsAt) : ride
        var summary = recorded.summary(rideId: id, startedAt: startedAt)
        summary.routeProgressMeters = RouteGeometry.distanceMeters(recorded.routeCoordinates)
        try await stores.createRide(id, startedAt, RouteReference(id: route.id, name: Self.rideName))
        try await stores.flushTrackPoints(recorded.trackPoints(rideId: id, startedAt: startedAt))
        try await stores.appendVehiclePassEvents(recorded.passEvents(rideId: id, startedAt: startedAt))
        guard !screen.isRiding else { return try await stores.updateRideSummary(summary) }
        let end = startedAt.addingTimeInterval(recorded.seconds.last?.offset ?? 0)
        try await stores.finalizeRide(id, end, summary, nil, .none)
        try await stores.renameRide(id, Self.rideName)
    }

    // MARK: - Dashboard

    /// The factory's first page, and a second for the climb. `cruise` is past the route's last turn,
    /// so Distance Remaining stands in for a Directions with nothing to say.
    private var layout: DashboardLayout {
        var first = DashboardLayout.factory.pages[0]
        if moment == .cruise {
            first.placements = first.placements.map {
                $0.widgetID == DirectionsDashboardWidget.id
                    ? WidgetPlacement(DistanceRemainingDashboardWidget.self, size: $0.size, row: $0.row, column: $0.column)
                    : $0
            }
        }
        var second = Self.climbPage
        // Room for the big widgets, which Add Widget dims when they don't fit.
        if screen == .addWidget { second.placements.removeAll { $0.row > 1 } }
        return DashboardLayout(pages: [first, second])
    }

    private static let climbPage =
        DashboardPage(placements: [
            WidgetPlacement(RouteElevationDashboardWidget.self, size: .twoByOne, row: 0, column: 0),
            WidgetPlacement(ClimbDashboardWidget.self, size: .twoByOne, row: 1, column: 0),
            WidgetPlacement(AscentDashboardWidget.self, size: .oneByOne, row: 2, column: 0),
            WidgetPlacement(DescentDashboardWidget.self, size: .oneByOne, row: 2, column: 1),
            WidgetPlacement(WeatherDashboardWidget.self, size: .twoByOne, row: 3, column: 0),
            WidgetPlacement(GradeDashboardWidget.self, size: .oneByOne, row: 4, column: 0),
            WidgetPlacement(DistanceRemainingDashboardWidget.self, size: .oneByOne, row: 4, column: 1),
            WidgetPlacement(SunsetDashboardWidget.self, size: .oneByOne, row: 5, column: 0),
            WidgetPlacement(ETADashboardWidget.self, size: .oneByOne, row: 5, column: 1),
        ])

    // MARK: - Sensors

    private static let radarID = UUID(uuidString: "00000000-0000-0000-0000-00000000DA01")!
    private static let strapID = UUID(uuidString: "00000000-0000-0000-0000-0000000000B1")!
    private static let comboID = UUID(uuidString: "00000000-0000-0000-0000-00000000C5C1")!

    private static let sensors = [
        PairedSensor(peripheralID: radarID, role: .radar, displayName: "Radar"),
        PairedSensor(peripheralID: strapID, role: .heartRate, displayName: "Heart Rate Strap"),
        PairedSensor(peripheralID: comboID, role: .speed, displayName: "Speed Sensor"),
        PairedSensor(peripheralID: comboID, role: .cadence, displayName: "Speed Sensor"),
    ]

    /// The seconds the replay plays, each at its place in the replay and half a second off the
    /// ride's tick, so a reading never races it.
    private func played<Value: Sendable>(
        _ value: (_ index: Int, ReplayRide.Second) -> Value?
    ) -> [(offset: Duration, value: Value)] {
        ride.seconds.enumerated().compactMap { index, second in
            let offset = second.offset - startsAt + 0.5
            guard (0...playing).contains(offset), let value = value(index, second) else { return nil }
            return (.seconds(offset), value)
        }
    }

    /// One value now, and the stream left open.
    private static func steady<Value: Sendable>(_ value: Value) -> AsyncStream<Value> {
        let (stream, continuation) = AsyncStream<Value>.makeStream()
        continuation.yield(value)
        // Held by the stream's own termination handler; dropping it would end the stream.
        continuation.onTermination = { _ in _ = continuation }
        return stream
    }

    private var location: LocationClient {
        let fixes = played { index, second in
            LocationUpdate(
                coordinate: Coordinate(latitude: second.latitude, longitude: second.longitude),
                altitude: second.altitudeMeters, verticalAccuracy: 3, speed: second.speedMPS, speedAccuracy: 0.3,
                horizontalAccuracy: 4, heading: ride.course(at: index),
                timestamp: startedAt.addingTimeInterval(second.offset)
            )
        }
        let here = fixes.first?.value.coordinate
        return LocationClient(
            startUpdates: { [clock] in clock.stream(fixes) },
            stopUpdates: { },
            currentCoordinate: { here },
            currentCoordinateWithin: { _ in here }
        )
    }

    private var altimeter: AltimeterClient {
        let readings = played { _, second in
            second.altitudeMeters.map { AltimeterReading.absolute(meters: $0, accuracy: 1, barometerMeters: $0) }
        }
        return AltimeterClient(updates: { [clock] in clock.stream(readings) }, isAvailable: { true })
    }

    private var heartRate: BLEHRClient {
        let readings = played { _, second in second.heartRateBPM }
        var client = BLEHRClient.testValue
        client.heartRate = { [clock] in clock.stream(readings) }
        client.pairingStatus = { Self.steady(true) }
        client.batteryLevel = { Self.steady(86) }
        return client
    }

    private var speedAndCadence: BLECSCClient {
        let speeds = played { _, second in second.speedMPS }
        let cadences = played { _, second in second.cadenceRPM.map(Double.init) }
        var client = BLECSCClient.testValue
        client.speed = { [clock] in clock.stream(speeds) }
        client.cadence = { [clock] in clock.stream(cadences) }
        client.connectionState = { _ in Self.steady(.active) }
        client.sensorName = { _ in Self.steady("Speed Sensor") }
        client.batteryLevel = { _ in Self.steady(92) }
        return client
    }

    private var radar: VariaRadarClient {
        let passes = ride.passes.map {
            ReplayRadar.Pass(offset: $0.offset, riderSpeedKph: $0.riderSpeedKph, passSpeedKph: $0.passSpeedKph)
        }
        // Off the tick, as the other sensors are.
        let frames = stride(from: 0.1, through: playing, by: ReplayRadar.frameInterval).map { offset in
            (offset: Duration.seconds(offset), value: ReplayRadar.targets(at: startsAt + offset, passes: passes))
        }
        var client = VariaRadarClient.testValue
        client.radarTargets = { [clock] in clock.stream(frames) }
        client.connectionState = { Self.steady(.active) }
        client.batteryLevel = { Self.steady(78) }
        return client
    }

    // MARK: - Weather

    /// A clear, cool October morning on the ridge.
    private var weather: WeatherClient {
        func reading(hour: Int) -> WeatherReading {
            WeatherReading(
                date: Calendar.current.dateInterval(of: .hour, for: clock.startDate)!.start
                    .addingTimeInterval(Double(hour) * 3600),
                temperature: Measurement(value: 56 + 2 * Double(min(hour, 5)), unit: .fahrenheit),
                windSpeed: Measurement(value: 7 + Double(hour % 3), unit: .milesPerHour),
                windDirection: Measurement(value: 290, unit: .degrees),
                humidity: 0.58, condition: hour < 3 ? .clear : .partlyCloudy,
                precipitationChance: hour == 0 ? nil : 0, isDaylight: true
            )
        }
        let hourly = (0..<9).map(reading)
        return WeatherClient(
            current: { _ in hourly[0] },
            forecast: { _ in WeatherForecast(current: hourly[0], hourly: hourly) },
            attribution: { .fixture }
        )
    }
}
#endif
