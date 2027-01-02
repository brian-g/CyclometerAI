import ComposableArchitecture
import Foundation
import Testing
@testable import Cyclometer

/// S10 — Ride Summary (#249): waits for the ride-end save to answer (#725), then shows the persisted ride,
/// with a default name for one the rider hasn't named.
@MainActor
@Suite("RideSummaryFeature")
struct RideSummaryFeatureTests {

    // MARK: Harness

    /// 08:00 UTC — a morning ride under `calendar` below.
    nonisolated private static let startedAt = Date(timeIntervalSince1970: 1_700_035_200)

    nonisolated private static let summary = RideListSummary(
        id: UUID(), title: "", startedAt: startedAt, distanceMeters: 1_100, durationSeconds: 100
    )

    nonisolated private static let stats = RideStats(
        averageSpeedMPS: 6, maxSpeedMPS: 11, averageCadenceRPM: 90, maxCadenceRPM: 104, vehiclePassCount: 2
    )

    /// `stats` for a ride still owed its finish stats (#650).
    nonisolated private static let owedStats = {
        var owed = stats
        owed.isFinishStatsOwed = true
        return owed
    }()

    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func makeStore(
        persistenceClient: PersistenceClient,
        geocodingClient: GeocodingClient = .testValue,
        clock: any Clock<Duration> = TestClock(),
        load: RideSummaryFeature.State.Load = .waiting,
        finalized: Bool? = true,
        hasFullAccess: Bool = true,
        // On, unlike the S12 default (#748), so the place-name tests reach the geocoder.
        isPlaceNameLookupEnabled: Bool = true,
        seed: (inout AppPreferences) -> Void = { _ in },
        stravaAuth: StravaAuthClient = .testValue
    ) -> TestStoreOf<RideSummaryFeature> {
        let storage = FileStorage.inMemory
        return withDependencies {
            $0.defaultFileStorage = storage
        } operation: {
            @Shared(.appPreferences) var preferences
            $preferences.withLock {
                $0.isPlaceNameLookupEnabled = isPlaceNameLookupEnabled
                seed(&$0)
            }
            var state = RideSummaryFeature.State(rideId: Self.summary.id)
            state.load = load
            state.finalized = finalized
            state.hasFullAccess = hasFullAccess
            return TestStore(initialState: state) {
                RideSummaryFeature()
            } withDependencies: {
                $0.persistenceClient = persistenceClient
                $0.geocodingClient = geocodingClient
                $0.continuousClock = clock
                $0.calendar = Self.calendar
                $0.defaultFileStorage = storage
                $0.stravaAuth = stravaAuth
                // Its own, so parallel tests can't read each other's `unsavedTrackPoints` (#345).
                $0.defaultInMemoryStorage = InMemoryStorage()
            }
        }
    }

    /// `count` seconds heading north, about 11 m a second — one way, never back to the start.
    nonisolated static func track(count: Int = 100, heartRate: (Int) -> Int? = { 120 + $0 % 60 }) -> [TrackPointDTO] {
        (0..<count).map { second in
            TrackPointDTO(
                rideId: summary.id,
                timestamp: startedAt.addingTimeInterval(Double(second)),
                latitude: 45 + Double(second) * 0.0001,
                longitude: -93,
                altitudeMeters: 250 + Double(second),
                horizontalAccuracyMeters: 5,
                speedMPS: 11,
                speedSource: .gps,
                heartRateBPM: heartRate(second),
                heartRateSource: heartRate(second) == nil ? .none : .bleHR,
                cadenceRPM: 90
            )
        }
    }

    private func load(_ store: TestStoreOf<RideSummaryFeature>) async {
        store.exhaustivity = .off
        await store.send(.task)
        await store.finish()
        await store.skipReceivedActions()
    }

    // MARK: Waiting for the finalize

    /// The screen opens on the action that starts the ride-end save, so a read then would miss
    /// the ride. It must not show the checkpoint's numbers in the meantime (#725).
    @Test("task waits for the save's announcement before reading anything")
    func waitsForFinalize() async {
        let statsReads = LockIsolated(0)
        var client = PersistenceClient.mock(trackPoints: [Self.summary.id: Self.track()], rides: [Self.summary])
        client.fetchRideStats = { _ in
            statsReads.withValue { $0 += 1 }
            return Self.stats
        }
        let store = makeStore(persistenceClient: client, finalized: nil)
        store.exhaustivity = .off

        await store.send(.task)
        #expect(store.state.load == .waiting)
        #expect(statsReads.value == 0)

        await store.send(.rideFinalized(true))
        await store.receive(\.loaded)

        #expect(store.state.load == .loaded)
        #expect(store.state.summary == Self.summary)
        #expect(store.state.stats == Self.stats)
        #expect(statsReads.value == 1)
    }

    /// The save can answer while S10 is presented but before its `.task` has run.
    @Test("an announcement before the screen appears loads once it does, and only once")
    func announcementBeforeTaskLoadsOnAppear() async {
        let statsReads = LockIsolated(0)
        var client = PersistenceClient.mock(trackPoints: [Self.summary.id: Self.track()], rides: [Self.summary])
        client.fetchRideStats = { _ in
            statsReads.withValue { $0 += 1 }
            return Self.stats
        }
        let store = makeStore(persistenceClient: client, finalized: nil)
        store.exhaustivity = .off

        await store.send(.rideFinalized(true))
        await store.finish()
        #expect(statsReads.value == 0)

        await store.send(.task)
        await store.receive(\.loaded)
        await store.finish()
        #expect(store.state.load == .loaded)
        #expect(statsReads.value == 1)
    }

    @Test("a failed finalize leaves the screen unavailable at once, reading nothing")
    func finalizeFailed() async {
        let statsReads = LockIsolated(0)
        var client = PersistenceClient.mock(rides: [Self.summary])
        client.fetchRideStats = { _ in
            statsReads.withValue { $0 += 1 }
            return Self.stats
        }
        let store = makeStore(persistenceClient: client, finalized: nil)
        store.exhaustivity = .off

        await store.send(.task)
        await store.send(.rideFinalized(false))
        await store.receive(\.rideUnavailable)
        #expect(store.state.load == .unavailable)
        #expect(statsReads.value == 0)
    }

