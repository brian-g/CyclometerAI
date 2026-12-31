#if DEBUG && targetEnvironment(simulator)
import Foundation

/// Radar frames for the hero ride (#655). The GPX has only when each car passed, so its approach is
/// worked back from that: at a steady closing speed, from the radar's full range to the rider.
enum ReplayRadar {
    static let rangeMetres = 140.0
    static let frameInterval: TimeInterval = 0.25
    /// Under this a car would hang behind the rider for the whole range.
    static let minimumClosingMPS = 4.0

    struct Pass: Equatable, Sendable {
        /// Seconds from the ride's start.
        var offset: TimeInterval
        var closingMPS: Double

        init(offset: TimeInterval, riderSpeedKph: Double, passSpeedKph: Double?) {
            self.offset = offset
            // The recorded estimate is the car's own speed, so the rider's comes off it.
            closingMPS = max(((passSpeedKph ?? riderSpeedKph) - riderSpeedKph) / 3.6, ReplayRadar.minimumClosingMPS)
        }
    }

    /// The cars behind the rider at `offset`. Each keeps its index as its id, so it is one vehicle
    /// from frame to frame.
    static func targets(at offset: TimeInterval, passes: [Pass]) -> [RadarTarget] {
        passes.enumerated().compactMap { index, pass in
            let range = (pass.offset - offset) * pass.closingMPS
            guard (0...rangeMetres).contains(range) else { return nil }
            return RadarTarget(
                id: UUID(uuidString: String(format: "00000000-0000-0000-0000-%012X", index + 1))!,
                relativeVelocityMPS: pass.closingMPS,
                rangeMetres: range,
                threatLevel: pass.closingMPS * 3.6 >= AlertLevel.dangerClosingSpeedKPH ? .danger : .warning
            )
        }
    }
}
#endif
