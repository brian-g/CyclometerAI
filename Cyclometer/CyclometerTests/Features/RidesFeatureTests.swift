import ComposableArchitecture
import Foundation
import Testing
import UIKit
@testable import Cyclometer

@MainActor
@Suite("RidesFeature")
struct RidesFeatureTests {

    private static func summary(
        title: String = "River Loop",
        id: UUID = UUID(),
        startedAt: Date = Date(timeIntervalSince1970: 1_700_000_000),
        distanceMeters: Double = 36_050,
        durationSeconds: TimeInterval = 4_712
    ) -> RideListSummary {
        RideListSummary(id: id, title: title, startedAt: startedAt,
                        distanceMeters: distanceMeters, durationSeconds: durationSeconds)
    }

    // MARK: - Date groups (#813)

    /// The clock and calendar a finished read groups the list by.
    private static let now = Date(timeIntervalSince1970: 1_750_000_000)
    private static let calendar = RideQueryTests.calendar()
    private static let periods = RideListPeriods(now: now, calendar: calendar)

    @Test("task loads the persisted rides into state")
    func taskLoadsRides() async {
        let rides = [Self.summary(title: "River Loop"), Self.summary(title: "Summit Climb")]
        let store = TestStore(initialState: RidesFeature.State()) {
            RidesFeature()
        } withDependencies: {
            $0.date = .constant(Self.now)
            $0.calendar = Self.calendar
            $0.persistenceClient = .mock(rides: rides)
        }

        await store.send(.task)
        await store.receive(\.reloadRides)
        await store.receive(\.ridesResponse) {
            $0.hasLoaded = true
            $0.periods = Self.periods
            $0.rides = rides
        }
    }

    /// S15 is reducer state in the tab's detail column (#251, #747), not a view-built destination —
    /// so the ride a row picked is the one whose data the detail reads.
    @Test("Tapping a ride opens its detail, which loads that ride's data")
    func tappingARideOpensItsDetail() async {
        let ride = Self.summary()
        let stats = RideStats(averageSpeedMPS: 6, maxSpeedMPS: 11, averageCadenceRPM: 88, maxCadenceRPM: 104)
        let store = TestStore(initialState: RidesFeature.State(rides: [ride])) {
            RidesFeature()
        } withDependencies: {
            $0.persistenceClient = .mock(rideStats: [ride.id: stats])
            $0.date = .constant(Date(timeIntervalSince1970: 1_750_000_000))
        }

        await store.send(.selectionChanged(ride.id)) {
            $0.detail = RideDetailFeature.State(summary: ride)
        }
        store.exhaustivity = .off
        await store.send(.detail(.presented(.task)))
        await store.finish()
        await store.skipReceivedActions()

        #expect(store.state.detail?.stats == stats)
        #expect(store.state.detail?.summary == ride)
    }

    /// The list beside the detail (#747): another row replaces it, and the screens its links
    /// pushed go with it. Back on a narrow display clears the selection.
    @Test("Picking another ride replaces the detail and what was pushed over it; nil goes back to the list")
    func selectionReplacesTheDetail() async {
        let ride = Self.summary()
        let other = Self.summary(title: "Summit Climb")
        let route = RouteSummary.previewRoutes[1]
        let store = TestStore(initialState: RidesFeature.State(rides: [ride, other])) {
            RidesFeature()
        }

        await store.send(.selectionChanged(ride.id)) {
            $0.detail = RideDetailFeature.State(summary: ride)
        }
        await store.send(.path(.push(id: 0, state: .route(RouteDetailFeature.State(summary: route))))) {
            $0.path[id: 0] = .route(RouteDetailFeature.State(summary: route))
        }
        // The ride already open: back to it, not a second copy.
        await store.send(.selectionChanged(ride.id)) {
            $0.path.removeAll()
        }
        await store.send(.selectionChanged(other.id)) {
            $0.detail = RideDetailFeature.State(summary: other)
        }
        await store.send(.selectionChanged(nil)) {
            $0.detail = nil
        }
        // A ride the list no longer has opens nothing.
        await store.send(.selectionChanged(UUID()))
    }