    @Test("a ride that ended without part of its track says so once loaded, and only once (#345)", arguments: [false, true])
    func unsavedTrackAlert(isTrackLost: Bool) async {
        let store = makeStore(persistenceClient: .mock(
            trackPoints: [Self.summary.id: Self.track()], rides: [Self.summary]
        ))
        let lost = Self.startedAt.addingTimeInterval(60)...Self.startedAt.addingTimeInterval(95)
        let entries = unsavedTrack(in: store.dependencies)
        if isTrackLost { entries.withLock { $0[Self.summary.id] = lost } }

        await load(store)

        #expect(store.state.load == .loaded)
        #expect(store.state.alert == (isTrackLost ? RideSummaryFeature.unsavedTrackAlert(lost, calendar: Self.calendar) : nil))
        #expect(entries.wrappedValue[Self.summary.id] == nil)
    }

    // MARK: Finish stats stored after the finalize (#650)

    /// A ride resumed with its saved track still out is finalized owed its finish stats, and
    /// `RideFinishStats.backfill` stores them moments after S10 has read.
    @Test("a ride owed its finish stats at load shows them once the backfill stores them")
    func finishStatsStoredAfterLoad() async {
        let clock = TestClock()
        let owed = Self.owedStats
        let stored = {
            var stats = Self.stats
            stats.ascentMeters = 412
            stats.descentMeters = 398
            stats.activeKilocalories = 640
            return stats
        }()
        let current = LockIsolated(owed)
        var client = PersistenceClient.mock(trackPoints: [Self.summary.id: Self.track()], rides: [Self.summary])
        client.fetchRideStats = { _ in current.value }
        let store = makeStore(persistenceClient: client, clock: clock)
        store.exhaustivity = .off

        await store.send(.task)
        await store.receive(\.loaded)
        #expect(store.state.load == .loaded)
        #expect(store.state.stats == owed)

        // Still owed a second later: that read isn't shown. Marked, so a still-owed read taken for
        // the stored one would show here.
        let stillOwed = {
            var stats = owed
            stats.maxSpeedMPS += 1
            return stats
        }()
        current.setValue(stillOwed)
        await clock.advance(by: .seconds(1))
        await allowStrayCallsToLand()
        #expect(store.state.stats == owed)

        current.setValue(stored)
        await clock.advance(by: .seconds(1))
        await store.receive(\.finishStatsStored)
        #expect(store.state.stats == stored)
        await store.finish()
    }

    /// Waits on the wait loop's own task, never on time (#665). `ImmediateClock` can't drive it:
    /// each of its sleeps is a `megaYield`, 20 detached `.background` tasks, which a full run's busy
    /// pool starved to 15 reads a minute. `NonYieldingClock` returns at once, so the loop runs
    /// without suspending. `.loaded` is sent rather than received so the loop's task is in hand:
    /// `finish` on a `TestStoreTask` awaits that task, where `store.finish()` polls a wall-clock
    /// deadline. A read past the last cancels the loop, so one that reads forever fails here
    /// rather than hanging; the timeout only bounds a hang.
    @Test("a backfill that never stores them leaves the Summary as loaded, and the reads stop")
    func finishStatsNeverStored() async {
        let owed = Self.owedStats
        let reads = LockIsolated(0)
        var client = PersistenceClient.mock(trackPoints: [Self.summary.id: Self.track()], rides: [Self.summary])
        client.fetchRideStats = { _ in
            let count = reads.withValue { $0 += 1; return $0 }
            if count > RideSummaryFeature.finishStatsWaitSeconds {
                // The loop's next sleep throws, which ends it.
                withUnsafeCurrentTask { $0?.cancel() }
            }
            return owed
        }
        let store = makeStore(persistenceClient: client, clock: NonYieldingClock())
        store.exhaustivity = .off

        let waiting = await store.send(.loaded(RideSummaryFeature.Loaded(
            summary: Self.summary,
            stats: owed,
            trackSegments: RideMapThumbnail.drawableSegments(Self.track()),
            defaultTitle: "Morning Ride"
        )))
        await waiting.finish(timeout: .seconds(60))

        #expect(store.state.load == .loaded)
        #expect(store.state.stats == owed)
        #expect(reads.value == RideSummaryFeature.finishStatsWaitSeconds)
    }

    /// An immediate clock, so reads set off by mistake would all land before `finish` returns.
    @Test("a ride that isn't owed its finish stats is read once")
    func finishStatsNotOwed() async {
        let reads = LockIsolated(0)
        var client = PersistenceClient.mock(trackPoints: [Self.summary.id: Self.track()], rides: [Self.summary])
        client.fetchRideStats = { _ in
            reads.withValue { $0 += 1 }
            return Self.stats
        }
        let store = makeStore(persistenceClient: client, clock: ImmediateClock())
        store.exhaustivity = .off

        await store.send(.task)
        await store.receive(\.loaded)
        await store.finish()

        #expect(reads.value == 1)
    }

    // MARK: Content

    @Test("the loaded ride carries its track and stats from persistence")
    func loadsPersistedRide() async {
        let points = Self.track()
        let store = makeStore(persistenceClient: .mock(
            trackPoints: [Self.summary.id: points],
            rideStats: [Self.summary.id: Self.stats],
            rides: [Self.summary]
        ))

        await load(store)

        #expect(store.state.trackSegments == RideMapThumbnail.drawableSegments(points))
        #expect(store.state.stats == Self.stats)
    }

    /// Worked out from the track read here: the stored answer may not be in yet.
    @Test("an indoor ride shows no climbing, passes or route; an outdoor one shows them (#831)", arguments: [true, false])
    func indoorRideLeavesOutTheOutdoors(isIndoor: Bool) async {
        var stats = Self.stats
        stats.ascentMeters = 40
        stats.descentMeters = 38
        stats.routeName = "River Loop"
        let store = makeStore(persistenceClient: .mock(
            trackPoints: [Self.summary.id: isIndoor ? RideDetailFeatureTests.indoorTrack() : Self.track()],
            rideStats: [Self.summary.id: stats],
            rides: [Self.summary]
        ))

        await load(store)

        #expect(store.state.summary?.isIndoor == isIndoor)
        let shown = store.state.shownStats
        #expect(shown?.ascentMeters == (isIndoor ? nil : 40))
        #expect(shown?.descentMeters == (isIndoor ? nil : 38))
        #expect(shown?.vehiclePassCount == (isIndoor ? nil : 2))
        #expect(shown?.routeName == (isIndoor ? nil : "River Loop"))
        #expect(shown?.averageCadenceRPM == 90)
    }

