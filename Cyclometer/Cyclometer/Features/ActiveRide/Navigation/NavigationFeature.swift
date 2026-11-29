import ComposableArchitecture
import Foundation
import os

// Stream live: Console.app / Xcode console, filter subsystem "xyz.acmeapps.ride".
private let logger = Logger.cyclometer(.navigation)

/// Follows the route a ride was started on (#197): places the rider on its polyline, tracks how
/// far along it they are, announces each turn at the rider's lead distance, and says when they
/// have left the route. Nothing reroutes — PRD §15 keeps that out of scope, so off-route is a
/// banner and no more.
///
/// `ActiveRideFeature` loads the route at `.task` and forwards each fix only while the route is
/// being followed (`isFollowingRoute`), so a free ride — and a ride with turn-by-turn off, whose
/// route is only drawn on the map — never reaches the matching at all.
///
/// # Where on the route the rider is
///
/// The obvious answer — the nearest point anywhere on the polyline — is wrong for every route that
/// passes the same place twice. An out-and-back lays both legs on one road, so a rider still riding
/// out is as near the way back, and snapping there skips everything in between. Four things keep
/// the match on the leg being ridden:
///
/// - **A window.** Once placed, the rider is matched only within `backWindowMeters` behind and
///   `forwardWindowMeters` ahead of the last match.
/// - **Direction.** While the GPS course means something (`courseSpeedFloorMPS`), a segment running
///   against it is not a candidate. Within 250 m of a turnaround the way back is inside the window,
///   and a rider who turns around short of the turnaround is on it; the course tells them apart.
/// - **Continuity.** Of what is left, the match that moves the rider least far from where they were
///   expected to be wins, not simply the nearest (`continuityWeight`). A stopped rider has no course,
///   and without this a metre of scatter could move them onto a later pass of the same road —
///   past turns they would then never be told about.
/// - **The first pass, not the nearest,** wherever there is no match to window around — ride start,
///   off-route, a relaunch mid-ride. It is searched from just behind `progressMeters`, which the
///   ride checkpoints to its `Ride` so that a relaunch resumes on the leg it was on.
///
/// # Loops
///
/// A loop's end is also its start, so arriving there is ambiguous: a rider who joined 200 m before
/// the end has not finished the loop by reaching it. A loop is finished only once the rider has
/// ridden at least half of it on this lap (`lapCoveredMeters`); short of that, the match
/// carries on round from the start, as the road does.
///
/// # When a turn is announced
///
/// PRD §8.6 allows ±10 m of the lead distance, and at 40 km/h a rider covers 11.1 m between fixes,
/// so announcing at the first fix inside the lead distance can be 11 m late. A turn is announced
/// instead at the fix nearer the lead point than the next one is expected to be: when what remains
/// beyond the lead distance is at most half the ground the next fix will cover. That halves the
/// worst case to 5.6 m at 40 km/h, early or late.
@Reducer
struct NavigationFeature {

    /// How far behind the last match the next may land. Enough for GPS scatter and a rider rolling
    /// back at a junction, which move the match metres, not hundreds.
    static let backWindowMeters = 100.0

    /// How far ahead of the last match the next may land — dozens of fixes' riding, so a run of
    /// dropped fixes cannot outpace it, and still a short stretch of any real route.
    static let forwardWindowMeters = 500.0

    /// Further than this from the route counts against being on it.
    static let offRouteMeters = 50.0

    /// How many fixes in a row have to miss the route before the rider is told. At CoreLocation's
    /// 1 Hz the fifth lands within PRD §8.6's five seconds of leaving, and a few fixes of scatter
    /// past 50 m never raise it.
    static let offRouteConsecutiveFixes = 5

    /// How many fixes in a row have to find the route before a rider who left it is back on it.
    ///
    /// The flap a rider running 40–50 m out would otherwise cause, handled the same way leaving
    /// the route is. It used to be handled with a tighter radius — 30 m against off-route's 50 —
    /// which cost the rider the 20 m of riding in between, seconds in which the app still said
    /// they were off a route they were on. Two fixes is a second.
    static let rejoinConsecutiveFixes = 2

