import Foundation
import SwiftData
import Testing
@testable import Cyclometer

/// `PersistenceClient`'s Strava caches (PRD §8.12, DataModel.md §3.8.1): disconnecting or a
/// refused refresh deletes them, the seven-day sweep deletes what's old, and what the rider keeps
/// stays.
@Suite("PersistenceClient — Strava caches")
struct StravaCachePersistenceTests {
    @Test("Clearing deletes segment efforts and cached Strava routes, keeping sync records and library routes")
    func clearsCachesKeepsRecords() async throws {
        let (client, stack) = PersistenceClientTests.makeLiveClient()
        let rideId = UUID()
        try await client.createRide(rideId, Date(timeIntervalSince1970: 1_800_000_000), nil)
        let libraryId = try await client.importRoute(RoutePersistenceTests.climbingRoute()).id
        let fetchedAt = Date(timeIntervalSince1970: 1_800_000_000)
        let strava = try await client.saveStravaRoute(RoutePersistenceTests.climbingRoute(), "r-1", fetchedAt)
        let syncRecord = RideSyncRecord(service: .strava, status: .synced, syncedAt: fetchedAt, remoteActivityId: "987")

        let seed = ModelContext(stack.container)
        let ride = try #require(try seed.fetch(FetchDescriptor<Ride>(predicate: #Predicate { $0.id == rideId })).first)
        ride.stravaSegmentEffortsData = Data("[]".utf8)
        ride.stravaSegmentsFetchedAt = fetchedAt
        ride.syncRecords = [syncRecord]
        try seed.save()

        try await client.clearStravaCaches()

        // A fresh context, so the assertions read the store rather than the seed's objects.
        let check = ModelContext(stack.container)
        let clearedRide = try #require(try check.fetch(FetchDescriptor<Ride>(predicate: #Predicate { $0.id == rideId })).first)
        #expect(clearedRide.stravaSegmentEffortsData == nil)
        #expect(clearedRide.stravaSegmentsFetchedAt == nil)
        #expect(clearedRide.syncRecord(for: .strava)?.remoteActivityId == "987")
        #expect(try await client.fetchRouteSummary(strava.id) == nil)
        #expect(try await client.fetchStravaRoutes().isEmpty)
        #expect(try await client.fetchRoutes().map(\.id) == [libraryId])
    }

    @Test("With nothing cached, clearing is a no-op")
    func clearingNothing() async throws {
        let (client, _) = PersistenceClientTests.makeLiveClient()
        try await client.clearStravaCaches()
    }

    // MARK: - Segment efforts (#633)

    private static let effort = StravaSegmentEffort.sample(0, name: "Tunnel Road", prRank: 1, komRank: 4)

    @Test("Saved efforts read back with their fetch time; a refetch replaces them")
    func segmentsRoundTrip() async throws {
        let (client, _) = PersistenceClientTests.makeLiveClient()
        let rideId = UUID()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        try await client.createRide(rideId, now, nil)
        #expect(try await client.fetchStravaSegments(rideId, now) == nil)

        let first = StravaSegmentCache(efforts: [Self.effort], fetchedAt: now)
        try await client.saveStravaSegments(rideId, first)
        #expect(try await client.fetchStravaSegments(rideId, now) == first)

        let empty = StravaSegmentCache(efforts: [], fetchedAt: now.addingTimeInterval(60))
        try await client.saveStravaSegments(rideId, empty)
        #expect(try await client.fetchStravaSegments(rideId, now.addingTimeInterval(60)) == empty)
    }

    @Test("Efforts seven days past their fetch read as never fetched, before any sweep")
    func expiredSegmentsNotRead() async throws {
        let (client, _) = PersistenceClientTests.makeLiveClient()
        let rideId = UUID()
        let fetchedAt = Date(timeIntervalSince1970: 1_800_000_000)
        try await client.createRide(rideId, fetchedAt, nil)
        try await client.saveStravaSegments(rideId, StravaSegmentCache(efforts: [Self.effort], fetchedAt: fetchedAt))

        let justInside = fetchedAt.addingTimeInterval(StravaSegmentCachePolicy.maxAge)
        #expect(try await client.fetchStravaSegments(rideId, justInside) != nil)
        #expect(try await client.fetchStravaSegments(rideId, justInside.addingTimeInterval(1)) == nil)
    }

