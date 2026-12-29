import Foundation

extension SyncDestination {
    /// What locks it while Free, and so the paywall's headline.
    var gatedFeature: GatedFeature {
        switch self {
        case .appleHealth: .appleHealth
        case .service: .services
        }
    }
}

/// What the paywall says for each locked feature (Monetization.md §5, UX.md §S23). Factual, radar
/// included: no safety fear in the copy.
extension GatedFeature {
    /// The paywall's headline when this feature is what the rider tapped (§5's table).
    var paywallHeadline: String {
        switch self {
        case .extraSensors: "Use more than \(Limits.freeSensors) sensors"
        case .radar: "Radar alerts on your dashboard"
        case .arGlasses: "Ride data in your glasses"
        case .extraDashboardPages: "Build more dashboard pages"
        case .weather: "Live weather on your ride"
        case .appleHealth: "Save rides to Apple Health"
        case .services: "Send rides to Strava and more"
        }
    }

    /// This feature's row in another trigger's "Also included" list.
    var paywallIncludedTitle: String {
        switch self {
        case .extraSensors: "Unlimited sensors"
        case .extraDashboardPages: "More dashboard pages"
        case .radar: "Radar alerts"
        case .arGlasses: "AR glasses"
        case .weather: "Live weather"
        case .appleHealth: "Apple Health workouts"
        case .services: "Strava and more"
        }
    }

    var paywallSymbol: String {
        switch self {
        case .extraSensors: "sensor.tag.radiowaves.forward"
        case .extraDashboardPages: "rectangle.stack"
        case .radar: "dot.radiowaves.forward"
        case .arGlasses: "eyeglasses"
        case .weather: "cloud.sun.fill"
        case .appleHealth: "heart.fill"
        case .services: "arrow.up.forward.app"
        }
    }

    /// Everything else the unlock includes, in the paywall's fixed order: the trigger is the headline,
    /// so it isn't listed again. All of it with no trigger (#789).
    static func paywallIncluded(besides trigger: GatedFeature?) -> [GatedFeature] {
        paywallOrder.filter { $0 != trigger }
    }

    /// The ride-time features first, then where rides go. AR glasses aren't listed: the app doesn't
    /// drive any yet (UX.md §S18, Phase 3), so the paywall doesn't sell them (Brian, #788). Nor are extra
    /// sensors: with one sensor per role, a rider can't pair a 4th yet (Brian, #790).
    private static let paywallOrder: [GatedFeature] = [
        .extraDashboardPages, .radar, .weather, .appleHealth, .services,
    ]
}
