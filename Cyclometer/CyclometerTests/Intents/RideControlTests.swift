import ComposableArchitecture
import Foundation
import Testing
@testable import Cyclometer

/// A command center that records what it was sent, for the intents' decisions (#524).
@MainActor
final class RecordingCommandCenter: IntentCommandCenterProtocol {
    var ride: IntentRideSnapshot?
    private(set) var sent: [IntentCommand] = []

    init(_ status: IntentRideSnapshot.Status?) {
        ride = status.map {
            IntentRideSnapshot(
                status: $0,
                distance: Measurement(value: 0, unit: .meters),
                elapsed: .zero,
                averageSpeed: Measurement(value: 0, unit: .metersPerSecond)
            )
        }
    }

    func send(_ command: IntentCommand) {
        sent.append(command)
    }
}

/// What each ride control answers, and what it sends (#524). The store's side is
/// `RideControlCommandTests`.
@MainActor
@Suite("Ride control intents")
struct RideControlTests {

    @Test("Pause: pauses a recording ride; with no ride, or one already paused, says so and sends nothing")
    func pause() throws {
        let recording = RecordingCommandCenter(.recording)
        #expect(try RideControl.pause(recording) == .paused)
        #expect(recording.sent == [.pauseRide])

        let none = RecordingCommandCenter(nil)
        #expect(throws: RideControlError.noRide) { try RideControl.pause(none) }
        let paused = RecordingCommandCenter(.paused)
        #expect(throws: RideControlError.alreadyPaused) { try RideControl.pause(paused) }
        #expect(none.sent.isEmpty && paused.sent.isEmpty)
    }

    @Test("Resume: resumes a paused ride; with no ride, or one recording, says so and sends nothing")
    func resume() throws {
        let paused = RecordingCommandCenter(.paused)
        #expect(try RideControl.resume(paused) == .resumed)
        #expect(paused.sent == [.resumeRide])

        let none = RecordingCommandCenter(nil)
        #expect(throws: RideControlError.noRide) { try RideControl.resume(none) }
        let recording = RecordingCommandCenter(.recording)
        #expect(throws: RideControlError.notPaused) { try RideControl.resume(recording) }
        #expect(none.sent.isEmpty && recording.sent.isEmpty)
    }

    @Test("Toggle: names the state it leaves the ride in; with no ride, says so and sends nothing")
    func toggle() throws {
        let recording = RecordingCommandCenter(.recording)
        #expect(try RideControl.toggle(recording) == .paused)
        let paused = RecordingCommandCenter(.paused)
        #expect(try RideControl.toggle(paused) == .resumed)
        #expect(recording.sent == [.toggleRidePause] && paused.sent == [.toggleRidePause])

        let none = RecordingCommandCenter(nil)
        #expect(throws: RideControlError.noRide) { try RideControl.toggle(none) }
        #expect(none.sent.isEmpty)
    }

    @Test("End: sends End for a recording or paused ride; with no ride, says so and sends nothing")
    func end() throws {
        for status in [IntentRideSnapshot.Status.recording, .paused] {
            let center = RecordingCommandCenter(status)
            try RideControl.requireRide(center)
            try RideControl.end(center)
            #expect(center.sent == [.endRide])
        }
        let none = RecordingCommandCenter(nil)
        #expect(throws: RideControlError.noRide) { try RideControl.requireRide(none) }
        #expect(throws: RideControlError.noRide) { try RideControl.end(none) }
        #expect(none.sent.isEmpty)
    }

    @Test("The dialogs read as PRD §8.11 words them")
    func dialogs() {
        #expect(String(localized: RideControlError.noRide.localizedStringResource) == "No ride in progress.")
        #expect(String(localized: RideControlError.alreadyPaused.localizedStringResource) == "Your ride is already paused.")
        #expect(String(localized: RideControlError.notPaused.localizedStringResource) == "Your ride isn't paused.")
    }