    @Test("An unknown ride has no efforts")
    func unknownRideSegments() async throws {
        let (client, _) = PersistenceClientTests.makeLiveClient()
        #expect(try await client.fetchStravaSegments(UUID(), Date()) == nil)
    }

    @Test("The sweep clears efforts fetched before the cutoff and keeps newer ones and the sync records")
    func purgeClearsOldKeepsNew() async throws {
        let (client, stack) = PersistenceClientTests.makeLiveClient()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let cutoff = now.addingTimeInterval(-StravaSegmentCachePolicy.maxAge)
        let old = UUID(), recent = UUID(), never = UUID()
        for id in [old, recent, never] { try await client.createRide(id, now, nil) }
        try await client.saveStravaSegments(old, StravaSegmentCache(efforts: [Self.effort], fetchedAt: cutoff.addingTimeInterval(-1)))
        try await client.saveStravaSegments(recent, StravaSegmentCache(efforts: [Self.effort], fetchedAt: cutoff.addingTimeInterval(1)))
        let record = RideSyncRecord(service: .strava, status: .synced, syncedAt: now, remoteActivityId: "987")
        try await client.saveSyncRecord(old, record)

        try await client.purgeStravaCaches(cutoff)

        let check = ModelContext(stack.container)
        let oldRide = try #require(try check.fetch(FetchDescriptor<Ride>(predicate: #Predicate { $0.id == old })).first)
        #expect(oldRide.stravaSegmentEffortsData == nil)
        #expect(oldRide.stravaSegmentsFetchedAt == nil)
        #expect(oldRide.syncRecord(for: .strava)?.remoteActivityId == "987")
        let recentRide = try #require(try check.fetch(FetchDescriptor<Ride>(predicate: #Predicate { $0.id == recent })).first)
        #expect(recentRide.stravaSegmentsFetchedAt == cutoff.addingTimeInterval(1))
        #expect(recentRide.stravaSegmentEffortsData != nil)
    }

    // MARK: - Cached Strava routes (#634)

    @Test("A fetched Strava route is stored under its derived id, out of the library")
    func stravaRouteStored() async throws {
        let (client, _) = PersistenceClientTests.makeLiveClient()
        let fetchedAt = Date(timeIntervalSince1970: 1_800_000_000)
        let libraryId = try await client.importRoute(RoutePersistenceTests.climbingRoute()).id

        let saved = try await client.saveStravaRoute(RoutePersistenceTests.climbingRoute(), "r-1", fetchedAt)

        #expect(saved.id == StravaConfig.routeUUID("r-1"))
        #expect(saved.stravaRouteID == "r-1")
        #expect(saved.stravaFetchedAt == fetchedAt)
        #expect(saved.importedAt == fetchedAt)
        #expect(saved.terrain != nil)
        #expect(saved.surface == nil && saved.narrative == nil)
        #expect(try await client.fetchRoutes().map(\.id) == [libraryId])
        #expect(try await client.fetchStravaRoutes() == [saved])
        #expect(try await client.fetchRoute(saved.id)?.coordinates.isEmpty == false)
    }

    @Test("A Strava route never joins the map thumbnail backfill")
    func stravaRouteNoStoredThumbnail() async throws {
        let (client, _) = PersistenceClientTests.makeLiveClient()
        let libraryId = try await client.importRoute(RoutePersistenceTests.climbingRoute()).id
        _ = try await client.saveStravaRoute(RoutePersistenceTests.climbingRoute(), "r-1", Date())

        #expect(try await client.fetchRouteIdsMissingMapThumbnail() == [libraryId])
    }

