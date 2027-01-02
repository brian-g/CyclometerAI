import ComposableArchitecture
import Foundation
import Testing
@testable import Cyclometer

/// S15 — Ride Detail reading the ride's own track, aggregates and passes rather than
/// the fabricated preview data it used to show (#251).
///
/// The three reads in `.task` are merged, so these tests assert on state once all have settled —
/// `finish()` then `skipReceivedActions()`, for the reason `RouteDetailFeatureTests` spells out.
@MainActor
@Suite("RideDetailFeature")
struct RideDetailFeatureTests {

    // MARK: Harness

    nonisolated private static let summary = RideListSummary(
        id: UUID(), title: "River Loop", startedAt: Date(timeIntervalSince1970: 1_700_000_000),
        distanceMeters: 36_050, durationSeconds: 4_712
    )

    private func makeStore(
        persistenceClient: PersistenceClient,
        healthKitClient: HealthKitClient = .testValue
    ) -> TestStoreOf<RideDetailFeature> {
        let storage = FileStorage.inMemory
        return withDependencies {
            $0.defaultFileStorage = storage
        } operation: {
            TestStore(initialState: RideDetailFeature.State(summary: Self.summary)) {
                RideDetailFeature()
            } withDependencies: {
                $0.persistenceClient = persistenceClient
                $0.healthKitClient = healthKitClient
                // The 220 − age estimate reads it.
                $0.date = .constant(Date(timeIntervalSince1970: 1_750_000_000))
                $0.defaultFileStorage = storage
            }
        }
    }

    /// `count` seconds heading north, climbing a metre a second, over two stretches of riding.
    nonisolated static func track(
        count: Int = 20,
        heartRate: (Int) -> Int? = { 120 + $0 },
        cadence: Int? = 90,
        altitude: (Int) -> Double? = { 250 + Double($0) },
        speed: (Int) -> Double = { _ in 6 }
    ) -> [TrackPointDTO] {
        (0..<count).map { second in
            TrackPointDTO(
                rideId: summary.id,
                timestamp: Date(timeIntervalSince1970: 1_700_000_000 + Double(second)),
                latitude: 45 + Double(second) * 0.0001,
                longitude: -93,
                altitudeMeters: altitude(second),
                horizontalAccuracyMeters: 5,
                speedMPS: speed(second),
                speedSource: .gps,
                heartRateBPM: heartRate(second),
                heartRateSource: heartRate(second) == nil ? .none : .bleHR,
                cadenceRPM: cadence,
                segmentIndex: second < count / 2 ? 0 : 1
            )
        }
    }

    /// `track` on a trainer (#831): the wheel sensor counts the distance while GPS stays put.
    nonisolated static func indoorTrack(
        count: Int = 200,
        heartRate: (Int) -> Int? = { 120 + $0 % 60 },
        altitude: (Int) -> Double? = { 250 + Double($0) },
        speed: (Int) -> Double = { _ in 6 }
    ) -> [TrackPointDTO] {
        track(count: count, heartRate: heartRate, altitude: altitude, speed: speed).map { point in
            var point = point
            point.latitude = 45
            point.speedSource = .bleWheel
            return point
        }
    }

    private static let pass = VehiclePassEventDTO(
        rideId: summary.id, timestamp: Date(timeIntervalSince1970: 1_700_000_005),
        latitude: 45.0005, longitude: -93, alertLevelAtPass: .caution,
        riderSpeedKph: 22, estimatedPassSpeedKph: 61
    )

    private static let stats = RideStats(
        averageSpeedMPS: 6, maxSpeedMPS: 11, averageCadenceRPM: 90, maxCadenceRPM: 104, vehiclePassCount: 1
    )

    private func load(_ store: TestStoreOf<RideDetailFeature>) async {
        store.exhaustivity = .off
        await store.send(.task)
        await store.finish()
        await store.skipReceivedActions()
    }

    // MARK: Loading

    @Test("task loads the track per segment, its metric series, the stats and the passes")
    func taskLoadsEverything() async {
        let points = Self.track()
        let store = makeStore(persistenceClient: .mock(
            trackPoints: [Self.summary.id: points],
            rideStats: [Self.summary.id: Self.stats],
            vehiclePassEvents: [Self.summary.id: [Self.pass]]
        ))

        await load(store)

        #expect(store.state.trackSegments == RideMapThumbnail.drawableSegments(points))
        #expect(store.state.trackSegments.count == 2)
        // `altimeterClient.testValue` has no barometer, so the replay guesses GPS.
        #expect(store.state.track == RideDetailTrack(points: points, altitudeSource: .gps))
        #expect(store.state.track?.heartRate.map(\.bpm) == Array(120..<140))
        #expect(store.state.track?.altitude.first?.meters == 250)
        #expect(store.state.track?.altitude.last?.meters == 269)
        #expect(store.state.stats == Self.stats)
        #expect(store.state.vehiclePasses == [Self.pass])
    }