    /// Within this of the end, the route is done: no more turns, and riding on past the finish —
    /// home, say — is not being off-route.
    static let arrivalMeters = 30.0

    /// How close a route's two ends have to be for it to be a loop — the distance a fix is matched
    /// within, so a rider at a loop's start is within reach of its end as well.
    static let loopClosureMeters = 50.0

    /// Below this the GPS course is noise, and matching ignores which way a leg runs. 2 m/s is
    /// 7 km/h: slower than anyone rides, faster than anyone standing still reads.
    static let courseSpeedFloorMPS = 2.0

    /// How much moving along the route counts against a match, in metres of offset per metre moved
    /// from where the rider was expected to be. A tenth: a 400 m jump onto the other leg of an
    /// out-and-back costs 40 m, far more than the few metres separating the legs, while a genuine
    /// 20 m between fixes costs 2 m, inside what a fix's own offset varies by.
    static let continuityWeight = 0.1

    /// CoreLocation's delivery interval on iPhone. Turn timing splits the difference against the
    /// ground the next fix is expected to cover in it; fixes arriving faster only bring the next
    /// one nearer, which keeps the error inside the same bound.
    static let expectedFixInterval: TimeInterval = 1

    /// How close to the turn the instruction comes down: the rider keeps it all the way in.
    ///
    /// It used to be a flat four seconds, which at a 100 m lead took the instruction away with
    /// 90 m still to ride — the rider was shown the turn and then left to remember it.
    static let instructionClearanceMeters = Measurement(value: 10, unit: UnitLength.feet)
        .converted(to: .meters).value

    /// How long the overlay outlives the last fix. Re-armed by every fix that still has the turn
    /// ahead (`instructionFallback`), so it measures silence from CoreLocation rather than time
    /// since the announcement — a rider stopped at a light short of their turn keeps the
    /// instruction, and a dead GPS cannot leave it covering the dashboard for the rest of the ride.
    static let instructionFallbackDuration: Duration = .seconds(120)

    /// A turn nearer than this is not news. The rider is in the junction; announcing it now
    /// startles rather than informs, and the tone lands after the decision.
    ///
    /// Reachable by rejoining the route right at a turn, which is exactly what happened on the
    /// ride that prompted this: an announcement 2.5 m out, at a 100 m lead.
    ///
    /// Well under `TurnDerivation.minimumSeparationMeters`, and it has to be: that is the closest
    /// two maneuvers are allowed to be, so a floor at 25 m would silence the second turn of every
    /// staggered junction — the fix that steps past the first lands a few metres beyond it, and
    /// the second is inside the floor from then on.
    static let minimumAnnounceDistanceMeters = 10.0

    /// PRD §8.6's wording.
    static let offRouteBannerText = "Off route"