    /// Another row replaces S15 in place (#747): the first ride's reads go with it, so one that
    /// answers late can't land on the ride picked after it.
    @Test("A ride replaced in the detail column takes its reads with it")
    func replacedDetailsReadsAreCancelled() async {
        let first = Self.summary(title: "River Loop")
        let second = Self.summary(title: "Summit Climb")
        let firstStats = RideStats(averageSpeedMPS: 9, maxSpeedMPS: 14)
        let secondStats = RideStats(averageSpeedMPS: 6, maxSpeedMPS: 11)
        let (gate, release) = AsyncStream<Void>.makeStream()
        var client = PersistenceClient.mock(rides: [first, second])
        client.fetchRideStats = { id in
            guard id == first.id else { return secondStats }
            // Held until released, or until the read is cancelled.
            for await _ in gate { break }
            return firstStats
        }
        let store = TestStore(initialState: RidesFeature.State(rides: [first, second])) {
            RidesFeature()
        } withDependencies: {
            $0.persistenceClient = client
            $0.date = .constant(Date(timeIntervalSince1970: 1_750_000_000))
        }
        store.exhaustivity = .off

        await store.send(.selectionChanged(first.id))
        await store.send(.detail(.presented(.task)))
        await store.send(.selectionChanged(second.id))
        await store.send(.detail(.presented(.task)))
        await store.receive(\.detail.presented.statsLoaded)
        // The first ride's read answers only now, after the second's.
        release.yield()
        release.finish()
        await store.finish()
        // Not strict: with the first ride's read cancelled, nothing may be left to skip.
        await store.skipReceivedActions(strict: false)

        #expect(store.state.detail?.summary.id == second.id)
        #expect(store.state.detail?.stats == secondStats)
    }

    /// With the list beside it, a swipe can delete the ride the detail shows (#747).
    @Test("Deleting the open ride closes it; deleting one pushed over another closes it and what is above")
    func deletingClosesTheRidesScreens() async {
        let ride = Self.summary()
        let other = Self.summary(title: "Summit Climb")
        let route = RouteSummary.previewRoutes[1]
        var state = RidesFeature.State(rides: [ride, other])
        state.detail = RideDetailFeature.State(summary: ride)
        state.path.append(.route(RouteDetailFeature.State(summary: route)))
        state.path.append(.ride(RideDetailFeature.State(summary: other)))
        state.path.append(.route(RouteDetailFeature.State(summary: route)))
        let store = TestStore(initialState: state) {
            RidesFeature()
        } withDependencies: {
            $0.persistenceClient = .mock(rides: [ride, other])
            $0.healthKitClient.deleteWorkout = { _ in }
        }
        store.exhaustivity = .off

        await store.send(.deleteRecordedRide(other.id))
        #expect(store.state.detail?.summary.id == ride.id)
        #expect(store.state.path.count == 1)

        await store.send(.deleteRecordedRide(ride.id))
        #expect(store.state.detail == nil)
        #expect(store.state.path.isEmpty)
        await store.finish()
    }

    /// The swipe action's whole job (#261). Deleting is optimistic: the row leaves
    /// state immediately, and the ride's Health workout (#452), then everything persistence
    /// holds for it, is let go of.
    @Test("Deleting a recorded ride removes it from state and deletes its Health workout, then the ride")
    func deleteRecordedRideReachesPersistence() async {
        let deleted = LockIsolated<[String]>([])
        let ride = Self.summary()
        let store = TestStore(initialState: RidesFeature.State(rides: [ride])) {
            RidesFeature()
        } withDependencies: {
            $0.persistenceClient = .mock(onDeleteRide: { id in deleted.withValue { $0.append("ride \(id)") } })
            $0.healthKitClient = .mock(onDeleteWorkout: { id in deleted.withValue { $0.append("workout \(id)") } })
        }

        await store.send(.deleteRecordedRide(ride.id)) {
            $0.rides = []
            $0.deletingRideIds = [ride.id]
        }
        await store.receive(\.deleteFinished) {
            $0.deletingRideIds = []
        }

        #expect(deleted.value == ["workout \(ride.id)", "ride \(ride.id)"])
    }