    @Test("A refetch after the purge keeps the id, and the ride that followed the route links to it again")
    func refetchRelinks() async throws {
        let (client, stack) = PersistenceClientTests.makeLiveClient()
        let fetchedAt = Date(timeIntervalSince1970: 1_800_000_000)
        let first = try await client.saveStravaRoute(RoutePersistenceTests.climbingRoute(), "r-1", fetchedAt)
        let rideId = UUID()
        try await client.createRide(rideId, fetchedAt, first.reference)
        let seed = ModelContext(stack.container)
        let ride = try #require(try seed.fetch(FetchDescriptor<Ride>(predicate: #Predicate { $0.id == rideId })).first)
        ride.endedAt = fetchedAt.addingTimeInterval(3_600)
        try seed.save()
        #expect(try await client.fetchRouteRides(first.id).map(\.id) == [rideId])

        // Expired: the sweep deletes it, and the ride's link dangles.
        let later = fetchedAt.addingTimeInterval(StravaCachePolicy.maxAge + 60)
        try await client.purgeStravaCaches(later.addingTimeInterval(-StravaCachePolicy.maxAge))
        #expect(try await client.fetchRouteSummary(first.id) == nil)

        var renamed = RoutePersistenceTests.climbingRoute()
        renamed.name = "Renamed on Strava"
        let again = try await client.saveStravaRoute(renamed, "r-1", later)

        #expect(again.id == first.id)
        #expect(try await client.fetchRouteSummary(first.id)?.name == "Renamed on Strava")
        #expect(try await client.fetchRouteRides(first.id).map(\.id) == [rideId])
        #expect(try await client.fetchStravaRoutes().count == 1)
    }

    @Test("A refetch inside seven days replaces the row in place")
    func refetchReplacesInPlace() async throws {
        let (client, _) = PersistenceClientTests.makeLiveClient()
        let fetchedAt = Date(timeIntervalSince1970: 1_800_000_000)
        _ = try await client.saveStravaRoute(RoutePersistenceTests.climbingRoute(), "r-1", fetchedAt)
        let again = try await client.saveStravaRoute(RoutePersistenceTests.climbingRoute(), "r-1", fetchedAt.addingTimeInterval(86_400))

        #expect(try await client.fetchStravaRoutes() == [again])
    }

    @Test("The sweep deletes Strava routes fetched before the cutoff, keeping newer ones and the library")
    func purgeDeletesOldStravaRoutes() async throws {
        let (client, _) = PersistenceClientTests.makeLiveClient()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let cutoff = now.addingTimeInterval(-StravaCachePolicy.maxAge)
        let libraryId = try await client.importRoute(RoutePersistenceTests.climbingRoute()).id
        _ = try await client.saveStravaRoute(RoutePersistenceTests.climbingRoute(), "old", cutoff.addingTimeInterval(-1))
        let recent = try await client.saveStravaRoute(RoutePersistenceTests.climbingRoute(), "recent", cutoff.addingTimeInterval(1))

        try await client.purgeStravaCaches(cutoff)

        #expect(try await client.fetchStravaRoutes() == [recent])
        #expect(try await client.fetchRoutes().map(\.id) == [libraryId])
    }

    @Test("Deleting by Strava id, and keeping only a full list's routes, touch Strava rows alone")
    func deletesGoneStravaRoutes() async throws {
        let (client, _) = PersistenceClientTests.makeLiveClient()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let libraryId = try await client.importRoute(RoutePersistenceTests.climbingRoute()).id
        for id in ["a", "b", "c"] {
            _ = try await client.saveStravaRoute(RoutePersistenceTests.climbingRoute(), id, now)
        }

        try await client.deleteStravaRoute("a")
        #expect(Set(try await client.fetchStravaRoutes().compactMap(\.stravaRouteID)) == ["b", "c"])

        try await client.deleteStravaRoutesNotIn(["c", "z"])
        #expect(try await client.fetchStravaRoutes().compactMap(\.stravaRouteID) == ["c"])
        #expect(try await client.fetchRoutes().map(\.id) == [libraryId])

        try await client.deleteStravaRoute("unknown")
        #expect(try await client.fetchStravaRoutes().count == 1)
    }
}