    /// What the overlay says for a turn: the cue's own words when the file gave some, which already
    /// read as an instruction ("Turn left onto County Road S"), otherwise the direction.
    ///
    /// No distance. The overlay appears at the lead distance and stays up until the rider is on
    /// the turn, so a distance frozen into its text would be wrong within a second; W9 (#200) is
    /// where a live one belongs.
    static func instructionText(for maneuver: Maneuver) -> String {
        if let name = maneuver.name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            return name
        }
        switch maneuver.direction {
        case .left: return "Turn left"
        case .right: return "Turn right"
        case .slightLeft: return "Bear left"
        case .slightRight: return "Bear right"
        case .uTurn: return "Make a U-turn"
        }
    }

    @Dependency(\.persistenceClient) var persistenceClient
    @Dependency(\.continuousClock) var clock

    @ObservableState
    struct State: Equatable {
        /// Read-only: the rider's lead distance and whether they have turn-by-turn on.
        @SharedReader(.appPreferences) var preferences
        /// Nil for a free ride, until the route has loaded, and for a route that no longer exists.
        var activeRoute: NavigationRoute? = nil
        /// How far along the route the rider last matched, in metres.
        ///
        /// Checkpointed to the `Ride` and restored on relaunch, where it is the floor the first
        /// search looks from — which is what puts a rider resumed on the way back of an out-and-back
        /// on the way back. Kept, not cleared, while off-route: it is also where rejoining searches
        /// from.
        var progressMeters: Double? = nil
        /// The segment of the last match *this session*. Nil until one is made — including after a
        /// relaunch, where `progressMeters` is restored but not yet confirmed by a fix.
        var snappedIndex: Int? = nil
        /// How much of the route the rider has actually covered on this lap, in metres. What
        /// finishing a loop is measured against.
        ///
        /// Only ground ridden *on* the route counts: it grows by the gap between one on-route fix
        /// and the next, and a rejoin after off-route adds nothing, because a rider who left the
        /// route at 200 m and came back at 2 km did not ride the 1.8 km in between.
        ///
        /// This used to be "where the lap began", subtracted from the current progress — which
        /// measures the rider's span along the route rather than their riding, and is wrong in
        /// both directions. It let a rider who bailed 200 m into a loop and came back to the start
        /// be told they had finished it, so a rejoin reset it; and the reset then made a loop
        /// uncompletable after any detour in its back half, which is what a real ride hit: round a
        /// closed road at 4.6 km of a 6.9 km loop, and the finish never arrived.
        var lapCoveredMeters = 0.0
        /// Index into `activeRoute.maneuvers` of the next turn ahead; `maneuvers.count` once past
        /// the last. Only goes back when a loop comes round to its start again.
        var nextManeuverIndex = 0
        /// The turn whose alert has fired and which the rider has not yet passed. Wheel calibration
        /// stands down while this is set (PRD §8.9).
        var announcedManeuverIndex: Int? = nil
        var offRouteStreak = 0
        /// Consecutive fixes that have found the route while off it. Reset by any that misses.
        var rejoinStreak = 0
        var isOffRoute = false
        var isRouteComplete = false
        /// The turn on the dashboard's centred overlay, nil when hidden — the maneuver rather than
        /// its text, so the overlay can draw its arrow.
        var turnInstruction: Maneuver? = nil

        /// Whether fixes are being matched to the route at all: there is one, and the rider has
        /// turn-by-turn on (#197 review). Off, the route is only drawn on the map — no turns, no
        /// off-route.
        var isFollowingRoute: Bool { activeRoute != nil && preferences.isTurnByTurnEnabled }

        var nextManeuver: Maneuver? {
            guard let maneuvers = activeRoute?.maneuvers, maneuvers.indices.contains(nextManeuverIndex)
            else { return nil }
            return maneuvers[nextManeuverIndex]
        }

        /// Along the route to the next turn, or nil when there is none or the rider is not on the
        /// route to measure from. W9 (#200) reads this.
        var distanceToNextTurnMeters: Double? {
            guard let nextManeuver, let progressMeters, snappedIndex != nil, !isOffRoute, !isRouteComplete
            else { return nil }
            return nextManeuver.distanceAlongRouteMeters - progressMeters
        }

        var isTurnAlertActive: Bool { announcedManeuverIndex != nil }

        /// How far along the route the rider is, 0–1: where W18 splits ridden from ahead (#387),
        /// and the S05.3 mini-player's ring (#404).
        /// Nil while fixes aren't matched to the route, so with turn-by-turn off nothing is marked
        /// ridden rather than a stale restored position.
        var routeProgressFraction: Double? {
            guard isFollowingRoute, let progressMeters, let total = activeRoute?.totalDistanceMeters, total > 0
            else { return nil }
            return isRouteComplete ? 1 : min(max(progressMeters / total, 0), 1)
        }

        /// Along the route to its finish, in metres: W19 and W20 (#461). Nil and 0 by
        /// `routeProgressFraction`'s rules. Off route it holds the last match, as `progressMeters`
        /// does; on a loop joined near its end, the wrap takes it back to the full lap.
        var remainingDistanceMeters: Double? {
            guard isFollowingRoute, let progressMeters, let total = activeRoute?.totalDistanceMeters, total > 0
            else { return nil }
            return isRouteComplete ? 0 : max(total - progressMeters, 0)
        }

        /// The climb the rider is on or the next one ahead: W22 (#463). Nil by
        /// `remainingDistanceMeters`' rules, and `.noClimbAhead` once the route is complete. Off route it
        /// holds the last match, as `progressMeters` does.
        var climbReading: ClimbReading? {
            guard isFollowingRoute, let progressMeters, let route = activeRoute else { return nil }
            return isRouteComplete ? .noClimbAhead : .at(progressMeters: progressMeters, climbs: route.climbs)
        }
    }

    enum Action: Equatable {
        /// Sent by `ActiveRideFeature.task` for a ride that has a route, fresh or resumed.
        case loadRoute(UUID)
        case routeLoaded(NavigationRoute?)
        case locationUpdated(LocationUpdate)
        case instructionDismissed
        case delegate(Delegate)

        @CasePathable
        enum Delegate: Equatable {
            /// A turn has just been announced — once per announcement, so again for a turn a rejoin
            /// announces again. `ActiveRideFeature` hands it to `AlertOrchestratorFeature`, which plays
            /// its tone unless radar has the speaker (#198).
            case turnAnnounced(Maneuver.Direction)
        }
    }

    private enum CancelID { case instructionTimer }

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .loadRoute(let id):
                // In the effect rather than the reducer: decoding the polyline and deriving its
                // turns walks every point, and a route can have tens of thousands.
                return .run { [persistenceClient] send in
                    do {
                        guard let detail = try await persistenceClient.fetchRoute(id) else {
                            // A `Ride.routeId` may legitimately outlive its route.
                            logger.notice("route \(id, privacy: .public) no longer exists — riding without navigation")
                            await send(.routeLoaded(nil))
                            return
                        }
                        guard let route = NavigationRoute(detail: detail) else {
                            logger.notice("route \(id, privacy: .public) has too few points to follow")
                            await send(.routeLoaded(nil))
                            return
                        }
                        await send(.routeLoaded(route))
                    } catch {
                        logger.error(
                            "route \(id, privacy: .public) failed to load: \(error.localizedDescription, privacy: .public) — riding without navigation"
                        )
                        await send(.routeLoaded(nil))
                    }
                }

            case .routeLoaded(let route):
                state.activeRoute = route
                guard let route else { return .none }
                // A resumed ride already rode this lap's ground before the kill, so a relaunch
                // late in a loop still finishes it at the end.
                if let resumed = state.progressMeters, state.lapCoveredMeters == 0 {
                    state.lapCoveredMeters = resumed
                }
                logger.notice(
                    """
                    route loaded — \(route.maneuvers.count, privacy: .public) turns over \
                    \(route.totalDistanceMeters, format: .fixed(precision: 0), privacy: .public) m\
                    \(route.isLoop ? ", a loop" : "", privacy: .public)
                    """
                )
                return .none

            case .locationUpdated(let update):
                return follow(update, &state)

            case .instructionDismissed:
                state.turnInstruction = nil
                return .none

            case .delegate:
                return .none
            }
        }
    }

    // MARK: - Following

    private func follow(_ update: LocationUpdate, _ state: inout State) -> Effect<Action> {
        // A negative accuracy is CoreLocation saying the position itself is meaningless
        // (`GPSFixFilter`). A merely poor one still counts: under tree cover accuracy can stay poor
        // for minutes, and navigation that paused for it would stop announcing turns just where the
        // road is hardest to read.
        guard state.isFollowingRoute, let route = state.activeRoute, !state.isRouteComplete,
              update.horizontalAccuracy > 0
        else { return .none }

        guard let match = match(update, on: route, state) else { return missedRoute(&state) }
        let progress = match.projection.distanceAlongRouteMeters

        if state.isOffRoute {
            // One fix finding the route again is not a rejoin; `rejoinConsecutiveFixes` are.
            state.rejoinStreak += 1
            guard state.rejoinStreak >= Self.rejoinConsecutiveFixes else { return .none }
        }

        if state.isOffRoute || state.snappedIndex == nil || match.wrapped {
            // Read out first: `Logger`'s interpolations are escaping autoclosures, and cannot
            // capture an `inout` parameter.
            let event = match.wrapped ? "round the loop" : state.isOffRoute ? "back on route" : "on route"
            logger.notice(
                "\(event, privacy: .public) at \(progress, format: .fixed(precision: 0), privacy: .public) m"
            )
        }
        // The overlay's fate, decided before the wrap below clears `announcedManeuverIndex` and
        // before the loop further down steps past the turns now behind the rider — between them
        // they take away what says which turn is on screen.
        let instruction = updateInstruction(at: progress, on: route, wrapped: match.wrapped, &state)

        // Only ground ridden on the route counts toward the lap: the step from the last on-route
        // fix to this one. A first match, a rejoin and the moment a loop comes round all start
        // from where the rider is rather than crediting the gap.
        if match.wrapped {
            state.lapCoveredMeters = 0
        } else if !state.isOffRoute, state.snappedIndex != nil, let previous = state.progressMeters {
            state.lapCoveredMeters += max(0, progress - previous)
        }
        if match.wrapped {
            // A new lap: every turn from here on is ahead again.
            state.nextManeuverIndex = route.maneuvers.firstIndex { $0.distanceAlongRouteMeters > progress }
                ?? route.maneuvers.count
            state.announcedManeuverIndex = nil
        }
        state.isOffRoute = false
        state.offRouteStreak = 0
        state.rejoinStreak = 0
        state.progressMeters = progress
        state.snappedIndex = match.projection.segmentIndex

        // Past every turn now behind the rider — including any a rejoin or a relaunch skipped over,
        // which go unannounced because they are behind.
        while let maneuver = state.nextManeuver, maneuver.distanceAlongRouteMeters <= progress {
            if state.announcedManeuverIndex == state.nextManeuverIndex { state.announcedManeuverIndex = nil }
            state.nextManeuverIndex += 1
        }

        if hasFinished(at: progress, on: route, covered: state.lapCoveredMeters) {
            state.isRouteComplete = true
            state.announcedManeuverIndex = nil
            state.turnInstruction = nil
            logger.notice("route complete")
            return .cancel(id: CancelID.instructionTimer)
        }
        return .merge(instruction, announceTurnIfDue(speed: update.speed, &state))
    }

    /// What becomes of the overlay on this fix. It comes down once the rider is within
    /// `instructionClearanceMeters` of the turn it shows — which is what replaced its four-second
    /// timer — and while the turn is still ahead its fallback is re-armed, so that timer only ever
    /// fires when fixes have stopped coming.
    private func updateInstruction(
        at progress: Double, on route: NavigationRoute, wrapped: Bool, _ state: inout State
    ) -> Effect<Action> {
        guard state.turnInstruction != nil else { return .none }

        let done: Bool
        if wrapped {
            // Coming round a loop puts the turn on screen behind the rider without their ever
            // having reached it. Nothing else here would take it down: the wrap is about to clear
            // the index that says which turn it is.
            done = true
        } else if let announced = state.announcedManeuverIndex,
                  route.maneuvers.indices.contains(announced) {
            done = route.maneuvers[announced].distanceAlongRouteMeters - progress
                <= Self.instructionClearanceMeters
        } else {
            done = true
        }
        guard !done else {
            state.turnInstruction = nil
            return .cancel(id: CancelID.instructionTimer)
        }
        return instructionFallback()
    }

    /// Takes the overlay down when no fix ever brings the rider to the turn. Re-armed by every fix
    /// that leaves the turn ahead, so what it actually measures is silence from CoreLocation —
    /// a rider held at a light 100 m short of their turn keeps the instruction.
    private func instructionFallback() -> Effect<Action> {
        .run { send in
            try await clock.sleep(for: Self.instructionFallbackDuration)
            await send(.instructionDismissed)
        }
        .cancellable(id: CancelID.instructionTimer, cancelInFlight: true)
    }

    /// A place on the route for a fix, and whether reaching it went round the end of a loop.
    private struct Match {
        var projection: RouteGeometry.Projection
        var wrapped = false
    }

    /// Where this fix puts the rider on the route, or nil when it puts them nowhere on it.
    private func match(_ update: LocationUpdate, on route: NavigationRoute, _ state: State) -> Match? {
        let point = RouteCoordinate(
            latitude: update.coordinate.latitude,
            longitude: update.coordinate.longitude,
            elevationMeters: nil
        )
        let course = update.course

        guard let progress = state.progressMeters, state.snappedIndex != nil, !state.isOffRoute else {
            return RouteGeometry.passes(
                of: point,
                onto: route.coordinates,
                cumulative: route.cumulativeDistances,
                fromMeters: max(0, (state.progressMeters ?? 0) - Self.backWindowMeters),
                within: Self.offRouteMeters,
                heading: course,
                limit: 1
            ).first.map { Match(projection: $0) }
        }

        let total = route.totalDistanceMeters
        let reach = progress + Self.forwardWindowMeters
        var candidates = RouteGeometry.candidates(
            of: point,
            onto: route.coordinates,
            cumulative: route.cumulativeDistances,
            alongRoute: (progress - Self.backWindowMeters)...reach,
            heading: course
        ).map { (match: Match(projection: $0), along: $0.distanceAlongRouteMeters) }
        // Round the end of a loop and on from its start, counted a lap further along.
        if route.isLoop, reach > total {
            candidates += RouteGeometry.candidates(
                of: point,
                onto: route.coordinates,
                cumulative: route.cumulativeDistances,
                alongRoute: 0...(reach - total),
                heading: course
            ).map { (match: Match(projection: $0, wrapped: true), along: $0.distanceAlongRouteMeters + total) }
        }

        let expected = progress + max(update.speed, 0) * Self.expectedFixInterval
        func cost(_ candidate: (match: Match, along: Double)) -> Double {
            candidate.match.projection.offsetMeters + Self.continuityWeight * abs(candidate.along - expected)
        }
        return candidates
            .filter { $0.match.projection.offsetMeters <= Self.offRouteMeters }
            .min { cost($0) < cost($1) }?
            .match
    }

    /// Whether a match this far along finishes the route. A loop's end is also its start, so there
    /// it takes having ridden at least half the loop on this lap; anywhere else, arriving is enough.
    private func hasFinished(at progress: Double, on route: NavigationRoute, covered: Double) -> Bool {
        guard progress >= route.totalDistanceMeters - Self.arrivalMeters else { return false }
        guard route.isLoop else { return true }
        return covered >= route.totalDistanceMeters / 2
    }

    /// A fix that puts the rider nowhere on the route. It counts toward off-route and moves nothing
    /// else: the last match stays where the rider was last known to be.
    private func missedRoute(_ state: inout State) -> Effect<Action> {
        // A rejoin has to be consecutive fixes, so a miss among them starts the count over.
        state.rejoinStreak = 0
        guard !state.isOffRoute else { return .none }
        state.offRouteStreak += 1
        guard state.offRouteStreak >= Self.offRouteConsecutiveFixes else { return .none }
        state.isOffRoute = true
        // The turn ahead is not ahead of a rider who has left the route. If they come back before
        // it, rejoining announces it again.
        state.announcedManeuverIndex = nil
        state.turnInstruction = nil
        let lastOnRoute = state.progressMeters ?? 0
        logger.notice("off route — last on it at \(lastOnRoute, format: .fixed(precision: 0), privacy: .public) m")
        return .cancel(id: CancelID.instructionTimer)
    }

    private func announceTurnIfDue(speed: Double, _ state: inout State) -> Effect<Action> {
        guard let distance = state.distanceToNextTurnMeters,
              let maneuver = state.nextManeuver,
              state.announcedManeuverIndex != state.nextManeuverIndex,
              // Too close to be news. Nothing marks it announced: the turn simply goes by
              // unannounced, and the loop in `follow` steps past it like any other.
              distance >= Self.minimumAnnounceDistanceMeters
        else { return .none }
        let lead = state.preferences.turnLeadDistanceMeters
        // See "When a turn is announced" above. An unknown speed (CoreLocation's -1) predicts no
        // movement, which falls back to announcing at the first fix inside the lead distance.
        guard distance - lead <= max(speed, 0) * Self.expectedFixInterval / 2 else { return .none }

        let index = state.nextManeuverIndex
        state.announcedManeuverIndex = index
        state.turnInstruction = maneuver
        logger.notice(
            """
            turn \(index, privacy: .public) announced \
            \(distance, format: .fixed(precision: 1), privacy: .public) m out \
            (lead \(lead, format: .fixed(precision: 0), privacy: .public) m)
            """
        )
        return .merge(
            // Its tone (#198): the parent hands it to the orchestrator, which decides whether it sounds.
            .send(.delegate(.turnAnnounced(maneuver.direction))),
            instructionFallback()
        )
    }
}