    @Test("with no cadence sensor or radar, cadence and passes are nil — never zeros")
    func noSensorsAreAbsent() async {
        let store = makeStore(persistenceClient: .mock(
            trackPoints: [Self.summary.id: Self.track(heartRate: { _ in nil })],
            rideStats: [Self.summary.id: RideStats(averageSpeedMPS: 6, maxSpeedMPS: 11)],
            rides: [Self.summary]
        ))

        await load(store)

        #expect(store.state.stats?.averageCadenceRPM == nil)
        #expect(store.state.stats?.vehiclePassCount == nil)
    }

    // MARK: Title

    @Test("an unnamed ride gets its default name in the field, ready to save")
    func defaultTitleFromTimeAndShape() async {
        let store = makeStore(persistenceClient: .mock(
            trackPoints: [Self.summary.id: Self.track()],
            rideStats: [Self.summary.id: Self.stats],
            rides: [Self.summary]
        ))

        await load(store)

        #expect(store.state.title == "Morning Ride")
        #expect(store.state.defaultTitle == "Morning Ride")
        #expect(store.state.titleToSave == "Morning Ride")
    }

    @Test("a ride on a route is named for the route")
    func defaultTitleFromRoute() async {
        var stats = Self.stats
        stats.routeName = "SW Fargo"
        let store = makeStore(persistenceClient: .mock(
            trackPoints: [Self.summary.id: Self.track()],
            rideStats: [Self.summary.id: stats],
            rides: [Self.summary]
        ))

        await load(store)

        #expect(store.state.title == "SW Fargo")
    }

    @Test("a ride that already has a name keeps it, and dismissing untouched saves nothing")
    func existingTitleKept() async {
        var named = Self.summary
        named.title = "Coffee Run"
        let store = makeStore(persistenceClient: .mock(
            trackPoints: [Self.summary.id: Self.track()],
            rideStats: [Self.summary.id: Self.stats],
            rides: [named]
        ))

        await load(store)

        #expect(store.state.title == "Coffee Run")
        #expect(store.state.titleToSave == nil)
    }

    @Test("a name typed before the ride loads isn't replaced by the default")
    func typedTitleSurvivesLoad() async {
        let store = makeStore(persistenceClient: .mock(
            trackPoints: [Self.summary.id: Self.track()],
            rideStats: [Self.summary.id: Self.stats],
            rides: [Self.summary]
        ))
        store.exhaustivity = .off

        await store.send(.titleChanged("Hill Repeats"))
        await load(store)

        #expect(store.state.title == "Hill Repeats")
        #expect(store.state.titleToSave == "Hill Repeats")
    }

    // MARK: Place name (#283)

    private static let fargo = GeocodingClient { _ in "Fargo" }

    @Test("the start's place name joins an untouched default once the lookup answers")
    func placeNameJoinsDefault() async {
        let store = makeStore(persistenceClient: .mock(
            trackPoints: [Self.summary.id: Self.track()],
            rideStats: [Self.summary.id: Self.stats],
            rides: [Self.summary]
        ), geocodingClient: Self.fargo)

        await load(store)

        #expect(store.state.title == "Fargo Morning Ride")
        #expect(store.state.defaultTitle == "Fargo Morning Ride")
        #expect(store.state.titleToSave == "Fargo Morning Ride")
    }

    @Test("the ride-end default is swapped for the placed one, and saved on dismiss")
    func placeNameReplacesPersistedDefault() async {
        var named = Self.summary
        named.title = "Morning Ride"
        let store = makeStore(persistenceClient: .mock(
            trackPoints: [Self.summary.id: Self.track()],
            rideStats: [Self.summary.id: Self.stats],
            rides: [named]
        ), geocodingClient: Self.fargo)

        await load(store)

        #expect(store.state.title == "Fargo Morning Ride")
        #expect(store.state.titleToSave == "Fargo Morning Ride")
    }

    @Test("a name the rider typed before the lookup answers is kept")
    func typedTitleSurvivesPlaceName() async {
        let clock = TestClock()
        let store = makeStore(persistenceClient: .mock(
            trackPoints: [Self.summary.id: Self.track()],
            rideStats: [Self.summary.id: Self.stats],
            rides: [Self.summary]
        ), geocodingClient: GeocodingClient { _ in
            try await clock.sleep(for: .seconds(1))
            return "Fargo"
        })
        store.exhaustivity = .off

        await store.send(.task)
        await store.receive(\.loaded)
        await store.send(.titleChanged("Hill Repeats"))
        await clock.advance(by: .seconds(1))
        await store.receive(\.placedTitleResolved)

        #expect(store.state.title == "Hill Repeats")
        #expect(store.state.defaultTitle == "Fargo Morning Ride")
        await store.finish()
    }

    @Test("the offline default shows without waiting on the lookup")
    func loadDoesNotWaitOnLookup() async {
        let clock = TestClock()
        let store = makeStore(persistenceClient: .mock(
            trackPoints: [Self.summary.id: Self.track()],
            rideStats: [Self.summary.id: Self.stats],
            rides: [Self.summary]
        ), geocodingClient: GeocodingClient { _ in
            try await clock.sleep(for: .seconds(60))
            return "Fargo"
        })
        store.exhaustivity = .off

        await store.send(.task)
        await store.receive(\.loaded)

        #expect(store.state.load == .loaded)
        #expect(store.state.title == "Morning Ride")
        await store.skipInFlightEffects()
    }

    @Test("a failed lookup keeps the offline default")
    func failedLookupKeepsDefault() async {
        let calls = LockIsolated(0)
        let store = makeStore(persistenceClient: .mock(
            trackPoints: [Self.summary.id: Self.track()],
            rideStats: [Self.summary.id: Self.stats],
            rides: [Self.summary]
        ), geocodingClient: GeocodingClient { _ in
            calls.withValue { $0 += 1 }
            throw URLError(.notConnectedToInternet)
        })

        await load(store)

        #expect(calls.value == 1)
        #expect(store.state.title == "Morning Ride")
        #expect(store.state.defaultTitle == "Morning Ride")
    }