    /// The summary doesn't say the ride is indoor, as from S20's Previous Rides: the track does.
    @Test("an indoor ride shows no map, climbing, passes, route or elevation (#831)")
    func indoorRideLeavesOutTheOutdoors() async {
        let route = RouteSummary.previewRoutes[1]
        var stats = Self.stats
        stats.ascentMeters = 40
        stats.descentMeters = 38
        stats.averageHeartRateBPM = 140
        stats.routeId = route.id
        stats.routeName = route.name
        let store = makeStore(persistenceClient: .mock(
            trackPoints: [Self.summary.id: Self.indoorTrack()],
            rideStats: [Self.summary.id: stats],
            routes: [route]
        ))

        await load(store)

        #expect(store.state.isIndoor)
        #expect(store.state.trackSegments.isEmpty)
        #expect(!store.state.reservesMapHeader)
        #expect(store.state.route == route)
        #expect(store.state.linkedRoute == nil)
        #expect(store.state.elevationMetrics == nil)
        let shown = store.state.shownStats
        #expect(shown?.ascentMeters == nil)
        #expect(shown?.descentMeters == nil)
        #expect(shown?.vehiclePassCount == nil)
        #expect(shown?.routeName == nil)
        // The rest stays, without the elevation shading behind it.
        #expect(shown?.averageCadenceRPM == 90)
        #expect(store.state.track?.speed.isEmpty == false)
        #expect(store.state.heartRateMetrics?.altitudeHistory == [])
        #expect(store.state.rideMetrics?.altitudeHistory == [])
        #expect(store.state.cadence?.detail.altitudeSamples == [])
    }

    // MARK: Weather (#151)

    @Test("The recorded weather arrives with the stats, the wind split once the track is in too")
    func weatherLoads() async {
        let points = Self.track(count: 120)
        var stats = Self.stats
        // `track` heads north: a northerly is all headwind.
        stats.weather = [RideWeatherSample(date: Self.summary.startedAt, temperatureCelsius: 15, humidity: 0.6,
                                           windSpeedMPS: 4, windFromDegrees: 0, condition: .cloudy)]
        let store = makeStore(persistenceClient: .mock(
            trackPoints: [Self.summary.id: points],
            rideStats: [Self.summary.id: stats]
        ))

        await load(store)

        #expect(store.state.stats?.weather == stats.weather)
        #expect(store.state.windExposure == .shares(headwind: 100, crosswind: 0, tailwind: 0))
        #expect(store.state.weatherAttribution == .fixture)
    }

    @Test("Track and stats can land in either order; the wind split waits for both")
    func windExposureWaitsForBoth() {
        let points = Self.track(count: 120)
        var stats = Self.stats
        stats.weather = [RideWeatherSample(date: Self.summary.startedAt, temperatureCelsius: 15, humidity: 0.6,
                                           windSpeedMPS: 4, windFromDegrees: 180, condition: nil)]
        let track = RideDetailTrack(points: points, altitudeSource: .gps)

        var state = RideDetailFeature.State(summary: Self.summary)
        state.stats = stats
        state.updateWindExposure()
        #expect(state.windExposure == nil)
        state.track = track
        state.updateWindExposure()
        #expect(state.windExposure == .shares(headwind: 0, crosswind: 0, tailwind: 100))

        var reversed = RideDetailFeature.State(summary: Self.summary)
        reversed.track = track
        reversed.updateWindExposure()
        #expect(reversed.windExposure == nil)
        reversed.stats = stats
        reversed.updateWindExposure()
        #expect(reversed.windExposure == state.windExposure)
    }

    @Test("A ride with no weather has no wind split, and asks WeatherKit for nothing")
    func noWeather() async {
        let attributionRequests = LockIsolated(0)
        let store = makeStore(persistenceClient: .mock(
            trackPoints: [Self.summary.id: Self.track(count: 120)],
            rideStats: [Self.summary.id: Self.stats]
        ))
        store.dependencies.weatherClient.attribution = {
            attributionRequests.withValue { $0 += 1 }
            return .fixture
        }

        await load(store)

        #expect(store.state.stats?.weather.isEmpty == true)
        #expect(store.state.windExposure == nil)
        #expect(store.state.weatherAttribution == nil)
        #expect(attributionRequests.value == 0)
    }

