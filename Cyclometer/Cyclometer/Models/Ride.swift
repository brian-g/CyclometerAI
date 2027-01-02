import Foundation
import SwiftData

/// Top-level ride summary, persisted in SwiftData (DataModel.md §3.1).
/// High-frequency samples (speed, HR, GPS) are stored separately in CoreData,
/// linked to a Ride only by `rideId` — see `TrackPointDTO`.
///
/// Any non-optional attribute added here needs a *declaration-site* default
/// (`= 0`, not just an `init` assignment). SwiftData takes the attribute's
/// store-level default from the declaration, and lightweight migration can't
/// backfill a mandatory attribute that has none — it fails the entire store
/// load, crashing at launch for anyone with an older store (#186).
/// `RideSchemaMigrationTests` is the guard against a regression.
@Model
final class Ride {
    // MARK: - Identity
    var id: UUID
    var title: String                          // User-editable; defaults to route name or "Morning Ride"
    var notes: String                          // User-editable; no default

    // MARK: - Timing
    var startedAt: Date
    var endedAt: Date?                         // nil while ride is active

    // MARK: - Aggregate Metrics
    var distanceMeters: Double
    var durationSeconds: TimeInterval          // Excludes paused intervals
    var averageSpeedMPS: Double
    var maxSpeedMPS: Double
    // No stored HR zone seconds (#284): zones resolve at read time, so a stored breakdown would go
    // stale. Elevation is stored again (#460), but only the finish's totals, below.

    // MARK: - Finish Stats (#460)
    // S15's Summary, written once when the ride ends and never recounted, so a ride's numbers don't
    // move afterwards, not even when the rider's Health body weight changes. Ascent and descent are
    // the `ElevationTracker` totals W14/W15 showed at the finish; nil for a ride with no altitude.
    // Active energy is `RideEnergy`'s estimate on the Health workout's inputs; nil without a body
    // mass in Health (#276). Optional, so #186's mandatory-attribute backfill trap doesn't apply.
    var ascentMeters: Double?
    var descentMeters: Double?
    var activeKilocalories: Double?
    /// Whether the three above are still to be worked out from the saved track by
    /// `RideFinishStats.backfill`: a ride whose live state didn't cover all of it (a close-out at
    /// launch, a resume whose saved track never came back), and every ride that ended before
    /// #460. A flag, since nil is itself a result. The declaration default is what migration gives
    /// those older rides; `finalizeRide` always sets it.
    var isFinishStatsOwed: Bool = true
    /// W23's series behind S15's Active Calories (#536), stored with the total so a later change of
    /// Health body weight doesn't redraw the chart either. Its last point is `activeKilocalories`;
    /// nil exactly when that is. JSON, read and written through `calorieSeries`; optional, so
    /// #186's mandatory-attribute backfill trap doesn't apply.
    var calorieSeriesData: Data?

    // MARK: - Heart Rate
    var averageHeartRateBPM: Int?
    var maxHeartRateBPM: Int?

    // MARK: - Cadence
    var averageCadenceRPM: Int?
    var maxCadenceRPM: Int?

    // MARK: - Radar & Safety
    var radarEventCount: Int?                  // nil if no radar paired
    var vehiclePassCount: Int?

    // MARK: - Route
    // FK by id, matching how TrackPoint and VehiclePassEvent link back here (#172) —
    // no SwiftData `@Relationship`. Written at ride start (#191); nil for a free ride.
    var routeId: UUID?
    // The denormalized historical copy, written alongside routeId. It stays a plain
    // String precisely so deleting a route cannot erase what a past ride *was*: the id
    // is then left dangling and this is all S15 has to show. Optional, so #186's
    // mandatory-attribute backfill trap doesn't apply to either field.
    var routeName: String?
    // How far along its route the ride had got at the last checkpoint (#197), so a ride resumed
    // after a kill looks for the rider from there rather than from the start — which, on an
    // out-and-back, is the difference between the way out and the way back. Optional for the
    // same reason as the two above.
    var routeProgressMeters: Double?
    // Whether the ride had finished its route by the last checkpoint (#406), so a resumed ride stays
    // finished: its ring full, and no off-route for riding on past the end. The declaration default
    // is what migration gives rides from before it.
    var isRouteComplete: Bool = false
    /// Absolute as written, but iOS moves the app's container, so only its file name holds
    /// (#546). Read the file through `RidePersistenceActor.exportURL(for:)`, never this path.
    var gpxFileURL: URL?

    // MARK: - Weather (OQDM10)
    /// The conditions from each forecast fetched during the ride (#151), for S15's weather summary.
    /// Written at a checkpoint or the finish when it has changed. JSON, read and written through `weather`.
    /// Nothing wrote this column before #151, so no stored ride holds an older shape.
    @Attribute(.externalStorage)
    var weatherData: Data?