    @Test("a ride on a route never asks the geocoder")
    func routeRideSkipsLookup() async {
        var stats = Self.stats
        stats.routeName = "SW Fargo"
        let calls = LockIsolated(0)
        let store = makeStore(persistenceClient: .mock(
            trackPoints: [Self.summary.id: Self.track()],
            rideStats: [Self.summary.id: stats],
            rides: [Self.summary]
        ), geocodingClient: GeocodingClient { _ in
            calls.withValue { $0 += 1 }
            return "Fargo"
        })

        await load(store)

        #expect(calls.value == 0)
        #expect(store.state.title == "SW Fargo")
    }

    /// Counts its calls and answers "Fargo".
    private static func countingGeocoder(_ calls: LockIsolated<Int>) -> GeocodingClient {
        GeocodingClient { _ in
            calls.withValue { $0 += 1 }
            return "Fargo"
        }
    }

    @Test("a route ride whose stats fail to load never asks the geocoder")
    func routeRideWithFailedStatsSkipsLookup() async {
        var named = Self.summary
        named.title = "SW Fargo"
        let calls = LockIsolated(0)
        let store = makeStore(persistenceClient: .mock(
            trackPoints: [Self.summary.id: Self.track()],
            rides: [named]
        ), geocodingClient: Self.countingGeocoder(calls))

        await load(store)

        #expect(calls.value == 0)
        #expect(store.state.title == "SW Fargo")
    }

    @Test("a ride stored under a name other than its default never asks the geocoder")
    func namedRideSkipsLookup() async {
        var named = Self.summary
        named.title = "Coffee Run"
        let calls = LockIsolated(0)
        let store = makeStore(persistenceClient: .mock(
            trackPoints: [Self.summary.id: Self.track()],
            rideStats: [Self.summary.id: Self.stats],
            rides: [named]
        ), geocodingClient: Self.countingGeocoder(calls))

        await load(store)

        #expect(calls.value == 0)
        #expect(store.state.title == "Coffee Run")
    }

    @Test("focusing the field, or typing the default back in, keeps a late place name out")
    func touchedFieldKeepsDefault() async {
        for touch in [RideSummaryFeature.Action.titleFocused, .titleChanged("Morning Ride")] {
            let clock = TestClock()
            let store = makeStore(persistenceClient: .mock(
                trackPoints: [Self.summary.id: Self.track()],
                rideStats: [Self.summary.id: Self.stats],
                rides: [Self.summary]
            ), geocodingClient: GeocodingClient { _ in
                try await clock.sleep(for: .seconds(1))
                return "Fargo"
            })
            store.exhaustivity = .off

            await store.send(.task)
            await store.receive(\.loaded)
            await store.send(touch)
            await clock.advance(by: .seconds(1))
            await store.receive(\.placedTitleResolved)

            #expect(store.state.title == "Morning Ride")
            #expect(store.state.defaultTitle == "Fargo Morning Ride")
            await store.finish()
        }
    }

    @Test("with place names off in S12, the geocoder is never asked")
    func placeNamesOffSkipsLookup() async {
        let calls = LockIsolated(0)
        let store = makeStore(persistenceClient: .mock(
            trackPoints: [Self.summary.id: Self.track()],
            rideStats: [Self.summary.id: Self.stats],
            rides: [Self.summary]
        ), geocodingClient: GeocodingClient { _ in
            calls.withValue { $0 += 1 }
            return "Fargo"
        }, isPlaceNameLookupEnabled: false)

        await load(store)

        #expect(calls.value == 0)
        #expect(store.state.title == "Morning Ride")
    }

    @Test("a cleared or blank field saves the default, never an empty title")
    func blankTitleSavesDefault() {
        var state = RideSummaryFeature.State(rideId: Self.summary.id)
        state.defaultTitle = "Morning Ride"
        state.title = "   "
        #expect(state.titleToSave == "Morning Ride")

        state.persistedTitle = "Morning Ride"
        #expect(state.titleToSave == nil)
    }

    // MARK: Notes (#645)

    @Test("the field shows the ride's stored notes once loaded, and an untouched field saves nothing")
    func notesLoad() async {
        var stats = Self.stats
        stats.notes = "Bridge on 12th closed"
        let store = makeStore(persistenceClient: .mock(
            trackPoints: [Self.summary.id: Self.track()], rideStats: [Self.summary.id: stats], rides: [Self.summary]
        ))

        await load(store)

        #expect(store.state.notes == "Bridge on 12th closed")
        #expect(store.state.persistedNotes == "Bridge on 12th closed")
        #expect(store.state.notesToSave == nil)
    }

    @Test("notes typed before the ride loads are kept")
    func notesTypedBeforeLoadKept() async {
        let store = makeStore(persistenceClient: .mock(
            trackPoints: [Self.summary.id: Self.track()], rideStats: [Self.summary.id: Self.stats], rides: [Self.summary]
        ))
        store.exhaustivity = .off

        await store.send(.notesChanged("Headwind"))
        await load(store)

        #expect(store.state.notes == "Headwind")
        #expect(store.state.notesToSave == "Headwind")
    }

    @Test("notes are trimmed as S15's Edit trims them; blank or unchanged notes save nothing")
    func notesToSave() {
        var state = RideSummaryFeature.State(rideId: Self.summary.id)
        state.notes = "  Headwind \n"
        #expect(state.notesToSave == "Headwind")

        state.notes = "   "
        #expect(state.notesToSave == nil)

        state.persistedNotes = "Headwind"
        state.notes = "Headwind"
        #expect(state.notesToSave == nil)
        // Clearing stored notes writes the clear.
        state.notes = ""
        #expect(state.notesToSave == "")
    }

    // MARK: Delete (#452)

    @Test("Delete asks first; confirming hands the delete to AppFeature")
    func deleteConfirmedSendsDelegate() async {
        let store = makeStore(persistenceClient: .mock(), load: .loaded)

        await store.send(.deleteTapped) {
            $0.alert = RideSummaryFeature.deleteAlert
        }
        await store.send(.alert(.presented(.confirmDelete))) {
            $0.alert = nil
        }
        await store.receive(\.delegate.deleteRide)
    }

    @Test("Cancelling the Delete alert deletes nothing")
    func deleteCancelledDoesNothing() async {
        let store = makeStore(persistenceClient: .mock(), load: .loaded)

        await store.send(.deleteTapped) {
            $0.alert = RideSummaryFeature.deleteAlert
        }
        await store.send(.alert(.dismiss)) {
            $0.alert = nil
        }
    }