    /// The delete can wait behind a workout backfill (#452). A read that lands in that wait still
    /// has the row, and must not put it back.
    @Test("A reload while a delete is still running doesn't bring the row back")
    func reloadDuringDeleteKeepsRowGone() async {
        let ride = Self.summary()
        let (deleteStarted, deleteStartedContinuation) = AsyncStream<Void>.makeStream()
        let (release, releaseContinuation) = AsyncStream<Void>.makeStream()
        let store = TestStore(initialState: RidesFeature.State(rides: [ride])) {
            RidesFeature()
        } withDependencies: {
            $0.date = .constant(Self.now)
            $0.calendar = Self.calendar
            $0.persistenceClient = .mock(rides: [ride])
            $0.healthKitClient = .mock(onDeleteWorkout: { _ in
                deleteStartedContinuation.yield()
                for await _ in release { break }
            })
        }

        await store.send(.deleteRecordedRide(ride.id)) {
            $0.rides = []
            $0.deletingRideIds = [ride.id]
        }
        for await _ in deleteStarted { break }
        await store.send(.reloadRides)
        await store.receive(\.ridesResponse) {
            $0.hasLoaded = true
            $0.periods = Self.periods
        }
        releaseContinuation.yield()
        await store.receive(\.deleteFinished) {
            $0.deletingRideIds = []
        }
    }

    /// The row is removed optimistically, so a failed write would otherwise leave the
    /// list quietly disagreeing with the store — this re-syncs from it instead.
    @Test("A failed delete re-syncs state from the store rather than trusting the optimistic removal")
    func deleteFailureRecoversState() async {
        let ride = Self.summary()
        let store = TestStore(initialState: RidesFeature.State(rides: [ride])) {
            RidesFeature()
        } withDependencies: {
            $0.date = .constant(Self.now)
            $0.calendar = Self.calendar
            var client = PersistenceClient.mock(rides: [ride])
            client.deleteRide = { _ in throw PersistenceError.rideNotFound }
            $0.persistenceClient = client
            $0.healthKitClient.deleteWorkout = { _ in }
        }

        await store.send(.deleteRecordedRide(ride.id)) {
            $0.rides = []
            $0.deletingRideIds = [ride.id]
        }
        await store.receive(\.deleteFinished) {
            $0.deletingRideIds = []
        }
        await store.receive(\.deleteFailed)
        await store.receive(\.reloadRides)
        await store.receive(\.ridesResponse) {
            $0.hasLoaded = true
            $0.periods = Self.periods
            $0.rides = [ride]
        }
    }

    /// `AppFeature` sends it once the ride-end save's `finalizeRide` has landed (#725), so one
    /// read finds the ride: nothing polls.
    @Test("rideFinalized reloads the list once and captures the map thumbnails")
    func rideFinalizedReloadsAndCaptures() async {
        let ride = Self.summary()
        let store = TestStore(initialState: RidesFeature.State()) {
            RidesFeature()
        } withDependencies: {
            $0.date = .constant(Self.now)
            $0.calendar = Self.calendar
            $0.persistenceClient = .mock(rides: [ride])
        }

        await store.send(.rideFinalized(ride.id))
        await store.receive(\.reloadRides)
        await store.receive(\.captureMapThumbnails)
        await store.receive(\.ridesResponse) {
            $0.hasLoaded = true
            $0.periods = Self.periods
            $0.rides = [ride]
        }
    }

    // MARK: - Map thumbnail (#248)

    /// Two points with a fix, enough for `RideMapThumbnail` to draw a line.
    private static func track(_ rideId: UUID) -> [TrackPointDTO] {
        [(43.070, -89.400), (43.071, -89.401)].map { latitude, longitude in
            TrackPointDTO(
                rideId: rideId, timestamp: Date(timeIntervalSince1970: 1_700_000_000),
                latitude: latitude, longitude: longitude,
                altitudeMeters: 0, horizontalAccuracyMeters: 5,
                speedSource: .gps, heartRateSource: .none
            )
        }
    }

    /// A PNG that decodes, so the row's images are real rather than a stand-in `Data`.
    nonisolated private static let png: Data = UIGraphicsImageRenderer(size: CGSize(width: 2, height: 2)).pngData { context in
        UIColor.gray.setFill()
        context.fill(CGRect(x: 0, y: 0, width: 2, height: 2))
    }

    private static func isLoaded(_ thumbnail: MapThumbnail?) -> Bool {
        if case .loaded = thumbnail { return true }
        return false
    }

