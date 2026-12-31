import ComposableArchitecture
import Foundation
import SwiftData
import SwiftUI
import os

// Stream live: Console.app / Xcode console, filter subsystem "xyz.acmeapps.ride".
private let logger = Logger.cyclometer(.persistence)

/// Root feature — owns tab selection and active ride lifecycle.
/// Navigation follows Apple Music pattern: Rides / Routes / Settings tabs.
/// Active ride dashboard is a full-screen cover that zooms out of the tab accessory (#333).
@Reducer
struct AppFeature {

    /// Idle time on the dashboard before the display dims (#110). iOS exposes no
    /// public API for the system Auto-Lock interval, so this is a fixed value rather
    /// than a mirror of it. Moves to `AppPreferences` when it becomes a rider setting,
    /// beside the level the dim drops to (`autoDimBrightness`, #471).
    static let dimAfterSeconds = 30

    @Dependency(\.bleCSCClient) var bleCSCClient
    @Dependency(\.variaRadarClient) var variaRadarClient
    @Dependency(\.bleHRClient) var bleHRClient
    @Dependency(\.screenClient) var screenClient
    @Dependency(\.continuousClock) var clock
    @Dependency(\.persistenceClient) var persistenceClient
    @Dependency(\.rideEndIntentClient) var rideEndIntentClient
    @Dependency(\.date) var date
    @Dependency(\.healthKitClient) var healthKitClient
    @Dependency(\.stravaAuth) var stravaAuth
    @Dependency(\.sharedRouteInbox) var sharedRouteInbox
    @Dependency(\.entitlements) var entitlements

    /// How long a route shared to Acme Ride waits for the app (#678). Later than this, the rider
    /// has moved on, and the app opens where they left it.
    static let sharedRouteLifetime: TimeInterval = 10 * 60

    @ObservableState
    struct State: Equatable {
        @SharedReader(.appPreferences) var preferences
        var selectedTab: Tab = .rides
        var activeRide: ActiveRideFeature.State? = nil
        @Presents var startSheet: StartSheetFeature.State? = nil
        /// S10, for the ride just finished (#249).
        @Presents var rideSummary: RideSummaryFeature.State? = nil
        /// S10 between Finish and the dashboard's cover having gone (#365), so that it rises
        /// onto Rides once the dashboard has slid away.
        var pendingRideSummary: RideSummaryFeature.State? = nil
        /// S10's close for a ride whose save hadn't answered yet (#725), run on `.rideFinalized`.
        var heldSummaryCloses: [UUID: SummaryClose] = [:]
        var onboarding: OnboardingFeature.State? = nil
        var isDashboardPresented: Bool = false
        var rides: RidesFeature.State = RidesFeature.State()
        var routes: RoutesFeature.State = RoutesFeature.State()
        var settings: SettingsFeature.State = SettingsFeature.State()
        /// Strava uploads, which outlive S10 (#630).
        var syncQueue: SyncQueueFeature.State = SyncQueueFeature.State()
        /// The trial and the Lifetime Unlock (Monetization.md §7), from `EntitlementsClient.updates`.
        /// A trial with every day left until the first answer, so nothing locks at launch.
        var entitlement: EntitlementState = .trial(daysRemaining: TrialClock.length)

        // ── Apple Health backfill on unlock (#793) ───────────────────────────────
        /// "Add N rides to Apple Health?", for the rides finished while Free (Monetization.md §4.1).
        @Presents var healthBackfill: AlertState<Action.HealthBackfill>? = nil
        /// The unlock has landed and the rider hasn't been asked: the last `Reduce` asks once
        /// nothing is in the alert's way.
        var isHealthBackfillOfferDue = false
        /// Rides whose Apple Health choice isn't saved yet: from their S10 as it closes, or from S15's
        /// capsule (#814). One the rider unlocked for is still deferred until then, and mustn't be counted.
        var savingHealthChoiceIDs: Set<UUID> = []

        /// A ride being deleted would still be counted.
        var canOfferHealthBackfill: Bool {
            canPresentRootAlert && savingHealthChoiceIDs.isEmpty && rides.deletingRideIds.isEmpty
        }

        // ── Strava disconnected with a ride to send ──────────────────────────────
        /// "Ride Not Sent to Strava": an upload found the account disconnected.
        @Presents var stravaReconnect: AlertState<Action.StravaReconnect>? = nil
        /// The rider hasn't answered it yet: shown once nothing is in the alert's way. Saved, because
        /// the refusal often lands as the rider pockets the phone after Finish Ride: an app iOS then
        /// ends asks at the next launch, when nothing else would.
        @Shared(.isStravaReconnectDue) var isStravaReconnectDue
        /// S10's sheet is still sliding away. Strava's refusal can land first, and an alert set then
        /// would never show; nor can the day-29 sheet be counted on to (#789).
        var isSummaryClosing = false

        var canOfferStravaReconnect: Bool { canPresentRootAlert && !isSummaryClosing }

        /// An alert the rider didn't ask for can show: a root alert can't over another presentation.
        /// A tab's is waited for, never closed: closing a paywall would cancel the purchase it is
        /// finishing.
        var canPresentRootAlert: Bool {
            hasCheckedForResumableRide && !isStartRideArriving && !isRideOrSummaryUp && startSheet == nil
                && onboarding == nil && storeReset == nil && healthBackfill == nil && stravaReconnect == nil
                && trialEnded == nil && !isTrialEndedClosing
                && !hasUnfinishedTabPresentation && !hasTabPresentation
                // Its duplicate or failure alert never shows if it lands as another presentation comes up.
                && !routes.isImporting
                // Strava's sign-in covers the app, and an unlock can start it (#814).
                && !settings.path.contains(where: \.isConnecting)
        }

        // ── Day-29 sheet (#789) ──────────────────────────────────────────────────
        /// S24: the trial has ended, what changed and what stays free.
        @Presents var trialEnded: TrialEndedFeature.State? = nil
        /// It's sliding away: an alert set now would never show.
        var isTrialEndedClosing = false
        /// The trial has ended and the rider hasn't been told. Never at launch before the first
        /// answer: until then `entitlement` is a trial.
        var isTrialEndedDue: Bool { entitlement == .free && !preferences.hasSeenTrialEnded }

        /// A route shared from Strava, waiting on S12.1's connect (#678). Dropped when the rider
        /// leaves S12.1 or changes tab without connecting.
        var pendingSharedStravaRouteID: String? = nil
        /// A route shared from Strava during a ride or its S10, held until S10 closes (#678): the
        /// tab doesn't change under the dashboard. While Free, also one shared with "Ride Not Sent to
        /// Strava" or the day-29 sheet
        /// up, held until that's closed. A later share replaces it.
        var heldSharedStravaRouteID: String? = nil

        // ── Store recovery (#206) ────────────────────────────────────────────────
        /// Which store failed to open at launch, as S14 and S19 show it.
        @Shared(.persistentStoreStatus) var storeStatus
        /// The reset's confirmation, then what it did.
        @Presents var storeReset: AlertState<Action.StoreReset>? = nil

        /// A ride recording, or one S05.1 is part-way through writing (#344). Either is writing
        /// to the stores a reset would replace.
        var isRideInProgress: Bool {
            activeRide != nil || startSheet?.pendingRideId != nil
        }

        /// A ride recording, or its S10 waiting on or showing (#678): a shared route is held.
        var isRideOrSummaryUp: Bool {
            activeRide != nil || pendingRideSummary != nil || rideSummary != nil
        }

        // ── Launch (#697) ────────────────────────────────────────────────────────
        /// Whether the launch's look for a ride a kill left behind (#175) has answered. Until it
        /// has, the store can't know a ride is in progress.
        var hasCheckedForResumableRide = false
        /// A command that would present something, arrived before that answer: the Spotlight
        /// result, quick action, control or Siri request the app was launched with. Held, and sent
        /// once the answer is in, so it's decided against the recovered ride rather than racing
        /// the dashboard's cover onto the screen. The latest wins: a launch comes from one.
        var heldLaunchIntent: IntentCommand? = nil
        /// A Start Ride command is on its way to the Start Sheet: held for the launch's answer and
        /// sent again, or its route is being looked up. No root alert until it lands: closed for the
        /// sheet while still coming up, one would keep the sheet from ever showing.
        var isStartRideArriving = false

        // ── Tab presentations (#691) ─────────────────────────────────────────────
        /// A tab presentation that something opening from outside the tabs waits on rather than
        /// close: S15's Edit sheet holding changes, or a sensor prompt.
        var hasUnfinishedTabPresentation: Bool {
            rides.hasUnfinishedPresentation || routes.hasUnfinishedPresentation
                || settings.hasUnfinishedPresentation
        }

        /// A tab's paywall has a purchase or restore running, or its alert up, or has closed on a tap an
        /// unlock is still finishing (#814), Strava's sign-in included. Only auto-end waits on it, as no
        /// rider asked for that: a command to start or end a ride closes the paywall.
        var hasBusyTabPaywall: Bool {
            rides.hasBusyPaywall || routes.hasBusyPaywall || settings.hasBusyPaywall
        }

        /// Anything `closeTabPresentations` would close is up. Asked of it, so the two can't differ.
        var hasTabPresentation: Bool {
            var closed = self
            closed.closeTabPresentations()
            return closed.rides != rides || closed.routes != routes || closed.settings != settings
        }

        /// Closes every sheet, alert and picker the tabs have up. The Start Sheet and the
        /// dashboard's cover present from the root, which can't show over one: they would be left
        /// set with nothing on screen. Done in the action that presents, so SwiftUI closes the one
        /// and opens the other in the same update.
        mutating func closeTabPresentations() {
            rides.closePresentations()
            routes.closePresentations()
            settings.closePresentations()
        }

        /// The ride's Finish alert is set. It belongs to the dashboard, so it's on screen only
        /// with the dashboard up, which `AppFeature` sees to (#711).
        var isFinishAlertRaised: Bool { activeRide?.finishAlert != nil }
        /// The minimized dashboard can't open for the Finish alert: a tab's sheet holds the rider's
        /// unfinished work (`openDashboardFromOutside`), or a tab's paywall is busy. Auto-end waits
        /// while it does (#711).
        var isFinishAlertBlocked: Bool {
            activeRide != nil && !isDashboardPresented
                && (hasUnfinishedTabPresentation || hasBusyTabPaywall)
        }

        // ── Screen power management (#110) ───────────────────────────────────────
        var isForeground: Bool = true
        var isDimmed: Bool = false
        /// The rider's own backlight level, captured when the dim starts so waking
        /// restores what they had rather than some app-chosen constant.
        var preDimBrightness: Double? = nil
        /// A finger is on the screen. The countdown doesn't run while one is, so the
        /// dashboard never dims under a drag (#333).
        var isTouchDown: Bool = false

        /// The app owns the display only while the dashboard is the visible surface,
        /// a ride is actively recording, and the app is foregrounded (#110, #102). A
        /// ride minimized to the accessory pill deliberately does not count — the
        /// rider isn't reading it, so the phone should auto-lock as usual. Nor does a
        /// paused ride: the wake lock and any in-progress dim release the moment the
        /// rider stops, the same as ending the ride or backgrounding the app.
        var isDashboardVisible: Bool {
            isDashboardPresented && activeRide?.recordingState == .active && isForeground
        }
    }

    enum Tab: Hashable {
        case rides, routes, settings
    }

