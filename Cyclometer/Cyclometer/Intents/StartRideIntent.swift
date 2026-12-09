import AppIntents
import Foundation

/// Opens the app on S05.1, the Start Sheet, with the named route preselected (PRD §8.11, #525).
/// The rider still taps Start: no ride starts without the sheet's sensor check, and the sheet stays
/// the only writer of the Ride row (#344, OQ18).
///
/// Every decision (a ride in progress, the sheet already open, a route that no longer exists) is
/// `AppFeature`'s, where `TestStore` covers it; the intent only opens the app and sends the id.
struct StartRideIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Ride"
    static let description = IntentDescription(
        "Opens the Start Sheet, with a route chosen if you name one. With a ride in progress, opens the ride."
    )
    /// Always in the foreground: the sheet is the point.
    static var supportedModes: IntentModes { .foreground }

    @Parameter(title: "Route")
    var route: RouteEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Start a ride on \(\.$route)")
    }

    @AppDependency private var commandCenter: any IntentCommandCenterProtocol

    func perform() async throws -> some IntentResult {
        await commandCenter.send(.startRide(routeID: route?.id))
        return .result()
    }
}