    @Test("a row's first appearance reads and decodes its thumbnail, once")
    func rowAppearanceLoadsThumbnail() async {
        let ride = Self.summary()
        let reads = LockIsolated(0)
        let store = TestStore(initialState: RidesFeature.State()) {
            RidesFeature()
        } withDependencies: {
            var client = PersistenceClient.mock()
            client.fetchRideMapThumbnail = { _ in
                reads.withValue { $0 += 1 }
                return RideMapThumbnailData(light: Self.png, dark: Self.png)
            }
            $0.persistenceClient = client
        }
        store.exhaustivity = .off(showSkippedAssertions: false)

        await store.send(.rowAppeared(ride.id)) {
            $0.thumbnails[ride.id] = .loading
        }
        await store.receive(\.thumbnailLoaded)
        #expect(Self.isLoaded(store.state.thumbnails[ride.id]))

        // Scrolled away and back: already loaded, so no second read.
        await store.send(.rowAppeared(ride.id))
        #expect(reads.value == 1)
    }

    @Test("a ride with no stored image shows as missing")
    func rowWithoutImageIsMissing() async {
        let ride = Self.summary()
        let store = TestStore(initialState: RidesFeature.State()) {
            RidesFeature()
        } withDependencies: {
            $0.persistenceClient = .mock()
        }

        await store.send(.rowAppeared(ride.id)) {
            $0.thumbnails[ride.id] = .loading
        }
        await store.receive(\.thumbnailLoaded) {
            $0.thumbnails[ride.id] = .missing
        }
    }

    /// The row is already on screen with the placeholder when the capture lands, and it
    /// won't appear again, so the reducer has to go back for it.
    @Test("after a Finish, a row on screen without an image picks up the capture")
    func captureRefreshesMissingRows() async {
        let ride = Self.summary()
        let captured = LockIsolated(false)
        var state = RidesFeature.State()
        state.thumbnails[ride.id] = .missing
        let store = TestStore(initialState: state) {
            RidesFeature()
        } withDependencies: {
            $0.date = .constant(Self.now)
            $0.calendar = Self.calendar
            var client = PersistenceClient.mock(trackPoints: [ride.id: Self.track(ride.id)], rides: [ride])
            client.fetchRideIdsMissingMapThumbnail = { captured.value ? [] : [ride.id] }
            client.saveRideMapThumbnail = { _, _, _ in captured.setValue(true) }
            client.fetchRideMapThumbnail = { _ in
                captured.value ? RideMapThumbnailData(light: Self.png, dark: Self.png) : nil
            }
            $0.persistenceClient = client
            $0.mapSnapshotClient = MapSnapshotClient { _, _, _, _ in Self.png }
        }
        store.exhaustivity = .off(showSkippedAssertions: false)

        await store.send(.rideFinalized(ride.id))
        await store.receive(\.captureMapThumbnails)
        await store.receive(\.mapThumbnailsCaptured)
        await store.receive(\.thumbnailLoaded)
        #expect(Self.isLoaded(store.state.thumbnails[ride.id]))
    }

    /// A trainer ride, or one already captured: nothing new, so no rows are re-read.
    @Test("a capture that stores nothing doesn't re-read any rows")
    func captureOfNothingReadsNothing() async {
        let ride = Self.summary()
        let store = TestStore(initialState: RidesFeature.State()) {
            RidesFeature()
        } withDependencies: {
            $0.date = .constant(Self.now)
            $0.calendar = Self.calendar
            $0.persistenceClient = .mock(rides: [ride], rideIdsMissingMapThumbnail: [ride.id])
        }

        await store.send(.rideFinalized(ride.id))
        await store.receive(\.reloadRides)
        await store.receive(\.captureMapThumbnails)
        await store.receive(\.ridesResponse) {
            $0.hasLoaded = true
            $0.periods = Self.periods
            $0.rides = [ride]
        }
        // Exhaustive: a `mapThumbnailsCaptured` would fail the test here.
    }

