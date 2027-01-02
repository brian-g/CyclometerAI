import ComposableArchitecture
import Foundation
import os

// Stream live: Console.app / Xcode console, filter subsystem "xyz.acmeapps.ride".
private let logger = Logger.cyclometer(.persistence)

/// S15 — Ride Detail: one finished ride's track, its stats, the dashboard's metric sheets over the
/// whole ride (#536), and the vehicles that passed it (#251).
///
/// Seeded with the `RideListSummary` S14's row already holds, so the title and date are on
/// screen from the first frame. Everything else is three reads — the CoreData track, the `Ride`
/// aggregates and the pass events — each shown as it lands, plus the Health values the HR zones
/// resolve against.
///
/// An element of `RidesFeature`'s navigation stack, like S20 in `RoutesFeature` (#195): the
/// reads run from `.task`, and `.forEach` cancels a popped element's effects.
@Reducer
struct RideDetailFeature {

    /// Points in S10's elevation chart. Enough for a smooth line at any phone width, without
    /// handing Swift Charts the ~4 200 points a 70-minute ride records — S20 uses the same count.
    static let chartSampleCount = RouteDetailFeature.elevationProfileSampleCount

    @ObservableState
    struct State: Equatable, Identifiable {
        /// Units follow the S12 picker — the same read-through `RidesFeature` does.
        @Shared(.appPreferences) var preferences

        /// The ride shown (#747). `RidesFeature.detail` is replaced in place when another row is
        /// picked, and `.ifLet` cancels the old S15's reads only when this changes: without it, a
        /// slow read of the first ride landed on the second.
        var id: UUID { summary.id }

        /// The HR chart's zone bands follow S12's zones, overrides included.
        @SharedReader(.riderProfile) var riderProfile

        /// While Free, Synced To's unsent capsules lock and Strava's data hides (#667).
        @SharedReader(.entitlement) var entitlement

        /// HealthKit's terms in `riderProfile`'s `override ?? health ?? default`, as S12 and
        /// the ride dashboard read them. Nil until fetched, and nil when Health has nothing.
        var healthRestingBPM: Int?
        var healthMaxBPM: Int?
        /// Health's preferred zones as ceilings (#238), the middle term of every zone boundary.
        var healthZoneCeilingsBPM: [Int]?

        var summary: RideListSummary

        /// One polyline per stretch of riding (#263). Empty until the track loads, and empty for
        /// good for a ride with no drawable track, or an indoor one (#831), whose track is only GPS
        /// wandering.
        var trackSegments: [[RouteCoordinate]] = []

        /// What the metric sections take from the track (#536). Nil until it loads, and nil for
        /// good if the read fails.
        var track: RideDetailTrack?

        /// The track read threw, so no header is coming.
        var trackReadFailed = false

        /// Nil until it loads, and nil for good if the read fails.
        var stats: RideStats?

        /// How the recorded wind met the rider (#151). Worked out once both the track and the
        /// stats are in, rather than by the view on every body pass. Nil without either, or for a
        /// ride with no weather or no moving track.
        var windExposure: RideWindExposure?

        /// The weather paragraph has been asked for this visit (#651), so a second read of the
        /// stats doesn't ask again while the first is still being written.
        var hasRequestedWeatherNarrative = false

        /// WeatherKit's mark and legal link for the Weather section's footer (#151). Nil until
        /// it loads, and for a ride with no weather; `.offline` when WeatherKit can't be reached.
        var weatherAttribution: WeatherSourceAttribution?

        /// The saved route the ride followed, S15's link to S20 (#426). Nil for a free ride,
        /// and for one whose route has since been deleted — `stats.routeName` still names it.
        var route: RouteSummary?

        /// The route the Route row links to: not a Strava one while Free (#667), which leaves its
        /// name without a link, as disconnecting Strava does. Nor one for an indoor ride (#831).
        var linkedRoute: RouteSummary? {
            guard !isIndoor, let route, !route.isStravaRoute || entitlement.hasFullAccess else { return nil }
            return route
        }

        /// Oldest first.
        var vehiclePasses: [VehiclePassEventDTO] = []

        /// The one sheet S15 shows at a time (#538): the full-screen map, the pass list, Edit, or
        /// the paywall (#667).
        @Presents var destination: Destination.State?
        /// Where the tap that opened the paywall was sending the ride, finished once an unlock has
        /// closed it (#814). Retry's is Strava. Kept until answered, and Apple Health's until its
        /// delegate has gone out, so the app's own alerts wait for it.
        var syncAwaitingUnlock: SyncDestination?

