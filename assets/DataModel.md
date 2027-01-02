# Cyclometer — Data Model Specification
**Version:** 1.4
**Date:** 2026-05-21
**Updated:** 2027-01-01 (#831) — §3.1 and §9: `Ride.isIndoor`, nil until checked, so S14 shows an icon instead of a map for a trainer ride (schema 1.3.3).  
**Previously:** 2026-12-26 (#793) — §3.1 and §9: `isHealthWorkoutDeferred` built (schema 1.1.10), written with `isHealthWorkoutOwed` from one `HealthWorkoutStatus`.  
**Previously:** 2026-12-11 (#706) — §3.10: `Route.startLatitude` and `startLongitude`, the polyline's first point, so S19 and S05.2 order the library by distance to each start without decoding a polyline. Optional; `backfillRouteStarts` fills in routes imported before them. §9 adds 1.3.2.  
**Previously:** 2026-11-28 (#633) — §3.8.1: S15 reads and writes the ride's efforts (`Ride.stravaSegmentCache`, `PersistenceClient.fetchStravaSegments` / `saveStravaSegments`); a read ignores efforts past seven days, and `purgeStravaCaches(fetchedBefore:)` is the sweep. S15 leaves out efforts with `isHidden`. `bestElapsedSeconds` and `bestDate` are removed: S15 shows no best time (#633). Older cached JSON still decodes, as the extra keys are ignored. A write replaces bytes this build can't read, unlike the rider's own JSON columns: the data is Strava's, and Strava answers again. No schema change.  
**Previously:** 2026-11-26 (#630) — §3.1: `Ride.isSyncOwed: Bool = false`, true while any sync record is pending, uploading or processing, so the upload queue finds them with a predicate; `RideSyncRecord.remoteUploadId`, the upload id a `processing` record resumes polling. `SyncStatus.isOwed`. §9 adds 1.3.1.  
**Previously:** 2026-11-25 (#629) — §3.8 `ConnectedService` loses `accountDisplayName`: S12.1 fetches the athlete's name each time it appears. Old records still decode. No schema change.  
**Previously:** 2026-11-25 (Strava API terms, PRD §8.12 v0.6.28) — §3.8.1: Strava data is a cache of at most seven days, so a Route with a `stravaRouteID` is a cached Strava route, not an import. Its id is derived from the Strava id, `stravaSegmentsFetchedAt` is its fetch time, and it is deleted seven days after that fetch or on disconnect. Ride efforts follow the same cache. §10's cache test and OQDM11 (a Strava route's name on a ride) follow. S20's Strava segments are dropped (#637), so `Route.stravaSegmentsData` and `StravaRouteSegment` go unused; the column stays, since removing it would need a schema stage. No schema change.  
**Previously:** 2026-11-24 (#628) — Schema 1.3 built: the Strava cache columns on `Ride` and `Route`, `SyncStatus.processing`, and `ConnectedService`, `connectedServices` and `syncDestinationDefaults` in the AppPreferences document. `SyncDestination` is stored by name, so the defaults are a JSON object and an unknown destination is dropped alone. §1, §3.1, §3.7, §3.8, §9 and OQDM7 updated.  
**Previously:** 2026-11-21 (Strava, PRD §8.12) — §3.8 ConnectedService becomes a `Codable` value in the AppPreferences document, with Keychain `OAuthTokens`, granted scopes and S10's remembered sync defaults. New §3.8.1: segment efforts cached on `Ride`, Strava route id and segments on `Route`. §9 adds schema 1.3.  
**Previously:** 2026-11-20 (#606) — §3.1: `isHealthWorkoutOwed` is not set for a launch close-out with no ride-end marker. Its end is the relaunch, so it is finalized never owed a workout, in the same write. Documentation only; no schema change.
**Previously:** 2026-11-19 (#588) — §11: OQDM6 and OQDM7 record what superseded their original answers (§3.7, §3.8), instead of contradicting them. §9 gains rows for #175's five crash-resume fields, #263's `trackSegmentIndex`, #277's `isHealthWorkoutOwed` and #406's `isRouteComplete`, and the MVP rows are renumbered into the order they shipped. Documentation only; no schema change.
**Previously:** 2026-11-15 (#245) — §3.1 reconciled with `Ride.swift`, the source of truth: it gains the ten stored properties it was missing (#175's crash-resume fields, W5's cadence columns, `trackSegmentIndex`, `isRouteComplete`, `isHealthWorkoutOwed`) and drops the `radarEvents` and `vehiclePassEvents` `@Relationship` arrays, which #172 replaced with `rideId` foreign keys. `recordingState` is typed `Ride.RecordingState`, distinct from `ActiveRideFeature`'s unpersisted `RideRecordingState`. §2's ERD marks the `rideId` links as foreign keys. §9 states the declaration-site-default rule that §3.1 and §3.10 already cited. Documentation only; no schema change.
**Previously:** 2026-11-11 (#151) — §3.1: `Ride.weather` is now a list of `RideWeatherSample`s, one per forecast fetched during the ride, in place of the single `RideWeather` captured at the start. Same `weatherData` column, so no migration: nothing wrote it before.
**Previously:** 2026-11-05 (#536) — §3.1: `Ride` gains `calorieSeriesData`, W23's calorie series stored with #460's total so S15's Active Calories chart doesn't move when the rider's Health body weight changes. Its last point is the stored total. §9 records the migration.
**Previously:** 2026-11-05 (#460) — §3.1: `Ride` gains `ascentMeters`, `descentMeters` and `activeKilocalories`, S15's Summary stored once at the finish so a ride's numbers never change afterwards, and `isFinishStatsOwed`, which marks a ride still to have them worked out from its saved track. This partly reverses #284 for elevation: what is stored is the finish's total, not a running value. §9 records the migration and the one-time backfill.
**Previously:** 2026-11-03 (#517) — §3.6: `AppPreferences` gains `collapsedWidgetCategories`, the S08 picker sections the rider has collapsed.
**Previously:** 2026-10-20 (#79) — §3.1: W5's four efficiency-zone columns are replaced by `cadenceSecondsByRPMData`, which holds seconds pedalling at each whole rpm. Cadence zones are now the rider's own, set in S12, so #340's "fixed thresholds" reason no longer holds. Like HR's zones (#284), they resolve at read time, so a zone change re-sorts time already recorded. §3.6: `AppPreferences` gains `cadenceZones`. §9 records the migration
**Previously:** 2026-10-03 (#340) — §3.1: `Ride` gains five defaulted `TimeInterval` columns holding W5's time in each cadence zone and coasting time, written at every checkpoint and read back by `State(resuming:)`. They don't contradict #284: cadence zones are fixed rpm thresholds, so a stored tally cannot go stale. §9 records the migration
**Previously:** 2026-09-26 (#284) — §3.1: `Ride` drops `elevationGainMeters`, `elevationDropMeters` and `hrZoneDurations`, which were declared but never written. S10 and S15 derive elevation and zone time from the saved track, and zones resolve at read time. §9 records the migration
**Previously:** 2026-08-17 (#96) — §3.5 revised: RiderProfile leaves SwiftData for a `@Shared(.fileStorage)` JSON document, and stores HR *overrides* rather than values, since resting HR and date of birth are HealthKit's to own and max HR has no HealthKit type at all. `heartRateSourceIsAppleHealth` becomes derived; `dateOfBirth` is not stored. §8 gains the worked example it was already cited for, plus the zone → bpm inverse and the `minimumHRReserve` floor it requires. SwiftData now lands with M7's Ride
**Previously:** 2026-08-08 (PR #83 review) — §3.9 revised: no Wheelset entity; wheel circumference moves onto the speed-role PairedSensor; Bike gains stravaGearID; Ride gains a bikeName snapshot. §3.6 records why JSON over plist. Research basis: PRD §8.9.1
**Previously:** 2026-08-03 (#69) — AppPreferences moved out of SwiftData to a `@Shared(.fileStorage)` JSON document; PairedSensor / ConnectedService ownership reopened for #67; §3.9 added
**Previously:** 2026-05-22 — UserProfile split into RiderProfile, AppPreferences, PairedSensor, ConnectedService; all OQDMs resolved
**Status:** Draft — Ready for Engineering Review
**Author:** Brian (UX Design) + Claude (Specification)
**Companion Documents:** PRD.md section 10, TCA.md, BLE.md

---

## 1. Persistence Strategy

```
┌─────────────────────────────────────────────────────────────────┐
│                     Persistence Boundary                        │
│                                                                 │
│  SwiftData (@Model / @Query)          CoreData (raw)            │
│  ─────────────────────────────        ─────────────────────     │
│  Ride (summary)                       TrackPoint (1 Hz series)  │
│  RadarEvent (discrete events)         (NSBatchInsertRequest)    │
│  VehiclePassEvent (discrete events)                             │
│                                                                 │
│  JSON document (@Shared / .fileStorage)                         │
│  AppPreferences (singleton)                                     │
│    └─ PairedSensor[]  (nested value, #67)                       │
│    └─ ConnectedService[]  (nested value, #628)                  │
│  RiderProfile (singleton, HR overrides — #96, §3.5)             │
│                                                                 │
│  In-Memory (RideDataBuffer)                                     │
│  Active TrackPoint ring buffer                                  │
│  Flushed to CoreData on ride end / checkpoint                   │
└─────────────────────────────────────────────────────────────────┘
```

### Rationale

| Concern | Decision |
|---|---|
| Ride UI queries | SwiftData — ergonomic @Query macros in SwiftUI |
| AppPreferences, RiderProfile — exactly one record, no queries | `@Shared(.fileStorage)` Codable structs, one document each — synchronous reads, no ModelContainer, no migration plan (see §3.6, §3.5) |
| TrackPoint — up to 3,600 rows/hour at 1 Hz | CoreData NSBatchInsertRequest — batch write avoids per-object overhead |
| Active-ride telemetry buffering | In-memory ring buffer; never written until checkpoint/end |
| RadarEvent, VehiclePassEvent — discrete | SwiftData — low frequency; UI-queryable |
| PairedSensor — a handful of records, never queried, read whole | Nested `Codable` array in the AppPreferences JSON document (#67, see §3.6) — synchronous reads, no ModelContainer |
| ConnectedService — low-frequency writes | AppPreferences JSON document, tokens in the Keychain (§3.8, revised 2026-11-21 for Strava) |
| iOS minimum | iOS 27 — SwiftData and Swift concurrency fully supported |

### Checkpoint Policy

- CoreData TrackPoint batch flush: every **30 seconds** of active recording
- SwiftData Ride summary update: every **30 seconds** (running totals)
- Crash recovery: last 30-second checkpoint is the recovery point (acceptable data loss)
- Ride end: final flush of all pending TrackPoints, then atomic GPX write

---

## 2. Entity Relationship Diagram

```
RiderProfile (1)          AppPreferences (1) [JSON document]
[JSON document]                ┆
                    ┌──────────┴──────────┐
                    │                     │
                (∞) PairedSensor    (∞) ConnectedService
                    (ownership open — see §3.6, §3.7)
                    ⇢ Phase 2: moves under Bike (§3.9)

(∞) Route ┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┐
                                ┆  routeId (FK, no @Relationship)
(∞) Ride ┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┘
    ⇢ Phase 2: gains bike: Bike? + bikeName snapshot
    ┆  rideId (FK, no @Relationship)
    ├┄┄┄┄┄┄┄┄┄┄┄┄┄┄┬┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┐
    ┆              ┆                ┆
  (∞)            (∞)             (∞)
TrackPoint    RadarEvent   VehiclePassEvent
[CoreData]
                   │
                 (∞)
             RadarVehicle
             (embedded in RadarEvent)
```

**Key relationships:**
- AppPreferences is no longer a SwiftData entity, so it cannot own a SwiftData `@Relationship`. #67 settled PairedSensor by folding it into the AppPreferences JSON document as a nested `Codable` array; ConnectedService followed it into the document for Strava — see §3.8
- **PairedSensor is app-wide only for MVP.** In Phase 2 sensors belong to a bike: each bike has its own speed, cadence, radar and power sensors, and the speed sensor also carries that wheel's circumference. Heart rate is the exception and stays rider-scoped, since the strap follows the rider across bikes. The MVP ownership #67 picked has to survive gaining that bike dimension — as a nested value it does: the array grows a `bikeID` field and the lookup key becomes (bike, role), which is a decode shim rather than a schema stage — see §3.9
- Ride and RiderProfile have no relationship — single rider; rides queried by date range. Since #96 RiderProfile is its own JSON document (§3.5), so a relationship is not expressible in any case
- **TrackPoint, VehiclePassEvent and RadarEvent link to Ride by `rideId` only** — no SwiftData `@Relationship` array on Ride (#172), following TrackPoint's CoreData FK pattern. RadarEvent is not built yet (the live schema is `[Ride, VehiclePassEvent, Route]`); it follows the same pattern when it lands
- RadarVehicle is a value type embedded as JSON in RadarEvent, not a separate table
- **Route is a first-class entity in MVP** (§3.10, M8), but Ride links to it by id — `Ride.routeId: UUID?` — not by a SwiftData `@Relationship`, matching how TrackPoint and VehiclePassEvent link back to Ride. A `Ride.route: Route?` relationship stays deferred; see OQDM1

---

## 3. SwiftData Entities

### 3.1 Ride

```swift
import SwiftData
import Foundation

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
    // No stored HR zone seconds (#284): zones resolve at read time (§8), so a stored breakdown
    // would go stale. Elevation is stored again (#460), but only the finish's totals, below.
    // W5's cadence seconds and coasting seconds *are* stored (#340, under State below): written at
    // every checkpoint and at ride end, read back on resume. They are kept per whole rpm, not per zone (#79), so the
    // S12 cadence zones resolve at read time, as HR's do, and a stored tally can't go stale.

    // MARK: - Finish Stats (#460)
    // S15's Summary, written once by finalizeRide and never recounted, so a ride's numbers don't
    // move afterwards — not even when the rider's Health body weight changes. A ride whose live
    // state covered all of it stores the dashboard's own numbers: the ElevationTracker totals
    // W14/W15 showed, and RideEnergy's estimate on the Health workout's inputs (W23's at the
    // finish). Any other ride — closed out at launch, or resumed with its saved track unread —
    // is marked owed, and RideFinishStats.backfill works them out from the saved track.
    var ascentMeters: Double?                  // nil for a ride with no altitude
    var descentMeters: Double?
    var activeKilocalories: Double?            // nil without a body mass in Health (#276)
    var isFinishStatsOwed: Bool = true         // a flag, since nil is itself a result
    // S15's Active Calories chart (#536): W23's series, one point a minute closed by one on the
    // finish second whose energy is activeKilocalories. JSON [CaloriePoint], read through
    // `calorieSeries`; written with the three above, by finalizeRide or the backfill.
    var calorieSeriesData: Data?               // nil exactly when activeKilocalories is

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
    // FK by id, matching how TrackPoint and VehiclePassEvent link back here — no SwiftData
    // @Relationship. Written once at ride start; nil for a free ride.
    var routeId: UUID?
    // The denormalized historical copy, written alongside routeId. It stays a plain String
    // precisely so deleting a route cannot erase what a past ride *was*: the id is then left
    // dangling and this is all S15 has to show.
    var routeName: String?
    // How far along its route the ride had got at the last 30 s checkpoint, so a ride resumed
    // after a kill looks for the rider from there rather than from the start — which, on an
    // out-and-back, is the difference between the way out and the way back. Written by every
    // updateRideSummary and finalizeRide, read back through fetchResumableRide.
    var routeProgressMeters: Double?
    // Whether the ride had finished its route by the last checkpoint (#406), so a resumed ride stays
    // finished: its ring full, and no off-route for riding on past the end.
    var isRouteComplete: Bool = false          // the declaration default is what migration gives older rides
    // Absolute as written, but iOS moves the app's container, so only its file name holds (#546).
    // Read the file through RidePersistenceActor.exportURL(for:), never this path.
    var gpxFileURL: URL?

    // MARK: - Weather (OQDM10)
    // The current conditions of each forecast fetched during the ride (#151), for S15's weather
    // summary. Written at every checkpoint and at the finish, read back on a resume.
    @Attribute(.externalStorage)
    var weatherData: Data?

    // Every JSON column's accessor goes through JSONColumn (#563); see "JSON columns" below.
    var weather: [RideWeatherSample] {
        get { column("weatherData").read([RideWeatherSample].self, from: weatherData) ?? [] }
        set { column("weatherData").write(newValue.isEmpty ? nil : newValue, over: weatherData) { weatherData = $0 } }
    }

    // MARK: - Map Thumbnail (#177)
    // S14's row image: the recorded track (mapTravelPath) over a muted static map with points
    // of interest hidden, 56×56 pt @3x PNG, one per appearance because a snapshot's base
    // map cannot adapt after rendering. Rendered by RideMapThumbnail.backfill, which takes
    // every finished ride still missing one: after each Finish, and at launch, so a failed
    // capture (offline, suspended) or a ride from before #177 is filled in later. Nil until
    // then, or for a ride with no drawable track — S14 shows a placeholder. S10 uses a live map.
    @Attribute(.externalStorage)
    var mapThumbnailLight: Data?
    @Attribute(.externalStorage)
    var mapThumbnailDark: Data?

    // MARK: - Indoor (#831)
    // Whether this was a trainer ride, by the rule behind Strava's trainer flag (IndoorRide):
    // S14 shows an icon instead of the map. Nil until IndoorRide.backfill has read the saved
    // track, after the Finish or at launch.
    var isIndoor: Bool?

    // MARK: - Apple Health (#277)
    // Set by finalizeRide when the rider's remembered Sync To Apple Health choice is on (revised
    // 2026-11-22: not automatic), then set or cleared as S10 closes from the row as left; cleared
    // once the ride's HKWorkout is written or skipped as a duplicate;
    // RideHealthWorkout.backfill writes every ride still owed one. A launch close-out with no
    // ride-end marker is finalized never owed one, in the same write (#606): it ends at the
    // relaunch, so a workout would span every hour since the kill. The declaration default is what
    // migration gives rides that ended before this existed, so they are not owed: the ones since
    // #250 already have their workout.
    var isHealthWorkoutOwed: Bool = false
    // Finished while Free with the Apple Health choice on (#793), so no workout was written;
    // offered for backfill on unlock. Never set along with isHealthWorkoutOwed: both are written
    // together from HealthWorkoutStatus (none, owed, deferred).
    var isHealthWorkoutDeferred: Bool = false

    // MARK: - Sync Status
    // Per-service sync tracking. Written by SyncQueueFeature (TCA.md §4.15) as uploads run.
    @Attribute(.externalStorage)
    var syncRecordsData: Data?
    var isSyncOwed: Bool = false               // Any record pending/uploading/processing (#630): the queue's resume predicate; written with the records

    var syncRecords: [RideSyncRecord] {
        get { column("syncRecordsData").read([RideSyncRecord].self, from: syncRecordsData) ?? [] }
        set { column("syncRecordsData").write(newValue, over: syncRecordsData) { syncRecordsData = $0 } }
    }

    func syncRecord(for service: ExternalService) -> RideSyncRecord? {
        syncRecords.first { $0.service == service }
    }

    // MARK: - Strava (#628, §3.8.1)
    var stravaSegmentEffortsData: Data?        // [StravaSegmentEffort]; nil = never fetched, [] = none
    var stravaSegmentsFetchedAt: Date?

    // MARK: - State
    var recordingState: Ride.RecordingState    // .active | .paused | .ended — nested enum, below
    // Crash resume (#175): a ride killed mid-recording resumes from its last checkpoint, so these
    // persist live state the aggregates above can't reconstruct. Each is non-optional, so each
    // carries a declaration-site default — §9's first key rule (#186); an `init` assignment alone
    // fails the store load for anyone with an older store. speedSampleCount is also W3's moving
    // seconds, which S15's Time section shows (#536).
    var isAutoPaused: Bool = false             // the current .paused was auto-triggered (stoplight, #102), not a Pause tap — auto-resume-on-motion applies only to the former
    var zeroSpeedSeconds: Int = 0              // consecutive zero-speed seconds, so a kill near the auto-pause/auto-end threshold doesn't hand a resumed ride a fresh grace window
    var speedSampleCount: Int = 0              // The sample counts behind averageSpeedMPS / averageHeartRateBPM /
    var hrSampleCount: Int = 0                 // averageCadenceRPM, so a resumed ride seeds its true prior weight:
    var cadenceSampleCount: Int = 0            // an average alone can't be un-averaged back into a (sum, count) pair
    // W5's time pedalling at each whole rpm, and time coasting (#340; per rpm since #79), so a
    // resumed ride's detail sheet still covers the time before the kill; S15's Cadence sections
    // read them too. Written at every checkpoint and at ride end. JSON [Int: TimeInterval], read
    // and written through `cadenceSecondsByRPM`; optional, so #186's backfill trap doesn't apply.
    var cadenceSecondsByRPMData: Data?
    var cadenceCoastingSeconds: TimeInterval = 0
    // How many times this ride has been resumed: the index of the track segment being recorded
    // (#263). Persisted so a ride resumed after a kill doesn't restart the numbering at 0 and merge
    // the new stretch of riding into the ride's first segment.
    var trackSegmentIndex: Int = 0
    // Every pause, manual or auto, in order (#537), for S15's stops. Written at every checkpoint and
    // at the finish. JSON [RidePause] (startedAt, endedAt?, isAuto), read and written through
    // `pauses`; optional, so a ride recorded before it has none.
    var pausesData: Data?

    // MARK: - Relationships
    // No SwiftData @Relationship arrays. TrackPoints (CoreData) and VehiclePassEvents (§3.4) link
    // back here by rideId only — TrackPoint's FK pattern (#172). RadarEvent (§3.2, not yet built)
    // follows the same pattern when it lands: it carries a rideId, and Ride gains no array.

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

    /// The persisted recording state. Nested rather than top-level so it doesn't collide with
    /// ActiveRideFeature's `RideRecordingState`, a different, unpersisted TCA enum whose extra
    /// `.idle` case has no on-disk meaning: a Ride record doesn't exist until a ride starts.
    enum RecordingState: String, Codable {
        case active, paused, ended
    }
}

/// The weather at one moment of a ride (#151): one forecast's current conditions, in plain SI
/// numbers. A list of them is stored as JSON on Ride.
struct RideWeatherSample: Codable, Sendable, Equatable {
    var date: Date                              // WeatherKit's observation time
    var temperatureCelsius: Double
    var humidity: Double                        // 0…1
    var windSpeedMPS: Double
    var windFromDegrees: Double                 // Meteorological: 0=N, 90=E, 180=S, 270=W
    var condition: WeatherCondition?
}

enum WeatherCondition: String, Codable, Sendable {
    case clear, partlyCloudy, cloudy, foggy, drizzle, rain, heavyRain, snow, thunderstorm
}

/// Per-service sync record stored on Ride. Written by SyncQueueFeature (TCA.md §4.15) as uploads run.
/// Phase 2 — structure defined in MVP for architecture continuity.
struct RideSyncRecord: Codable, Sendable {
    var service: ExternalService
    var status: SyncStatus
    var syncedAt: Date?                        // nil until successfully synced
    var remoteActivityId: String?              // e.g. Strava activity ID; used for deep linking
    var errorMessage: String?                  // Last failure reason; nil when synced
    var remoteUploadId: String?                // Strava's upload id while processing, so a relaunch resumes polling (#630)
}

enum SyncStatus: String, Codable, Sendable {
    case pending    // Not yet attempted
    case uploading  // In progress
    case processing // Uploaded; awaiting the service's activity id, so a ride quit mid-poll resumes polling (#628)
    case synced     // Successfully uploaded
    case failed     // Upload failed; see RideSyncRecord.errorMessage
}
```

> **`Ride.RecordingState` is not `RideRecordingState`.** The persisted `recordingState` is the nested,
> `String`-backed `Ride.RecordingState` (`active`, `paused`, `ended`). `RideRecordingState` in
> `ActiveRideFeature.swift` is a separate top-level enum for the live ride, never persisted, with an
> extra `idle` case for before a ride starts.

> **OQDM2 resolved — speedSourceAtEnd removed.** The active speed source is recorded per TrackPoint in speedSourceRaw. Derivable from the last TrackPoint; no separate persisted field needed.

> **OQDM1 — partly resolved (M8).** `Route` is a first-class entity in MVP (§3.10), and a Ride
> names its route by `routeId` plus the denormalized `routeName`. Only the `Ride.route: Route?`
> *relationship* stays deferred — superseded, not scheduled: `routeId` does the job and survives the
> route being deleted, which a relationship would not. `routeId`, `routeName` and
> `routeProgressMeters` are optional, so §9's mandatory-attribute backfill trap does not apply to
> them; #406's `isRouteComplete` is not, so it carries its declaration-site default.

> **`RideSummaryUpdate.route`** carries a `RouteReference` on the checkpoint path, but
> `RidePersistenceActor.apply` never writes it — a ride's route is set once, by `createRide`. It is
> there to be *read back*, so a ride resumed after a kill still knows what it was following.

> **JSON columns (#563).** `weatherData`, `pausesData`, `cadenceSecondsByRPMData`,
> `calorieSeriesData` and `syncRecordsData` on `Ride` are read and written only through
> `JSONColumn`. A stored value in one of them that doesn't decode reads as empty (or nil) but is
> never overwritten: its accessor's setter refuses every write while the stored bytes don't decode.
> So a ride resumed after an update that changed a Codable shape resumes with that column empty, and
> its checkpoints and finish leave the stored bytes as they were, where a later build can still read
> them. What the resumed ride adds to that column is lost, since it can't be merged into bytes
> the build can't read; the drop is logged. A value that doesn't encode (JSON has no NaN or
> infinity) leaves the column as it was. A value that encodes to the bytes already stored isn't
> written again, so `weather` and `pauses` aren't rewritten at every checkpoint. `Route`'s
> `terrainData`, `surfaceData`, `polylineData` and `cuePointsData` (§3.10) have no setters: they
> are read through `JSONColumn`, and encoded through it in `init`. Two writers outside `Route`
> assign them directly. `saveRouteSurface` may replace a `surfaceData` that doesn't decode with a
> fresh lookup, which is wanted, since the surface can be looked up again at any time.
> `backfillRouteTerrain` writes only where `terrainData` is nil. Each failure is
> logged to `persistence` once per column per row per launch, with the column and the row's id,
> never the payload. An empty `Data` reads as no value without a log: that is the marker
> `backfillRouteTerrain` stores for a route it couldn't analyse. No schema change.

---

### 3.2 RadarEvent

```swift
@Model
final class RadarEvent {
    var id: UUID
    var rideId: UUID
    var timestamp: Date
    var vehicleCount: Int
    var alertLevel: AlertLevel

    @Attribute(.externalStorage)
    var vehiclesData: Data

    var vehicles: [RadarVehicle] {
        get { (try? JSONDecoder().decode([RadarVehicle].self, from: vehiclesData)) ?? [] }
        set { vehiclesData = (try? JSONEncoder().encode(newValue)) ?? Data() }
    }

    init(rideId: UUID, timestamp: Date, alertLevel: AlertLevel, vehicles: [RadarVehicle]) {
        self.id = UUID()
        self.rideId = rideId
        self.timestamp = timestamp
        self.vehicleCount = vehicles.count
        self.alertLevel = alertLevel
        self.vehiclesData = (try? JSONEncoder().encode(vehicles)) ?? Data()
    }
}

enum AlertLevel: Int, Codable, Comparable, Sendable {
    case clear = 0, advisory = 1, caution = 2, danger = 3

    static func < (lhs: AlertLevel, rhs: AlertLevel) -> Bool { lhs.rawValue < rhs.rawValue }

    var displayString: String {
        switch self {
        case .clear:    return "clear"
        case .advisory: return "advisory"
        case .caution:  return "caution"
        case .danger:   return "danger"
        }
    }
}
```

---

### 3.3 RadarVehicle (Value Type)

```swift
/// Embedded within RadarEvent as JSON-encoded Data. Not a separate SwiftData entity.
/// OQDM3 resolved: persisted via RadarEvent.vehiclesData.
struct RadarVehicle: Codable, Sendable {
    var vehicleIndex: Int
    var distanceMeters: Double
    var closingSpeedKph: Double                // Positive = approaching; negative = receding
    var alertLevel: AlertLevel
    var estimatedSize: VehicleSize             // .unknown in MVP (see PRD OQ11)
}

enum VehicleSize: String, Codable, Sendable {
    case unknown, small, medium, large
}
```

---

### 3.4 VehiclePassEvent

```swift
/// OQDM4 resolved: persisted as SwiftData @Model.
@Model
final class VehiclePassEvent {
    var id: UUID
    var rideId: UUID
    var timestamp: Date
    var latitude: Double
    var longitude: Double
    var alertLevelAtPass: AlertLevel           // Ride-level alert at the peak closing sample, not at the pass
    var riderSpeedKph: Double                  // At the pass — deliberately not peak-anchored like the two fields around it
    var estimatedPassSpeedKph: Double?         // Vehicle ground speed = riderSpeedKph + peak closing speed; nil if never approaching

    init(
        rideId: UUID, timestamp: Date,
        latitude: Double, longitude: Double,
        alertLevelAtPass: AlertLevel,
        riderSpeedKph: Double,
        estimatedPassSpeedKph: Double?
    ) {
        self.id = UUID()
        self.rideId = rideId
        self.timestamp = timestamp
        self.latitude = latitude
        self.longitude = longitude
        self.alertLevelAtPass = alertLevelAtPass
        self.riderSpeedKph = riderSpeedKph
        self.estimatedPassSpeedKph = estimatedPassSpeedKph
    }
}
```

---

### 3.5 RiderProfile

The rider's physiological inputs to the Karvonen zone calculation (§8). Exactly one record exists.

> **Revised 2026-08-17 (#96): stores *overrides*, and is not a SwiftData `@Model`.** Two changes from
> the original shape, for two separate reasons.
>
> **It is not a `@Model`,** for the reason §3.6 gives for `AppPreferences`: exactly one record exists,
> so there is nothing to `@Query` and no relationship worth traversing, while a `@Model` would put an
> async load in front of the S12 HR Zones section and flash defaults on each appearance. It is a
> `Codable` struct persisted as a single JSON document via `@Shared(.fileStorage)`, in its own
> `rider-profile.json` — a separate document from the preferences one because OQDM5 split physiology
> from preferences deliberately, and M5's Health read should have one file to touch. SwiftData
> infrastructure therefore does **not** land with this entity; it lands with M7's `Ride`, the first
> entity that genuinely needs querying.
>
> **It stores overrides rather than values.** Resting heart rate and date of birth are HealthKit's to
> own — `HKQuantityTypeIdentifier.restingHeartRate` is rewritten daily by an Apple Watch, and an
> app-owned copy goes stale the moment the rider's fitness changes. A field here is `nil` until the
> rider disagrees with Health or Health cannot answer. A rider wearing a Watch who never opens
> Settings persists nothing at all.
>
> Max heart rate is the exception that makes the type necessary rather than redundant: **HealthKit has
> no max-heart-rate type.** Only `heartRate`, `restingHeartRate`, `walkingHeartRateAverage`,
> `heartRateVariabilitySDNN` and `heartRateRecoveryOneMinute` exist. `.discreteMax` over historical
> `heartRate` samples yields *highest ever observed*, which is meaningless for a rider who has never
> gone near their limit wearing a watch — which is why PRD §9.4 falls back to 220 − age and UX.md §S12
> keeps manual entry as the fallback "when Health is denied or empty".

```swift
/// OQDM5 resolved: split from UserProfile. Physiology only.
struct RiderProfile: Codable, Equatable, Sendable {
    var restingOverrideBPM: Int?      // nil = defer to HealthKit (M5), then the default
    var maxOverrideBPM: Int?          // nil = defer to the 220 − age estimate, then the default

    // #103: the S12 HR Zones table's four internal boundaries. Each nil = defer
    // to the Karvonen-derived value; once a rider steps one it stays pinned
    // across a resting/max change until reset. Named by the zone each boundary
    // closes, not by position, so the field survives a future re-ordering of the
    // zone table.
    var zone1CeilingOverrideBPM: Int?  // Recovery/Light ↔ Endurance
    var zone2CeilingOverrideBPM: Int?  // Endurance ↔ Aerobic
    var zone3CeilingOverrideBPM: Int?  // Aerobic ↔ Threshold
    var zone4CeilingOverrideBPM: Int?  // Threshold ↔ Anaerobic

    /// Hand-written, per §9 — decodeIfPresent with an explicit default per field.
    init(from decoder: any Decoder) throws
}

extension SharedReaderKey where Self == FileStorageKey<RiderProfile>.Default {
    static var riderProfile: Self { /* Application Support/rider-profile.json: AppStateFiles */ }
}
```

**#103 — the four boundary overrides.** Karvonen's fixed 60/70/80/90%-of-reserve thresholds (§8)
leave no independent value for the zone table's four *internal* boundaries — only resting and max
are free parameters. The S12 HR Zones section's `Stepper` on each of its first four rows needs one
anyway, so `RiderProfile` grew four more optionals, one per boundary, each resolved the same way as
resting/max: `override ?? karvonenDefault`. `RiderProfile.resolvedBoundaryBPM(afterZone:)` is the
resolver; `RiderProfile.bounds(for:)` is what S12's rows read, and is distinct from
`HeartRateZone.bounds(for:maxHR:restingHR:)` (§8), which has no override concept and keeps serving
every other live-zone consumer in the app unchanged.

A boundary override is set through `RiderProfile.settingBoundaryOverride(_:afterZone:)`, which
clamps strictly between the boundary's *live* neighbours — the adjacent boundary, or resting/max at
the table's outer edges — throwing `.boundaryOutOfOrder` otherwise. This is what keeps "no gap or
overlap representable" true for a table with independently-pinnable boundaries, where §8's "contiguous
by construction" guarantee no longer applies on its own (see §8). `RiderProfile.resettingHRZones()`
backs the HR Zones page's "Reset HR Zones to Defaults" row. It clears all four, and since #767 also
`restingOverrideBPM`/`maxOverrideBPM`: either one switches Health's zones off (#238 below), so a reset that kept
them would not reach the defaults.

**#238 — Health's preferred zones.** iOS 27's `preferredWorkoutZoneConfiguration(for: .heartRate)` gives the
rider's own zones from Health, read into the resolvers as a `healthZoneCeilings: [Int]?` term (the inclusive top
bpm of zones 1–4, from `HealthKitClient.zoneCeilings(from:)`). A boundary then resolves
`override ?? health ?? karvonenDefault`. The Health term is dropped when a resting or max override is set,
because the rider has said they disagree with Health. It is also dropped unless it is four ceilings rising
strictly above resting, so the #103 guarantees hold. They are not capped at the resolved max, which is only an
estimate; zone 5's top rises to at least its first bpm instead. Nothing new is stored.

**Resolution happens at read time** — `override ?? healthKit ?? default` — so zone boundaries follow a
Health value the moment it changes, with no local copy to re-sync. The HealthKit terms are
defaulted-`nil` parameters, so M5 supplies them without the resolver changing shape:

```swift
func resolvedRestingBPM(healthResting: Int? = nil) -> Int   // default 60
func resolvedMaxBPM(healthMax: Int? = nil) -> Int           // default 190
```

`heartRateSourceIsAppleHealth` is **not stored, and not a single flag.** It was one Bool over a pair
of values that can have different provenance, which under this model is ill-defined — max HR can
never come from HealthKit at all, so a `true` would routinely mean "resting is from Health, max is a
220 − age estimate". Provenance is a per-field question and reads directly off the profile where a
caller needs it (`restingOverrideBPM == nil && healthResting != nil`). It is false either way
throughout M10, since nothing supplies the Health terms yet.

`dateOfBirth` is not stored either — it is a HealthKit characteristic type, read via
`dateOfBirthComponents()` when M5 needs the 220 − age estimate.

**Validation** (manual entry, in the spirit of `WheelPreset.validRange`):

| Rule | Value | Reason |
|---|---|---|
| `restingValidRange` | `30...100` | Elite endurance athletes reach the low 30s; above 100 is tachycardic, not resting |
| `maxValidRange` | `100...230` | Junior riders record maxima above 200; 220 − age tops out near 220 |
| `minimumHRReserve` | `8` | **Derived, not chosen.** Karvonen bands are 10% of reserve wide, so below a reserve of 8 the rounding collapses two zone boundaries onto the same bpm and a band exists with no bpm of its own. Subsumes "resting < max" |

Rejection is non-destructive: `settingRestingOverride(_:healthMax:)` /
`settingMaxOverride(_:healthResting:)` return a new profile or throw `ValidationError`, so a caller
that gets nothing back still holds what it started with. They copy the profile rather than rebuilding
it field by field, so a field added later survives an HR edit. Passing `nil` clears an override and is
always allowed — deferring to Health cannot be invalid.

**The `health*` terms must be the ones the caller reads with.** The reserve floor is otherwise checked
against a value the app will not use: with a Health resting of 100 and no override, validating a max
of 105 against the *default* resting of 60 sees a reserve of 45 and accepts, while the live reserve is
5 — below the floor, and back in the range where the zone table degenerates.

---

### 3.6 AppPreferences

All non-physiological preferences. Exactly one record exists.

> **Revised 2026-08-03 (#69): not a SwiftData `@Model`.** Exactly one record exists, so there is
> nothing to `@Query` and no relationship worth traversing, while a `@Model` would put an async
> load in front of every consumer — including the Settings screen, which would flash a default
> value on each appearance. It is instead a `Codable` struct persisted as a single JSON document
> via swift-sharing's `.fileStorage` strategy, which TCA already vends (`@Shared`). Reads are
> synchronous, tests get quarantined storage for free, and there is no `ModelContainer` or
> `SchemaMigrationPlan` in the path. SwiftData remains the store for Ride, RadarEvent and
> VehiclePassEvent, which do need querying.
>
> > **RiderProfile left this list at #96 (2026-08-17).** It is one record of two scalars, so every
> > word of the reasoning above applied to it verbatim — see §3.5. SwiftData now has no entity in
> > MVP until M7's `Ride`.

**Why JSON rather than a plist** (asked in the PR #83 review). Both are available — swift-sharing's
`fileStorage(_:decoder:encoder:)` overload is JSON-specific, but the lower-level
`fileStorage(_:decode:encode:)` takes arbitrary closures, so `PropertyListEncoder` /
`PropertyListDecoder` drop straight in. At this size neither wins on performance: the document is
one `Int` today and a few scalars plus a handful of sensor records at its largest, so binary plist's
compactness and parse speed buy nothing measurable.

The tiebreakers are tooling and fidelity, and they point in opposite directions:

| | JSON | Plist |
|---|---|---|
| swift-sharing support | The documented default overload | Works, via the manual encode/decode closures |
| Debug inspection | `cat` — and in DEBUG swift-sharing's default encoder is `[.prettyPrinted, .sortedKeys]`, so the file is stably ordered and diffable | Binary needs `plutil -p`; XML is readable but verbose |
| `Date` / `Data` fidelity | `Date` encodes as a bare `Double` (`timeIntervalSinceReferenceDate`) — exact, but opaque when reading the file | Native date and data types |
| Portability | Trivially readable by anything, if preferences are ever exported or inspected off-device | Apple-only in practice |

JSON wins today because the document is all scalars, where plist's one real advantage — native
`Date` and `Data` — has nothing to apply to. **Revisit if `AppPreferences` gains date fields**
(calibration timestamps, token expiry): at that point the file stops being self-describing and plist
becomes the better read. The strategy lives behind the single `.appPreferences` static key, so the
switch is a one-line change plus a one-shot re-encode.

> Note: "use a plist" is also, in effect, what `UserDefaults` is — `UserDefaults` *is* a plist store,
> and `@Shared(.appStorage)` is the idiomatic way to reach it. That was considered and rejected when
> this was designed: `appStorage` handles scalars and `RawRepresentable`s, not a `Codable` struct,
> so it cannot hold AppPreferences as one value.

**Implemented today** (`Cyclometer/Cyclometer/Models/AppPreferences.swift`) — fields land as their
consumers do, so wheel circumference and paired sensors are present:

```swift
struct AppPreferences: Codable, Equatable, Sendable {
    /// OQDM9 noted: one global value for MVP — the app assumes a single bike.
    /// Phase 2 moves this onto the speed-role PairedSensor, since a CSC speed sensor
    /// reads one wheel at a time and bikes own their sensors. See §3.9.
    var wheelCircumferenceMM: Int = WheelPreset.default.circumferenceMM   // 2096
    /// §3.7. The source of truth for which peripherals the app connects to —
    /// BLECSCClient adopts nothing on its own and is told via setPairedSensors.
    var pairedSensors: [PairedSensor] = []

    /// #110. Gates the idle dim only — the wake lock is not a preference.
    var isAutoDimEnabled: Bool = true
    /// #94. Defaults to the device locale's measurement system via `UnitSystem(.current)`.
    /// Not yet read: ActiveRideFeature.unitSystem is still seeded from Locale per-feature
    /// and the S12 picker is still a disconnected String — unifying them is #102 and #8.
    var preferredUnit: UnitSystem = .system
    /// #94. Not yet read: SettingsFeature still toggles its own copy, and the stop
    /// detection the ride state machine needs lands with #102.
    var isAutoPauseEnabled: Bool = true
    /// #267. Whether motion also resumes a manual pause, once the ride has read as stopped since
    /// it or 15 s have passed (#504). Off by default; independent of auto-pause.
    var isResumeWhenMovingEnabled: Bool = false
    /// #197. How far before a turn NavigationFeature announces it — PRD §8.6's
    /// "configurable distance from turn". No S12 row sets it yet.
    var turnLeadDistanceMeters: Double = defaultTurnLeadDistanceMeters   // 100 m
    /// #197 review. Whether a ride on a route is followed turn by turn — the centred turn
    /// overlay and the off-route banner. Chosen on S05.1 per ride, remembered as the next ride's
    /// starting point; on by default. Off, the route is only drawn on the map.
    var isTurnByTurnEnabled: Bool = true
    /// #199. Which way up the full-screen map sheet opens; toggled on the sheet itself. The W8
    /// widget is always heading-up and ignores it (#62).
    var mapOrientation: MapOrientation = .headingUp   // enum MapOrientation: String, Codable { case headingUp, northUp }
    var rideMapBasemap: MapBasemap = .standard       // enum MapBasemap: String, Codable { case standard, hybrid } — S15's map sheet (#537)
    /// #79. The rider's cadence zone boundaries: the lower rpm of zones 2–5, strictly rising,
    /// above Z1's 60 rpm display floor and below the W5 chart's 150 rpm ceiling. Set by S12's
    /// Cadence Zones steppers; read live by CadenceFeature and W5. An invalid stored value
    /// decodes as the defaults rather than resetting the document.
    var cadenceZones: CadenceZoneBoundaries = .default   // [70, 85, 95, 110]
    /// #517. The S08 Add Widget sections the rider has collapsed, so the sheet reopens as left.
    /// The collapsed set, not the expanded one, so every section — a new one too — starts
    /// expanded. A name this build doesn't have decodes as empty rather than resetting the document.
    var collapsedWidgetCategories: Set<WidgetCategory> = []   // enum WidgetCategory: String, Codable

    func pairedSensor(for role: SensorRole) -> PairedSensor?
    /// CSC-role records only (#93). The collection also holds radar and HR records,
    /// and BLECSCClient only speaks 0x1816 — see §3.7's role enum note.
    var cscAssignments: [UUID: Set<SensorRole>]   // peripheral → roles

    /// Hand-written: the synthesised init(from:) throws on a missing key rather
    /// than using the property default. See §9.
    init(from decoder: any Decoder) throws
}

extension SharedReaderKey where Self == FileStorageKey<AppPreferences>.Default {
    static var appPreferences: Self {
        Self[
            .fileStorage(AppStateFiles.appPreferences),  // Application Support, not Documents
            default: AppPreferences()
        ]
    }
}
```

Consumed by `SettingsFeature` (read/write, pushing each change to
`BLECSCClient.setWheelCircumference`), `SpeedFeature` (`@SharedReader`, applied at ride start),
`DeviceManagementFeature` (read/write, pushing each pairing change to
`BLECSCClient.setPairedSensors`), `AppFeature` (`@SharedReader`, pushing the assignments once at
launch so paired sensors reconnect without the Sensors screen being open), `NavigationFeature`
(`@SharedReader`, the turn lead distance on every fix — #197) and `ActiveRideFeature` (`@Shared`:
reads auto-pause, writes `mapOrientation` from the map sheet's orientation button — #199 — and
`collapsedWidgetCategories` from S08's sections — #517).

> **`mapOrientation` deferred at #94 (2026-08-16), landed at #199 (2026-09-14).** It was deferred
> because it had no consumer: nothing would have written or read it. It landed with the issue that
> makes the map's orientation survive a relaunch, and it governs the **full-screen map sheet only**.
> The W8 widget is always heading-up with no controls, so nothing on it can take the rider out of
> follow (#62). The choice is toggled on the sheet, not in Settings, and UX.md §S12 still has no row
> for it.

> **`shouldSetDoNotDisturb` removed 2026-08-14 (M10).** iOS exposes no public API for an app to enable a
> Focus, so the field had no behavior to persist and the S12 toggle it backed has been deleted — from
> UX.md §S12 then, and from `SettingsFeature`/`SettingsView` at #94. Nothing ever shipped reading or
> writing it, so there is no migration and no shim: §9's rule is *leniency*, not strictness, so a
> document carrying an unrecognised key decodes normally with the key ignored and every other
> preference intact. No such document exists in the first place.

> **`isAutoDimEnabled` is real and implementable**, unlike its neighbor: `UIApplication.shared
> .isIdleTimerDisabled` is public API, and auto-dim means declining to hold the idle timer open during a
> ride rather than setting screen brightness directly.

**Resolved (#67) — PairedSensor is a nested `Codable` array, not a `@Model`.** §3.6 previously held
these as cascade-deleting `@Relationship` collections. With AppPreferences out of SwiftData that is
no longer possible as written, and the choice was between standalone `@Model`s queried by
`role` / `serviceType`, and nested `Codable` arrays inside this document. #67 took the latter, and
§3.7 is written against it:

- **Nothing to query.** Three to five records exist, always read whole and always by role. The
  criterion §3.6 applies to AppPreferences itself — "is there anything to `@Query`?" — answers the
  same way here.
- **Synchronous reads.** `DeviceManagementFeature.State` derives its Paired and Available sections
  from `preferences.pairedSensors` directly, the way `SettingsFeature.wheelSelection` derives from
  `wheelCircumferenceMM`. A `@Model` would put an async load in front of that.
- **The infrastructure already exists.** #69 shipped `@Shared(.fileStorage)` with a proven
  test-quarantine idiom (`FileStorage.inMemory`). SwiftData has no `@Model` in the app but the
  Xcode template's `Item`, no `ModelContainer` test fixture, and `SwiftDataStack` is unreferenced
  with an empty schema. **Still true after #96** — `RiderProfile` was expected to land that
  infrastructure and did not, having gone the same way for the same reasons (§3.5). M7's `Ride` is
  now the first entity that needs it.

`ConnectedService` was left open here — its Keychain-identifier pattern is a different problem. Strava
settled it the same way (§3.8, built in #628).

---

### 3.7 PairedSensor

One BLE sensor in a specific role. A single physical device may appear twice — once for .speed, once for .cadence — when a combo CSC sensor is assigned both roles (same peripheralIdentifierString, different role values).

> **Not a SwiftData `@Model` (#67).** A `Codable` struct nested in the AppPreferences document — the reasoning is in §3.6's resolved note.

> **Role-keyed lookup is an MVP simplification.** One sensor per role, app-wide. Phase 2 gives every bike its own speed, cadence, radar and power sensors, so the lookup key becomes (bike, role) — see §3.9. Heart rate is the exception: the strap follows the rider, not the bike.

**One record per role, enforced by a prompt (2026-08-14, M10).** Pairing a sensor into an occupied role does
not append a second record and does not silently overwrite the first. S11 raises a replace-or-cancel
confirmation naming the incumbent, and only Replace writes (UX.md §S11). The consequences for this entity:

- **The collection stays keyed by role.** `pairedSensor(for:)` returns at most one record, and no arbitration
  rule is needed at connect time. An earlier reading of UX.md §S11 — "active source by connection order,
  first wins" — was taken to mean several sensors of one type could be paired simultaneously. It does not:
  the rider resolves the collision at pairing time, so there is never more than one candidate to arbitrate
  between.
- **Replace is a two-part write.** The incumbent's record for the colliding role is removed and the new one
  added in the same `withLock` mutation, so no intermediate state has the role vacant or doubly occupied.
- **A partial replace can leave a peripheral holding no roles**, when a combo sensor is displaced on one role
  and never held the other. That peripheral is unpaired outright — `setRoles` rejects an empty set (BLE.md
  §5.0), so a zero-role record is not representable.

**Implemented today** (`Cyclometer/Cyclometer/Models/PairedSensor.swift`):

```swift
/// OQDM6 resolved: replaces fixed UUID string fields on AppPreferences.
struct PairedSensor: Codable, Equatable, Sendable {
    var peripheralID: UUID            // CBPeripheral.identifier — stable per device per iOS install
    var role: SensorRole
    var displayName: String?          // From BLE advertisement, at pairing time
}
```

Three departures from the `@Model` sketch this replaces, each because the record is now a value in a
JSON document rather than a row:

- **`peripheralID` is a `UUID`,** not `peripheralIdentifierString` plus a parsing accessor. The string
  was a SwiftData accommodation; JSON round-trips `UUID` natively.
- **No synthetic `id`.** Nothing addresses a record by identity — lookup is by role, and a peripheral's
  records are replaced wholesale when its roles change.
- **No `modelIdentifier`.** Nothing reads it. It lands with the screen that shows it.

`displayName` is retained rather than always read live so a paired sensor that is out of range still
has a name on the Sensors screen, where there is no advertisement to name it.

**Role enum.** Nested inside `BLECSCClient` with two cases until #93, which moved it to
`Cyclometer/Cyclometer/Models/SensorRole.swift` and added radar and heart rate for S11 — additive, and
enum cases need no migration (§9). Shipped shape:

```swift
enum SensorRole: String, Codable, Hashable, CaseIterable, Sendable {
    case radar
    case heartRate
    case speed      // CSC profile — wheel revolution data
    case cadence    // CSC profile — crank revolution data
    case power      // Phase 3

    /// The roles BLECSCClient can fill; `AppPreferences.cscAssignments` filters on it.
    static let cscRoles: Set<SensorRole> = [.speed, .cadence]
}
```

`Hashable` and `CaseIterable` are load-bearing rather than incidental: `Set<SensorRole>` needs the
first, and `allCases` supplies both the S11 row subtitle's role order and the order records are written
in, so `Set`'s non-determinism never reaches the file. Declaration order is therefore part of the
contract too, and `AppPreferencesTests` pins it.

`power` is declared now though Phase 3 owns the hardware: the raw value is then fixed by the same test
that pins the rest, rather than being chosen later against live records.

**Not every role is a CSC role.** `cscRoles` is what keeps radar, HR and power peripherals away from a
client that only speaks 0x1816, and `PairedSensor.isCSC` is the per-record form of the same test. Both
matter because the collection is shared: S11 is CSC-only until #98 unifies discovery, so every
membership test and every removal that screen performs has to scope itself, or a peripheral serving
more than one profile loses its other pairings — or is hidden from the screen because something else
already claimed it (#93).

> **The raw values are the persisted contract.** Renaming a case silently orphans every record that
> used it; `AppPreferencesTests` pins them for that reason.

---

### 3.8 ConnectedService

A connected third-party service. OAuth tokens live in the iOS Keychain; this record holds only the lookup key and
display metadata.

> **Revised 2026-11-21 (Strava, PRD §8.12).** No longer a SwiftData `@Model`. Following #67's PairedSensor, it is a
> `Codable` value in the AppPreferences JSON document (§3.6), which settles the ownership question §3.7 left open: the
> document owns it. A record exists from connect until disconnect; the tokens it names never touch the document.

```swift
struct ConnectedService: Codable, Equatable, Sendable, Identifiable {
    var id: ExternalService { serviceType }      // one record per service (OQDM7)
    var serviceType: ExternalService
    var keychainIdentifier: String               // kSecAttrAccount of the token item
    var athleteID: String                        // Strava athlete id; the routes endpoint needs it
    var grantedScopes: Set<String>               // from the OAuth callback; gates features (PRD §8.12)
    var connectedAt: Date
    var isDisconnected: Bool = false             // the service refused a refresh; S12.1 shows Not connected
}
// No name or photo: S12.1 fetches them each time it appears (PRD §8.12). `accountDisplayName`, written by #626's
// build, was removed in #629; decoding ignores it in records saved before.

/// Extensible without schema migration — new cases store cleanly as new string values.
enum ExternalService: String, Codable, Sendable, CaseIterable {
    case strava
    case rideWithGPS
    case tribosDotStudio
    case komoot
}

// AppPreferences (§3.6) gains:
//     var connectedServices: [ConnectedService] = []
//     var syncDestinationDefaults: [SyncDestination: Bool] = [:]   // S10 Sync To's remembered toggles
/// Stored by name ("appleHealth", or the service's raw value) through `RawRepresentable` and
/// `CodingKeyRepresentable`, so the defaults map is a JSON object and a destination this build
/// doesn't know is dropped alone on decode (#628).
enum SyncDestination: Codable, Hashable, Sendable {
    case appleHealth
    case service(ExternalService)
}

/// Keychain item (kSecClassGenericPassword, kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly), JSON-encoded.
struct OAuthTokens: Codable, Sendable {
    var accessToken: String
    var refreshToken: String
    var expiresAt: Date
}
```

> **Security note:** Raw OAuth tokens are stored in the iOS Keychain under kSecClassGenericPassword. keychainIdentifier
> is the kSecAttrAccount key. Tokens never touch SwiftData or the AppPreferences document, and are not backed up.

### 3.8.1 Cached Strava data

Read from Strava, kept for display, and never kept for long. Strava's API Policy allows its data only in a cache of at
most seven days, so every item has a fetch time (PRD §8.12, Strava data on the device). When shown, an item more
than a day old is refetched if the device is online. Seven days after its fetch it is deleted, at launch and whenever
the app becomes active. Disconnecting, or a refused refresh, deletes all of it at once. The columns are optional, so
the migration is lightweight.

```swift
// Ride (§3.1) gains:
//     var stravaSegmentEffortsData: Data?     // [StravaSegmentEffort]; nil = never fetched, [] = none
//     var stravaSegmentsFetchedAt: Date?      // expiry clears both columns; the ride itself stays

// Route (§3.10) gains:
//     var stravaRouteID: String?              // non-nil = a cached Strava route (below), not a library route
//     var stravaSegmentsData: Data?           // [StravaRouteSegment]; unused, stays nil: S20 segments dropped (#637)
//     var stravaSegmentsFetchedAt: Date?      // a Strava route's fetch time (the name predates #637)

struct StravaSegmentEffort: Codable, Equatable, Sendable {
    var effortID: String
    var segmentID: String
    var name: String
    var distanceMeters: Double
    var averageGradePercent: Double
    var elapsedSeconds: Int
    var startIndex: Int                         // orders the list by the ride
    var climbCategory: Int                      // climbCategory and the endpoints were for S20's matching,
    var startLatitude: Double                   // dropped with S20 segments (#637); kept as built in #627
    var startLongitude: Double
    var endLatitude: Double
    var endLongitude: Double
    var prRank: Int?                            // 1–3
    var komRank: Int?                           // 1–10
    var isHidden: Bool                          // Strava's `hidden`: its activity page hides it, and so does S15 (#633)
}

struct StravaRouteSegment: Codable, Equatable, Sendable {  // unused since S20 segments were dropped (#637)
    var segmentID: String
    var name: String
    var distanceMeters: Double
    var averageGradePercent: Double
    var climbCategory: Int                      // 0 = uncategorized … 5 = HC
    var bestElapsedSeconds: Int?                // not in Strava's route answer (#627); unused, #635 closed
    var bestDate: Date?
}
```

**Cached Strava routes.** A Strava route is browsed, not imported (PRD §8.12 Routes), but it is still a `Route` row,
so the map, S20, S05.2 and navigation read it like any other. What sets it apart is a non-nil `stravaRouteID`:

- `id` is a version 5 (name-based) UUID of `strava-route:<stravaRouteID>` in a fixed app namespace. Every fetch of the
  same Strava route gets the same id, so `Ride.routeId` on rides that followed it relinks after it expired or after a
  reconnect, with no Strava id stored on the ride
- A fetch writes the whole row at once: the GPX parse and `terrainData` from `GET /routes/:id/export_gpx`, and
  `stravaSegmentsFetchedAt`. A refetch replaces them in place
- Seven days after `stravaSegmentsFetchedAt`, the row is deleted like a rider-deleted route
- `surfaceData` stays nil (no Overpass lookup) and no narrative is written. S19's library query, `RouteEntity`
  (Spotlight) and the surface and narrative backfills filter on `stravaRouteID == nil`: those backfills pick every
  route with a nil surface or narrative, which a Strava route always has (PRD §12). The Strava tabs on S19 and S05.2
  read the Strava rows

A route the rider exported from Strava and opened as a file is a library route with a nil `stravaRouteID`.

`RideSyncRecord` (§3.1) is unchanged; `SyncStatus` gains `processing` (uploaded, awaiting Strava's `activity_id`) so
a ride quit mid-poll resumes polling rather than uploading again.

---

### 3.9 Bike (Phase 2 — not implemented)

**A rider owns more than one bike, and the model must eventually reflect that.** MVP deliberately
does not: wheel circumference is a single global value on AppPreferences (§3.6) and paired sensors
are keyed by role alone (§3.7), which means one road bike's speed sensor and one gravel bike's are
indistinguishable to the app. That is a scoping decision for MVP, not a belief that riders have one
bike. Everything below is the shape the schema grows into; it is recorded here so MVP choices are
made with the destination in view, not discovered as a rewrite in Phase 2.

> **Revised 2026-08-08 (PR #83 review).** An earlier draft of this section gave each bike a
> collection of `Wheelset` records. That entity is gone — see "Why there is no Wheelset entity"
> below. Circumference belongs on the speed sensor. Research basis is in PRD §8.9.1.

**What belongs to a bike, not to the app:**

| Today (MVP) | Phase 2 |
|---|---|
| `AppPreferences.wheelCircumferenceMM` — one global value | Moves to the speed-role `PairedSensor`. A BLE CSC speed sensor reads one wheel at a time: a speed-only sensor mounts on that wheel's hub, and a combined speed and cadence sensor mounts on the rear chainstay and reads a spoke magnet on whichever rear wheel is fitted. The circumference belongs to the sensor, and no separate wheelset entity is needed (PRD §8.9.1) |
| `PairedSensor` keyed by `SensorRole` alone — one sensor per role, app-wide | Sensors belong to a bike. Each bike has its own speed, cadence, radar and (Phase 3) power sensors. The same physical HR strap follows the *rider* across bikes, so heart rate stays rider-scoped, not bike-scoped |
| Ride has no bike association | `Ride.bike: Bike?` **plus a denormalized `bikeName` snapshot.** Ride history must be able to tell the rider which bike they rode, and that must survive deleting or renaming the bike — the same pattern §3.1 already uses for `routeName` |

```swift
/// Sketch only — not built. Relationships and delete rules settle when this lands.
@Model
final class Bike {
    var id: UUID
    var name: String                            // "Tarmac", "Checkpoint"
    var isDefault: Bool                         // Pre-selected in the S05.1 bike picker
    var sensors: [PairedSensor]                 // Speed, cadence, radar, power — per bike

    /// Strava calls bikes "gear" and keys them by an id like "b1234567". Uploading
    /// an activity can name the gear it was ridden on, so a Cyclometer bike needs
    /// to map onto the rider's Strava bike or the association is lost on export.
    /// Fetched from the Strava athlete endpoint; nil until the rider links them.
    var stravaGearID: String?
}

// §3.7 PairedSensor gains, for the .speed role only:
//     var wheelCircumferenceMM: Int?
//     var isAutoCalibrated: Bool     // whether §8.9 has adjusted the value
```

**Why there is no Wheelset entity.** A rider with two wheelsets, each with its own hub-mounted
speed sensor, is already served: the sensor travels with its wheel, so each wheelset carries its
own circumference and its own calibration history for free. A rider with two wheelsets and one
sensor re-enters the circumference when swapping wheels of different sizes: a hub-mounted sensor
moves across with it, and a chainstay-mounted combined sensor stays put, since each wheel carries
its own spoke magnet. That is exactly what a Garmin Edge does today, and is not a gap worth an entity. If per-wheelset naming and swap-without-
re-entry ever justify themselves, that is a **third major release** conversation at the earliest;
it is explicitly out of scope for both MVP and Phase 2. Evidence and target-audience reasoning:
PRD §8.9.1.

**Consequences to keep in mind while building MVP:**

- **Ride start must eventually ask which bike.** UX.md S05.1 and S05.2 already reserve a bike picker
  for Phase 2. Anything that reads wheel circumference or paired sensors at ride start (today
  `SpeedFeature.startListening`) becomes "read it *for the selected bike*" — so that read wants to
  stay in one place rather than spreading across features.
- **Sensor pairing (#67) is where this bites first, and it is the natural home for circumference.**
  #67 creates `PairedSensor`; if circumference is going to live there, that is worth knowing while
  its shape is being decided, even though the field itself is not in #67's scope.
- **Auto-calibration (#70) writes globally in MVP.** Once circumference moves to the speed sensor,
  calibration writes to the sensor that produced the distance — which is the correct scope, since
  that sensor is on the wheel being calibrated. Until then it writes the single global value: a
  rider who swaps a single sensor between bikes gets the last bike's calibration applied to the
  next. Accepted MVP limitation, not a bug to file.

---

### 3.10 Route

Brought forward from schema v1.1 into MVP by M8 (#191), resolving the first half of OQDM1. A route
is written once at import from a `.gpx` file and read whole at ride start. The one exception is
`surfaceData` (#252), which arrives from an OpenStreetMap lookup after the import has saved.

```swift
@Model
final class Route {
    static let defaultName = "Imported Route"

    // MARK: - Identity
    var id: UUID
    var name: String
    var terrainDescription: String?            // S19's row subtitle: the file's <desc>, else <type>
    var importedAt: Date

    // MARK: - Derived at import (RouteGeometry)
    var distanceMeters: Double
    var coordinateCount: Int
    var elevationGainMeters: Double?           // nil = the GPX carried no <ele> at all; 0 = flat
    var elevationLossMeters: Double?

    // MARK: - Analysis (#252) — small inline JSON, optional so older stores migrate lightly
    var terrainData: Data?                     // RouteTerrainAnalysis; nil exactly when elevationGainMeters is
    var surfaceData: Data?                     // RouteSurfaceBreakdown; nil until the Overpass lookup succeeds

    // MARK: - Bounding box
    // Flat columns rather than a nested value so a #Predicate can filter on them: S19's
    // map-as-filter narrows routes to a viewport without loading a single polyline.
    var minLatitude: Double
    var maxLatitude: Double
    var minLongitude: Double
    var maxLongitude: Double

    // MARK: - Start (#706) — the polyline's first point, which S19 and S05.2 order by
    var startLatitude: Double?                 // nil before backfillRouteStarts, and for an empty route
    var startLongitude: Double?

    // MARK: - Geometry (external storage)
    @Attribute(.externalStorage) var polylineData: Data?     // [RouteCoordinate], JSON
    @Attribute(.externalStorage) var cuePointsData: Data?    // [RouteCuePoint], JSON

    var coordinates: [RouteCoordinate] { /* get-only decode */ }
    var cuePoints: [RouteCuePoint] { /* get-only decode */ }

    init(imported: ImportedRoute, id: UUID = UUID(), importedAt: Date = .now)
}

struct RouteCoordinate: Equatable, Sendable, Codable {
    var latitude: Double
    var longitude: Double
    var elevationMeters: Double?
}

/// A turn cue as the source file stated it — not yet a maneuver. Direction is resolved at route
/// *load* by `TurnDerivation`, from `type`/`name` or from the polyline geometry, and never persisted.
struct RouteCuePoint: Equatable, Sendable, Codable {
    var latitude: Double
    var longitude: Double
    var name: String?          // e.g. "Turn left onto County Road S"
    var cueDescription: String?
    var type: String?          // Ride with GPS states the turn here; Komoot usually leaves it nil
}
```

**Why the geometry is two JSON blobs and not child rows.** Nothing queries *inside* a polyline. The
scalar columns above it are what S19's list, its filters and S05.1's route row actually read, so
none of those screens should pay to decode a polyline that — for a route exported from a recorded
ride — can run to tens of thousands of points.

**Elevation is deliberately not a third blob.** `RouteCoordinate.elevationMeters` already carries it
per point, and a second copy could drift from the first.

**Boundary types.** `@Model` classes are not `Sendable`, so these are what cross `PersistenceClient`'s
`@Sendable` closures:

| Type | Contents | Read by |
|---|---|---|
| `RouteSummary` | Every scalar above, no geometry | S19's list and filter sheet, S05.1's route row, S05.2's picker |
| `RouteDetail` | `RouteSummary` + coordinates + cue points | S20, and ride start (`NavigationFeature.loadRoute`) |
| `RouteReference` | `(id, name)` | What a `Ride` denormalizes at start — one value, so a ride cannot be written with an id and a mismatched name |

`RouteSummary.init(imported:)` is the single place the derivation arithmetic lives, so
`PersistenceClient.mock` returns the same numbers the live path would have written.

> **Migration note.** `Route` is new to the schema, so it has no existing rows to backfill and §9's
> declaration-site-default rule does not bind its attributes. Any non-optional attribute *added*
> later does need one.

---

## 4. CoreData Entity — TrackPoint

### 4.1 CoreData Schema

```swift
@objc(TrackPointMO)
final class TrackPointMO: NSManagedObject {
    @NSManaged var id: UUID
    @NSManaged var rideId: UUID
    @NSManaged var timestamp: Date
    @NSManaged var latitude: Double
    @NSManaged var longitude: Double
    @NSManaged var altitudeMeters: Double
    @NSManaged var horizontalAccuracyMeters: Double
    @NSManaged var speedMPS: Double            // -1.0 = no source
    @NSManaged var speedSourceRaw: String      // SensorSource.rawValue
    @NSManaged var heartRateBPM: Int16         // 0 = no source
    @NSManaged var heartRateSourceRaw: String
    @NSManaged var cadenceRPM: Int16           // 0 = no source
    @NSManaged var powerWatts: Int16           // 0 = no source (Phase 3)
}
```

> **A row exists only for a fix worth trusting.** Points are written once a second, but a second whose GPS fix was worse than `GPSFixFilter.maxHorizontalAccuracy` (10 m) produces no row at all, so a ride's rows are not necessarily contiguous in time — see PRD §8.7. `horizontalAccuracyMeters` therefore sits at or under that threshold on every row except the ones the 10 s backstop admitted, and is exported per point as `<cyc:horizontalAccuracyMeters>`.

### 4.2 NSBatchInsertRequest Flow

```swift
func batchInsertTrackPoints(_ points: [TrackPointDTO]) async throws {
    let context = persistentContainer.newBackgroundContext()
    context.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy
    var index = 0
    let request = NSBatchInsertRequest(
        entityName: "TrackPoint",
        managedObjectHandler: { managedObject in
            guard index < points.count else { return true }
            let point = points[index]
            let mo = managedObject as! TrackPointMO
            mo.id = point.id
            mo.rideId = point.rideId
            mo.timestamp = point.timestamp
            mo.latitude = point.latitude
            mo.longitude = point.longitude
            mo.altitudeMeters = point.altitudeMeters
            mo.horizontalAccuracyMeters = point.horizontalAccuracyMeters
            mo.speedMPS = point.speedMPS ?? -1.0
            mo.speedSourceRaw = point.speedSource.rawValue
            mo.heartRateBPM = Int16(point.heartRateBPM ?? 0)
            mo.heartRateSourceRaw = point.heartRateSource.rawValue
            mo.cadenceRPM = Int16(point.cadenceRPM ?? 0)
            mo.powerWatts = Int16(point.powerWatts ?? 0)
            index += 1
            return false
        }
    )
    request.resultType = .statusOnly
    try await context.perform {
        let result = try context.execute(request) as! NSBatchInsertResult
        guard result.result as? Bool == true else { throw PersistenceError.batchInsertFailed }
    }
}
```

### 4.3 SensorSource

```swift
enum SensorSource: String, Codable, Sendable {
    case bleHR           // BLE Heart Rate Profile
    case bleWheel        // BLE CSC — Speed role (wheel revolutions)
    case bleCadence      // BLE CSC — Cadence role (crank revolutions)
    case blePower        // Phase 3
    case appleWatch      // HealthKit HR stream
    case gps             // CoreLocation speed/distance
    case none            // Field omitted from GPX
}
```

---

## 5. In-Memory Buffer — RideDataBuffer

```swift
actor RideDataBuffer {
    private let maxCapacity = 1_800           // 30 minutes at 1 Hz
    private var points: [TrackPointDTO] = []
    private var flushedCount = 0

    func append(_ point: TrackPointDTO) {
        points.append(point)
        if points.count > maxCapacity { points.removeFirst() }
    }

    func drainForFlush() -> [TrackPointDTO] {
        let toFlush = points
        points = []
        flushedCount += toFlush.count
        return toFlush
    }

    var totalPointCount: Int { flushedCount + points.count }
}

struct TrackPointDTO: Sendable {
    var id: UUID = UUID()
    var rideId: UUID
    var timestamp: Date
    var latitude: Double
    var longitude: Double
    var altitudeMeters: Double
    var horizontalAccuracyMeters: Double
    var speedMPS: Double?
    var speedSource: SensorSource
    var heartRateBPM: Int?
    var heartRateSource: SensorSource
    var cadenceRPM: Int?
    var powerWatts: Int?                       // Phase 3
}
```

---

## 6. GPX Export Data Surface

The GPXExporter reads from:
- Ride (SwiftData) — metadata, title, timestamps, weather
- [TrackPointMO] (CoreData query by rideId) — track segments
- [VehiclePassEvent] (SwiftData via Ride) — waypoints
- AppPreferences (SwiftData) — unit preference for metadata display only

Ride end sequence:
```
1. Flush RideDataBuffer to CoreData (NSBatchInsertRequest)
2. Update Ride.endedAt, Ride.recordingState = .ended (SwiftData)
3. GPXExporter.generate(rideId:) — writes file atomically to Documents/Rides/
4. Update Ride.gpxFileURL (SwiftData)
5. Post ride-ended notification to TCA AppFeature
```

---

## 7. Query Patterns

### Ride History List (S14)
```swift
@Query(sort: \Ride.startedAt, order: .reverse)
var rides: [Ride]
```

### Previous Rides for Route (S20)
```swift
// RidePersistenceActor.fetchRides(routeId:) — not an @Query: S20 is a TCA feature, so the
// read goes through PersistenceClient and comes back as [RouteRideSummary] values.
FetchDescriptor<Ride>(
    predicate: #Predicate { $0.routeId == routeId && $0.endedAt != nil },
    sortBy: [SortDescriptor(\.startedAt, order: .reverse)]
)
// By id, not name: two routes may share a name, and a rider may rename a GPX file.
// endedAt != nil keeps a ride in progress out of its own route's history.
// A re-import of the same file gets a fresh id and so starts with an empty history.
```

### Paired Sensor for a Role
```swift
// Not @Query — a synchronous read off the AppPreferences document (#67)
let speedSensor = preferences.pairedSensor(for: .speed)
let cadenceSensor = preferences.pairedSensor(for: .cadence)
// These may return the same peripheralID for a combo sensor assigned both roles.
// Grouped the other way for the client, which connects per peripheral, not per role:
let assignments = preferences.cscAssignments   // [UUID: Set<SensorRole>], CSC roles only
```

### TrackPoints for GPX / Ride Detail
```swift
let request = NSFetchRequest<TrackPointMO>(entityName: "TrackPoint")
request.predicate = NSPredicate(format: "rideId == %@", rideId as CVarArg)
request.sortDescriptors = [NSSortDescriptor(key: "timestamp", ascending: true)]
request.fetchBatchSize = 500
```

### Phase 2 Route Queries (noted for future)
```swift
// Routes starting within 30 miles of a coordinate:
// NSPredicate on Route.startLatitude / .startLongitude; Haversine distance computed app-side
//
// Routes where return is with prevailing winds:
// Route.bearing vs RideWeatherSample.windFromDegrees — computed at query time
```

---

## 8. Karvonen Zone Calculation

Zone is computed at query time from stored BPM. Computing at query time means zone boundaries automatically update if the rider adjusts their HR profile — no historical data becomes stale.

Implemented as `HeartRateZone` (`Models/HeartRateZone.swift`), which owns both directions. Callers go
through `RiderProfile.zone(forBPM:)`, which feeds it the resolved values from §3.5.

```swift
enum HeartRateZone: Int { case zone1 = 1, zone2, zone3, zone4, zone5 }

/// bpm → zone. intensity = (bpm − restingHR) / (maxHR − restingHR)
static func zone(bpm: Int, maxHR: Int, restingHR: Int) -> HeartRateZone {
    let hrr = Double(maxHR - restingHR)
    guard hrr > 0 else { return .zone1 }
    switch Double(bpm - restingHR) / hrr {
    case ..<0.60: return .zone1   // Recovery
    case ..<0.70: return .zone2   // Endurance
    case ..<0.80: return .zone3   // Tempo
    case ..<0.90: return .zone4   // Threshold
    default:      return .zone5   // VO2 Max
    }
}

/// zone → bpm range, the inverse. What a zone table displays (UX.md §S12).
static func bounds(for zone: HeartRateZone, maxHR: Int, restingHR: Int) -> ClosedRange<Int>
```

`bounds` uses integer arithmetic — `restingHR + ⌈percent × HRR / 100⌉` — rather than rounding a
`Double` product back to a bpm, so **within the reserve** it is the exact inverse of the forward
formula. Both ends are closed at the profile (zone 1 opens at `restingHR`, zone 5 closes at `maxHR`)
because that is what a table should show; a reading outside the reserve is still classified — below
`restingHR` is zone 1, above `maxHR` is zone 5 — but falls outside the range returned. Display uses
the closed form; membership tests use the forward formula. Ceiling, not
rounding: a threshold is inclusive at the bottom, so a boundary bpm belongs to the zone it opens.
Ranges are contiguous by construction (each zone ends one bpm below the next one's start), which is
what makes "no gaps or overlaps are representable" true for the *unoverridden* table rather than
merely intended. `RiderProfile.bounds(for:)` (§3.5) is what S12's rows actually read: once a rider
pins one of the table's four internal boundaries (#103), that boundary no longer moves with resting
or max HR, and contiguity is guaranteed instead by `RiderProfile.settingBoundaryOverride(_:afterZone:)`
clamping every write against the boundary's live neighbours — a second guarantee doing the same job
this construction argument does for the default case.

> The two directions agree exactly **only above `RiderProfile.minimumHRReserve` (8)**. At a reserve of
> 7 or less the ceiling collapses two zone boundaries onto one bpm, leaving a band with no bpm of its
> own, and `bounds` would return a range for a zone no reading can fall in. That is why the floor is a
> validation rule (§3.5) rather than a rounding tweak here.

### Worked example

Resting 60, max 190 — the §3.5 defaults. HRR = 130.

| Zone | Name | % HRR | Lower bpm | Range |
|---|---|---|---|---|
| 1 | Recovery | < 60% | resting | **60–137** |
| 2 | Endurance | 60% | 60 + ⌈78.0⌉ = 138 | **138–150** |
| 3 | Tempo | 70% | 60 + ⌈91.0⌉ = 151 | **151–163** |
| 4 | Threshold | 80% | 60 + ⌈104.0⌉ = 164 | **164–176** |
| 5 | VO2 Max | ≥ 90% | 60 + ⌈117.0⌉ = 177 | **177–190** |

Readings below resting resolve to zone 1 and above max to zone 5. A non-positive reserve resolves to
zone 1 rather than dividing by zero — unreachable through validation, but the guard is pinned by test.

---

## 9. Migration Strategy

| Schema Version | Changes |
|---|---|
| 1.0 (MVP) | All entities as specified above |
| 1.0.1 (MVP — #175) | Add `Ride.isAutoPaused: Bool = false`, `zeroSpeedSeconds: Int = 0`, and `speedSampleCount`, `hrSampleCount` and `cadenceSampleCount: Int = 0`, so a ride resumed after the app is killed keeps its auto-pause state, its stopped-time grace window and the weight behind its running averages. #175 first assigned them only in `init`, and every store written before it failed to load at launch; #205 moved the defaults to the declarations, which is where the first key rule below comes from (#186). `RideSchemaMigrationTests` covers a store written before #175 |
| 1.1 (MVP — Routes, M8) | Add Route @Model (§3.10); #252 later adds its optional `terrainData` and `surfaceData`, backfilling terrain for routes imported before it. Add `Ride.routeId: UUID?` and `Ride.routeProgressMeters: Double?` alongside the existing `Ride.routeName`. All three are optional, so there is no backfill: a pre-M8 store opens with them nil (`RideSchemaMigrationTests`). `Ride.route: Route?` was **not** added — see OQDM1 |
| 1.1.1 (MVP — #263) | Add `Ride.trackSegmentIndex: Int = 0`, the index of the track segment being recorded, so a ride killed and resumed mid-ride keeps its segment numbering. Inferred lightweight migration gives older rides 0, which reads them as one segment. No dedicated migration test |
| 1.1.2 (MVP — #284) | Remove `Ride.elevationGainMeters`, `Ride.elevationDropMeters` and `Ride.hrZoneDurations`. They were never written: elevation comes from the saved track, and zones resolve at read time (§8). Inferred lightweight migration drops the columns, and a store that still carries them opens with its rides intact (`RideSchemaMigrationTests`) |
| 1.1.3 (MVP — #277) | Add `Ride.isHealthWorkoutOwed: Bool = false`, set by `finalizeRide` and cleared once the ride's `HKWorkout` is written or skipped as a duplicate; `RideHealthWorkout.backfill` writes every ride still owed one. Migration gives rides that ended before it `false`, so they are not owed: the ones since #250 already have their workout. `RideSchemaMigrationTests` covers it |
| 1.1.4 (MVP — #340) | Add `Ride.cadenceGrindingSeconds`, `cadenceTransitionSeconds`, `cadenceOptimalSeconds`, `cadenceOverspinSeconds` and `cadenceCoastingSeconds`, each `TimeInterval = 0` at the declaration so inferred lightweight migration backfills older rides with 0 (#186). `RideSchemaMigrationTests` covers it |
| 1.1.5 (MVP — #79) | Replace #340's four zone columns with `Ride.cadenceSecondsByRPMData: Data?`, which holds seconds pedalling at each whole rpm as JSON and is read through `cadenceSecondsByRPM`. It is optional, so #186's backfill trap doesn't apply. Inferred lightweight migration drops the old columns and adds the new one as nil. A ride resumed across the upgrade starts its per-rpm tally from zero and keeps its coasting time. `RideSchemaMigrationTests` covers a store that holds data in the old columns |
| 1.1.6 (MVP — #406) | Add `Ride.isRouteComplete: Bool = false`, whether the ride had finished its route by the last checkpoint, so a resumed ride stays finished. Migration gives older rides `false`. No dedicated migration test |
| 1.1.7 (MVP — #460) | Add `Ride.ascentMeters`, `descentMeters` and `activeKilocalories`, all optional, and `isFinishStatsOwed: Bool = true` at the declaration, so inferred lightweight migration gives every older ride `true` (#186). `RideFinishStats.backfill` then works each one out once at launch: ascent and descent from the saved track through `ElevationTracker.Seed`, calories from the saved track and Health's body mass at that moment. `RideSchemaMigrationTests` covers an older store |
| 1.1.8 (MVP — #536) | Add `Ride.calorieSeriesData: Data?`, optional, so inferred lightweight migration adds it as nil (#186 doesn't apply). The rides #460's backfill still owes get a series when it stores their stats; a ride that already has its stats stored keeps no series, and S15 hides its Active Calories section. `RideSchemaMigrationTests` covers an older store |
| 1.1.9 (MVP — #537) | Add `Ride.pausesData: Data?`, optional, so inferred lightweight migration adds it as nil and a ride recorded before it reads as having no pauses (#186 doesn't apply). `RideSchemaMigrationTests` covers it |
| 1.1.10 (M12 — #793) | Add `Ride.isHealthWorkoutDeferred: Bool = false`, set by `finalizeRide` instead of `isHealthWorkoutOwed` while the app is Free, and moved to owed when the rider accepts the unlock's backfill prompt (Monetization.md §4.1). Inferred lightweight migration gives older rides false. `RideSchemaMigrationTests` covers it |
| 1.2 (Phase 2 — Bikes) | Add Bike @Model (§3.9) — no Wheelset entity. Add `wheelCircumferenceMM` + `isAutoCalibrated` to PairedSensor and move the value there from the AppPreferences document's top level. Re-key PairedSensor from role to (bike, role), migrating existing records onto a default Bike; leave heart-rate sensors rider-scoped. **None of the PairedSensor work is a schema stage** — since #67 it is a nested `Codable` value, so this is a one-shot read-then-write at launch plus a decode shim. Add `Bike.stravaGearID`, `Ride.bike` and the `Ride.bikeName` snapshot |
| 1.3 (Phase 2 — Strava) | Add `Ride.stravaSegmentEffortsData`, `Ride.stravaSegmentsFetchedAt`, `Route.stravaRouteID`, `Route.stravaSegmentsData` and `Route.stravaSegmentsFetchedAt`, all optional, so inferred lightweight migration applies; `SyncStatus` gains `processing`. ConnectedService and the sync defaults are AppPreferences document fields (§3.8), not a schema stage. Built in #628; `RideSchemaMigrationTests` and `RouteSchemaMigrationTests` open an older store with the new columns nil, and `AppPreferencesTests` decodes a document without the new keys |
| 1.3.1 (Phase 2 — #630) | Add `Ride.isSyncOwed: Bool = false` at the declaration, so inferred lightweight migration gives older rides false (#186): none has a sync record. `RideSyncRecord.remoteUploadId` is a field of the JSON column, optional, and needs no stage. `RideSchemaMigrationTests` covers it |
| 1.3.2 (#706) | Add `Route.startLatitude` and `Route.startLongitude`, optional, so inferred lightweight migration adds them as nil. `backfillRouteStarts`, run by S19 and S05.2, decodes each older route's polyline once to fill them in. `RouteSchemaMigrationTests` covers it |
| 1.3.3 (#831) | Add `Ride.isIndoor: Bool?`, optional, so inferred lightweight migration adds it as nil (#186 doesn't apply). `IndoorRide.backfill` reads each older ride's track once at launch to fill it in. `RideSchemaMigrationTests` covers it |
| 2.0 (Phase 3 — Power) | Add TrackPointMO.powerWatts column; add Ride.powerAverageWatts |

Key rules:
- **Any non-optional attribute added to a SwiftData `@Model` needs a declaration-site default** (`= 0`, not just an `init` assignment). SwiftData takes the attribute's store-level default from the declaration, and inferred lightweight migration can't backfill a mandatory attribute that has none — it fails the entire store load, crashing at launch for anyone with an older store (#186). Optional attributes are exempt. `RideSchemaMigrationTests` guards it for `Ride`
- Never rename SwiftData properties without a SchemaMigrationPlan stage
- AppPreferences **and RiderProfile** are outside the SwiftData schema (§3.6, §3.5), but **adding a field is only free because they have a hand-written `init(from:)`**. The synthesised `Decodable` does *not* fall back to a property's default when its key is absent — it throws `keyNotFound`, `.fileStorage` swallows that and hands back a default-constructed value, and the rider silently loses every *other* preference in the document. #67 found this the first time a second field was added. Every field is decoded with `decodeIfPresent` and an explicit default; new fields must follow. Renaming or removing one still needs a shim on top of that
- CoreData TrackPoint changes require a NSMigrationManager mapping model
- ExternalService and SensorRole enum cases can be added without migration

```swift
enum CyclometerMigrationPlan: SchemaMigrationPlan {
    static var schemas: [VersionedSchema.Type] = [CyclometerSchemaV1.self]
    static var stages: [MigrationStage] = []
}
```

---

## 10. Test Matrix

| Component | Test Type | Coverage Target |
|---|---|---|
| Karvonen zone calculation | Unit — RiderProfileTests, HeartRateZoneTests | All 5 zone boundaries against §8's worked example; HR below resting; HR above max; non-positive reserve. `bounds` round-trips through `zone(bpm:)` at every range endpoint across the full validated profile sweep, and the ranges are contiguous |
| RiderProfile resolution and validation | Unit — RiderProfileTests | `override ?? health ?? default` per field, resolved independently; both ranges at their edges; `reserveTooSmall`; rejection leaves the profile untouched; clearing to nil always allowed; decode leniency for a missing key, an explicit null and an unrecognised key |
| VehiclePassEvent detection | Unit — VehiclePassDetectionTests | Overtake vs turn-off; 2s minimum tracking; closing speed sign |
| NSBatchInsertRequest flush | Integration — PersistenceTests | 3,600 rows (1 hour); count and rideId linkage verified |
| GPXExporter output | Unit — GPXExporterTests | Schema validation; namespace declarations; absent vs zero fields |
| RideDataBuffer concurrency | Unit — RideDataBufferTests | Concurrent appends; drain ordering; capacity ring behaviour |
| Ride summary aggregates | Unit — RideAggregateTests | Running avg/max; zone duration accumulation; paused interval exclusion |
| SensorSource priority switching | Unit via TCA TestStore | All transitions in priority chain; source badge updates |
| Wheel auto-calibration math | Unit — WheelCalibrationTests | 2% trigger; 10% cap; out-of-range rejection; GPS accuracy gating |
| PairedSensor role lookup | Unit — AppPreferencesTests | Correct sensor per role; nil when role unpaired; combo sensor at two roles |
| ConnectedService Keychain round-trip | Integration — ConnectedServiceTests | Token stored in Keychain; keychainIdentifier retrieves correct token; a rewrite replaces; missing item reads nil; `AfterFirstUnlockThisDeviceOnly` |
| Strava sign-in and refresh | Unit — StravaSessionTests | Ten concurrent `accessToken()` calls refresh once and store the rotated token; a refused refresh (400/401) marks disconnected; a record without its Keychain item is disconnected with no network call; connect saves tokens before the record; disconnect removes item, record and caches even when the revoke fails (#626) |
| Strava cache clearing | Integration — StravaCachePersistenceTests | Disconnect deletes cached Strava routes and clears ride segment efforts; library routes, rides and their sync records stay. Expiry at seven days deletes a Strava route and clears a ride's efforts, and leaves a younger item. A refetched Strava route keeps its derived id, and a ride that followed it links to it again. A list read to its end deletes the Strava routes it didn't return; a 404 deletes one; `fetchRoutes` and the map thumbnail backfill skip Strava rows (#634) |
| RideWeatherSample recording and storage | Unit — RideWeatherRecordingTests | Checkpoint, resume and finish keep the samples; none stored reads back empty; a non-finite reading is never recorded |
| RideSyncRecord encoding/decoding | Unit — RideSyncTests | Round-trips through JSON; correct status transitions; remoteActivityId stored on success |

---

## 11. Open Questions Resolution Log

| # | Question | Status |
|---|---|---|
| OQDM1 | Route should be a first-class entity referenced by Ride | Partly resolved (M8). `Route` §3.10 is a first-class entity in MVP, and Ride references it by `routeId` + the denormalized `routeName` snapshot. The `Ride.route: Route?` relationship is superseded rather than deferred: a FK by id matches TrackPoint and VehiclePassEvent, and it survives the route being deleted, which is what lets a past ride still show what it rode |
| OQDM2 | Why store speedSourceAtEnd? | Resolved — removed. Active source is recorded per TrackPoint in speedSourceRaw; derivable from last TrackPoint |
| OQDM3 | Is RadarVehicle persisted? | Resolved — yes. Embedded as JSON-encoded Data in RadarEvent via @Attribute(.externalStorage) |
| OQDM4 | VehiclePassEvent should be persisted | Resolved — it is. Full @Model with initializer |
| OQDM5 | Why is the entity called UserProfile? | Resolved — split into RiderProfile (physiology) and AppPreferences (preferences, sensors, services). #96 kept them separate documents and narrowed RiderProfile to HR overrides: the rest of "physiology" (resting HR, date of birth) is HealthKit's, not the app's |
| OQDM6 | Sensor storage limited to fixed fields | Resolved. One `PairedSensor` record per sensor, with `role: SensorRole`, replaces the fixed fields. Since #67 it is a nested `Codable` value in the AppPreferences document, not a `@Model`, and since 2026-08-14 there is one record per role, enforced by S11's replace prompt (§3.7). The original answer, a `@Model` holding any number of sensors of any role, is superseded |
| OQDM7 | Connected services list is fixed | Resolved. One `ConnectedService` record per service, with `serviceType: ExternalService`; new services add an enum case. Where it is stored was reopened when #69 took AppPreferences out of SwiftData, and Strava settled it: a `Codable` value in the AppPreferences document, built in #628 (§1, §3.8) |
| OQDM8 | What is mapOrientation for? | Resolved — it is real. PRD section 8.6 specifies heading-up vs north-up as a user-toggleable setting; stored in AppPreferences to persist across sessions. Landed at #199, governing the full-screen map sheet only; the W8 widget is always heading-up |
| OQDM9 | Store bike information | Deferred to Phase 2, shape recorded in §3.9. A rider owns several bikes; each bike owns its speed/cadence/radar/power sensors and maps to a Strava gear id. Wheel circumference lives on the speed sensor, not on the bike and not on a wheelset entity — a CSC speed sensor reads one wheel at a time, on the hub or from a chainstay with a spoke magnet (research: PRD §8.9.1). Heart rate stays rider-scoped. Ride gains `bike` + a `bikeName` snapshot so history always names the bike ridden |
| OQDM10 | Capture weather conditions for a ride | Resolved. A list of `RideWeatherSample`s stored as JSON on Ride, one per forecast fetched during the ride (#151). Fields: observation time, temperature, humidity, wind speed, wind direction, condition |
| OQDM11 | A ride on a Strava route stores the route's name (`Ride.routeName`, and the default ride title) | Open. The name comes from Strava, so it may be Strava data that can't outlive the seven-day cache. The reading here: the title is the rider's, accepted or edited in S10 and uploaded as their own, and `routeName` is part of the ride Cyclometer recorded. Confirm in Strava's app review (#288, PRD OQ-S6); if Strava disagrees, a Strava route's `routeName` is cleared with the route |

---

*Cyclometer Data Model Spec v1.5 · 2026-09-17*
