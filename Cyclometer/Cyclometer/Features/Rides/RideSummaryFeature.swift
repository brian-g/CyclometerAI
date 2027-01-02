import ComposableArchitecture
import Foundation
import os

// Stream live: Console.app / Xcode console, filter subsystem "xyz.acmeapps.ride".
private let logger = Logger.cyclometer(.persistence)

/// S10 — Ride Summary: the ride that just ended, presented by `AppFeature` on Finish (#249).
///
/// Seeded with only the ride's id. It opens on the same action that starts the ride-end save
/// (`RideEnd.save`: flush → GPX → `finalizeRide`), so it reads nothing until `AppFeature`
/// announces that the save has answered (#725) — before it, the row holds the last checkpoint's
/// aggregates, up to 30 s stale, and the track is missing its final buffer.
///
/// An unnamed free ride's default name gains the place it started in once a reverse geocode
/// answers (#283), unless the rider has turned place names off in S12. The screen never waits
/// on it: the offline name shows first and is swapped only if the rider hasn't touched the field.
/// A failed lookup, or one still out when the sheet closes, leaves the offline name the ride was
/// given at ride end.
///
/// A ride whose live state didn't cover all of it is still owed its Ascent, Descent and Calories
/// when the finalize lands, until `RideFinishStats.backfill` stores them moments later (#650).
/// The Summary shows without them and reads again until they arrive; a backfill that fails
/// leaves them out, as S15 does until the next launch's backfill.
///
/// Sync To (#631) chooses where the ride goes: Apple Health and each connected service, each
/// starting at the rider's last choice for it. Nothing goes anywhere while the sheet is open.
///
/// While Free the capsules are locked (#793, Monetization.md §4): a tap opens the paywall, and
/// closing sends the ride nowhere. An unlock while the sheet is up turns them back into toggles.
///
/// The rename, the notes (#645) and the Sync To choices are saved by `AppFeature` on dismissal,
/// not here: a child's effects are cancelled as it is dismissed. The sheet can't be swiped away
/// (#670), so that dismissal is always Finish Ride. That is also where the workout is written and
/// the upload queued.
@Reducer
struct RideSummaryFeature {

    @ObservableState
    struct State: Equatable {
        /// Units follow the S12 picker.
        @Shared(.appPreferences) var preferences

        let rideId: UUID

        enum Load: Equatable {
            /// Waiting for the ride's finalize, then its reads.
            case waiting
            case loaded
            /// The finalize failed. `AppFeature` closes the ride out at next launch.
            case unavailable
        }
        var load: Load = .waiting
        /// The ride-end save's answer (#725): nil while it runs, then whether `finalizeRide` landed.
        /// Set by `AppFeature`, on this state while S10 waits for the dashboard to slide away,
        /// and by `.rideFinalized` once it is up.
        var finalized: Bool?
        /// `.task` has run. Loading starts on whichever comes second, it or the save's answer.
        var hasAppeared = false

        /// What the name field shows: the stored title, or `defaultTitle` for a ride without one.
        var title = ""
        /// The title as stored when the screen loaded: the default name, given at ride end (#286), or "" if that write failed.
        var persistedTitle = ""
        /// The name the ride gets when the rider doesn't give one. Nil until loaded.
        var defaultTitle: String?
        /// Whether the rider has focused or typed in the name field. Once they have, a late place
        /// name (#283) never replaces what the field shows, even when it still reads as the default.
        var isTitleTouched = false
        /// What the Notes field shows (#645), as S15's Edit sheet edits them.
        var notes = ""
        /// The notes as stored when the screen loaded: "" for a ride just finished, unless a
        /// stats read that failed left them unknown.
        var persistedNotes = ""

        var summary: RideListSummary?
        /// Nil until loaded, and nil for good if the read fails.
        var stats: RideStats?
        /// `stats` as the Summary and Route sections show them: an indoor ride leaves some out (#831).
        var shownStats: RideStats? { summary?.isIndoor == true ? stats?.indoor : stats }
        /// One polyline per stretch of riding (#263). Empty for a ride with no drawable track.
        var trackSegments: [[RouteCoordinate]] = []