    var weather: [RideWeatherSample] {
        get { column("weatherData").read([RideWeatherSample].self, from: weatherData) ?? [] }
        set { column("weatherData").write(newValue.isEmpty ? nil : newValue, over: weatherData) { weatherData = $0 } }
    }

    /// S15's paragraph about that weather from the on-device model (#651), number-free
    /// (`OnDeviceNarrative.validated`). Written the first time S15 shows a ride with weather.
    var weatherNarrative: String?

    // MARK: - Map Thumbnail (#177)
    // S14's row image, rendered once after the ride ends (`RideMapThumbnail.backfill`, which
    // also retries at launch) so the list never stands up a live Map per row. PNG, one per
    // appearance: MKMapSnapshotter renders the base map for a fixed trait collection, so the
    // image cannot adapt after the fact.
    // Nil for a ride with no drawable track, or until a capture succeeds.
    @Attribute(.externalStorage)
    var mapThumbnailLight: Data?
    @Attribute(.externalStorage)
    var mapThumbnailDark: Data?

    // MARK: - Indoor (#831)
    /// Whether this was a trainer ride (`IndoorRide.isIndoor`), so S14 shows an icon instead of the
    /// map. Nil until `IndoorRide.backfill` has read the saved track, which needs every point and is
    /// too much for a list row. Optional, so #186's mandatory-attribute backfill trap doesn't apply.
    var isIndoor: Bool?

    // MARK: - Apple Health (#277)
    // Set by `finalizeRide`, cleared once the ride's `HKWorkout` is written or skipped as a
    // duplicate; `RideHealthWorkout.backfill` writes every ride still owed one. A launch close-out
    // with no ride-end marker is finalized never owed one (#606). The declaration
    // default is what migration gives rides that ended before this existed, so they are not
    // owed: the ones since #250 already have their workout.
    var isHealthWorkoutOwed: Bool = false
    // Finished while Free with Apple Health chosen (#793, Monetization.md §4.1): not written, but
    // offered once the rider unlocks, which moves it to owed. Never set along with owed
    // (`HealthWorkoutStatus`). Migration gives older rides false.
    var isHealthWorkoutDeferred: Bool = false

    // MARK: - Sync Status
    // Per-service sync tracking. Written by SyncQueueFeature (TCA.md §4.15) as uploads run.
    @Attribute(.externalStorage)
    var syncRecordsData: Data?
    // True while any record in `syncRecords` still has work to do (`SyncStatus.isOwed`), so the
    // queue's launch resume can find those rides with a predicate: the records themselves are an
    // external-storage blob a `#Predicate` can't see into (#630). Written only with the records,
    // by `RidePersistenceActor.saveSyncRecord`. The declaration default is what migration gives
    // older rides, none of which has a record.
    var isSyncOwed: Bool = false

    var syncRecords: [RideSyncRecord] {
        get { column("syncRecordsData").read([RideSyncRecord].self, from: syncRecordsData) ?? [] }
        set { column("syncRecordsData").write(newValue, over: syncRecordsData) { syncRecordsData = $0 } }
    }

    func syncRecord(for service: ExternalService) -> RideSyncRecord? {
        syncRecords.first { $0.service == service }
    }

    // MARK: - Strava (#628)
    // The segment efforts Strava matched on this ride's activity, cached for S15 and S20
    // (DataModel.md §3.8.1). JSON `[StravaSegmentEffort]`: nil = never fetched, `[]` = none.
    // Deleted when Strava is disconnected; the sync records above stay. Both optional, so an
    // older store migrates lightly with nil in each.
    var stravaSegmentEffortsData: Data?
    var stravaSegmentsFetchedAt: Date?

    /// The cached efforts and their fetch time; nil when never fetched or unreadable (#633).
    var stravaSegmentCache: StravaSegmentCache? {
        guard let fetchedAt = stravaSegmentsFetchedAt,
              let efforts = column("stravaSegmentEffortsData").read([StravaSegmentEffort].self, from: stravaSegmentEffortsData)
        else { return nil }
        return StravaSegmentCache(efforts: efforts, fetchedAt: fetchedAt)
    }

    /// Replaces the cache. Unlike the rider's own columns, bytes this build can't read are
    /// overwritten: they are Strava's, and Strava answers again. An answer that doesn't encode
    /// leaves the cache as it was.
    func replaceStravaSegmentCache(with cache: StravaSegmentCache) {
        guard let data = column("stravaSegmentEffortsData").encode(cache.efforts) else { return }
        stravaSegmentEffortsData = data
        stravaSegmentsFetchedAt = cache.fetchedAt
    }

