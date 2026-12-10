import ComposableArchitecture
import Foundation
import os

// Stream live: Console.app / Xcode console, filter subsystem "xyz.acmeapps.ride".
private let logger = Logger.cyclometer(.recording)
/// Rate limits for the "max speed refused" line (#540), one per verdict, so a benign
/// `noRecentReading` line can't hide an isolated accuracy or acceleration refusal. Diagnostic
/// only, so they live outside `State`: process-wide, at most one line a minute per verdict.
private let maxRefusalLogGates = LockIsolated([MaxSpeedGate.Verdict: LogSampleGate]())

enum RideRecordingState: Equatable, Sendable {
    case idle, active, paused, ended
}

/// The dashboard's active HR source (#161). BLE always wins when both are present;
/// see `ActiveRideFeature.State.hrSource`.
enum HRSource: Equatable, Sendable {
    case none, bleStrap, healthKit
}

/// A HealthKit HR reading plus when it arrived, so a reading that's gone stale can be
/// told apart from a fresh one (#161). Bundled into one Optional rather than two
/// separately-nullable fields — a bpm and a timestamp that must always be set or
/// cleared together are one invariant as a struct instead of two to keep in sync.
struct HealthKitHRSample: Equatable, Sendable {
    let bpm: Int
    let receivedAt: Date
}

/// The last reading worth showing, kept alive for `hrHoldWindow` after the strap stops
/// producing one (#221) so a one-second contact loss doesn't blank the hero number.
///
/// Carries its zone rather than re-deriving it on read: the zone came from the rider's
/// profile at the instant the reading landed, and recomputing it later would let a
/// profile edit retroactively re-colour a value already on screen.
///
/// Display-only. `makeTrackPoint` deliberately ignores this — a per-second time series
/// that repeated a held value would be fabricating measurements the strap never took.
struct HeldHeartRate: Equatable, Sendable {
    let bpm: Int
    let zone: Int
    let heldSince: Date
}

@Reducer
struct ActiveRideFeature {

    /// Consecutive stationary seconds while active before the ride auto-ends.
    /// "Stationary" is `stationarySpeedMPS`, not literally zero (#262).
    /// PRD §8.8: "Auto-end if speed = 0 for > 5 minutes (configurable, default on)".
    static let autoEndZeroSpeedSeconds = 300

    /// Consecutive stationary seconds while active before the ride auto-pauses
    /// (S12, #102). Shorter than auto-end on purpose — this is the stoplight case,
    /// not the abandoned-ride case, and it fires first: reaching `.paused` freezes
    /// `zeroSpeedSeconds`, so auto-end cannot trigger from a stop auto-pause already
    /// caught. No PRD-specified threshold exists; chosen to match a brief stop.
    static let autoPauseZeroSpeedSeconds = 10
    /// Wall-clock window of altitude samples retained for the cadence and heart-rate sheets'
    /// elevation watermark. Matches `CadenceFeature.historyWindow` on purpose: each series
    /// shares one time axis with elevation, so elevation must cover the span its trace does.
    static let altitudeHistoryWindow: TimeInterval = CadenceFeature.historyWindow

    /// At or below this speed the rider counts as stopped (#262).
    ///
    /// Not zero: a stationary iPhone's GPS still reports 0.02–0.04 m/s of noise, so the
    /// `speedMPS == 0` this replaced was never true in the field and auto-pause never
    /// fired once — ride 2026-09-20 had to be paused by hand after minutes at or under
    /// 0.2 m/s. 0.5 m/s (1.8 km/h) sits well above that noise floor and well below any
    /// real pedalling, including a slow uphill grind.
    static let stationarySpeedMPS: Double = 0.5

    /// The speed a ride must reach to auto-resume itself (#262).
    ///
    /// Deliberately higher than `stationarySpeedMPS`: with a single threshold, one noise
    /// sample a hair above it would un-pause the ride the tick after auto-pause caught
    /// it, and the two would chatter at the boundary for the whole stop. The gap between
    /// them is that hysteresis. 1.0 m/s (3.6 km/h) is a rider who has actually started
    /// moving, not one being nudged in a queue.
    static let movingSpeedMPS: Double = 1.0

    /// The oldest fix whose speed may keep a wheel sensor's zero off the auto-pause count (#623).
    ///
    /// `SpeedFeature` holds the last GPS speed with no time limit (#383), and iOS can stop sending
    /// fixes for 19 s while moving. Without this bound, a rider who stopped where fixes don't return
    /// would keep a moving speed forever, and auto-pause would never fire. Fixes arrive about once
    /// a second, so 3 s covers a late one, and delays auto-pause at most 3 s once they stop.
    static let movingGPSFixMaxAge: TimeInterval = 3

    /// The most stopped seconds in a row that GPS may keep off the auto-pause count (#623).
    ///
    /// A frozen wheel recovers within 9 s on the rides on record. A wheel that reads 0 for longer
    /// while GPS moves is likely not turning at all: the bike is on a rack or being carried with
    /// the ride still running. Past this cap those seconds count again, so auto-pause fires
    /// `autoPauseZeroSpeedSeconds` later instead of never. 30 s is over three times the longest
    /// freeze seen.
    static let maxGPSMovingVetoSeconds = 30

    /// Fixes in a row for which `isGPSMoving` must hold before GPS may resume a pause the wheel
    /// sensor's zero is keeping (#643). Two, so one stray fix at a light can't undo a real stop
    /// (#262's argument), against a sensor that still reads 0. Fixes arrive about once a second, so
    /// this costs about a second: on ride 2026-11-21 GPS first had the rider moving 3–4 s before the
    /// frozen wheel read moving.
    static let gpsResumeFixCount = 2

    /// The GPS speed those fixes must reach (#643): higher than `movingSpeedMPS`, which walking
    /// pace (about 1.4 m/s) clears. A rider who walks away from the bike at a stop must not resume
    /// the ride against a wheel reading 0; a wheel that reads moving still resumes it at
    /// `movingSpeedMPS`. The floor wheel calibration takes GPS speed from
    /// (`WheelCalibration.minMovingSpeedMPS`); on ride 2026-11-21 GPS cleared it at :15 at both
    /// stops quoted in #643, three and four seconds before the wheel read moving.
    static let gpsResumeSpeedMPS: Double = 2.0

    /// The closest two recorded track points may be (#582): half the 1 s tick.
    ///
    /// The tick can fire twice in a row. When the 1 s timer wakes more than one interval late,
    /// swift-clocks' `_AsyncTimerSequence.nextDeadline` (swift-async-algorithms' code) rounds
    /// to a deadline that has already passed, so one extra tick lands at once. It happens after
    /// a suspended process or a busy main actor. Both ticks stamp `date.now`, so they record two
    /// points a few ms apart, right after a multi-second gap. A GPX consumer that takes speed
    /// from time deltas reads a huge spike there.
    static let minimumTrackPointSpacing: TimeInterval = 0.5

    /// How long after a manual pause Resume When Moving may undo it without the ride having read
    /// as stopped (#504). Long enough for a bike to roll to a stop after a Pause tapped while
    /// coasting (#267); short enough that a rider who paused while riding and rode on loses at
    /// most this much of the ride — ride 2026-10-30 lost 6.5 minutes waiting for a stop.
    static let manualPauseGraceSeconds: TimeInterval = 15

    /// How old a HealthKit HR sample can be and still count as "live" (#161).
    /// `HealthKitClient.heartRateStream()`'s own doc comment: outside an active workout
    /// the Watch's HR writes land minutes apart, so this can't be tight enough to
    /// require near-continuous samples without defeating the fallback's entire point —
    /// but it still has to reject a reading old enough that showing it as current would
    /// mislead the rider. Five minutes is the balance chosen between those two.
    static let healthKitHRStalenessWindow: TimeInterval = 5 * 60

    /// How long the last good BLE reading stays on screen after the strap stops
    /// producing one (#221).
    ///
    /// Sized from ride 2026-09-08, where a healthy TICKR notifying at a steady 1 Hz
    /// still sent `bpm 0` — its no-contact sentinel — on 27% of packets, in runs whose
    /// lengths clustered at 1, 2 and 5 samples. Five seconds absorbs those without
    /// hiding a strap that has genuinely stopped reading: past it the rider sees `—`
    /// and knows to adjust the strap. Longer would start passing off a stale number as
    /// current, which is the failure this must not trade into.
    static let hrHoldWindow: TimeInterval = 5

    /// How long after a strap connects its readings are discarded (#221).
    ///
    /// A TICKR's first packets after a connection are its internal averaging window
    /// refilling, not the rider: the 2026-09-08 reconnect produced `41, 70, 67, 77, 85,
    /// 85, 98, 113, 135` over nine seconds while the rider held a steady climb. Ten
    /// seconds covers that ramp. It costs nothing at a normal ride start — pairing
    /// completes during the start sheet, seconds before `.task` begins recording, so
    /// the window has already elapsed by the first `.elapsedTick`.
    ///
    /// Applied at the pairing transition rather than to zero-recovery generally, which
    /// would be the wrong shape: every non-reconnect recovery in that ride resumed at a
    /// plausible value on its very first sample.
    static let hrWarmUpWindow: TimeInterval = 10

    @Dependency(\.continuousClock) var clock
    @Dependency(\.bleHRClient) var bleHRClient
    @Dependency(\.variaRadarClient) var variaRadarClient
    @Dependency(\.bleCSCClient) var bleCSCClient
    @Dependency(\.locationClient) var locationClient
    @Dependency(\.altimeterClient) var altimeterClient
    @Dependency(\.permissionsClient) var permissionsClient
    @Dependency(\.healthKitClient) var healthKitClient
    @Dependency(\.date) var date
    @Dependency(\.uuid) var uuid
    @Dependency(\.persistenceClient) var persistenceClient
    @Dependency(\.rideDataBuffer) var rideDataBuffer
    @Dependency(\.rideEndIntentClient) var rideEndIntentClient
    @Dependency(\.audioClient) var audioClient

