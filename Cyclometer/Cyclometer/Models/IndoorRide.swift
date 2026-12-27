import Foundation

/// Tells a ride on a trainer from one that went somewhere, for Strava's `trainer` flag (PRD §8.12).
/// The wheel sensor covered ground and GPS stayed put.
enum IndoorRide {
    /// Below this the wheel says too little: a bike rolled around a garage is not a trainer ride.
    static let minimumWheelMeters: Double = 500
    /// How far apart GPS can put a rider who isn't moving, corner to corner. Seven trainer rides
    /// spread 0 to 19 m. Smaller than a 250 m velodrome, which spans over 100 m.
    static let maximumSpreadMeters: Double = 75

    /// Without a wheel sensor a ride is never indoor: GPS alone can't tell a trainer from standing
    /// still. Positions `GPSFixFilter` held back don't count.
    static func isIndoor(_ points: [TrackPointDTO]) -> Bool {
        // One point per second, so its speed is the metres covered in it.
        let wheelMeters = points.reduce(0) { $1.speedSource == .bleWheel ? $0 + ($1.speedMPS ?? 0) : $0 }
        guard wheelMeters >= minimumWheelMeters else { return false }

        let trusted = points.filter(\.isPositionTrusted)
        guard let south = trusted.map(\.latitude).min(), let north = trusted.map(\.latitude).max(),
              let west = trusted.map(\.longitude).min(), let east = trusted.map(\.longitude).max()
        else { return false }
        return RouteGeometry.distanceMeters([
            RouteCoordinate(latitude: south, longitude: west),
            RouteCoordinate(latitude: north, longitude: east),
        ]) <= maximumSpreadMeters
    }
}