    // MARK: - State
    var recordingState: RecordingState
    /// Whether the current `.paused` state was auto-triggered (stoplight, #102)
    /// rather than a manual Pause tap. Persisted (#175) so a resumed ride can
    /// tell the two apart — auto-resume-on-motion only applies to the former.
    var isAutoPaused: Bool = false
    /// Consecutive zero-speed seconds while active, mirroring
    /// `ActiveRideFeature.State.zeroSpeedSeconds` (#175) — persisted so a kill
    /// near the auto-pause/auto-end threshold doesn't hand a resumed ride a
    /// fresh grace window. Bounded to the same one-checkpoint-window staleness
    /// as every other resumed aggregate.
    var zeroSpeedSeconds: Int = 0
    /// Sample counts backing the running averages above, persisted (#175) so a
    /// resumed ride can seed its true prior weight instead of fabricating one —
    /// `averageSpeedMPS`/`averageHeartRateBPM`/`averageCadenceRPM` alone can't
    /// be un-averaged back into a (sum, count) pair without this.
    var speedSampleCount: Int = 0
    var hrSampleCount: Int = 0
    var cadenceSampleCount: Int = 0
    /// W5's time pedalling at each whole rpm and time coasting, mirroring `CadenceFeature.State`
    /// (#340) — persisted so a resumed ride's detail sheet still covers the time before the
    /// kill. Written at every checkpoint and at ride end (the per-rpm JSON only when it has
    /// changed), so a finished ride keeps its final
    /// values. Bounded to the same one-checkpoint-window staleness as every other resumed
    /// aggregate. Per rpm rather than per zone (#79), so the S12 cadence zones resolve at read
    /// time, as #284 has HR's do; a stored per-zone breakdown would go stale when they change.
    /// JSON, read and written through `cadenceSecondsByRPM`; optional, so #186's
    /// mandatory-attribute backfill trap doesn't apply.
    var cadenceSecondsByRPMData: Data?
    var cadenceCoastingSeconds: TimeInterval = 0
    /// How many times this ride has been resumed, which is the index of the track segment
    /// currently being recorded (#263). Persisted for the same reason `zeroSpeedSeconds`
    /// is: a kill and resume mid-ride would otherwise restart the numbering at 0 and merge
    /// the new stretch of riding into the ride's first segment.
    var trackSegmentIndex: Int = 0
    /// Every pause, manual or auto, in order (#537), for S15's stops. Written at a checkpoint or
    /// the finish when it has changed. JSON, read and written through `pauses`; optional, so #186's
    /// mandatory-attribute backfill trap doesn't apply, and a ride recorded before it has none.
    var pausesData: Data?

    // MARK: - Relationships
    // TrackPoints and VehiclePassEvents are linked by rideId only (TrackPoint's
    // CoreData FK pattern, #172) — no SwiftData `@Relationship` array here.
    // RadarEvent (DataModel.md §3.2, not built yet) follows the same pattern when it lands:
    // it carries a rideId, and Ride gains no array.

    init(id: UUID = UUID(), startedAt: Date = .now) {
        self.id = id
        self.title = ""
        self.notes = ""
        self.startedAt = startedAt
        self.distanceMeters = 0
        self.durationSeconds = 0
        self.averageSpeedMPS = 0
        self.maxSpeedMPS = 0
        self.recordingState = .active
        self.isAutoPaused = false
        self.zeroSpeedSeconds = 0
        self.speedSampleCount = 0
        self.hrSampleCount = 0
        self.cadenceSampleCount = 0
        self.cadenceCoastingSeconds = 0
        self.trackSegmentIndex = 0
    }

    // The JSON columns' accessors all go through `JSONColumn` (#563): a value that doesn't decode
    // reads as empty but is never overwritten, so a resumed ride's checkpoints and finish can't
    // replace it with only what came after the resume, and a value that doesn't encode leaves the
    // column as it was. Both are logged.

    var cadenceSecondsByRPM: [Int: TimeInterval] {
        get { column("cadenceSecondsByRPMData").read([Int: TimeInterval].self, from: cadenceSecondsByRPMData) ?? [:] }
        set {
            column("cadenceSecondsByRPMData").write(newValue.isEmpty ? nil : newValue, over: cadenceSecondsByRPMData) {
                cadenceSecondsByRPMData = $0
            }
        }
    }

    var pauses: [RidePause] {
        get { column("pausesData").read([RidePause].self, from: pausesData) ?? [] }
        set { column("pausesData").write(newValue.isEmpty ? nil : newValue, over: pausesData) { pausesData = $0 } }
    }