    @ObservableState
    struct State: Equatable {
        /// The persisted `Ride`'s id (#171). A fresh ride's row already exists: S05.1 writes it
        /// before the ride starts (#344) and hands over this id. `State(resuming:)` (#175) sets
        /// an existing Ride's.
        var rideId: UUID = UUID()
        /// The route this ride follows, nil for a free ride (#196): chosen on S05.1 and written to
        /// the `Ride` with its row, which is what S20's Previous Rides reads back.
        /// A resumed ride reads it back from its `Ride` (`State(resuming:)`, #197), so a ride
        /// killed mid-route comes back still navigating.
        var route: RouteReference? = nil
        var recordingState: RideRecordingState = .idle
        var elapsedSeconds: Int = 0
        var heartRateBPM: Int = 0
        var hrZone: Int = 0
        /// Count of non-zero bpm readings applied to `heartRateBPM`, paired with
        /// `hrSampleSum` (#171).
        var hrSampleCount: Int = 0
        var hrSampleSum: Double = 0
        var maxHeartRateBPM: Int = 0
        /// Recorded seconds at each bpm, for the Heart Rate sheet's time in zone (#145). Fed the
        /// track points the recorder writes, by S10's rule, so the sheet shows what S10 will.
        /// A ride resumed after a crash adds its saved track's seconds (`.heartRateSeeded`, #393).
        var hrSecondsTally = HeartRateSecondsTally()
        /// Heart-rate readings from the last `CadenceFeature.historyWindow`, behind W4's watermark,
        /// its trend and the Heart Rate sheet's chart (#145) — cadence's history, for heart rate.
        /// Every displayed reading, recording or not, as `CadenceFeature.State.cadenceSamples`.
        var hrSamples: [HeartRateSample] = []
        var isHRPaired: Bool = false
        /// HealthKit-resolved terms fetched once at ride start (#160), threaded into
        /// every `riderProfile` resolver call below instead of the defaulted `nil`.
        var healthRestingBPM: Int? = nil
        var healthMaxBPM: Int? = nil
        /// Health's preferred zones as ceilings (#238), the middle term of every zone boundary.
        var healthZoneCeilingsBPM: [Int]? = nil
        /// Live HR shadow value from HealthKit (#161), kept fresh even while BLE is
        /// the displayed source — mirrors `SpeedFeature.State.latestGPSSpeedMPS` — so a
        /// BLE disconnect has something to promote to immediately. `nil` both when
        /// nothing has arrived yet and once a sample ages out (see
        /// `healthKitHRStalenessWindow`) — the two are indistinguishable from here on
        /// out, which is correct: neither is safe to show as a live reading.
        var healthKitHRSample: HealthKitHRSample? = nil
        /// Which source produced the current `heartRateBPM` (#221).
        ///
        /// Deliberately *not* the same question as `hrSource`, which reports what is
        /// connected. The two disagree exactly when a paired strap has gone silent and a
        /// HealthKit sample is covering for it: `hrSource` still says `.bleStrap`,
        /// because a strap is still connected and the rider should not be told to pair
        /// one, while this says `.appleWatch`, because that is who measured the number.
        /// `makeTrackPoint` needs the latter — a recorded provenance tag that named the
        /// wrong sensor would be worse than no tag.
        ///
        /// Written only by `applyHeartRateReading`, which is the single path every
        /// reading from either source takes; that is a stronger guarantee against drift
        /// than deriving it would be, since there is nothing to derive it from.
        var heartRateProvenance: SensorSource = .none
        /// `receivedAt` of the HealthKit sample already written to a track point (#221).
        ///
        /// A strap measures once a second, so recording its reading on every tick is
        /// recording measurements. A HealthKit sample does not: outside a workout the
        /// Watch's writes land minutes apart (`healthKitHRStalenessWindow`), so a tick
        /// that re-recorded the covering sample would invent a measurement per second
        /// out of one real one. Ride 2026-09-08 is the evidence — its 37-second strap
        /// outage exported a frozen `<gpxtpx:hr>103</gpxtpx:hr>` on 37 consecutive
        /// track points, one HealthKit reading wearing 37 timestamps.
        ///
        /// The sample still drives the *display* for as long as it is fresh; only the
        /// per-second time series is held to one row per measurement.
        var recordedHealthKitSampleAt: Date? = nil
        /// The reading being held on screen while the strap is silent (#221), or `nil`
        /// when the display is live, nothing has been read yet, or the hold has expired.
        var heldHR: HeldHeartRate? = nil
        /// Deadline before which strap readings are discarded as unreliable (#221), set
        /// at each pairing transition. `nil` once it has passed — see `isHRWarmingUp`.
        var hrWarmUpEndsAt: Date? = nil
        /// Computed, not stored: every existing `State(...)` literal that sets
        /// `heartRateBPM`/`isHRPaired` without knowing about this field keeps deriving
        /// the right answer, and the value can never drift out of sync with the two
        /// fields it reads.
        ///
        /// Reports *connectivity*, not the provenance of the displayed number — a strap
        /// that is connected but reading nothing is still the ride's HR source, and
        /// answering `.none` there would tell the rider to go pair a strap they are
        /// already wearing. `heartRateProvenance` answers the other question.
        var hrSource: HRSource {
            if isHRPaired { return .bleStrap }
            if healthKitHRSample != nil { return .healthKit }
            return .none
        }
        /// The bpm the dashboard should show: the live reading, or the held one while
        /// the strap is briefly silent, or `0` for "no reading" (#221).
        var displayHeartRateBPM: Int {
            heartRateBPM > 0 ? heartRateBPM : (heldHR?.bpm ?? 0)
        }
        /// The zone matching `displayHeartRateBPM`, so W4 and W12 can never disagree.
        var displayHRZone: Int {
            heartRateBPM > 0 ? hrZone : (heldHR?.zone ?? 0)
        }
        /// Mean of the recorded readings (#171); 0 before the first.
        var averageHeartRateBPM: Int {
            hrSampleCount > 0 ? Int((hrSampleSum / Double(hrSampleCount)).rounded()) : 0
        }
        /// Each zone's bpm range, zone 1 first, resolved as S12 and S10 resolve them.
        var hrZoneBounds: [ClosedRange<Int>] {
            HeartRateZone.allCases.map {
                riderProfile.bounds(for: $0, healthResting: healthRestingBPM, healthMax: healthMaxBPM,
                                    healthZoneCeilings: healthZoneCeilingsBPM)
            }
        }
        /// Recorded seconds in each zone, zone 1 first: W12's and the sheet's time in zone.
        var hrZoneSeconds: [Int] {
            RideDetailSeries.zoneSeconds(hrSecondsTally.secondsByBPM, zoneBounds: hrZoneBounds)
        }
        /// The one time window W1, W4, W5 and W17/W18 plot their watermarks over, so their traces line
        /// up: a stop sits at the same x in each, whichever sensors kept reading through it.
        var watermarkWindow: ClosedRange<Date>? {
            Watermark.window(
                oldest: [speed.speedSamples.first?.time, cadence.cadenceSamples.first?.time,
                         hrSamples.first?.time, altitudeSamples.first?.time],
                newest: [speed.speedSamples.last?.time, cadence.cadenceSamples.last?.time,
                         hrSamples.last?.time, altitudeSamples.last?.time],
                span: SpeedFeature.historyWindow
            )
        }
        /// W1's watermark (m/s).
        var speedWatermark: [WatermarkPoint] {
            guard let window = watermarkWindow else { return [] }
            return Watermark.points(speed.speedSamples, over: window, time: \.time, value: \.mps)
        }
        /// W5's watermark (rpm).
        var cadenceWatermark: [WatermarkPoint] {
            guard let window = watermarkWindow else { return [] }
            return Watermark.points(cadence.cadenceSamples, over: window, time: \.time, value: \.rpm)
        }
        /// W4's watermark (bpm).
        var hrWatermark: [WatermarkPoint] {
            guard let window = watermarkWindow else { return [] }
            return Watermark.points(hrSamples, over: window, time: \.time) { Double($0.bpm) }
        }
        /// W17's and W18's watermark (metres).
        var altitudeWatermark: [WatermarkPoint] {
            guard let window = watermarkWindow else { return [] }
            return Watermark.points(altitudeSamples, over: window, time: \.time, value: \.meters)
        }
        var hrTrend: Trend { Trend(hrSamples) }
        /// Whether this second's reading is a measurement worth writing to the track,
        /// as opposed to no reading at all or a HealthKit sample already recorded
        /// (#221). Note it reads `heartRateBPM`, never `displayHeartRateBPM` — a held
        /// value is a display affordance and belongs to no particular second.
        var isHeartRateRecordable: Bool {
            guard heartRateBPM > 0 else { return false }
            guard heartRateProvenance == .appleWatch else { return true }
            return healthKitHRSample?.receivedAt != recordedHealthKitSampleAt
        }
        var cadence = CadenceFeature.State()
        var distanceMeters: Double = 0
        var distanceKM: Double { distanceMeters / 1000.0 }
        /// The rider's HR overrides (#96). Read-only here — the dashboard derives
        /// zones from the profile but never edits it; that is Settings' job.
        ///
        /// Zones resolve from this on each reading rather than from a seeded copy, so
        /// a profile edit needs no lifecycle action. Max and resting were hardcoded
        /// to 190/55 before #96, which disagreed with the 60 that DataModel.md §3.5
        /// has always specified as the resting default.
        @SharedReader(.riderProfile) var riderProfile
        /// Consulted for `isAutoPauseEnabled`. Written for `mapOrientation`, from the map
        /// sheet's orientation button (#199); `dashboardLayout`, from S07 edit mode (#141);
        /// `collapsedWidgetCategories`, from S08's sections (#517); and `sensorHealth`, at ride
        /// end (#391). Settings owns every other field (#102), and `calibration` writes the
        /// wheel circumference through its own reference.
        @Shared(.appPreferences) var preferences
        var speed = SpeedFeature.State()
        var calibration = WheelCalibrationFeature.State()
        /// The weather where the rider is, for W10 (#150).
        var weather = RideWeatherFeature.State()
        /// Whether the rider can see the dashboard: presented, recording and in the foreground. Set by
        /// `AppFeature`, which owns that (`AppFeature.State.isDashboardVisible`, #110). Rain along the
        /// route (#152) checks only while it is true: its banner is all the check is for, and each
        /// check spends WeatherKit requests.
        var isDashboardVisible = false
        /// Each paired sensor's battery and link over the ride, for the verdict saved at ride
        /// end (#391), and its live status for the Sensors button and sheet (#464, #466).
        var sensorHealth = SensorHealthFeature.State()
        var navigation = NavigationFeature.State()
        /// The ride's Live Activity (#308), kept by `LiveActivityFeature`.
        var liveActivity = LiveActivityState()
        /// The highest displayed speed while recording and moving (#381) — taken on every
        /// reading in `.speed`, not once a second, so a peak between two ticks still counts.
        /// Only a reading `MaxSpeedGate` admits (#540).
        var maxSpeedMPS: Double = 0
        /// Moving seconds: ticks whose displayed speed cleared `stationarySpeedMPS`, the same
        /// sample and threshold `distanceMeters` integrates (#381). Persisted (#175).
        var speedSampleCount: Int = 0
        /// Distance over moving time. Derived rather than summed, since a speed sum taken on
        /// the same samples as distance could only ever be distance again.
        var averageSpeedMPS: Double {
            speedSampleCount > 0 ? distanceMeters / Double(speedSampleCount) : 0
        }
        /// `averageSpeedMPS` after each moving tick, for W2's trend line (#140) — the only ticks
        /// that change it. Kept over `SpeedFeature.historyWindow`, the speed watermark's own
        /// window, so the two share a time axis. Not persisted, like the watermark; a resumed ride
        /// rebuilds both from its saved track (`.watermarksSeeded`).
        var averageSpeedSamples: [SpeedSample] = []
        /// The displayed speed, for surfaces outside the dashboard (the mini-player): `SpeedFeature`'s
        /// pick, so a wheel sensor wins over GPS here as it does on the dashboard (#383).
        var speedMPS: Double { speed.speedMPS ?? 0 }
        var isRadarPaired: Bool = false
        var radarTargets: [RadarTarget] = []
        /// Raw BLE lifecycle, mirrors CadenceFeature/SpeedFeature's `connectionState`
        /// field. `isRadarPaired` stays as-is (it gates the haptic-timer logic) —
        /// this is purely for the sidebar's visible/offline presentation (#137).
        var radarConnectionState: VariaRadarClient.ConnectionState = .disconnected
        /// True for the rest of this ride once radar has ever gone `.active`. Lets
        /// the sidebar distinguish "never paired" (hidden, no space reserved) from
        /// "was paired, lost signal" (grayed, space stays reserved) (#137).
        var wasRadarEverPaired: Bool = false
        var isRadarSidebarVisible: Bool { wasRadarEverPaired }
        var isRadarOffline: Bool { wasRadarEverPaired && radarConnectionState != .active }
        var alertOrchestrator = AlertOrchestratorFeature.State()
        var trackRecorder = TrackPointRecorderFeature.State()
        /// Per-vehicle radar history keyed by `RadarTarget.id`, feeding
        /// `VehiclePassDetector.processTick` each radar update (#172).
        var vehiclePassTracking: [UUID: VehicleTrackingRecord] = [:]
        /// Running count of confirmed passes this ride, folded into
        /// `RideSummaryUpdate.vehiclePassCount` at each checkpoint/finalize. Nil until a
        /// radar first goes `.active`, so a ride that never had one stores nil — "no
        /// radar" — rather than a 0 that claims a measurement nobody made (#285).
        var vehiclePassCount: Int? = nil
        var coordinate: Coordinate? = nil
        /// `coordinate` as W21 reads it (#462): taken at most once a minute, so the card doesn't
        /// re-render on every fix.
        var sunsetFix: SunsetFix? = nil
        /// Every point the recorder has been handed this ride, in order (#465): what the ride's
        /// Health workout will read back from the store, so W23's estimate runs on the same track.
        /// Kept here rather than fetched, since a fetch could land while a flush has the newest
        /// points out of the buffer. A resumed ride's saved track is put in front of it
        /// (`.calorieTrackSeeded`).
        var calorieTrack: [TrackPointDTO] = []
        /// The rider W23 estimates for: Health's body mass, date of birth and sex, read at start.
        var energyRider: EnergyRiderStatus = .loading
        /// Health's body-mass read threw rather than finding none (#460). W23 shows it as no body
        /// mass, but the finish mustn't store that as the ride's final "no calories": it leaves
        /// the ride owed, for the backfill's fresh read.
        var isBodyMassReadFailed = false
        /// W23's series, one point a minute of recording time (#465). The last is the estimate.
        var calories: [CaloriePoint] = []
        /// A resumed ride's saved track hasn't been read back yet: until it is, an estimate would
        /// cover only the minutes since the resume (#465). Set by `State(resuming:)`.
        var isSavedTrackPending = false
        /// A resumed ride's saved track came back empty or couldn't be read, so there is nothing to
        /// rebuild its minutes before the resume from: the series starts at the resume rather than
        /// at minutes of made-up zeros (#465).
        var isSavedTrackMissing = false
        /// The recorded track, one sub-array per continuous stretch of riding (#263).
        /// A pause ends the current segment and a resume opens the next, so the map draws
        /// a break where the rider stopped instead of a straight chord across it. Never
        /// empty: there is always a segment in progress to append to. A ride resumed after a
        /// kill gets the segments from before it back from its saved track (#503).
        var trackSegments: [[Coordinate]] = [[]]
        /// Which segment `makeTrackPoint` stamps onto the points it records: how many times
        /// this ride has been resumed. Its own field rather than `trackSegments.count - 1`
        /// because it is the half that survives a kill (`Ride.trackSegmentIndex`) — the
        /// coordinates are transient, and a resumed ride's map is rebuilt from the saved track,
        /// which holds only the segments that recorded a point — so the two can disagree.
        var trackSegmentIndex: Int = 0
        /// Every pause so far, manual or auto (#537): opened by `pause`, closed by `resume`,
        /// checkpointed with the rest, for S15's stops.
        var pauses: [RidePause] = []
        /// The barometer where there is one, GPS where there isn't (#387): what `altitude` reads.
        var altitudeResolver = AltitudeResolver()
        /// The ride's altitude everywhere — dashboard, track point, GPX `<ele>`. Nil until a source
        /// has given one, and after a GPS fix without one while GPS is the source (#303).
        var altitude: Double? { altitudeResolver.altitude }
        /// `altitude` once a recorded second over the last `CadenceFeature.historyWindow`: the
        /// elevation behind the sheets' charts and W17/W18's watermark (#387).
        var altitudeSamples: [AltitudeSample] = []
        /// Ascent, descent and grade (#387), fed once a recorded second.
        var elevation = ElevationTracker()
        var heading: Double = -1
        var horizontalAccuracy: Double = 0
        /// The latest fix's `speedAccuracy`, nil when CoreLocation marked it invalid: whether the
        /// GPS speed that fix sends to `SpeedFeature` may become the max (#540).
        var speedAccuracy: Double? = nil
        /// When the latest fix arrived: how old `horizontalAccuracy` and the GPS speed it sent to
        /// `SpeedFeature` are. Nil until the first fix. Only `isGPSMoving` reads it (#623).
        var lastGPSFixAt: Date? = nil
        /// Stopped seconds GPS has kept off `zeroSpeedSeconds` since the wheel last read moving,
        /// capped by `maxGPSMovingVetoSeconds` (#623). A resume GPS made spends it all (#643).
        var gpsMovingVetoSeconds: Int = 0
        /// Fixes in a row, this pause, for which `isGPSMoving` held: what lets GPS resume a pause
        /// the wheel's zero is keeping, at `gpsResumeFixCount` (#643). Any other fix resets it, as
        /// does a fix while the pause can't auto-resume (behind the Finish alert, #686) or GPS
        /// couldn't resume it (`canGPSResumeFrozenWheel`), and one that arrives more than
        /// `movingGPSFixMaxAge` after the last.
        var gpsMovingFixes: Int = 0
        /// Whether the fix behind `coordinate` is good enough to record (#210). Sticky
        /// between fixes, so the once-a-second track point inherits the verdict of the fix
        /// it is actually made of. False until the first fix arrives.
        var isFixRecordable: Bool = false
        /// When a trusted track point was last written, or the start of the ride or of the
        /// stretch since its last resume while none has been: what `GPSFixFilter.isRecordable`'s
        /// backstops are measured against. Moved by the write, not by the fix: a fix the next
        /// one overrides before any tick writes it, as in a batch iOS delivers back to back, or
        /// one taken while paused, recorded nothing and must not restart the wait (#624 review).
        var lastRecordablePositionAt: Date? = nil
        /// Where the last trusted track point was written: the position a second recorded with
        /// the gate shut holds, so its sensor readings are kept without a position the filter
        /// rejected (`TrackPointDTO.isPositionTrusted`).
        var lastTrustedCoordinate: Coordinate? = nil
        /// Whether a fix has arrived since the last trusted track point was written: one fix, one
        /// trusted point. When iOS stops sending fixes, as under cover while moving (19 s on
        /// 2026-10-16), the seconds until the next one hold the last position untrusted, and a
        /// reader puts them on the line to that fix. Re-writing the frozen fix as trusted drew a
        /// stop that never happened, then a jump, and restarted the backstop's wait every second.
        var hasUnwrittenFix: Bool = false
        var isLocationAvailable: Bool = false
        /// Consecutive seconds at or below `stationarySpeedMPS` — not literally zero,
        /// which GPS never reports (#262). Name kept for the persisted `Ride` field. A wheel
        /// sensor's stopped second while GPS has the rider moving neither counts nor breaks the
        /// run, for up to `maxGPSMovingVetoSeconds` (#623).
        var zeroSpeedSeconds: Int = 0
        var isAutoEndEnabled: Bool = true
        /// Whether the *current* pause was auto-triggered rather than a manual Pause
        /// tap — the only kind motion is allowed to auto-resume (#102), unless the rider
        /// has turned on Resume When Moving (#267).
        var isAutoPaused: Bool = false
        /// Whether the ride has read as stopped since it was paused — one of the two things
        /// that make a manual pause eligible for Resume When Moving (#267). Without it or
        /// `pausedAt`'s grace, a Pause tapped while coasting would be undone by the next
        /// reading; an auto-pause has always seen the stop, so it never needs either.
        var hasStoppedWhilePaused: Bool = false
        /// When the current pause began — the other thing: once `manualPauseGraceSeconds`
        /// have passed, a manual pause is eligible without a stop, so a rider who paused
        /// while riding and rode on isn't left paused until they next stop (#504). Not
        /// persisted, like `hasStoppedWhilePaused`: a ride resumed paused after a kill times
        /// its grace from the first `.speed` action the relaunched app sees — `.task`'s
        /// `.startListening`, so from the relaunch rather than the first GPS fix.
        var pausedAt: Date? = nil
        /// Wheel auto-calibration stands down while the rider has something more
        /// urgent to attend to — a radar alert, or a turn announced and not yet made
        /// (#197) — and whenever the ride isn't actively recording: a paused ride still
        /// receives GPS fixes, and stationary scatter would poison the window (PRD §8.9).
        ///
        /// Also while GPS is overriding a wheel reading 0 (`gpsMovingVetoSeconds > 0`, #623), and
        /// after a resume GPS made, which spends the veto (#643): GPS covers distance the frozen
        /// wheel isn't counting, so those intervals would skew the circumference. Lifted when the
        /// wheel next reads moving. The veto counts a second once it has passed, so a freeze's first
        /// second still reaches the window.
        var isCalibrationSuspended: Bool {
            recordingState != .active
                || radarTargets.contains { $0.threatLevel != .allClear }
                || navigation.isTurnAlertActive
                || gpsMovingVetoSeconds > 0
        }
        /// Reads through to `AppPreferences.preferredUnit` — mirrors
        /// `SettingsFeature.State.preferredUnit` so a Settings toggle propagates
        /// immediately to every dashboard widget with no lifecycle action needed.
        var unitSystem: UnitSystem { preferences.preferredUnit }
        /// Reads through to `AppPreferences.dashboardLayout` (#139), so S07's edits show at once.
        /// Empty pages — S08's "Empty page", or one whose widgets were all removed — show only in
        /// edit mode: a ride that ends mid-edit never reaches Done's prune, and the next ride must
        /// not open on them.
        var dashboardLayout: DashboardLayout {
            isEditingDashboard ? preferences.dashboardLayout : preferences.dashboardLayout.prunedEmptyPages()
        }
        /// S07 edit mode (#141): widgets wiggle and can be removed, and the dashboard can't be
        /// minimised until Done. New pages come only from S08's "Empty page" (UX.md §S05
        /// "Customization" 5), not by themselves.
        var isEditingDashboard = false
        /// S08's Add Widget sheet (#142), opened from edit mode's Add or an empty cell (#368).
        var isAddWidgetPresented = false
        /// The empty cell S08 was opened from (#368): it lists only what fits there and adds there.
        /// `nil` from Add, which adds in the first open spot. Read only while the sheet is up, and
        /// left set as it closes, so the sheet doesn't redraw as Add's while it slides away.
        var addWidgetCell: DashboardGrid.Cell?
        /// S08's collapsed sections (#517), saved so the picker reopens as the rider left it.
        var collapsedWidgetCategories: Set<WidgetCategory> { preferences.collapsedWidgetCategories }
        /// The Sensors sheet (#466), from the toolbar's Sensors button. Its rows read
        /// `sensorHealth` live, so this is the only state the sheet needs here.
        var isSensorsSheetPresented = false
        /// A widget's detail sheet is up (UX.md §S05). The sheet is the widget's own (`WidgetDetail`),
        /// which reports it here so End Ride's intent can tell (#691).
        var isWidgetDetailPresented = false
        /// The Finish alert has nowhere to show: the dashboard is minimized, and a tab's sheet holding
        /// the rider's unfinished work keeps it from opening (#711). Set by `AppFeature`.
        var isFinishAlertBlocked = false
        /// Any of the dashboard's sheets is up. The Finish alert can't show over one (#691).
        var isShowingSheet: Bool {
            isAddWidgetPresented || isSensorsSheetPresented || isWidgetDetailPresented
        }
        @Presents var finishAlert: AlertState<Action.FinishAlert>?
        /// The rider could swipe the dashboard down now: it isn't in edit mode, and neither the
        /// Finish alert nor one of its sheets is over it. A Spotlight result minimizes it only then
        /// (#696): a Finish alert minimized out of sight would hold the ride paused.
        var isMinimizable: Bool { !isEditingDashboard && !isShowingSheet && finishAlert == nil }
        var isPaused: Bool { recordingState == .paused }
        /// The page the rider is on, an index into `dashboardLayout.pages`. Held here, not in
        /// the view, because minimising the dashboard tears its view down: reopening lands on
        /// the page it was left on (#333). Per ride, so a new ride opens on page 1.
        var dashboardPage = 0
        /// `dashboardPage` within the layout's pages. S07 (#141) can shrink the layout under the
        /// rider; this keeps the selection, the dots and VoiceOver on a page that exists.
        var visibleDashboardPage: Int {
            min(max(dashboardPage, 0), dashboardLayout.pages.count - 1)
        }
    }

