import Foundation

// Shared with the widget extension, which runs the Control Center intents (#528) and has none
// of the app's types. Foundation only: an app type named here breaks the extension's build.

/// What an intent can ask the app's store to do (PRD §8.11). `AppFeature` maps each case to the
/// action the same tap sends, so an intent never carries ride logic of its own. The issue that
/// adds an intent adds its case (#524–#529).
enum IntentCommand: Equatable, Sendable {
    /// The dashboard's Pause.
    case pauseRide
    /// The dashboard's Resume, after a manual or an auto pause.
    case resumeRide
    /// Pause a moving ride, resume a paused one: one press does the right thing.
    case toggleRidePause
    /// Opens the dashboard on its Finish alert, pausing a moving ride first, as auto-end does.
    /// The rider finishes or cancels there.
    case endRide
    /// Opens S05.1, the route preselected, or the dashboard with a ride in progress. Never starts a
    /// ride (OQ18). The id only: the app reads the route's name, and an id that no longer resolves
    /// opens the sheet with no route.
    case startRide(routeID: UUID?)
    /// The Start Ride control (#528): `startRide` with no route, except that a sheet already up
    /// keeps its route. Siri asked for no route; a press asks for nothing.
    case openStartSheet
    /// A route was imported outside the Routes screen (#527): a list already on screen reads the
    /// library again, as it does after its own import.
    case routeLibraryChanged
}

/// The ride in progress, read-only, for the intents that speak about it (PRD §8.11).
struct IntentRideSnapshot: Equatable, Sendable {
    enum Status: Equatable, Sendable {
        case recording, paused
    }

    var status: Status
    var distance: Measurement<UnitLength>
    var elapsed: Duration
    var averageSpeed: Measurement<UnitSpeed>
}

/// The one way an intent reaches the app's store. Intents depend on this, never on
/// `AppFeature.Action`'s shape; the app registers its `IntentCommandCenter` as it.
protocol IntentCommandCenterProtocol: Sendable {
    @MainActor func send(_ command: IntentCommand)
    /// Nil when no ride is recording or paused.
    @MainActor var ride: IntentRideSnapshot? { get }
}