        /// Strava records written since launch (#632), laid over the one the stats carried, so the
        /// Synced To row follows an upload and a reset.
        @SharedReader(.liveStravaSyncRecords) var liveSyncRecords
        /// Whether the ride is in Health (#632). Nil until read, after the stats.
        var healthPresence: HealthWorkoutPresence?
        /// The Strava activity was found deleted on Strava when the rider tapped it (#632).
        var isStravaActivityDeleted = false
        /// The Strava Segments row and its S15.1 sheet (#633).
        var segments: StravaSegmentsFeature.State

        init(summary: RideListSummary) {
            self.summary = summary
            self.segments = StravaSegmentsFeature.State(rideId: summary.id)
        }

        /// The Edit sheet holding changes (#691): a presentation from outside the tab waits rather
        /// than close it, because closing would drop what the rider typed without asking.
        var hasUnfinishedPresentation: Bool {
            guard case let .edit(edit) = destination else { return false }
            return edit.hasChanges
        }

        /// See `AppFeature.State.hasBusyTabPaywall`.
        var hasBusyPaywall: Bool {
            guard case let .paywall(paywall) = destination else { return syncAwaitingUnlock != nil }
            return paywall.isBusy
        }

        /// Closes every sheet S15 has up, so one from outside the tab can show (#691).
        mutating func closePresentations() {
            destination = nil
            syncAwaitingUnlock = nil
            segments.isSheetPresented = false
        }

        /// The activity S15 reads segment efforts from (#633): a ride synced to Strava, while
        /// Strava is connected and the app isn't Free (#667). Nil hides the row. Follows the live record, so an upload that
        /// finishes while S15 is open brings the row.
        var stravaSegmentsSource: StravaSegmentsFeature.Source? {
            guard entitlement.hasFullAccess, preferences.stravaAccount != nil,
                  let record = stravaRecord, record.status == .synced,
                  let activityID = record.remoteActivityId else { return nil }
            return StravaSegmentsFeature.Source(activityID: activityID, uploadedAt: record.syncedAt)
        }

        /// Whether the Strava Segments row shows (UX §S15): an activity, and efforts or a ride
        /// Strava is still processing.
        var showsStravaSegments: Bool { stravaSegmentsSource != nil && segments.showsRow }

        /// A trainer ride (#831): as the list knew it, or as the track just read shows.
        var isIndoor: Bool { summary.isIndoor || track?.isIndoor == true }

        /// `stats` as the Summary and Route sections show them: an indoor ride leaves some out (#831).
        var shownStats: RideStats? { isIndoor ? stats?.indoor : stats }

        /// Whether S15 keeps room for the map header (#538): once a drawable track has loaded,
        /// and while the track is still loading for a ride that covered ground, so the title
        /// block doesn't drop half a screen when the track lands. A ride with distance but no
        /// GPS track gives the room back on load. One known to be indoor never takes it (#831); one
        /// not checked yet (`RideListSummary.isIndoor`) gives it back on load too.
        var reservesMapHeader: Bool {
            if !trackSegments.isEmpty { return true }
            return track == nil && !trackReadFailed && summary.distanceMeters > 0 && !summary.isIndoor
        }

        var unitSystem: UnitSystem { preferences.preferredUnit }

        /// Each zone's bpm range as S12's table shows it, zone 1 first — the chart's bands.
        /// Resolved now rather than stored with the ride, like every zone in the app.
        var heartRateZoneBounds: [ClosedRange<Int>] {
            HeartRateZone.allCases.map {
                riderProfile.bounds(for: $0, healthResting: healthRestingBPM, healthMax: healthMaxBPM,
                                    healthZoneCeilings: healthZoneCeilingsBPM)
            }
        }

        // The metric sections (#536), each nil until both the track and the stats have landed,
        // so a section never draws half-built, and nil for good when the ride has no data for it.
        // Built here rather than stored so they follow the units and zones as they change.

        var rideMetrics: RideMetrics? {
            guard let track, let stats else { return nil }
            return .wholeRide(track: track, stats: stats, summary: summary, unit: unitSystem)
        }

        var caloriesMetrics: CaloriesMetrics? {
            guard track != nil, let stats else { return nil }
            return .wholeRide(stats: stats, summary: summary)
        }

        var cadence: RideDetailCadence? {
            guard let track, let stats else { return nil }
            return .wholeRide(track: track, stats: stats, zones: preferences.cadenceZones)
        }

        var heartRateMetrics: HeartRateMetrics? {
            guard let track, let stats else { return nil }
            return .wholeRide(track: track, stats: stats, zoneBounds: heartRateZoneBounds)
        }

        var elevationMetrics: ElevationMetrics? {
            guard !isIndoor, let track, let stats else { return nil }
            return .wholeRide(track: track, stats: stats, unit: unitSystem)
        }

        /// The ride's Strava record as last written: the live one, else the one the stats carried.
        var stravaRecord: RideSyncRecord? {
            liveSyncRecords.record(for: summary.id, stored: stats?.stravaRecord)
        }

