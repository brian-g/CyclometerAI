import ComposableArchitecture
import Foundation

/// The unlock's one question about the rides finished while Free (#793, Monetization.md §4.1).
extension AlertState where Action == AppFeature.Action.HealthBackfill {
    /// Neither button has a role: a cancel role would draw one heavier, and the two carry equal
    /// weight.
    static func offerHealthBackfill(rideCount: Int) -> Self {
        AlertState {
            TextState(rideCount == 1
                ? "Add 1 ride to Apple Health?"
                : "Add \(rideCount) rides to Apple Health?")
        } actions: {
            ButtonState(action: .addRides) {
                TextState("Add Rides")
            }
            ButtonState(action: .notNow) {
                TextState("Not Now")
            }
        } message: {
            TextState("You finished them before you unlocked Acme Ride. You can also add them later in Settings.")
        }
    }
}