    /// Before the finalize lands the ride is still being written, and an unavailable ride is
    /// the next launch's to close out: a delete would race both.
    @Test("Delete does nothing until the ride has loaded", arguments: [RideSummaryFeature.State.Load.waiting, .unavailable])
    func deleteBeforeLoadedDoesNothing(load: RideSummaryFeature.State.Load) async {
        let store = makeStore(persistenceClient: .mock(), load: load)

        await store.send(.deleteTapped)
    }

    // MARK: Sync To (#631)

    nonisolated private static func strava(
        isDisconnected: Bool = false, scopes: Set<String> = [StravaConfig.uploadScope]
    ) -> ConnectedService {
        ConnectedService(serviceType: .strava, keychainIdentifier: "strava", athleteID: "1",
                         grantedScopes: scopes, connectedAt: startedAt,
                         isDisconnected: isDisconnected)
    }

    /// A sign-in that, when it succeeds, grants `scopes`: every one asked for unless a test says.
    private static func connecting(
        _ outcome: Result<Void, StravaAuthError>, granting scopes: Set<String> = Set(StravaConfig.requestedScopes)
    ) -> StravaAuthClient {
        var client = StravaAuthClient.testValue
        client.connect = {
            try outcome.get()
            return strava(scopes: scopes)
        }
        return client
    }

