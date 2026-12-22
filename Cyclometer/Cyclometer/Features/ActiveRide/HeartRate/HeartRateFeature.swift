import ComposableArchitecture
import Foundation

/// The dashboard's active HR source (#161). BLE always wins when both are present;
/// see `HeartRateFeature.State.hrSource`.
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
/// Display-only. `ActiveRideFeature.makeTrackPoint` deliberately ignores this — a per-second
/// time series that repeated a held value would be fabricating measurements the strap never took.
struct HeldHeartRate: Equatable, Sendable {
    let bpm: Int
    let zone: Int
    let heldSince: Date
}

/// The ride's heart rate (#726): a BLE strap, with Apple Watch readings from HealthKit behind it,
/// resolved into the reading, zone, aggregates and history W4, W12 and the Heart Rate sheet show.
///
/// `ActiveRideFeature`'s 1 Hz `.elapsedTick` runs two steps on this state itself, as plain calls rather
/// than sent actions: `State.tick(at:)` before the second's track point is made, and
/// `State.trackPointRecorded(_:)` after (#752). Sent actions would land after the track point, and the
/// point would record a reading the tick should already have cleared (#221). The `.tick` and
/// `.trackPointRecorded` actions run the same two steps, for this feature's own tests.
@Reducer
struct HeartRateFeature {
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

    @Dependency(\.bleHRClient) var bleHRClient
    @Dependency(\.healthKitClient) var healthKitClient
    @Dependency(\.date) var date

    @ObservableState
    struct State: Equatable {
        var heartRateBPM: Int = 0
        var hrZone: Int = 0
        /// Count of non-zero bpm readings applied to `heartRateBPM`, paired with
        /// `hrSampleSum` (#171).
        var hrSampleCount: Int = 0
        var hrSampleSum: Double = 0
        var maxHeartRateBPM: Int = 0
        /// Recorded seconds at each bpm, for the Heart Rate sheet's time in zone (#145). Fed the
        /// track points the recorder writes, by S10's rule, so the sheet shows what S10 will.
        /// A ride resumed after a crash adds its saved track's seconds (`.seeded`, #393).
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
        /// `ActiveRideFeature.makeTrackPoint` needs the latter — a recorded provenance tag
        /// that named the wrong sensor would be worse than no tag.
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
        /// at each pairing transition. `nil` once it has passed.
        var hrWarmUpEndsAt: Date? = nil
        /// Whether the ride is actively recording. Driven by `ActiveRideFeature` from its
        /// `recordingState`, as `CadenceFeature.State.isRecording` is: readings keep arriving
        /// through a pause and still show, but only recorded time feeds the average and max (#379).
        var isRecording = false
        /// The rider's HR overrides (#96). Read-only here — the dashboard derives
        /// zones from the profile but never edits it; that is Settings' job.
        ///
        /// Zones resolve from this on each reading rather than from a seeded copy, so
        /// a profile edit needs no lifecycle action. Max and resting were hardcoded
        /// to 190/55 before #96, which disagreed with the 60 that DataModel.md §3.5
        /// has always specified as the resting default.
        @SharedReader(.riderProfile) var riderProfile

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
    }

    enum Action: Equatable {
        case startListening
        case heartRateUpdated(Int)
        case hrPairingChanged(Bool)
        case healthProfileFetched(restingBPM: Int?, maxBPM: Int?, zoneCeilingsBPM: [Int]?)
        case healthKitHeartRateUpdated(Int)
        /// A resumed ride's seconds at each bpm before the kill, from its saved track (#393).
        case seeded([Int: Int])
        /// The ride's 1 Hz sweep, while recording: `State.tick(at:)`, which `ActiveRideFeature.elapsedTick`
        /// calls directly before the second's track point is made.
        case tick
        /// The second's track point, just recorded: `State.trackPointRecorded(_:)`, which
        /// `ActiveRideFeature.elapsedTick` calls directly.
        case trackPointRecorded(TrackPointDTO)
    }

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .startListening:
                return .merge(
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
                    .run { [healthKitClient] send in
                        for await bpm in healthKitClient.heartRateStream() {
                            await send(.healthKitHeartRateUpdated(bpm))
                        }
                    }
                )