    @Test("\"Cyclometer\" is in no intent title or shortcut (#683)")
    func noOldName() {
        let titles = [
            PauseRideIntent.title, ResumeRideIntent.title, ToggleRidePauseIntent.title, EndRideIntent.title,
            StartRideIntent.title, OpenStartSheetIntent.title,
        ].map { String(localized: $0) }
        #expect(titles == ["Pause Ride", "Resume Ride", "Pause or Resume Ride", "End Ride", "Start Ride", "Start Ride"])
        #expect(titles.allSatisfy { !$0.localizedCaseInsensitiveContains("Cyclometer") })
    }
}

/// `AppFeature.Action.intent` for the ride controls (#524): each sends what the dashboard's own
/// control sends, and nothing without a ride.
@MainActor
@Suite("Ride control commands")
struct RideControlCommandTests {

    private func makeStore(
        _ recordingState: RideRecordingState?,
        isAutoPaused: Bool = false,
        isDashboardPresented: Bool = true,
        onFinalizeRide: @escaping @Sendable (UUID, Date, RideSummaryUpdate, URL?, HealthWorkoutStatus) -> Void = { _, _, _, _, _ in }
    ) -> TestStoreOf<AppFeature> {
        let storage = FileStorage.inMemory
        return withDependencies {
            $0.defaultFileStorage = storage
        } operation: {
            TestStore(
                initialState: AppFeature.State(
                    activeRide: recordingState.map {
                        ActiveRideFeature.State(recordingState: $0, isAutoPaused: isAutoPaused)
                    },
                    isDashboardPresented: recordingState != nil && isDashboardPresented
                )
            ) {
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
                $0.persistenceClient = .mock(onFinalizeRide: onFinalizeRide)
                $0.defaultFileStorage = storage
            }
        }
    }

    @Test("Every command with no ride changes nothing", arguments: [
        IntentCommand.pauseRide, .resumeRide, .toggleRidePause, .endRide,
    ])
    func noRide(_ command: IntentCommand) async {
        let store = makeStore(nil)
        await store.send(.intent(command))
        await store.finish()
    }

    @Test("Resume sends the dashboard's Resume to a paused ride")
    func resume() async {
        let store = makeStore(.paused)
        store.exhaustivity = .off
        await store.send(.intent(.resumeRide))
        await store.receive(\.activeRide.resumeTapped) {
            $0.activeRide?.recordingState = .active
        }
        await store.skipInFlightEffects(strict: false)
    }

    @Test("Resume over the Finish alert auto-end left up closes it, so it can't stand over the moving ride")
    func resumeClosesAPendingFinishAlert() async {
        let store = makeStore(.paused, isDashboardPresented: false)
        store.exhaustivity = .off
        // As auto-end leaves it: paused, the alert raised with no rider at the screen.
        await store.send(.activeRide(.finishTapped))
        #expect(store.state.activeRide?.finishAlert != nil)

        await store.send(.intent(.resumeRide))
        await store.receive(\.activeRide.resumeTapped) {
            $0.activeRide?.recordingState = .active
            $0.activeRide?.finishAlert = nil
        }
        await store.skipInFlightEffects(strict: false)
    }

    @Test("Toggle pauses a recording ride and resumes a paused one")
    func toggle() async {
        let recording = makeStore(.active)
        recording.exhaustivity = .off
        await recording.send(.intent(.toggleRidePause))
        await recording.receive(\.activeRide.pauseTapped) {
            $0.activeRide?.recordingState = .paused
        }
        await recording.skipInFlightEffects(strict: false)

        let paused = makeStore(.paused)
        paused.exhaustivity = .off
        await paused.send(.intent(.toggleRidePause))
        await paused.receive(\.activeRide.resumeTapped) {
            $0.activeRide?.recordingState = .active
        }
        await paused.skipInFlightEffects(strict: false)
    }

    @Test("End opens the dashboard on its Finish alert, pausing a recording ride, from the dashboard or the accessory",
          arguments: [RideRecordingState.active, .paused], [true, false])
    func endOpensTheFinishAlert(_ recordingState: RideRecordingState, isDashboardPresented: Bool) async {
        let store = makeStore(recordingState, isDashboardPresented: isDashboardPresented)
        store.exhaustivity = .off

        await store.send(.intent(.endRide)) {
            $0.isDashboardPresented = true
        }
        await store.receive(\.activeRide.endRequested)

        // Left there: nothing is finished until the rider says so.
        #expect(store.state.activeRide?.recordingState == .paused)
        #expect(store.state.activeRide?.finishAlert != nil)
        #expect(store.state.rideSummary == nil && store.state.pendingRideSummary == nil)
        await store.skipInFlightEffects(strict: false)
    }