    @Test("with no choice remembered, Apple Health starts chosen and a service doesn't: nothing uploads unchosen")
    func syncDefaults() {
        let store = makeStore(persistenceClient: .mock(), seed: { $0.connectedServices = [Self.strava()] })

        #expect(store.state.syncRows == [
            RideSummaryFeature.SyncRow(destination: .appleHealth, isChosen: true, needsReconnect: false, isLocked: false),
            RideSummaryFeature.SyncRow(destination: .service(.strava), isChosen: false, needsReconnect: false, isLocked: false),
        ])
    }

    @Test("each destination starts at the rider's last choice")
    func syncDefaultsRemembered() {
        let store = makeStore(persistenceClient: .mock(), seed: {
            $0.connectedServices = [Self.strava()]
            $0.syncDestinationDefaults = [.appleHealth: false, .service(.strava): true]
        })

        #expect(store.state.syncRows.map(\.isChosen) == [false, true])
        #expect(store.state.syncChoices == [.appleHealth: false, .service(.strava): true])
    }

    @Test("with no service connected, Sync To is Apple Health alone")
    func syncHealthAlone() {
        let store = makeStore(persistenceClient: .mock())

        #expect(store.state.syncRows.map(\.destination) == [.appleHealth])
    }

    @Test("a disconnected service shows, offering Reconnect, and isn't among what closing commits")
    func syncDisconnectedRow() {
        let store = makeStore(persistenceClient: .mock(), seed: {
            $0.connectedServices = [Self.strava(isDisconnected: true)]
            $0.syncDestinationDefaults = [.service(.strava): true]
        })

        #expect(store.state.syncRows.last == RideSummaryFeature.SyncRow(
            destination: .service(.strava), isChosen: true, needsReconnect: true, isLocked: false
        ))
        #expect(store.state.syncChoices == [.appleHealth: true])
    }

    @Test("tapping a capsule toggles it, and only on this sheet: the remembered choice waits for the close")
    func syncToggle() async {
        let store = makeStore(persistenceClient: .mock(), seed: { $0.connectedServices = [Self.strava()] })

        await store.send(.syncDestinationTapped(.service(.strava))) {
            $0.syncToggles[.service(.strava)] = true
        }
        await store.send(.syncDestinationTapped(.service(.strava))) {
            $0.syncToggles[.service(.strava)] = false
        }
        await store.send(.syncDestinationTapped(.appleHealth)) {
            $0.syncToggles[.appleHealth] = false
        }
        #expect(store.state.preferences.syncDestinationDefaults.isEmpty)
    }

    // MARK: Locked while Free (#793)

    @Test("while Free each capsule is locked, opens its own paywall, and is left out of what closing commits",
          arguments: [(SyncDestination.appleHealth, GatedFeature.appleHealth), (.service(.strava), .services)])
    func lockedCapsuleOpensPaywall(destination: SyncDestination, feature: GatedFeature) async {
        // Disconnected too: the lock wins, so a tap never starts a sign-in.
        let store = makeStore(persistenceClient: .mock(), hasFullAccess: false,
                              seed: { $0.connectedServices = [Self.strava(isDisconnected: true)] })

        #expect(store.state.syncRows.map(\.isLocked) == [true, true])
        #expect(store.state.syncChoices.isEmpty)
        await store.send(.syncDestinationTapped(destination)) {
            $0.syncAwaitingUnlock = destination
            $0.paywall = PaywallFeature.State(feature: feature)
        }
    }

    /// The ride's own access is still Free as the paywall closes: `AppFeature` raises it separately.
    @Test("an unlock turns the tapped destination on, even one last left off, and closing commits it (#814)",
          arguments: [SyncDestination.appleHealth, .service(.strava)], [true, false])
    func unlockTurnsTheTappedDestinationOn(destination: SyncDestination, wasChosen: Bool) async {
        let store = makeStore(persistenceClient: .mock(), hasFullAccess: false, seed: {
            $0.connectedServices = [Self.strava()]
            $0.syncDestinationDefaults = [destination: wasChosen]
        })
        store.dependencies.entitlements = .unlocked

        await store.send(.syncDestinationTapped(destination)) {
            $0.syncAwaitingUnlock = destination
            $0.paywall = PaywallFeature.State(feature: destination.gatedFeature)
        }
        await store.send(.paywall(.dismiss)) { $0.paywall = nil }
        await store.send(.paywallClosed)
        await store.receive(.accessResolved(hasFullAccess: true)) {
            $0.syncAwaitingUnlock = nil
            $0.hasFullAccess = true
            $0.syncToggles[destination] = true
        }
        #expect(store.state.syncChoices[destination] == true)
    }

    @Test("an unlock from a disconnected Strava goes on to its sign-in")
    func unlockReconnects() async {
        let store = makeStore(persistenceClient: .mock(), hasFullAccess: false,
                              seed: { $0.connectedServices = [Self.strava(isDisconnected: true)] },
                              stravaAuth: Self.connecting(.success(())))
        store.dependencies.entitlements = .unlocked
        store.exhaustivity = .off

        await store.send(.syncDestinationTapped(.service(.strava)))
        await store.send(.paywall(.dismiss))
        #expect(!store.state.isReconnecting, "the sheet is still closing")
        await store.send(.paywallClosed)
        await store.receive(.accessResolved(hasFullAccess: true)) { $0.isReconnecting = true }
        await store.receive(\.reconnectFinished) { $0.syncToggles[.service(.strava)] = true }
        await store.receive(\.delegate.serviceConnected)
    }

    @Test("no sign-in starts over the unsaved-track alert the paywall held back")
    func unlockLeavesTheHeldAlertUp() async {
        let store = makeStore(persistenceClient: .mock(
            trackPoints: [Self.summary.id: Self.track()], rides: [Self.summary]
        ), hasFullAccess: false, seed: { $0.connectedServices = [Self.strava(isDisconnected: true)] })
        unsavedTrack(in: store.dependencies).withLock {
            $0[Self.summary.id] = Self.startedAt.addingTimeInterval(60)...Self.startedAt.addingTimeInterval(95)
        }
        store.dependencies.entitlements = .unlocked
        store.exhaustivity = .off

        await store.send(.syncDestinationTapped(.service(.strava)))
        await load(store)
        await store.send(.paywall(.dismiss))
        await store.send(.paywallClosed)
        #expect(store.state.alert != nil)
        await store.receive(.accessResolved(hasFullAccess: true))
        #expect(!store.state.isReconnecting)
        #expect(store.state.alert != nil)
        #expect(store.state.syncRows.last?.needsReconnect == true)
    }

    @Test("closing the paywall without unlocking turns nothing on, then or on a later unlock")
    func closingForgetsTheTappedDestination() async {
        let store = makeStore(persistenceClient: .mock(), hasFullAccess: false)
        store.dependencies.entitlements = .free

        await store.send(.syncDestinationTapped(.appleHealth)) {
            $0.syncAwaitingUnlock = .appleHealth
            $0.paywall = PaywallFeature.State(feature: .appleHealth)
        }
        await store.send(.paywall(.dismiss)) { $0.paywall = nil }
        await store.send(.paywallClosed)
        await store.receive(.accessResolved(hasFullAccess: false)) { $0.syncAwaitingUnlock = nil }
        store.dependencies.entitlements = .unlocked
        await store.send(.paywallClosed)
    }

    @Test("the unsaved-track alert waits for the paywall to close, since it's shown only once")
    func unsavedTrackAlertWaitsForPaywall() async {
        let store = makeStore(persistenceClient: .mock(
            trackPoints: [Self.summary.id: Self.track()], rides: [Self.summary]
        ), hasFullAccess: false)
        let lost = Self.startedAt.addingTimeInterval(60)...Self.startedAt.addingTimeInterval(95)
        unsavedTrack(in: store.dependencies).withLock { $0[Self.summary.id] = lost }
        store.exhaustivity = .off

        await store.send(.syncDestinationTapped(.appleHealth))
        await load(store)
        #expect(store.state.load == .loaded)
        #expect(store.state.alert == nil)

        await store.send(.paywall(.dismiss))
        #expect(store.state.paywall == nil)
        // Still sliding away: an alert set now would never show.
        #expect(store.state.alert == nil)
        await store.send(.paywallClosed)
        #expect(store.state.alert == RideSummaryFeature.unsavedTrackAlert(lost, calendar: Self.calendar))
    }

    @Test("tapping a disconnected Strava reconnects it, chooses it, and tells the parent")
    func syncReconnect() async {
        let store = makeStore(
            persistenceClient: .mock(),
            seed: {
                $0.connectedServices = [Self.strava(isDisconnected: true)]
                $0.syncDestinationDefaults = [.service(.strava): false]
            },
            stravaAuth: Self.connecting(.success(()))
        )

        await store.send(.syncDestinationTapped(.service(.strava))) {
            $0.isReconnecting = true
        }
        await store.receive(\.reconnectFinished) {
            $0.isReconnecting = false
            $0.syncToggles[.service(.strava)] = true
        }
        await store.receive(\.delegate.serviceConnected)
    }

    // MARK: Permissions at sign-in (#669)

    @Test("a Reconnect without the upload scope isn't saved: says so, and the capsule still offers Reconnect")
    func syncReconnectWithoutUploadScope() async {
        let granted = Set(StravaConfig.requestedScopes).subtracting([StravaConfig.uploadScope])
        let store = makeStore(
            persistenceClient: .mock(),
            seed: { $0.connectedServices = [Self.strava(isDisconnected: true)] },
            stravaAuth: Self.connecting(.failure(.requiredScopeMissing(granted: granted)))
        )
        let missing = StravaPermission.missing(from: granted)

        await store.send(.syncDestinationTapped(.service(.strava))) {
            $0.isReconnecting = true
        }
        await store.receive(.reconnectFinished(.missingRequired(missing))) {
            $0.isReconnecting = false
            $0.alert = .stravaPermissionsMissing(missing, result: .notConnected, signInAgain: .signInAgain)
        }
        #expect(store.state.syncRows.last?.needsReconnect == true)
        #expect(store.state.syncChoices[.service(.strava)] == nil)
    }

    @Test("a Reconnect without an optional scope chooses Strava and says what's off")
    func syncReconnectWithoutOptionalScope() async {
        let granted = Set(StravaConfig.requestedScopes).subtracting([StravaConfig.privateActivitiesScope])
        let store = makeStore(
            persistenceClient: .mock(),
            seed: { $0.connectedServices = [Self.strava(isDisconnected: true)] },
            stravaAuth: Self.connecting(.success(()), granting: granted)
        )
        let missing = StravaPermission.missing(from: granted)

        await store.send(.syncDestinationTapped(.service(.strava))) {
            $0.isReconnecting = true
        }
        await store.receive(.reconnectFinished(.connected(missing: missing))) {
            $0.isReconnecting = false
            $0.syncToggles[.service(.strava)] = true
            $0.alert = .stravaPermissionsMissing(missing, result: .connected, signInAgain: .signInAgain)
        }
        await store.receive(\.delegate.serviceConnected)
    }

    @Test("Sign In Again on the permissions alert reconnects, and a sign-in granting it all is chosen")
    func syncSignInAgainFromAlert() async {
        let granted = Set(StravaConfig.requestedScopes).subtracting([StravaConfig.uploadScope])
        // The first sign-in leaves uploads unticked; the second grants everything.
        let attempts = LockIsolated(0)
        var auth = StravaAuthClient.testValue
        auth.connect = {
            let attempt = attempts.withValue { $0 += 1; return $0 }
            if attempt == 1 { throw StravaAuthError.requiredScopeMissing(granted: granted) }
            return Self.strava(scopes: Set(StravaConfig.requestedScopes))
        }
        let store = makeStore(
            persistenceClient: .mock(),
            seed: { $0.connectedServices = [Self.strava(isDisconnected: true)] },
            stravaAuth: auth
        )
        let missing = StravaPermission.missing(from: granted)

        await store.send(.syncDestinationTapped(.service(.strava))) { $0.isReconnecting = true }
        await store.receive(\.reconnectFinished) {
            $0.isReconnecting = false
            $0.alert = .stravaPermissionsMissing(missing, result: .notConnected, signInAgain: .signInAgain)
        }

        await store.send(.alert(.presented(.signInAgain))) {
            $0.alert = nil
            $0.isReconnecting = true
        }
        await store.receive(.reconnectFinished(.connected(missing: []))) {
            $0.isReconnecting = false
            $0.syncToggles[.service(.strava)] = true
        }
        await store.receive(\.delegate.serviceConnected)
    }

    /// The review of #669: Sign In Again from "Some Strava Permissions Are Off" runs over the live
    /// account the first sign-in saved. Leaving uploads unticked keeps that account, still sending.
    @Test("Sign In Again over a live account without the upload scope says the account is as it was")
    func syncSignInAgainKeepsLiveAccount() async {
        let partial = Set(StravaConfig.requestedScopes).subtracting([StravaConfig.privateActivitiesScope])
        let withoutUpload = Set(StravaConfig.requestedScopes).subtracting([StravaConfig.uploadScope])
        let attempts = LockIsolated(0)
        // The save waits for the gate, so it can't land while `send` is still running, where
        // TestStore would expect it (`AccountsFeatureTests.ConnectScript`).
        let (gate, openGate) = AsyncStream.makeStream(of: Void.self)
        var auth = StravaAuthClient.testValue
        auth.connect = {
            let attempt = attempts.withValue { $0 += 1; return $0 }
            if attempt == 2 { throw StravaAuthError.requiredScopeMissing(granted: withoutUpload) }
            for await _ in gate { break }
            // Saved, as `StravaSession.connect` saves it: the reducer reads the live account.
            @Shared(.appPreferences) var preferences
            let record = Self.strava(scopes: partial)
            $preferences.withLock { $0.connectedServices = [record] }
            return record
        }
        let store = makeStore(
            persistenceClient: .mock(),
            seed: { $0.connectedServices = [Self.strava(isDisconnected: true)] },
            stravaAuth: auth
        )
        let optional = StravaPermission.missing(from: partial)

        await store.send(.syncDestinationTapped(.service(.strava))) { $0.isReconnecting = true }
        openGate.yield()
        await store.receive(\.reconnectFinished) {
            $0.isReconnecting = false
            $0.syncToggles[.service(.strava)] = true
            $0.$preferences.withLock { $0.connectedServices = [Self.strava(scopes: partial)] }
            $0.alert = .stravaPermissionsMissing(optional, result: .connected, signInAgain: .signInAgain)
        }
        await store.receive(\.delegate.serviceConnected)

        await store.send(.alert(.presented(.signInAgain))) {
            $0.alert = nil
            $0.isReconnecting = true
        }
        await store.receive(\.reconnectFinished) {
            $0.isReconnecting = false
            $0.alert = .stravaPermissionsMissing(
                StravaPermission.missing(from: withoutUpload), result: .unchanged, signInAgain: .signInAgain
            )
        }
        #expect(store.state.syncChoices[.service(.strava)] == true)
    }

    @Test("backing out of Reconnect changes nothing and says nothing")
    func syncReconnectCancelled() async {
        let store = makeStore(
            persistenceClient: .mock(),
            seed: { $0.connectedServices = [Self.strava(isDisconnected: true)] },
            stravaAuth: Self.connecting(.failure(.denied))
        )

        await store.send(.syncDestinationTapped(.service(.strava))) {
            $0.isReconnecting = true
        }
        await store.receive(\.reconnectFinished) {
            $0.isReconnecting = false
        }
    }

    @Test("a Reconnect that fails says so")
    func syncReconnectFailed() async {
        let store = makeStore(
            persistenceClient: .mock(),
            seed: { $0.connectedServices = [Self.strava(isDisconnected: true)] },
            stravaAuth: Self.connecting(.failure(.tokenService(status: 500)))
        )

        await store.send(.syncDestinationTapped(.service(.strava))) {
            $0.isReconnecting = true
        }
        await store.receive(\.reconnectFinished) {
            $0.isReconnecting = false
            $0.alert = .stravaConnectFailed
        }
    }

    @Test("a failed Reconnect leaves an alert already up, such as the one-time unsaved-track notice (#345)")
    func syncReconnectFailedKeepsAlert() async {
        let store = makeStore(
            persistenceClient: .mock(),
            load: .loaded,
            seed: { $0.connectedServices = [Self.strava(isDisconnected: true)] },
            stravaAuth: Self.connecting(.failure(.tokenService(status: 500)))
        )
        // Any alert stands in for the notice: Delete's is the one a test can raise directly.
        await store.send(.deleteTapped) {
            $0.alert = RideSummaryFeature.deleteAlert
        }

        await store.send(.syncDestinationTapped(.service(.strava))) {
            $0.isReconnecting = true
        }
        await store.receive(\.reconnectFinished) {
            $0.isReconnecting = false
        }
    }

    @Test("Delete's confirmation no longer mentions Apple Health: nothing has been written yet")
    func deleteAlertCopy() {
        let expected = AlertState<RideSummaryFeature.Action.Alert> {
            TextState("Delete This Ride?")
        } actions: {
            ButtonState(role: .destructive, action: .confirmDelete) { TextState("Delete") }
            ButtonState(role: .cancel) { TextState("Cancel") }
        } message: {
            TextState("It will be removed from Acme Ride. This can't be undone.")
        }
        #expect(RideSummaryFeature.deleteAlert == expected)
    }
}

