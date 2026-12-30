import Foundation

/// A single timestamped heart-rate reading (bpm), for W4's watermark and trend and the Heart Rate
/// sheet's chart (#145).
struct HeartRateSample: Equatable, Sendable {
    let time: Date
    let bpm: Int
}

/// Which way heart rate is heading: W4's ▲/▼ (#145).
extension Trend {
    static let heartRateRecentSeconds: TimeInterval = 10
    static let heartRateBaselineSeconds: TimeInterval = 30
    /// The smallest change of mean that counts. Below it, a strap's beat-to-beat wander would
    /// flicker the arrow.
    static let heartRateThresholdBPM = 3.0

    /// The last `heartRateRecentSeconds` of readings against the
    /// `heartRateRecentSeconds…heartRateBaselineSeconds` before them, counted back from the newest
    /// reading rather than the clock, so it needs no `now`. Means, not the newest reading alone, so
    /// one noisy beat doesn't flip the arrow. A window with no reading — a sparse Apple Watch, or a
    /// ride a few seconds old — is steady: no evidence of a change.
    init(_ samples: [HeartRateSample]) {
        guard let newest = samples.last?.time else { self = .steady; return }
        // Back from the newest and stopping at the baseline's far end: the samples run to an hour, and
        // W4 asks on every redraw.
        var recentSum = 0, recentCount = 0, baselineSum = 0, baselineCount = 0
        for sample in samples.reversed() {
            let age = newest.timeIntervalSince(sample.time)
            guard age < Self.heartRateBaselineSeconds else { break }
            // Newer than the newest: the wall clock stepped back since.
            guard age >= 0 else { continue }
            if age < Self.heartRateRecentSeconds {
                recentSum += sample.bpm
                recentCount += 1
            } else {
                baselineSum += sample.bpm
                baselineCount += 1
            }
        }
        guard recentCount > 0, baselineCount > 0 else { self = .steady; return }
        let recent = Double(recentSum) / Double(recentCount)
        let baseline = Double(baselineSum) / Double(baselineCount)
        let change = recent - baseline
        self = change >= Self.heartRateThresholdBPM ? .up : change <= -Self.heartRateThresholdBPM ? .down : .steady
    }
}