    @Test("WeatherKit unreachable still credits the recorded weather, by name and legal link")
    func weatherOffline() async {
        var stats = Self.stats
        stats.weather = [RideWeatherSample(date: Self.summary.startedAt, temperatureCelsius: 15, humidity: 0.6,
                                           windSpeedMPS: 4, windFromDegrees: 0, condition: nil)]
        let store = makeStore(persistenceClient: .mock(
            trackPoints: [Self.summary.id: Self.track(count: 120)],
            rideStats: [Self.summary.id: stats]
        ))
        store.dependencies.weatherClient = .unavailable

        await load(store)

        #expect(store.state.stats?.weather == stats.weather)
        #expect(store.state.weatherAttribution == .offline)
    }

    @Test("While Free the recorded weather stays, credited without asking WeatherKit (#792)")
    func weatherWhileFree() async {
        var stats = Self.stats
        stats.weather = [RideWeatherSample(date: Self.summary.startedAt, temperatureCelsius: 15, humidity: 0.6,
                                           windSpeedMPS: 4, windFromDegrees: 0, condition: nil)]
        let store = makeStore(persistenceClient: .mock(
            trackPoints: [Self.summary.id: Self.track(count: 120)],
            rideStats: [Self.summary.id: stats]
        ))
        store.dependencies.weatherClient = .neverCalled
        store.dependencies.entitlements = .free

        await load(store)

        #expect(store.state.stats?.weather == stats.weather)
        #expect(store.state.weatherAttribution == .offline)
    }

    // MARK: Weather paragraph (#651)

    /// A northerly, so `track`'s northward riding is all headwind.
    nonisolated private static let northerly = [RideWeatherSample(
        date: summary.startedAt, temperatureCelsius: 15, humidity: 0.6,
        windSpeedMPS: 4, windFromDegrees: 0, condition: .cloudy
    )]

    nonisolated private static func narrator(
        _ result: Result<String, WeatherNarrativeError> = .success("A grey, mild ride into the wind."),
        asked: LockIsolated<[WeatherNarrativeInput]> = LockIsolated([])
    ) -> WeatherNarrativeClient {
        WeatherNarrativeClient(isAvailable: { true }, narrate: { input in
            asked.withValue { $0.append(input) }
            return try result.get()
        })
    }

