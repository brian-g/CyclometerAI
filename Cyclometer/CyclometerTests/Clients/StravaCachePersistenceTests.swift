import Foundation
import SwiftData
import Testing
@testable import Cyclometer

/// `PersistenceClient.clearStravaCaches`, run when Strava is disconnected (PRD §8.12,
/// DataModel.md §3.8.1): the segment data cached on rides and routes goes, and what the rider
/// keeps stays.
@Suite("PersistenceClient — Strava caches")
struct StravaCachePersistenceTests {
    @Test("Clears segment efforts and route segments, keeping sync records and the Strava route id")
    func clearsCachesKeepsRecords() async throws {
        let (client, stack) = PersistenceClientTests.makeLiveClient()
        let rideId = UUID()
        try await client.createRide(rideId, Date(timeIntervalSince1970: 1_800_000_000), nil)
        let routeId = try await client.importRoute(RoutePersistenceTests.climbingRoute()).id
        let fetchedAt = Date(timeIntervalSince1970: 1_800_000_000)
        let syncRecord = RideSyncRecord(service: .strava, status: .synced, syncedAt: fetchedAt, remoteActivityId: "987")

        let seed = ModelContext(stack.container)
        let ride = try #require(try seed.fetch(FetchDescriptor<Ride>(predicate: #Predicate { $0.id == rideId })).first)
        ride.stravaSegmentEffortsData = Data("[]".utf8)
        ride.stravaSegmentsFetchedAt = fetchedAt
        ride.syncRecords = [syncRecord]
        let route = try #require(try seed.fetch(FetchDescriptor<Route>(predicate: #Predicate { $0.id == routeId })).first)
        route.stravaRouteID = "r-1"
        route.stravaSegmentsData = Data("[]".utf8)
        route.stravaSegmentsFetchedAt = fetchedAt
        try seed.save()

        try await client.clearStravaCaches()

        // A fresh context, so the assertions read the store rather than the seed's objects.
        let check = ModelContext(stack.container)
        let clearedRide = try #require(try check.fetch(FetchDescriptor<Ride>(predicate: #Predicate { $0.id == rideId })).first)
        #expect(clearedRide.stravaSegmentEffortsData == nil)
        #expect(clearedRide.stravaSegmentsFetchedAt == nil)
        #expect(clearedRide.syncRecord(for: .strava)?.remoteActivityId == "987")
        let clearedRoute = try #require(try check.fetch(FetchDescriptor<Route>(predicate: #Predicate { $0.id == routeId })).first)
        #expect(clearedRoute.stravaSegmentsData == nil)
        #expect(clearedRoute.stravaSegmentsFetchedAt == nil)
        #expect(clearedRoute.stravaRouteID == "r-1")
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
}