    enum Action: Equatable {
        case task
        case pauseTapped
        case resumeTapped
        case finishTapped
        case finishAlert(PresentationAction<FinishAlert>)
        /// End Ride from Siri (#524): pauses a moving ride and raises the Finish alert, as
        /// auto-end does. The rider finishes or cancels there, as after their own Finish tap.
        case endRequested
        /// The map sheet's orientation button (#199). Flips the saved `mapOrientation`,
        /// which the sheet's camera follows.
        case mapOrientationToggled
        case dashboardPageChanged(Int)
        /// S07 (#141): a long press anywhere on the dashboard enters edit mode.
        case dashboardLongPressed
        case removeWidgetTapped(pageID: DashboardPage.ID, widgetID: String)
        /// S07 (#367): a drag's drop, or a VoiceOver Move action. Moves the widget to `cell`, or swaps
        /// it with the same-size widget there; any other drop leaves the layout as it was.
        case moveWidget(pageID: DashboardPage.ID, widgetID: String, to: DashboardGrid.Cell)
        case dashboardEditingDoneTapped
        /// S08 (#142): Add opens the picker; an entry adds that widget to the page the rider is on.
        case addWidgetTapped
        /// S08 (#368): an empty cell in edit mode opens the picker aimed at that cell.
        case emptyCellTapped(pageID: DashboardPage.ID, cell: DashboardGrid.Cell)
        case addWidgetPresentationChanged(Bool)
        case addWidgetSelected(widgetID: String, size: WidgetSize)
        /// S08's "Empty page" (#142): a blank page after the one the rider is on.
        case addEmptyPageTapped
        /// S08 (#517): the rider expanded or collapsed a section.
        case addWidgetCollapsedCategoriesChanged(Set<WidgetCategory>)
        /// The toolbar's Sensors button (#464, #466), shown while a paired sensor is missing or low.
        case sensorsButtonTapped
        case sensorsSheetPresentationChanged(Bool)
        /// A widget's detail sheet opened or closed (#691).
        case widgetDetailPresentationChanged(Bool)
        /// The toolbar's Bell button (#492).
        case bellTapped
        case autoEndTriggered
        case autoPauseTriggered
        case heartRateUpdated(Int)
        case hrPairingChanged(Bool)
        case healthProfileFetched(restingBPM: Int?, maxBPM: Int?, zoneCeilingsBPM: [Int]?)
        case healthKitHeartRateUpdated(Int)
        case cadence(CadenceFeature.Action)
        case elapsedTick
        case radarTargetsUpdated([RadarTarget])
        case radarConnectionChanged(VariaRadarClient.ConnectionState)
        case radarReconnectTimedOut
        /// Sent only once `appendVehiclePassEvents` has actually succeeded, carrying
        /// how many of this tick's confirmed passes were persisted — `vehiclePassCount`
        /// increments from here, not from detection, so it can never overcount past
        /// what's really in the SwiftData store on a save failure (#172 review).
        case vehiclePassEventsPersisted(Int)
        case alertOrchestrator(AlertOrchestratorFeature.Action)
        case speed(SpeedFeature.Action)
        case calibration(WheelCalibrationFeature.Action)
        case weather(RideWeatherFeature.Action)
        /// W10's sheet opened (#561): sample the wind along the route ahead, unless it was sampled
        /// within the last `RideWeatherFeature.refreshInterval`.
        case weatherSheetOpened
        /// The route's ride estimate, for timing the route ahead before this ride's own average
        /// means anything (#561). Nil with nothing to estimate from.
        case routeWindEstimated(TimeInterval?)
        case sensorHealth(SensorHealthFeature.Action)
        case navigation(NavigationFeature.Action)
        case trackRecorder(TrackPointRecorderFeature.Action)
        case locationUpdated(LocationUpdate)
        case locationAuthorizationResult(PermissionState)
        case altimeterReading(AltimeterReading)
        /// The altimeter stream finished — no barometer, no Motion access, or an error — so
        /// altitude comes from GPS from here on (#387).
        case altimeterEnded
        /// A resumed ride's elevation before the kill, from its saved track (#387).
        case elevationSeeded(ElevationTracker.Seed)
        /// A resumed ride's seconds at each bpm before the kill, from its saved track (#393).
        case heartRateSeeded([Int: Int])
        /// A resumed ride's map before the kill, from its saved track (#503).
        case trackSegmentsSeeded([[Coordinate]])
        /// A resumed ride's chart watermarks and W2's average line before the kill, from its saved track.
        case watermarksSeeded(WatermarkSeed)
        /// Health's rider for W23, nil without a body mass (#465).
        case energyRiderFetched(RideEnergy.Rider?)
        /// Health's body-mass read threw (#460), sent ahead of `.energyRiderFetched(nil)`.
        case bodyMassReadFailed
        /// One minute's estimate (#465).
        case caloriesEstimated(CaloriePoint)
        /// A resumed ride's saved track (#465), empty if it couldn't be read.
        case calorieTrackSeeded([TrackPointDTO])
        /// The minutes before a resume, or before Health answered, worked out afresh (#465).
        case caloriesRebuilt([CaloriePoint])
        /// Handled by `LiveActivityFeature` (#308).
        case liveActivity(LiveActivityAction)

        @CasePathable
        enum FinishAlert: Equatable {
            case confirmFinish
        }
    }

    private enum CancelID { case radarLossTimer, rideCheckpoint }