        /// Health hasn't said yet whether the ride is there. Read only for a ride with an end.
        var isHealthPresencePending: Bool { healthPresence == nil && stats?.endedAt != nil }

        /// S15's Synced To row (#632, UX §S15), nil while it isn't shown: for a ride sent anywhere,
        /// or one never sent while Strava is connected. Not before the stats: they carry the record.
        var syncedTo: SyncedTo? {
            guard let stats else { return nil }
            let inHealth = stats.isHealthWorkoutOwed || healthPresence == .ours || healthPresence == .otherSource
            let record = stravaRecord
            let offersStrava = record != nil || preferences.stravaAccount != nil
            let needsReconnect = record?.status.isOwed == true && preferences.stravaAccount == nil
            guard inHealth || record != nil || offersStrava else { return nil }
            let isFree = !entitlement.hasFullAccess
            var capsules = [SyncedTo.Capsule(destination: .appleHealth, isSent: inHealth, isLocked: isFree && !inHealth && !isHealthPresencePending)]
            if offersStrava {
                // Filled from the moment it's queued: S15 shows no progress, S12.1 does. Not while
                // it waits on the rider to reconnect, which nothing else on S15 would say.
                let isSent = record.map { $0.status != .failed && !needsReconnect } ?? false
                capsules.append(SyncedTo.Capsule(destination: .service(.strava), isSent: isSent, isLocked: isFree && !isSent))
            }
            let status: SyncedTo.Status? = if record?.status == .failed {
                .failed(record?.errorMessage ?? String(localized: "Couldn't upload to Strava"))
            } else if needsReconnect {
                .notConnected
            } else if isStravaActivityDeleted && record == nil {
                .deletedOnStrava
            } else {
                nil
            }
            return SyncedTo(capsules: capsules, status: status)
        }

        mutating func updateWindExposure() {
            guard let track, let stats else { return }
            windExposure = RideWindExposure(headings: track.movingHeadings, samples: stats.weather)
        }
    }

    /// S15's Synced To row (#632): one capsule per destination, and what went wrong, if anything.
    struct SyncedTo: Equatable {
        struct Capsule: Equatable, Identifiable {
            let destination: SyncDestination
            /// Sent, or on its way: drawn filled.
            let isSent: Bool
            /// The app is Free and the ride wasn't sent there: a tap opens the paywall (#667). A sent
            /// one still opens the ride there.
            var isLocked = false
            var id: SyncDestination { destination }
        }

        /// The status line under the capsules.
        enum Status: Equatable {
            /// Strava's own reason, with Retry.
            case failed(String)
            /// Queued, but Strava isn't connected: the ride goes once the rider reconnects.
            case notConnected
            /// The activity was deleted on Strava, so the ride can go again.
            case deletedOnStrava
        }

        let capsules: [Capsule]
        let status: Status?
    }

    enum Action: Equatable {
        case task
        case trackLoaded(segments: [[RouteCoordinate]], track: RideDetailTrack)
        case trackLoadFailed
        /// The route arrives with the stats, so the Route row never turns into a link
        /// after it is on screen.
        case statsLoaded(RideStats, route: RouteSummary?)
        case vehiclePassesLoaded([VehiclePassEventDTO])
        case weatherAttributionLoaded(WeatherSourceAttribution)
        /// The on-device weather paragraph (#651), already stored.
        case weatherNarrativeWritten(String)
        case healthProfileFetched(restingBPM: Int?, maxBPM: Int?, zoneCeilingsBPM: [Int]?)
        case healthPresenceLoaded(HealthWorkoutPresence)
        /// The rides finished while Free were just added to Health (#793), so it's asked again.
        case healthWorkoutsAdded
        /// A Synced To capsule (#632): an unfilled one sends the ride there at once, a filled one
        /// opens it, a locked one opens the paywall.
        case syncedToTapped(SyncDestination)
        /// Retry on the status line under a failed upload, or Reconnect under one waiting on it.
        case syncRetryTapped
        /// The paywall is off screen (#814).
        case paywallClosed
        case accessResolved(hasFullAccess: Bool)
        /// The tapped activity is gone from Strava, and its record was removed.
        case stravaActivityDeleted
        case mapTapped
        case passesTapped
        case editTapped
        /// A write of the edit failed. The store is the authority on what was saved, so the
        /// screen reads it back.
        case editFailed
        case editReverted(title: String, notes: String)
        case destination(PresentationAction<Destination.Action>)
        case segments(StravaSegmentsFeature.Action)
        case delegate(Delegate)

