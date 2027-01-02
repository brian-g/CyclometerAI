import ComposableArchitecture
import Foundation
import os

// Stream live: Console.app / Xcode console, filter subsystem "xyz.acmeapps.ride".
private let logger = Logger.cyclometer(.recording)

/// Tells a ride on a trainer from one that went somewhere, for Strava's `trainer` flag (PRD §8.12)
/// and S14's row, which shows an icon instead of a map (#831).
/// The wheel sensor covered ground and GPS stayed put.
enum IndoorRide {
    /// Below this the wheel says too little: a bike rolled around a garage is not a trainer ride.
    static let minimumWheelMeters: Double = 500
    /// How far apart GPS can put a rider who isn't moving, corner to corner. Seven trainer rides
    /// spread 0 to 19 m. Smaller than a 250 m velodrome, which spans over 100 m.
    static let maximumSpreadMeters: Double = 75

    /// Without a wheel sensor a ride is never indoor: GPS alone can't tell a trainer from standing
    /// still. Positions `GPSFixFilter` held back don't count, nor one too vague to show a move of
    /// `maximumSpreadMeters` (Precise Location off).
    static func isIndoor(_ points: [TrackPointDTO]) -> Bool {
        func isUsable(_ point: TrackPointDTO) -> Bool {
            point.isPositionTrusted && point.horizontalAccuracyMeters <= maximumSpreadMeters
        }
        // Only the wheel's ground between the first and last usable positions: a ride whose GPS
        // stopped after the start went somewhere, and nothing here says where.
        guard let first = points.firstIndex(where: isUsable), let last = points.lastIndex(where: isUsable)
        else { return false }
        // One point per second, so its speed is the metres covered in it.
        let wheelMeters = points[first...last].reduce(0) { $1.speedSource == .bleWheel ? $0 + ($1.speedMPS ?? 0) : $0 }
        guard wheelMeters >= minimumWheelMeters else { return false }

        let trusted = points.filter(isUsable)
        guard let south = trusted.map(\.latitude).min(), let north = trusted.map(\.latitude).max(),
              let west = trusted.map(\.longitude).min(), let east = trusted.map(\.longitude).max()
        else { return false }
        return RouteGeometry.distanceMeters([
            RouteCoordinate(latitude: south, longitude: west),
            RouteCoordinate(latitude: north, longitude: east),
        ]) <= maximumSpreadMeters
    }
}

extension IndoorRide {
    /// Checks every finished ride not checked yet, newest first, stores the answer on the ride and
    /// returns how many were indoor. Runs after a Finish and at launch, where it also covers the
    /// rides from before #831.
    ///
    /// The first failed read or write ends the batch and leaves the rest to the next launch. Two
    /// runs at once both store the same answers, so they aren't serialised.
    @discardableResult
    static func backfill() async -> Int {
        @Dependency(\.persistenceClient) var persistenceClient
        let rideIds: [UUID]
        do {
            rideIds = try await persistenceClient.fetchRideIdsMissingIndoorCheck()
        } catch {
            return 0 // Logged inside RidePersistenceActor.
        }
        var indoorCount = 0
        for rideId in rideIds {
            do {
                let isIndoor = Self.isIndoor(try await persistenceClient.fetchTrackPoints(rideId))
                try await persistenceClient.saveRideIsIndoor(rideId, isIndoor)
                if isIndoor { indoorCount += 1 }
            } catch PersistenceError.rideNotFound {
                logger.notice("ride \(rideId, privacy: .public) was deleted during its indoor check")
            } catch {
                logger.error("indoor check for ride \(rideId, privacy: .public) not stored: \(error.localizedDescription, privacy: .public) — retried next launch")
                break
            }
        }
        return indoorCount
    }
}