    @Test("The paragraph is written from the weather and the wind split once both reads are in, then stored")
    func weatherNarrativeWrittenAndStored() async throws {
        var stats = Self.stats
        stats.weather = Self.northerly
        let asked = LockIsolated<[WeatherNarrativeInput]>([])
        let saved = LockIsolated<[UUID: String]>([:])
        let store = makeStore(persistenceClient: .mock(
            trackPoints: [Self.summary.id: Self.track(count: 120)],
            rideStats: [Self.summary.id: stats],
            onSaveRideWeatherNarrative: { id, text in saved.withValue { $0[id] = text } }
        ))
        store.dependencies.weatherNarrativeClient = Self.narrator(asked: asked)

        await load(store)

        let expected = try #require(WeatherNarrativeInput(
            summary: RideWeatherSummary(samples: Self.northerly, exposure: .shares(headwind: 100, crosswind: 0, tailwind: 0)),
            tense: .recorded
        ))
        #expect(asked.value == [expected])
        #expect(saved.value == [Self.summary.id: "A grey, mild ride into the wind."])
        #expect(store.state.stats?.weatherNarrative == "A grey, mild ride into the wind.")
    }

    @Test("A stored paragraph is shown, and the model isn't asked again")
    func storedWeatherNarrativeIsKept() async {
        var stats = Self.stats
        stats.weather = Self.northerly
        stats.weatherNarrative = "Written on an earlier visit."
        let asked = LockIsolated<[WeatherNarrativeInput]>([])
        let store = makeStore(persistenceClient: .mock(
            trackPoints: [Self.summary.id: Self.track(count: 120)],
            rideStats: [Self.summary.id: stats],
            onSaveRideWeatherNarrative: { _, _ in Issue.record("nothing new to store") }
        ))
        store.dependencies.weatherNarrativeClient = Self.narrator(asked: asked)

        await load(store)

        #expect(asked.value.isEmpty)
        #expect(store.state.stats?.weatherNarrative == "Written on an earlier visit.")
    }

    @Test("Without Apple Intelligence nothing is asked, stored or shown")
    func weatherNarrativeUnavailable() async {
        var stats = Self.stats
        stats.weather = Self.northerly
        let store = makeStore(persistenceClient: .mock(
            trackPoints: [Self.summary.id: Self.track(count: 120)],
            rideStats: [Self.summary.id: stats],
            onSaveRideWeatherNarrative: { _, _ in Issue.record("nothing to store") }
        ))
        // `weatherNarrativeClient.testValue` is a device without Apple Intelligence.

        await load(store)

        #expect(store.state.stats?.weatherNarrative == nil)
        #expect(store.state.hasRequestedWeatherNarrative == false)
    }

    @Test("A failed track read writes nothing, rather than store a paragraph without the wind")
    func weatherNarrativeWaitsForTrack() async {
        var stats = Self.stats
        stats.weather = Self.northerly
        let asked = LockIsolated<[WeatherNarrativeInput]>([])
        var persistence = PersistenceClient.mock(rideStats: [Self.summary.id: stats])
        persistence.fetchTrackPoints = { _ in throw PersistenceError.rideNotFound }
        let store = makeStore(persistenceClient: persistence)
        store.dependencies.weatherNarrativeClient = Self.narrator(asked: asked)

        await load(store)

        #expect(store.state.trackReadFailed)
        #expect(asked.value.isEmpty)
        #expect(store.state.stats?.weatherNarrative == nil)
    }

    @Test("A stats read from before the paragraph was stored doesn't take it off screen")
    func staleStatsReadKeepsWeatherNarrative() async {
        var stats = Self.stats
        stats.weather = Self.northerly
        let store = makeStore(persistenceClient: .mock(
            trackPoints: [Self.summary.id: Self.track(count: 120)],
            rideStats: [Self.summary.id: stats]
        ))
        store.dependencies.weatherNarrativeClient = Self.narrator()

        await load(store)
        #expect(store.state.stats?.weatherNarrative == "A grey, mild ride into the wind.")

        // A return's read that ran before the save landed: no paragraph in it.
        await store.send(.statsLoaded(stats, route: nil))

        #expect(store.state.stats?.weatherNarrative == "A grey, mild ride into the wind.")
    }

    @Test("A ride with no weather is never described")
    func noWeatherNoNarrative() async {
        let asked = LockIsolated<[WeatherNarrativeInput]>([])
        let store = makeStore(persistenceClient: .mock(
            trackPoints: [Self.summary.id: Self.track(count: 120)],
            rideStats: [Self.summary.id: Self.stats]
        ))
        store.dependencies.weatherNarrativeClient = Self.narrator(asked: asked)

        await load(store)

        #expect(asked.value.isEmpty)
    }

    @Test("A rejected paragraph is neither stored nor shown")
    func rejectedWeatherNarrative() async {
        var stats = Self.stats
        stats.weather = Self.northerly
        let store = makeStore(persistenceClient: .mock(
            trackPoints: [Self.summary.id: Self.track(count: 120)],
            rideStats: [Self.summary.id: stats],
            onSaveRideWeatherNarrative: { _, _ in Issue.record("a rejected paragraph is never stored") }
        ))
        store.dependencies.weatherNarrativeClient = Self.narrator(.failure(.rejected))

        await load(store)

        #expect(store.state.stats?.weatherNarrative == nil)
    }

    @Test("a ride with no HR or cadence sensor has no HR or cadence sections — never zeros")
    func noSensorsLoadEmptyNotZero() async {
        let noSensorStats = RideStats(averageSpeedMPS: 6, maxSpeedMPS: 11)
        let store = makeStore(persistenceClient: .mock(
            trackPoints: [Self.summary.id: Self.track(heartRate: { _ in nil }, cadence: nil)],
            rideStats: [Self.summary.id: noSensorStats]
        ))

        await load(store)

        #expect(store.state.track?.heartRate.isEmpty == true)
        #expect(store.state.heartRateMetrics == nil)
        #expect(store.state.cadence == nil)
        #expect(store.state.stats?.averageCadenceRPM == nil)
        #expect(store.state.stats?.maxCadenceRPM == nil)
        #expect(store.state.stats?.vehiclePassCount == nil)
        #expect(store.state.trackSegments.count == 2)
    }

    @Test("a ride with no drawable track has no segments")
    func noTrackLoadsNothingToDraw() async {
        let store = makeStore(persistenceClient: .mock(
            // One point per segment: nothing a line can be drawn through.
            trackPoints: [Self.summary.id: Self.track(count: 2)],
            rideStats: [Self.summary.id: Self.stats]
        ))

        await load(store)

        #expect(store.state.trackSegments.isEmpty)
        #expect(store.state.stats == Self.stats)
    }

    /// The bands follow Health the way S12's table does, so a rider with a Watch sees zones
    /// from their real resting HR and age rather than the defaults.
    @Test("the HR zone bands resolve against the Health resting HR and age-estimated max")
    func zoneBoundsFollowHealth() async {
        let store = makeStore(
            persistenceClient: .mock(rideStats: [Self.summary.id: Self.stats]),
            // Born mid-1985: 39 on the pinned date, so a 181 bpm estimate.
            healthKitClient: .mock(restingHeartRate: 50, dateOfBirth: DateComponents(year: 1985, month: 7, day: 1))
        )
        let defaults = store.state.heartRateZoneBounds

        await load(store)

        #expect(store.state.healthRestingBPM == 50)
        #expect(store.state.healthMaxBPM == 181)
        #expect(store.state.heartRateZoneBounds != defaults)
        #expect(store.state.heartRateZoneBounds == HeartRateZone.allCases.map {
            HeartRateZone.bounds(for: $0, maxHR: 181, restingHR: 50)
        })
    }

    @Test("the HR zone bands are Health's preferred zones when it has them (#238)")
    func zoneBoundsFollowHealthZones() async {
        let store = makeStore(
            persistenceClient: .mock(rideStats: [Self.summary.id: Self.stats]),
            healthKitClient: .mock(heartRateZoneCeilings: [120, 140, 160, 175])
        )

        await load(store)

        #expect(store.state.heartRateZoneBounds == [60...120, 121...140, 141...160, 161...175, 176...190])
    }

    @Test("a stats read that fails leaves stats nil and the rest of the screen loaded")
    func failedStatsReadLeavesStatsNil() async {
        let points = Self.track()
        // No scripted stats: the mock throws rideNotFound, as live does for an unknown id.
        let store = makeStore(persistenceClient: .mock(trackPoints: [Self.summary.id: points]))

        await load(store)

        #expect(store.state.stats == nil)
        #expect(store.state.trackSegments == RideMapThumbnail.drawableSegments(points))
    }

    // MARK: Route (#426)

    @Test("a ride on a saved route loads that route, for S15's link to S20")
    func aRideOnASavedRouteLoadsTheRoute() async {
        let route = RouteSummary.previewRoutes[1]
        let stats = RideStats(averageSpeedMPS: 6, maxSpeedMPS: 11, routeId: route.id, routeName: route.name)
        let store = makeStore(persistenceClient: .mock(
            rideStats: [Self.summary.id: stats],
            routes: [route]
        ))

        await load(store)

        #expect(store.state.stats == stats)
        #expect(store.state.route == route)
    }

    @Test("a ride whose route was deleted keeps its route's name and loads no route")
    func aDeletedRouteKeepsTheNameOnly() async {
        let stats = RideStats(averageSpeedMPS: 6, maxSpeedMPS: 11, routeId: UUID(), routeName: "Gone Loop")
        // No scripted route: `fetchRouteSummary` comes back nil, as live does for a dangling id.
        let store = makeStore(persistenceClient: .mock(rideStats: [Self.summary.id: stats]))

        await load(store)

        #expect(store.state.stats?.routeName == "Gone Loop")
        #expect(store.state.route == nil)
    }

    @Test("a free ride never asks for a route")
    func aFreeRideReadsNoRoute() async {
        var client = PersistenceClient.mock(rideStats: [Self.summary.id: Self.stats])
        client.fetchRouteSummary = { id in
            Issue.record("fetchRouteSummary(\(id)) for a ride with no route")
            return nil
        }
        let store = makeStore(persistenceClient: client)

        await load(store)

        #expect(store.state.stats == Self.stats)
        #expect(store.state.route == nil)
    }

    @Test("a route read that fails still shows the stats")
    func aFailedRouteReadStillShowsStats() async {
        let stats = RideStats(averageSpeedMPS: 6, maxSpeedMPS: 11, routeId: UUID(), routeName: "River Loop")
        var client = PersistenceClient.mock(rideStats: [Self.summary.id: stats])
        client.fetchRouteSummary = { _ in throw PersistenceError.batchInsertFailed }
        let store = makeStore(persistenceClient: client)

        await load(store)

        #expect(store.state.stats == stats)
        #expect(store.state.route == nil)
    }
}

