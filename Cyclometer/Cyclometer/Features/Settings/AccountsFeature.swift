import ComposableArchitecture
import Foundation

/// S12.1 Strava Account (UX.md §S12.1, TCA.md §4.15, #629), pushed from S12's Accounts row.
///
/// Its Uploads section (#632) is the one place an upload's progress shows: each ride on its way to
/// Strava, and each that failed, with Retry. Read as the screen appears, and followed from there
/// by the records the store writes (`liveStravaSyncRecords`).
///
/// Connect and Reconnect are one flow: `StravaAuthClient.connect` replaces any earlier record,
/// which is how Reconnect clears `isDisconnected` or adds a scope the rider unticked. A sign-in
/// that comes back without a scope says so at once, with Sign In Again; one without the upload
/// scope isn't saved (#669). The record arrives through `@Shared(.appPreferences)`, which the
/// client writes. The athlete's name and photo are fetched each time the screen appears and
/// never stored (PRD §8.12).
///
/// Disconnect is confirmed here and run by `SettingsFeature`, which pops this screen first: the
/// client removes the record before it revokes, so a screen waiting on the revoke would show the
/// Connect button until it answered, offline for as long as the request takes to time out.
@Reducer
struct AccountsFeature {
    /// `connectReason` when a route shared from Strava waits on a connect (#678).
    static let sharedRouteReason = "Connect Strava to open the route you shared."

    @Dependency(\.stravaAuth) var stravaAuth
    @Dependency(\.strava) var strava
    @Dependency(\.persistenceClient) var persistenceClient
    @Dependency(\.entitlements) var entitlements

    private enum CancelID { case athlete, uploads }

    @ObservableState
    struct State: Equatable {
        @Shared(.appPreferences) var preferences
        /// Nil until Strava answers, and when it can't (offline): the card shows the photo's
        /// placeholder and "Strava".
        var athlete: StravaAthlete?
        /// While sign-in is showing, so a second tap doesn't start another.
        var isConnecting = false
        /// Why S12.1 was opened for the rider, under the Connect button: set when a route shared
        /// from Strava is waiting on a connect (#678).
        var connectReason: String?
        @Presents var alert: AlertState<Action.Alert>?
        /// While Free, connecting and Retry open the paywall instead (#667). A connected account
        /// stays connected, and can still be disconnected.
        @SharedReader(.entitlement) var entitlement
        @Presents var paywall: PaywallFeature.State?
        /// What opened the paywall, finished once an unlock has closed it (#814). Kept until
        /// `accessResolved`, so the app's own alerts wait for it.
        var tapAwaitingUnlock: TapAwaitingUnlock?
        /// The rides on their way to Strava or failed, as read when the screen appeared (#632).
        var fetchedUploads: [StravaWorkItem] = []
        /// Strava records written since, laid over `fetchedUploads`.
        @SharedReader(.liveStravaSyncRecords) var liveSyncRecords

        /// The Uploads section's rows (#632): each fetched ride with its record as last written. A
        /// ride that has since reached Strava, or whose record was reset, drops out.
        var uploads: [StravaWorkItem] {
            fetchedUploads.compactMap { item in
                guard let record = liveSyncRecords.record(for: item.rideId, stored: item.record),
                      record.status != .synced else { return nil }
                var item = item
                item.record = record
                return item
            }
        }

        func hasFailedUpload(_ rideId: UUID) -> Bool {
            uploads.contains { $0.rideId == rideId && $0.record.status == .failed }
        }

        /// The connected account. Nil with no record, and also when Strava revoked access: both show
        /// the Connect button (UX §S12.1).
        var account: ConnectedService? { preferences.stravaAccount }

        /// What the rider unticked on Strava's consent screen, for the Permissions section.
        var missingPermissions: [StravaPermission] {
            account.map { StravaPermission.missing(from: $0.grantedScopes) } ?? []
        }
    }

    enum TapAwaitingUnlock: Equatable {
        case connect
        case retry(rideId: UUID)
    }

    enum Action: Equatable {
        case task
        /// Nil when the fetch failed: the card keeps its placeholder.
        case athleteFetched(StravaAthlete?)
        case uploadsFetched([StravaWorkItem])
        /// Retry on a failed upload's row (#632).
        case retryTapped(rideId: UUID)
        /// Connect, and Reconnect in the Permissions section.
        case connectTapped
        case connectFinished(StravaConnectOutcome)
        case disconnectTapped
        case alert(PresentationAction<Alert>)
        case paywall(PresentationAction<PaywallFeature.Action>)
        /// The paywall is off screen: Strava's sign-in can't show over it (#814).
        case paywallClosed
        case accessResolved(hasFullAccess: Bool)
        case delegate(Delegate)

        @CasePathable
        enum Alert: Equatable {
            case confirmDisconnect
            /// From the alert naming what a sign-in came back without (#669).
            case signInAgain
        }

