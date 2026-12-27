import ComposableArchitecture
import Foundation

extension AlertState where Action == AppFeature.Action.StravaReconnect {
    /// An upload found Strava disconnected (PRD §8.12). The ride is safe and stays queued.
    static let rideNotSentToStrava = AlertState {
        TextState("Ride Not Sent to Strava")
    } actions: {
        ButtonState(action: .reconnect) {
            TextState("Reconnect")
        }
        ButtonState(role: .cancel) {
            TextState("Not Now")
        }
    } message: {
        TextState("Strava is no longer connected. Reconnect, and your ride will upload.")
    }
}