@Suite("Ride chart point identity")
struct ElevationPointIdentityTests {
    @Test("elevation points are identified by sample index, so the same samples give the same IDs")
    func elevationIDsAreStable() {
        let samples = [12.0, 18.5, 9.25]
        #expect(ElevationPoint.points(from: samples).map(\.id) == [0, 1, 2])
        #expect(ElevationPoint.points(from: samples) == ElevationPoint.points(from: samples))
    }
}

/// #460: S15's stored-at-the-finish rows read their units in words, and are absent without data.
@Suite("S15 finish-stats rows")
struct RideDetailFinishStatsRowTests {
    private let stats = RideStats(
        averageSpeedMPS: 7, maxSpeedMPS: 12,
        averageHeartRateBPM: 142, maxHeartRateBPM: 171,
        ascentMeters: 412, descentMeters: 398, activeKilocalories: 845
    )

    @Test func rowsReadTheirUnitsInWords() {
        #expect(stats.ascent(.metric) == MetricReading(value: "412", unit: "m", spoken: "412 meters"))
        #expect(stats.ascent(.imperial)?.spoken == "1,352 feet")
        #expect(stats.descent(.metric)?.spoken == "398 meters")
        #expect(stats.averageHeartRate == MetricReading(value: "142", unit: "bpm", spoken: "142 beats per minute"))
        #expect(stats.calories == MetricReading(value: "845", unit: "kcal", spoken: "845 kilocalories"))
    }