    enum Action {
        case task
        case tabSelected(Tab)
        /// A URL the system opened the app with: a `.gpx` handed over by Files, Mail or Safari
        /// (`CFBundleDocumentTypes`), which the app imports through the same path as the in-app
        /// picker, or Strava's sign-in redirect from the Strava app (`CFBundleURLTypes`).
        case urlOpened(URL)
        /// What the share extension left in `SharedRouteInbox`, taken as the app became active (#678).
        /// `hasFullAccess` is read with the route: at a cold launch, `entitlement` is still a guess.
        case sharedRouteReceived(SharedRoute, hasFullAccess: Bool)
        /// The paywall a shared route opened has closed (#667): the route opens if it unlocked.
        case sharedRoutePaywallClosed(stravaRouteID: String, hasFullAccess: Bool)
        case startRideButtonTapped
        case startSheet(PresentationAction<StartSheetFeature.Action>)
        case rideSummary(PresentationAction<RideSummaryFeature.Action>)
        case onboarding(OnboardingFeature.Action)
        case dashboardDismissed
        /// The dashboard's cover has gone, whatever closed it. Presents S10 if a Finish is
        /// waiting on it (#365).
        case dashboardDismissalCompleted
        /// S10's sheet has gone, however it closed.
        case summaryDismissalCompleted
        case dashboardOpened
        /// A command from an App Intent (PRD §8.11), sent through `IntentCommandCenter`.
        case intent(IntentCommand)
        /// `IntentCommand.startRide`'s route, looked up by id: nil when it no longer resolves.
        case intentStartRouteResolved(RouteReference?)
        /// `IntentCommand.openRide`'s ride, read by id: nil when it no longer exists (#529).
        case intentOpenRideResolved(RideListSummary?)
        /// `IntentCommand.openRoute`'s route, read by id: nil when it no longer exists (#529).
        case intentOpenRouteResolved(RouteSummary?)
        /// A Finish's save (`RideEnd.save`) has answered: `finalized` once `finalizeRide` has
        /// landed, false when it failed and the next launch closes the ride out (#188, #725).
        case rideFinalized(UUID, finalized: Bool)
        /// S10 has closed and the finished ride's name and notes are saved, so a screen listing it
        /// can read it (#800).
        case finishedRideSaved
        case rides(RidesFeature.Action)
        case routes(RoutesFeature.Action)
        case settings(SettingsFeature.Action)
        case syncQueue(SyncQueueFeature.Action)
        case activeRide(ActiveRideFeature.Action)
        /// Sent from `.task` when a kill mid-ride left a non-`.ended` Ride behind
        /// (#175).
        case resumableRideFetched(RideSummaryUpdate)
        /// The launch's look for a ride a kill left behind has answered, after any
        /// `resumableRideFetched` (#697).
        case resumableRideCheckFinished(foundResumableRide: Bool)
        case storeReset(PresentationAction<StoreReset>)
        case storeResetFinished(Result<PersistentStoreReset, PersistenceFailure>)
        case entitlementChanged(EntitlementState)
        /// The rides finished while Free have been written to Apple Health, or tried (#793).
        case deferredHealthRidesAdded
        /// What a ride has, decided at its start (Monetization.md §3): sent only when it differs
        /// from the guess the ride started with.
        case rideAccessResolved(rideId: UUID, hasFullAccess: Bool)

        /// How many rides wait to be added to Apple Health, read as the offer comes due (#793).
        case healthBackfillCounted(Int)
        case healthBackfill(PresentationAction<HealthBackfill>)
        case trialEnded(PresentationAction<TrialEndedFeature.Action>)
        /// The day-29 sheet has gone from the screen (#789).
        case trialEndedDismissalCompleted
        case stravaReconnect(PresentationAction<StravaReconnect>)
        /// S10's close, or S15's capsule, has saved the ride's Apple Health choice, or found it can't.
        case healthChoiceSaved(UUID)

        enum HealthBackfill: Equatable {
            case addRides, notNow
        }

        enum StravaReconnect: Equatable {
            case reconnect
            /// For a rider who removed the app on Strava on purpose: without it, every ride asks again.
            case dontSend
        }

        enum StoreReset: Equatable {
            case confirm
        }

        // ── Screen power management (#110) ───────────────────────────────────────
        /// The whole phase, not just active or not: pairing scans come off the radio only
        /// at `.background` (#418), while the rest of this path acts on leaving `.active`.
        case scenePhaseChanged(ScenePhase)
        case screenVisibilityChanged(Bool)
        /// The first finger down and the last one up, anywhere in the app window
        /// (#333). They pause and restart the countdown. While dimmed the blocker
        /// window keeps them from arriving; one that does anyway wakes the screen.
        case touchBegan
        case touchEnded
        /// The only thing that wakes a dim: a tap on the blocker, which swallows it
        /// (#110, #333).
        case wakeTapped
        case dimTimerFired
        case preDimBrightnessCaptured(Double)
    }

    private enum CancelID { case dimTimer }