    var body: some ReducerOf<Self> {
        Scope(state: \.speed, action: \.speed) {
            SpeedFeature()
        }
        Scope(state: \.cadence, action: \.cadence) {
            CadenceFeature()
        }
        Scope(state: \.calibration, action: \.calibration) {
            WheelCalibrationFeature()
        }
        Scope(state: \.weather, action: \.weather) {
            RideWeatherFeature()
        }
        Scope(state: \.sensorHealth, action: \.sensorHealth) {
            SensorHealthFeature()
        }
        Scope(state: \.alertOrchestrator, action: \.alertOrchestrator) {
            AlertOrchestratorFeature()
        }
        Scope(state: \.trackRecorder, action: \.trackRecorder) {
            TrackPointRecorderFeature()
        }
        Scope(state: \.navigation, action: \.navigation) {
            NavigationFeature()
        }
        // An `.onChange` sees only what its own base reducer changes — `_OnChangeReducer`
        // compares state before and after that base and nothing else. Navigation flips
        // `isCalibrationSuspended` inside this `Scope`, when a turn is announced and when it
        // is made, where the `.onChange` on `Reduce` below would never see it (#197). So
        // each base that can flip the value forwards it.
        .onChange(of: \.isCalibrationSuspended) { _, isSuspended in
            Reduce { _, _ in
                .send(.calibration(.suspensionChanged(isSuspended)))
            }
        }
        Reduce { state, action in
            switch action {
            case .task:
                // A fresh ride's `State()` always starts `.idle`; `State(resuming:)`
                // always sets `.active` or `.paused` (never `.idle` — a persisted
                // Ride can't be) — so this distinguishes the two paths without a
                // dedicated flag (#175 review: simpler than a redundant bool).
                let isResuming = state.recordingState != .idle
                if !isResuming {
                    state.recordingState = .active
                }
                let startedAt = date.now
                // Seeds the backstops `GPSFixFilter.isRecordable` measures against, so a ride
                // that never sees a good fix still starts recording one 10 s in (60 s if every
                // fix is worse than 20 m) rather than never (#210).
                state.lastRecordablePositionAt = startedAt
                return .merge(
                    .send(.speed(.startListening)),
                    .send(.cadence(.startListening)),
                    .send(.calibration(.startListening)),
                    .send(.sensorHealth(.startListening)),
                    // A resumed ride can come back `.paused` (#175) — starting the
                    // recorder unconditionally here would desync
                    // `trackRecorder.isRecording` from `recordingState`, an
                    // invariant `.elapsedTick`'s guard relies on elsewhere in this file.
                    state.recordingState == .active ? .send(.trackRecorder(.startRecording)) : .none,
                    // Fresh or resumed alike — a resumed ride's route comes back through
                    // `State(resuming:)` (#197).
                    state.route.map { Effect<Action>.send(.navigation(.loadRoute($0.id))) } ?? .none,
                    .run { send in
                        for await _ in clock.timer(interval: .seconds(1)) {
                            await send(.elapsedTick)
                        }
                    },
                    .run { [bleHRClient] send in
                        await bleHRClient.startScanning()
                        for await bpm in bleHRClient.heartRate() {
                            await send(.heartRateUpdated(bpm))
                        }
                    },
                    .run { [bleHRClient] send in
                        for await paired in bleHRClient.pairingStatus() {
                            await send(.hrPairingChanged(paired))
                        }
                    },
                    .run { [healthKitClient, date] send in
                        async let restingBPM = try? healthKitClient.fetchRestingHeartRate()
                        async let dob = try? healthKitClient.fetchDateOfBirth()
                        async let zoneCeilings = try? healthKitClient.fetchHeartRateZoneCeilings()
                        async let bodyMass = Self.readBodyMass(healthKitClient)
                        async let sex = try? healthKitClient.fetchBiologicalSex()
                        let maxBPM = RiderProfile.estimatedMaxBPM(fromDateOfBirth: await dob, on: date.now)
                        await send(.healthProfileFetched(restingBPM: await restingBPM, maxBPM: maxBPM, zoneCeilingsBPM: await zoneCeilings))
                        // Built as the ride's Health workout builds it, so W23 ends on its value (#465).
                        let (kilograms, isReadFailed) = await bodyMass
                        if isReadFailed { await send(.bodyMassReadFailed) }
                        await send(.energyRiderFetched(RideEnergy.Rider(
                            kilograms: kilograms, dateOfBirth: await dob, sex: await sex, on: startedAt
                        )))
                    },
                    .run { [healthKitClient] send in
                        for await bpm in healthKitClient.heartRateStream() {
                            await send(.healthKitHeartRateUpdated(bpm))
                        }
                    },
                    .run { [variaRadarClient] send in
                        await variaRadarClient.startScanning()
                        for await targets in variaRadarClient.radarTargets() {
                            await send(.radarTargetsUpdated(targets))
                        }
                    },
                    .run { [variaRadarClient] send in
                        for await connectionState in variaRadarClient.connectionState() {
                            await send(.radarConnectionChanged(connectionState))
                        }
                    },
                    .run { [locationClient, permissionsClient] send in
                        let status = await permissionsClient.request(.locationWhenInUse)
                        await send(.locationAuthorizationResult(status))
                        guard status.isGranted else { return }
                        for await update in locationClient.startUpdates() {
                            await send(.locationUpdated(update))
                        }
                        await locationClient.stopUpdates()
                    },
                    .run { [altimeterClient] send in
                        var hadReading = false
                        for await reading in altimeterClient.updates() {
                            hadReading = true
                            await send(.altimeterReading(reading))
                        }
                        // A stream that never gave a reading leaves GPS in charge already.
                        if hadReading { await send(.altimeterEnded) }
                    },
                    isResuming ? seedFromSavedTrack(rideId: state.rideId, resumedAt: startedAt) : .none
                )
            case .dashboardPageChanged(let page):
                state.dashboardPage = page
                return .none
            case .dashboardLongPressed:
                guard !state.isEditingDashboard else { return .none }
                // Saves the layout as shown, before the flag flips: empty pages a ride left behind
                // mid-edit stay gone, so the rider's page index means the same page.
                setDashboardLayout(state.dashboardLayout, in: &state)
                state.isEditingDashboard = true
                return .none
            case .removeWidgetTapped(let pageID, let widgetID):
                guard state.isEditingDashboard else { return .none }
                setDashboardLayout(state.dashboardLayout.removingWidget(widgetID, fromPage: pageID), in: &state)
                return .none
            case .moveWidget(let pageID, let widgetID, let cell):
                guard state.isEditingDashboard else { return .none }
                setDashboardLayout(state.dashboardLayout.movingWidget(widgetID, onPage: pageID, to: cell), in: &state)
                return .none
            case .addWidgetTapped:
                guard state.isEditingDashboard else { return .none }
                state.addWidgetCell = nil
                state.isAddWidgetPresented = true
                return .none
            case .emptyCellTapped(let pageID, let cell):
                // The sheet adds to the page the rider is on, so the tap must be from that page.
                let page = state.dashboardLayout.pages[state.visibleDashboardPage]
                guard state.isEditingDashboard, page.id == pageID, page.emptyCells.contains(cell) else { return .none }
                state.addWidgetCell = cell
                state.isAddWidgetPresented = true
                return .none
            case .addWidgetPresentationChanged(let isPresented):
                state.isAddWidgetPresented = isPresented && state.isEditingDashboard
                return .none
            case .sensorsButtonTapped:
                state.isSensorsSheetPresented = true
                return .none
            case .sensorsSheetPresentationChanged(let isPresented):
                state.isSensorsSheetPresented = isPresented
                return .none
            case .widgetDetailPresentationChanged(let isPresented):
                state.isWidgetDetailPresented = isPresented
                return .none
            case .bellTapped:
                // Straight to the speaker, not through AlertOrchestratorFeature: the bell is the
                // rider's, not an alert. A sounding radar tone still keeps the speaker — the engine
                // has the bell yield to it (`ToneKind.yields(to:)`).
                return .run(priority: .high) { [audioClient] _ in
                    await audioClient.playBell()
                }
            case .addWidgetSelected(let widgetID, let size):
                guard state.isEditingDashboard, state.isAddWidgetPresented else { return .none }
                let page = state.dashboardLayout.pages[state.visibleDashboardPage]
                let cell = state.addWidgetCell
                // The picker dims or hides an entry that doesn't fit, so this only refuses a stale tap.
                guard page.openPlacement(widgetID: widgetID, size: size, at: cell) != nil,
                      setDashboardLayout(state.dashboardLayout.addingWidget(widgetID, size: size, toPage: page.id, at: cell), in: &state)
                else { return .none }
                state.isAddWidgetPresented = false
                return .none
            case .addEmptyPageTapped:
                // The Page section isn't offered from an empty cell.
                guard state.isEditingDashboard, state.isAddWidgetPresented, state.addWidgetCell == nil else { return .none }
                let index = state.visibleDashboardPage
                let page = state.dashboardLayout.pages[index]
                // The rider is already on a blank page; another beside it would be pruned unused.
                guard !page.placements.isEmpty,
                      setDashboardLayout(state.dashboardLayout.insertingBlankPage(id: uuid(), after: page.id), in: &state)
                else { return .none }
                state.dashboardPage = index + 1
                state.isAddWidgetPresented = false
                return .none
            case .addWidgetCollapsedCategoriesChanged(let collapsed):
                state.$preferences.withLock { $0.collapsedWidgetCategories = collapsed }
                return .none
            case .dashboardEditingDoneTapped:
                guard state.isEditingDashboard else { return .none }
                // Pruning shifts every page after an empty one; stay on the page the rider was
                // looking at. If that page is pruned — an Empty page they added nothing to — go
                // back to the nearest page before it, the one they inserted it from. Counting the
                // filled pages up to it never lands past the end, which a later page would take over.
                let filledThroughVisible = state.dashboardLayout.pages
                    .prefix(state.visibleDashboardPage + 1)
                    .filter { !$0.placements.isEmpty }
                    .count
                state.isEditingDashboard = false
                // Saving the pruned layout, not just hiding empty pages, is what returns a rider
                // who changed nothing to the factory layout (`AppPreferences.dashboardLayout`).
                setDashboardLayout(state.preferences.dashboardLayout.prunedEmptyPages(), in: &state)
                state.dashboardPage = max(filledThroughVisible - 1, 0)
                return .none
            case .mapOrientationToggled:
                // The preference itself, not a copy: the next ride's sheet, and one reopened
                // after a relaunch, open the way the rider left it.
                state.$preferences.withLock { $0.mapOrientation.toggle() }
                return .none
            case .pauseTapped:
                guard state.recordingState == .active else { return .none }
                return pause(&state)
            case .resumeTapped:
                guard state.recordingState == .paused else { return .none }
                // Resume from Siri or the Action Button (#524) can arrive with the Finish alert still
                // up, as auto-end and End Ride leave it with no tap at the screen. The rider chose to
                // ride on, so the alert goes: left up, it would stand over a moving ride and hold off
                // every auto-resume, which waits for it to close (#686). A tap can't get here with the
                // alert up.
                state.finishAlert = nil
                return resume(&state)
            case .finishTapped:
                guard state.recordingState == .paused else { return .none }
                Self.presentFinishAlert(&state)
                return .none
            case .endRequested:
                switch state.recordingState {
                case .active:
                    let pausing = pause(&state)
                    Self.presentFinishAlert(&state)
                    return pausing
                case .paused:
                    Self.presentFinishAlert(&state)
                    return .none
                case .idle, .ended:
                    return .none
                }
            case .finishAlert(.presented(.confirmFinish)):
                state.recordingState = .ended
                let rideId = state.rideId
                let endedAt = date.now
                let finalSummary = makeRideSummaryUpdate(from: state)
                let liveFinish = liveFinishStats(from: state)
                // Not routed through `.send(.trackRecorder(.stopRecording))`: AppFeature
                // nils `activeRide` on this exact same action (AppFeature.swift:195), and
                // a `.send`-effect resolves in a later action-processing cycle — by then
                // `activeRide` is already nil and the `ifLet` errors on a child action with
                // no child state. State is mutated directly (safe — applied synchronously,
                // before AppFeature's own case runs) and the flush is inline, mirroring how
                // `persistenceClient` is already called directly elsewhere in this reducer
                // rather than through a child action.
                state.trackRecorder.isRecording = false
                // Here rather than in an effect for the same reason: by the time one ran,
                // `activeRide` would be nil. Written before AppFeature presents S10, which
                // reads it (#391).
                let healthReports = state.sensorHealth.log.reports(rideId: rideId)
                state.$preferences.withLock { $0.sensorHealth.merge(healthReports) { _, new in new } }
                return .merge(
                    // A checkpoint queued or in flight from the same tick that just
                    // finished the ride must not land after this write and stomp the
                    // final aggregates with a stale, smaller snapshot.
                    .cancel(id: CancelID.rideCheckpoint),
                    // Sequential, not merged: GPXExporter reads track points back from
                    // persistence, so the flush must land first; the final SwiftData
                    // write includes whatever URL export produced, so it must come
                    // last. A failed export degrades to a nil gpxFileURL rather than
                    // leaving the ride stuck out of `.ended`.
                    .run { [rideDataBuffer, persistenceClient, rideEndIntentClient] _ in
                        // Recorded before any of the writes below, in storage a SwiftData
                        // failure cannot reach: if `finalizeRide` fails, this is the only
                        // durable trace that the rider ended this ride (#188). With its totals,
                        // which the row's last checkpoint can trail (#607).
                        rideEndIntentClient.save(
                            PendingRideEnd(rideId: rideId, endedAt: endedAt, gpxFileURL: nil, summary: finalSummary)
                        )

                        // Retried once. The flush waits for a checkpoint's still in flight, so a
                        // batch that one put back is written here too. What still won't write is
                        // left out of the GPX export below (it re-reads from persistence), and
                        // S10 tells the rider, as it does for points evicted mid-ride (#345).
                        for attempt in 1...2 {
                            do {
                                try await rideDataBuffer.flush(to: persistenceClient.flushTrackPoints)
                                break
                            } catch where attempt == 2 {
                                logger.error("flushTrackPoints failed twice at ride end for \(rideId, privacy: .public): \(error.localizedDescription, privacy: .public)")
                                // Dropped, not left for the next ride's buffer.
                                await rideDataBuffer.discardUnwritten()
                            } catch {
                                continue
                            }
                        }
                        if let lost = await rideDataBuffer.takeLost() {
                            logger.error("Ride \(rideId, privacy: .public) ends without its track from \(lost.lowerBound, privacy: .public) to \(lost.upperBound, privacy: .public)")
                            @Shared(.unsavedTrack) var unsavedTrack
                            $unsavedTrack.withLock { $0[rideId] = lost }
                        }

                        var gpxURL: URL?
                        do {
                            var export = try await GPXExporter.fetchInputs(rideId: rideId)
                            export.ride.title = await Self.titleForExport(rideId, export, persistenceClient: persistenceClient)
                            gpxURL = try GPXExporter.generate(export)
                            // Recorded before the finalize below, so a file that was
                            // written successfully isn't orphaned on disk if only the
                            // row pointing at it fails to save.
                            rideEndIntentClient.save(
                                PendingRideEnd(rideId: rideId, endedAt: endedAt, gpxFileURL: gpxURL, summary: finalSummary)
                            )
                        } catch {
                            // Degrades to a nil gpxFileURL rather than leaving the ride
                            // stuck out of `.ended`. Logged rather than swallowed — a
                            // ride with no exportable file is otherwise invisible.
                            logger.error("GPX export failed at ride end for \(rideId, privacy: .public): \(error.localizedDescription, privacy: .public) — ride will end with no gpxFileURL")
                        }

                        var summary = finalSummary
                        summary.finish = liveFinish?()
                        // Read now, not at Finish: S10 is already open, and a rider who closes it
                        // before this lands has just saved their Apple Health choice (#631).
                        @SharedReader(.appPreferences) var preferences
                        let owesHealthWorkout = preferences.isSyncChosen(.appleHealth)
                        do {
                            try await persistenceClient.finalizeRide(rideId, endedAt, summary, gpxURL, owesHealthWorkout)
                            // Only now is the ride durably over. Clearing earlier would
                            // discard the one record that survives this write failing. Only
                            // this ride's: a leftover's whose close-out failed stays (#583).
                            rideEndIntentClient.clear(rideId)
                        } catch {
                            // Logged inside RidePersistenceActor. The marker deliberately
                            // stays: AppFeature closes the ride out at next launch rather
                            // than resuming a ride the rider already ended (#188).
                            return
                        }

                        // The finish stats (#460): a ride whose live state didn't cover all of it
                        // was just left owed them, and a launch that resumed this ride skipped the
                        // launch backfill. Not the Apple Health workout: S10's Sync To decides
                        // that, and closing it writes it (#631).
                        await RideFinishStats.backfill()
                        // The map thumbnail (#177) is captured by `RidesFeature.rideFinished`,
                        // which waits for the finalize above to land and refreshes the list after
                        // it (#248).
                    },
                    .run { [bleHRClient, variaRadarClient, bleCSCClient, locationClient, audioClient] _ in
                        async let hr: Void = bleHRClient.disconnect()
                        async let radar: Void = variaRadarClient.disconnect()
                        // Speed and cadence are started by their child features, but end here
                        // with the others: left connected, a sleeping sensor sets off the
                        // reconnect ladder in the background (#417). The paired assignments
                        // survive, so the next ride's scan reconnects them.
                        async let csc: Void = bleCSCClient.disconnect()
                        async let loc: Void = locationClient.stopUpdates()
                        // Or the engine holds the app awake in the background (`AudioClient.stop`).
                        async let audio: Void = audioClient.stop()
                        _ = await (hr, radar, csc, loc, audio)
                    }
                )
            case .finishAlert:
                return .none
            case .autoEndTriggered:
                // Held while a widget's detail sheet is up (#700): the sheet is the widget's own,
                // so the Finish alert can't close it and can't show over it, and the ride would
                // pause behind an alert nobody sees, which also holds off every auto-resume. The
                // ride stays active and still stopped, so the next tick after the sheet closes
                // tries again. Held the same way while the dashboard is minimized and can't open
                // (#711): `AppFeature` opens it for the alert otherwise.
                guard state.recordingState == .active, !state.isWidgetDetailPresented, !state.isFinishAlertBlocked
                else { return .none }
                // A pause like any other: the rider can cancel the Finish alert.
                return .merge(pause(&state), .send(.finishTapped))
            case .autoPauseTriggered:
                guard state.recordingState == .active else { return .none }
                // Before `pause`, so its checkpoint carries the flag a resumed ride needs
                // to auto-resume (#175 review).
                state.isAutoPaused = true
                return pause(&state)
            case .heartRateUpdated(let bpm):
                // Everything the strap says during its post-connect warm-up is its own
                // averaging window refilling rather than the rider (#221) — dropped
                // here, before it can reach either the display or the ride average.
                if let warmUpEndsAt = state.hrWarmUpEndsAt {
                    guard date.now >= warmUpEndsAt else { return .none }
                    state.hrWarmUpEndsAt = nil
                }
                if bpm > 0 {
                    applyHeartRateReading(bpm, from: .bleHR, to: &state)
                } else {
                    markStrapSilent(in: &state)
                }
                return .none
            case .hrPairingChanged(let paired):
                state.isHRPaired = paired
                guard !paired else {
                    state.hrWarmUpEndsAt = date.now + Self.hrWarmUpWindow
                    return .none
                }
                // A disconnect is unambiguous, so it blanks immediately rather than
                // riding out `hrHoldWindow` — that hold exists for a strap that is still
                // there and momentarily not reading, which this is not (#221).
                state.heldHR = nil
                state.hrWarmUpEndsAt = nil
                // BLE is gone — promote whatever HealthKit shadow value is already on
                // hand immediately (#161). There is no grace window to wait out here:
                // unlike `BLECSCClient.connectionState()`, `bleHRClient.pairingStatus()`
                // has no `.reconnecting` substate — `false` is already the fully
                // committed "strap is gone now" signal.
                expireStaleHealthKitSample(in: &state)
                if let sample = state.healthKitHRSample {
                    applyHeartRateReading(sample.bpm, from: .appleWatch, to: &state)
                } else {
                    state.heartRateBPM = 0
                    state.hrZone = 0
                    state.heartRateProvenance = .none
                }
                return .none
            case .healthProfileFetched(let restingBPM, let maxBPM, let zoneCeilingsBPM):
                state.healthRestingBPM = restingBPM
                state.healthMaxBPM = maxBPM
                state.healthZoneCeilingsBPM = zoneCeilingsBPM
                return .none
            case .healthKitHeartRateUpdated(let bpm):
                // A HealthKit sample can never legitimately be ≤0 bpm; guarding at
                // ingestion (rather than wherever `healthKitHRSample` is later read)
                // keeps every downstream reader — the disconnect fallback above included
                // — from having to re-derive "0 isn't a real reading" on its own.
                guard bpm > 0 else { return .none }
                state.healthKitHRSample = HealthKitHRSample(bpm: bpm, receivedAt: date.now)
                // BLE has priority (PRD §8.4); while paired, this is a silent shadow
                // update that doesn't touch the displayed reading — mirrors
                // SpeedFeature.gpsSpeedReceived's identical BLE-vs-GPS guard.
                guard !state.isHRPaired else { return .none }
                applyHeartRateReading(bpm, from: .appleWatch, to: &state)
                return .none
            case .cadence:
                return .none
            case .elapsedTick:
                // The SwiftData checkpoint below piggybacks on this guard for its own
                // "only while active" gating — a guard added here for an unrelated
                // reason (e.g. a new sensor check) changes how often, or whether,
                // rides get checkpointed. See the comment at the checkpoint site.
                guard state.recordingState == .active else { return .none }
                // A HealthKit-derived reading can go stale while it's the one on
                // screen, with no disconnect event to catch it — piggyback the check
                // on this once-a-second tick rather than adding a second timer (#161).
                expireStaleHealthKitSample(in: &state)
                if state.healthKitHRSample == nil,
                   !state.isHRPaired || state.heartRateProvenance == .appleWatch {
                    // Either nothing is paired and the shadow it was living on has aged
                    // out (#161), or a paired-but-silent strap was being covered by a
                    // HealthKit sample that has now aged out too (#221). Both leave the
                    // displayed number with no source behind it.
                    state.heartRateBPM = 0
                    state.hrZone = 0
                    state.heartRateProvenance = .none
                }
                // Ordered hold-then-cover: while the hold is alive the strap's own last
                // reading is the freshest thing available, and only once it expires is a
                // HealthKit sample the best on offer (#221).
                expireHeldHR(in: &state)
                coverSilentStrapWithHealthKit(in: &state)
                state.elapsedSeconds += 1
                // One threshold governs all three: a second spent below it adds no distance,
                // counts toward auto-pause, and stays out of Avg speed. Integrating the noise
                // floor instead — what `max(speedMPS, 0)` did — grew the odometer while the
                // bike stood still (#262), and averaging it dragged Avg speed down (#381).
                // The displayed speed, so a wheel sensor's reading wins over GPS here too; GPS only
                // keeps a frozen wheel's zero off the auto-pause count (#623).
                let speedMPS = max(state.speed.speedMPS ?? 0, 0)
                var isStoppedSecond = false
                if speedMPS > Self.stationarySpeedMPS {
                    state.distanceMeters += speedMPS
                    state.speedSampleCount += 1
                    state.zeroSpeedSeconds = 0
                    state.gpsMovingVetoSeconds = 0
                    let now = date.now
                    state.averageSpeedSamples.append(SpeedSample(time: now, mps: state.averageSpeedMPS))
                    let cutoff = now.addingTimeInterval(-SpeedFeature.historyWindow)
                    state.averageSpeedSamples.removeAll { $0.time < cutoff }
                } else if state.speed.activeSpeedSource == .bleWheel, isGPSMoving(state),
                          state.gpsMovingVetoSeconds < Self.maxGPSMovingVetoSeconds {
                    // A wheel sensor can stop counting for 5–9 s as the rider pulls away, reading 0
                    // while GPS has them moving (#623). Such a second is held, not counted and not
                    // a reset: it says the wheel is wrong, not that the stop is over.
                    state.gpsMovingVetoSeconds += 1
                } else {
                    state.zeroSpeedSeconds += 1
                    isStoppedSecond = true
                }
                // Here rather than on each reading: one sample a second whichever source is live,
                // as the track point below records it.
                if let altitude = state.altitude {
                    let now = date.now
                    state.altitudeSamples.append(AltitudeSample(time: now, meters: altitude))
                    let cutoff = now.addingTimeInterval(-Self.altitudeHistoryWindow)
                    state.altitudeSamples.removeAll { $0.time < cutoff }
                    state.elevation.record(
                        altitude: altitude, distanceMeters: state.distanceMeters, source: state.altitudeResolver.source
                    )
                }

                var effects: [Effect<Action>] = []

                // #170: one TrackPointDTO recorded per elapsed second, skipped
                // silently if GPS hasn't locked yet (rare — ride start already
                // requires a GPS lock, PRD §8.8), or for the timer's catch-up tick (#582).
                if let point = makeTrackPoint(from: state) {
                    if point.isPositionTrusted {
                        state.hasUnwrittenFix = false
                        state.lastRecordablePositionAt = date.now
                        state.lastTrustedCoordinate = Coordinate(latitude: point.latitude, longitude: point.longitude)
                    }
                    // Claim the HealthKit sample this point just carried, so the next
                    // tick records absence rather than the same reading again (#221).
                    if point.heartRateSource == .appleWatch {
                        state.recordedHealthKitSampleAt = state.healthKitHRSample?.receivedAt
                    }
                    state.hrSecondsTally.add(point)
                    state.calorieTrack.append(point)
                    effects.append(.send(.trackRecorder(.timerTick(point))))
                }

                // W23 (#465): once a minute, the estimate the ride's Health workout would get if it
                // ended now. Only while active, under the guard above, so a pause holds it.
                if state.elapsedSeconds % CalorieSeries.intervalSeconds == 0,
                   let rider = state.energyRider.rider, !state.isSavedTrackPending {
                    let track = state.calorieTrack
                    let seconds = state.elapsedSeconds
                    let movingSeconds = state.speedSampleCount
                    let distanceMeters = state.distanceMeters
                    effects.append(.run { send in
                        let estimate = RideEnergy.activeKilocalories(
                            trackPoints: track, movingSeconds: TimeInterval(seconds),
                            distanceMeters: distanceMeters, rider: rider
                        )
                        await send(.caloriesEstimated(CaloriePoint(
                            rideSeconds: seconds, movingSeconds: movingSeconds,
                            kilocalories: estimate.kilocalories, method: estimate.method
                        )))
                    })
                }

                // DataModel.md §1 Checkpoint Policy: SwiftData Ride summary update
                // every 30s of active recording — a parallel, independent cadence
                // from the CoreData TrackPoint flush timer (#170). Piggybacked on
                // this 1Hz tick rather than a second Clock timer; the guard above
                // already gives "excludes paused intervals" for free. Cancellable so
                // ride-end can cancel a checkpoint that's queued or still in flight
                // (`.cancel(id: CancelID.rideCheckpoint)` in `.finishAlert`) rather
                // than let a stale write land after the final one.
                if state.elapsedSeconds % 30 == 0 {
                    let update = makeRideSummaryUpdate(from: state)
                    effects.append(
                        .run { [persistenceClient] _ in
                            try? await persistenceClient.updateRideSummary(update)
                        }
                        .cancellable(id: CancelID.rideCheckpoint, cancelInFlight: true)
                    )
                    // TrackPoint flush shares the same 30s cadence, but is a
                    // separate persistence target (CoreData, not SwiftData) with
                    // no overwrite hazard, so it doesn't need CancelID.rideCheckpoint's
                    // cancellation — see TrackPointRecorderFeature.flushEffect().
                    effects.append(.send(.trackRecorder(.checkpointFired)))
                }

                if state.preferences.isAutoPauseEnabled, state.zeroSpeedSeconds >= Self.autoPauseZeroSpeedSeconds {
                    effects.append(.send(.autoPauseTriggered))
                } else if state.isAutoEndEnabled, isStoppedSecond, state.zeroSpeedSeconds >= Self.autoEndZeroSpeedSeconds {
                    // Only on a second that counted: a detail sheet holds auto-end past the threshold
                    // (#700), and a second GPS keeps off the count is the rider pulling away (#623).
                    effects.append(.send(.autoEndTriggered))
                }

                return effects.isEmpty ? .none : .merge(effects)
            case .radarTargetsUpdated(let targets):
                state.radarTargets = targets
                let newLevel = AlertLevel.level(for: targets)

                // #172: runs every tick regardless of the guard below — a vehicle's
                // tracking history must accumulate even on ticks that don't change
                // the ride-level alert level.
                let passEvents = VehiclePassDetector.processTick(
                    targets: targets,
                    trackedVehicles: &state.vehiclePassTracking,
                    now: date.now,
                    rideId: state.rideId,
                    alertLevel: newLevel,
                    riderCoordinate: state.coordinate,
                    riderSpeedMPS: state.speed.speedMPS ?? 0
                )

                var effects: [Effect<Action>] = []
                if !passEvents.isEmpty {
                    effects.append(.run { [persistenceClient] send in
                        // vehiclePassCount only advances once this succeeds (see
                        // .vehiclePassEventsPersisted) — a failed write here must not
                        // leave the ride-level count permanently ahead of what's
                        // actually in the SwiftData store, unlike the other summary
                        // fields, which get fully resent (and so self-correct) on
                        // every subsequent checkpoint.
                        do {
                            try await persistenceClient.appendVehiclePassEvents(passEvents)
                            await send(.vehiclePassEventsPersisted(passEvents.count))
                        } catch {
                            // Logged inside RidePersistenceActor. No retry queue exists
                            // anywhere in this persistence layer today (matches
                            // updateRideSummary/finalizeRide's identical `try?` elsewhere
                            // in this reducer) — a lost event stays lost, but the count
                            // stays accurate to what's persisted.
                        }
                    })
                }
                if newLevel != state.alertOrchestrator.activeAlertLevel {
                    effects.append(.send(.alertOrchestrator(.alertLevelChanged(newLevel))))
                }
                return effects.isEmpty ? .none : .merge(effects)
            case .vehiclePassEventsPersisted(let count):
                state.vehiclePassCount = (state.vehiclePassCount ?? 0) + count
                return .none
            case .radarConnectionChanged(let connectionState):
                state.radarConnectionState = connectionState
                switch connectionState {
                case .active:
                    state.isRadarPaired = true
                    state.wasRadarEverPaired = true
                    state.vehiclePassCount = state.vehiclePassCount ?? 0
                    return .cancel(id: CancelID.radarLossTimer)
                case .reconnecting:
                    // Badge stays paired during the 10s grace window (PRD §9.1);
                    // only arm the timer while paired so the haptic fires once.
                    guard state.isRadarPaired else { return .none }
                    return .run { send in
                        try await clock.sleep(for: .seconds(10))
                        await send(.radarReconnectTimedOut)
                    }
                    .cancellable(id: CancelID.radarLossTimer, cancelInFlight: true)
                case .disconnected:
                    state.isRadarPaired = false
                    state.radarTargets = []
                    resetVehiclePassTracking(&state)
                    return .merge(
                        .cancel(id: CancelID.radarLossTimer),
                        .send(.alertOrchestrator(.hardDisconnected))
                    )
                default:
                    return .none
                }
            case .radarReconnectTimedOut:
                state.isRadarPaired = false
                state.radarConnectionState = .disconnected
                state.radarTargets = []
                resetVehiclePassTracking(&state)
                // Routed through the same guarded dispatch path as vehicle-based
                // escalation (#135) rather than firing unconditionally — no `!=`
                // guard here, since disconnect is a distinct real-world trigger
                // that must always attempt to fire, same as before. This means a
                // rapidly flapping BLE link can have its L1 haptic suppressed by
                // the 3s guard even though PRD §8.2 reads as unconditional
                // ("Disconnection... triggers L1 advisory haptic") — a deliberate
                // product choice (favor one haptic over a spam of them for a
                // flapping connection) over a literal reading of that line; PRD
                // §8.3's general Alert Rules apply the same guard everywhere else.
                return .send(.alertOrchestrator(.alertLevelChanged(.advisory)))
            case .locationUpdated(let update):
                // `coordinate` always takes the freshest fix — the live map marker is
                // best-effort, and there is nothing better to show. What a poor fix does
                // not do is enter the recorded track: no polyline vertex here, and the next
                // tick's point holds the last trusted position instead of this one (#210).
                state.coordinate = update.coordinate
                state.hasUnwrittenFix = true
                if state.sunsetFix?.isFresh(at: date.now) != true {
                    state.sunsetFix = SunsetFix(coordinate: update.coordinate, takenAt: date.now)
                }
                state.horizontalAccuracy = update.horizontalAccuracy
                state.speedAccuracy = update.speedAccuracy
                // Fixes in a row means a second or so apart (#643): two stray moving fixes with a
                // gap between them, which no stopped fix filled, aren't two in a row.
                if let previousFixAt = state.lastGPSFixAt,
                   !(0...Self.movingGPSFixMaxAge).contains(date.now.timeIntervalSince(previousFixAt)) {
                    state.gpsMovingFixes = 0
                }
                state.lastGPSFixAt = date.now
                let sinceRecorded = date.now.timeIntervalSince(
                    state.lastRecordablePositionAt ?? date.now
                )
                let wasRecordable = state.isFixRecordable
                state.isFixRecordable = GPSFixFilter.isRecordable(
                    horizontalAccuracyMeters: update.horizontalAccuracy,
                    sinceLastRecorded: sinceRecorded
                )
                if state.isFixRecordable {
                    // Only record track points while actively riding, so paused/stopped
                    // GPS jitter doesn't pollute the polyline — mirrors distanceMeters,
                    // which also only accumulates while active (.elapsedTick).
                    if state.recordingState == .active {
                        state.trackSegments[state.trackSegments.count - 1].append(update.coordinate)
                    }
                }
                if wasRecordable != state.isFixRecordable {
                    logRecordingGate(isOpen: state.isFixRecordable, accuracyMeters: update.horizontalAccuracy)
                }
                state.altitudeResolver.gpsFix(altitude: update.altitude, verticalAccuracy: update.verticalAccuracy)
                state.heading = update.heading
                return .merge(
                    .send(.speed(.gpsSpeedReceived(update.speed))),
                    .send(.calibration(.locationUpdated(update))),
                    .send(.weather(.locationUpdated(update))),
                    // Only while a route is being followed: a free ride, and a ride with turn-by-turn
                    // off, never involve navigation at all (#197).
                    state.navigation.isFollowingRoute ? .send(.navigation(.locationUpdated(update))) : .none
                )
            case .altimeterReading(let reading):
                state.altitudeResolver.barometer(reading)
                return .none
            case .altimeterEnded:
                state.altitudeResolver.barometerEnded()
                return .none
            case .elevationSeeded(let seed):
                state.elevation.seed(seed)
                return .none
            case .heartRateSeeded(let secondsByBPM):
                state.hrSecondsTally.add(secondsByBPM: secondsByBPM)
                return .none
            case .trackSegmentsSeeded(let savedSegments):
                // In front: any fix that reached the map while the fetch ran came after them.
                state.trackSegments = savedSegments + state.trackSegments
                return .none
            case .watermarksSeeded(let seed):
                // In front, as the map's: every sample since the resume came after them.
                state.speed.speedSamples = seed.speed + state.speed.speedSamples
                state.averageSpeedSamples = seed.averageSpeed + state.averageSpeedSamples
                state.cadence.cadenceSamples = seed.cadence + state.cadence.cadenceSamples
                state.hrSamples = seed.heartRate + state.hrSamples
                state.altitudeSamples = seed.altitude + state.altitudeSamples
                return .none
            case .energyRiderFetched(let rider):
                state.energyRider = EnergyRiderStatus(rider)
                return rebuildCaloriesIfReady(state)
            case .bodyMassReadFailed:
                state.isBodyMassReadFailed = true
                return .none
            case .caloriesEstimated(let point):
                // A rebuild still in flight may finish after this; it keeps this point.
                guard point.rideSeconds > (state.calories.last?.rideSeconds ?? 0) else { return .none }
                state.calories.append(point)
                return .none
            case .calorieTrackSeeded(let savedTrack):
                // The points recorded since the resume, after the saved ones; any the store already
                // had, from a flush since the resume, appear once.
                let savedEnd = savedTrack.last?.timestamp ?? .distantPast
                state.calorieTrack = savedTrack + state.calorieTrack.filter { $0.timestamp > savedEnd }
                state.isSavedTrackPending = false
                state.isSavedTrackMissing = savedTrack.isEmpty
                return rebuildCaloriesIfReady(state)
            case .caloriesRebuilt(let points):
                let rebuiltEnd = points.last?.rideSeconds ?? 0
                state.calories = points + state.calories.filter { $0.rideSeconds > rebuiltEnd }
                return .none
            case .locationAuthorizationResult(let status):
                state.isLocationAvailable = status.isGranted
                return .none
            case .speed(let speedAction):
                // A pause auto-pause itself made is eligible to auto-resume. One the rider
                // tapped needs a manual Resume (#102), unless Resume When Moving is on and the ride
                // has stopped since (#267) or `manualPauseGraceSeconds` have passed (#504). Neither
                // resumes while the Finish alert is up (#686): a rider at that alert is done, and
                // walking the bike away from it must not restart the ride behind it. Cancel hands
                // the pause back. That also leaves an auto-end's pause, which always raises the
                // alert, and End Ride's (#524) to the rider. The bar
                // is `movingSpeedMPS`, not any speed at all: GPS noise alone used to clear `> 0`
                // and undo the pause on the next sample (#262). With a wheel sensor the source, GPS
                // can clear it too, past a frozen wheel's 0 (`canGPSResumeFrozenWheel`, #643).
                if state.recordingState == .paused {
                    state.pausedAt = state.pausedAt ?? date.now
                    if let speedMPS = state.speed.speedMPS, speedMPS <= Self.stationarySpeedMPS {
                        state.hasStoppedWhilePaused = true
                    }
                }
                let isManualPauseArmed = state.hasStoppedWhilePaused
                    || state.pausedAt.map { date.now.timeIntervalSince($0) >= Self.manualPauseGraceSeconds } == true
                let canAutoResume = state.finishAlert == nil
                    && (state.isAutoPaused || (state.preferences.isResumeWhenMovingEnabled && isManualPauseArmed))
                let canGPSResume = canAutoResume && canGPSResumeFrozenWheel(state)
                // Only fixes GPS could resume on count. Ones from before, such as a Pause tapped
                // while coasting (#267), show the rider moving up to the stop that arms the pause,
                // and would undo it the moment the wheel read stopped.
                if state.recordingState == .paused, case .gpsSpeedReceived = speedAction {
                    state.gpsMovingFixes = canGPSResume && isGPSMoving(state, atLeast: Self.gpsResumeSpeedMPS)
                        ? state.gpsMovingFixes + 1 : 0
                }
                var effect: Effect<Action> = .none
                if canAutoResume, (state.speed.speedMPS ?? 0) >= Self.movingSpeedMPS {
                    effect = resume(&state)
                } else if canGPSResume, state.gpsMovingFixes >= Self.gpsResumeFixCount {
                    let wheel = state.speed.speedMPS ?? -1
                    let gps = state.speed.latestGPSSpeedMPS ?? -1
                    let accuracy = state.horizontalAccuracy
                    logger.notice(
                        """
                        auto-resume on gps — wheel \
                        \(wheel, format: .fixed(precision: 2), privacy: .public) m/s, gps \
                        \(gps, format: .fixed(precision: 2), privacy: .public) m/s, accuracy \
                        \(accuracy, format: .fixed(precision: 1), privacy: .public) m
                        """
                    )
                    effect = resume(&state)
                    // Spent until the wheel next reads moving (`.elapsedTick` restores it): a wheel still
                    // at 0 is the bike on a rack, not a freeze, after `autoPauseZeroSpeedSeconds`, and the
                    // pause that follows stays put rather than resuming again on the next fixes.
                    state.gpsMovingVetoSeconds = Self.maxGPSMovingVetoSeconds
                }
                // Every displayed reading, after the resume above so the one that resumes
                // counts too. Same "moving" bar as distance; the source is `SpeedFeature`'s
                // choice, so a wheel sensor beats GPS (#381). Each reading once, as it arrives:
                // a banner or a link change showing the same value again is not a new reading,
                // and `MaxSpeedGate` judges a reading against the ones before it (#540).
                if state.recordingState == .active,
                   let reading = Self.newlyDisplayedReading(speedAction, state.speed, now: date.now),
                   reading.mps > Self.stationarySpeedMPS, reading.mps > state.maxSpeedMPS {
                    let speedMPS = reading.mps
                    let verdict = MaxSpeedGate.verdict(
                        speedMPS, from: state.speed.activeSpeedSource, speedAccuracy: state.speedAccuracy,
                        at: reading.time, priorReadings: reading.priorReadings
                    )
                    if verdict == .admitted {
                        state.maxSpeedMPS = speedMPS
                    } else if maxRefusalLogGates.withValue({
                        $0[verdict, default: LogSampleGate(bucketSeconds: 60)]
                            .admit(uptime: ProcessInfo.processInfo.systemUptime)
                    }) {
                        // Says which check refused, so `log collect` shows a gate refusing honest
                        // readings. At most one a minute per check: a ride whose every fix has an
                        // accuracy past the ceiling refuses every reading that would raise the max.
                        let source = state.speed.activeSpeedSource.rawValue
                        let accuracy = state.speedAccuracy ?? -1
                        let maxSpeedMPS = state.maxSpeedMPS
                        logger.notice(
                            """
                            max speed refused \(speedMPS, format: .fixed(precision: 2), privacy: .public) m/s \
                            from \(source, privacy: .public): \(verdict.rawValue, privacy: .public) \
                            (gps speed accuracy \(accuracy, format: .fixed(precision: 2), privacy: .public) m/s) \
                            — max stays \(maxSpeedMPS, format: .fixed(precision: 2), privacy: .public) m/s; \
                            at most one line a minute for this reason
                            """
                        )
                    }
                }
                return effect
            case .weatherSheetOpened:
                return openWeatherSheet(&state)
            case .routeWindEstimated(let estimate):
                return loadRouteWind(&state, estimate: estimate)
            case .weather(.forecastLoaded):
                // Each fresh forecast where the rider is also checks the route ahead for rain
                // (#152). Matched after `RideWeatherFeature` has stored it, which the check reads.
                return checkRainAhead(&state)
            case .calibration, .sensorHealth, .weather:
                return .none
            case .navigation(.delegate(.turnAnnounced(let direction))):
                // Whether the turn's tone sounds is the orchestrator's call: it knows whether radar
                // has the speaker (#198).
                return .send(.alertOrchestrator(.turnAnnounced(direction)))
            case .navigation:
                return .none
            case .alertOrchestrator:
                return .none
            case .trackRecorder:
                return .none
            case .liveActivity:
                return .none
            }
        }
        // Radar targets arrive continuously and recording state changes from five
        // places, but suspension itself flips rarely — so it is forwarded on the
        // transition rather than on every input that feeds it.
        .onChange(of: \.isCalibrationSuspended) { _, isSuspended in
            Reduce { _, _ in
                .send(.calibration(.suspensionChanged(isSuspended)))
            }
        }
        // Recording state changes from five places too; the cadence tally and the link-loss count
        // only need to know whether it is `.active`, so it is forwarded on the transition.
        .onChange(of: \.recordingState) { _, recordingState in
            Reduce { state, _ in
                state.cadence.isRecording = recordingState == .active
                state.sensorHealth.isRecording = recordingState == .active
                return .none
            }
        }
        .ifLet(\.$finishAlert, action: \.finishAlert)
        // Last, so it reads each tick's values once the ride has applied them (#308).
        LiveActivityFeature()
    }