        /// The ride has every feature (Monetization.md §3), as `ActiveRideFeature.State.hasFullAccess`
        /// left it: a ride begun in the trial finishes unlocked. Only ever raised, by an unlock.
        var hasFullAccess = true
        /// The paywall, from a locked Sync To capsule (#793).
        @Presents var paywall: PaywallFeature.State?
        /// The locked capsule that opened the paywall, turned on once an unlock has closed it (#814).
        var syncAwaitingUnlock: SyncDestination?
        /// The unsaved-track alert (#345), loaded while the paywall covered S10. Shown once it closes:
        /// the notice has no second chance.
        var alertHeldByPaywall: AlertState<Action.Alert>?

        /// Sync To's toggles the rider changed on this sheet (#631). A destination not in it is at
        /// the rider's last choice (`AppPreferences.isSyncChosen`).
        var syncToggles: [SyncDestination: Bool] = [:]
        /// A Reconnect's sign-in is showing, from a disconnected service's capsule.
        var isReconnecting = false

        /// The ride ended without part of its track (#345), the Delete confirmation (#452), or a
        /// Reconnect that failed (#631).
        @Presents var alert: AlertState<Action.Alert>?

        init(rideId: UUID) {
            self.rideId = rideId
        }

        var unitSystem: UnitSystem { preferences.preferredUnit }

        /// The sensors this ride flagged (#391), one per device, in pairing order. Read from
        /// `AppPreferences.sensorHealth`, where `ActiveRideFeature` saved each device's verdict at
        /// ride end — live, so nothing waits on `.task`.
        var flaggedSensors: [FlaggedSensor] {
            var flagged: [FlaggedSensor] = []
            for record in preferences.pairedSensors {
                guard let report = preferences.sensorHealth[record.peripheralID], report.rideId == rideId,
                      let warning = report.warning else { continue }
                if let index = flagged.firstIndex(where: { $0.id == record.peripheralID }) {
                    flagged[index].roles.append(record.role)
                } else {
                    flagged.append(FlaggedSensor(id: record.peripheralID, roles: [record.role],
                                                 name: record.displayName, warning: warning))
                }
            }
            return flagged
        }

        /// What dismissing should store, or nil when nothing changed. A field cleared to nothing
        /// means the default, never an empty title.
        var titleToSave: String? {
            let typed = title.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = typed.isEmpty ? (defaultTitle ?? "") : typed
            return name.isEmpty || name == persistedTitle ? nil : name
        }

        /// What dismissing should store as the notes, or nil when they didn't change. Trimmed as
        /// S15's Edit sheet trims them, so notes of only spaces are no notes.
        var notesToSave: String? {
            let typed = notes.trimmingCharacters(in: .whitespacesAndNewlines)
            return typed == persistedNotes ? nil : typed
        }

        /// Sync To's capsules: Apple Health, then every service with an account, connected or not
        /// (UX §S10). Live from the preferences, so a Reconnect shows as soon as it lands.
        var syncRows: [SyncRow] {
            let services = ExternalService.allCases.compactMap { service in
                preferences.connectedServices.first { $0.serviceType == service }.map {
                    (destination: SyncDestination.service(service), needsReconnect: $0.isDisconnected)
                }
            }
            return ([(destination: .appleHealth, needsReconnect: false)] + services).map {
                SyncRow(destination: $0.destination, isChosen: isSyncChosen($0.destination),
                        needsReconnect: $0.needsReconnect, isLocked: !hasFullAccess)
            }
        }

        /// Whether `destination` is chosen: the rider's toggle on this sheet, else their last choice.
        func isSyncChosen(_ destination: SyncDestination) -> Bool {
            syncToggles[destination] ?? preferences.isSyncChosen(destination)
        }

        /// What closing commits, one entry per capsule the rider could choose: remembered for the
        /// next ride, and acted on for this one. A service waiting on Reconnect isn't in it: the
        /// rider can't toggle it, and its last choice stays. Nor is a locked one (#793).
        var syncChoices: [SyncDestination: Bool] {
            Dictionary(uniqueKeysWithValues: syncRows.filter { !$0.needsReconnect && !$0.isLocked }.map {
                ($0.destination, $0.isChosen)
            })
        }