        enum Delegate: Equatable {
            /// The rider saved a new title or notes, for S14 to reload (#538). Other S15s and S20s
            /// read the new title back when they next appear.
            case rideEdited(id: UUID, title: String, notes: String)
            /// Send the ride to Strava (#632): `AppFeature` queues it.
            case uploadToStrava(rideId: UUID)
            /// The ride waits on Strava being reconnected: `AppFeature` opens S12.1, whose connect
            /// sends it.
            case reconnectStrava
            /// Write the ride's workout to Apple Health (#632): `AppFeature` marks it owed and
            /// writes it.
            case addToAppleHealth(rideId: UUID)
        }
    }

    /// S15's sheets (#538). `Equatable` in extensions below, as TCA asks.
    @Reducer
    enum Destination {
        case mapSheet(RideMapSheetFeature)
        case passes(RidePassesFeature)
        case edit(RideEditFeature)
        case paywall(PaywallFeature)
    }

    @Dependency(\.persistenceClient) var persistenceClient
    @Dependency(\.healthKitClient) var healthKitClient
    @Dependency(\.altimeterClient) var altimeterClient
    @Dependency(\.weatherClient) var weatherClient
    @Dependency(\.entitlements) var entitlements
    @Dependency(\.weatherNarrativeClient) var weatherNarrativeClient
    @Dependency(\.date) var date
    @Dependency(\.strava) var strava
    @Dependency(\.openURL) var openURL
    @Dependency(\.continuousClock) var clock

    private enum CancelID { case openStravaActivity }

    /// How long a filled Strava capsule waits on the deleted-on-Strava check before opening the
    /// activity as it stands: a weak connection would otherwise hold the tap for the session's
    /// 60 s timeout.
    static let stravaActivityCheckTimeout: Duration = .seconds(3)

    /// What a filled Apple Health capsule opens. iOS has no public link to one workout, so Health
    /// itself.
    static let healthAppURL = URL(string: "x-apple-health://")!

    /// The activity in the Strava app, which `openURL` reports false for when it isn't installed.
    static func stravaAppURL(activityID: String) -> URL? { URL(string: "strava://activities/\(activityID)") }
    static func stravaWebURL(activityID: String) -> URL? { URL(string: "https://www.strava.com/activities/\(activityID)") }

