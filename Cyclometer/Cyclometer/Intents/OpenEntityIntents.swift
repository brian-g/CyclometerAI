import AppIntents
import Foundation

/// Opens S15 for a ride (PRD §8.11, #529). This is what Spotlight runs when a ride result is
/// tapped. Where it lands (the Rides stack, a dashboard minimized, a ride that no longer exists)
/// is `AppFeature`'s decision, covered by `TestStore`. The intent only opens the app and sends
/// the id.
struct OpenRideIntent: OpenIntent {
    static let title: LocalizedStringResource = "Open Ride"
    static let description = IntentDescription("Opens a ride's details.")
    static var supportedModes: IntentModes { .foreground }

    @Parameter(title: "Ride")
    var target: RideEntity

    @AppDependency private var commandCenter: any IntentCommandCenterProtocol

    func perform() async throws -> some IntentResult {
        await commandCenter.send(.openRide(target.id))
        return .result()
    }
}

/// Opens S20 for a library route, as `OpenRideIntent` opens S15.
struct OpenRouteIntent: OpenIntent {
    static let title: LocalizedStringResource = "Open Route"
    static let description = IntentDescription("Opens a route's details.")
    static var supportedModes: IntentModes { .foreground }

    @Parameter(title: "Route")
    var target: RouteEntity

    @AppDependency private var commandCenter: any IntentCommandCenterProtocol

    func perform() async throws -> some IntentResult {
        await commandCenter.send(.openRoute(target.id))
        return .result()
    }
}