/// A route as navigation follows it: its polyline, how far along it each point lies, and its
/// turns — worked out once when the ride loads it, so no fix pays for any of it.
///
/// One value rather than separate fields, because none of them means anything without the others.
extension LocationUpdate {
    /// The direction of travel, degrees from true north, when the fix has one that means something:
    /// nil for CoreLocation's -1 ("no course") and below `NavigationFeature.courseSpeedFloorMPS`,
    /// where it is noise. Route matching and W10's wind arrow (#150) both read it.
    var course: Double? {
        heading >= 0 && speed >= NavigationFeature.courseSpeedFloorMPS ? heading : nil
    }
}

struct NavigationRoute: Equatable, Sendable {
    let coordinates: [RouteCoordinate]
    let cumulativeDistances: [Double]
    let maneuvers: [Maneuver]
    /// Whether the route ends where it starts (`NavigationFeature.loopClosureMeters`), so that its
    /// end is also its start. An out-and-back is one too.
    let isLoop: Bool
    /// The route's elevation at `elevationProfileSamples` even distances, start to finish — W18's
    /// profile (#387) — or nil for a file with no `<ele>`. Here so no frame pays for it.
    let elevationProfile: [Double]?
    /// The route's categorized climbs in ride order (#463), from the analysis S20 shows, or found at
    /// load for a route that has none stored yet: W22's.
    let climbs: [RouteClimb]
    /// A cached Strava route (#634): none of its points go to WeatherKit, so the ride has no
    /// rain-ahead check and no wind along it (PRD §8.12, OQ-S4).
    let isStravaRoute: Bool

