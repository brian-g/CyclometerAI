import ComposableArchitecture
import Foundation
import os

// Stream live: Console.app / Xcode console, filter subsystem "xyz.acmeapps.ride".
private let logger = Logger.cyclometer(.recording)

/// A confirmed Finish, as `ActiveRideFeature` hands it to `AppFeature` (#725): everything the
/// ride-end save needs once the ride itself is gone.
///
/// The save runs as `AppFeature`'s effect, not the ride's. `AppFeature` tears the ride down on
/// the same action that starts it, and `ifLet` cancels a torn-down child's effects. A save of
/// the ride's own lived only on the order in which that cancel and the effect's start happened.
/// `AppFeature` announces the save's answer as `.rideFinalized`, which S10, S14 and S10's close
/// wait on.
struct RideEnd: Equatable, Sendable {
    let rideId: UUID
    let endedAt: Date
    /// The ride's totals at the finish (`makeRideSummaryUpdate`), less its finish stats.
    let summary: RideSummaryUpdate
    /// What the finish stats are worked out from, nil when the live ride didn't cover all of
    /// it: `RideFinishStats.backfill` stores them after the finalize instead (#460).
    let finishInputs: FinishInputs?

    /// `RideFinishStats.init(elevation:…)`'s arguments, worked out inside the save rather than
    /// on the main actor at the Finish.
    struct FinishInputs: Equatable, Sendable {
        let elevation: ElevationTracker
        let calorieTrack: [TrackPointDTO]
        let calories: [CaloriePoint]
        let elapsedSeconds: Int
        let movingSeconds: Int
        let distanceMeters: Double
        let rider: RideEnergy.Rider?

        var stats: RideFinishStats {
            RideFinishStats(elevation: elevation, calorieTrack: calorieTrack, calories: calories,
                            elapsedSeconds: elapsedSeconds, movingSeconds: movingSeconds,
                            distanceMeters: distanceMeters, rider: rider)
        }
    }

    /// The ride-end save: flush, GPX export, `finalizeRide`, then the finish-stats backfill.
    /// True once `finalizeRide` has landed; false if it failed, which leaves the ride for the
    /// next launch to close out (#188).
    ///
    /// Sequential, not merged: GPXExporter reads track points back from persistence, so the
    /// flush must land first; the final SwiftData write includes whatever URL export produced,
    /// so it must come last. A failed export degrades to a nil gpxFileURL rather than leaving
    /// the ride stuck out of `.ended`.
    static func save(_ end: RideEnd) async -> Bool {
        @Dependency(\.rideDataBuffer) var rideDataBuffer
        @Dependency(\.persistenceClient) var persistenceClient
        @Dependency(\.rideEndIntentClient) var rideEndIntentClient
        let rideId = end.rideId
        let endedAt = end.endedAt
        let finalSummary = end.summary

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
            export.ride.title = await titleForExport(rideId, export, persistenceClient: persistenceClient)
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
        summary.finish = end.finishInputs?.stats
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
            return false
        }

        // The finish stats (#460): a ride whose live state didn't cover all of it
        // was just left owed them, and a launch that resumed this ride skipped the
        // launch backfill. Not the Apple Health workout: S10's Sync To decides
        // that, and closing it writes it (#631). The map thumbnail (#177) is
        // captured by the Rides tab on `AppFeature`'s `.rideFinalized` (#248).
        await RideFinishStats.backfill()
        return true
    }

    /// Lets go of what the ride held: its sensors, location, the audio engine and its Live
    /// Activity. Speed and cadence are started by their child features, but end here with the
    /// others: left connected, a sleeping sensor sets off the reconnect ladder in the background
    /// (#417). The paired assignments survive, so the next ride's scan reconnects them.
    static func releaseDevices() async {
        @Dependency(\.bleHRClient) var bleHRClient
        @Dependency(\.variaRadarClient) var variaRadarClient
        @Dependency(\.bleCSCClient) var bleCSCClient
        @Dependency(\.locationClient) var locationClient
        @Dependency(\.audioClient) var audioClient
        @Dependency(\.liveActivityClient) var liveActivityClient
        async let hr: Void = bleHRClient.disconnect()
        async let radar: Void = variaRadarClient.disconnect()
        async let csc: Void = bleCSCClient.disconnect()
        async let loc: Void = locationClient.stopUpdates()
        // Or the engine holds the app awake in the background (`AudioClient.stop`).
        async let audio: Void = audioClient.stop()
        // The ride's Live Activity (#308).
        async let activity: Void = liveActivityClient.end()
        _ = await (hr, radar, csc, loc, audio, activity)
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