        /// Whether closing queues the ride for Strava. A disconnected account counts when the rider's
        /// last choice was to send: the ride waits for a reconnect, and `AppFeature` says so, rather
        /// than being skipped without a word.
        var sendsToStrava: Bool {
            syncRows.contains { $0.destination == .service(.strava) && $0.isChosen && !$0.isLocked }
        }
    }

    /// One Sync To capsule (#631).
    struct SyncRow: Equatable, Identifiable {
        let destination: SyncDestination
        /// The rider's toggle on this sheet, else their last choice. Drawn unchosen while
        /// `needsReconnect`; Strava's still queues the ride (`sendsToStrava`).
        let isChosen: Bool
        /// The account can't sign requests (`ConnectedService.isDisconnected`): the capsule
        /// reconnects instead of toggling.
        let needsReconnect: Bool
        /// The app is Free: the capsule opens the paywall instead (#793).
        let isLocked: Bool
        var id: SyncDestination { destination }
    }

    /// One device the ride flagged: a combo CSC sensor is one battery and one radio, listed once
    /// with both its roles.
    struct FlaggedSensor: Equatable, Identifiable {
        let id: UUID
        var roles: [SensorRole]
        let name: String?
        let warning: SensorWarning
    }

    /// Everything the screen reads once the ride is finalized, delivered together. The default
    /// title is worked out in the effect, off the main actor: judging a long ride's shape
    /// compares thousands of points.
    struct Loaded: Equatable {
        var summary: RideListSummary
        var stats: RideStats?
        var trackSegments: [[RouteCoordinate]]
        var defaultTitle: String
        /// The stretch of track the ride ended without (#345).
        var unsavedTrack: ClosedRange<Date>?
    }

    enum Action: Equatable {
        case task
        case loaded(Loaded)
        /// The ride's stats once the backfill has stored its finish stats (#650).
        case finishStatsStored(RideStats)
        /// The ride-end save has answered (#725), from `AppFeature`.
        case rideFinalized(Bool)
        /// The finalize failed, or its ride couldn't be read after it.
        case rideUnavailable
        /// The default name with the start's place name in it, once the geocoder has answered.
        case placedTitleResolved(String)
        case titleChanged(String)
        case titleFocused
        case notesChanged(String)
        /// A Sync To capsule (#631): toggles it, reconnects a disconnected service, or opens the
        /// paywall while locked.
        case syncDestinationTapped(SyncDestination)
        case reconnectFinished(StravaConnectOutcome)
        case paywall(PresentationAction<PaywallFeature.Action>)
        /// The paywall is off screen: Strava's sign-in can't show over it (#814).
        case paywallClosed
        case accessResolved(hasFullAccess: Bool)
        case finishTapped
        /// The toolbar's trash button (#452). Enabled only once loaded: before that the ride's
        /// finalize hasn't landed, and an unavailable ride is still the next launch's to close out.
        case deleteTapped
        case alert(PresentationAction<Alert>)
        case delegate(Delegate)

        enum Alert: Equatable {
            case confirmDelete
            /// From the alert naming what a Strava sign-in came back without (#669).
            case signInAgain
        }

        @CasePathable
        enum Delegate: Equatable {
            /// Confirmed. `AppFeature` closes the sheet and deletes the ride through the Rides
            /// tab: this feature's effects are cancelled as it goes.
            case deleteRide
            /// A Reconnect from Sync To landed: uploads waiting on the service can go, as after
            /// S12.1's (#630, #631).
            case serviceConnected
        }
    }

    @Dependency(\.persistenceClient) var persistenceClient
    @Dependency(\.geocodingClient) var geocodingClient
    @Dependency(\.continuousClock) var clock
    @Dependency(\.calendar) var calendar
    @Dependency(\.dismiss) var dismiss
    @Dependency(\.stravaAuth) var stravaAuth
    @Dependency(\.entitlements) var entitlements