/// The zone arithmetic S15's Heart Rate Zones and the dashboard share (#249, #536), against
/// explicit bounds rather than a profile.
@Suite("RideDetailSeries.zoneSeconds")
struct RideZoneSecondsTests {
    private let bounds = [100...119, 120...139, 140...159, 160...179, 180...200]

    @Test("each second lands in the zone whose range holds it")
    func secondsByZone() {
        let seconds = RideDetailSeries.zoneSeconds([110: 3, 125: 2, 139: 1, 140: 4, 185: 5], zoneBounds: bounds)
        #expect(seconds == [3, 3, 4, 0, 5])
    }

    @Test("below zone 1 counts as zone 1 and above zone 5 as zone 5, as the S15 chart draws them")
    func outOfRangeClamps() {
        #expect(RideDetailSeries.zoneSeconds([60: 2, 220: 7], zoneBounds: bounds) == [2, 0, 0, 0, 7])
    }

    @Test("a BLE strap's missing second is a dropout and counts for nothing")
    func histogramSkipsStrapDropouts() {
        let points = RideSummaryFeatureTests.track(count: 4, heartRate: { $0 == 1 ? nil : 150 })
        #expect(RideDetailSeries.secondsByBPM(points) == [150: 3])
    }

    /// Code review of #249: the recorder stamps an Apple Watch sample only on the second it
    /// arrives, so counting stamped seconds credited a Watch ride with a fifth of its time.
    @Test("an Apple Watch sample stands for the seconds after it, until the next one")
    func watchSamplesHoldForward() {
        // A sample every 5 s, for 20 s: 140, 150, 160, 170.
        let points = watchTrack(count: 20) { $0 % 5 == 0 ? 140 + $0 * 2 : nil }
        #expect(RideDetailSeries.secondsByBPM(points) == [140: 5, 150: 5, 160: 5, 170: 5])
    }