    /// #831: the first read can land before the ride's indoor check does.
    @Test("after a Finish, an indoor ride is checked and the list read again")
    func finishChecksForIndoor() async {
        let ride = Self.summary()
        let checked = LockIsolated(false)
        let store = TestStore(initialState: RidesFeature.State()) {
            RidesFeature()
        } withDependencies: {
            $0.date = .constant(Self.now)
            $0.calendar = Self.calendar
            var client = PersistenceClient.mock(trackPoints: [ride.id: IndoorRideTests.trainerTrack])
            client.fetchRideIdsMissingIndoorCheck = { checked.value ? [] : [ride.id] }
            client.saveRideIsIndoor = { _, isIndoor in checked.setValue(isIndoor) }
            client.fetchRides = {
                var ride = ride
                ride.isIndoor = checked.value
                return [ride]
            }
            $0.persistenceClient = client
        }
        store.exhaustivity = .off(showSkippedAssertions: false)

        await store.send(.captureMapThumbnails)
        await store.receive(\.reloadRides)
        await store.receive(\.ridesResponse)
        #expect(store.state.rides.map(\.isIndoor) == [true])
    }

    /// Exhaustive: a read of the image would fail the test.
    @Test("an indoor ride's row reads no map thumbnail")
    func indoorRowReadsNoThumbnail() async {
        var ride = Self.summary()
        ride.isIndoor = true
        let store = TestStore(initialState: RidesFeature.State(rides: [ride])) { RidesFeature() }
        await store.send(.rowAppeared(ride.id))
    }

    /// The #248 review's finding: the capture used to start from inside the list's poll, so a
    /// delete in the seconds after a Finish cancelled it before it began. The capture keeps its
    /// own cancel id, apart from the reload a delete cancels.
    @Test("a delete right after a Finish doesn't stop its thumbnail")
    func deleteAfterFinishKeepsTheCapture() async {
        let ride = Self.summary()
        let older = Self.summary(title: "Older")
        let captured = LockIsolated(false)
        var state = RidesFeature.State()
        state.rides = [older]
        let store = TestStore(initialState: state) {
            RidesFeature()
        } withDependencies: {
            $0.date = .constant(Self.now)
            $0.calendar = Self.calendar
            var client = PersistenceClient.mock(trackPoints: [ride.id: Self.track(ride.id)], rides: [ride, older])
            client.fetchRideIdsMissingMapThumbnail = { captured.value ? [] : [ride.id] }
            client.saveRideMapThumbnail = { _, _, _ in captured.setValue(true) }
            $0.persistenceClient = client
            $0.healthKitClient.deleteWorkout = { _ in }
            $0.mapSnapshotClient = MapSnapshotClient { _, _, _, _ in Self.png }
        }
        store.exhaustivity = .off(showSkippedAssertions: false)

        await store.send(.rideFinalized(ride.id))
        await store.send(.deleteRecordedRide(older.id))
        // The image itself, not `mapThumbnailsCaptured`: a capture this quick can land before the
        // delete is sent, which skips the actions already received.
        await expectEventually { captured.value }
        await store.finish()
    }

    /// Once rendering, the capture must not sit under the list's cancel id either.
    @Test("a delete while the thumbnail renders doesn't cancel the render")
    func deleteDuringCaptureKeepsTheCapture() async {
        let ride = Self.summary()
        let older = Self.summary(title: "Older", startedAt: Date(timeIntervalSince1970: 1_600_000_000))
        let captured = LockIsolated(false)
        let (renderStarted, renderStartedContinuation) = AsyncStream<Void>.makeStream()
        let (release, releaseContinuation) = AsyncStream<Void>.makeStream()
        let store = TestStore(initialState: RidesFeature.State()) {
            RidesFeature()
        } withDependencies: {
            $0.date = .constant(Self.now)
            $0.calendar = Self.calendar
            var client = PersistenceClient.mock(trackPoints: [ride.id: Self.track(ride.id)], rides: [ride, older])
            client.fetchRideIdsMissingMapThumbnail = { captured.value ? [] : [ride.id] }
            client.saveRideMapThumbnail = { _, _, _ in captured.setValue(true) }
            $0.persistenceClient = client
            $0.healthKitClient.deleteWorkout = { _ in }
            // Holds the first render until the delete has gone through.
            $0.mapSnapshotClient = MapSnapshotClient { _, _, _, style in
                if style == .light {
                    renderStartedContinuation.yield()
                    for await _ in release { break }
                }
                try Task.checkCancellation()
                return Self.png
            }
        }
        store.exhaustivity = .off(showSkippedAssertions: false)

        await store.send(.rideFinalized(ride.id))
        await store.receive(\.captureMapThumbnails)
        for await _ in renderStarted { break }

        await store.send(.deleteRecordedRide(older.id))
        releaseContinuation.yield()

        await store.receive(\.mapThumbnailsCaptured)
        #expect(captured.value)
    }