    @Test func rowsAreAbsentWithoutData() {
        let none = RideStats(averageSpeedMPS: 7, maxSpeedMPS: 12)
        #expect(none.ascent(.metric) == nil)
        #expect(none.descent(.imperial) == nil)
        #expect(none.averageHeartRate == nil)
        #expect(none.calories == nil)
    }
}

/// #645: the Summary S15 and S10 share. S10 leads it with the ride's distance and time.
@Suite("Ride Summary readings")
struct RideSummaryReadingsTests {
    @Test("every reading the ride recorded, in S15's order")
    func fullSet() {
        let stats = RideStats(averageSpeedMPS: 7, maxSpeedMPS: 12, averageCadenceRPM: 88,
                              averageHeartRateBPM: 142, ascentMeters: 412, descentMeters: 398,
                              activeKilocalories: 845, movingSeconds: 3_600)
        #expect(stats.summaryReadings(.metric).map(\.label)
                == ["Ascent", "Descent", "Avg Speed", "Avg Heart Rate", "Avg Cadence", "Calories"])
    }

    @Test("a GPS-only ride leaves out heart rate, cadence and calories")
    func gpsOnly() {
        let stats = RideStats(averageSpeedMPS: 7, maxSpeedMPS: 12, ascentMeters: 412, descentMeters: 398,
                              movingSeconds: 3_600)
        #expect(stats.summaryReadings(.metric).map(\.label) == ["Ascent", "Descent", "Avg Speed"])
    }

    @Test("no moving second leaves out the average speed nobody rode")
    func noMovingTime() {
        #expect(RideStats(averageSpeedMPS: 0, maxSpeedMPS: 0).summaryReadings(.metric).isEmpty)
    }

    @Test("S10 leads with distance, then moving time, as S15's title block shows it")
    func s10LeadingReadings() {
        let summary = RideListSummary(id: UUID(), title: "", startedAt: .now,
                                      distanceMeters: 52_000, durationSeconds: 7_265)
        #expect(summary.leadingReadings(.metric, movingSeconds: 7_100) == [
            SummaryReading(label: "Distance", reading: MetricReading(value: "52.0", unit: "km",
                                                                     spoken: UnitSystem.metric.spokenDistance(fromMeters: 52_000))),
            SummaryReading(label: "Time", reading: MetricReading(value: "1:58:20", spoken: 7_100.spokenElapsed)),
        ])
        #expect(summary.leadingReadings(.imperial, movingSeconds: 7_100)[0].reading.value == "32.3")
        #expect(summary.leadingReadings(.imperial, movingSeconds: 7_100)[0].reading.unit == "mi")
    }

    @Test("without the stats, Time falls back to the ride's time without pauses")
    func s10TimeWithoutStats() {
        let summary = RideListSummary(id: UUID(), title: "", startedAt: .now,
                                      distanceMeters: 52_000, durationSeconds: 7_265)
        #expect(summary.leadingReadings(.metric, movingSeconds: nil)[1].reading.value == "2:01:05")
    }
}