    /// A speed `SpeedFeature` has just put on the dashboard, when, and the readings displayed
    /// before it: what `MaxSpeedGate` judges (#540).
    private struct DisplayedReading {
        var mps: Double
        var time: Date
        var priorReadings: ArraySlice<SpeedSample>
    }

    /// The reading a `SpeedFeature` action has just put on the dashboard (#540). Nil for GPS's
    /// silent shadow behind a wheel sensor, and for a banner or a link change that shows nothing new.
    private static func newlyDisplayedReading(
        _ action: SpeedFeature.Action, _ speed: SpeedFeature.State, now: Date
    ) -> DisplayedReading? {
        switch action {
        case .bleSpeedReceived:
            return appendedReading(speed)
        case .gpsSpeedReceived:
            return speed.activeSpeedSource == .gps ? appendedReading(speed) : nil
        case .bleFallbackTimedOut, .bleConnectionChanged(.disconnected):
            // A fallback shows the latest fix without recording it as a sample (#381), so it is
            // judged as of now against every reading so far. A disconnect after the stale timeout
            // already switched to GPS promotes nothing: the fix on screen is already the last
            // sample, judged when it arrived, and must not be judged again with itself as a
            // reference. A promoted fix that happens to equal the last sample is skipped too,
            // which can only leave the max where it is.
            guard speed.activeSpeedSource == .gps, let mps = speed.speedMPS,
                  speed.speedSamples.last?.mps != mps
            else { return nil }
            return DisplayedReading(mps: mps, time: now, priorReadings: speed.speedSamples[...])
        default:
            return nil
        }
    }