            case .heartRateUpdated(let bpm):
                // Everything the strap says during its post-connect warm-up is its own
                // averaging window refilling rather than the rider (#221) — dropped
                // here, before it can reach either the display or the ride average.
                if let warmUpEndsAt = state.hrWarmUpEndsAt {
                    guard date.now >= warmUpEndsAt else { return .none }
                    state.hrWarmUpEndsAt = nil
                }
                if bpm > 0 {
                    state.applyHeartRateReading(bpm, from: .bleHR, at: date.now)
                } else {
                    state.markStrapSilent()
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
                let now = date.now
                state.expireStaleHealthKitSample(at: now)
                if let sample = state.healthKitHRSample {
                    state.applyHeartRateReading(sample.bpm, from: .appleWatch, at: now)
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
                let now = date.now
                state.healthKitHRSample = HealthKitHRSample(bpm: bpm, receivedAt: now)
                // BLE has priority (PRD §8.4); while paired, this is a silent shadow
                // update that doesn't touch the displayed reading — mirrors
                // SpeedFeature.gpsSpeedReceived's identical BLE-vs-GPS guard.
                guard !state.isHRPaired else { return .none }
                state.applyHeartRateReading(bpm, from: .appleWatch, at: now)
                return .none

            case .seeded(let secondsByBPM):
                state.hrSecondsTally.add(secondsByBPM: secondsByBPM)
                return .none

            case .tick:
                state.tick(at: date.now)
                return .none

            case .trackPointRecorded(let point):
                state.trackPointRecorded(point)
                return .none
            }
        }
    }
}

// MARK: - State steps

/// Heart rate's state changes as plain functions of the state and the time (#752), so
/// `ActiveRideFeature.elapsedTick` can run the 1 Hz sweep and the track-point claim at their exact
/// places in its tick without invoking this feature's reducer, and the reducer's own actions take
/// the same paths.
extension HeartRateFeature.State {
    /// The ride's 1 Hz sweep, while recording: stale-sample expiry, hold expiry, the HealthKit cover.
    /// Run before the second's track point is made, so the point never records a reading this
    /// clears (#221).
    mutating func tick(at now: Date) {
        // A HealthKit-derived reading can go stale while it's the one on
        // screen, with no disconnect event to catch it — piggyback the check
        // on the ride's once-a-second tick rather than adding a second timer (#161).
        expireStaleHealthKitSample(at: now)
        if healthKitHRSample == nil,
           !isHRPaired || heartRateProvenance == .appleWatch {
            // Either nothing is paired and the shadow it was living on has aged
            // out (#161), or a paired-but-silent strap was being covered by a
            // HealthKit sample that has now aged out too (#221). Both leave the
            // displayed number with no source behind it.
            heartRateBPM = 0
            hrZone = 0
            heartRateProvenance = .none
        }
        // Ordered hold-then-cover: while the hold is alive the strap's own last
        // reading is the freshest thing available, and only once it expires is a
        // HealthKit sample the best on offer (#221).
        expireHeldHR(at: now)
        coverSilentStrapWithHealthKit(at: now)
    }

    /// The second's track point, just recorded. Run before the next tick's point is made, so that
    /// point sees this one's claim.
    mutating func trackPointRecorded(_ point: TrackPointDTO) {
        // Claim the HealthKit sample this point just carried, so the next
        // tick records absence rather than the same reading again (#221).
        if point.heartRateSource == .appleWatch {
            recordedHealthKitSampleAt = healthKitHRSample?.receivedAt
        }
        hrSecondsTally.add(point)
    }