        @CasePathable
        enum Delegate: Equatable {
            /// The rider confirmed Disconnect. The parent pops this screen and disconnects.
            case disconnectConfirmed
            /// A connect or Reconnect finished: uploads waiting on Strava can go (#630). Sent from
            /// here because `StravaSession` writes the record outside any reducer, where the
            /// parent's `.onChange` would never see it change.
            case connected
            /// Send the ride to Strava again (#632): `AppFeature` queues it.
            case uploadToStrava(rideId: UUID)
        }
    }

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .task:
                guard state.account != nil else { return .none }
                return refresh()

            case .athleteFetched(let athlete):
                state.athlete = athlete
                return .none

            case .uploadsFetched(let uploads):
                state.fetchedUploads = uploads
                return .none

            case .retryTapped(let rideId):
                guard state.hasFailedUpload(rideId) else { return .none }
                guard state.entitlement.hasFullAccess else {
                    state.tapAwaitingUnlock = .retry(rideId: rideId)
                    state.paywall = PaywallFeature.State(feature: .services)
                    return .none
                }
                return .send(.delegate(.uploadToStrava(rideId: rideId)))

            case .connectTapped, .alert(.presented(.signInAgain)):
                guard !state.isConnecting else { return .none }
                guard state.entitlement.hasFullAccess else {
                    state.tapAwaitingUnlock = .connect
                    state.paywall = PaywallFeature.State(feature: .services)
                    return .none
                }
                return connect(&state)

            case .paywallClosed:
                guard state.tapAwaitingUnlock != nil else { return .none }
                // Asked, not read from `entitlement`: the unlock can close the paywall before that updates.
                return .run { [entitlements] send in
                    await send(.accessResolved(hasFullAccess: await entitlements.state().hasFullAccess))
                }

            case .accessResolved(let hasFullAccess):
                // Opened again before the answer came: this close's answer waits for that one's.
                guard state.paywall == nil, let tap = state.tapAwaitingUnlock else { return .none }
                state.tapAwaitingUnlock = nil
                guard hasFullAccess else { return .none }
                switch tap {
                case .connect:
                    guard !state.isConnecting else { return .none }
                    return connect(&state)
                case .retry(let rideId):
                    guard state.hasFailedUpload(rideId) else { return .none }
                    return .send(.delegate(.uploadToStrava(rideId: rideId)))
                }

            case .connectFinished(let outcome):
                state.isConnecting = false
                switch outcome {
                case .connected(let missing):
                    if !missing.isEmpty {
                        state.alert = .stravaPermissionsMissing(missing, result: .connected, signInAgain: .signInAgain)
                    }
                    return .merge(.send(.delegate(.connected)), refresh())
                case .missingRequired(let missing):
                    // A Reconnect over a live account keeps it, and says so rather than "isn't connected".
                    state.alert = .stravaPermissionsMissing(
                        missing, result: .notSaved(keepingAccount: state.account != nil), signInAgain: .signInAgain
                    )
                    return .none
                case .cancelled:
                    return .none
                case .failed:
                    state.alert = .stravaConnectFailed
                    return .none
                }

            case .disconnectTapped:
                state.alert = .confirmDisconnect
                return .none

            case .alert(.presented(.confirmDisconnect)):
                return .send(.delegate(.disconnectConfirmed))

            case .alert, .paywall, .delegate:
                return .none
            }
        }
        .ifLet(\.$alert, action: \.alert)
        .ifLet(\.$paywall, action: \.paywall) { PaywallFeature() }
    }

    /// Strava's sign-in, from Connect or the unlock Connect led to.
    private func connect(_ state: inout State) -> Effect<Action> {
        state.isConnecting = true
        return .run { [stravaAuth] send in
            await send(.connectFinished(await stravaAuth.connectOutcome()))
        }
    }

    /// What the connected screen reads as it appears: the uploads from the store, then the name and
    /// photo from Strava. One after the other, local first, so the section doesn't wait on the
    /// network and the two land in a fixed order.
    private func refresh() -> Effect<Action> {
        .concatenate(fetchUploads(), fetchAthlete())
    }

    /// The name and photo. A later fetch replaces one still in flight, so Reconnect's answer
    /// can't be overwritten by the appearance's.
    private func fetchAthlete() -> Effect<Action> {
        .run { [strava] send in
            await send(.athleteFetched(try? await strava.athlete()))
        }
        .cancellable(id: CancelID.athlete, cancelInFlight: true)
    }

    /// The Uploads section's rides. A failed read leaves the section as it was: it's logged in
    /// `RidePersistenceActor`.
    private func fetchUploads() -> Effect<Action> {
        .run { [persistenceClient] send in
            guard let uploads = try? await persistenceClient.fetchRidesWithStravaWork() else { return }
            await send(.uploadsFetched(uploads))
        }
        .cancellable(id: CancelID.uploads, cancelInFlight: true)
    }
}

extension AlertState where Action == AccountsFeature.Action.Alert {
    /// UX §S12.1's copy.
    static let confirmDisconnect = AlertState {
        TextState("Disconnect Strava?")
    } actions: {
        ButtonState(role: .destructive, action: .confirmDisconnect) {
            TextState("Disconnect")
        }
        ButtonState(role: .cancel) {
            TextState("Cancel")
        }
    } message: {
        TextState("Rides already uploaded stay on Strava. Segments and Strava routes shown in Acme Ride are removed.")
    }
}
