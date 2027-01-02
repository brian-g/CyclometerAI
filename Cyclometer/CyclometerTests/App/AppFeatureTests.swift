import Testing
import Foundation
import ComposableArchitecture
import SwiftUI
@testable import Cyclometer

@MainActor
@Suite("AppFeature — dashboard / accessory lifecycle")
struct AppFeatureTests {

    /// Minimizing the dashboard hides the cover but keeps the ride alive, so the
    /// accessory strip takes over (S05.3).
    @Test("dashboardDismissed hides cover but keeps the active ride")
    func dashboardDismissedKeepsRide() async {
        let store = TestStore(
            initialState: AppFeature.State(
                activeRide: ActiveRideFeature.State(recordingState: .active),
                isDashboardPresented: true
            )
        ) {
            AppFeature()
        }

        await store.send(.dashboardDismissed) {
            $0.isDashboardPresented = false
        }
        // Dropping to the accessory strip also hands the screen back to the system
        // (#110) — see AppScreenPowerTests for what that transition actually does.
        await store.receive(\.screenVisibilityChanged)
        #expect(store.state.activeRide != nil)
    }

    /// S15 can be opened from S20's Previous Rides on the Routes tab (#426). An edit saved there
    /// reaches S14 on the Rides tab through here (#538).
    @Test("a ride edited on the Routes tab reloads S14")
    func rideEditedOnRoutesReloadsRides() async {
        let store = TestStore(initialState: AppFeature.State()) {
            AppFeature()
        } withDependencies: {
            $0.date = .constant(Date(timeIntervalSince1970: 1_000_000))
            $0.calendar = Calendar(identifier: .gregorian)
            $0.persistenceClient = .mock()
        }
        store.exhaustivity = .off

        await store.send(.routes(.delegate(.rideEdited)))
        await store.receive(\.rides.reloadRides)
    }

    /// The Rides list's date groups follow a day that changed while the app was away (#813).
    @Test("returning to the foreground tells the Rides tab")
    func activeReachesRides() async {
        let store = TestStore(initialState: AppFeature.State()) {
            AppFeature()
        } withDependencies: {
            $0.date = .constant(Date(timeIntervalSince1970: 1_000_000))
            $0.persistenceClient = .mock()
        }
        store.exhaustivity = .off

        await store.send(.scenePhaseChanged(.active))
        await store.receive(\.rides.appBecameActive)
    }

    /// Tapping the accessory re-presents the full-screen dashboard.
    @Test("dashboardOpened re-presents the dashboard while a ride is active")
    func dashboardOpenedRepresents() async {
        let store = TestStore(
            initialState: AppFeature.State(
                activeRide: ActiveRideFeature.State(recordingState: .active),
                isDashboardPresented: false
            )
        ) {
            AppFeature()
        } withDependencies: {
            $0.continuousClock = TestClock()
            $0.screenClient = .testValue
        }

        await store.send(.dashboardOpened) {
            $0.isDashboardPresented = true
        }
        // Presenting takes the screen (#110), which arms the auto-dim countdown;
        // minimizing again releases it so the countdown doesn't outlive the test.
        await store.receive(\.screenVisibilityChanged) { $0.mirrorDashboardVisibility() }
        await store.send(.dashboardDismissed) {
            $0.isDashboardPresented = false
        }
        await store.receive(\.screenVisibilityChanged) { $0.mirrorDashboardVisibility() }
    }

    /// Minimising tears the dashboard view down, so the page lives in the ride's
    /// state: reopening lands where the rider left off (#333 PR review).
    @Test("Reopening the dashboard returns to the page it was minimised from")
    func reopeningKeepsThePage() async {
        var ride = ActiveRideFeature.State(recordingState: .active)
        ride.isDashboardVisible = true  // Already on screen, as AppFeature would have told it (#152).
        let store = TestStore(
            initialState: AppFeature.State(activeRide: ride, isDashboardPresented: true)
        ) {
            AppFeature()
        } withDependencies: {
            $0.continuousClock = TestClock()
            $0.screenClient = .testValue
        }

        await store.send(.activeRide(.dashboardPageChanged(1))) {
            $0.activeRide?.dashboardPage = 1
        }
        await store.send(.dashboardDismissed) { $0.isDashboardPresented = false }
        await store.receive(\.screenVisibilityChanged) { $0.mirrorDashboardVisibility() }
        await store.send(.dashboardOpened) { $0.isDashboardPresented = true }
        await store.receive(\.screenVisibilityChanged) { $0.mirrorDashboardVisibility() }
        #expect(store.state.activeRide?.dashboardPage == 1)

        await store.send(.dashboardDismissed) { $0.isDashboardPresented = false }
        await store.receive(\.screenVisibilityChanged) { $0.mirrorDashboardVisibility() }
    }

    /// With no active ride, `dashboardOpened` is a no-op (accessory can't be shown).
    @Test("dashboardOpened is a no-op with no active ride")
    func dashboardOpenedNoRide() async {
        let store = TestStore(initialState: AppFeature.State()) {
            AppFeature()
        }

        await store.send(.dashboardOpened)
    }

    /// A swipe-kill from the app switcher passes through `.inactive` and is then SIGKILLed, so the
    /// points buffered since the last 30 s checkpoint are written as the app stops being active (#505).
    @Test("Leaving the foreground mid-ride writes the buffered track points")
    func resigningActiveFlushesTrackPoints() async {
        let buffer = RideDataBuffer()
        await buffer.append(TrackPointDTO(
            rideId: UUID(0), timestamp: Date(timeIntervalSince1970: 1), latitude: 43, longitude: -89,
            altitudeMeters: nil, horizontalAccuracyMeters: 5, speedMPS: 4, speedSource: .gps,
            heartRateBPM: nil, heartRateSource: .none, cadenceRPM: nil, powerWatts: nil
        ))
        let flushed = LockIsolated<[TrackPointDTO]>([])
        let store = TestStore(
            initialState: AppFeature.State(activeRide: ActiveRideFeature.State(recordingState: .active))
        ) {
            AppFeature()
        } withDependencies: {
            $0.rideDataBuffer = buffer
            $0.persistenceClient = .mock(onFlush: { flushed.setValue($0) })
        }
        store.exhaustivity = .off

        await store.send(.scenePhaseChanged(.inactive))
        await store.receive(\.activeRide.trackRecorder.appResignedActive)
        await store.finish()

        #expect(flushed.value.map(\.speedMPS) == [4])
    }