    /// Applies a resolved bpm reading — from either source — to the displayed state.
    /// Through the profile's own facade rather than unpacking it into maxHR/restingHR
    /// here — M5's HealthKit terms then thread through one place instead of every call
    /// site that re-assembles the pair. Factored out (#161) so BLE, HealthKit, and the
    /// disconnect fallback can never derive the zone differently by accident.
    fileprivate mutating func applyHeartRateReading(_ bpm: Int, from provenance: SensorSource, at now: Date) {
        heartRateBPM = bpm
        heartRateProvenance = bpm > 0 ? provenance : .none
        // A living rider is never at 0 bpm, so a zero is the sensor saying "no reading",
        // not a measurement — but Karvonen classifies it as zone 1 (< 60% HRR), which
        // left W4 showing "—" while W12 showed "Z1" and both widgets tinted themselves
        // zone-1 green (#221). Zone 0 is the "no zone" sentinel both widgets already
        // render as "—", and is what the unpair path has always set.
        hrZone = bpm > 0
            ? riderProfile.zone(
                forBPM: bpm,
                healthResting: healthRestingBPM,
                healthMax: healthMaxBPM,
                healthZoneCeilings: healthZoneCeilingsBPM
              ).rawValue
            : 0
        guard bpm > 0 else { return }
        heldHR = HeldHeartRate(bpm: bpm, zone: hrZone, heldSince: now)
        hrSamples.append(HeartRateSample(time: now, bpm: bpm))
        let cutoff = now.addingTimeInterval(-CadenceFeature.historyWindow)
        hrSamples.removeAll { $0.time < cutoff }
        // Only recorded time feeds the ride's average and max (#379): a café stop with the
        // strap still on shows the rider's heart rate, but must not pull Avg HR toward resting.
        guard isRecording else { return }
        hrSampleCount += 1
        hrSampleSum += Double(bpm)
        maxHeartRateBPM = max(maxHeartRateBPM, bpm)
    }

    /// Drops the held reading once it has aged past `hrHoldWindow` (#221), so the
    /// dashboard falls to "—" rather than showing a stale number indefinitely.
    ///
    /// Swept on the tick rather than answered in `displayHeartRateBPM`, for the
    /// same reason `expireStaleHealthKitSample` is: a computed property has no clock,
    /// and a 1 Hz sweep is exactly the resolution a 5-second window needs.
    private mutating func expireHeldHR(at now: Date) {
        guard let held = heldHR,
              now.timeIntervalSince(held.heldSince) >= HeartRateFeature.hrHoldWindow
        else { return }
        heldHR = nil
    }

    /// Records that the strap sent a contact-loss zero (#221).
    ///
    /// A zero is not a reading, so it does not go through `applyHeartRateReading` — it
    /// clears the live value (leaving `heldHR` to carry the display, and leaving
    /// `ActiveRideFeature.makeTrackPoint` nothing to record for this second) without touching
    /// a HealthKit reading that has already been promoted to cover this same silence. Without
    /// that last guard the strap's 1 Hz zeros would knock the cover down every second and
    /// `coverSilentStrapWithHealthKit` would re-promote — re-counting one sample into
    /// the ride average once per second.
    fileprivate mutating func markStrapSilent() {
        guard heartRateProvenance != .appleWatch else { return }
        heartRateBPM = 0
        hrZone = 0
        heartRateProvenance = .none
    }

    /// Promotes the HealthKit shadow sample when nothing else has a reading to show
    /// (#221) — including while a strap is still *paired* but sending contact-loss
    /// zeros, which is the case #161's disconnect-only fallback could never reach.
    ///
    /// Ordered strictly after the BLE hold: a two-second-old strap reading beats a
    /// HealthKit sample that may be minutes old (`healthKitHRStalenessWindow`), so this
    /// only fires once the hold has expired. Idempotent by construction — it promotes
    /// only into an empty display, and its own promotion fills that display.
    private mutating func coverSilentStrapWithHealthKit(at now: Date) {
        guard heartRateBPM == 0, heldHR == nil else { return }
        guard let sample = healthKitHRSample else { return }
        applyHeartRateReading(sample.bpm, from: .appleWatch, at: now)
    }

    /// Drops a HealthKit shadow sample once it's aged past `healthKitHRStalenessWindow`
    /// (#161), so `hrSource` never keeps reporting `.healthKit` for a reading no longer
    /// safe to call live. Called both continuously (the tick) and at the moment
    /// of promotion (`.hrPairingChanged` disconnect) so the two paths can't disagree.
    fileprivate mutating func expireStaleHealthKitSample(at now: Date) {
        guard let sample = healthKitHRSample,
              now.timeIntervalSince(sample.receivedAt) >= HeartRateFeature.healthKitHRStalenessWindow
        else { return }
        healthKitHRSample = nil
    }
}
