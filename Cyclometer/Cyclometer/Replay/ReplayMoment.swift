#if DEBUG && targetEnvironment(simulator)
import Foundation

/// A named stretch of the hero ride (#655), as `-replayRide` spells it.
enum ReplayMoment: String, CaseIterable, Sendable {
    /// Steady pedalling on a nearly flat stretch, heart rate in zone 2: the lead image.
    case cruise
    /// Four cars passing within six seconds.
    case radar
    /// The steepest steady climbing, heart rate at its highest.
    case climb

    /// Seconds from the ride's start, stops included, at which time stops for the capture.
    var holdsAt: TimeInterval {
        switch self {
        case .cruise: 7_568
        case .radar: 2_704
        case .climb: 3_364
        }
    }

    /// Seconds played before that. The heart-rate strap's readings are ignored for its first
    /// `HeartRateFeature.hrWarmUpWindow`, and the trend arrows need some after it. Grade needs
    /// `RouteTerrain.gradeWindowMeters` ridden, which takes longer at climbing speed.
    var playing: TimeInterval { self == .cruise ? 20 : 45 }
}
#endif