    /// The reading `SpeedFeature` appended this action. Its own sample is the last one, so it is
    /// judged at that sample's time against the samples before it. Never against the whole list
    /// at a second read of the clock: a moment later its own sample would be in the window, and
    /// would always pass and always count as the reference it needs (#540 review).
    private static func appendedReading(_ speed: SpeedFeature.State) -> DisplayedReading? {
        guard let own = speed.speedSamples.last else { return nil }
        return DisplayedReading(mps: own.mps, time: own.time, priorReadings: speed.speedSamples.dropLast())
    }

    /// The only place the dashboard layout is written (#139 review). An edit that breaks a layout
    /// rule would render at once — duplicate `ForEach` ids, no pages — and then be swapped for the
    /// factory layout on the next launch, so it is refused rather than saved.
    /// Returns whether it was saved, so an edit can skip what follows from a refused one.
    @discardableResult
    private func setDashboardLayout(_ layout: DashboardLayout, in state: inout State) -> Bool {
        guard DashboardLayoutValidator.isValid(layout) else {
            reportIssue("Refused an invalid dashboard layout: \(layout)")
            return false
        }
        state.$preferences.withLock { $0.dashboardLayout = layout }
        return true
    }

    /// Applies a resolved bpm reading — from either source — to the displayed state.
    /// Through the profile's own facade rather than unpacking it into maxHR/restingHR
    /// here — M5's HealthKit terms then thread through one place instead of every call
    /// site that re-assembles the pair. Factored out (#161) so BLE, HealthKit, and the
    /// disconnect fallback can never derive the zone differently by accident.
    private func applyHeartRateReading(
        _ bpm: Int,
        from provenance: SensorSource,
        to state: inout State
    ) {
        state.heartRateBPM = bpm
        state.heartRateProvenance = bpm > 0 ? provenance : .none
        // A living rider is never at 0 bpm, so a zero is the sensor saying "no reading",
        // not a measurement — but Karvonen classifies it as zone 1 (< 60% HRR), which
        // left W4 showing "—" while W12 showed "Z1" and both widgets tinted themselves
        // zone-1 green (#221). Zone 0 is the "no zone" sentinel both widgets already
        // render as "—", and is what the unpair path has always set.
        state.hrZone = bpm > 0
            ? state.riderProfile.zone(
                forBPM: bpm,
                healthResting: state.healthRestingBPM,
                healthMax: state.healthMaxBPM,
                healthZoneCeilings: state.healthZoneCeilingsBPM
              ).rawValue
            : 0
        guard bpm > 0 else { return }
        state.heldHR = HeldHeartRate(bpm: bpm, zone: state.hrZone, heldSince: date.now)
        state.hrSamples.append(HeartRateSample(time: date.now, bpm: bpm))
        let cutoff = date.now.addingTimeInterval(-CadenceFeature.historyWindow)
        state.hrSamples.removeAll { $0.time < cutoff }
        // Only recorded time feeds the ride's average and max (#379): a café stop with the
        // strap still on shows the rider's heart rate, but must not pull Avg HR toward resting.
        guard state.recordingState == .active else { return }
        state.hrSampleCount += 1
        state.hrSampleSum += Double(bpm)
        state.maxHeartRateBPM = max(state.maxHeartRateBPM, bpm)
    }