    @Test("Cancel on End's alert leaves the ride paused; Finish is the dashboard's own Finish")
    func endsAlertButtons() async {
        let cancelled = makeStore(.active, isDashboardPresented: false)
        cancelled.exhaustivity = .off
        await cancelled.send(.intent(.endRide))
        await cancelled.receive(\.activeRide.endRequested)
        await cancelled.send(.activeRide(.finishAlert(.dismiss)))
        #expect(cancelled.state.activeRide?.recordingState == .paused)
        #expect(cancelled.state.activeRide?.finishAlert == nil)
        await cancelled.skipInFlightEffects(strict: false)

        let finished = makeStore(.active, isDashboardPresented: false)
        finished.exhaustivity = .off
        let rideId = finished.state.activeRide?.rideId
        await finished.send(.intent(.endRide))
        await finished.receive(\.activeRide.endRequested)
        // As from the dashboard's own Finish: the slide-away close needs it (#365).
        await finished.send(.activeRide(.finishAlert(.presented(.confirmFinish))))
        // Torn down on the delegate the confirm sends, within the same send as the confirm (#725).
        await finished.receive(\.activeRide.delegate.finished) {
            $0.activeRide = nil
            $0.isDashboardPresented = false
        }
        #expect(finished.state.pendingRideSummary?.rideId == rideId)
        await finished.skipInFlightEffects(strict: false)
    }

    /// #686: an auto-paused ride used to resume behind End's alert as the rider walked off, so Finish
    /// then ended a moving ride. Calibration's suspension flipped, and its forwarded `.send` landed
    /// after the ride was gone: an `ifLet` warning, which fails this store.
    @Test("Walking off an auto-paused ride at End's alert, then Finish, finishes a paused ride")
    func endsAlertOverAnAutoPauseFinishesPaused() async {
        let store = makeStore(.paused, isAutoPaused: true, isDashboardPresented: false)
        store.exhaustivity = .off
        await store.send(.intent(.endRide))
        await store.receive(\.activeRide.endRequested)
        await store.send(.activeRide(.speed(.bleSpeedReceived(ActiveRideFeature.movingSpeedMPS))))
        #expect(store.state.activeRide?.recordingState == .paused)

        await store.send(.activeRide(.finishAlert(.presented(.confirmFinish))))
        // Torn down on the delegate the confirm sends, within the same send as the confirm (#725).
        await store.receive(\.activeRide.delegate.finished) {
            $0.activeRide = nil
            $0.isDashboardPresented = false
        }
        await store.skipInFlightEffects(strict: false)
    }
}

/// `ActiveRideFeature.Action.endRequested` (#524).
@MainActor
@Suite("End requested")
struct EndRequestedTests {

    @Test("A moving ride is paused and shown the Finish alert in one action")
    func fromMoving() async {
        let store = withDependencies {
            $0.defaultFileStorage = .inMemory
        } operation: {
            TestStore(initialState: ActiveRideFeature.State(recordingState: .active)) {
                ActiveRideFeature()
            } withDependencies: {
                $0.date = .constant(Date(timeIntervalSince1970: 1_000_000))
                $0.continuousClock = TestClock()
                $0.persistenceClient = .mock()
                $0.defaultFileStorage = .inMemory
            }
        }
        store.exhaustivity = .off
        await store.send(.endRequested)
        #expect(store.state.recordingState == .paused)
        #expect(store.state.finishAlert != nil)
        await store.skipInFlightEffects(strict: false)
    }

    @Test("A ride neither moving nor paused ignores it", arguments: [RideRecordingState.idle, .ended])
    func ignoredWhenNotRiding(_ recordingState: RideRecordingState) async {
        let store = TestStore(initialState: ActiveRideFeature.State(recordingState: recordingState)) {
            ActiveRideFeature()
        }
        await store.send(.endRequested)
    }
}
