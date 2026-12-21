import Foundation

/// Decides which radar frames the ride's radar effect sends to the store (#775).
///
/// A Varia sends about 8 alert frames a second whether or not a vehicle is in range, and each
/// one sent runs `.radarTargetsUpdated` through the whole `AppFeature` reducer chain. With the
/// road empty, most of those frames say nothing new, but they can't all be dropped:
/// `VehiclePassDetector.processTick` needs empty frames to finalize a vehicle that has been gone
/// for `disappearanceGracePeriod`.
///
/// - Every frame with a vehicle goes through, so the alert escalates with no added latency and
///   the detector keeps every sample.
/// - The first empty frame after a vehicle goes through, so the alert clears at once.
/// - Later empty frames go through once per `emptyFrameInterval`. That finalizes a pass 2–3 s
///   after the vehicle was last seen rather than ~2.1 s, and nothing the rider sees waits on it.
///
/// The client still delivers, and logs, every frame (#207–#209); only the sends are cut.
struct RadarFrameThrottle {
    /// Must stay well below `VehiclePassDetector.disappearanceGracePeriod`: it is how late, at
    /// most, the frame that finalizes a pass can arrive.
    static let emptyFrameInterval: TimeInterval = 1

    /// When the last empty frame was sent, or nil while a vehicle is (or was last) in range.
    private var lastEmptySentAt: Date?

    /// Whether to send `targets`, which arrived at `now`, to the store.
    ///
    /// A wall clock set back gives a negative gap, and that frame still goes through: waiting for
    /// the clock to catch up would hold every empty frame back for as long as it was set back.
    mutating func shouldSend(_ targets: [RadarTarget], at now: Date) -> Bool {
        guard targets.isEmpty else {
            lastEmptySentAt = nil
            return true
        }
        if let lastEmptySentAt,
           (0..<Self.emptyFrameInterval).contains(now.timeIntervalSince(lastEmptySentAt)) {
            return false
        }
        lastEmptySentAt = now
        return true
    }
}