    /// Regression: the ride's long-running effects (1 Hz timer, HR, radar,
    /// location) are started by AppFeature when the ride begins — bound to
    /// `activeRide` via `.ifLet` — NOT by a dashboard-view `.task`. This is what
    /// keeps the timer running when the dashboard is minimized to the accessory
    /// strip; previously the effects died with the dismissed dashboard view.
    @Test("Ride effects are started at the ride level, not by the dashboard view")
    func rideEffectsStartAtRideLevel() async {
        let store = TestStore(initialState: AppFeature.State()) {
            AppFeature()
        } withDependencies: {
            $0.calendar = Calendar(identifier: .gregorian)
            $0.continuousClock = TestClock()   // timer suspends; cancelled on finish
            $0.date = .constant(Date(timeIntervalSince1970: 1_000_000))
            $0.uuid = .incrementing
            $0.bleHRClient = .testValue
            $0.variaRadarClient = .testValue
            $0.locationClient = .testValue
            $0.hapticsClient = .testValue
            $0.persistenceClient.finalizeRide = { _, _, _, _, _ in }
        }
        store.exhaustivity = .off

        // Begin a ride via the start-sheet delegate. No dashboard cover / accessory
        // view is ever instantiated in this test — yet the ride still starts its
        // effects, because AppFeature emits `.task` itself.
        await store.send(.startRideButtonTapped)
        await store.send(.startSheet(.presented(.delegate(.startRide(rideId: UUID(0), route: nil)))))
        await store.receive(\.activeRide.task)
        #expect(store.state.activeRide?.recordingState == .active)

        // Finish via the real flow (pause → confirm) so the finish alert is
        // actually presented; this tears every ride effect down (activeRide → nil
        // via .ifLet) and lets the store settle cleanly.
        await store.send(.activeRide(.pauseTapped))
        await store.send(.activeRide(.finishTapped))
        await store.send(.activeRide(.finishAlert(.presented(.confirmFinish))))
        await store.receive(\.activeRide.delegate.finished)
        await store.finish()
        #expect(store.state.activeRide == nil)
    }

    /// #800: starting a ride used to switch to the Rides tab beneath the dashboard, so the rider
    /// came back to a screen they hadn't left from.
    @Test("Starting and finishing a ride leaves the rider on the tab and screen they started from",
          arguments: [AppFeature.Tab.rides, .routes, .settings])
    func rideKeepsTheTab(tab: AppFeature.Tab) async {
        var initialState = AppFeature.State()
        initialState.selectedTab = tab
        initialState.routes.detail = RouteDetailFeature.State(summary: RouteSummary.previewRoutes[0])
        let store = TestStore(initialState: initialState) {
            AppFeature()
        } withDependencies: {
            $0.calendar = Calendar(identifier: .gregorian)
            $0.continuousClock = TestClock()
            $0.date = .constant(Date(timeIntervalSince1970: 1_000_000))
            $0.uuid = .incrementing
            $0.bleHRClient = .testValue
            $0.variaRadarClient = .testValue
            $0.locationClient = .testValue
            $0.hapticsClient = .testValue
            $0.persistenceClient.finalizeRide = { _, _, _, _, _ in }
        }
        store.exhaustivity = .off

        await store.send(.startRideButtonTapped)
        await store.send(.startSheet(.presented(.delegate(.startRide(rideId: UUID(0), route: nil)))))
        await store.receive(\.activeRide.task)
        #expect(store.state.isDashboardPresented)
        #expect(store.state.selectedTab == tab)

        await store.send(.activeRide(.pauseTapped))
        await store.send(.activeRide(.finishTapped))
        await store.send(.activeRide(.finishAlert(.presented(.confirmFinish))))
        await store.receive(\.activeRide.delegate.finished)
        await store.finish()
        #expect(store.state.activeRide == nil)
        #expect(store.state.selectedTab == tab)
        #expect(store.state.routes.detail?.summary == RouteSummary.previewRoutes[0])
    }

    /// #800: Settings stays up beneath the dashboard, so a number field there keeps its focus and
    /// never commits by losing it. The ride must still use what the rider typed.
    @Test("A wheel size or HR override still being typed when a ride starts counts for the ride")
    func startingARideCommitsSettingsEntries() async {
        let pushedMM = LockIsolated<[Int]>([])
        var initialState = AppFeature.State()
        initialState.selectedTab = .settings
        initialState.settings.customCircumferenceDraft = "2222"
        initialState.settings.restingOverrideDraft = "48"
        initialState.settings.maxOverrideDraft = "191"
        let store = TestStore(initialState: initialState) {
            AppFeature()
        } withDependencies: {
            $0.continuousClock = TestClock()
            $0.date = .constant(Date(timeIntervalSince1970: 1_000_000))
            $0.calendar = Calendar(identifier: .gregorian)
            $0.uuid = .incrementing
            $0.bleCSCClient = .testValue
            $0.bleCSCClient.setWheelCircumference = { mm in pushedMM.withValue { $0.append(mm) } }
            $0.bleHRClient = .testValue
            $0.variaRadarClient = .testValue
            $0.locationClient = .testValue
            $0.hapticsClient = .testValue
        }
        store.exhaustivity = .off

        await store.send(.startRideButtonTapped)
        await store.send(.startSheet(.presented(.delegate(.startRide(rideId: UUID(0), route: nil)))))
        await store.receive(\.activeRide.task)
        #expect(store.state.settings.preferences.wheelCircumferenceMM == 2222)
        #expect(store.state.settings.riderProfile.restingOverrideBPM == 48)
        #expect(store.state.settings.riderProfile.maxOverrideBPM == 191)
        await expectEventually { !pushedMM.value.isEmpty }
        #expect(Set(pushedMM.value) == [2222], "The ride never starts on the old wheel size")
        await store.skipInFlightEffects(strict: false)
    }