    /// Drops the held reading once it has aged past `hrHoldWindow` (#221), so the
    /// dashboard falls to "—" rather than showing a stale number indefinitely.
    ///
    /// Swept on `.elapsedTick` rather than answered in `displayHeartRateBPM`, for the
    /// same reason `expireStaleHealthKitSample` is: state can't reach `@Dependency(\.date)`,
    /// and a 1 Hz sweep is exactly the resolution a 5-second window needs.
    private func expireHeldHR(in state: inout State) {
        guard let held = state.heldHR,
              date.now.timeIntervalSince(held.heldSince) >= Self.hrHoldWindow
        else { return }
        state.heldHR = nil
    }

    /// Records that the strap sent a contact-loss zero (#221).
    ///
    /// A zero is not a reading, so it does not go through `applyHeartRateReading` — it
    /// clears the live value (leaving `heldHR` to carry the display, and leaving
    /// `makeTrackPoint` nothing to record for this second) without touching a HealthKit
    /// reading that has already been promoted to cover this same silence. Without that
    /// last guard the strap's 1 Hz zeros would knock the cover down every second and
    /// `coverSilentStrapWithHealthKit` would re-promote — re-counting one sample into
    /// the ride average once per second.
    private func markStrapSilent(in state: inout State) {
        guard state.heartRateProvenance != .appleWatch else { return }
        state.heartRateBPM = 0
        state.hrZone = 0
        state.heartRateProvenance = .none
    }

    /// Promotes the HealthKit shadow sample when nothing else has a reading to show
    /// (#221) — including while a strap is still *paired* but sending contact-loss
    /// zeros, which is the case #161's disconnect-only fallback could never reach.
    ///
    /// Ordered strictly after the BLE hold: a two-second-old strap reading beats a
    /// HealthKit sample that may be minutes old (`healthKitHRStalenessWindow`), so this
    /// only fires once the hold has expired. Idempotent by construction — it promotes
    /// only into an empty display, and its own promotion fills that display.
    private func coverSilentStrapWithHealthKit(in state: inout State) {
        guard state.heartRateBPM == 0, state.heldHR == nil else { return }
        guard let sample = state.healthKitHRSample else { return }
        applyHeartRateReading(sample.bpm, from: .appleWatch, to: &state)
    }

    /// Snapshot of the current running aggregates, written to the persisted Ride
    /// both at the 30s checkpoint and at ride end (#171). Gated on sample *count*,
    /// not "value > 0" — a genuine 0 bpm/rpm max would otherwise be misreported as
    /// "no data."
    private func makeRideSummaryUpdate(from state: State) -> RideSummaryUpdate {
        let recordingState: Ride.RecordingState = switch state.recordingState {
        case .paused: .paused
        case .ended: .ended
        case .active, .idle: .active
        }
        return RideSummaryUpdate(
            rideId: state.rideId,
            recordingState: recordingState,
            durationSeconds: TimeInterval(state.elapsedSeconds),
            distanceMeters: state.distanceMeters,
            averageSpeedMPS: state.averageSpeedMPS,
            maxSpeedMPS: state.maxSpeedMPS,
            averageHeartRateBPM: state.hrSampleCount > 0 ? state.averageHeartRateBPM : nil,
            maxHeartRateBPM: state.hrSampleCount > 0 ? state.maxHeartRateBPM : nil,
            averageCadenceRPM: state.cadence.pedalingSampleCount > 0
                ? state.cadence.averageCadenceRPM : nil,
            maxCadenceRPM: state.cadence.pedalingSampleCount > 0
                ? state.cadence.maxCadenceRPM : nil,
            vehiclePassCount: state.vehiclePassCount,
            isAutoPaused: state.isAutoPaused,
            zeroSpeedSeconds: state.zeroSpeedSeconds,
            speedSampleCount: state.speedSampleCount,
            hrSampleCount: state.hrSampleCount,
            cadenceSampleCount: state.cadence.pedalingSampleCount,
            cadenceSecondsByRPM: state.cadence.secondsByRPM,
            cadenceCoastingSeconds: state.cadence.coastingSeconds,
            trackSegmentIndex: state.trackSegmentIndex,
            pauses: state.pauses,
            weather: state.weather.samples,
            route: state.route,
            routeProgressMeters: state.navigation.progressMeters,
            isRouteComplete: state.navigation.isRouteComplete
        )
    }

    /// Health's body mass, and whether the read threw rather than finding none (#460).
    private static func readBodyMass(_ healthKitClient: HealthKitClient) async -> (kilograms: Double?, isReadFailed: Bool) {
        do {
            return (try await healthKitClient.fetchBodyMass(), false)
        } catch {
            return (nil, true) // Logged inside HealthKitClient.
        }
    }

    /// S15's stats as the dashboard has them at the finish (#460), deferred to the effect since the
    /// energy estimate runs over the whole track. Nil when the live state doesn't cover all of the
    /// ride — a resume whose saved track hasn't come back or couldn't be read, or Health's rider
    /// read still out or failed — which would store a partial ride: `finalizeRide` leaves it owed
    /// instead.
    private func liveFinishStats(from state: State) -> (@Sendable () -> RideFinishStats)? {
        guard !state.isSavedTrackPending, !state.isSavedTrackMissing,
              state.energyRider != .loading, !state.isBodyMassReadFailed else { return nil }
        let elevation = state.elevation
        let track = state.calorieTrack
        let calories = state.calories
        let seconds = state.elapsedSeconds
        let movingSeconds = state.speedSampleCount
        let distance = state.distanceMeters
        let rider = state.energyRider.rider
        return {
            RideFinishStats(elevation: elevation, calorieTrack: track, calories: calories,
                            elapsedSeconds: seconds, movingSeconds: movingSeconds,
                            distanceMeters: distance, rider: rider)
        }
    }

    /// A hard radar unpair or reconnect timeout is data loss, not a
    /// resolved-then-vanished vehicle — wipe tracking without evaluating pass
    /// criteria, or every vehicle mid-track at the moment of a BLE drop would be
    /// misreported as having passed. Shared by both call sites (#172 review).
    private func resetVehiclePassTracking(_ state: inout State) {
        state.vehiclePassTracking = [:]
    }

    /// A resumed ride's elevation (#387), heart-rate seconds (#393), track for W23 (#465) and map
    /// (#503) from before the kill, read back from its saved track in one fetch. A failed read leaves
    /// each at what the ride has done since the resume.
    ///
    /// A phone with a barometer most likely recorded the track from it, and the seed counts it on
    /// the barometer's floor; GPS's coarser one would drop the short rollers the dashboard already
    /// counted, and Ascent would go down across the resume.
    private func seedFromSavedTrack(rideId: UUID, resumedAt: Date) -> Effect<Action> {
        .run { [persistenceClient, altimeterClient] send in
            let points: [TrackPointDTO]
            do {
                points = try await persistenceClient.fetchTrackPoints(rideId)
            } catch {
                logger.error("Reading ride \(rideId, privacy: .public)'s saved track on resume failed: \(error.localizedDescription, privacy: .public) — the map, Ascent, HR time in zone and active calories count from the resume")
                // W23 starts its series at the resume rather than waiting for a track that won't come.
                await send(.calorieTrackSeeded([]))
                return
            }
            let source: AltitudeResolver.Source = altimeterClient.isAvailable() ? .barometric : .gps
            if let seed = ElevationTracker.Seed(savedTrack: points, source: source) {
                await send(.elevationSeeded(seed))
            }
            let secondsByBPM = RideDetailSeries.secondsByBPM(points)
            if !secondsByBPM.isEmpty {
                await send(.heartRateSeeded(secondsByBPM))
            }
            if let watermarks = WatermarkSeed(savedTrack: points, resumedAt: resumedAt) {
                await send(.watermarksSeeded(watermarks))
            }
            // Only the points from before the resume: any flushed since are already on the map.
            let savedSegments = TrackPointDTO.segments(of: points.filter { $0.timestamp < resumedAt })
                .filter { !$0.isEmpty }
                .map { $0.map { Coordinate(latitude: $0.latitude, longitude: $0.longitude) } }
            if !savedSegments.isEmpty {
                await send(.trackSegmentsSeeded(savedSegments))
            }
            await send(.calorieTrackSeeded(points))
        }
    }

    /// W23's minutes so far, worked out from the track once the rider and any saved track are in
    /// (#465): a resumed ride's minutes before the kill, or a fresh ride's first minute when Health
    /// answered after it. Only for an empty series, so it runs once; the minute tick adds the rest.
    /// Not for a resumed ride with no saved track, whose minutes before the resume are unknown.
    private func rebuildCaloriesIfReady(_ state: State) -> Effect<Action> {
        guard let rider = state.energyRider.rider, !state.isSavedTrackPending, !state.isSavedTrackMissing,
              state.calories.isEmpty, state.elapsedSeconds >= CalorieSeries.intervalSeconds
        else { return .none }
        let track = state.calorieTrack
        let seconds = state.elapsedSeconds
        return .run { send in
            await send(.caloriesRebuilt(CalorieSeries.rebuild(track: track, through: seconds, rider: rider)))
        }
    }

    /// Builds the per-second track point for `TrackPointRecorderFeature` (#170). Nil
    /// while there's no GPS fix yet, since `TrackPointDTO.latitude`/`longitude` are
    /// non-optional — ride start already requires a GPS lock (PRD §8.8), so this is rare.
    ///
    /// While the fix behind `coordinate` is too poor to record (#210), or is one a trusted point
    /// has already been written from (`hasUnwrittenFix`), the point keeps the second's sensor
    /// readings but not that position: it holds `lastTrustedCoordinate` and is marked untrusted,
    /// and a reader of the saved track puts it on the line between its trusted neighbours
    /// (`TrackPointDTO.interpolatingUntrustedPositions`). Nil only before the ride's first trusted
    /// point, when there is no position to hold. While fixes keep arriving,
    /// `GPSFixFilter.lastResortInterval` bounds how long the position can go untrusted.
    ///
    /// And nil for a tick under `minimumTrackPointSpacing` after the last recorded point
    /// (#582). That is mostly the timer's catch-up tick, which isn't a second of its own. It can
    /// also be an on-time tick right after one the main actor held up by over half a second:
    /// dropping that one leaves a gap under 1.5 s, which a consumer reads better than two points
    /// under half a second apart. The guard sits on the timestamp, not on the timer: when the
    /// main actor is the thing running late, the two timer instants are seconds apart but both
    /// reducer runs read the same `date.now`. A wall clock set back gives a negative gap, and
    /// that tick still records: waiting for the clock to catch up would drop the track for as
    /// long as it was set back.
    private func makeTrackPoint(from state: State) -> TrackPointDTO? {
        let isTrusted = state.isFixRecordable && state.hasUnwrittenFix
        guard let coordinate = isTrusted ? state.coordinate : state.lastTrustedCoordinate
        else { return nil }
        let now = date.now
        // `calorieTrack` is every point recorded this ride, in order, so its last is the previous one.
        if let previous = state.calorieTrack.last?.timestamp,
           (0..<Self.minimumTrackPointSpacing).contains(now.timeIntervalSince(previous)) {
            return nil
        }
        return TrackPointDTO(
            rideId: state.rideId,
            timestamp: now,
            latitude: coordinate.latitude,
            longitude: coordinate.longitude,
            altitudeMeters: state.altitude,
            horizontalAccuracyMeters: state.horizontalAccuracy,
            speedMPS: state.speed.speedMPS,
            speedSource: state.speed.activeSpeedSource,
            // Absent, not zero, for a second with no live reading — `SensorSource.none`'s
            // own contract, and PRD §8.7's. Gated on the reading rather than on
            // `hrSource`, which reports a connected strap even while it is sending its
            // no-contact zeros: that gate exported 162 `<gpxtpx:hr>0</gpxtpx:hr>` elements
            // across the 572 track points of ride 2026-09-08, pulling a consumer's mean
            // HR from the real 98 bpm down to 70 (#221). Unlike cadence, where 0 rpm is a
            // real measurement (#211), no living rider is at 0 bpm.
            //
            // `heartRateBPM`, not `displayHeartRateBPM`: a held value is a display
            // affordance, and repeating it once a second would fabricate measurements.
            heartRateBPM: state.isHeartRateRecordable ? state.heartRateBPM : nil,
            heartRateSource: state.isHeartRateRecordable ? state.heartRateProvenance : .none,
            cadenceRPM: state.cadence.cadenceRPM,
            powerWatts: nil,
            segmentIndex: state.trackSegmentIndex,
            isPositionTrusted: isTrusted
        )
    }

