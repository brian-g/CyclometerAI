import AppIntents
import Foundation

/// The Start Ride control's intent (#528): `StartRideIntent` with no route. The control lives in the
/// widget extension, which can't compile `StartRideIntent`, because its `RouteEntity` reads
/// `PersistenceClient`. Shared with the extension, so it uses shared types only.
///
/// It sends the same command as `StartRideIntent` with no route named, so `AppFeature` makes every
/// decision, as it does for Siri. It isn't discoverable: Shortcuts and Spotlight list only
/// `StartRideIntent`, which can take a route.
struct OpenStartSheetIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Ride"
    static let description = IntentDescription(
        "Opens the Start Sheet. With a ride in progress, opens the ride."
    )
    /// Always in the foreground, as `StartRideIntent`: the sheet is the point. It also makes the
    /// intent perform in the app's process, where the store is, not the extension's.
    static var supportedModes: IntentModes { .foreground }
    static let isDiscoverable = false

    @AppDependency private var commandCenter: any IntentCommandCenterProtocol

    func perform() async throws -> some IntentResult {
        await commandCenter.send(.startRide(routeID: nil))
        return .result()
    }
}
