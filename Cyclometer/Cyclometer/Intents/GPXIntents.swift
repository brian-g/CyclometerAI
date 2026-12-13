import AppIntents
import ComposableArchitecture
import Foundation
import OSLog
import UniformTypeIdentifiers

// GPX in and out through Shortcuts (PRD §8.11, #527): a ride's file out, a route's file in.
// Opening a `.gpx` from Files, Mail or AirDrop already works through `CFBundleDocumentTypes`.
// App target only: the widget extension compiles none of this.

private let logger = Logger.cyclometer(.routes)

/// Why an export has no file to hand over. Siri speaks the message; Shortcuts shows it.
enum RideExportError: Error, Equatable, CustomLocalizedStringResourceConvertible {
    /// Never exported, or deleted from Files since.
    case missingFile
    /// The ride was deleted after Shortcuts found it.
    case rideNotFound

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .missingFile: "That ride's GPX file is missing."
        case .rideNotFound: "That ride no longer exists."
        }
    }
}

/// Why a file didn't become a route. The messages are the ones Routes shows for the same failure.
enum RouteImportError: Error, Equatable, CustomLocalizedStringResourceConvertible {
    /// The library is on its stand-in (#206): a route saved now would be lost at the next quit.
    case libraryUnavailable
    case failed(RouteImportFailure)

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .libraryUnavailable: "Your route library is unavailable. Reset it from Routes, then try again."
        case .failed(let failure): "\(failure.message)"
        }
    }
}

/// The reads and writes behind the GPX intents, from the live dependencies, so tests can drive
/// them with mocks. `PersistenceClient` works on a background launch (PRD §8.11 Architecture).
enum RideExport {
    /// The ride's file in `Documents/Rides` as it is: never re-exported, so it is the file Files
    /// shows. With no ride, the last finished one.
    ///
    /// Through `fetchRideStats`, never `Ride.gpxFileURL`: iOS moves the app's container, so only
    /// the stored file name holds (#546), and the stats say nil for a file that is gone.
    static func fileURL(for rideID: UUID?) async throws -> URL {
        @Dependencies.Dependency(\.persistenceClient) var persistenceClient
        let id = if let rideID { rideID } else { try await RideQuery.lastRide().id }
        let stats: RideStats
        do {
            stats = try await persistenceClient.fetchRideStats(id)
        } catch PersistenceError.rideNotFound {
            throw RideExportError.rideNotFound
        }
        guard let url = stats.gpxFileURL else { throw RideExportError.missingFile }
        return url
    }

    /// What the exporter writes, for Shortcuts to type the file by. Nil leaves it to the extension.
    static let gpxType = UTType(filenameExtension: "gpx")
}

enum RouteImport {
    /// A file into the library, the way opening it from Files does: the same refusal while the
    /// library is unavailable, and the same parse and naming (`GPXRouteImporter.route(from:fileName:)`).
    ///
    /// `data` is read only once the file has passed the library check and, when it reports one,
    /// the size check: `IntentFile.data` reads the whole file into memory, and a file too large
    /// to import is refused from its size as `GPXRouteImporter.route(contentsOf:)` refuses it.
    ///
    /// A file that duplicates a library route (#721, `RouteDuplicate`) is passed to
    /// `confirmOverwrite` with the route it matches: returning overwrites that route, as Routes'
    /// Overwrite does, and throwing imports nothing and ends the import with that error.
    static func importRoute(
        data: @autoclosure () -> Data,
        fileName: String,
        declaredSize: Int? = nil,
        maximumFileSizeBytes: Int = GPXRouteImporter.maximumFileSizeBytes,
        confirmOverwrite: (RouteSummary) async throws -> Void
    ) async throws -> RouteSummary {
        @Dependencies.Dependency(\.persistenceClient) var persistenceClient
        // The client, not `.persistentStoreStatus`: a background launch may not have written it yet.
        guard persistenceClient.storeStatus().history == nil else { throw RouteImportError.libraryUnavailable }
        let imported: ImportedRoute
        let existing: RouteSummary?
        do {
            if let declaredSize, declaredSize > maximumFileSizeBytes { throw GPXImportError.fileTooLarge }
            imported = try GPXRouteImporter.route(
                from: data(), fileName: fileName, maximumFileSizeBytes: maximumFileSizeBytes
            )
            existing = RouteDuplicate.match(for: imported, in: try await persistenceClient.fetchRoutes())
        } catch {
            throw failed(error)
        }
        // Outside the `do`: the rider's Cancel is theirs to pass on, not a failed import.
        if let existing { try await confirmOverwrite(existing) }
        do {
            if let existing { return try await persistenceClient.replaceRoute(existing.id, imported) }
            return try await persistenceClient.importRoute(imported)
        } catch {
            throw failed(error)
        }
    }

    private static func failed(_ error: any Error) -> RouteImportError {
        logger.error("Shortcuts route import failed: \(error.localizedDescription, privacy: .public)")
        return .failed(RouteImportFailure(error))
    }

    /// A Shortcuts file's size from its metadata. Nil for a file passed as bytes, with no URL, or
    /// one that won't say: the count check after the read still catches it.
    static func declaredSize(of url: URL?) -> Int? {
        guard let url else { return nil }
        let didAccess = url.startAccessingSecurityScopedResource()
        defer { if didAccess { url.stopAccessingSecurityScopedResource() } }
        return try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize
    }
}

struct ExportRideIntent: AppIntent {
    static let title: LocalizedStringResource = "Export Ride"
    static let description = IntentDescription(
        "Returns a ride's GPX file, the one in Files, for a shortcut to save, share or send. Your last ride unless you pick one."
    )

    /// A ride from a given day comes from "Find Rides" on start date, passed in here.
    @Parameter(title: "Ride", description: "Leave empty for your last ride.")
    var ride: RideEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Export \(\.$ride)")
    }

    func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> {
        let url = try await RideExport.fileURL(for: ride?.id)
        return .result(value: IntentFile(fileURL: url, filename: url.lastPathComponent, type: RideExport.gpxType))
    }
}

/// For a shortcut to pass a file in, a Mail attachment say. No phrase: a file can't be spoken.
struct ImportRouteIntent: AppIntent {
    static let title: LocalizedStringResource = "Import Route"
    static let description = IntentDescription("Adds a GPX file to your routes, as opening it from Files does.")

    @Parameter(title: "File", supportedContentTypes: GPXRouteImporter.contentTypes)
    var file: IntentFile

    static var parameterSummary: some ParameterSummary {
        Summary("Import \(\.$file) as a route")
    }

    @AppDependency private var commandCenter: any IntentCommandCenterProtocol

    func perform() async throws -> some IntentResult & ReturnsValue<RouteEntity> {
        let summary = try await RouteImport.importRoute(
            data: file.data, fileName: file.filename, declaredSize: RouteImport.declaredSize(of: file.fileURL)
        ) { _ in
            // Routes' duplicate alert (#721), as Shortcuts asks. Cancel throws, ending the shortcut.
            let overwrite = Option(title: "Overwrite", style: .destructive)
            _ = try await requestChoice(
                between: [overwrite, .cancel], dialog: "This route has already been imported."
            )
        }
        // A Routes list already on screen shows it.
        await commandCenter.send(.routeLibraryChanged)
        return .result(value: RouteEntity(summary, unitSystem: RideQuery.unitSystem))
    }
}
