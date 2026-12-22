import Foundation

/// The y-scale of a dashboard watermark drawn on zone bands: W4 Heart Rate and W5 Cadence (#766).
///
/// Drawn from 0 rpm or from resting heart rate, zone 1 took half the widget or more (cadence's
/// 0–70 rpm of 0–150; Karvonen zone 1 is 60% of the heart-rate reserve), squeezing zones 2–5, where
/// a rider's numbers sit, into thin stripes. The scale now starts where zone 1 is as tall as an
/// average middle zone. The top is the caller's, unchanged. The detail sheets keep their full axes.
enum ZoneWatermarkScale {
    /// Zone 1's height on the scale, in average Z2–Z4 widths.
    static let zone1HeightInMidZones = 1.0

    /// The scale for zones that start at `zoneStarts` (the lower edges of zones 2–5) and run up to
    /// `top`. Never below 0, and always at least 1 high, so no zones the editors allow can invert it.
    /// Read by the lowest and highest start, not the first and last: an HR boundary pinned before
    /// max HR was lowered leaves the starts out of order (`RiderProfile.bounds`), and first-to-last
    /// would then put the floor 1 bpm under the top.
    static func domain(zoneStarts: [Double], top: Double) -> ClosedRange<Double> {
        guard let lowest = zoneStarts.min(), let highest = zoneStarts.max() else { return 0...Swift.max(top, 1) }
        let midWidth = Swift.max((highest - lowest) / Double(Swift.max(zoneStarts.count - 1, 1)), 1)
        let floor = Swift.max(lowest - midWidth * zone1HeightInMidZones, 0)
        return floor...Swift.max(top, floor + 1)
    }
}

extension Array where Element == WatermarkPoint {
    /// The points with each value held inside `domain`: a reading off the scale (coasting at 0 rpm, a
    /// warm-up heart rate below the floor, a sprint above the top) is drawn at its edge, so a dip
    /// still reaches the bottom and the scale never stretches to fit it (#766).
    func pinned(to domain: ClosedRange<Double>) -> [WatermarkPoint] {
        map { WatermarkPoint(time: $0.time, value: Swift.min(Swift.max($0.value, domain.lowerBound), domain.upperBound),
                             run: $0.run) }
    }
}
