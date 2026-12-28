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