    var calorieSeries: [CaloriePoint]? {
        get { column("calorieSeriesData").read([CaloriePoint].self, from: calorieSeriesData) }
        set { column("calorieSeriesData").write(newValue, over: calorieSeriesData) { calorieSeriesData = $0 } }
    }

    private func column(_ name: String) -> JSONColumn {
        JSONColumn(entity: "Ride", name: name, owner: id)
    }

    /// Nested rather than top-level to avoid colliding with the TCA-side
    /// `RideRecordingState` (ActiveRideFeature.swift), which has a distinct
    /// `.idle` case with no on-disk meaning — a Ride record doesn't exist until
    /// a ride actually starts.
    enum RecordingState: String, Codable {
        case active, paused, ended
    }
}

extension Ride {
    /// Snapshot of this ride's current aggregates, in the same shape a
    /// checkpoint write applies (`RidePersistenceActor.apply`) — the read-side
    /// counterpart used by `fetchResumableRide` (#175), kept as a single named
    /// accessor rather than a second hand-duplicated field list (#172 review
    /// precedent: this same duplication, one level down, was already
    /// consolidated once in `RidePersistenceActor.savingChanges`).
    var summarySnapshot: RideSummaryUpdate {
        RideSummaryUpdate(
            rideId: id,
            recordingState: recordingState,
            durationSeconds: durationSeconds,
            distanceMeters: distanceMeters,
            averageSpeedMPS: averageSpeedMPS,
            maxSpeedMPS: maxSpeedMPS,
            averageHeartRateBPM: averageHeartRateBPM,
            maxHeartRateBPM: maxHeartRateBPM,
            averageCadenceRPM: averageCadenceRPM,
            maxCadenceRPM: maxCadenceRPM,
            vehiclePassCount: vehiclePassCount,
            isAutoPaused: isAutoPaused,
            zeroSpeedSeconds: zeroSpeedSeconds,
            speedSampleCount: speedSampleCount,
            hrSampleCount: hrSampleCount,
            cadenceSampleCount: cadenceSampleCount,
            cadenceSecondsByRPM: cadenceSecondsByRPM,
            cadenceCoastingSeconds: cadenceCoastingSeconds,
            trackSegmentIndex: trackSegmentIndex,
            pauses: pauses,
            weather: weather,
            // `createRide` writes the id and name together, so this is both or neither.
            route: routeId.flatMap { id in routeName.map { RouteReference(id: id, name: $0) } },
            routeProgressMeters: routeProgressMeters,
            isRouteComplete: isRouteComplete
        )
    }
}

enum WeatherCondition: String, Codable, Sendable {
    case clear, partlyCloudy, cloudy, foggy, drizzle, rain, heavyRain, snow, thunderstorm
}

/// Per-service sync record stored on Ride. Written by SyncQueueFeature (TCA.md §4.15) as uploads run.
/// Phase 2 — structure defined in MVP for architecture continuity.
struct RideSyncRecord: Codable, Equatable, Sendable {
    var service: ExternalService
    var status: SyncStatus
    var syncedAt: Date?                        // nil until successfully synced
    var remoteActivityId: String?              // e.g. Strava activity ID; used for deep linking
    var errorMessage: String?                  // Last failure reason; nil when synced
    var remoteUploadId: String?                // The service's upload id while `processing`, so a relaunch resumes polling it (#630)
    var uploadAttemptedAt: Date?               // When the last upload was sent, so an answer that never came is looked for, not sent again, while the service may still be processing it (#663)
}

enum SyncStatus: String, Codable, Sendable {
    case pending    // Not yet attempted
    case uploading  // In progress, or sent without an answer: the upload may have landed, so it's looked for on the service before it's sent again (#663)
    case processing // Uploaded; awaiting the service's activity id, so a ride quit mid-poll resumes polling (#628)
    case synced     // Successfully uploaded
    case failed     // Upload failed; see RideSyncRecord.errorMessage

    /// Still has work to do: the queue resumes it at launch (#630). A failed record waits for
    /// the rider's Retry (#632).
    var isOwed: Bool {
        switch self {
        case .pending, .uploading, .processing: true
        case .synced, .failed: false
        }
    }
}

/// A finished ride's sync record that still has work to do (#630): what `SyncQueueFeature`
/// resumes at launch.
struct OwedSync: Sendable, Equatable {
    var rideId: UUID
    var record: RideSyncRecord
}

/// A finished ride whose Strava upload is still under way or failed (#632): one row of S12.1's
/// Uploads section.
struct StravaWorkItem: Sendable, Equatable, Identifiable {
    var rideId: UUID
    var title: String
    var record: RideSyncRecord
    var id: UUID { rideId }
}
