import Foundation
import os

private let logger = Logger.cyclometer(.persistence)

/// Where the app keeps its own state files: Application Support, never `Documents/`.
/// `UIFileSharingEnabled` shows `Documents/` in Files (`DocumentFolders`), where a rider looking
/// for a GPX export could delete one and lose their settings or a ride's end marker (#188).
///
/// Builds before this wrote them to `Documents/`. Each file moves from there the first time its
/// URL is read, before anything can read the file: a `static let` initializer runs once, from
/// whatever reads it first, so no launch step has to come before a widget, intent or
/// `@Shared` key does.
enum AppStateFiles {
    static let appPreferences = file("app-preferences.json")
    static let riderProfile = file("rider-profile.json")
    static let pendingRideEnd = file("pending-ride-end.json")
    static let stravaUploadsHeldUntil = file("strava-uploads-held-until.json")
    static let isStravaReconnectDue = file("strava-reconnect-due.json")

    private static func file(_ name: String) -> URL {
        let url = URL.applicationSupportDirectory.appending(component: name)
        moveFromDocuments(URL.documentsDirectory.appending(component: name), to: url)
        return url
    }

    /// Moves `legacy` to `url`, if `legacy` is there. A file already at `url` is the newer one
    /// and is never replaced; then `legacy` stays where it is, logged.
    static func moveFromDocuments(_ legacy: URL, to url: URL) {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: legacy.path(percentEncoded: false)) else { return }
        let name = legacy.lastPathComponent
        do {
            try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fileManager.moveItem(at: legacy, to: url)
            logger.notice("moved \(name, privacy: .public) out of Documents")
        } catch {
            logger.error("could not move \(name, privacy: .public) out of Documents: \(error.localizedDescription, privacy: .public)")
        }
    }
}
