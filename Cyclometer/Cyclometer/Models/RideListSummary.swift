import Foundation

/// `Sendable` read of a completed `Ride` for the Rides tab list (#247) — name, date, distance
/// and duration, the same granularity `RouteSummary` gives S19's list — and for `RideEntity`,
/// which adds the stats below (#818).
/// No map thumbnail: S14 reads each visible row's through `fetchRideMapThumbnail` (#248),
/// so a reload doesn't pull every ride's images off disk, and `RideEntity` reads its own (#819).
/// No heart rate or calories: Siri may share those only behind an unlock (#823). S15 reads its
/// own stats (`RideStats`).
struct RideListSummary: Sendable, Equatable, Identifiable {
    var id: UUID
    var title: String
    var startedAt: Date
    var distanceMeters: Double
    var durationSeconds: TimeInterval
    /// Where the ride's Strava upload stands, nil when it was never sent (#632): whether S14
    /// offers its Sync swipe.
    var stravaSyncStatus: SyncStatus? = nil
    /// A trainer ride: S14 shows an icon instead of its map (#831). False until
    /// `IndoorRide.backfill` has checked the ride.
    var isIndoor: Bool = false

    // MARK: - For `RideEntity` (#818). Nil is "not recorded", never 0.

    /// Nil for a ride with no altitude, and until `RideFinishStats.backfill` has stored them.
    var ascentMeters: Double? = nil
    var descentMeters: Double? = nil
    /// Nil for a ride with no moving second, as S15 leaves its speed out.
    var averageSpeedMPS: Double? = nil
    /// Nil too when no reading was good enough to be a max (`MaxSpeedGate`), as S15 dashes it.
    var maxSpeedMPS: Double? = nil
    /// Nil with no cadence sensor.
    var averageCadenceRPM: Int? = nil
    var maxCadenceRPM: Int? = nil
    /// Nil with no radar.
    var vehiclePassCount: Int? = nil
    /// The library route the ride followed. Nil for a free ride, and for a Strava route, whose
    /// name may be Strava's data (PRD OQ-S6).
    var routeName: String? = nil
}

extension RideListSummary {
    /// The same ride as an S20 Previous Rides row holds it, to seed S15 when the row is
    /// tapped (#426).
    init(_ ride: RouteRideSummary) {
        self.init(id: ride.rideId, title: ride.title, startedAt: ride.startedAt,
                  distanceMeters: ride.distanceMeters, durationSeconds: ride.durationSeconds)
    }
}

/// A ride's stored map thumbnail, both appearances (#177): PNGs rendered once after the ride
/// ended.
struct RideMapThumbnailData: Sendable, Equatable {
    var light: Data
    var dark: Data
}
