import Foundation
import os

private let logger = Logger.cyclometer(.routes)

extension PersistenceClient {
    /// `fetchRoutes`, logged and reduced to the rider-facing `PersistenceFailure` — the one read S19
    /// and S05.2 both make, so they cannot drift in how it fails.
    func loadRoutes() async -> Result<[RouteSummary], PersistenceFailure> {
        do {
            return .success(try await fetchRoutes())
        } catch {
            logger.error("fetchRoutes failed: \(error.localizedDescription, privacy: .public)")
            return .failure(PersistenceFailure())
        }
    }

    /// `backfillRouteStarts`, logged (#706): true when it filled any in, so the screen reads the
    /// library again to order those routes. S19 and S05.2 both run it, beside their first read.
    func backfillLibraryStarts() async -> Bool {
        do {
            return try await backfillRouteStarts() > 0
        } catch {
            logger.error("backfillRouteStarts failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }
}