    @Test("a held Watch sample expires after the hold, and never crosses a pause")
    func watchHoldLimits() {
        let hold = Int(RideDetailSeries.appleWatchHoldSeconds)
        let expired = watchTrack(count: hold + 10) { $0 == 0 ? 150 : nil }
        #expect(RideDetailSeries.secondsByBPM(expired) == [150: hold + 1])

        let paused = watchTrack(count: 10, segmentBreak: 4) { $0 == 0 ? 150 : nil }
        #expect(RideDetailSeries.secondsByBPM(paused) == [150: 4])
    }

    /// One point a second, with Apple Watch heart rate where `heartRate` gives one.
    private func watchTrack(count: Int, segmentBreak: Int? = nil, heartRate: (Int) -> Int?) -> [TrackPointDTO] {
        RideSummaryFeatureTests.track(count: count, heartRate: heartRate).enumerated().map { second, point in
            var point = point
            if point.heartRateBPM != nil { point.heartRateSource = .appleWatch }
            if let segmentBreak, second >= segmentBreak { point.segmentIndex = 1 }
            return point
        }
    }
}

@Suite("RideSummaryFeature — flagged sensors (#391)")
struct RideSummaryFlaggedSensorsTests {
    @Test("Lists this ride's flagged devices once each, in pairing order; skips healthy and other rides'")
    func flaggedSensors() {
        let rideId = UUID(0)
        let combo = UUID(1)
        let state = withDependencies {
            $0.defaultFileStorage = .inMemory
        } operation: {
            @Shared(.appPreferences) var preferences
            $preferences.withLock {
                $0.pairedSensors = [
                    PairedSensor(peripheralID: UUID(2), role: .radar, displayName: "Varia RTL515"),
                    PairedSensor(peripheralID: combo, role: .speed, displayName: "Wahoo RPM"),
                    PairedSensor(peripheralID: combo, role: .cadence, displayName: "Wahoo RPM"),
                    PairedSensor(peripheralID: UUID(3), role: .heartRate, displayName: "Wahoo TICKR"),
                ]
                $0.sensorHealth = [
                    UUID(2): SensorHealthReport(rideId: rideId, minBatteryPercent: 70, maxLinkLossesPerWindow: 12),
                    combo: SensorHealthReport(rideId: rideId, minBatteryPercent: 0, maxLinkLossesPerWindow: 43),
                    // Healthy this ride.
                    UUID(3): SensorHealthReport(rideId: rideId, minBatteryPercent: 80, maxLinkLossesPerWindow: 0),
                    // Flagged, but no longer paired.
                    UUID(5): SensorHealthReport(rideId: rideId, minBatteryPercent: 0, maxLinkLossesPerWindow: 0),
                ]
            }
            return RideSummaryFeature.State(rideId: rideId)
        }

        #expect(state.flaggedSensors == [
            .init(id: UUID(2), roles: [.radar], name: "Varia RTL515", warning: .linkUnreliable),
            .init(id: combo, roles: [.speed, .cadence], name: "Wahoo RPM", warning: .batteryLow),
        ])
    }

    @Test("A warning left by an earlier ride is the Start sheet's, not this summary's")
    func earlierRideIgnored() {
        let state = withDependencies {
            $0.defaultFileStorage = .inMemory
        } operation: {
            @Shared(.appPreferences) var preferences
            $preferences.withLock {
                $0.pairedSensors = [PairedSensor(peripheralID: UUID(1), role: .speed, displayName: "Wahoo SPEED")]
                $0.sensorHealth = [
                    UUID(1): SensorHealthReport(rideId: UUID(7), minBatteryPercent: 0, maxLinkLossesPerWindow: 0),
                ]
            }
            return RideSummaryFeature.State(rideId: UUID(8))
        }
        #expect(state.flaggedSensors.isEmpty)
    }
}

/// An immediate clock that never yields: a sleep moves `now` on and returns, or throws if the task
/// is cancelled. For a loop of sleeps that must finish however busy the pool is (#665):
/// `ImmediateClock` yields through `.background` tasks on every sleep.
private final class NonYieldingClock: Clock, Sendable {
    private let current = LockIsolated(ContinuousClock.now)

    var now: ContinuousClock.Instant { current.value }
    var minimumResolution: Duration { .zero }

    func sleep(until deadline: ContinuousClock.Instant, tolerance: Duration? = nil) async throws {
        try Task.checkCancellation()
        current.withValue { $0 = max($0, deadline) }
    }
}
