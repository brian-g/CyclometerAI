import Foundation

/// The ages every Strava cache follows: a ride's segment efforts (#633) and a cached Strava route
/// (#634). PRD §8.12; Strava API Policy §6.2 (seven days at most) and §6.3 (a deletion on Strava
/// shows within 48 hours).
enum StravaCachePolicy {
    /// Strava data may be kept at most this long after its fetch. Older is deleted and never shown.
    static let maxAge: TimeInterval = 7 * 24 * 60 * 60
    /// Shown more than this long after its fetch, an item is fetched again when online, which
    /// keeps a deletion on Strava inside the policy's 48 hours.
    static let refreshAge: TimeInterval = 24 * 60 * 60

    /// Past `maxAge`: deleted at the next sweep, and treated as never fetched until then.
    static func isExpired(fetchedAt: Date, now: Date) -> Bool {
        now.timeIntervalSince(fetchedAt) > maxAge
    }

    /// More than `refreshAge` old: fetched again before it's shown, if the device is online.
    static func needsRefresh(fetchedAt: Date, now: Date) -> Bool {
        now.timeIntervalSince(fetchedAt) > refreshAge
    }
}