    /// #175: `.task` discovers a Ride a kill left behind and resumes it — the
    /// `AppFeature`-level wiring companion to `ActiveRideFeatureTests`'
    /// `State(resuming:)` tests and `RideRecordingTests.killAndRelaunchResumesRide`,
    /// neither of which exercises this reducer.
    @Test("task discovers a resumable ride and presents the dashboard")
    func taskDiscoversResumableRide() async {
        let summary = RideSummaryUpdate(
            rideId: UUID(), recordingState: .active,
            durationSeconds: 120, distanceMeters: 800, averageSpeedMPS: 5, maxSpeedMPS: 9
        )
        let store = TestStore(initialState: AppFeature.State()) {
            AppFeature()
        } withDependencies: {
            $0.continuousClock = TestClock()
            $0.date = .constant(Date(timeIntervalSince1970: 1_000_000))
            $0.calendar = Calendar(identifier: .gregorian)
            $0.uuid = .incrementing
            $0.bleCSCClient = .testValue
            $0.variaRadarClient = .testValue
            $0.bleHRClient = .testValue
            $0.screenClient = .testValue
            $0.hapticsClient = .testValue
            $0.locationClient = .testValue
            $0.persistenceClient = .mock(resumableRide: summary)
        }
        store.exhaustivity = .off

        await store.send(.task)
        await store.receive(\.resumableRideFetched)
        #expect(store.state.activeRide?.rideId == summary.rideId)
        #expect(store.state.activeRide?.recordingState == .active)
        #expect(store.state.isDashboardPresented == true)
        #expect(store.state.selectedTab == .rides)
        await store.receive(\.activeRide.task)
    }

    /// #273 review: routes imported before thumbnails existed get one at launch, not only once
    /// the rider opens the Routes tab — S05.2's picker shows them and never renders.
    @Test("task renders the thumbnail of every route missing one, and tells the Routes tab")
    func taskBackfillsRouteThumbnails() async {
        let routeId = UUID()
        var summary = RouteSummary.empty
        summary.id = routeId
        let saved = LockIsolated<[UUID]>([])
        let store = TestStore(initialState: AppFeature.State()) {
            AppFeature()
        } withDependencies: {
            $0.continuousClock = TestClock()
            $0.date = .constant(Date(timeIntervalSince1970: 1_000_000))
            $0.calendar = Calendar(identifier: .gregorian)
            $0.uuid = .incrementing
            $0.bleCSCClient = .testValue
            $0.variaRadarClient = .testValue
            $0.bleHRClient = .testValue
            $0.screenClient = .testValue
            $0.hapticsClient = .testValue
            $0.locationClient = .testValue
            $0.persistenceClient = .mock(
                routeDetails: [routeId: RouteDetail(
                    summary: summary,
                    coordinates: [RouteCoordinate(latitude: 43.070, longitude: -89.400),
                                  RouteCoordinate(latitude: 43.071, longitude: -89.401)],
                    cuePoints: []
                )],
                routeIdsMissingMapThumbnail: [routeId],
                onSaveRouteMapThumbnail: { id, _, _ in saved.withValue { $0.append(id) } }
            )
            $0.mapSnapshotClient = MapSnapshotClient { _, _, _, _ in Data([1]) }
        }
        store.exhaustivity = .off

        await store.send(.task)
        await store.receive(\.routes.mapThumbnailsCaptured)
        await store.finish(timeout: effectDrainTimeout)
        #expect(saved.value == [routeId])
    }

