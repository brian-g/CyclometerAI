import Foundation
import Testing
@testable import Cyclometer

@Suite("ZoneWatermarkScale")
struct ZoneWatermarkScaleTests {

    @Test("Zone 1 is as tall as an average middle zone; the top is the caller's (#766)")
    func floorFromMiddleZones() {
        // Z2–Z4 span 100–130: 10 each, so the floor is 90.
        #expect(ZoneWatermarkScale.domain(zoneStarts: [100, 110, 115, 130], top: 200) == 90...200)
    }

    @Test("W4 on the default profile draws five equal bands, resting 60 and max 190 (#766)")
    func defaultHeartRateBands() {
        let zoneBounds = HeartRateZone.allCases.map { RiderProfile().bounds(for: $0) }
        let domain = zoneBounds.watermarkDomain
        // Karvonen zones 2–4 are 10% of the 130 bpm reserve each: Z2 starts at 138, so Z1 from 125.
        #expect(domain == 125...190)
        let edges = [domain.lowerBound] + zoneBounds.dropFirst().map { Double($0.lowerBound) } + [domain.upperBound]
        let heights = zip(edges, edges.dropFirst()).map { $1 - $0 }
        #expect(heights == Array(repeating: 13, count: 5))
    }

    @Test("The scale always rises and never drops below 0", arguments: [
        ([61.0, 62, 63, 149], 150.0),   // the tightest cadence zones S12 allows
        ([5.0, 50, 100, 140], 150.0),   // a floor that would go negative
        ([100.0, 100, 100, 100], 100.0), // no width at all
        ([Double](), 150.0),             // no zones
        ([150.0, 123, 132, 141], 150.0), // HR Z1 ceiling pinned at 149, then max HR lowered to 150
    ])
    func alwaysRises(zoneStarts: [Double], top: Double) {
        let domain = ZoneWatermarkScale.domain(zoneStarts: zoneStarts, top: top)
        #expect(domain.lowerBound >= 0)
        #expect(domain.upperBound > domain.lowerBound)
        if let lowest = zoneStarts.min() { #expect(domain.lowerBound < lowest) }
    }

    @Test("Off-scale readings are drawn at the edge, keeping their time and run (#766)")
    func pinning() {
        let t = Date(timeIntervalSince1970: 0)
        let points = [
            WatermarkPoint(time: t, value: 0, run: 0),                             // coasting
            WatermarkPoint(time: t.addingTimeInterval(60), value: 90, run: 1),     // on the scale
            WatermarkPoint(time: t.addingTimeInterval(120), value: 170, run: 1),   // a sprint
        ]
        #expect(points.pinned(to: 56...150) == [
            WatermarkPoint(time: t, value: 56, run: 0),
            WatermarkPoint(time: t.addingTimeInterval(60), value: 90, run: 1),
            WatermarkPoint(time: t.addingTimeInterval(120), value: 150, run: 1),
        ])
    }
}
