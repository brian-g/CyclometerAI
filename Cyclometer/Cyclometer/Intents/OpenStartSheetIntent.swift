import AppIntents
import Foundation

/// The Start Ride control's intent (#528): `StartRideIntent` with no route. The control lives in the
/// widget extension, which can't compile `StartRideIntent`, because its `RouteEntity` reads
/// `PersistenceClient`. Shared with the extension, so it uses shared types only.
///
/// `AppFeature` decides as it does for `StartRideIntent` with no route, with one difference: a
/// sheet already up keeps the route the rider chose, since a press names none (`openStartSheet`).
/// It isn't discoverable: Shortcuts and Spotlight list only `StartRideIntent`, which can take a
/// route.
struct OpenStartSheetIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Ride"
    static let description = IntentDescription(
        "Opens the Start Sheet. With a ride in progress, opens the ride."
    )
    /// Always in the foreground, as `StartRideIntent`: the sheet is the point.
    static var supportedModes: IntentModes { .foreground }
    /// The app's process, where the store is. The extension compiles this intent too, and the
    /// default lets the system choose it, where `commandCenter` was never registered and traps.
    static var allowedExecutionTargets: IntentExecutionTargets { .main }
    static let isDiscoverable = false

    @AppDependency private var commandCenter: any IntentCommandCenterProtocol

    func perform() async throws -> some IntentResult {
        await commandCenter.send(.openStartSheet)
        return .result()
    }
}
