import Foundation
import Testing

@testable import Cyclometer

/// The move of the app's state files out of `Documents/`, which Files shows to the rider.
@Suite("AppStateFiles")
struct AppStateFilesTests {
    private let root = URL.temporaryDirectory.appending(component: "AppStateFilesTests-\(UUID().uuidString)")
    private var documents: URL { root.appending(component: "Documents", directoryHint: .isDirectory) }
    /// Not created up front: a fresh install may not have it yet.
    private var support: URL { root.appending(component: "Application Support", directoryHint: .isDirectory) }

    private func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    private func contents(of url: URL) -> String? {
        (try? Data(contentsOf: url)).map { String(decoding: $0, as: UTF8.self) }
    }

    @Test func movesAFileOutOfDocuments() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let legacy = documents.appending(component: "app-preferences.json")
        let url = support.appending(component: "app-preferences.json")
        try write("old", to: legacy)

        AppStateFiles.moveFromDocuments(legacy, to: url)

        #expect(contents(of: url) == "old")
        #expect(!FileManager.default.fileExists(atPath: legacy.path(percentEncoded: false)))
    }

    @Test func neverReplacesAFileAlreadyMoved() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let legacy = documents.appending(component: "rider-profile.json")
        let url = support.appending(component: "rider-profile.json")
        try write("stale", to: legacy)
        try write("current", to: url)

        AppStateFiles.moveFromDocuments(legacy, to: url)

        #expect(contents(of: url) == "current")
        #expect(contents(of: legacy) == "stale")
    }

    @Test func nothingToMove() {
        defer { try? FileManager.default.removeItem(at: root) }
        let url = support.appending(component: "pending-ride-end.json")

        AppStateFiles.moveFromDocuments(documents.appending(component: "pending-ride-end.json"), to: url)

        #expect(!FileManager.default.fileExists(atPath: url.path(percentEncoded: false)))
    }

    @Test func noStateFileLivesInDocuments() {
        let files = [
            AppStateFiles.appPreferences, AppStateFiles.riderProfile,
            AppStateFiles.pendingRideEnd, AppStateFiles.stravaUploadsHeldUntil, AppStateFiles.isStravaReconnectDue,
        ]
        for file in files {
            #expect(file.deletingLastPathComponent().standardizedFileURL == URL.applicationSupportDirectory.standardizedFileURL)
        }
    }
}