    var body: some ReducerOf<Self> {
        Scope(state: \.rides,    action: \.rides)    { RidesFeature() }
        Scope(state: \.routes,   action: \.routes)   { RoutesFeature() }
        Scope(state: \.settings, action: \.settings) { SettingsFeature() }
        Scope(state: \.syncQueue, action: \.syncQueue) { SyncQueueFeature() }

        Reduce { state, action in
            switch action {
            case .task:
                // Read once: the stores open once, and only a reset changes this afterwards.
                let storeStatus = persistenceClient.storeStatus()
                state.$storeStatus.withLock { $0 = storeStatus }

                // Presented until the rider completes it; never reconstructed once
                // `hasCompletedOnboarding` is true, regardless of what permissions do
                // afterward (#105).
                if !state.preferences.hasCompletedOnboarding && state.onboarding == nil {
                    state.onboarding = OnboardingFeature.State(
                        step: state.preferences.hasCompletedWelcomeStep ? .sensorPairing : .welcome
                    )
                }

                // The clients hold no persistence, so the rider's pairings have to be
                // handed to them before any scan can act on them. Here rather than in
                // DeviceManagementFeature: sensors must reconnect on launch, not only
                // while the Sensors screen happens to be open.
                //
                // Pushing nil is meaningful, not a no-op skipped for tidiness: these
                // client state objects are process-global, so nil is how a gate left
                // open by an earlier state gets closed.
                //
                // Sequential rather than merged — a deterministic order is what makes
                // the launch push assertable as one interleaved call log (BLE.md §5.0).
                //
                // Merged with the resume-fetch below: the two are independent
                // concerns (unlike the three sequential calls inside the first
                // effect, which must run in a fixed order relative to each other).
                return .merge(
                    .run { [entitlements] send in
                        for await entitlement in entitlements.updates() {
                            await send(.entitlementChanged(entitlement))
                        }
                    },
                    .run { [
                        bleCSCClient, variaRadarClient, bleHRClient,
                        assignments = state.preferences.cscAssignments,
                        radarID = state.preferences.pairedSensor(for: .radar)?.peripheralID,
                        hrID = state.preferences.pairedSensor(for: .heartRate)?.peripheralID
                    ] _ in
                        await bleCSCClient.setPairedSensors(assignments)
                        await variaRadarClient.setPairedSensor(radarID)
                        await bleHRClient.setPairedSensor(hrID)
                    },
                    // #175: at most one non-ended Ride can exist; if a kill left one
                    // behind, resume it instead of leaving it permanently orphaned.
                    // Nothing awaited ahead of the fetch: a command the launch holds waits on
                    // its answer (#697). HealthKit is asked after it, in
                    // `resumableRideCheckFinished`.
                    //
                    // On the main actor, so the two sends run back to back. A command landing
                    // between them would be held, then replayed over the cover
                    // `resumableRideFetched` had just put up, closing it mid-animation (#697).
                    .run { @MainActor [persistenceClient] send in
                        let resumable: RideSummaryUpdate?
                        let didFetch: Bool
                        do {
                            resumable = try await persistenceClient.fetchResumableRide()
                            didFetch = true
                        } catch {
                            resumable = nil // Logged in RidePersistenceActor.
                            didFetch = false
                        }
                        if let resumable {
                            send(.resumableRideFetched(resumable))
                        }
                        send(.resumableRideCheckFinished(foundResumableRide: resumable != nil))
                        // Only once the fetch has said there is no unfinished ride: one
                        // mid-close-out has an export its row doesn't name yet (#346). After the
                        // answer, which a held command doesn't need: the sweep reads every ride.
                        if didFetch, resumable == nil { await Self.sweepOrphanedRideExports() }
                    },
                    // Route thumbnails (#273): routes imported before them, and any render
                    // that failed. At launch rather than only on the Routes tab, because S05.2's
                    // picker shows them too and only reads. No race to guard, unlike rides: a
                    // route is complete once imported. The shared gate queues this behind the
                    // ride backfill.
                    .run { send in
                        if await RouteMapThumbnail.backfill() > 0 {
                            await send(.routes(.mapThumbnailsCaptured))
                        }
                    }
                )

            case .tabSelected(let tab):
                state.selectedTab = tab
                Self.dropPendingSharedRoute(&state)
                return .none

            case .urlOpened(let url):
                // The `cyclometer` scheme is registered only for Strava's redirect, which the
                // sign-in waiting in `StravaAuthClient` takes. Nothing else changes: the rider is
                // back where they tapped Connect.
                guard url.isFileURL else {
                    return .run { _ in
                        if await !stravaAuth.handleRedirect(url) {
                            Logger.cyclometer(.accounts).notice("ignored an opened URL the app doesn't handle")
                        }
                    }
                }
                // GPX is the only declared document type, so any file arriving here is a route.
                state.selectedTab = .routes
                Self.dropPendingSharedRoute(&state)
                // Straight to the list: a route detail left open would hide the row the import
                // is about to insert, and the failure alert with it.
                state.routes.showList()
                // Forwarded rather than reimplemented — `.fileSelected` owns the
                // security-scoped read, the re-entrancy guard and both alert paths, and an
                // in-place open is scoped exactly like a picked file.
                return .send(.routes(.fileSelected(url)))

            case let .sharedRouteReceived(route, hasFullAccess):
                // Dropped over onboarding (UX.md §S19). The stored flag, not `onboarding`: the launch's
                // first `.active` can arrive before `.task` presents onboarding.
                guard state.preferences.hasCompletedOnboarding, state.onboarding == nil,
                      date.now.timeIntervalSince(route.sharedAt) < Self.sharedRouteLifetime
                else { return .none }
                // Mid-ride or on S10, the route waits for S10 to close, however long the ride.
                guard !state.isRideOrSummaryUp else {
                    state.heldSharedStravaRouteID = route.stravaRouteID
                    return .none
                }
                let hasFullAccess = hasFullAccess && state.entitlement.hasFullAccess
                // The paywall waits for the launch's look for a ride a kill left behind: a resumed
                // ride's dashboard can't open over it. `resumableRideCheckFinished` sends it again.
                guard hasFullAccess || state.hasCheckedForResumableRide else {
                    state.heldSharedStravaRouteID = route.stravaRouteID
                    return .none
                }
                return Self.receiveSharedRoute(route.stravaRouteID, hasFullAccess: hasFullAccess, in: &state)

            case .routes(.paywall(.dismiss)):
                guard let stravaRouteID = state.routes.sharedStravaRouteIDAwaitingUnlock else { return .none }
                state.routes.sharedStravaRouteIDAwaitingUnlock = nil
                // Asked, not read from `entitlement`: the unlock can close the paywall before its
                // `entitlementChanged` lands.
                return .run { [entitlements] send in
                    let hasFullAccess = await entitlements.state().hasFullAccess
                    await send(.sharedRoutePaywallClosed(stravaRouteID: stravaRouteID, hasFullAccess: hasFullAccess))
                }

            case let .sharedRoutePaywallClosed(stravaRouteID, hasFullAccess):
                guard hasFullAccess, !state.isRideOrSummaryUp else { return .none }
                return Self.receiveSharedRoute(stravaRouteID, hasFullAccess: true, in: &state)

            case .startRideButtonTapped:
                return presentStartSheet(&state)

            case .startSheet(.dismiss):
                // Cancel and swipe-to-dismiss both arrive here. The route goes with the sheet's own
                // state, so the next Start Ride opens on a free ride (#196).
                return Self.endStartSheetScan(bleCSCClient, variaRadarClient, bleHRClient)

            case let .startSheet(.presented(.delegate(.startRide(rideId, route)))):
                // Never start a second ride over a live one (#231). `resumableRideFetched`
                // dismisses the sheet, which stops this delegate being *emitted* — it
                // originates inside the child (`StartSheetFeature.startRideButtonTapped`),
                // so nil state means no delegate. But that is a fact about where the action
                // comes from, not a guarantee from the framework: TCA skips only the *child*
                // reducer for a presented action against absent state and still runs this
                // one (`PresentationReducer`, `case (.none, .some)`). The day the sheet emits
                // this from an effect that awaits anything, the unguarded version silently
                // replaces the resumed ride and double-releases the scan.
                guard state.activeRide == nil else { return .none }
                // The sheet has already written the ride's `Ride` row, route included (#196, #344).
                Self.presentActiveRide(ActiveRideFeature.State(rideId: rideId, route: route), in: &state)
                state.startSheet = nil
                let startedAt = date.now
                // Start the ride's long-running effects (1 Hz timer, HR, radar,
                // location) here so they live for the whole ride — bound to
                // `activeRide` via `.ifLet` and torn down only when the ride
                // ends. Previously this was driven by RideDashboardView's
                // `.task`, so minimizing the dashboard cancelled the timer.
                // The sheet is going away without a `.dismiss`, so its scan is released
                // here, and the refcount does reach zero: the ride's own `startScanning`
                // runs in effects `activeRide(.task)` spawns, unordered with this one, and
                // skips altogether when the sheet already connected everything. What keeps
                // the sheet's connections up into the ride is the ride flag, set before the
                // release in the same effect (#585).
                return .merge(
                    Self.handOffToRide(
                        releasingStartSheetScan: true, bleCSCClient, variaRadarClient, bleHRClient
                    ),
                    // A number still being typed in Settings counts for this ride. Its row commits
                    // when it loses focus, and it keeps it under the sheet and the dashboard, as
                    // Settings stays up beneath them (#800). Each does nothing without an entry.
                    .send(.settings(.customCircumferenceCommitted)),
                    .send(.settings(.restingOverrideCommitted)),
                    .send(.settings(.maxOverrideCommitted)),
                    .send(.activeRide(.task)),
                    // The first ride starts the trial (Monetization.md §3), so it's recorded before
                    // the ride's access is decided.
                    .run { [entitlements, guess = state.entitlement.hasFullAccess] send in
                        await entitlements.recordFirstRide(startedAt)
                        await Self.resolveRideAccess(
                            rideId: rideId, startedAt: startedAt, guess: guess, entitlements, send
                        )
                    }
                )

            case .startSheet:
                return .none

            case .entitlementChanged(let entitlement):
                state.entitlement = entitlement
                state.settings.entitlement = entitlement
                @Shared(.entitlement) var sharedEntitlement
                $sharedEntitlement.withLock { $0 = entitlement }
                // A ride only gains features mid-ride (Monetization.md §3): an unlock bought from a
                // lock applies at once, and an expiry or a refund waits for the next ride.
                // S10's the same, so its Sync To unlocks under the paywall that sold it.
                if entitlement.hasFullAccess {
                    state.activeRide?.hasFullAccess = true
                    state.pendingRideSummary?.hasFullAccess = true
                    state.rideSummary?.hasFullAccess = true
                }
                // The rides finished while Free, offered once per unlock (#793). Every launch reports
                // the unlock again, which is how one that landed while the app was closed is asked.
                switch entitlement {
                case .unlocked:
                    state.isHealthBackfillOfferDue = !state.preferences.hasAnsweredHealthBackfillOffer
                case .free:
                    state.isHealthBackfillOfferDue = false
                    state.healthBackfill = nil
                    // One left open as the trial ran out, with its Use This Route (#667).
                    state.rides.closeStravaRoutes()
                    state.routes.closeStravaRoutes()
                    setHealthBackfillAnswered(false, state)
                case .trial:
                    break
                }
                return .none

            case .healthBackfillCounted(let count):
                state.settings.deferredHealthRideCount = count
                guard count > 0, state.entitlement == .unlocked else { return .none }
                // Something opened during the count: due again, for when it has closed.
                guard state.canOfferHealthBackfill else {
                    state.isHealthBackfillOfferDue = true
                    return .none
                }
                state.healthBackfill = .offerHealthBackfill(rideCount: count)
                return .none

            case .healthBackfill(.presented(let answer)):
                setHealthBackfillAnswered(true, state)
                switch answer {
                case .addRides: return addDeferredRidesToHealth()
                case .notNow: return .none
                }

            case .healthBackfill(.dismiss):
                return .none

            case .deferredHealthRidesAdded:
                // An S15 open since before the unlock still shows its ride as not in Health (#667).
                var effects: [Effect<Action>] = []
                if state.rides.detail != nil {
                    effects.append(.send(.rides(.detail(.presented(.healthWorkoutsAdded)))))
                }
                for id in state.rides.path.ids where state.rides.path[id: id]?.rideID != nil {
                    effects.append(.send(.rides(.path(.element(id: id, action: .ride(.healthWorkoutsAdded))))))
                }
                for id in state.routes.path.ids where state.routes.path[id: id]?.rideID != nil {
                    effects.append(.send(.routes(.path(.element(id: id, action: .ride(.healthWorkoutsAdded))))))
                }
                return .merge(effects)

            case .settings(.delegate(.addDeferredRidesToHealth)):
                return addDeferredRidesToHealth()

            case .healthChoiceSaved(let id):
                state.savingHealthChoiceIDs.remove(id)
                return .none

            case let .rideAccessResolved(rideId, hasFullAccess):
                guard state.activeRide?.rideId == rideId else { return .none }
                let isUnlocked = state.entitlement == .unlocked
                state.activeRide?.hasFullAccess = hasFullAccess || isUnlocked
                return .none

            case .dashboardDismissed:
                state.isDashboardPresented = false
                return .none

            case .dashboardDismissalCompleted:
                guard let pendingRideSummary = state.pendingRideSummary else { return .none }
                state.pendingRideSummary = nil
                state.rideSummary = pendingRideSummary
                return .none

            case .summaryDismissalCompleted:
                state.isSummaryClosing = false
                // Still held only while Free. An intent can have put another ride up since: then its S10.
                guard !state.isRideOrSummaryUp else { return .none }
                return Self.releaseHeldSharedRoute(&state, isSummaryClosing: false)

            case .dashboardOpened:
                if state.activeRide != nil { state.isDashboardPresented = true }
                return .none

            case .intent(let command) where command.presents && !state.hasCheckedForResumableRide:
                // A cold launch mid-ride: decided now, Start Ride would open the sheet over a ride
                // about to be resumed, and a Spotlight result would close the dashboard's cover
                // while it is still coming up, which UIKit ignores (#697).
                state.heldLaunchIntent = command
                return .none

            case .intent(.startRide(let routeID)):
                guard let routeID else { return startRideFromIntent(&state, route: nil) }
                state.isStartRideArriving = true
                return .run { [persistenceClient] send in
                    // The name as the library has it now, not as Siri resolved it.
                    let route: RouteReference?
                    do {
                        route = try await persistenceClient.fetchRouteSummary(routeID)?.reference
                    } catch {
                        logger.error("Start Ride couldn't read its route: \(error.localizedDescription, privacy: .public)")
                        route = nil
                    }
                    await send(.intentStartRouteResolved(route))
                }

            case .intentStartRouteResolved(let route):
                return startRideFromIntent(&state, route: route)

            case .intent(.openStartSheet):
                state.isStartRideArriving = false
                // A press names no route, so a sheet already up keeps the one the rider chose.
                guard state.activeRide != nil || state.startSheet == nil else { return .none }
                return startRideFromIntent(&state, route: nil)

            case .intent(.routeLibraryChanged):
                // A list not yet read reads the new route when it first appears, and a background
                // launch shouldn't start the surface lookups a read sets off.
                guard state.routes.hasLoaded else { return .none }
                return .merge(
                    .send(.routes(.reloadRoutes)),
                    // Its thumbnail, as Routes' own import renders one (#273): a re-read draws
                    // none, so the new row would sit on the placeholder until the next launch.
                    .run { send in
                        if await RouteMapThumbnail.backfill() > 0 {
                            await send(.routes(.mapThumbnailsCaptured))
                        }
                    }
                )

            case .intent(.openRide(let id)):
                // Before onboarding there is nothing to open, and the tabs aren't up yet.
                guard state.preferences.hasCompletedOnboarding else { return .none }
                return .run { [persistenceClient] send in
                    let ride: RideListSummary?
                    do {
                        ride = try await persistenceClient.fetchRideSummary(id)
                    } catch {
                        logger.error("Open Ride couldn't read its ride: \(error.localizedDescription, privacy: .public)")
                        ride = nil
                    }
                    await send(.intentOpenRideResolved(ride))
                }

            case .intentOpenRideResolved(let ride):
                // Gone since Spotlight indexed it: the app opens where it was.
                guard let ride else { return .none }
                Self.revealTab(.rides, &state)
                // Sent, not written here: only the tab's `.ifLet` can cancel the reads of the S15
                // this replaces, and it runs on the tab's actions alone (#747). A `.send` is reduced
                // before any read can answer.
                return .send(.rides(.open(ride)))

            case .intent(.openRoute(let id)):
                guard state.preferences.hasCompletedOnboarding else { return .none }
                return .run { [persistenceClient] send in
                    let route: RouteSummary?
                    do {
                        route = try await persistenceClient.fetchRouteSummary(id)
                    } catch {
                        logger.error("Open Route couldn't read its route: \(error.localizedDescription, privacy: .public)")
                        route = nil
                    }
                    await send(.intentOpenRouteResolved(route))
                }

            case .intentOpenRouteResolved(let route):
                guard let route else { return .none }
                Self.revealTab(.routes, &state)
                // Sent, as Open Ride's is: the S20 it replaces has its reads cancelled (#747).
                return .send(.routes(.open(route)))

            case .intent(let command):
                // Each command sends what the same tap sends, so an intent can't behave
                // differently from the screen (PRD §8.11).
                // `ifLet` flags an action sent to a ride that isn't there, so each needs one.
                guard let recordingState = state.activeRide?.recordingState else { return .none }
                switch command {
                case .pauseRide:
                    return .send(.activeRide(.pauseTapped))
                case .resumeRide:
                    return .send(.activeRide(.resumeTapped))
                case .toggleRidePause:
                    switch recordingState {
                    case .active: return .send(.activeRide(.pauseTapped))
                    case .paused: return .send(.activeRide(.resumeTapped))
                    case .idle, .ended: return .none
                    }
                case .startRide, .openStartSheet, .routeLibraryChanged, .openRide, .openRoute:
                    return .none  // Handled above: they need no ride.
                case .endRide:
                    // On the dashboard's Finish alert, where the rider finishes or cancels (PRD
                    // §8.11). Finishing there is the dashboard's own Finish, slide-away close and
                    // S10 included (#365).
                    //
                    // Not over one of the dashboard's own sheets: the alert can't show over one, so
                    // the ride would pause behind an alert nobody sees. The rider can't reach
                    // Finish from there either (#691). Only while the dashboard is up: a minimized
                    // one has no sheet on screen, whatever its flags kept, and the Finish alert
                    // clears the flags it can.
                    guard !(state.isDashboardPresented && state.activeRide?.isShowingSheet == true),
                          Self.openDashboardFromOutside(&state)
                    else { return .none }
                    return .send(.activeRide(.endRequested))
                }

            case .activeRide(.delegate(.finished(let rideEnd))):
                // S10's Sync To locks by what the ride had, not what the app has now (#793).
                let hasFullAccess = state.activeRide?.hasFullAccess ?? state.entitlement.hasFullAccess
                state.activeRide = nil
                state.isDashboardPresented = false
                // No ride now, so the next pairing scan to close drops what it connected — a
                // Sensors list opened mid-ride, say (#585). `RideEnd.releaseDevices` drops the
                // ride's own connections.
                let endRide = Self.setRideActive(false, bleCSCClient, variaRadarClient)
                // S10 for the ride just ended (#249). It loads once the save below answers, and
                // rises once the dashboard has slid away (#365).
                state.pendingRideSummary = RideSummaryFeature.State(rideId: rideEnd.rideId)
                state.pendingRideSummary?.hasFullAccess = hasFullAccess
                // This reducer's effects, not the ride's: `ifLet` cancels the ride's as it is torn
                // down above, and the save must outlive it. Its answer is announced, so nothing
                // waiting on it polls the store it is writing to (#725).
                return .merge(
                    endRide,
                    .run { send in
                        let finalized = await RideEnd.save(rideEnd)
                        await send(.rideFinalized(rideEnd.rideId, finalized: finalized))
                        guard finalized else { return }
                        // The finish stats (#460): a ride whose live state didn't cover all of it
                        // was just left owed them, and a launch that resumed this ride skipped the
                        // launch backfill. After the announcement, so S10 and S14 don't wait on it:
                        // S10 reads again until they land (#650). Not the Apple Health workout:
                        // S10's Sync To decides that, and closing it writes it (#631). The map
                        // thumbnail (#177) is the Rides tab's, on `.rideFinalized` (#248).
                        await RideFinishStats.backfill()
                    },
                    .run { _ in await RideEnd.releaseDevices() }
                )

            case let .rideFinalized(id, finalized):
                var effects: [Effect<Action>] = []
                // The Rides tab only loads on its own `.task`, which fires once when it first
                // mounts, not when a ride finishes under it. Only a finalized ride is listed.
                if finalized {
                    effects.append(.send(.rides(.rideFinalized(id))))
                }
                // S10 loads once the save has answered: still waiting on the dashboard to slide
                // away, it reads this when it appears.
                if state.pendingRideSummary?.rideId == id {
                    state.pendingRideSummary?.finalized = finalized
                }
                if state.rideSummary?.rideId == id {
                    effects.append(.send(.rideSummary(.presented(.rideFinalized(finalized)))))
                }
                if let close = state.heldSummaryCloses.removeValue(forKey: id) {
                    effects.append(closeRideSummary(id, close, finalized: finalized))
                }
                return .merge(effects)

            case .finishedRideSaved:
                return Self.refreshShownRoute(state)

            case .rideSummary(.dismiss):
                // Finish Ride lands here, with the child's state still present — TCA runs this
                // reducer before it nils it. Nothing else does: S10 can't be swiped away (#670), and
                // Delete nils it directly (below). The rename, the
                // notes (#645) and Sync To (#631) are done from here rather than from the child,
                // whose effects are cancelled as it is dismissed. So is everything they start:
                // closing S10 never cancels an upload.
                guard let summary = state.rideSummary else { return .none }
                let id = summary.rideId
                let choices = summary.syncChoices
                let close = SummaryClose(
                    title: summary.titleToSave,
                    notes: summary.notesToSave,
                    // Locked, it keeps the remembered choice, as the finalize did: the ride is
                    // deferred, to offer once unlocked (#793).
                    healthWorkout: RideHealthWorkout.status(
                        isChosen: choices[.appleHealth] ?? summary.preferences.isSyncChosen(.appleHealth),
                        hasFullAccess: summary.hasFullAccess
                    ),
                    sendsToStrava: summary.sendsToStrava
                )
                state.isSummaryClosing = true
                // Remembered for the next ride at once, before the ride's finalize can land and
                // read Apple Health's (`RideEnd.save`). A service S10 didn't offer keeps its own.
                summary.$preferences.withLock {
                    $0.syncDestinationDefaults.merge(choices) { _, chosen in chosen }
                }
                state.savingHealthChoiceIDs.insert(id)
                // A route shared during the ride or on S10 opens now (#678).
                let held = Self.releaseHeldSharedRoute(&state)
                // S10 can close before the ride's save answers. Its close then waits for
                // `.rideFinalized` (#725).
                guard let finalized = summary.finalized else {
                    state.heldSummaryCloses[id] = close
                    return held
                }
                return .merge(held, closeRideSummary(id, close, finalized: finalized))

            case .rideSummary(.presented(.delegate(.serviceConnected))):
                // A Reconnect from Sync To (#631) sends what was waiting on Strava, as S12.1's does.
                return .send(.syncQueue(.resume))

            case .rideSummary(.presented(.delegate(.deleteRide))):
                // A plain nil rather than `.dismiss`, so the rename above never runs for a ride
                // being deleted. Deleted through the Rides tab, which drops its row at once (#452).
                guard let id = state.rideSummary?.rideId else { return .none }
                state.rideSummary = nil
                state.isSummaryClosing = true
                // Now, not when the action below lands: the Health offer (#793) would count the ride.
                state.rides.deletingRideIds.insert(id)
                return .merge(.send(.rides(.deleteRecordedRide(id))), Self.releaseHeldSharedRoute(&state))

            case .rideSummary:
                return .none

            case .resumableRideFetched(let summary):
                // S05.1 writes a new ride's row before `activeRide` exists (#344), so a start
                // can be mid-write when this lands. If the fetch found that very row, it is
                // the ride being started, not one a kill left behind: leave it to the sheet.
                // The start can also have landed first, the fetch having read the row once it
                // was written: then it is the ride under way, and closing it out would end it.
                let startingRideId = state.startSheet?.pendingRideId
                if summary.rideId == startingRideId || summary.rideId == state.activeRide?.rideId {
                    return .none
                }
                // The rider already ended this ride and only its finalize write failed (#188).
                // Read once for both close-outs below.
                let pendingEnd = rideEndIntentClient.load(summary.rideId)
                // `.task`'s two effects race: the rider can start a brand-new ride
                // through the normal start-sheet flow before this async fetch
                // resolves. Don't clobber that ride — but the orphaned one still
                // needs to be closed out, or it stays a phantom non-`.ended` row
                // forever (invisible in RidesView, never exported) (#175 review).
                // A start still mid-write counts: resuming here would close the sheet and
                // strand its row (#344).
                guard state.activeRide == nil, startingRideId == nil else {
                    return .run { [persistenceClient, rideEndIntentClient, date] send in
                        // One the rider had ended keeps its end and its export (#357): closed with
                        // nil, the export is unreferenced and the launch sweep deletes it (#346).
                        // Its end is when the rider stopped, so it's owed its Apple Health workout
                        // when the remembered Sync To choice says so, as on the main close-out
                        // path (#584, #631).
                        if let pendingEnd {
                            try? await Self.finalizeEndedRide(
                                pendingEnd, summary, persistenceClient, rideEndIntentClient
                            )
                        } else {
                            // No workout (#277): without a marker its end is the relaunch, not when
                            // the rider stopped, so a workout would span every hour between the two.
                            // Never owed in the same write: the new ride's S10 closing can read the
                            // owed list at any moment (#606, #631).
                            try? await persistenceClient.finalizeRideWithoutWorkout(
                                summary.rideId, date.now, summary
                            )
                        }
                        await send(.rides(.reloadRides))
                        await Self.backfillFinishedRides(send: send)
                    }
                }

                // The rider already ended this ride and only its finalize write failed,
                // so it is resumable purely because `endedAt` never got set. Close it
                // out instead of resuming a ride that is over (#188) — otherwise the
                // recorder restarts and sensors reconnect on a finished ride.
                if let pendingEnd {
                    return .run { [persistenceClient, rideEndIntentClient] send in
                        do {
                            try await Self.finalizeEndedRide(
                                pendingEnd, summary, persistenceClient, rideEndIntentClient
                            )
                            await send(.rides(.reloadRides))
                            await Self.backfillFinishedRides(send: send)
                        } catch {
                            // Logged in RidePersistenceActor. The marker stays so the
                            // next launch tries again rather than resuming the ride.
                        }
                    }
                }

                // The rider can have S05.1 open when this lands — the fetch races the UI —
                // and a sheet offering to start a ride they are already on is not a state
                // to leave them in: tapping its Start Ride would replace the resumed ride
                // without finalizing it, orphaning that Ride row forever (#231). Nil'ing
                // the sheet here is what makes the two unrepresentable together: the
                // start-ride delegate is only ever emitted from inside the child, so an
                // absent sheet cannot produce one. The delegate case guards on
                // `activeRide` as well, because that is a property of where the action
                // originates rather than something the framework enforces.
                //
                // Read before the nil, and only released if a sheet was actually up:
                // releasing unconditionally would drive the refcount below zero on the
                // ordinary launch path, where no sheet ever took a scan. The ride flag is
                // set either way, before any release (#585).
                let releasingStartSheetScan = state.startSheet != nil
                state.startSheet = nil
                Self.presentActiveRide(ActiveRideFeature.State(resuming: summary), in: &state)
                // A Spotlight result the app was launched with shows its screen, and the ride
                // resumes in the accessory, where `revealTab` would leave it. Never put up the
                // cover here for that to close a moment later, mid-animation (#697).
                if state.heldLaunchIntent?.revealsTab == true { state.isDashboardPresented = false }
                return .merge(
                    Self.handOffToRide(
                        releasingStartSheetScan: releasingStartSheetScan,
                        bleCSCClient, variaRadarClient, bleHRClient
                    ),
                    .send(.activeRide(.task)),
                    // Decided at the ride's own start, not now: a trial that ran out while the app
                    // was gone doesn't take a feature from the ride it was on (Monetization.md §3).
                    .run { [entitlements, persistenceClient, guess = state.entitlement.hasFullAccess] send in
                        guard let startedAt = try? await persistenceClient.fetchRide(summary.rideId).startedAt
                        else { return }
                        // The first ride can be killed before its start was recorded: the client can
                        // wait on the App Store. Does nothing when the trial has a start.
                        await entitlements.recordFirstRide(startedAt)
                        await Self.resolveRideAccess(
                            rideId: summary.rideId, startedAt: startedAt, guess: guess, entitlements, send
                        )
                    }
                )

            case .resumableRideCheckFinished(let foundResumableRide):
                state.hasCheckedForResumableRide = true
                let held = state.heldLaunchIntent
                state.heldLaunchIntent = nil
                state.isStartRideArriving = held?.startsRide == true
                var replay: Effect<Action> = held.map { .send(.intent($0)) } ?? .none
                // A Strava route shared while Free waited for this answer (#667). Received afresh,
                // asking again what the rider has. A resumed ride keeps holding it until its S10 closes.
                var opensSharedRoute = false
                if !state.isRideOrSummaryUp, let stravaRouteID = state.heldSharedStravaRouteID {
                    state.heldSharedStravaRouteID = nil
                    opensSharedRoute = true
                    let route = SharedRoute(stravaRouteID: stravaRouteID, sharedAt: date.now)
                    replay = .merge(replay, .run { [entitlements] send in
                        await send(.sharedRouteReceived(route, hasFullAccess: entitlements.state().hasFullAccess))
                    })
                }
                // A ride resumed or closed out runs the backfills itself once its finalize lands, so
                // the two never race over the same ride.
                guard !foundResumableRide else { return replay }
                // Asks only for HealthKit types the rider hasn't been asked about yet (a no-op
                // otherwise): an install onboarded before a type was added is prompted here, since
                // S01 won't run again (#250). A fresh install is asked by S01 instead. Only when
                // nothing is about to be presented: the system sheet is refused, silently and leaving
                // the request pending, when it lands during a presentation. A launch with a ride
                // to resume, a command to carry out or a Strava alert left unanswered asks at the next
                // launch instead.
                let showsStravaAlert = state.isStravaReconnectDue && state.preferences.stravaAccount == nil
                let asksForHealth = held == nil && !opensSharedRoute && !showsStravaAlert
                    && state.preferences.hasCompletedOnboarding
                return .merge(
                    replay,
                    .run { [healthKitClient, entitlements, hasSeenTrialEnded = state.preferences.hasSeenTrialEnded] send in
                        // Asked, not read from `entitlement`: that's a trial until the first answer, and the
                        // day-29 sheet would come up under the system's (#789).
                        if asksForHealth {
                            let entitlement = await entitlements.state()
                            if hasSeenTrialEnded || entitlement != .free {
                                try? await healthKitClient.requestAuthorization()
                            }
                        }
                        // Retries any thumbnail a past Finish failed to capture (#177), and any Apple
                        // Health workout that didn't land (#277). After the request, so a workout
                        // of a type just granted lands now.
                        await Self.backfillFinishedRides(send: send)
                    }
                )

            case .scenePhaseChanged(let phase):
                let isActive = phase == .active
                state.isForeground = isActive
                // A S12 dim preview cut off by leaving the app gives the rider's brightness back (#471).
                // A ride writes its buffered track points: a swipe-kill from the app switcher
                // goes no further than `.inactive` (#505).
                guard isActive else {
                    // Only at `.background`: Notification Centre, the app switcher and an incoming
                    // call pass through `.inactive` and straight back, and would otherwise restart
                    // every scan on the way (#418).
                    let pairingScans = phase == .background ? setPairingScansSuspended(true) : .none
                    let leaving = Effect<Action>.merge(.send(.settings(.dimPreviewEnded)), pairingScans)
                    guard state.activeRide != nil else { return leaving }
                    return .merge(leaving, .send(.activeRide(.trackRecorder(.appResignedActive))))
                }
                // S12 rereads the system's Live Activities setting, which the rider may just have
                // changed in iOS Settings (#313). Whatever screen holds a pairing scan gets it back,
                // and shows live sensor status again (#418) — a no-op unless returning from
                // `.background`. Not under the dashboard, which covers it (#800).
                // Uploads a quit or an outage left waiting carry on (#630). Also how the queue
                // resumes at launch: this runs for the launch's first `.active`, and not from `.task`,
                // whose `finish()` would cancel a long upload with it.
                // The Rides list's date groups follow a new day (#813).
                // Strava data past seven days is deleted, at launch and each return (PRD §8.12).
                // A route shared to Acme Ride opens (#678), or is dropped over onboarding
                // (`sharedRouteReceived`).
                let settings = Effect<Action>.merge(
                    .send(.settings(.appBecameActive)),
                    .send(.rides(.appBecameActive)),
                    setPairingScansSuspended(state.isDashboardPresented),
                    state.preferences.canUploadToStrava ? .send(.syncQueue(.resume)) : .none,
                    purgeExpiredStravaData(),
                    takeSharedRoute()
                )
                // ActivityKit refuses a request from the background, so a ride that started or
                // resumed there gets its Live Activity now (#308). The ride decides whether it needs one.
                guard state.activeRide != nil else { return settings }
                return .merge(settings, .send(.activeRide(.liveActivity(.appBecameActive))))

            case .screenVisibilityChanged(let isVisible):
                // The ride checks the route ahead for rain only while its banner can be seen (#152).
                state.activeRide?.isDashboardVisible = isVisible
                guard isVisible else {
                    // Everything the app took from the system goes back here, in one
                    // place: the idle timer, the pending timer, and the backlight.
                    return .merge(
                        .run { [screenClient] _ in await screenClient.setIdleTimerDisabled(false) },
                        .cancel(id: CancelID.dimTimer),
                        wake(&state)
                    )
                }
                return .merge(
                    .run { [screenClient] _ in await screenClient.setIdleTimerDisabled(true) },
                    armDimTimer(state)
                )

            case .touchBegan:
                state.isTouchDown = true
                guard state.isDashboardVisible else { return .none }
                // Cancels a dim at any stage, the backlight read included.
                return .cancel(id: CancelID.dimTimer)

            case .touchEnded:
                state.isTouchDown = false
                guard state.isDashboardVisible else { return .none }
                // While dimmed, the blocker window keeps touches from reaching the app
                // window, so a dimmed touch arrives here only if the blocker failed to
                // appear. Waking then means no dim is ever left that a touch can't end.
                let restoreAfterTouch = wake(&state)
                return .merge(restoreAfterTouch, armDimTimer(state))

            case .wakeTapped:
                guard state.isDashboardVisible else { return .none }
                // Sequenced, not inlined into `.merge`: `wake` takes `state` inout, so
                // reading it again in the same call would overlap that access.
                let restore = wake(&state)
                return .merge(restore, armDimTimer(state))

            case .dimTimerFired:
                guard state.isDashboardVisible, !state.isDimmed else { return .none }
                // Reading the backlight is async, so the dim commits in the *next*
                // action rather than here. That keeps `isDimmed` and
                // `preDimBrightness` inseparable — a dim that is on with nothing to
                // restore to is exactly the state that would strand the rider's phone
                // at 10% brightness.
                //
                // Under the timer's ID, so a touch landing mid-read cancels the dim
                // outright (#333): a cancelled effect's `send` is dropped.
                return .run { [screenClient] send in
                    await send(.preDimBrightnessCaptured(screenClient.brightness()))
                }
                .cancellable(id: CancelID.dimTimer)

            case .preDimBrightnessCaptured(let level):
                // Re-checked, not assumed: the rider may have backgrounded the app or
                // minimized the dashboard while the read was in flight.
                guard state.isDashboardVisible, !state.isDimmed else { return .none }
                state.isDimmed = true
                state.preDimBrightness = level
                let dimmed = state.preferences.dimmedBrightness(from: level)
                return .run { [screenClient] _ in await screenClient.setBrightness(dimmed) }

            case .onboarding(.delegate(.completed)):
                // The two preference writes happen inside `OnboardingFeature`, which owns
                // both fields; this only clears the presentation.
                state.onboarding = nil
                return .none

            // S20 sits on either tab's stack (#426), so Use Route arrives from both.
            case .routes(.delegate(.useRoute(let route))), .rides(.delegate(.useRoute(let route))):
                return presentStartSheet(&state, route: route)

            case .routes(.delegate(.rideEdited)):
                return .send(.rides(.reloadRides))

            // Either tab's Reset button (#206). Disabled during a ride, and refused here too:
            // a reset replaces the stores the ride is writing to.
            case .rides(.delegate(.resetHistoryRequested)), .routes(.delegate(.resetHistoryRequested)):
                guard !state.isRideInProgress, state.storeStatus.isDegraded else { return .none }
                state.storeReset = .confirmReset(state.storeStatus)
                return .none

            case .storeReset(.presented(.confirm)):
                // Checked again: a ride can have started while the alert was up.
                guard !state.isRideInProgress else { return .none }
                return .run { [persistenceClient] send in
                    do {
                        await send(.storeResetFinished(.success(try await persistenceClient.resetUnavailableStores())))
                    } catch {
                        logger.error("store reset failed: \(error.localizedDescription, privacy: .public)")
                        await send(.storeResetFinished(.failure(PersistenceFailure())))
                    }
                }

            case .storeReset(.dismiss):
                return .none

            case .storeResetFinished(.success(let reset)):
                state.$storeStatus.withLock { $0 = reset.status }
                state.storeReset = .resetFinished(reset)
                return .merge(.send(.rides(.reloadRides)), .send(.routes(.reloadRoutes)))

            case .storeResetFinished(.failure):
                // A reset can fail part-way: history moved aside and reopened, then the track
                // store's move threw. What it did stands, so the screens follow the stores as
                // they are now, not as they were before it.
                let storeStatus = persistenceClient.storeStatus()
                let isUnchanged = storeStatus == state.storeStatus
                state.$storeStatus.withLock { $0 = storeStatus }
                state.storeReset = .resetFailed(nothingChanged: isUnchanged)
                return isUnchanged ? .none : .merge(.send(.rides(.reloadRides)), .send(.routes(.reloadRoutes)))

            case .settings(.delegate(.liveActivityToggled)):
                // A ride already running follows S12's toggle now, not from the next ride (#313).
                guard state.activeRide != nil else { return .none }
                return .send(.activeRide(.liveActivity(.preferenceChanged)))

            // S15's Synced To row, on either tab's stack, S14's Sync swipe, and S12.1's Retry (#632).
            // The queue's `inFlight` makes a second tap while the first is running a no-op.
            case .rides(.delegate(.uploadToStrava(let id))), .routes(.delegate(.uploadToStrava(let id))),
                 .settings(.delegate(.uploadToStrava(let id))):
                return .send(.syncQueue(.enqueue(rideId: id)))

            // S15's grey Apple Health capsule (#632): owed, then written as S10's close writes it.
            // A failed write stays owed and is retried at the next launch or S10 close (#277).
            case .rides(.delegate(.addToAppleHealth(let id))), .routes(.delegate(.addToAppleHealth(let id))):
                return .run { [persistenceClient] send in
                    do {
                        try await persistenceClient.setHealthWorkoutStatus(id, .owed)
                    } catch {
                        // Logged in RidePersistenceActor.
                        await send(.healthChoiceSaved(id))
                        return
                    }
                    await send(.healthChoiceSaved(id))
                    await RideHealthWorkout.backfill()
                }

            case .settings(.delegate(.stravaConnected)):
                // A connect, or a Reconnect that granted the upload scope, sends what was waiting on
                // it (#630); `resume` holds without the scope. Uploads waiting on Strava stay pending
                // until then (PRD §8.12). S10's Sync To Reconnect does the same (#631).
                return .send(.syncQueue(.resume))

            // A shared route waiting on S12.1 opens once its sign-in has finished connected and
            // S12.1 has nothing more to say (#678). A sign-in missing a permission raises #669's
            // alert first: the route waits for it, and opens when the rider closes it, or after
            // its Sign In Again finishes. Opening at once would leave the alert on a hidden tab.
            case .settings(.path(.element(id: let id, action: .stravaAccount(.connectFinished)))),
                 .settings(.path(.element(id: let id, action: .stravaAccount(.alert(.dismiss))))):
                guard let routeID = state.pendingSharedStravaRouteID,
                      state.preferences.stravaAccount != nil,
                      state.settings.path[id: id, case: \.stravaAccount]?.alert == nil
                else { return .none }
                return Self.openSharedRoute(routeID, in: &state)

            case .settings(.path(.popFrom)):
                // Left S12.1 without connecting: the shared route doesn't open later (#678).
                Self.dropPendingSharedRoute(&state)
                return .none

            case .rides, .routes, .settings, .syncQueue, .activeRide, .onboarding, .stravaReconnect,
                 .trialEnded, .trialEndedDismissalCompleted:
                return .none
            }
        }
        .ifLet(\.activeRide, action: \.activeRide) {
            ActiveRideFeature()
        }
        .ifLet(\.$startSheet, action: \.startSheet) {
            StartSheetFeature()
        }
        .ifLet(\.$rideSummary, action: \.rideSummary) {
            RideSummaryFeature()
        }
        .ifLet(\.$storeReset, action: \.storeReset)
        .ifLet(\.onboarding, action: \.onboarding) {
            OnboardingFeature()
        }
        // A Finish alert raised with the dashboard minimized, as auto-end does with no rider at the
        // screen, opens the dashboard (#711). Left down, the alert would be set with nothing on
        // screen, and the ride paused behind it: auto-resume waits for it to close (#686). Inside
        // `isDashboardVisible`'s, so screen ownership sees the dashboard it opens.
        .onChange(of: \.isFinishAlertRaised) { _, isRaised in
            Reduce { state, _ in
                if isRaised { Self.openDashboardFromOutside(&state) }
                return .none
            }
        }
        // A pairing scan is for a screen the rider can see (#418), and the dashboard covers it: a ride
        // started with the Sensors list open leaves the list up beneath (#800), and its sweep would
        // restart the scan for the whole ride.
        .onChange(of: \.isDashboardPresented) { _, isPresented in
            Reduce { state, _ in
                setPairingScansSuspended(isPresented || !state.isForeground)
            }
        }
        // The inputs to `isDashboardVisible` change from several places, but the
        // derived value flips rarely — so screen ownership is forwarded on the
        // transition rather than recomputed at every call site. Placed after both
        // `.ifLet`s (#102): `recordingState` is mutated inside `ActiveRideFeature`,
        // so `.onChange` has to wrap that reducer too, or a pause/resume/end
        // reaching the child via `.ifLet` would go unobserved here.
        .onChange(of: \.isDashboardVisible) { _, isVisible in
            Reduce { _, _ in
                .send(.screenVisibilityChanged(isVisible))
            }
        }

        // When the dashboard can't open for the Finish alert, auto-end waits instead
        // (`ActiveRideFeature.autoEndTriggered`, #711). Last, and kept in step rather than
        // `.onChange`d: the tabs' `Scope`s above are outside the chain an `.onChange` wraps, so a
        // tab's sheet closing would go unseen there.
        Reduce { state, _ in
            let isBlocked = state.isFinishAlertBlocked
            if let wasBlocked = state.activeRide?.isFinishAlertBlocked, wasBlocked != isBlocked {
                state.activeRide?.isFinishAlertBlocked = isBlocked
            }
            return .none
        }

        // First of the three: the alerts can follow it once it has gone.
        offerTrialEnded
        // Before the Health offer, so with both due this one shows first.
        offerStravaReconnect
        offerHealthBackfill
    }