    /// True only when Strava answers 404 within `stravaActivityCheckTimeout`. A failure, a slow
    /// answer or a cancellation is false, so the activity opens as it stands.
    private static func isDeletedOnStrava(_ activityID: String, strava: StravaClient, clock: any Clock<Duration>) async -> Bool {
        await withTaskGroup(of: Bool?.self) { group in
            group.addTask { (try? await strava.activityExists(activityID)).map { !$0 } }
            group.addTask {
                try? await clock.sleep(for: stravaActivityCheckTimeout)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first ?? false
        }
    }

    /// Writes S15's weather paragraph (#651) the first time S15 shows a ride with weather and
    /// none stored, then stores it: once per ride, and rides from before #651 are caught up the
    /// same way. It waits for the track as well as the stats, because the wind's exposure comes
    /// from the track: a failed track read writes nothing, rather than store a paragraph that
    /// leaves the wind out. A ride with no moving track has no exposure for good, and gets the
    /// wind's strength alone.
    ///
    /// Nothing at all on a device that can't run the model: the section is complete without it.
    /// A rejected or failed paragraph is logged, and asked for again the next time S15 opens.
    private func writeWeatherNarrative(_ state: inout State) -> Effect<Action> {
        guard !state.hasRequestedWeatherNarrative,
              state.track != nil,
              let stats = state.stats, stats.weatherNarrative == nil,
              let input = WeatherNarrativeInput(
                  summary: RideWeatherSummary(samples: stats.weather, exposure: state.windExposure), tense: .recorded
              ),
              weatherNarrativeClient.isAvailable()
        else { return .none }
        state.hasRequestedWeatherNarrative = true
        let id = state.summary.id
        return .run { [weatherNarrativeClient, persistenceClient] send in
            do {
                let narrative = try await weatherNarrativeClient.narrate(input)
                try await persistenceClient.saveRideWeatherNarrative(id, narrative)
                await send(.weatherNarrativeWritten(narrative))
            } catch {
                logger.error("weather narrative failed for \(id, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    var body: some ReducerOf<Self> {
        Scope(state: \.segments, action: \.segments) {
            StravaSegmentsFeature()
        }
        Reduce { state, action in
            switch action {

            // Independent reads, merged rather than queued. A failure in any leaves its part of
            // the screen as it was — `RouteDetailFeature`'s handling.
            case .task:
                let id = state.summary.id
                let startedAt = state.summary.startedAt
                return .merge(
                    .run { [persistenceClient, altimeterClient] send in
                        do {
                            let points = try await persistenceClient.fetchTrackPoints(id)
                            // `RideFinishStats.backfill`'s guess: a phone with a barometer most
                            // likely used it.
                            let source: AltitudeResolver.Source = altimeterClient.isAvailable() ? .barometric : .gps
                            // Derived here, once per load, rather than by the view on every body pass.
                            let track = RideDetailTrack(points: points, altitudeSource: source)
                            await send(.trackLoaded(
                                segments: track.isIndoor ? [] : RideMapThumbnail.drawableSegments(points),
                                track: track
                            ))
                        } catch {
                            logger.error("fetchTrackPoints failed for \(id, privacy: .public): \(error.localizedDescription, privacy: .public)")
                            await send(.trackLoadFailed)
                        }
                    },
                    .run { [persistenceClient, weatherClient, healthKitClient, entitlements] send in
                        let stats: RideStats
                        do {
                            stats = try await persistenceClient.fetchRideStats(id)
                        } catch {
                            logger.error("fetchRideStats failed for \(id, privacy: .public): \(error.localizedDescription, privacy: .public)")
                            return
                        }
                        // Nil for a deleted route by design, so only a failed read is logged; either
                        // way the stats still show, and the Route row names the route without a link.
                        var route: RouteSummary?
                        if let routeId = stats.routeId {
                            do {
                                route = try await persistenceClient.fetchRouteSummary(routeId)
                            } catch {
                                logger.error("fetchRouteSummary failed for \(routeId, privacy: .public): \(error.localizedDescription, privacy: .public)")
                            }
                        }
                        await send(.statsLoaded(stats, route: route))
                        // Both need the stats, and neither waits on the other.
                        await withDiscardingTaskGroup { group in
                            // Synced To's Apple Health capsule (#632). Needs the end, which the stats carry.
                            if let endedAt = stats.endedAt {
                                group.addTask {
                                    await send(.healthPresenceLoaded(await healthKitClient.workoutPresence(id, startedAt, endedAt)))
                                }
                            }
                            // Only the attribution, and only for a ride with weather to credit: the weather
                            // itself is the ride's, stored at the time, and a ride without any shows no
                            // Weather section. Offline, the footer still credits it, by name and with the
                            // fixed legal link. Failures are logged in WeatherClient. Free, WeatherKit isn't asked
                            // at all (#792), and the footer is the offline one.
                            if !stats.weather.isEmpty {
                                group.addTask {
                                    let attribution = await entitlements.state().hasFullAccess
                                        ? try? await weatherClient.attribution() : nil
                                    await send(.weatherAttributionLoaded(attribution ?? .offline))
                                }
                            }
                        }
                    },
                    .run { [persistenceClient] send in
                        do {
                            await send(.vehiclePassesLoaded(try await persistenceClient.fetchVehiclePassEvents(id)))
                        } catch {
                            logger.error("fetchVehiclePassEvents failed for \(id, privacy: .public): \(error.localizedDescription, privacy: .public)")
                        }
                    },
                    // `SettingsFeature`'s read, so the bands match S12's table.
                    .run { [healthKitClient, date] send in
                        async let restingBPM = try? healthKitClient.fetchRestingHeartRate()
                        async let dob = try? healthKitClient.fetchDateOfBirth()
                        async let zoneCeilings = try? healthKitClient.fetchHeartRateZoneCeilings()
                        let maxBPM = RiderProfile.estimatedMaxBPM(fromDateOfBirth: await dob, on: date.now)
                        await send(.healthProfileFetched(restingBPM: await restingBPM, maxBPM: maxBPM, zoneCeilingsBPM: await zoneCeilings))
                    }
                )

            case let .trackLoaded(segments, track):
                state.trackSegments = segments
                state.track = track
                state.updateWindExposure()
                return writeWeatherNarrative(&state)

            case .trackLoadFailed:
                state.trackReadFailed = true
                return .none

            case let .statsLoaded(stats, route):
                // A return's read can start before this visit's paragraph is stored (#651): the
                // paragraph is never removed from the store, so one already written stays.
                let writtenNarrative = state.stats?.weatherNarrative
                state.stats = stats
                if stats.weatherNarrative == nil { state.stats?.weatherNarrative = writtenNarrative }
                state.route = route
                state.updateWindExposure()
                if let title = stats.title { state.summary.title = title }
                // A map sheet opened before the stats landed has no stops and no pass layer yet.
                if case var .mapSheet(sheet) = state.destination {
                    sheet.stops = RideStops.stops(pauses: stats.pauses, track: sheet.track)
                    sheet.hasRadar = stats.vehiclePassCount != nil
                    state.destination = .mapSheet(sheet)
                }
                return writeWeatherNarrative(&state)

            case .weatherAttributionLoaded(let attribution):
                state.weatherAttribution = attribution
                return .none

            case .weatherNarrativeWritten(let narrative):
                state.stats?.weatherNarrative = narrative
                return .none

            case .vehiclePassesLoaded(let passes):
                state.vehiclePasses = passes
                // An open map sheet copied the passes when it opened, maybe before they landed.
                if case var .mapSheet(sheet) = state.destination {
                    sheet.passes = passes
                    state.destination = .mapSheet(sheet)
                }
                return .none

            case let .healthProfileFetched(restingBPM, maxBPM, zoneCeilingsBPM):
                state.healthRestingBPM = restingBPM
                state.healthMaxBPM = maxBPM
                state.healthZoneCeilingsBPM = zoneCeilingsBPM
                // An open map sheet colored by heart rate redraws against the zones as they now are.
                guard case .mapSheet = state.destination else { return .none }
                return .send(.destination(.presented(.mapSheet(.heartRateZonesChanged(state.heartRateZoneBounds)))))

            case .healthPresenceLoaded(let presence):
                state.healthPresence = presence
                return .none

            case .healthWorkoutsAdded:
                // Before the stats, `.task`'s own read is still to come.
                guard let endedAt = state.stats?.endedAt else { return .none }
                return .run { [healthKitClient, id = state.summary.id, startedAt = state.summary.startedAt] send in
                    await send(.healthPresenceLoaded(await healthKitClient.workoutPresence(id, startedAt, endedAt)))
                }

            case .syncedToTapped(let destination):
                let id = state.summary.id
                guard let capsule = state.syncedTo?.capsules.first(where: { $0.destination == destination }) else { return .none }
                guard !capsule.isLocked else {
                    state.syncAwaitingUnlock = destination
                    state.destination = .paywall(PaywallFeature.State(feature: destination.gatedFeature))
                    return .none
                }
                switch destination {
                case .appleHealth where capsule.isSent:
                    return .run { [openURL] _ in await openURL(Self.healthAppURL) }
                case .appleHealth:
                    // While Free, not locked yet only because Health hasn't answered.
                    guard state.entitlement.hasFullAccess else { return .none }
                    return sendRide(to: destination, in: &state)
                case .service(.strava) where capsule.isSent:
                    // Still on its way: nothing to open yet.
                    guard let activityID = state.stravaRecord?.remoteActivityId else { return .none }
                    let canTellDeleted = state.preferences.stravaAccount?.grantedScopes.contains(StravaConfig.privateActivitiesScope) ?? false
                    return .run { [strava, persistenceClient, openURL, clock] send in
                        // Only a 404 Strava can mean as deleted: without the private-activities scope a
                        // private activity answers 404 too, and resetting it would upload it twice.
                        // Offline, slow, or any other failure, it's opened as it stands.
                        if canTellDeleted, await Self.isDeletedOnStrava(activityID, strava: strava, clock: clock) {
                            do {
                                try await persistenceClient.deleteSyncRecord(id, .strava)
                                logger.notice("ride \(id, privacy: .public)'s Strava activity was deleted there; its record is reset")
                                await send(.stravaActivityDeleted)
                                return
                            } catch {
                                logger.error("Resetting ride \(id, privacy: .public)'s Strava record failed: \(error.localizedDescription, privacy: .public)")
                            }
                        }
                        // A cancelled check reads as "not deleted": popped, or replaced by a second
                        // tap, nothing opens behind the rider's back.
                        guard !Task.isCancelled else { return }
                        if let app = Self.stravaAppURL(activityID: activityID), await openURL(app) { return }
                        guard !Task.isCancelled else { return }
                        if let web = Self.stravaWebURL(activityID: activityID) { await openURL(web) }
                    }
                    .cancellable(id: CancelID.openStravaActivity, cancelInFlight: true)
                case .service:
                    return sendRide(to: destination, in: &state)
                }

            case .syncRetryTapped:
                let needsReconnect = state.syncedTo?.status == .notConnected
                guard needsReconnect || state.stravaRecord?.status == .failed else { return .none }
                guard state.entitlement.hasFullAccess else {
                    state.syncAwaitingUnlock = .service(.strava)
                    state.destination = .paywall(PaywallFeature.State(feature: .services))
                    return .none
                }
                return sendRide(to: .service(.strava), in: &state)

            case .paywallClosed:
                guard state.syncAwaitingUnlock != nil else { return .none }
                // Asked, not read from `entitlement`: the unlock can close the paywall before that updates.
                return .run { [entitlements] send in
                    await send(.accessResolved(hasFullAccess: await entitlements.state().hasFullAccess))
                }

            case .accessResolved(let hasFullAccess):
                // Opened again before the answer came: this close's answer waits for that one's.
                if case .paywall = state.destination { return .none }
                guard let destination = state.syncAwaitingUnlock else { return .none }
                // Gone there since, it isn't sent twice.
                guard hasFullAccess,
                      state.syncedTo?.capsules.contains(where: { $0.destination == destination && !$0.isSent }) == true
                else {
                    state.syncAwaitingUnlock = nil
                    return .none
                }
                // Apple Health's is cleared by its delegate, where `AppFeature` starts holding the
                // unlock's question: that would count this ride.
                if destination != .appleHealth { state.syncAwaitingUnlock = nil }
                return sendRide(to: destination, in: &state)

            case .stravaActivityDeleted:
                // The live record goes too, from the store's own write; this covers the copy the
                // stats carried.
                state.stats?.stravaRecord = nil
                state.isStravaActivityDeleted = true
                return .none

            case .mapTapped:
                // The header is drawn only for a ride with a drawable track.
                guard !state.trackSegments.isEmpty else { return .none }
                let map = state.track?.map ?? RideMapTrack(segments: [])
                state.destination = .mapSheet(RideMapSheetFeature.State(
                    segments: state.trackSegments,
                    track: map,
                    passes: state.vehiclePasses,
                    stops: RideStops.stops(pauses: state.stats?.pauses ?? [], track: map),
                    unitSystem: state.unitSystem,
                    hasRadar: state.stats?.vehiclePassCount != nil,
                    heartRateZones: state.heartRateZoneBounds,
                    cadenceZones: state.preferences.cadenceZones
                ))
                return .none

            case .passesTapped:
                state.destination = .passes(RidePassesFeature.State(
                    passes: state.vehiclePasses, unitSystem: state.unitSystem
                ))
                return .none

            case .editTapped:
                // Not before the stats land: the sheet would open on no notes, and a save would
                // write over the stored ones unseen. The view keeps Edit off until then.
                guard let stats = state.stats else { return .none }
                state.destination = .edit(RideEditFeature.State(title: state.summary.title, notes: stats.notes))
                return .none

            case let .destination(.presented(.edit(.delegate(.save(title, notes))))):
                // Written from here, not from the sheet: S15 stays on the stack, so this effect
                // outlives the sheet being closed. Shown at once, and read back if a write fails.
                let id = state.summary.id
                let isRenamed = title != state.summary.title
                let isNoteChanged = notes != (state.stats?.notes ?? "")
                state.destination = nil
                state.summary.title = title
                state.stats?.notes = notes
                return .run { [persistenceClient] send in
                    do {
                        // The notes first. A rename that lands must reach S14 and the GPX below,
                        // so it goes last: a failure then leaves at most the notes written, which
                        // every S15 reads back with its stats.
                        if isNoteChanged { try await persistenceClient.updateRideNotes(id, notes) }
                        if isRenamed { try await persistenceClient.renameRide(id, title) }
                    } catch {
                        logger.error("Saving the edit of ride \(id, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
                        await send(.editFailed)
                        return
                    }
                    // Before the rewrite below, which reads the whole track back, so S14 shows
                    // the new name at once.
                    await send(.delegate(.rideEdited(id: id, title: title, notes: notes)))
                    // The GPX carries the title (#286). A failed rewrite leaves the file as it
                    // was; the rename stands either way — `AppFeature`'s S10 rename.
                    guard isRenamed else { return }
                    do {
                        try await GPXExporter.rewrite(rideId: id)
                    } catch {
                        logger.error("Rewriting the GPX of renamed ride \(id, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
                    }
                }

            case .editFailed:
                let id = state.summary.id
                return .run { [persistenceClient] send in
                    do {
                        let stats = try await persistenceClient.fetchRideStats(id)
                        await send(.editReverted(title: stats.title ?? "", notes: stats.notes))
                    } catch {
                        logger.error("Reading back ride \(id, privacy: .public) after a failed edit failed: \(error.localizedDescription, privacy: .public)")
                    }
                }

            case let .editReverted(title, notes):
                state.summary.title = title
                state.stats?.notes = notes
                return .none

            case .delegate(.addToAppleHealth):
                state.syncAwaitingUnlock = nil
                return .none

            case .destination, .segments, .delegate:
                return .none
            }
        }
        .ifLet(\.$destination, action: \.destination)
    }

    /// Sends the ride somewhere it isn't, or opens S12.1 when Strava needs reconnecting first: an
    /// unsent capsule, Retry, or the unlock either led to.
    private func sendRide(to destination: SyncDestination, in state: inout State) -> Effect<Action> {
        switch destination {
        case .appleHealth:
            // Drawn sent at once: the write is owed from here, as S10's close makes it.
            state.stats?.isHealthWorkoutOwed = true
            return .send(.delegate(.addToAppleHealth(rideId: state.summary.id)))
        case .service(.strava):
            guard state.syncedTo?.status != .notConnected else { return .send(.delegate(.reconnectStrava)) }
            state.isStravaActivityDeleted = false
            return .send(.delegate(.uploadToStrava(rideId: state.summary.id)))
        case .service:
            return .none
        }
    }
}

extension RideDetailFeature.Destination.State: Equatable {}
extension RideDetailFeature.Destination.Action: Equatable {}

/// S10's and S15's series, derived from the recorded track. Plain arithmetic, so it is tested
/// directly rather than through the charts.
enum RideDetailSeries {
    /// Elevation at `sampleCount` evenly spaced distances along the ride, the same
    /// distance-spaced profile S20 charts (`RouteGeometry.elevationProfile`). Nil for a ride
    /// with no drawable track, so the chart and the map agree about whether there is one —
    /// and for one with fewer than two valid altitudes to draw a profile from (#303).
    static func elevationProfile(_ points: [TrackPointDTO], sampleCount: Int) -> [Double]? {
        guard !RideMapThumbnail.drawableSegments(points).isEmpty else { return nil }
        let coordinates = points.map {
            RouteCoordinate(latitude: $0.latitude, longitude: $0.longitude, elevationMeters: $0.altitudeMeters)
        }
        return RouteGeometry.elevationProfile(coordinates, sampleCount: sampleCount)
    }

    /// How long an Apple Watch reading stands for the seconds after it. HealthKit delivers heart
    /// rate every few seconds to few minutes, and the recorder stamps a sample only on the second
    /// it arrives (`HeartRateFeature.State.isHeartRateRecordable`); past this, the rider is
    /// treated as having no reading rather than an old one.
    static let appleWatchHoldSeconds: TimeInterval = 300

    /// Seconds spent at each heart rate, for S10's zone breakdown (#249). A histogram rather
    /// than the readings themselves: the zones it is sorted into resolve after the track loads,
    /// and a few hundred entries is all a ride of any length needs. Empty when no second had a
    /// reading.
    ///
    /// Each recorded second counts once. A BLE strap reads every second, so a second without one
    /// is a dropout and counts for nothing. An Apple Watch sample stands for the seconds after it,
    /// up to `appleWatchHoldSeconds` and never across a pause. Counting only stamped seconds
    /// would credit a 2 h Watch ride with minutes of zone time.
    static func secondsByBPM(_ points: [TrackPointDTO]) -> [Int: Int] {
        var tally = HeartRateSecondsTally()
        points.forEach { tally.add($0) }
        return tally.secondsByBPM
    }

    /// Seconds in each zone, zone 1 first, against `zoneBounds` (zone 1 first). A reading below
    /// zone 1 counts as zone 1 and one above zone 5 as zone 5.
    static func zoneSeconds(_ secondsByBPM: [Int: Int], zoneBounds: [ClosedRange<Int>]) -> [Int] {
        var zones = Array(repeating: 0, count: zoneBounds.count)
        guard !zones.isEmpty else { return zones }
        for (bpm, seconds) in secondsByBPM {
            zones[zoneIndex(bpm, zoneBounds: zoneBounds)] += seconds
        }
        return zones
    }

    /// The zone `bpm` falls in, 0 for zone 1, against `zoneBounds` (zone 1 first): the highest zone
    /// whose floor it reaches, so a reading below zone 1 counts as zone 1. The rule the zone
    /// breakdowns and the map's heart rate coloring share.
    static func zoneIndex(_ bpm: Int, zoneBounds: [ClosedRange<Int>]) -> Int {
        zoneBounds.lastIndex { $0.lowerBound <= bpm } ?? 0
    }
}

/// `RideDetailSeries.secondsByBPM`, one track point at a time, so the live ride's Heart Rate
/// sheet (#145) counts the seconds S10 will count from the saved track, by the same rule.
struct HeartRateSecondsTally: Equatable, Sendable {
    private(set) var secondsByBPM: [Int: Int] = [:]
    /// The Apple Watch reading standing for the seconds after it.
    private var held: TrackPointDTO?

    /// A tally already holding `secondsByBPM`, for previews (S08's sample ride).
    init(secondsByBPM: [Int: Int] = [:]) {
        self.secondsByBPM = secondsByBPM
    }

    mutating func add(_ point: TrackPointDTO) {
        if let bpm = point.heartRateBPM {
            held = point.heartRateSource == .appleWatch ? point : nil
            secondsByBPM[bpm, default: 0] += 1
        } else if let reading = held, let bpm = reading.heartRateBPM,
                  reading.segmentIndex == point.segmentIndex,
                  point.timestamp.timeIntervalSince(reading.timestamp) <= RideDetailSeries.appleWatchHoldSeconds {
            secondsByBPM[bpm, default: 0] += 1
        }
    }

    /// Adds a resumed ride's seconds from before the kill (#393). Summing is exact: a held Watch
    /// reading never crosses a segment, and every point after a resume is in a newer one.
    mutating func add(secondsByBPM seconds: [Int: Int]) {
        secondsByBPM.merge(seconds, uniquingKeysWith: +)
    }
}