    var totalDistanceMeters: Double { cumulativeDistances.last ?? 0 }

    /// Nil for a polyline with no segment to follow: a one-point GPX imports fine
    /// (`GPXRouteImporter` rejects only an empty one).
    init?(coordinates: [RouteCoordinate], maneuvers: [Maneuver], terrain: RouteTerrainAnalysis? = nil,
          isStravaRoute: Bool = false) {
        guard coordinates.count > 1 else { return nil }
        self.isStravaRoute = isStravaRoute
        self.coordinates = coordinates
        self.cumulativeDistances = RouteGeometry.cumulativeDistances(coordinates)
        self.maneuvers = maneuvers
        self.isLoop = Self.isLoop(coordinates)
        self.elevationProfile = RouteGeometry.elevationProfile(coordinates, sampleCount: Self.elevationProfileSamples)
        self.climbs = RouteClimb.climbs(of: terrain, on: coordinates)
    }

    /// Whether `coordinates` end within `NavigationFeature.loopClosureMeters` of where they start:
    /// `isLoop`'s rule, shared with S20's wind map (#561), which samples a route without loading it.
    static func isLoop(_ coordinates: [RouteCoordinate]) -> Bool {
        guard let first = coordinates.first, let last = coordinates.last else { return false }
        return RouteGeometry.distanceMeters([first, last]) <= NavigationFeature.loopClosureMeters
    }

    /// Twice the 2×1 watermark's resolution (`Watermark.bucketCount`): a route is often
    /// longer than an hour's riding, and its climbs shouldn't blur into one.
    static let elevationProfileSamples = 120

    /// Derives the turns (#192) here, at load, rather than reading a stored copy — there is none,
    /// so a fix to the derivation reaches routes imported before it.
    init?(detail: RouteDetail) {
        self.init(
            coordinates: detail.coordinates,
            maneuvers: TurnDerivation.maneuvers(for: detail),
            terrain: detail.summary.terrain,
            isStravaRoute: detail.summary.isStravaRoute
        )
    }
}