    /// Every capture shares one id and the newest wins, so an offline launch's backfill and
    /// a Finish don't both render and save the same rides.
    @Test("a second capture replaces the one in flight rather than running beside it")
    func captureCancelsTheOneInFlight() async {
        let ride = Self.summary()
        let saves = LockIsolated(0)
        let renders = LockIsolated(0)
        let (firstStarted, firstStartedContinuation) = AsyncStream<Void>.makeStream()
        let store = TestStore(initialState: RidesFeature.State()) {
            RidesFeature()
        } withDependencies: {
            var client = PersistenceClient.mock(trackPoints: [ride.id: Self.track(ride.id)])
            client.fetchRideIdsMissingMapThumbnail = { saves.value > 0 ? [] : [ride.id] }
            client.saveRideMapThumbnail = { _, _, _ in saves.withValue { $0 += 1 } }
            $0.persistenceClient = client
            // The first render hangs until cancelled, like one waiting on a dead network.
            $0.mapSnapshotClient = MapSnapshotClient { _, _, _, _ in
                let render = renders.withValue { $0 += 1; return $0 }
                if render == 1 {
                    firstStartedContinuation.yield()
                    try await Task.never()
                }
                return Self.png
            }
        }
        store.exhaustivity = .off(showSkippedAssertions: false)

        await store.send(.captureMapThumbnails)
        for await _ in firstStarted { break }
        await store.send(.captureMapThumbnails)
        await store.receive(\.mapThumbnailsCaptured)

        // The first run never saves: it was cancelled with a render still hanging. One
        // save, from the second run, rather than one from each.
        #expect(saves.value == 1)
    }

    // MARK: S15 → S20 (#426)

    /// S20 pushed from a ride's Route section sits on the Rides stack, so its Use Route has to
    /// leave through this feature, as it leaves `RoutesFeature`, to reach `AppFeature`.
    @Test("Use Route on an S20 opened from a ride leaves the stack as the Rides feature's delegate")
    func useRouteFromARidesRouteBubblesOut() async {
        let ride = Self.summary()
        let route = RouteSummary.previewRoutes[1]
        let store = TestStore(initialState: RidesFeature.State(rides: [ride])) {
            RidesFeature()
        }

        await store.send(.selectionChanged(ride.id)) {
            $0.detail = RideDetailFeature.State(summary: ride)
        }
        await store.send(.path(.push(id: 0, state: .route(RouteDetailFeature.State(summary: route))))) {
            $0.path[id: 0] = .route(RouteDetailFeature.State(summary: route))
        }
        await store.send(.path(.element(id: 0, action: .route(.useRouteButtonTapped))))
        await store.receive(\.path[id: 0].route.delegate.useRoute, route.reference)
        await store.receive(\.delegate.useRoute, route.reference)
    }

    // MARK: S15 Edit (#538)

    /// S14 reloads to show the new title. The other copies of the ride (S15 → S20 → Previous Rides →
    /// S15) are left as they are: each reads the title back when it reappears. An edit from the S15
    /// in the detail column reloads the same way as one from an S15 pushed over it.
    @Test("an edit saved in S15 reloads S14 and leaves the rest of the stack to reload itself",
          arguments: [false, true])
    func rideEditedReloadsRides(fromDetail: Bool) async throws {
        let ride = Self.summary()
        let other = Self.summary(title: "Summit Climb")
        let route = RouteSummary.previewRoutes[1]
        var routeState = RouteDetailFeature.State(summary: route)
        routeState.previousRides = [RouteRideSummary(rideId: ride.id, title: ride.title, startedAt: ride.startedAt,
                                                     durationSeconds: ride.durationSeconds, distanceMeters: ride.distanceMeters)]
        var detail = RideDetailFeature.State(summary: ride)
        detail.stats = RideStats(averageSpeedMPS: 6, maxSpeedMPS: 11)
        var state = RidesFeature.State(rides: [ride, other])
        state.detail = detail
        state.path.append(.route(routeState))
        state.path.append(.ride(detail))
        state.path.append(.ride(RideDetailFeature.State(summary: other)))
        var renamed = ride
        renamed.title = "Hill Loop"
        let store = TestStore(initialState: state) {
            RidesFeature()
        } withDependencies: {
            $0.date = .constant(Self.now)
            $0.calendar = Self.calendar
            $0.persistenceClient = .mock(rides: [renamed, other])
        }

        let edited = RideDetailFeature.Action.delegate(.rideEdited(id: ride.id, title: "Hill Loop", notes: "Windy"))
        let stackID = try #require(store.state.path.ids.dropFirst().first)
        await store.send(fromDetail ? .detail(.presented(edited)) : .path(.element(id: stackID, action: .ride(edited))))
        await store.receive(\.reloadRides)
        await store.receive(\.ridesResponse) {
            $0.hasLoaded = true
            $0.periods = Self.periods
            $0.rides = [renamed, other]
        }
    }

