import AppIntents
import Foundation

// Ride controls from Siri, Shortcuts and the Action Button (PRD §8.11, #524). Only shared types
// (`IntentCommandCenterProtocol`), so #528 can compile the toggle into the widget extension.
//
// The extension compiles every intent in this file, and only the app registers `commandCenter`. So
// each pins itself to the app's process (`allowedExecutionTargets`): left to choose, the system can
// run one in the extension, where reading `commandCenter` traps.

/// Why a ride control did nothing. Siri speaks the message, and the store got no action.
enum RideControlError: Error, Equatable, CustomLocalizedStringResourceConvertible {
    case noRide, alreadyPaused, notPaused

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .noRide: "No ride in progress."
        case .alreadyPaused: "Your ride is already paused."
        case .notPaused: "Your ride isn't paused."
        }
    }
}

/// What a ride control did, for its dialog.
enum RideControlOutcome: Equatable {
    case paused, resumed

    var dialog: IntentDialog {
        switch self {
        case .paused: "Ride paused."
        case .resumed: "Ride resumed."
        }
    }
}

/// Each control reads the ride and sends its command in one main-actor step, so the ride can't
/// change between the check and the send.
@MainActor
enum RideControl {
    static func pause(_ center: any IntentCommandCenterProtocol) throws -> RideControlOutcome {
        guard let ride = center.ride else { throw RideControlError.noRide }
        guard ride.status == .recording else { throw RideControlError.alreadyPaused }
        center.send(.pauseRide)
        return .paused
    }

    static func resume(_ center: any IntentCommandCenterProtocol) throws -> RideControlOutcome {
        guard let ride = center.ride else { throw RideControlError.noRide }
        guard ride.status == .paused else { throw RideControlError.notPaused }
        center.send(.resumeRide)
        return .resumed
    }

    static func toggle(_ center: any IntentCommandCenterProtocol) throws -> RideControlOutcome {
        guard let ride = center.ride else { throw RideControlError.noRide }
        center.send(.toggleRidePause)
        return ride.status == .recording ? .paused : .resumed
    }

    /// Before End asks anything: no question about a ride that isn't there.
    static func requireRide(_ center: any IntentCommandCenterProtocol) throws {
        guard center.ride != nil else { throw RideControlError.noRide }
    }

    static func end(_ center: any IntentCommandCenterProtocol) throws {
        // Again: the ride can end while the app comes forward.
        try requireRide(center)
        center.send(.endRide)
    }
}

struct PauseRideIntent: AppIntent {
    static let title: LocalizedStringResource = "Pause Ride"
    static let description = IntentDescription("Pauses the ride in progress, as the dashboard's Pause does.")
    static var allowedExecutionTargets: IntentExecutionTargets { .main }

    // `AppDependency` by name: swift-dependencies declares a `@Dependency` too.
    @AppDependency private var commandCenter: any IntentCommandCenterProtocol

    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: try await RideControl.pause(commandCenter).dialog)
    }
}

struct ResumeRideIntent: AppIntent {
    static let title: LocalizedStringResource = "Resume Ride"
    static let description = IntentDescription("Resumes a paused ride, after a manual or an automatic pause.")
    static var allowedExecutionTargets: IntentExecutionTargets { .main }

    @AppDependency private var commandCenter: any IntentCommandCenterProtocol

    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: try await RideControl.resume(commandCenter).dialog)
    }
}

/// The Action Button's and Control Center's intent (#528): one press pauses or resumes.
/// `LiveActivityIntent` only so it performs in the app's process, where the store is; it adds no
/// Live Activity button (PRD §8.10).
struct ToggleRidePauseIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Pause or Resume Ride"
    static let description = IntentDescription("Pauses a moving ride, or resumes a paused one.")
    static var allowedExecutionTargets: IntentExecutionTargets { .main }

    @AppDependency private var commandCenter: any IntentCommandCenterProtocol

    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: try await RideControl.toggle(commandCenter).dialog)
    }
}

/// Opens the app on the dashboard's Finish alert, pausing a moving ride first, and leaves the
/// rider there to finish or cancel (PRD §8.11). The alert is the confirmation, and finishing is
/// the dashboard's own Finish. In the foreground on purpose: S10's Finish Ride sends the ride
/// (#670), and Health refuses writes while the phone is locked.
struct EndRideIntent: AppIntent {
    static let title: LocalizedStringResource = "End Ride"
    static let description = IntentDescription("Opens the ride on its Finish alert, to finish or cancel.")
    static var supportedModes: IntentModes { [.background, .foreground(.dynamic)] }
    static var allowedExecutionTargets: IntentExecutionTargets { .main }

    @AppDependency private var commandCenter: any IntentCommandCenterProtocol

    func perform() async throws -> some IntentResult {
        // In the background first: no ride answers without opening the app.
        try await RideControl.requireRide(commandCenter)
        guard systemContext.currentMode.canContinueInForeground else {
            throw needsToContinueInForegroundError("Open the app to end your ride.", alwaysConfirm: false)
        }
        try await continueInForeground(alwaysConfirm: false)
        try await RideControl.end(commandCenter)
        return .result()
    }
}