    /// #346: launch clears an export no ride references, and keeps the one a ride-end marker
    /// holds for a finalize that hasn't landed yet (#188).
    @Test("task sweeps orphaned exports, keeping referenced ones and the pending ride end's")
    func taskSweepsOrphanedExports() async throws {
        let documents = FileManager.default.temporaryDirectory
            .appending(component: "AppFeatureTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        let rides = documents.appending(component: "Rides", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: rides, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: documents) }
        let referenced = rides.appending(component: "AcmeRide_2026-09-19_11-48.gpx")
        let pending = rides.appending(component: "AcmeRide_2026-09-20_07-05.gpx")
        let orphan = rides.appending(component: "AcmeRide_2026-09-18_17-30.gpx")
        for url in [referenced, pending, orphan] { try Data().write(to: url) }

        let store = TestStore(initialState: AppFeature.State()) {
            AppFeature()
        } withDependencies: {
            $0.continuousClock = TestClock()
            $0.bleCSCClient = .testValue
            $0.variaRadarClient = .testValue
            $0.bleHRClient = .testValue
            $0.gpxDocumentsDirectory = documents
            $0.rideEndIntentClient = .inMemory(initial: PendingRideEnd(
                rideId: UUID(), endedAt: Date(timeIntervalSince1970: 1_000_000), gpxFileURL: pending
            ))
            var client = PersistenceClient.mock()
            client.fetchRideGPXFileNames = { [referenced.lastPathComponent] }
            $0.persistenceClient = client
        }
        store.exhaustivity = .off

        await store.send(.task)
        await store.finish(timeout: effectDrainTimeout)

        #expect(FileManager.default.fileExists(atPath: referenced.path))
        #expect(FileManager.default.fileExists(atPath: pending.path))
        #expect(FileManager.default.fileExists(atPath: orphan.path) == false)
    }

    /// #346 review: a failed resumable fetch can't rule out a ride mid-close-out, whose export
    /// no row names yet, so launch skips the sweep rather than risk deleting it.
    @Test("task skips the export sweep when the resumable-ride fetch fails")
    func taskSkipsSweepWhenResumableFetchFails() async throws {
        let documents = FileManager.default.temporaryDirectory
            .appending(component: "AppFeatureTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        let rides = documents.appending(component: "Rides", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: rides, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: documents) }
        let unreferenced = rides.appending(component: "AcmeRide_2026-09-20_07-05.gpx")
        try Data().write(to: unreferenced)

        let store = TestStore(initialState: AppFeature.State()) {
            AppFeature()
        } withDependencies: {
            $0.continuousClock = TestClock()
            $0.bleCSCClient = .testValue
            $0.variaRadarClient = .testValue
            $0.bleHRClient = .testValue
            $0.gpxDocumentsDirectory = documents
            var client = PersistenceClient.mock()
            client.fetchResumableRide = { throw PersistenceError.rideNotFound }
            $0.persistenceClient = client
        }
        store.exhaustivity = .off

        await store.send(.task)
        await store.finish(timeout: effectDrainTimeout)

        #expect(FileManager.default.fileExists(atPath: unreferenced.path))
    }

    /// #175 review: `.task`'s BLE-pairing push and resumable-ride fetch race —
    /// the rider can start a brand-new ride through the normal start-sheet flow
    /// before the async fetch resolves. The already-started ride must not be
    /// clobbered, and the orphaned resumed ride must still get closed out
    /// rather than staying a phantom non-`.ended` row forever.
    @Test("resumableRideFetched finalizes an orphaned ride instead of clobbering one already started")
    func resumableRideFetchedDoesNotClobberANewlyStartedRide() async {
        let orphanedRideId = UUID()
        let newRideId = UUID()
        let orphanedSummary = RideSummaryUpdate(
            rideId: orphanedRideId, recordingState: .active,
            durationSeconds: 300, distanceMeters: 2_000, averageSpeedMPS: 5, maxSpeedMPS: 9
        )
        let finalized = LockIsolated<(UUID, Date, RideSummaryUpdate)?>(nil)
        let fixedDate = Date(timeIntervalSince1970: 2_000_000)
        let store = TestStore(
            initialState: AppFeature.State(
                activeRide: ActiveRideFeature.State(rideId: newRideId, recordingState: .active),
                isDashboardPresented: true
            )
        ) {
            AppFeature()
        } withDependencies: {
            $0.date = .constant(fixedDate)
            $0.calendar = Calendar(identifier: .gregorian)
            // No marker, so closed out with no export and no workout owed (#606).
            $0.persistenceClient = .mock(onFinalizeRideWithoutWorkout: { finalized.setValue(($0, $1, $2)) })
        }
        store.exhaustivity = .off

        await store.send(.resumableRideFetched(orphanedSummary))

        // The new ride is left untouched — not overwritten by the stale resumed one.
        #expect(store.state.activeRide?.rideId == newRideId)
        #expect(store.state.isDashboardPresented == true)

        // Sent after the close-out's write, so it has run by now.
        await store.receive(\.rides.reloadRides)
        #expect(finalized.value?.0 == orphanedRideId)
        #expect(finalized.value?.1 == fixedDate)
        #expect(finalized.value?.2 == orphanedSummary)
    }

    /// #344: the fetch can read the row S05.1 just wrote and land after that start has, with the
    /// sheet gone and the ride under way. It found the ride being recorded, not an orphan, so the
    /// ride is neither resumed over itself nor closed out.
    @Test("A resumable ride fetched after its own start landed leaves that ride alone")
    func resumableRideFetchedAfterItsOwnStartLanded() async {
        let newRideId = UUID()
        let finalized = LockIsolated<[UUID]>([])
        let store = TestStore(
            initialState: AppFeature.State(
                activeRide: ActiveRideFeature.State(rideId: newRideId, recordingState: .active),
                isDashboardPresented: true
            )
        ) {
            AppFeature()
        } withDependencies: {
            $0.date = .constant(Date(timeIntervalSince1970: 2_000_000))
            $0.calendar = Calendar(identifier: .gregorian)
            $0.persistenceClient = .mock(
                onFinalizeRide: { id, _, _, _, _ in finalized.withValue { $0.append(id) } },
                onFinalizeRideWithoutWorkout: { id, _, _ in finalized.withValue { $0.append(id) } }
            )
        }
        store.exhaustivity = .off

        await store.send(.resumableRideFetched(RideSummaryUpdate(
            rideId: newRideId, recordingState: .active,
            durationSeconds: 0, distanceMeters: 0, averageSpeedMPS: 0, maxSpeedMPS: 0
        )))
        await store.finish(timeout: effectDrainTimeout)

        #expect(store.state.activeRide?.rideId == newRideId)
        #expect(store.state.isDashboardPresented == true)
        #expect(finalized.value.isEmpty)
    }

    /// A launch whose fetch lands while a new ride is under way: started (`midWrite == false`), or
    /// its row still being written by S05.1 (`midWrite == true`, #344). Either sends the leftover
    /// ride down the close-out branch instead of resuming it.
    private static func stateWithStartInFlight(midWrite: Bool) -> AppFeature.State {
        guard midWrite else {
            return AppFeature.State(
                activeRide: ActiveRideFeature.State(rideId: UUID(), recordingState: .active),
                isDashboardPresented: true
            )
        }
        var sheet = StartSheetFeature.State()
        sheet.pendingRideId = UUID()
        var state = AppFeature.State()
        state.startSheet = sheet
        return state
    }

    private static let leftoverRide = RideSummaryUpdate(
        rideId: UUID(), recordingState: .active,
        durationSeconds: 300, distanceMeters: 2_000, averageSpeedMPS: 5, maxSpeedMPS: 9
    )

    /// #357: the leftover ride was one the rider had ended, and only its finalize failed — after the
    /// export was written (#188). Its close-out keeps the marker's end and export rather than the
    /// relaunch's time and nil, which left the export for #346's sweep, and discharges the marker.
    /// #584: with its real end, it is owed its Apple Health workout like any finished ride, and the
    /// backfill writes it ending at the marker's time. #607: with the totals the marker carries from
    /// the Finish, which the row's last checkpoint trails. A marker written before #607 has none,
    /// and the close-out keeps the checkpoint's.
    @Test("A close-out racing a start keeps a ride-end marker's end, export and totals, clears it, and writes its workout", arguments: [false, true], [false, true])
    func resumableRideFetchedDuringAStartUsesTheRideEndMarker(midWrite: Bool, markerHasSummary: Bool) async {
        var finish = Self.leftoverRide
        finish.recordingState = .ended
        finish.durationSeconds = 320
        finish.distanceMeters = 2_150
        let marker = PendingRideEnd(
            rideId: Self.leftoverRide.rideId,
            endedAt: Date(timeIntervalSince1970: 1_500_000),
            gpxFileURL: URL(filePath: "/Documents/Rides/leftover.gpx"),
            summary: markerHasSummary ? finish : nil
        )
        let expectedSummary = markerHasSummary ? finish : Self.leftoverRide
        let rideEndIntent = RideEndIntentClient.inMemory(initial: marker)
        let finalized = LockIsolated<[(UUID, Date, URL?)]>([])
        let finalizedSummaries = LockIsolated<[RideSummaryUpdate]>([])
        let workouts = LockIsolated<[RideWorkout]>([])
        // What the live actor does: finalize makes the ride owed, and settling removes it.
        let owed = LockIsolated<[OwedHealthWorkout]>([])
        let store = TestStore(initialState: Self.stateWithStartInFlight(midWrite: midWrite)) {
            AppFeature()
        } withDependencies: {
            $0.date = .constant(Date(timeIntervalSince1970: 2_000_000))
            $0.calendar = Calendar(identifier: .gregorian)
            $0.rideEndIntentClient = rideEndIntent
            var client = PersistenceClient.mock(
                onFinalizeRide: { id, endedAt, summary, url, healthWorkout in
                    finalized.withValue { $0.append((id, endedAt, url)) }
                    finalizedSummaries.withValue { $0.append(summary) }
                    // Owed only as the remembered Apple Health choice says (#631).
                    guard healthWorkout == .owed else { return }
                    owed.withValue {
                        $0.append(OwedHealthWorkout(
                            rideId: id,
                            startedAt: Date(timeIntervalSince1970: 1_496_400),
                            endedAt: endedAt,
                            distanceMeters: summary.distanceMeters,
                            movingSeconds: summary.durationSeconds
                        ))
                    }
                }
            )
            client.fetchRidesOwedHealthWorkout = { owed.value }
            client.settleRideHealthWorkout = { id in owed.withValue { $0.removeAll { $0.rideId == id } } }
            $0.persistenceClient = client
            $0.healthKitClient = .mock(onSaveWorkout: { workout in workouts.withValue { $0.append(workout) } })
        }
        store.exhaustivity = .off

        await store.send(.resumableRideFetched(Self.leftoverRide))
        #expect(store.state.activeRide?.rideId != Self.leftoverRide.rideId, "the leftover ride was resumed")
        // Sent after the finalize and the clear, so both have run by now.
        await store.receive(\.rides.reloadRides)
        await store.finish(timeout: effectDrainTimeout)

        #expect(finalized.value.count == 1)
        #expect(finalized.value.first?.0 == marker.rideId)
        #expect(finalized.value.first?.1 == marker.endedAt)
        #expect(finalized.value.first?.2 == marker.gpxFileURL)
        #expect(finalizedSummaries.value == [expectedSummary])
        #expect(rideEndIntent.loadAll().isEmpty)
        #expect(workouts.value.map(\.rideId) == [marker.rideId])
        #expect(workouts.value.first?.endedAt == marker.endedAt)
        #expect(workouts.value.first?.distanceMeters == expectedSummary.distanceMeters)
        #expect(owed.value.isEmpty)
    }

    /// #607 review: the dashboard counts a pass only once its write returns, so Finish's count can
    /// trail the passes the ride saved. The checkpoint's has them counted in (#298), and the
    /// close-out keeps whichever is higher.
    @Test("A close-out from a ride-end marker keeps the higher of Finish's and the saved pass count", arguments: zip([nil, 3, 5] as [Int?], [4, 4, 5]))
    func closeOutKeepsTheHigherPassCount(finishPasses: Int?, expected: Int) async {
        var checkpoint = Self.leftoverRide
        checkpoint.vehiclePassCount = 4
        var finish = Self.leftoverRide
        finish.recordingState = .ended
        finish.vehiclePassCount = finishPasses
        let marker = PendingRideEnd(
            rideId: checkpoint.rideId, endedAt: Date(timeIntervalSince1970: 1_500_000), gpxFileURL: nil,
            summary: finish
        )
        let finalizedSummaries = LockIsolated<[RideSummaryUpdate]>([])
        let store = TestStore(initialState: Self.stateWithStartInFlight(midWrite: false)) {
            AppFeature()
        } withDependencies: {
            $0.date = .constant(Date(timeIntervalSince1970: 2_000_000))
            $0.calendar = Calendar(identifier: .gregorian)
            $0.rideEndIntentClient = .inMemory(initial: marker)
            $0.persistenceClient = .mock(onFinalizeRide: { _, _, summary, _, _ in
                finalizedSummaries.withValue { $0.append(summary) }
            })
        }
        store.exhaustivity = .off

        await store.send(.resumableRideFetched(checkpoint))
        await store.receive(\.rides.reloadRides)
        await store.finish(timeout: effectDrainTimeout)

        #expect(finalizedSummaries.value.map(\.vehiclePassCount) == [expected])
        #expect(finalizedSummaries.value.map(\.distanceMeters) == [finish.distanceMeters])
    }

    /// #357: with no marker, or one some other ride left, the close-out is what it always was —
    /// closed at the relaunch with no export and no Apple Health workout (#277) — and the marker is
    /// left alone. #606: never owed one, even for a moment. A Finish backfill lands right after the
    /// write here, before anything else can run: a finalize then a settle left the ride owed in
    /// between, and that backfill wrote a workout spanning the orphan's start to the relaunch.
    @Test("A close-out racing a start without this ride's marker closes it with nil, never owed a workout, and leaves the marker", arguments: [false, true])
    func resumableRideFetchedDuringAStartWithoutItsMarker(otherRideMarker: Bool) async {
        let marker = otherRideMarker
            ? PendingRideEnd(rideId: UUID(), endedAt: Date(timeIntervalSince1970: 1_500_000),
                             gpxFileURL: URL(filePath: "/Documents/Rides/other.gpx"))
            : nil
        let rideEndIntent = RideEndIntentClient.inMemory(initial: marker)
        let finalized = LockIsolated<[(UUID, Date, URL?)]>([])
        let workouts = LockIsolated<[UUID]>([])
        let relaunch = Date(timeIntervalSince1970: 2_000_000)
        // What the live actor does: `finalizeRide` makes the ride owed, settling removes it, and
        // `finalizeRideWithoutWorkout` never makes it owed.
        let owed = LockIsolated<[OwedHealthWorkout]>([])
        let store = TestStore(initialState: Self.stateWithStartInFlight(midWrite: false)) {
            AppFeature()
        } withDependencies: {
            $0.date = .constant(relaunch)
            $0.calendar = Calendar(identifier: .gregorian)
            $0.rideEndIntentClient = rideEndIntent
            var client = PersistenceClient.mock()
            client.finalizeRide = { id, endedAt, summary, url, _ in
                finalized.withValue { $0.append((id, endedAt, url)) }
                owed.withValue {
                    $0.append(OwedHealthWorkout(
                        rideId: id, startedAt: Date(timeIntervalSince1970: 1_496_400), endedAt: endedAt,
                        distanceMeters: summary.distanceMeters, movingSeconds: summary.durationSeconds
                    ))
                }
                await RideHealthWorkout.backfill()
            }
            client.finalizeRideWithoutWorkout = { id, endedAt, _ in
                finalized.withValue { $0.append((id, endedAt, nil)) }
                await RideHealthWorkout.backfill()
            }
            client.fetchRidesOwedHealthWorkout = { owed.value }
            client.settleRideHealthWorkout = { id in owed.withValue { $0.removeAll { $0.rideId == id } } }
            $0.persistenceClient = client
            $0.healthKitClient = .mock(onSaveWorkout: { workout in workouts.withValue { $0.append(workout.rideId) } })
        }
        store.exhaustivity = .off

        await store.send(.resumableRideFetched(Self.leftoverRide))
        await store.receive(\.rides.reloadRides)
        await store.finish(timeout: effectDrainTimeout)

        #expect(finalized.value.count == 1)
        #expect(finalized.value.first?.0 == Self.leftoverRide.rideId)
        #expect(finalized.value.first?.1 == relaunch)
        #expect(finalized.value.first?.2 == nil)
        #expect(workouts.value.isEmpty, "a workout was written for the orphan")
        #expect(owed.value.isEmpty)
        #expect(rideEndIntent.loadAll() == [marker].compactMap { $0 })
    }

    /// #357: the marker exists to survive a failed finalize (#188), so a close-out whose write fails
    /// keeps it for the next launch. The rest of the branch still runs, as it did before.
    @Test("A close-out racing a start whose finalize fails keeps the ride-end marker")
    func resumableRideFetchedDuringAStartKeepsTheMarkerWhenFinalizeFails() async {
        let marker = PendingRideEnd(
            rideId: Self.leftoverRide.rideId,
            endedAt: Date(timeIntervalSince1970: 1_500_000),
            gpxFileURL: URL(filePath: "/Documents/Rides/leftover.gpx")
        )
        let rideEndIntent = RideEndIntentClient.inMemory(initial: marker)
        let attempts = LockIsolated(0)
        let store = TestStore(initialState: Self.stateWithStartInFlight(midWrite: false)) {
            AppFeature()
        } withDependencies: {
            $0.date = .constant(Date(timeIntervalSince1970: 2_000_000))
            $0.calendar = Calendar(identifier: .gregorian)
            $0.rideEndIntentClient = rideEndIntent
            var client = PersistenceClient.mock()
            client.finalizeRide = { _, _, _, _, _ in
                attempts.withValue { $0 += 1 }
                throw PersistenceError.rideNotFound
            }
            $0.persistenceClient = client
        }
        store.exhaustivity = .off

        await store.send(.resumableRideFetched(Self.leftoverRide))
        await store.receive(\.rides.reloadRides)
        await store.finish(timeout: effectDrainTimeout)

        #expect(attempts.value == 1)
        #expect(rideEndIntent.loadAll() == [marker])
    }

    /// #357, #583: the close-out clears only the leftover ride's marker. The ride just started
    /// can have ended — its Finish writes its own marker first — while this finalize was in flight,
    /// and that marker is the only record of its end if its own finalize fails.
    @Test("A close-out racing a start leaves a marker the new ride wrote while it was finalizing")
    func resumableRideFetchedDuringAStartLeavesTheNewRidesMarker() async {
        let marker = PendingRideEnd(
            rideId: Self.leftoverRide.rideId,
            endedAt: Date(timeIntervalSince1970: 1_500_000),
            gpxFileURL: URL(filePath: "/Documents/Rides/leftover.gpx")
        )
        let newRidesMarker = PendingRideEnd(
            rideId: UUID(), endedAt: Date(timeIntervalSince1970: 2_000_100), gpxFileURL: nil
        )
        let rideEndIntent = RideEndIntentClient.inMemory(initial: marker)
        let store = TestStore(initialState: Self.stateWithStartInFlight(midWrite: false)) {
            AppFeature()
        } withDependencies: {
            $0.date = .constant(Date(timeIntervalSince1970: 2_000_000))
            $0.calendar = Calendar(identifier: .gregorian)
            $0.rideEndIntentClient = rideEndIntent
            $0.persistenceClient = .mock(onFinalizeRide: { _, _, _, _, _ in rideEndIntent.save(newRidesMarker) })
        }
        store.exhaustivity = .off

        await store.send(.resumableRideFetched(Self.leftoverRide))
        await store.receive(\.rides.reloadRides)
        await store.finish(timeout: effectDrainTimeout)

        #expect(rideEndIntent.loadAll() == [newRidesMarker])
    }

    /// #344: S05.1 writes a new ride's row before `activeRide` exists, so the launch-time fetch can
    /// land mid-write. Found a row a kill left behind, it closes that one out and leaves the start
    /// alone. Found the row being written, it does nothing: that is the new ride, not an orphan.
    /// Either way the ride that starts records under the id the sheet wrote.
    @Test("A resumable ride fetched while S05.1 is writing a new ride's row", arguments: [false, true])
    func resumableRideFetchedMidStart(fetchedTheNewRow: Bool) async throws {
        let gate = AsyncStream.makeStream(of: Void.self)
        let created = LockIsolated<[UUID]>([])
        let finalized = LockIsolated<[UUID]>([])
        let store = TestStore(initialState: AppFeature.State()) {
            AppFeature()
        } withDependencies: {
            $0.continuousClock = TestClock()
            $0.date = .constant(Date(timeIntervalSince1970: 1_000_000))
            $0.calendar = Calendar(identifier: .gregorian)
            $0.uuid = .incrementing
            $0.bleCSCClient = .testValue
            $0.bleHRClient = .testValue
            $0.variaRadarClient = .testValue
            $0.locationClient = .testValue
            $0.hapticsClient = .testValue
            $0.permissionsClient = .testValue
            var client = PersistenceClient.mock(onFinalizeRideWithoutWorkout: { id, _, _ in
                finalized.withValue { $0.append(id) }
            })
            client.createRide = { id, _, _ in
                created.withValue { $0.append(id) }
                for await _ in gate.stream { break }
            }
            $0.persistenceClient = client
        }
        store.exhaustivity = .off

        await store.send(.startRideButtonTapped)
        await store.send(.startSheet(.presented(.startRideButtonTapped)))
        let newRideId = try #require(store.state.startSheet?.pendingRideId)
        let orphanedRideId = UUID()
        let summary = RideSummaryUpdate(
            rideId: fetchedTheNewRow ? newRideId : orphanedRideId, recordingState: .active,
            durationSeconds: 300, distanceMeters: 2_000, averageSpeedMPS: 5, maxSpeedMPS: 9
        )

        await store.send(.resumableRideFetched(summary))
        #expect(store.state.activeRide == nil)
        #expect(store.state.startSheet != nil, "the resume closed the sheet mid-start")

        gate.continuation.yield()
        await store.receive(\.startSheet.presented.delegate.startRide)

        #expect(created.value == [newRideId])
        #expect(store.state.activeRide?.rideId == newRideId)
        if fetchedTheNewRow {
            #expect(finalized.value.isEmpty)
        } else {
            await expectEventually { finalized.value == [orphanedRideId] }
        }
        await store.skipInFlightEffects(strict: false)
    }

    /// #725: the ride-end save used to be an effect of the ride itself, started on the action
    /// that tears the ride down, and lived only on the order in which `ifLet`'s cancel and its
    /// start happened. It is `AppFeature`'s now: the ride is gone before the save writes, and the
    /// save still finalizes, uncancelled, and announces it. The Rides tab then lists the ride
    /// with one read: the tab only loads on its own `.task`, which fires once when it first
    /// mounts, not when a ride finishes underneath it.
    @Test("the ride-end save outlives the ride's teardown and announces the finalize")
    func rideEndSaveOutlivesTeardown() async throws {
        let finalizedIds = LockIsolated<[UUID]>([])
        let cancelledAtFinalize = LockIsolated<[Bool]>([])
        let (gate, release) = AsyncStream<Void>.makeStream()
        let store = TestStore(initialState: AppFeature.State()) {
            AppFeature()
        } withDependencies: {
            $0.continuousClock = TestClock()
            $0.date = .constant(Date(timeIntervalSince1970: 1_000_000))
            $0.calendar = Calendar(identifier: .gregorian)
            $0.uuid = .incrementing
            $0.bleHRClient = .testValue
            $0.variaRadarClient = .testValue
            $0.locationClient = .testValue
            $0.hapticsClient = .testValue
            var client = PersistenceClient.mock()
            // Held until the test has seen the ride torn down, so the write lands after it.
            client.finalizeRide = { id, _, _, _, _ in
                for await _ in gate { break }
                cancelledAtFinalize.withValue { $0.append(Task.isCancelled) }
                finalizedIds.withValue { $0.append(id) }
            }
            client.fetchRides = {
                finalizedIds.value.map {
                    RideListSummary(id: $0, title: "", startedAt: .distantPast, distanceMeters: 0, durationSeconds: 0)
                }
            }
            $0.persistenceClient = client
        }
        store.exhaustivity = .off

        // Real ride-start/finish flow: a directly-seeded `activeRide` skips `.task`.
        await store.send(.startRideButtonTapped)
        await store.send(.startSheet(.presented(.delegate(.startRide(rideId: UUID(0), route: nil)))))
        await store.receive(\.activeRide.task)
        let rideId = try #require(store.state.activeRide?.rideId)

        await store.send(.activeRide(.pauseTapped))
        await store.send(.activeRide(.finishTapped))
        await store.send(.activeRide(.finishAlert(.presented(.confirmFinish))))
        await store.receive(\.activeRide.delegate.finished)
        #expect(store.state.activeRide == nil)
        await Task.megaYield()
        #expect(finalizedIds.value.isEmpty)

        release.yield()
        await store.receive(\.rideFinalized)
        #expect(finalizedIds.value == [rideId])
        #expect(cancelledAtFinalize.value == [false])
        await store.receive(\.rides.rideFinalized)
        await store.receive(\.rides.ridesResponse)
        #expect(store.state.rides.rides.map(\.id) == [rideId])
        #expect(store.state.pendingRideSummary?.finalized == true)
        await store.skipInFlightEffects(strict: false)
    }

    @Test("a failed finalize is announced too: S10 hears it, and the Rides tab isn't reloaded")
    func failedFinalizeIsAnnounced() async throws {
        let listReads = LockIsolated(0)
        let store = TestStore(initialState: AppFeature.State()) {
            AppFeature()
        } withDependencies: {
            $0.continuousClock = TestClock()
            $0.date = .constant(Date(timeIntervalSince1970: 1_000_000))
            $0.calendar = Calendar(identifier: .gregorian)
            $0.uuid = .incrementing
            $0.bleHRClient = .testValue
            $0.variaRadarClient = .testValue
            $0.locationClient = .testValue
            $0.hapticsClient = .testValue
            var client = PersistenceClient.mock()
            client.finalizeRide = { _, _, _, _, _ in throw PersistenceError.rideNotFound }
            client.fetchRides = {
                listReads.withValue { $0 += 1 }
                return []
            }
            $0.persistenceClient = client
        }
        store.exhaustivity = .off

        await store.send(.startRideButtonTapped)
        await store.send(.startSheet(.presented(.delegate(.startRide(rideId: UUID(0), route: nil)))))
        await store.receive(\.activeRide.task)
        await store.send(.activeRide(.pauseTapped))
        await store.send(.activeRide(.finishTapped))
        await store.send(.activeRide(.finishAlert(.presented(.confirmFinish))))
        await store.receive(\.activeRide.delegate.finished)
        await store.receive(\.rideFinalized)
        #expect(store.state.pendingRideSummary?.finalized == false)

        // Presented now, S10 reads the answer it was given and shows the ride unavailable.
        await store.send(.dashboardDismissalCompleted)
        await store.send(.rideSummary(.presented(.task)))
        await store.receive(\.rideSummary.rideUnavailable)
        #expect(store.state.rideSummary?.load == .unavailable)
        await store.skipInFlightEffects(strict: false)
        // The ride isn't ended, so it isn't listed: nothing reloads the Rides tab for it.
        #expect(listReads.value == 0)
    }

    // MARK: - Map thumbnail (#177)

    /// AppFeature tears the ride down on the delegate that starts the ride-end save, and hands the
    /// capture to the Rides tab once the save announces the finalize (#248, #725). The whole
    /// Finish → finalize → capture chain crosses two features, so only the composed reducer can
    /// see it end to end. The render
    /// checks for cancellation the way a real snapshotter may, so this fails if the ride's
    /// teardown ever reaches it.
    @Test("the map thumbnail is still captured although AppFeature tears the ride down on the same action")
    func thumbnailSurvivesRideTeardown() async throws {
        let finalized = LockIsolated<[UUID]>([])
        let saved = LockIsolated<[UUID]>([])
        let testClock = TestClock()
        let store = TestStore(initialState: AppFeature.State()) {
            AppFeature()
        } withDependencies: {
            $0.continuousClock = testClock
            $0.date = .constant(Date(timeIntervalSince1970: 1_000_000))
            $0.calendar = Calendar(identifier: .gregorian)
            $0.uuid = .incrementing
            $0.bleHRClient = .testValue
            $0.variaRadarClient = .testValue
            $0.locationClient = .testValue
            $0.hapticsClient = .testValue
            var client = PersistenceClient.mock(
                onFinalizeRide: { id, _, _, _, _ in finalized.withValue { $0.append(id) } },
                onSaveRideMapThumbnail: { id, _, _ in saved.withValue { $0.append(id) } }
            )
            // A finalized ride is the one that is missing its thumbnail.
            client.fetchRideIdsMissingMapThumbnail = { finalized.value }
            client.fetchRides = {
                finalized.value.map {
                    RideListSummary(id: $0, title: "", startedAt: .distantPast,
                                    distanceMeters: 0, durationSeconds: 0)
                }
            }
            // Whatever id `.task` gave the ride, it has a track.
            client.fetchTrackPoints = { rideId in
                [(43.070, -89.400), (43.071, -89.401)].map { latitude, longitude in
                    TrackPointDTO(
                        rideId: rideId, timestamp: Date(timeIntervalSince1970: 1_000_000),
                        latitude: latitude, longitude: longitude,
                        altitudeMeters: 0, horizontalAccuracyMeters: 5,
                        speedSource: .gps, heartRateSource: .none
                    )
                }
            }
            $0.persistenceClient = client
            $0.mapSnapshotClient = MapSnapshotClient { _, _, _, _ in
                try Task.checkCancellation()
                return Data([1])
            }
        }
        store.exhaustivity = .off

        await store.send(.startRideButtonTapped)
        await store.send(.startSheet(.presented(.delegate(.startRide(rideId: UUID(0), route: nil)))))
        await store.receive(\.activeRide.task)
        let rideId = try #require(store.state.activeRide?.rideId)

        await store.send(.activeRide(.pauseTapped))
        await store.send(.activeRide(.finishTapped))
        await store.send(.activeRide(.finishAlert(.presented(.confirmFinish))))
        await store.receive(\.activeRide.delegate.finished)
        await store.receive(\.rideFinalized)
        await store.receive(\.rides.captureMapThumbnails)
        await expectEventually { !saved.value.isEmpty }
        await store.skipInFlightEffects(strict: false)

        #expect(store.state.activeRide == nil)
        #expect(saved.value == [rideId])
    }

    /// #175 review's orphan: a resumable ride found after the rider already started a new
    /// one is closed out rather than resumed. It never reached a Finish, so it gets its
    /// thumbnail here. Not an Apple Health workout (#277): with no ride-end marker it ends at the
    /// relaunch, so one would span every hour since the kill (one with a marker gets its workout,
    /// #584), and it is never owed one (#606). Other rides still owed one are written.
    @Test("an orphaned ride closed out at launch gets its map thumbnail, and with no marker no workout")
    func orphanedRideCloseOutCapturesThumbnail() async {
        let orphan = RideSummaryUpdate(
            rideId: UUID(), recordingState: .active,
            durationSeconds: 120, distanceMeters: 800, averageSpeedMPS: 5, maxSpeedMPS: 9
        )
        let track = [(43.070, -89.400), (43.071, -89.401)].map { latitude, longitude in
            TrackPointDTO(
                rideId: orphan.rideId, timestamp: Date(timeIntervalSince1970: 1_000_000),
                latitude: latitude, longitude: longitude,
                altitudeMeters: 0, horizontalAccuracyMeters: 5,
                speedSource: .gps, heartRateSource: .none
            )
        }
        let finalized = LockIsolated<[UUID]>([])
        let saved = LockIsolated<[UUID]>([])
        let trainer = UUID()
        let indoor = LockIsolated<[UUID: Bool]>([:])
        let workouts = LockIsolated<[UUID]>([])
        let earlier = OwedHealthWorkout(
            rideId: UUID(),
            startedAt: Date(timeIntervalSince1970: 900_000),
            endedAt: Date(timeIntervalSince1970: 903_600),
            distanceMeters: 20_000,
            movingSeconds: 3_400
        )
        // What the live actor does: the orphan's finalize never makes it owed, and settling
        // removes the earlier ride.
        let owed = LockIsolated([earlier])
        let store = TestStore(
            initialState: AppFeature.State(activeRide: ActiveRideFeature.State(recordingState: .active))
        ) {
            AppFeature()
        } withDependencies: {
            $0.date = .constant(Date(timeIntervalSince1970: 1_000_000))
            $0.calendar = Calendar(identifier: .gregorian)
            var client = PersistenceClient.mock(
                trackPoints: [orphan.rideId: track, trainer: IndoorRideTests.trainerTrack],
                rideIdsMissingMapThumbnail: [orphan.rideId],
                rideIdsMissingIndoorCheck: [orphan.rideId, trainer],
                onFinalizeRideWithoutWorkout: { id, _, _ in finalized.withValue { $0.append(id) } },
                onSaveRideMapThumbnail: { id, _, _ in saved.withValue { $0.append(id) } },
                onSaveRideIsIndoor: { id, isIndoor in indoor.withValue { $0[id] = isIndoor } }
            )
            client.fetchRidesOwedHealthWorkout = { owed.value }
            client.settleRideHealthWorkout = { id in owed.withValue { $0.removeAll { $0.rideId == id } } }
            $0.persistenceClient = client
            $0.healthKitClient = .mock(onSaveWorkout: { workout in workouts.withValue { $0.append(workout.rideId) } })
            $0.mapSnapshotClient = MapSnapshotClient { _, _, _, _ in Data([1]) }
        }
        store.exhaustivity = .off

        await store.send(.resumableRideFetched(orphan))
        // The list reloads for the closed-out ride, and again for the one found to be indoor
        // (#831), then the capture tells the Rides tab its image landed.
        await store.receive(\.rides.reloadRides)
        await store.receive(\.rides.reloadRides)
        await store.receive(\.rides.mapThumbnailsCaptured)
        await store.finish(timeout: effectDrainTimeout)

        #expect(finalized.value == [orphan.rideId])
        #expect(indoor.value == [orphan.rideId: false, trainer: true])
        #expect(saved.value == [orphan.rideId])
        #expect(workouts.value == [earlier.rideId])
        #expect(owed.value.isEmpty)
    }
}