    /// The day-29 sheet (#789, UX.md §S24), once nothing is in its way: a ride, S10, the Start Sheet, a
    /// tab's sheet. Shown until the rider closes it, then never again. Last in `body`, as
    /// `offerHealthBackfill` is.
    ///
    /// Everything that closes it does so here, inside its own `.ifLet`, which then cancels its paywall's
    /// work: closed from the main `Reduce`, a purchase still finishing would answer to no sheet.
    private var offerTrialEnded: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .trialEnded(.dismiss):
                guard state.trialEnded != nil else { return .none }
                state.isTrialEndedClosing = true
                // An alert in a tab, such as a duplicate route's, makes SwiftUI close the sheet itself.
                // The rider hasn't closed it, so it comes back after.
                if !state.hasTabPresentation { setTrialEndedSeen() }
                return .none
            case .trialEndedDismissalCompleted:
                state.isTrialEndedClosing = false
                // Still due, it only gave way, to a Start Ride or a tab's alert: a shared route waits for
                // the ride's S10, or for the sheet to come back and close.
                guard !state.isTrialEndedDue, !state.isRideOrSummaryUp else { return .none }
                return Self.releaseHeldSharedRoute(&state, isSummaryClosing: false)
            default:
                break
            }
            if state.trialEnded != nil {
                // Unlocked, or a trial start iCloud delivered late (#806). Or a Start Ride from outside
                // the app, which wins: the sheet comes back after that ride.
                guard state.entitlement != .free || state.startSheet != nil else { return .none }
                if state.entitlement == .unlocked { setTrialEndedSeen() }
                state.trialEnded = nil
                state.isTrialEndedClosing = true
                return .none
            }
            guard state.isTrialEndedDue, state.canPresentRootAlert, !state.isSummaryClosing else { return .none }
            state.trialEnded = TrialEndedFeature.State()
            return .none
        }
        .ifLet(\.$trialEnded, action: \.trialEnded) { TrialEndedFeature() }
    }

    private func setTrialEndedSeen() {
        @Shared(.appPreferences) var preferences
        $preferences.withLock { $0.hasSeenTrialEnded = true }
    }

    /// Tells the rider a ride they sent is waiting on Strava, which refused the account, wherever
    /// they are by then. Reconnect, here or on S15's Synced To row, opens S12.1, whose connect sends
    /// what is waiting. Only once per lost connection: with the account flagged the queue stops
    /// trying, until the rider sends another ride. Due until answered, so a quit doesn't lose it.
    /// Last in `body`, as `offerHealthBackfill` is.
    private var offerStravaReconnect: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .syncQueue(.enqueue):
                // The rider just asked for this ride to go.
                if state.preferences.stravaAccount == nil { state.$isStravaReconnectDue.withLock { $0 = true } }
            case .syncQueue(.jobFinished(_, outcome: .waitingOnRider)):
                // Only when Strava dropped the account, which keeps its record: a rider who tapped
                // Disconnect mid-upload knows. Several rides refused together ask once.
                if state.settings.stravaNeedsReconnect { state.$isStravaReconnectDue.withLock { $0 = true } }
            case .syncQueue(.owedFetched(let owed)):
                // A waiting ride's retry, after another request (Strava's routes, say) was the one
                // refused: no job runs then to say so. The ride can have gone, or been deleted, before
                // its retry came, so only when one still waits.
                if state.settings.stravaNeedsReconnect, owed.contains(where: { $0.record.service == .strava }) {
                    state.$isStravaReconnectDue.withLock { $0 = true }
                }
            case .stravaReconnect(let answer):
                // Closed by SwiftUI for an alert in a tab, as the day-29 sheet can be: not answered, so it
                // stays due.
                if case .dismiss = answer, state.hasTabPresentation { return .none }
                state.$isStravaReconnectDue.withLock { $0 = false }
                // Closed here, for the paywall of a shared route that waited for the answer.
                state.stravaReconnect = nil
                switch answer {
                case .presented(.reconnect):
                    Self.openStravaAccount(&state)
                    // The same connect opens the route.
                    if let stravaRouteID = state.heldSharedStravaRouteID {
                        state.heldSharedStravaRouteID = nil
                        state.pendingSharedStravaRouteID = stravaRouteID
                    }
                case .presented(.dontSend):
                    // Off as if they had turned S10's capsule off, which they can't while it reconnects.
                    state.settings.$preferences.withLock { $0.syncDestinationDefaults[.service(.strava)] = false }
                    return .merge(
                        .send(.syncQueue(.dropWaiting)),
                        Self.releaseHeldSharedRoute(&state, isSummaryClosing: false)
                    )
                case .dismiss:
                    break
                }
                let sharedRoute = Self.releaseHeldSharedRoute(&state, isSummaryClosing: false)
                // Reconnected while it was up: the ride goes now, as below.
                guard state.preferences.stravaAccount != nil else { return sharedRoute }
                return .merge(sharedRoute, .send(.syncQueue(.resume)))
            case .rides(.delegate(.reconnectStrava)), .routes(.delegate(.reconnectStrava)):
                Self.openStravaAccount(&state)
            default:
                break
            }
            guard state.isStravaReconnectDue else { return .none }
            // Reconnected before it was answered. The ride goes now: S10 closed on a Reconnect still
            // finishing takes with it the action that resumes the queue.
            guard state.preferences.stravaAccount == nil else {
                state.$isStravaReconnectDue.withLock { $0 = false }
                state.stravaReconnect = nil
                return .send(.syncQueue(.resume))
            }
            guard state.canOfferStravaReconnect else { return .none }
            state.stravaReconnect = .rideNotSentToStrava
            return .none
        }
        .ifLet(\.$stravaReconnect, action: \.stravaReconnect)
    }

    /// The unlock's question about the rides finished while Free (#793), once whatever was in its
    /// way has closed: the paywall that sold the unlock, S10, a ride. Last in `body`, where a tab's
    /// sheet closing is seen. Its own property, alert included, or `body` is too long to
    /// type-check.
    private var offerHealthBackfill: some ReducerOf<Self> {
        Reduce { state, action in
            // S15's own delegate, not the tab's that follows it: S15 stops holding the question in
            // this action (#814).
            switch action {
            case .rides(.detail(.presented(.delegate(.addToAppleHealth(let id))))),
                 .rides(.path(.element(id: _, action: .ride(.delegate(.addToAppleHealth(let id)))))),
                 .routes(.path(.element(id: _, action: .ride(.delegate(.addToAppleHealth(let id)))))):
                state.savingHealthChoiceIDs.insert(id)
            default:
                break
            }
            guard state.isHealthBackfillOfferDue, state.canOfferHealthBackfill else { return .none }
            state.isHealthBackfillOfferDue = false
            return .run { [persistenceClient] send in
                // A failed count is logged in RidePersistenceActor, and asked again next launch.
                guard let count = try? await persistenceClient.countRidesDeferredHealthWorkout() else { return }
                await send(.healthBackfillCounted(count))
            }
        }
        .ifLet(\.$healthBackfill, action: \.healthBackfill)
    }

    /// Written only when it changes: every launch while Free would rewrite the preferences file.
    private func setHealthBackfillAnswered(_ hasAnswered: Bool, _ state: State) {
        guard state.preferences.hasAnsweredHealthBackfillOffer != hasAnswered else { return }
        @Shared(.appPreferences) var preferences
        $preferences.withLock { $0.hasAnsweredHealthBackfillOffer = hasAnswered }
    }

    /// Add Rides, from the unlock's alert or Settings' row (#793). The rides become owed, and the
    /// backfill writes them as it does any other. A failed save leaves them deferred, and the row up.
    private func addDeferredRidesToHealth() -> Effect<Action> {
        .run { [persistenceClient] send in
            do {
                try await persistenceClient.oweDeferredHealthWorkouts()
            } catch {
                return // Logged in RidePersistenceActor.
            }
            await send(.settings(.deferredHealthRidesCounted(0)))
            await RideHealthWorkout.backfill()
            await send(.deferredHealthRidesAdded)
        }
    }

    /// Puts a ride's dashboard on screen — shared by starting a brand-new ride
    /// and resuming one found on relaunch (#175), so a future addition to
    /// "present the ride dashboard" only has to be made once.
    ///
    /// The tabs beneath stay as the rider left them (#800): the dashboard covers them, and
    /// minimizing or finishing the ride returns to the same screen.
    private static func presentActiveRide(_ activeRide: ActiveRideFeature.State, in state: inout State) {
        state.activeRide = activeRide
        // A guess from the last known state, so the dashboard draws at once; `resolveRideAccess`
        // corrects it when the ride's start says otherwise.
        let hasFullAccess = state.entitlement.hasFullAccess
        state.activeRide?.hasFullAccess = hasFullAccess
        state.isDashboardPresented = true
        dropPendingSharedRoute(&state)
    }

    /// Decides what a ride has from its start (Monetization.md §3), and sends it when it differs from
    /// the guess `presentActiveRide` made: the guess is wrong only when a ride starts before the
    /// launch's first entitlement answer, or resumes after the trial ran out.
    private static func resolveRideAccess(
        rideId: UUID,
        startedAt: Date,
        guess: Bool,
        _ entitlements: EntitlementsClient,
        _ send: Send<Action>
    ) async {
        let hasFullAccess = await entitlements.fullAccessAtRideStart(startedAt)
        guard hasFullAccess != guess else { return }
        await send(.rideAccessResolved(rideId: rideId, hasFullAccess: hasFullAccess))
    }

    /// Opens the minimized dashboard for an intent, or for a Finish alert raised with it down, as
    /// auto-end does (#711). Either can arrive over a tab's sheet (#691).
    /// The sheet is closed first, as the cover can't present over it. A sheet holding the rider's
    /// unfinished work keeps the dashboard down instead. Returns whether the dashboard is up.
    @discardableResult
    private static func openDashboardFromOutside(_ state: inout State) -> Bool {
        // Already up: nothing in the tabs beneath it is in the way.
        if state.isDashboardPresented { return true }
        guard !state.hasUnfinishedTabPresentation else { return false }
        state.closeTabPresentations()
        state.isDashboardPresented = true
        return true
    }

    /// Presents S05.1. Shared by the toolbar's Start Ride and S20's "Use This Route" (#195), so
    /// the two ways in cannot drift apart.
    ///
    /// Holds a pairing scan open for as long as the sheet is up, so its sensor rows report
    /// something the rider can act on. `startScanning` belongs to the active ride and ride finish
    /// disconnects, so without this every row would sit at its last known state — in practice
    /// disconnected — until the rider had already pressed Start. The scan is refcounted and
    /// independent of the ride's (BLE.md §8), the clients connect only what the rider has paired
    /// (#97), and a connection made here survives the scan ending only into a ride, so the ride
    /// begins with its sensors already up: Start Ride flags the ride before the release, and Cancel
    /// drops what the sheet connected (`handOffToRide`, #585).
    ///
    /// Here rather than inside the sheet, for the same reason the launch push lives here: the
    /// sheet is a `@Presents` child, and every dismissal path clears `startSheet` *before* SwiftUI
    /// runs `onDisappear` — so a release sent from the sheet arrives at an absent destination and
    /// TCA drops it, leaking a reference on all three clients per open. Only the owner of the
    /// presentation sees both ends of the lifetime.
    ///
    /// Sequential, and in the same order as the launch push, so the whole lifecycle is assertable
    /// as one interleaved call log.
    ///
    /// `route` is what S20's "Use This Route" chose; from here the sheet holds it (#196).
    private func presentStartSheet(_ state: inout State, route: RouteReference? = nil) -> Effect<Action> {
        // Nothing opens the sheet while a ride records. Every entry point hides itself then —
        // the toolbar's Start Ride, S20's button, S19's row swipe — but the rule lives here,
        // at the one place they all funnel through, because presenting the sheet mid-ride
        // would offer to start a second ride over the first.
        //
        // And a second tap before the sheet covers the button — or Use This Route with it already
        // up — must not replace the sheet, losing its route, or take a scan the one dismissal
        // cannot release.
        //
        // Nor over S10, a pending S10, onboarding or the store reset's alert (#206). No button
        // reaches the sheet then, but Start Ride's intent can (#525): a sheet at S10's level never
        // shows over another presentation there, leaving `startSheet` set with nothing on screen and
        // the scan held. S10 isn't dismissed for it either, since its Finish Ride is what sends the
        // ride (#670); the app opens on what is already up.
        //
        // A tab's own sheet, alert or picker is closed instead, for the same reason: the sheet
        // can't show over it (#691). Not one holding the rider's unfinished work, which is refused
        // like S10. No button reaches the sheet with any of them up, so this only acts for an intent.
        // The Health offer (#793) gives way too, and is asked again after: refused for, an offer
        // set over something the store can't see, such as a share sheet, would block every start.
        // So does Strava's (it stays due until it's answered).
        guard state.activeRide == nil, state.startSheet == nil,
              state.rideSummary == nil, state.pendingRideSummary == nil, state.onboarding == nil,
              state.storeReset == nil, !state.hasUnfinishedTabPresentation
        else { return .none }
        state.closeTabPresentations()
        if state.healthBackfill != nil {
            state.healthBackfill = nil
            state.isHealthBackfillOfferDue = true
        }
        state.stravaReconnect = nil
        state.startSheet = StartSheetFeature.State(route: route)
        return .run { [bleCSCClient, variaRadarClient, bleHRClient] _ in
            await bleCSCClient.beginPairingScan()
            await variaRadarClient.beginPairingScan()
            await bleHRClient.beginPairingScan()
        }
    }

    /// Brings a tab forward for a Spotlight result (#529). A dashboard that is up is minimized to the
    /// accessory, as the rider's own swipe leaves it, and the ride keeps recording. Not when the
    /// swipe couldn't: over the Finish alert, one of the dashboard's sheets or edit mode, it stays
    /// up (#696). It, and anything else over the tabs (S10, the Start Sheet, a tab's own sheet),
    /// stays, and the pushed screen waits beneath it.
    private static func revealTab(_ tab: Tab, _ state: inout State) {
        if state.activeRide?.isMinimizable ?? true { state.isDashboardPresented = false }
        state.selectedTab = tab
    }

    /// Start Ride's intent, once its route is known (PRD §8.11, #525). Read here, after the lookup,
    /// so a ride or a sheet that appeared while it ran is what decides.
    ///
    /// - A ride in progress opens the dashboard, never the sheet.
    /// - A sheet writing its ride's row (#344) is left alone: the dashboard opens on its own.
    /// - A sheet already up takes the route, nil included: it ends up as the rider asked, and no
    ///   route (or one that no longer exists) is a free ride.
    /// - A rider who hasn't finished onboarding gets no sheet: the app opens on onboarding.
    /// - Otherwise the sheet opens through `presentStartSheet`, as Start Ride and Use Route do.
    private func startRideFromIntent(_ state: inout State, route: RouteReference?) -> Effect<Action> {
        state.isStartRideArriving = false
        if state.activeRide != nil {
            Self.openDashboardFromOutside(&state)
            return .none
        }
        if let startSheet = state.startSheet {
            guard !startSheet.isStarting else { return .none }
            return .send(.startSheet(.presented(.routeRequested(route))))
        }
        // The preference, not `onboarding`: the scene's `.task` puts onboarding up, and the launch
        // this intent caused can reach here first (#105).
        guard state.preferences.hasCompletedOnboarding else { return .none }
        return presentStartSheet(&state, route: route)
    }

    /// Balance the scan `presentStartSheet` took. Shared by the two paths the sheet
    /// can leave by, so neither can drift from the other.
    private static func endStartSheetScan(
        _ bleCSCClient: BLECSCClient,
        _ variaRadarClient: VariaRadarClient,
        _ bleHRClient: BLEHRClient
    ) -> Effect<Action> {
        .run { _ in
            await bleCSCClient.endPairingScan()
            await variaRadarClient.endPairingScan()
            await bleHRClient.endPairingScan()
        }
    }

    /// A ride is starting, new or resumed: tell the CSC and radar clients, then release the Start
    /// sheet's scan if it was up. Concatenated, not merged, because the last `endPairingScan`
    /// with no ride drops every connection (#585) — and the sheet's connections are the ones the
    /// ride starts with.
    private static func handOffToRide(
        releasingStartSheetScan: Bool,
        _ bleCSCClient: BLECSCClient,
        _ variaRadarClient: VariaRadarClient,
        _ bleHRClient: BLEHRClient
    ) -> Effect<Action> {
        .concatenate(
            setRideActive(true, bleCSCClient, variaRadarClient),
            releasingStartSheetScan
                ? endStartSheetScan(bleCSCClient, variaRadarClient, bleHRClient)
                : .none
        )
    }

    /// Tell the CSC and radar clients whether a ride is running (#585): set as one starts, cleared
    /// at Finish. HR has no such rule: it has no reconnect ladder to stop.
    private static func setRideActive(
        _ active: Bool,
        _ bleCSCClient: BLECSCClient,
        _ variaRadarClient: VariaRadarClient
    ) -> Effect<Action> {
        .run { _ in
            await bleCSCClient.setRideActive(active)
            await variaRadarClient.setRideActive(active)
        }
    }

    /// Pairing scans are for screens, and nobody sees a screen in the background (#418): a
    /// Start sheet or Sensors list left up as the rider pocketed the phone otherwise kept all
    /// three clients scanning, and the app awake, until they came back. Nor under the dashboard,
    /// which has no pairing screen of its own (#800).
    ///
    /// Suspended inside the clients rather than released by each holder: the refcount never
    /// moves, so every holder's begin/end pair — the Start sheet's here, the Sensors list's in
    /// `DeviceManagementFeature`, its 10 s sweep — stays balanced on every path, including a
    /// sheet dismissed or a ride started while backgrounded. A ride's own scan is not a pairing
    /// scan and is untouched (BLE.md §13.3).
    private func setPairingScansSuspended(_ suspended: Bool) -> Effect<Action> {
        .run { [bleCSCClient, variaRadarClient, bleHRClient] _ in
            await bleCSCClient.setPairingScansSuspended(suspended)
            await variaRadarClient.setPairingScansSuspended(suspended)
            await bleHRClient.setPairingScansSuspended(suspended)
        }
    }

    /// The route the share extension left, if any (#678).
    private func takeSharedRoute() -> Effect<Action> {
        .run { [sharedRouteInbox, entitlements] send in
            guard let route = sharedRouteInbox.take() else { return }
            await send(.sharedRouteReceived(route, hasFullAccess: entitlements.state().hasFullAccess))
        }
    }

    /// A shared route the app can show now (#678): its S20, or S12.1 first when Strava isn't
    /// connected, with a reason; S12.1's connect then opens the route. While Free, the paywall on
    /// the Routes tab instead (#667), which opens the route if it unlocks.
    private static func receiveSharedRoute(
        _ stravaRouteID: String, hasFullAccess: Bool, in state: inout State
    ) -> Effect<Action> {
        guard hasFullAccess else {
            // The Start Sheet, the store reset's alert, or a sheet holding the rider's unfinished
            // work, is in the paywall's way. The route is dropped rather than close any of them.
            guard state.startSheet == nil, state.storeReset == nil, !state.hasUnfinishedTabPresentation
            else { return .none }
            // "Ride Not Sent to Strava" is too, and the route waits for its answer. Closing it for
            // the paywall isn't safe: at launch it can still be coming up, and the paywall would
            // never show. The day-29 sheet likewise (#789).
            guard state.stravaReconnect == nil, state.trialEnded == nil, !state.isTrialEndedClosing else {
                state.heldSharedStravaRouteID = stravaRouteID
                return .none
            }
            dropPendingSharedRoute(&state)
            state.closeTabPresentations()
            state.selectedTab = .routes
            // The list presents the paywall, and an S20 left open would cover it.
            state.routes.showList()
            state.routes.sharedStravaRouteIDAwaitingUnlock = stravaRouteID
            state.routes.paywall = PaywallFeature.State(feature: .services)
            return .none
        }
        guard state.preferences.stravaAccount != nil else {
            state.pendingSharedStravaRouteID = stravaRouteID
            state.selectedTab = .settings
            var account = AccountsFeature.State()
            account.connectReason = AccountsFeature.sharedRouteReason
            state.settings.path = StackState([.stravaAccount(account)])
            return .none
        }
        return openSharedRoute(stravaRouteID, in: &state)
    }

    /// The route held through a ride and its S10, now that S10 has closed (#678), or held until "Ride
    /// Not Sent to Strava" was answered. While Free it opens the paywall, a sheet that can't be
    /// counted on to show while S10's is still closing, so it waits for `summaryDismissalCompleted`
    /// (#667).
    private static func releaseHeldSharedRoute(_ state: inout State, isSummaryClosing: Bool = true) -> Effect<Action> {
        guard let stravaRouteID = state.heldSharedStravaRouteID,
              state.entitlement.hasFullAccess || !isSummaryClosing else { return .none }
        state.heldSharedStravaRouteID = nil
        return receiveSharedRoute(stravaRouteID, hasFullAccess: state.entitlement.hasFullAccess, in: &state)
    }

    /// S12.1, for a Reconnect. One already open for a shared route waiting on the same connect (#678)
    /// is kept, so that connect opens the route too.
    private static func openStravaAccount(_ state: inout State) {
        state.selectedTab = .settings
        guard state.pendingSharedStravaRouteID == nil || state.settings.path.isEmpty else { return }
        state.settings.path = StackState([.stravaAccount(AccountsFeature.State())])
    }

    /// S20 for a shared Strava route (#678), from the Routes tab's Strava list, so Back lands
    /// there. The Strava tab opens it as it would a row: a cached copy, or a fetch.
    private static func openSharedRoute(_ stravaRouteID: String, in state: inout State) -> Effect<Action> {
        state.pendingSharedStravaRouteID = nil
        state.selectedTab = .routes
        state.routes.showList()
        state.routes.source = .strava
        return .send(.routes(.strava(.openSharedRoute(stravaRouteID: stravaRouteID))))
    }

    /// The rider left S12.1 or its tab, or began a ride, without connecting (#678): the shared
    /// route won't open, and an S12.1 still on the Settings stack stops saying a connect opens it.
    private static func dropPendingSharedRoute(_ state: inout State) {
        guard state.pendingSharedStravaRouteID != nil else { return }
        state.pendingSharedStravaRouteID = nil
        for id in state.settings.path.ids {
            state.settings.path[id: id, case: \.stravaAccount]?.connectReason = nil
        }
    }

    /// Deletes Strava data seven days past its fetch (PRD §8.12, Strava API Policy §6.2). A failure
    /// only logs: reads skip expired data anyway, and the next `.active` tries again.
    private func purgeExpiredStravaData() -> Effect<Action> {
        let cutoff = date.now.addingTimeInterval(-StravaCachePolicy.maxAge)
        return .run { [persistenceClient] _ in
            do {
                try await persistenceClient.purgeStravaCaches(cutoff)
            } catch {
                logger.error("purging expired Strava data failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// What a finished ride is owed after its finalize: its thumbnail (#177), its Apple Health
    /// workout (#277) and its finish stats (#460). Covers rides closed out here, which never
    /// reached `ActiveRideFeature`'s Finish, and anything a past attempt failed to do. Tells the
    /// Rides tab when a thumbnail landed, so rows already on screen go back for their image (#248).
    ///
    /// Side by side: offline, the thumbnails wait on map tiles, and the others need none.
    private static func backfillFinishedRides(send: Send<Action>) async {
        async let workouts = RideHealthWorkout.backfill()
        async let finishStats = RideFinishStats.backfill()
        if await RideMapThumbnail.backfill() > 0 {
            await send(.rides(.mapThumbnailsCaptured))
        }
        _ = await (workouts, finishStats)
    }

    /// What S10's Finish Ride saves and sends (#631, #645), as the sheet closed.
    struct SummaryClose: Equatable, Sendable {
        let title: String?
        let notes: String?
        let healthWorkout: HealthWorkoutStatus
        let sendsToStrava: Bool
    }

    /// S10's close, once its ride's save has answered (#725). Only a finalized ride is sent
    /// anywhere. One that isn't is closed out at next launch, owed its workout as the choice just
    /// remembered says, and isn't uploaded.
    private func closeRideSummary(_ id: UUID, _ close: SummaryClose, finalized: Bool) -> Effect<Action> {
        .run { [persistenceClient] send in
            // After the finalize, whose GPX export names an unnamed ride (`RideEnd.titleForExport`):
            // a name saved before it can be overwritten by the default, or miss the file.
            // Saved whether or not the finalize landed.
            await Self.saveNameAndNotes(id, title: close.title, notes: close.notes, persistenceClient: persistenceClient, send: send)
            guard finalized else {
                await send(.healthChoiceSaved(id))
                return
            }
            await send(.finishedRideSaved)
            // After the name and notes: the upload reads them from the ride as it starts.
            if close.sendsToStrava {
                await send(.syncQueue(.enqueue(rideId: id)))
            }
            do {
                try await persistenceClient.setHealthWorkoutStatus(id, close.healthWorkout)
                await send(.healthChoiceSaved(id))
            } catch {
                // Logged in RidePersistenceActor. The ride stays as its finalize left it,
                // so it isn't written here against the rider's row.
                await send(.healthChoiceSaved(id))
                return
            }
            // Writes this ride's workout if it's owed one, and retries any older ride's
            // that failed (#277).
            await RideHealthWorkout.backfill()
        }
    }

    /// Reads the S20 on screen again, as its appearing does. The ride can have started from it, and it
    /// stays up under the dashboard and S10 (#800), so it never appears again to list the ride in its
    /// Previous Rides or fetch a new forecast. Any other S20 reads again when it next appears.
    private static func refreshShownRoute(_ state: State) -> Effect<Action> {
        switch state.selectedTab {
        case .rides:
            guard let id = state.rides.path.ids.last, state.rides.path[id: id]?.routeID != nil else { return .none }
            return .send(.rides(.path(.element(id: id, action: .route(.task)))))
        case .routes:
            if let id = state.routes.path.ids.last {
                guard state.routes.path[id: id]?.routeID != nil else { return .none }
                return .send(.routes(.path(.element(id: id, action: .route(.task)))))
            }
            guard state.routes.detail != nil else { return .none }
            return .send(.routes(.detail(.presented(.task))))
        case .settings:
            return .none
        }
    }

    /// S10's name and notes as the sheet closed (#645), when they changed. The notes first, as S15's
    /// Edit saves them: a rename must reach S14 and the GPX, so it goes last. Neither failure stops
    /// the other: the notes aren't in the GPX or on S14.
    private static func saveNameAndNotes(
        _ id: UUID, title: String?, notes: String?, persistenceClient: PersistenceClient, send: Send<Action>
    ) async {
        if let notes {
            // Logged in RidePersistenceActor. The ride keeps its old notes.
            try? await persistenceClient.updateRideNotes(id, notes)
        }
        guard let title else { return }
        do {
            try await persistenceClient.renameRide(id, title)
        } catch {
            // Logged in RidePersistenceActor. The ride keeps its old title.
            return
        }
        // S14 read the ride under its old name. Reloaded before the rewrite below, which reads
        // the whole track back, so the new name shows at once.
        await send(.rides(.reloadRides))
        // The GPX was written at ride end, under the old name (#286). A failed rewrite leaves
        // that file as it was; the rename stands either way.
        do {
            try await GPXExporter.rewrite(rideId: id)
        } catch {
            logger.error("Rewriting the GPX of renamed ride \(id, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Closes out a ride the rider had already ended (#188), with the end and the export its marker
    /// recorded, then drops the marker. Only once the write lands: a failed finalize keeps it, the
    /// one record of that end, for the next launch. And only this ride's: one started since can
    /// have ended and written its own in the meantime (#357, #583).
    ///
    /// With the totals Finish worked out, when the marker has them (#607). `checkpoint` is the
    /// row's own summary, as `fetchResumableRide` read it: the totals for a marker without any
    /// (written before #607, or with a summary that no longer reads), and the pass count either way.
    private static func finalizeEndedRide(
        _ pendingEnd: PendingRideEnd,
        _ checkpoint: RideSummaryUpdate,
        _ persistenceClient: PersistenceClient,
        _ rideEndIntentClient: RideEndIntentClient
    ) async throws {
        var summary = pendingEnd.summary ?? checkpoint
        // The checkpoint's count has the ride's saved passes counted in (#298). Finish's can trail
        // them: the dashboard counts a pass only once its write returns, and one still out at the
        // Finish lands after the ride is gone.
        if let savedPasses = checkpoint.vehiclePassCount {
            summary.vehiclePassCount = max(summary.vehiclePassCount ?? 0, savedPasses)
        }
        // S10 never closed for this ride, so its Apple Health choice is the remembered one (#631).
        @SharedReader(.appPreferences) var preferences
        try await persistenceClient.finalizeRide(
            pendingEnd.rideId, pendingEnd.endedAt, summary, pendingEnd.gpxFileURL,
            await RideHealthWorkout.status(
                rideId: pendingEnd.rideId, isChosen: preferences.isSyncChosen(.appleHealth)
            )
        )
        rideEndIntentClient.clear(pendingEnd.rideId)
    }

    /// Clears exports no ride references (#346). At launch, and only once the fetch has found no
    /// resumable ride: no ride is ending then, so every export is either named by a row or
    /// orphaned.
    ///
    /// Ride-end markers' files count as referenced too. Each names an export whose finalize
    /// failed, which a launch's close-out writes into the row (#188). Those rides are normally
    /// resumable and so never reach here; the markers are kept as a second guard.
    ///
    /// `@concurrent`: the launch effect that calls it is main-actor, and the sweep lists and
    /// removes files, one per ride ever recorded.
    @concurrent private static func sweepOrphanedRideExports() async {
        @Dependency(\.persistenceClient) var persistenceClient
        @Dependency(\.rideEndIntentClient) var rideEndIntentClient
        @Dependency(\.gpxDocumentsDirectory) var documentsDirectory
        await DocumentFolders.sweepOrphanedRideExports(documentsDirectory: documentsDirectory) {
            var names = try await persistenceClient.fetchRideGPXFileNames()
            for case let url? in rideEndIntentClient.loadAll().map(\.gpxFileURL) {
                names.insert(url.lastPathComponent)
            }
            return names
        }
    }

    /// Restores the rider's own brightness and clears the dim. A no-op when not
    /// dimmed, which is what lets every "the app no longer owns the screen" path call
    /// it unconditionally instead of each one re-deriving whether it needs to.
    private func wake(_ state: inout State) -> Effect<Action> {
        guard state.isDimmed, let restore = state.preDimBrightness else { return .none }
        state.isDimmed = false
        state.preDimBrightness = nil
        return .run { [screenClient] _ in await screenClient.setBrightness(restore) }
    }

    /// `cancelInFlight` is what makes restarting on every touch cheap — the previous
    /// countdown is torn down rather than racing the new one.
    ///
    /// Gated on the rider's Auto-dim preference (S12). The wake lock deliberately is
    /// not — turning auto-dim off means "stop dimming", not "let the phone sleep
    /// mid-ride".
    ///
    /// Not while a finger is down: the lift re-arms it (#333).
    private func armDimTimer(_ state: State) -> Effect<Action> {
        guard state.preferences.isAutoDimEnabled, !state.isTouchDown else { return .none }
        return .run { [clock] send in
            try await clock.sleep(for: .seconds(Self.dimAfterSeconds))
            await send(.dimTimerFired)
        }
        .cancellable(id: CancelID.dimTimer, cancelInFlight: true)
    }
}

private extension IntentCommand {
    /// Puts something on screen: the sheet, the dashboard or a pushed screen. A launch holds these
    /// until it knows whether a ride is in progress (#697). The ride controls need no holding: they
    /// refuse while the store has no ride (`RideControl`), so they never send before the answer.
    var presents: Bool {
        switch self {
        case .startRide, .openStartSheet, .openRide, .openRoute: true
        case .pauseRide, .resumeRide, .toggleRidePause, .endRide, .routeLibraryChanged: false
        }
    }

    /// Opens the Start Sheet, or the dashboard of a ride already going.
    var startsRide: Bool { presents && !revealsTab }

    /// A Spotlight result, which brings a tab forward (`revealTab`).
    var revealsTab: Bool {
        switch self {
        case .openRide, .openRoute: true
        case .startRide, .openStartSheet, .pauseRide, .resumeRide, .toggleRidePause, .endRide,
             .routeLibraryChanged: false
        }
    }
}