    /// The Finish alert, for the rider's Finish tap, auto-end and End Ride (#524). The last two
    /// raise it with no rider at the screen. SwiftUI won't show an alert from a view already
    /// showing a sheet, so every dashboard sheet steps aside.
    private static func presentFinishAlert(_ state: inout State) {
        state.isAddWidgetPresented = false
        state.isSensorsSheetPresented = false
        state.finishAlert = AlertState {
            TextState("Finish Ride")
        } actions: {
            ButtonState(role: .destructive, action: .confirmFinish) {
                TextState("Finish")
            }
            ButtonState(role: .cancel) {
                TextState("Cancel")
            }
        }
    }

    /// Every pause, manual or auto. The checkpoint matters most for auto-pause: the 30 s periodic
    /// one only fires while `.active` (`.elapsedTick`'s guard), so without it a ride killed while
    /// paused would resume as stale `.active` data (#175 review). Stopping the recorder keeps
    /// `trackRecorder.isRecording == (recordingState == .active)`, which `.task` relies on when it
    /// leaves the recorder off for a ride resumed paused (#392).
    private func pause(_ state: inout State) -> Effect<Action> {
        let now = date.now
        state.recordingState = .paused
        state.pausedAt = now
        // Before the checkpoint, so a kill while paused keeps the pause. `isAutoPaused` is set
        // before this by `.autoPauseTriggered`.
        state.pauses.open(at: now, isAuto: state.isAutoPaused)
        let update = makeRideSummaryUpdate(from: state)
        return .merge(
            .send(.trackRecorder(.pauseRecording)),
            .run { [persistenceClient] _ in
                try? await persistenceClient.updateRideSummary(update)
            }
        )
    }

    /// Every resume, manual or auto — one path, so a crash-resumed auto-paused ride restarts the
    /// recorder (#392) and an auto-resume checkpoints like a manual one.
    private func resume(_ state: inout State) -> Effect<Action> {
        state.recordingState = .active
        state.zeroSpeedSeconds = 0
        state.isAutoPaused = false
        state.hasStoppedWhilePaused = false
        state.pausedAt = nil
        state.gpsMovingFixes = 0
        state.pauses.close(at: date.now)
        // The backstops wait from the resume, as from ride start, not from the last point before
        // the pause. And the held fix is judged again on that clock: one the pause let through
        // on its long wait would otherwise be the new stretch's first trusted point (#624 review).
        state.lastRecordablePositionAt = date.now
        let wasRecordable = state.isFixRecordable
        state.isFixRecordable = GPSFixFilter.isTrustworthy(state.horizontalAccuracy)
        if wasRecordable != state.isFixRecordable {
            logRecordingGate(isOpen: state.isFixRecordable, accuracyMeters: state.horizontalAccuracy)
        }
        beginTrackSegment(&state)
        // After `beginTrackSegment`, so the checkpoint this resume writes already
        // carries the new segment index — a kill before the next one would
        // otherwise resume into the segment that just ended (#263).
        let update = makeRideSummaryUpdate(from: state)
        return .merge(
            .send(.trackRecorder(.resumeRecording)),
            .run { [persistenceClient] _ in
                try? await persistenceClient.updateRideSummary(update)
            }
        )
    }

    /// The recording log's gate line (#210), which a ride's forensics replay the filter from, so
    /// every change of `isFixRecordable` writes one.
    private func logRecordingGate(isOpen: Bool, accuracyMeters: Double) {
        let gate = isOpen ? "open" : "shut"
        logger.notice(
            """
            recording gps gate \
            \(gate, privacy: .public) — accuracy \
            \(accuracyMeters, format: .fixed(precision: 1), privacy: .public) m
            """
        )
    }

    /// Opens the next track segment (#263): the points recorded from here on are stamped
    /// with a new index and the live map starts a new polyline, so neither joins the last
    /// position before the pause to the first one after it.
    ///
    /// Called only from `resume`. Starting a segment on *pause* instead would leave an empty
    /// one hanging on any ride the rider finished without resuming.
    ///
    /// The elevation profile breaks there too (#387): whatever the altitude did while paused — a
    /// lift, a train — wasn't ridden.
    private func beginTrackSegment(_ state: inout State) {
        state.trackSegmentIndex += 1
        state.trackSegments.append([])
        state.elevation.restart()
    }

    /// Drops a HealthKit shadow sample once it's aged past `healthKitHRStalenessWindow`
    /// (#161), so `hrSource` never keeps reporting `.healthKit` for a reading no longer
    /// safe to call live. Called both continuously (`.elapsedTick`) and at the moment
    /// of promotion (`.hrPairingChanged` disconnect) so the two paths can't disagree.
    private func expireStaleHealthKitSample(in state: inout State) {
        guard let sample = state.healthKitHRSample,
              date.now.timeIntervalSince(sample.receivedAt) >= Self.healthKitHRStalenessWindow
        else { return }
        state.healthKitHRSample = nil
    }

    /// Whether the latest fix has the rider moving: fresh, trustworthy, and at `movingSpeedMPS`
    /// or above (#623). Moving speed, not any speed: a stationary phone's GPS reads a few cm/s
    /// of noise (#262), and the threshold auto-resume uses keeps that noise out. Trustworthy in
    /// both position and speed: a 1 m/s reading the fix itself says is ±3 m/s can't tell moving
    /// from stopped. A fix stamped after now (the wall clock stepped back) isn't fresh.
    ///
    /// - Parameter minimumSpeedMPS: `gpsResumeSpeedMPS` when GPS is to resume a pause (#643).
    private func isGPSMoving(_ state: State, atLeast minimumSpeedMPS: Double = Self.movingSpeedMPS) -> Bool {
        guard let fixAt = state.lastGPSFixAt,
              (0...Self.movingGPSFixMaxAge).contains(date.now.timeIntervalSince(fixAt)),
              GPSFixFilter.isTrustworthy(state.horizontalAccuracy),
              MaxSpeedGate.isTrustworthy(speedAccuracy: state.speedAccuracy),
              let gpsSpeed = state.speed.latestGPSSpeedMPS
        else { return false }
        return gpsSpeed >= minimumSpeedMPS
    }

    /// Whether GPS may resume a pause the wheel sensor's reading is keeping (#643), once `isGPSMoving`
    /// has held for `gpsResumeFixCount` fixes in a row: the wheel is the source, the veto isn't
    /// spent, and auto-pause is on. Only asked of a pause that may auto-resume at all, so never
    /// behind the Finish alert (`canAutoResume`, #686). A sensor can read 0 for several seconds as
    /// the rider pulls away (#623), and the ride stayed paused through them, so that stretch was
    /// missing from the track, distance and time. Only when the ride resumes changes: the wheel still
    /// owns the displayed speed and distance.
    ///
    /// Auto-pause is what pauses again a GPS resume the wheel never confirms, the bike on a rack;
    /// without it that ride would run until auto-end.
    private func canGPSResumeFrozenWheel(_ state: State) -> Bool {
        state.speed.activeSpeedSource == .bleWheel
            && state.gpsMovingVetoSeconds < Self.maxGPSMovingVetoSeconds
            && state.preferences.isAutoPauseEnabled
    }

    /// The name the ride-end export carries. An untitled ride gets S10's default name first,
    /// stored before the file is written, so the file carries it (#286). Before this, every
    /// export went out unnamed, and S10 then renamed nearly every ride to its default on dismiss.
    ///
    /// Returns the stored title, so the file and the row always agree. If saving the default
    /// fails, the ride stays untitled; S10 then names it on dismiss, and that rename rewrites the file.
    ///
    /// The calendar is resolved here, not on the reducer, so it is read only when a name is
    /// actually made.
    private static func titleForExport(
        _ rideId: UUID,
        _ inputs: GPXExporter.Inputs,
        persistenceClient: PersistenceClient
    ) async -> String {
        guard inputs.ride.title.isEmpty else { return inputs.ride.title }
        @Dependency(\.calendar) var calendar
        let title = RideTitle.defaultTitle(
            routeName: inputs.ride.routeName,
            startedAt: inputs.ride.startedAt,
            segments: RideMapThumbnail.drawableSegments(inputs.trackPoints),
            calendar: calendar
        )
        do {
            try await persistenceClient.renameRide(rideId, title)
            return title
        } catch {
            logger.error("Naming ride \(rideId, privacy: .public) at ride end failed: \(error.localizedDescription, privacy: .public) — its GPX goes out unnamed")
            return ""
        }
    }
}

extension ActiveRideFeature.State {
    /// Seeds a resumed ride's cumulative aggregates from its last-persisted
    /// checkpoint (#175, `PersistenceClient.fetchResumableRide`). Transient
    /// UI/sensor fields (coordinate, trackSegments, radar/BLE connection state,
    /// etc.) are left at `State()`'s defaults — `.task`'s existing scan/reconnect
    /// effects repopulate those naturally, same as a fresh ride, and its read of the
    /// saved track puts the map's segments from before the kill back (#503); rebuilding
    /// them was explicitly out of scope for #175.
    ///
    /// An extension initializer rather than one declared inside `State` itself —
    /// the latter would suppress the synthesized memberwise initializer that every
    /// existing test and preview already constructs `State(...)` literals through.
    init(resuming summary: RideSummaryUpdate) {
        // `fetchResumableRide` filters on `endedAt == nil`, which every write
        // path keeps in lockstep with `recordingState != .ended` — if that ever
        // stopped being true, resuming a dead ride as live would be a worse
        // failure than crashing here (#175 review).
        assert(summary.recordingState != .ended, "State(resuming:) received an already-ended Ride")

        self.init()
        rideId = summary.rideId
        // Faithfully restores active vs. manually paused — "resume recording from
        // it" (#175), not silently un-pausing a ride the rider had stopped.
        recordingState = summary.recordingState == .paused ? .paused : .active
        cadence.isRecording = recordingState == .active
        sensorHealth.isRecording = recordingState == .active
        // Only meaningful alongside `.paused` (`.pauseTapped`/`.resumeTapped`
        // always clear it) — restoring it lets the `case .speed` auto-resume
        // guard keep working after a resume exactly as it did before the kill,
        // instead of silently requiring a manual Resume tap every time.
        isAutoPaused = summary.isAutoPaused
        // Bounded to the same one-checkpoint-window staleness as every other
        // field here — worst case, the auto-pause/auto-end grace period runs a
        // little longer than it would have, never a little shorter.
        zeroSpeedSeconds = summary.zeroSpeedSeconds
        // The coordinates aren't restored here — `.task` reads them back from the saved
        // track (#503) — but the *index* has to be: resuming at 0 would stamp the rest of
        // the ride with the first segment's index, and the export would merge every earlier
        // stretch of riding into the last one.
        //
        // And a ride that comes back `.active` continues into the *next* segment, not the
        // one it was killed in. The app was not running for the gap, so no points exist for
        // it however far the rider travelled — restoring the index unchanged would stamp
        // the points after the kill with the same one as the points before it, and the
        // export would draw a chord across the gap. That is #263's defect with a kill in
        // place of the pause. A ride that comes back `.paused` needs no bump: it records
        // nothing until the resume that opens its own segment.
        trackSegmentIndex = summary.trackSegmentIndex + (recordingState == .active ? 1 : 0)
        // A ride killed while paused comes back with its pause open, for the resume to close.
        // One killed while recording has none open: nobody paused for the gap.
        pauses = summary.pauses
        // The rest of W10's state starts over: the next fix fetches a fresh forecast (#151).
        weather.samples = summary.weather
        elapsedSeconds = Int(summary.durationSeconds)
        distanceMeters = summary.distanceMeters
        // W23 waits for the saved track before estimating anything (#465).
        isSavedTrackPending = true
        maxSpeedMPS = summary.maxSpeedMPS
        // The running averages are seeded from their *real* persisted sample
        // counts, not a fabricated weight — `average * count` reconstructs the
        // true prior sum, so a post-resume sample is weighted correctly against
        // however many samples actually preceded it, rather than always as if
        // exactly one had. A zero count also tells "no real sample yet" apart
        // from "genuinely averaged zero", which `averageSpeedMPS` alone (a
        // non-optional Double) can't.
        // Speed needs only its count: Avg speed is distance over moving seconds (#381), and
        // distance is restored above.
        speedSampleCount = summary.speedSampleCount
        if let avgHR = summary.averageHeartRateBPM, summary.hrSampleCount > 0 {
            hrSampleCount = summary.hrSampleCount
            hrSampleSum = Double(avgHR) * Double(summary.hrSampleCount)
        }
        maxHeartRateBPM = summary.maxHeartRateBPM ?? 0
        if let avgCadence = summary.averageCadenceRPM, summary.cadenceSampleCount > 0 {
            cadence.pedalingSampleCount = summary.cadenceSampleCount
            cadence.cadenceSum = Double(avgCadence) * Double(summary.cadenceSampleCount)
        }
        cadence.maxCadenceRPM = summary.maxCadenceRPM ?? 0
        // W5's detail sheet (#340): without these its zone and coasting times would cover
        // only the post-resume stretch, while the Avg/Max restored above reach back past the
        // kill. Both keep accumulating from here, over recorded time only (#379).
        cadence.secondsByRPM = summary.cadenceSecondsByRPM
        cadence.coastingSeconds = summary.cadenceCoastingSeconds
        // Nil stays nil: a ride that had no radar before the kill still has none (#285).
        vehiclePassCount = summary.vehiclePassCount
        // The route, and how far along it the ride had got (#197): `.task` reloads the route,
        // and the first fix looks for the rider from that far in — so the leg of an
        // out-and-back they were on is the one they come back on.
        route = summary.route
        navigation.progressMeters = summary.routeProgressMeters
        // And whether it had finished (#406): otherwise the ring would read short of full, and
        // riding on past the end would match nothing and go off route.
        navigation.isRouteComplete = summary.isRouteComplete
        // The `.onChange` forwarders only see transitions, and a paused resume starts with
        // the parent already suspended — so seed the child here, or a paused ride feeds the
        // window until something flips suspension (#610). Last, because it derives from
        // recording, radar and navigation state, and must see whatever this init restores.
        calibration.isSuspended = isCalibrationSuspended
    }
}
