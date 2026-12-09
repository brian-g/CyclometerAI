import Foundation
import os

private let logger = Logger.cyclometer(.routes)

/// A Strava route shared to Acme Ride, waiting for the app to open it (#678).
struct SharedRoute: Codable, Equatable, Sendable {
    var stravaRouteID: String
    var sharedAt: Date
}

/// The share extension's hand-off to the app (#678). iOS gives a share extension no supported way
/// to open its app, so the extension leaves the route here, in the App Group's defaults, and asks
/// the rider to open Acme Ride; the app takes it when it next becomes active.
///
/// One slot: a later share replaces an earlier one. Only the id is kept, never Strava's data, and
/// only until the app takes it (PRD §8.12).
///
/// Compiled into the share extension as well as the app: Foundation only.
enum SharedRouteInbox {
    static let appGroup = "group.xyz.acmeapps.ride"
    private static let key = "sharedRoute"

    /// The App Group's defaults. Nil only when the entitlement is missing, a build fault. Checked
    /// through the group's container: without the entitlement `UserDefaults(suiteName:)` still
    /// answers, with a suite private to the process, so the app would never see the route.
    static var defaults: UserDefaults? {
        guard FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) != nil,
              let defaults = UserDefaults(suiteName: appGroup)
        else {
            logger.fault("App Group \(appGroup, privacy: .public) unavailable")
            return nil
        }
        return defaults
    }

    static func put(_ route: SharedRoute, in defaults: UserDefaults) {
        do {
            defaults.set(try JSONEncoder().encode(route), forKey: key)
        } catch {
            logger.error("shared route not saved: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// The waiting route, removed as it's read so it opens once.
    static func take(from defaults: UserDefaults) -> SharedRoute? {
        guard let data = defaults.data(forKey: key) else { return nil }
        defaults.removeObject(forKey: key)
        return try? JSONDecoder().decode(SharedRoute.self, from: data)
    }
}