    // MARK: Date groups (#813)

    @Test("deleting the last ride of a group removes its header")
    func deletingLastRideRemovesSection() async {
        let recent = Self.summary(startedAt: Self.now)
        let old = Self.summary(title: "Old")
        var state = RidesFeature.State(rides: [recent, old])
        state.periods = Self.periods
        let store = TestStore(initialState: state) {
            RidesFeature()
        } withDependencies: {
            $0.persistenceClient = .mock()
            $0.healthKitClient = .mock()
        }
        #expect(store.state.sections.count == 2)

        await store.send(.deleteRecordedRide(old.id)) {
            $0.rides = [recent]
            $0.deletingRideIds = [old.id]
        }
        #expect(store.state.sections == [RideListSection(id: .thisWeek, rides: [recent])])
        await store.receive(\.deleteFinished) {
            $0.deletingRideIds = []
        }
    }

    /// The list last loaded last week: the read a Finish starts brings the groups up to date too.
    @Test("a newly finished ride leads This Week, even when the list was read in another week")
    func finishedRideLeadsThisWeek() async {
        let lastWeek = Self.now.addingTimeInterval(-7 * 86_400)
        let finished = Self.summary(title: "Finished", startedAt: Self.now)
        let older = Self.summary(title: "Older", startedAt: lastWeek)
        var state = RidesFeature.State(rides: [older])
        state.periods = RideListPeriods(now: lastWeek, calendar: Self.calendar)
        let store = TestStore(initialState: state) {
            RidesFeature()
        } withDependencies: {
            $0.date = .constant(Self.now)
            $0.calendar = Self.calendar
            $0.persistenceClient = .mock(rides: [finished, older])
        }
        store.exhaustivity = .off(showSkippedAssertions: false)

        await store.send(.rideFinalized(finished.id))
        await store.receive(\.ridesResponse)
        #expect(store.state.sections == [
            RideListSection(id: .thisWeek, rides: [finished]), RideListSection(id: .lastWeek, rides: [older]),
        ])
    }

    @Test("a new week moves the rides to Last Week, on returning to the app or at midnight with the list open",
          arguments: [false, true])
    func newWeekRegroups(atMidnight: Bool) async {
        let ride = Self.summary(startedAt: Self.now)
        let nextWeek = Self.now.addingTimeInterval(7 * 86_400)
        var state = RidesFeature.State(rides: [ride])
        state.periods = Self.periods
        let store = TestStore(initialState: state) {
            RidesFeature()
        } withDependencies: {
            $0.date = .constant(nextWeek)
            $0.calendar = Self.calendar
        }
        #expect(store.state.sections.map(\.id) == [.thisWeek])

        await store.send(atMidnight ? .dayChanged : .appBecameActive) {
            $0.periods = RideListPeriods(now: nextWeek, calendar: Self.calendar)
        }
        #expect(store.state.sections.map(\.id) == [.lastWeek])
    }

    /// Exhaustive, with no clock or calendar given: reading either would fail the test.
    @Test("becoming active before the first read does nothing")
    func becomingActiveBeforeFirstRead() async {
        let store = TestStore(initialState: RidesFeature.State()) { RidesFeature() }
        await store.send(.appBecameActive)
    }
}
