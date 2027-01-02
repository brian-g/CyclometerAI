import ComposableArchitecture
import Foundation
import SwiftData
import os

// Stream live: Console.app / Xcode console, filter subsystem "xyz.acmeapps.ride".
private let logger = Logger.cyclometer(.persistence)

/// Serializes every SwiftData Ride write behind one long-lived ModelContext, rather
/// than standing up a fresh context per call — the checkpoint path alone fires at
/// least once per 30 elapsed seconds for the entire duration of every ride, and
/// `ModelContext` isn't safe to share across concurrent callers without one.
@ModelActor
actor RidePersistenceActor {
    /// Where exports live now. Captured when the actor is made, as `@Dependency` does, so the
    /// app's client resolves the real `Documents/`; a caller's own override still wins.
    @Dependency(\.gpxDocumentsDirectory) private var documentsDirectory

    /// Takes the whole `RouteReference` rather than a bare id so `routeId` and the
    /// denormalized `routeName` are written together and can never disagree — and so this
    /// actor never has to read the `Route` table, which is what keeps it and
    /// `RoutePersistenceActor` on disjoint tables (#191).
    ///
    /// A failed save is rolled back. S05.1 offers a retry (#344), and without the rollback the
    /// failed insert would still be pending in the context, committed by the retry's save
    /// alongside the new row, and resumed as an empty ride at the next launch.
    func createRide(id: UUID, startedAt: Date, route: RouteReference?) throws {
        do {
            try savingChanges("createRide", id: id, context: modelContext) {
                let ride = Ride(id: id, startedAt: startedAt)
                ride.routeId = route?.id
                ride.routeName = route?.name
                modelContext.insert(ride)
            }
        } catch {
            modelContext.rollback()
            throw error
        }
    }

    /// The 30s checkpoint path — running aggregates only, no endedAt/finalization.
    func updateRideSummary(_ update: RideSummaryUpdate) throws {
        try savingChanges("updateRideSummary", id: update.rideId, context: modelContext) {
            let ride = try fetchRide(id: update.rideId)
            apply(update, to: ride)
        }
    }

    /// Ride-end: aggregates + endedAt + .ended in one fetch/save. Closing out a ride
    /// is logically one atomic write, not the two independent round trips an earlier
    /// version of this actor required to avoid two contexts racing on the same row.
    ///
    /// `healthWorkout` follows the rider's remembered Sync To choice for Apple Health (#631) and
    /// the app's access (`RideHealthWorkout.status`, #793). Always `.none` for a launch close-out
    /// with no ride-end marker (#606): its end is the relaunch, so it is never owed a workout, not
    /// even between two writes.
    func finalizeRide(
        id: UUID, endedAt: Date, summary: RideSummaryUpdate, gpxFileURL: URL?, healthWorkout: HealthWorkoutStatus
    ) throws {
        try savingChanges("finalizeRide", id: id, context: modelContext) {
            let ride = try fetchRide(id: id)
            apply(summary, to: ride)
            ride.endedAt = endedAt
            ride.recordingState = .ended
            ride.gpxFileURL = gpxFileURL
            // Durably over, so its Apple Health workout is owed (#277), deferred while Free (#793)
            // or neither. In the same write, so a kill right after follows it.
            write(healthWorkout, to: ride)
            // The live finish's ascent, descent and energy (#460). Without them — a close-out,
            // or a resume whose saved track hadn't come back — the ride is owed them from its
            // saved track instead (`RideFinishStats.backfill`).
            if let finish = summary.finish {
                write(finish, to: ride)
            } else {
                ride.isFinishStatsOwed = true
            }
        }
    }

    /// S10's rename field (#249), and S15's Edit sheet (#538).
    func renameRide(id: UUID, title: String) throws {
        try savingChanges("renameRide", id: id, context: modelContext) {
            try fetchRide(id: id).title = title
        }
    }

    /// S15's Edit sheet (#538). With `renameRide`, the only writes the rider makes to a
    /// finished ride.
    func updateRideNotes(id: UUID, notes: String) throws {
        try savingChanges("updateRideNotes", id: id, context: modelContext) {
            try fetchRide(id: id).notes = notes
        }
    }

    /// S15's on-device weather paragraph (#651), written once, the first time S15 shows the ride.
    func saveWeatherNarrative(id: UUID, narrative: String) throws {
        try savingChanges("saveWeatherNarrative", id: id, context: modelContext) {
            try fetchRide(id: id).weatherNarrative = narrative
        }
    }

    /// S14's map thumbnail, both appearances in one save (#177). A write of its own rather
    /// than part of `finalizeRide`: rendering needs map tiles from the network, and the ride
    /// must not wait on them to be durably over.
    func saveMapThumbnail(id: UUID, light: Data, dark: Data) throws {
        try savingChanges("saveMapThumbnail", id: id, context: modelContext) {
            let ride = try fetchRide(id: id)
            ride.mapThumbnailLight = light
            ride.mapThumbnailDark = dark
        }
    }

    /// Finished rides still without a map thumbnail, newest first (#177). Filters on
    /// `endedAt != nil` for the enum-predicate reason given on `fetchResumableRide`.
    func rideIdsMissingMapThumbnail() throws -> [UUID] {
        do {
            let descriptor = FetchDescriptor<Ride>(
                predicate: #Predicate { $0.endedAt != nil && $0.mapThumbnailLight == nil },
                sortBy: [SortDescriptor(\.startedAt, order: .reverse)]
            )
            return try modelContext.fetch(descriptor).map(\.id)
        } catch {
            logger.error("rideIdsMissingMapThumbnail failed: \(error.localizedDescription, privacy: .public)")
            throw error
        }
    }

    /// Finished rides not yet checked for being indoor, newest first (#831). Filters on
    /// `endedAt != nil` for the enum-predicate reason given on `fetchResumableRide`.
    func rideIdsMissingIndoorCheck() throws -> [UUID] {
        do {
            let descriptor = FetchDescriptor<Ride>(
                predicate: #Predicate { $0.endedAt != nil && $0.isIndoor == nil },
                sortBy: [SortDescriptor(\.startedAt, order: .reverse)]
            )
            return try modelContext.fetch(descriptor).map(\.id)
        } catch {
            logger.error("rideIdsMissingIndoorCheck failed: \(error.localizedDescription, privacy: .public)")
            throw error
        }
    }

    /// Whether the ride was indoor, worked out from its saved track (#831).
    func saveIsIndoor(id: UUID, isIndoor: Bool) throws {
        try savingChanges("saveIsIndoor", id: id, context: modelContext) {
            try fetchRide(id: id).isIndoor = isIndoor
        }
    }

    /// Finished rides whose Apple Health workout hasn't landed, newest first (#277). Filters on
    /// `endedAt != nil` for the enum-predicate reason given on `fetchResumableRide`.
    func ridesOwedHealthWorkout() throws -> [OwedHealthWorkout] {
        do {
            let descriptor = FetchDescriptor<Ride>(
                predicate: #Predicate { $0.endedAt != nil && $0.isHealthWorkoutOwed },
                sortBy: [SortDescriptor(\.startedAt, order: .reverse)]
            )
            return try modelContext.fetch(descriptor).compactMap { ride in
                ride.endedAt.map { endedAt in
                    OwedHealthWorkout(
                        rideId: ride.id,
                        startedAt: ride.startedAt,
                        endedAt: endedAt,
                        distanceMeters: ride.distanceMeters,
                        movingSeconds: ride.durationSeconds,
                        activeKilocalories: ride.activeKilocalories
                    )
                }
            }
        } catch {
            logger.error("ridesOwedHealthWorkout failed: \(error.localizedDescription, privacy: .public)")
            throw error
        }
    }

    /// Finished rides still owed their finish stats, newest first (#460). Filters on
    /// `endedAt != nil` for the enum-predicate reason given on `fetchResumableRide`.
    func ridesOwedFinishStats() throws -> [OwedFinishStats] {
        do {
            let descriptor = FetchDescriptor<Ride>(
                predicate: #Predicate { $0.endedAt != nil && $0.isFinishStatsOwed },
                sortBy: [SortDescriptor(\.startedAt, order: .reverse)]
            )
            return try modelContext.fetch(descriptor).map {
                OwedFinishStats(
                    rideId: $0.id,
                    startedAt: $0.startedAt,
                    distanceMeters: $0.distanceMeters,
                    movingSeconds: $0.durationSeconds
                )
            }
        } catch {
            logger.error("ridesOwedFinishStats failed: \(error.localizedDescription, privacy: .public)")
            throw error
        }
    }

    /// A ride's finish stats worked out from its saved track (#460).
    func saveFinishStats(id: UUID, stats: RideFinishStats) throws {
        try savingChanges("saveFinishStats", id: id, context: modelContext) {
            write(stats, to: try fetchRide(id: id))
        }
    }

    /// The ride's workout is done with, written or skipped as a duplicate (#277).
    func settleHealthWorkout(id: UUID) throws {
        try savingChanges("settleHealthWorkout", id: id, context: modelContext) {
            write(.none, to: try fetchRide(id: id))
        }
    }

    /// S10's Apple Health row as the rider left it when the sheet closed (#631), or S15's capsule
    /// (#632).
    func setHealthWorkoutStatus(id: UUID, status: HealthWorkoutStatus) throws {
        try savingChanges("setHealthWorkoutStatus", id: id, context: modelContext) {
            write(status, to: try fetchRide(id: id))
        }
    }

    /// How many finished rides wait for the rider to add them to Apple Health (#793).
    func countRidesDeferredHealthWorkout() throws -> Int {
        do {
            return try modelContext.fetchCount(Self.deferredHealthWorkouts)
        } catch {
            logger.error("countRidesDeferredHealthWorkout failed: \(error.localizedDescription, privacy: .public)")
            throw error
        }
    }

    /// Moves every deferred ride to owed in one save (#793), for `RideHealthWorkout.backfill` to
    /// write. A failed save is rolled back, so the rides stay deferred rather than being moved by
    /// whatever saves next.
    func oweDeferredHealthWorkouts() throws {
        do {
            for ride in try modelContext.fetch(Self.deferredHealthWorkouts) { write(.owed, to: ride) }
            try modelContext.save()
        } catch {
            modelContext.rollback()
            logger.error("oweDeferredHealthWorkouts failed: \(error.localizedDescription, privacy: .public)")
            throw error
        }
    }

    /// Filters on `endedAt != nil` for the enum-predicate reason given on `fetchResumableRide`.
    private static var deferredHealthWorkouts: FetchDescriptor<Ride> {
        FetchDescriptor(predicate: #Predicate { $0.endedAt != nil && $0.isHealthWorkoutDeferred })
    }

    /// The only writer of the two columns, so a ride is never both owed and deferred.
    private func write(_ status: HealthWorkoutStatus, to ride: Ride) {
        ride.isHealthWorkoutOwed = status == .owed
        ride.isHealthWorkoutDeferred = status == .deferred
    }

    /// Finished rides' sync records that still have work to do, oldest ride first, so the queue
    /// sends rides in the order they were ridden (#630). Filters on `endedAt != nil` for the
    /// enum-predicate reason given on `fetchResumableRide`.
    func ridesOwedSync() throws -> [OwedSync] {
        do {
            let descriptor = FetchDescriptor<Ride>(
                predicate: #Predicate { $0.endedAt != nil && $0.isSyncOwed },
                sortBy: [SortDescriptor(\.startedAt)]
            )
            return try modelContext.fetch(descriptor).flatMap { ride in
                ride.syncRecords.filter(\.status.isOwed).map { OwedSync(rideId: ride.id, record: $0) }
            }
        } catch {
            logger.error("ridesOwedSync failed: \(error.localizedDescription, privacy: .public)")
            throw error
        }
    }

    /// The ride's record for one service, nil when it has never been sent there (#630). Throws
    /// `rideNotFound` for a deleted ride.
    func syncRecord(id: UUID, service: ExternalService) throws -> RideSyncRecord? {
        try fetchRide(id: id).syncRecord(for: service)
    }

    /// Replaces the ride's record for `record.service`, or adds it, and keeps `isSyncOwed` in step
    /// in the same save (#630). A ride deleted while its upload ran is skipped: there is nothing
    /// left to record against.
    func saveSyncRecord(id: UUID, record: RideSyncRecord) throws {
        guard let ride = try rideRow(id: id) else {
            logger.notice("saveSyncRecord(\(id, privacy: .public)) skipped: the ride is gone")
            return
        }
        try savingChanges("saveSyncRecord", id: id, context: modelContext) {
            var records = ride.syncRecords
            if let index = records.firstIndex(where: { $0.service == record.service }) {
                records[index] = record
            } else {
                records.append(record)
            }
            ride.syncRecords = records
            ride.isSyncOwed = records.contains { $0.status.isOwed }
        }
    }

    /// Removes the ride's record for one service, and keeps `isSyncOwed` in step (#632): the
    /// activity was deleted on Strava, so the ride is as if never sent. A ride that's gone is
    /// skipped.
    func deleteSyncRecord(id: UUID, service: ExternalService) throws {
        guard let ride = try rideRow(id: id) else {
            logger.notice("deleteSyncRecord(\(id, privacy: .public)) skipped: the ride is gone")
            return
        }
        try savingChanges("deleteSyncRecord", id: id, context: modelContext) {
            let records = ride.syncRecords.filter { $0.service != service }
            ride.syncRecords = records
            ride.isSyncOwed = records.contains { $0.status.isOwed }
        }
    }

    /// Finished rides whose Strava record is still under way or failed, newest ride first: S12.1's
    /// Uploads section (#632). The records are a blob a `#Predicate` can't see into, so this narrows
    /// to rides with any record and reads each one's; they're a few hundred bytes, held in the row.
    func ridesWithStravaWork() throws -> [StravaWorkItem] {
        do {
            let descriptor = FetchDescriptor<Ride>(
                predicate: #Predicate { $0.endedAt != nil && $0.syncRecordsData != nil },
                sortBy: [SortDescriptor(\.startedAt, order: .reverse)]
            )
            return try modelContext.fetch(descriptor).compactMap { ride in
                guard let record = ride.syncRecord(for: .strava),
                      record.status.isOwed || record.status == .failed else { return nil }
                return StravaWorkItem(rideId: ride.id, title: ride.title, record: record)
            }
        } catch {
            logger.error("ridesWithStravaWork failed: \(error.localizedDescription, privacy: .public)")
            throw error
        }
    }

    /// Deletes the Strava segment efforts cached on every ride, when Strava is disconnected (PRD
    /// §8.12). The rides' `RideSyncRecord`s stay, so S15 can still link to the activity.
    func clearStravaCaches() throws {
        do {
            let rides = try modelContext.fetch(FetchDescriptor<Ride>(
                predicate: #Predicate { $0.stravaSegmentEffortsData != nil || $0.stravaSegmentsFetchedAt != nil }
            ))
            guard !rides.isEmpty else { return }
            for ride in rides {
                ride.stravaSegmentEffortsData = nil
                ride.stravaSegmentsFetchedAt = nil
            }
            try modelContext.save()
        } catch {
            logger.error("clearStravaCaches failed: \(error.localizedDescription, privacy: .public)")
            throw error
        }
    }

    /// A ride's cached Strava efforts, or nil when never fetched or expired: expired data is
    /// never shown, even before `purgeStravaCaches` runs (PRD §8.12). Nil for an unknown id.
    func fetchStravaSegments(id: UUID, now: Date) throws -> StravaSegmentCache? {
        guard let cache = try rideRow(id: id)?.stravaSegmentCache,
              !StravaSegmentCachePolicy.isExpired(fetchedAt: cache.fetchedAt, now: now) else { return nil }
        return cache
    }

    func saveStravaSegments(id: UUID, cache: StravaSegmentCache) throws {
        try savingChanges("saveStravaSegments", id: id, context: modelContext) {
            try fetchRide(id: id).replaceStravaSegmentCache(with: cache)
        }
    }

    /// Deletes the efforts fetched before `date`: the seven-day sweep (PRD §8.12). The rides and
    /// their `RideSyncRecord`s stay.
    func purgeStravaCaches(fetchedBefore date: Date) throws {
        do {
            let rides = try modelContext.fetch(FetchDescriptor<Ride>(
                predicate: #Predicate { ride in
                    if let fetchedAt = ride.stravaSegmentsFetchedAt { fetchedAt < date } else { false }
                }
            ))
            guard !rides.isEmpty else { return }
            for ride in rides {
                ride.stravaSegmentEffortsData = nil
                ride.stravaSegmentsFetchedAt = nil
            }
            try modelContext.save()
        } catch {
            logger.error("purgeStravaCaches failed: \(error.localizedDescription, privacy: .public)")
            throw error
        }
    }

    /// One ride's stored thumbnail (#248). Nil for a ride without one, and for an unknown
    /// id: a row can outlive its ride by the moment a delete takes, and a missing image is
    /// what the row already shows then.
    func fetchMapThumbnail(id: UUID) throws -> RideMapThumbnailData? {
        do {
            var descriptor = FetchDescriptor<Ride>(predicate: #Predicate { $0.id == id })
            descriptor.fetchLimit = 1
            guard let ride = try modelContext.fetch(descriptor).first,
                  let light = ride.mapThumbnailLight, let dark = ride.mapThumbnailDark
            else { return nil }
            return RideMapThumbnailData(light: light, dark: dark)
        } catch {
            logger.error("fetchMapThumbnail(\(id, privacy: .public)) failed: \(error.localizedDescription, privacy: .public)")
            throw error
        }
    }

    /// Inserts confirmed vehicle-pass events in one batch and one save (#172) —
    /// `VehiclePassDetector` can confirm more than one on the same radar tick.
    /// Plain inserts against the same long-lived context as the Ride writes above;
    /// unlike the checkpoint, this never overwrites an existing row.
    func appendVehiclePassEvents(_ dtos: [VehiclePassEventDTO]) throws {
        guard let firstRideId = dtos.first?.rideId else { return }
        try savingChanges("appendVehiclePassEvents", id: firstRideId, context: modelContext) {
            for dto in dtos {
                modelContext.insert(VehiclePassEvent(
                    rideId: dto.rideId,
                    timestamp: dto.timestamp,
                    latitude: dto.latitude,
                    longitude: dto.longitude,
                    alertLevelAtPass: dto.alertLevelAtPass,
                    riderSpeedKph: dto.riderSpeedKph,
                    estimatedPassSpeedKph: dto.estimatedPassSpeedKph
                ))
            }
        }
    }

    /// The file name of every ride's export, in any state (#346). Names rather than URLs: a
    /// stored URL is absolute, and iOS can move the app's container between launches, so the
    /// path it recorded need not match the folder listing even when it names the same file.
    func gpxFileNames() throws -> Set<String> {
        do {
            var descriptor = FetchDescriptor<Ride>(predicate: #Predicate { $0.gpxFileURL != nil })
            descriptor.propertiesToFetch = [\.gpxFileURL]
            return Set(try modelContext.fetch(descriptor).compactMap { $0.gpxFileURL?.lastPathComponent })
        } catch {
            logger.error("gpxFileNames failed: \(error.localizedDescription, privacy: .public)")
            throw error
        }
    }

    /// Deletes this ride's exported file, if it has one (#261). A no-op for a ride whose export
    /// failed, one that was never finalized, and one already gone: a delete can race its own list
    /// refresh, and a ride that no longer exists owns no file.
    ///
    /// Called before `deleteRide` below, not from it, so the row stays alive until everything it
    /// owns is gone. See `PersistenceClient.live`'s `deleteRide` for why that ordering is the
    /// point. On this actor, not beside it, so it can't interleave with `replaceGPXFile`.
    func removeGPXFile(id: UUID) throws {
        guard let fileURL = try rideRow(id: id).flatMap(exportURL(for:)) else { return }
        do {
            try FileManager.default.removeItem(at: fileURL)
        } catch CocoaError.fileNoSuchFile {
            // Already gone — the rider may have deleted it from Files themselves. Noted, not
            // silent: a resolver miss looked exactly like this and hid #546.
            logger.notice("removeGPXFile(\(id, privacy: .public)): no \(fileURL.lastPathComponent, privacy: .public) in Documents/Rides")
        } catch {
            logger.error("removeGPXFile(\(id, privacy: .public)) failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Replaces this ride's exported file in place, where `exportURL(for:)` finds it (#286, #546). A no-op
    /// when there is nothing to replace: no row, no export, or a file the rider deleted from
    /// Files, which a rename shouldn't bring back.
    ///
    /// Checked and written in one synchronous step on this actor, so a delete can't remove the
    /// file between the check and the write — an atomic write creates a missing file, and that
    /// would leave the orphan #261 removed. `.atomic` writes a temporary file and swaps it in,
    /// so a failed write leaves the previous file untouched.
    func replaceGPXFile(id: UUID, contents: Data) throws {
        guard let fileURL = try rideRow(id: id).flatMap(exportURL(for:)) else { return }
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            // Noted, not silent: a resolver miss looked exactly like this and hid #546.
            logger.notice("replaceGPXFile(\(id, privacy: .public)): no \(fileURL.lastPathComponent, privacy: .public) in Documents/Rides")
            return
        }
        do {
            try contents.write(to: fileURL, options: .atomic)
        } catch {
            logger.error("replaceGPXFile(\(id, privacy: .public)) failed: \(error.localizedDescription, privacy: .public)")
            throw error
        }
    }

    /// Removes a ride and the `VehiclePassEvent` rows keyed to it, in one save (#261).
    /// The CoreData `TrackPoint` rows are the caller's to delete — they live in the other
    /// stack — as is the GPX file.
    ///
    /// No-op when the ride is already gone, mirroring `deleteRoute`: deleting something
    /// twice is not a failure, and the swipe action can race its own list refresh.
    func deleteRide(id: UUID) throws {
        guard let ride = try rideRow(id: id) else { return }
        try savingChanges("deleteRide", id: id, context: modelContext) {
            // No `@Relationship` to cascade down (see `Ride`'s Relationships section):
            // these rows are keyed by a plain `rideId`, so deleting them is this method's
            // own job. Missing it is what left the events of every deleted ride behind.
            let events = try modelContext.fetch(
                FetchDescriptor<VehiclePassEvent>(predicate: #Predicate { $0.rideId == id })
            )
            for event in events { modelContext.delete(event) }
            modelContext.delete(ride)
        }
    }

    /// Read path for `GPXExporter` (#173) — the rest of this actor is write-only by
    /// design (#171), but GPX export needs the ride's title/startedAt for
    /// `<metadata>`/`<trk><name>`.
    func fetchRideExportMetadata(id: UUID) throws -> RideExportMetadata {
        let ride = try fetchRide(id: id)
        return RideExportMetadata(title: ride.title, startedAt: ride.startedAt, routeName: ride.routeName, notes: ride.notes)
    }

    /// Read path for S15's Stats section (#251) and its metric sections (#536).
    func fetchRideStats(id: UUID) throws -> RideStats {
        let ride = try fetchRide(id: id)
        return RideStats(
            averageSpeedMPS: ride.averageSpeedMPS,
            maxSpeedMPS: ride.maxSpeedMPS,
            averageCadenceRPM: ride.averageCadenceRPM,
            maxCadenceRPM: ride.maxCadenceRPM,
            vehiclePassCount: ride.vehiclePassCount,
            routeId: ride.routeId,
            routeName: ride.routeName,
            averageHeartRateBPM: ride.averageHeartRateBPM,
            maxHeartRateBPM: ride.maxHeartRateBPM,
            ascentMeters: ride.ascentMeters,
            descentMeters: ride.descentMeters,
            activeKilocalories: ride.activeKilocalories,
            calorieSeries: ride.calorieSeries,
            isFinishStatsOwed: ride.isFinishStatsOwed,
            movingSeconds: ride.speedSampleCount,
            cadenceSecondsByRPM: ride.cadenceSecondsByRPM,
            cadenceCoastingSeconds: ride.cadenceCoastingSeconds,
            title: ride.title,
            endedAt: ride.endedAt,
            notes: ride.notes,
            // Only a file still there: the rider can delete it from Files, as `replaceGPXFile`
            // allows for, and S15 must not offer to share a file that is gone.
            gpxFileURL: exportURL(for: ride).flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil },
            pauses: ride.pauses,
            weather: ride.weather,
            weatherNarrative: ride.weatherNarrative,
            stravaRecord: ride.syncRecord(for: .strava),
            isHealthWorkoutOwed: ride.isHealthWorkoutOwed
        )
    }

    /// Read path for app-relaunch resume (#175). Ordinarily at most one non-ended
    /// Ride exists at a time, so `fetchLimit = 1` alone would suffice — the
    /// `startedAt` descending sort is a deliberate second line of defense against
    /// the one known way that invariant can transiently break: `AppFeature`
    /// starting a brand-new ride while this fetch is still in flight leaves two
    /// non-ended rows until the orphaned one is closed out (`AppFeature.swift`'s
    /// `resumableRideFetched` handler). Picking the most recent by `startedAt`
    /// is what makes this method itself still return the *newer* ride rather
    /// than an arbitrary one for the brief window that can occur in.
    /// Filters on `endedAt == nil` rather than `recordingState != .ended`: SwiftData's
    /// #Predicate can't compare a RawRepresentable-backed enum property (same fault
    /// AppView.swift works around) — but every write path here only ever sets
    /// `.ended` in the same call that sets `endedAt` (finalizeRide), so the two
    /// fields are always in lockstep and `endedAt == nil` is an exact, enum-free proxy.
    func fetchResumableRide() throws -> RideSummaryUpdate? {
        do {
            var descriptor = FetchDescriptor<Ride>(
                predicate: #Predicate { $0.endedAt == nil },
                sortBy: [SortDescriptor(\.startedAt, order: .reverse)]
            )
            descriptor.fetchLimit = 1
            guard let ride = try modelContext.fetch(descriptor).first else { return nil }
            var summary = ride.summarySnapshot
            // A pass's `VehiclePassEvent` is saved the moment it's confirmed, but the ride's
            // count only at the next checkpoint, so a kill in between leaves the stored count
            // behind its events (#298). The events are the record; resume from whichever is
            // higher, keeping nil for a ride with neither — "no radar" (#285).
            let rideId = ride.id
            let eventCount = try modelContext.fetchCount(
                FetchDescriptor<VehiclePassEvent>(predicate: #Predicate { $0.rideId == rideId })
            )
            if summary.vehiclePassCount != nil || eventCount > 0 {
                summary.vehiclePassCount = max(summary.vehiclePassCount ?? 0, eventCount)
            }
            return summary
        } catch {
            logger.error("fetchResumableRide failed: \(error.localizedDescription, privacy: .public)")
            throw error
        }
    }

    /// Read path for S20's Previous Rides (#195) — completed rides that were ridden on
    /// this route, newest first.
    ///
    /// Filters on `endedAt != nil` rather than `recordingState == .ended` for the reason
    /// spelled out on `fetchResumableRide` above: a `#Predicate` comparing a
    /// RawRepresentable-backed enum property against a captured value compiles and then
    /// faults at fetch time. The two fields move in lockstep, so this is an exact,
    /// enum-free proxy for "finished".
    ///
    /// A route that has since been deleted still matches its past rides here — the id is
    /// left dangling deliberately (#191) — but nothing asks for a deleted route's id, so
    /// that costs nothing.
    func fetchRides(routeId: UUID) throws -> [RouteRideSummary] {
        do {
            let descriptor = FetchDescriptor<Ride>(
                predicate: #Predicate { $0.routeId == routeId && $0.endedAt != nil },
                sortBy: [SortDescriptor(\.startedAt, order: .reverse)]
            )
            return try modelContext.fetch(descriptor).map {
                RouteRideSummary(
                    rideId: $0.id,
                    title: $0.title,
                    startedAt: $0.startedAt,
                    endedAt: $0.endedAt,
                    durationSeconds: $0.durationSeconds,
                    distanceMeters: $0.distanceMeters,
                    weather: $0.weather
                )
            }
        } catch {
            logger.error("fetchRides(route) failed: \(error.localizedDescription, privacy: .public)")
            throw error
        }
    }

    /// Read path for the Rides tab (#247) — every finished ride, newest first.
    ///
    /// Filters on `endedAt != nil` rather than `recordingState == .ended` for the same
    /// SwiftData `#Predicate`-on-enum limitation documented on `fetchResumableRide` and
    /// `fetchRides(routeId:)` above.
    func fetchRides() throws -> [RideListSummary] {
        do {
            let descriptor = FetchDescriptor<Ride>(
                predicate: #Predicate { $0.endedAt != nil },
                sortBy: [SortDescriptor(\.startedAt, order: .reverse)]
            )
            return try modelContext.fetch(descriptor).map(Self.listSummary)
        } catch {
            logger.error("fetchRides failed: \(error.localizedDescription, privacy: .public)")
            throw error
        }
    }

    /// One finished ride as S14 lists it, or nil when the id is unknown or the ride is still in
    /// progress: what a Spotlight result opens, and what the index reads before it writes (#529).
    func fetchRideSummary(id: UUID) throws -> RideListSummary? {
        do {
            var descriptor = FetchDescriptor<Ride>(
                predicate: #Predicate { $0.id == id && $0.endedAt != nil }
            )
            descriptor.fetchLimit = 1
            return try modelContext.fetch(descriptor).first.map(Self.listSummary)
        } catch {
            logger.error("fetchRideSummary failed: \(error.localizedDescription, privacy: .public)")
            throw error
        }
    }

    private static func listSummary(_ ride: Ride) -> RideListSummary {
        // With no moving second the stored average is a 0 nobody rode (`RideStats.averageSpeed`).
        let hasSpeed = ride.speedSampleCount > 0
        let isOnStravaRoute = ride.routeId.map(StravaConfig.isRouteUUID) ?? false
        return RideListSummary(
            id: ride.id,
            title: ride.title,
            startedAt: ride.startedAt,
            distanceMeters: ride.distanceMeters,
            durationSeconds: ride.durationSeconds,
            stravaSyncStatus: ride.syncRecord(for: .strava)?.status,
            isIndoor: ride.isIndoor ?? false,
            ascentMeters: ride.ascentMeters,
            descentMeters: ride.descentMeters,
            averageSpeedMPS: hasSpeed ? ride.averageSpeedMPS : nil,
            // 0 on a ride that moved, too, when `MaxSpeedGate` refused every reading: S15 dashes it.
            maxSpeedMPS: ride.maxSpeedMPS > 0 ? ride.maxSpeedMPS : nil,
            averageCadenceRPM: ride.averageCadenceRPM,
            maxCadenceRPM: ride.maxCadenceRPM,
            vehiclePassCount: ride.vehiclePassCount,
            routeName: isOnStravaRoute || ride.routeName?.isEmpty == true ? nil : ride.routeName
        )
    }

    /// Read path for `GPXExporter` (#173) — one `<wpt>` per event, oldest first.
    func fetchVehiclePassEvents(rideId: UUID) throws -> [VehiclePassEventDTO] {
        let descriptor = FetchDescriptor<VehiclePassEvent>(
            predicate: #Predicate { $0.rideId == rideId },
            sortBy: [SortDescriptor(\.timestamp)]
        )
        return try modelContext.fetch(descriptor).map {
            VehiclePassEventDTO(
                rideId: $0.rideId,
                timestamp: $0.timestamp,
                latitude: $0.latitude,
                longitude: $0.longitude,
                alertLevelAtPass: $0.alertLevelAtPass,
                riderSpeedKph: $0.riderSpeedKph,
                estimatedPassSpeedKph: $0.estimatedPassSpeedKph
            )
        }
    }

    /// Where this ride's export is now, or nil when it has none (#546). Every reader that
    /// touches the file goes through here. `gpxFileURL` is absolute, and iOS moves the app's
    /// container: on an update, a restore, or a reinstall from Xcode, where one device's rides
    /// named nine different containers. So only the stored file name is trusted, and
    /// `Documents/Rides/` comes from now. Rows keep their URL as written; none need migrating.
    private func exportURL(for ride: Ride) -> URL? {
        ride.gpxFileURL.map {
            GPXExporter.ridesDirectory(in: documentsDirectory).appending(component: $0.lastPathComponent)
        }
    }

    /// The row itself for the callers that need the object rather than a DTO, and nil
    /// rather than a throw when it is missing — named apart from `fetchRide(id:)` for the
    /// same reason `RoutePersistenceActor.routeRow` is.
    private func rideRow(id: UUID) throws -> Ride? {
        var descriptor = FetchDescriptor<Ride>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    private func fetchRide(id: UUID) throws -> Ride {
        var descriptor = FetchDescriptor<Ride>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        guard let ride = try modelContext.fetch(descriptor).first else {
            throw PersistenceError.rideNotFound
        }
        return ride
    }

    /// Only overwrites `vehiclePassCount` when the update carries a value. Nil from
    /// `ActiveRideFeature` means no radar has been active this ride (#285), and its
    /// count never goes from a number back to nil, so skipping nil can't hide a
    /// clear — it only keeps a checkpoint from stomping a stored count (#172).
    private func apply(_ update: RideSummaryUpdate, to ride: Ride) {
        ride.recordingState = update.recordingState
        ride.durationSeconds = update.durationSeconds
        ride.distanceMeters = update.distanceMeters
        ride.averageSpeedMPS = update.averageSpeedMPS
        ride.maxSpeedMPS = update.maxSpeedMPS
        ride.averageHeartRateBPM = update.averageHeartRateBPM
        ride.maxHeartRateBPM = update.maxHeartRateBPM
        ride.averageCadenceRPM = update.averageCadenceRPM
        ride.maxCadenceRPM = update.maxCadenceRPM
        if let vehiclePassCount = update.vehiclePassCount {
            ride.vehiclePassCount = vehiclePassCount
        }
        ride.isAutoPaused = update.isAutoPaused
        ride.zeroSpeedSeconds = update.zeroSpeedSeconds
        ride.speedSampleCount = update.speedSampleCount
        ride.hrSampleCount = update.hrSampleCount
        ride.cadenceSampleCount = update.cadenceSampleCount
        ride.cadenceSecondsByRPM = update.cadenceSecondsByRPM
        ride.cadenceCoastingSeconds = update.cadenceCoastingSeconds
        ride.trackSegmentIndex = update.trackSegmentIndex
        ride.pauses = update.pauses
        ride.weather = update.weather
        // `update.route` is deliberately not written: the route is `createRide`'s alone.
        ride.routeProgressMeters = update.routeProgressMeters
        ride.isRouteComplete = update.isRouteComplete
        // `update.finish` is deliberately not written here: only `finalizeRide` stores it (#460).
    }

    private func write(_ stats: RideFinishStats, to ride: Ride) {
        ride.ascentMeters = stats.ascentMeters
        ride.descentMeters = stats.descentMeters
        ride.activeKilocalories = stats.activeKilocalories
        ride.calorieSeries = stats.calorieSeries
        ride.isFinishStatsOwed = false
    }
}
