import ComposableArchitecture
import Foundation

extension SharedKey where Self == FileStorageKey<Bool>.Default {
    /// The rider hasn't answered `rideNotSentToStrava` yet. A file of its own, as the upload queue's
    /// hold is: it's the app's state, not a preference.
    static var isStravaReconnectDue: Self {
        Self[.fileStorage(AppStateFiles.isStravaReconnectDue), default: false]
    }
}

extension AlertState where Action == AppFeature.Action.StravaReconnect {
    /// An upload found Strava disconnected (PRD §8.12). The ride is safe and stays queued.
    static let rideNotSentToStrava = AlertState {
        TextState("Ride Not Sent to Strava")
    } actions: {
        ButtonState(action: .reconnect) {
            TextState("Reconnect")
        }
        ButtonState(role: .destructive, action: .dontSend) {
            TextState("Don't Send")
        }
        ButtonState(role: .cancel) {
            TextState("Not Now")
        }
    } message: {
        TextState("Strava is no longer connected. Reconnect, and your ride will upload. Don't Send also turns Strava off for your next rides.")
    }
}