    /// How long a ride still owed its finish stats at load is read again for them, once a
    /// second (#650). The backfill starts right after the finalize S10 waited for, and reads
    /// Health's body mass and the saved track; one that hasn't landed by now has almost
    /// certainly failed, and is retried at the next launch. One that lands later still shows
    /// on S15, not here.
    static let finishStatsWaitSeconds = 30

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {

            case .task:
                state.hasAppeared = true
                return loadOnceFinalized(&state)

            case .rideFinalized(let finalized):
                state.finalized = finalized
                return state.hasAppeared ? loadOnceFinalized(&state) : .none

            case .loaded(let loaded):
                state.load = .loaded
                state.summary = loaded.summary
                state.stats = loaded.stats
                state.trackSegments = loaded.trackSegments
                let defaultTitle = loaded.defaultTitle
                state.defaultTitle = defaultTitle
                state.persistedTitle = loaded.summary.title
                // Typing before the load lands is kept: the rider's name beats the default.
                if state.title.isEmpty {
                    state.title = loaded.summary.title.isEmpty ? defaultTitle : loaded.summary.title
                }
                let storedNotes = loaded.stats?.notes ?? ""
                state.persistedNotes = storedNotes
                // As with the title: notes typed before the load lands are kept.
                if state.notes.isEmpty { state.notes = storedNotes }
                if let unsaved = loaded.unsavedTrack {
                    let alert = Self.unsavedTrackAlert(unsaved, calendar: calendar)
                    // An alert can't show over the paywall.
                    if state.paywall == nil { state.alert = alert } else { state.alertHeldByPaywall = alert }
                    Self.clearUnsavedTrack(state.rideId)
                }
                guard loaded.stats?.isFinishStatsOwed == true else { return .none }
                return awaitFinishStats(state.rideId)

            case .finishStatsStored(let stats):
                // The name and notes fields keep what they show: they read the stats only at load.
                state.stats = stats
                return .none

            case .rideUnavailable:
                state.load = .unavailable
                // Nothing here to tell the rider on; the entry just goes.
                Self.clearUnsavedTrack(state.rideId)
                return .none

            case .placedTitleResolved(let placedTitle):
                // The field is the rider's once they have touched it. The default moves either
                // way, so a field cleared later saves this one.
                if !state.isTitleTouched {
                    state.title = placedTitle
                }
                state.defaultTitle = placedTitle
                return .none

            case .titleChanged(let title):
                state.title = title
                state.isTitleTouched = true
                return .none

            case .titleFocused:
                state.isTitleTouched = true
                return .none

            case .notesChanged(let notes):
                state.notes = notes
                return .none

            case .syncDestinationTapped(let destination):
                guard let row = state.syncRows.first(where: { $0.destination == destination }) else { return .none }
                guard !row.isLocked else {
                    state.syncAwaitingUnlock = destination
                    state.paywall = PaywallFeature.State(feature: destination.gatedFeature)
                    return .none
                }
                guard row.needsReconnect else {
                    state.syncToggles[destination] = !row.isChosen
                    return .none
                }
                // Strava is the one service that can connect yet (PRD §8.12).
                guard destination == .service(.strava) else { return .none }
                return reconnectStrava(&state)

            case .alert(.presented(.signInAgain)):
                return reconnectStrava(&state)

            case .reconnectFinished(let outcome):
                state.isReconnecting = false
                switch outcome {
                case .connected(let missing):
                    // Reconnecting is choosing it: the rider tapped this ride's capsule.
                    state.syncToggles[.service(.strava)] = true
                    // The same rule as a failure's alert, below.
                    if !missing.isEmpty, state.alert == nil {
                        state.alert = .stravaPermissionsMissing(missing, result: .connected, signInAgain: .signInAgain)
                    }
                    return .send(.delegate(.serviceConnected))
                case .missingRequired(let missing):
                    // Not saved (#669): the record is as it was. A disconnected capsule still offers
                    // Reconnect; a live account, from the alert's Sign In Again, still uploads.
                    if state.alert == nil {
                        state.alert = .stravaPermissionsMissing(
                            missing, result: .notSaved(keepingAccount: state.preferences.stravaAccount != nil), signInAgain: .signInAgain
                        )
                    }
                    return .none
                case .cancelled:
                    return .none
                case .failed:
                    // Logged in `connectOutcome`. An alert already up wins: the unsaved-track
                    // notice (#345) is shown once, and its record is gone.
                    if state.alert == nil { state.alert = .stravaConnectFailed }
                    return .none
                }

            case .paywallClosed:
                // Not on the paywall's dismiss: set while the sheet slides away, the alert would never show.
                if state.paywall == nil, let alert = state.alertHeldByPaywall {
                    state.alert = alert
                    state.alertHeldByPaywall = nil
                }
                guard state.syncAwaitingUnlock != nil else { return .none }
                return .run { [entitlements] send in
                    await send(.accessResolved(hasFullAccess: await entitlements.state().hasFullAccess))
                }

            case .accessResolved(let hasFullAccess):
                // Opened again before the answer came: this close's answer waits for that one's.
                guard state.paywall == nil, let destination = state.syncAwaitingUnlock else { return .none }
                state.syncAwaitingUnlock = nil
                guard hasFullAccess else { return .none }
                // The unlock can close the paywall before `AppFeature` raises this.
                state.hasFullAccess = true
                guard let row = state.syncRows.first(where: { $0.destination == destination }) else { return .none }
                guard row.needsReconnect else {
                    // On, not toggled: the rider tapped a lock, not the last choice under it.
                    state.syncToggles[destination] = true
                    return .none
                }
                // Not over the unsaved-track alert the paywall held back. The capsule offers Reconnect.
                guard destination == .service(.strava), state.alert == nil else { return .none }
                return reconnectStrava(&state)

            case .finishTapped:
                // Tapped before the unlock's answer: closing reads the choices at once, and the ride
                // still goes where the locked capsule was sending it (#814). A disconnected Strava
                // is `AppFeature`'s to ask about: no sign-in starts as S10 closes.
                if state.hasFullAccess, let destination = state.syncAwaitingUnlock {
                    state.syncAwaitingUnlock = nil
                    state.syncToggles[destination] = true
                }
                return .run { [dismiss] _ in await dismiss() }

            case .deleteTapped:
                guard state.load == .loaded else { return .none }
                state.alert = Self.deleteAlert
                return .none

            case .alert(.presented(.confirmDelete)):
                return .send(.delegate(.deleteRide))

            case .alert, .paywall, .delegate:
                return .none
            }
        }
        .ifLet(\.$alert, action: \.alert)
        .ifLet(\.$paywall, action: \.paywall) {
            PaywallFeature()
        }
    }

    /// Strava's sign-in, from a disconnected capsule or the permissions alert's Sign In Again.
    private func reconnectStrava(_ state: inout State) -> Effect<Action> {
        guard !state.isReconnecting else { return .none }
        state.isReconnecting = true
        return .run { [stravaAuth] send in
            await send(.reconnectFinished(await stravaAuth.connectOutcome()))
        }
    }

    /// Times, not a duration: points are recorded only with a usable fix, so their count isn't
    /// seconds of riding.
    static func unsavedTrackAlert(_ unsaved: ClosedRange<Date>, calendar: Calendar) -> AlertState<Action.Alert> {
        let style = Date.FormatStyle(date: .omitted, time: .shortened, calendar: calendar, timeZone: calendar.timeZone)
        return AlertState {
            TextState("Some Track Data Wasn't Saved")
        } actions: {
            ButtonState(role: .cancel) { TextState("OK") }
        } message: {
            TextState("Your ride was saved, but its track from \(unsaved.lowerBound.formatted(style)) to \(unsaved.upperBound.formatted(style)) couldn't be. Its map and GPX file are missing that stretch.")
        }
    }

    static let deleteAlert = AlertState<Action.Alert> {
        TextState("Delete This Ride?")
    } actions: {
        ButtonState(role: .destructive, action: .confirmDelete) { TextState("Delete") }
        ButtonState(role: .cancel) { TextState("Cancel") }
    } message: {
        // Nothing has gone to Apple Health or any service yet: that happens as S10 closes (#631).
        TextState("It will be removed from Acme Ride. This can't be undone.")
    }

    private static func clearUnsavedTrack(_ rideId: UUID) {
        @Shared(.unsavedTrack) var unsavedTrack
        $unsavedTrack.withLock { $0[rideId] = nil }
    }

    /// Whether the start may go to the geocoder (PRD §12): only for a ride known not to be on a
    /// route, and still named by default. Stats that failed to load can't rule out a route, so they
    /// rule the lookup out — the route's name is in `storedTitle` then, but a failed ride-end rename
    /// would leave it empty too.
    static func isKnownFreeRide(stats: RideStats?, storedTitle: String, defaultTitle: String) -> Bool {
        guard let stats, stats.routeName?.isEmpty ?? true else { return false }
        return storedTitle.isEmpty || storedTitle == defaultTitle
    }

    /// Nil on failure, leaving the Summary with Distance and Time and a row saying the rest
    /// didn't load — logged, as S15 does.
    private static func fetchStats(_ id: UUID, _ persistenceClient: PersistenceClient) async -> RideStats? {
        do {
            return try await persistenceClient.fetchRideStats(id)
        } catch {
            logger.error("fetchRideStats failed for \(id, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    /// Reads the ride's stats once a second until the backfill has stored its finish stats, for up
    /// to `finishStatsWaitSeconds`. A failed read is tried again the next second; if the last one
    /// failed too, the log says so rather than blaming the backfill.
    /// The ride's reads, once `.task` has run and the ride-end save has answered (#725). A
    /// finalized ride is read once: the save has written everything S10 shows.
    private func loadOnceFinalized(_ state: inout State) -> Effect<Action> {
        guard state.load == .waiting, let finalized = state.finalized else { return .none }
        guard finalized else { return .send(.rideUnavailable) }
        let id = state.rideId
        let isPlaceNameLookupEnabled = state.preferences.isPlaceNameLookupEnabled
        return .run { [persistenceClient, geocodingClient, calendar] send in
            guard var summary = try? await persistenceClient.fetchRideSummary(id) else {
                await send(.rideUnavailable)
                return
            }
            // Recorded before the finalize that just landed, so it's already there.
            // Cleared only once the alert is up, so a cancelled load keeps it.
            @SharedReader(.unsavedTrack) var unsavedTrack
            let unsaved = unsavedTrack[id]
            async let stats = Self.fetchStats(id, persistenceClient)
            async let points = Self.fetchTrackPoints(id, persistenceClient)
            let track = await points
            let rideStats = await stats
            // From the track just read: `IndoorRide.backfill` may not have reached this ride yet (#831).
            summary.isIndoor = IndoorRide.isIndoor(track)
            let segments = RideMapThumbnail.drawableSegments(track)
            let routeName = rideStats?.routeName
            let defaultTitle = RideTitle.defaultTitle(
                routeName: routeName,
                startedAt: summary.startedAt,
                segments: segments,
                calendar: calendar
            )
            await send(.loaded(Loaded(
                summary: summary,
                stats: rideStats,
                trackSegments: segments,
                defaultTitle: defaultTitle,
                unsavedTrack: unsaved
            )))
            // Only after the screen has its numbers, so it never waits on the network.
            guard isPlaceNameLookupEnabled,
                  Self.isKnownFreeRide(stats: rideStats, storedTitle: summary.title, defaultTitle: defaultTitle),
                  let start = segments.first?.first,
                  let place = try? await geocodingClient.locality(start)
            else { return }
            await send(.placedTitleResolved(RideTitle.placed(defaultTitle, in: place)))
        }
    }

    private func awaitFinishStats(_ id: UUID) -> Effect<Action> {
        .run { [persistenceClient, clock] send in
            var readError: (any Error)?
            for _ in 0..<Self.finishStatsWaitSeconds {
                try await clock.sleep(for: .seconds(1))
                do {
                    let stats = try await persistenceClient.fetchRideStats(id)
                    readError = nil
                    guard !stats.isFinishStatsOwed else { continue }
                    await send(.finishStatsStored(stats))
                    return
                } catch {
                    readError = error
                }
            }
            if let readError {
                logger.error("ride \(id, privacy: .public)'s stats couldn't be read again for its finish stats: \(readError.localizedDescription, privacy: .public) — S10 shows it without Ascent, Descent and Calories")
            } else {
                logger.notice("ride \(id, privacy: .public)'s finish stats weren't stored within \(Self.finishStatsWaitSeconds, privacy: .public) s: S10 shows it without Ascent, Descent and Calories")
            }
        }
    }

    /// Empty on failure, which the screen shows as a ride with no track.
    private static func fetchTrackPoints(_ id: UUID, _ persistenceClient: PersistenceClient) async -> [TrackPointDTO] {
        do {
            return try await persistenceClient.fetchTrackPoints(id)
        } catch {
            logger.error("fetchTrackPoints failed for \(id, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return []
        }
    }
}
