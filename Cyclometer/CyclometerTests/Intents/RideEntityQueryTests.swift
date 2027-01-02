import Testing
import Foundation
import AppIntents
import ComposableArchitecture
import CoreSpotlight
@testable import Cyclometer

/// `RideEntityQuery` against a mock `PersistenceClient` (#523). The mock returns rides in the
/// order given, as `fetchRides` returns them: finished only, newest first.
@MainActor
@Suite("RideEntityQuery")
struct RideEntityQueryTests {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    /// 2026-11-28 09:00 UTC, a Saturday.
    static let saturday = Date(timeIntervalSince1970: 1_795_856_400)
    static let day: TimeInterval = 86_400

    /// Twelve rides a day apart, newest first, so `suggestedCount` has something to cut.
    static let rides: [RideListSummary] = (0..<12).map { index in
        RideListSummary(
            id: UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", index))!,
            title: index == 3 ? "Hill Repeats" : "Morning Ride \(index)",
            startedAt: saturday.addingTimeInterval(-Double(index) * day),
            distanceMeters: 20_000 + Double(index) * 1_000,
            durationSeconds: 3_600
        )
    }

    func query<T>(
        rides: [RideListSummary] = Self.rides,
        _ operation: (RideEntityQuery) async throws -> T
    ) async throws -> T {
        try await withDependencies {
            $0.persistenceClient = .mock(rides: rides)
            $0.calendar = Self.calendar
            $0.defaultFileStorage = .inMemory
        } operation: {
            try await operation(RideEntityQuery())
        }
    }

    @Test("By id: returns the rides asked for and leaves out an id with no ride")
    func entitiesForIdentifiers() async throws {
        let missing = UUID()
        let found = try await query { try await $0.entities(for: [Self.rides[4].id, missing, Self.rides[1].id]) }
        #expect(Set(found.map(\.id)) == [Self.rides[4].id, Self.rides[1].id])
    }

    @Test("Suggested: the ten most recent, newest first")
    func suggestedEntities() async throws {
        let suggested = try await query { try await $0.suggestedEntities() }
        #expect(suggested.map(\.id) == Self.rides.prefix(RideEntityQuery.suggestedCount).map(\.id))
    }

    @Test("String search matches the title, ignoring case")
    func stringSearch() async throws {
        let found = try await query { try await $0.entities(matching: "hill") }
        #expect(found.map(\.id) == [Self.rides[3].id])
    }

    @Test("The entity carries the ride's values")
    func entityValues() async throws {
        let ride = try #require(try await query { try await $0.entities(for: [Self.rides[2].id]) }.first)
        #expect(ride.title == "Morning Ride 2")
        #expect(ride.startDate == Self.rides[2].startedAt)
        #expect(ride.distance == Measurement(value: 22_000, unit: .meters))
        #expect(ride.duration == Measurement(value: 3_600, unit: .seconds))
    }

    @Test("The entity carries the ride's stats in their units (#818)")
    func entityStats() async throws {
        var ridden = Self.rides[0]
        ridden.ascentMeters = 412
        ridden.descentMeters = 398
        ridden.averageSpeedMPS = 7.2
        ridden.maxSpeedMPS = 12.4
        ridden.averageCadenceRPM = 88
        ridden.maxCadenceRPM = 112
        ridden.vehiclePassCount = 14
        ridden.routeName = "River Loop"

        let ride = try #require(try await query(rides: [ridden]) { try await $0.entities(for: [ridden.id]) }.first)
        #expect(ride.elevationGain == Measurement(value: 412, unit: .meters))
        #expect(ride.elevationLoss == Measurement(value: 398, unit: .meters))
        #expect(ride.averageSpeed == Measurement(value: 7.2, unit: .metersPerSecond))
        #expect(ride.maxSpeed == Measurement(value: 12.4, unit: .metersPerSecond))
        #expect(ride.averageCadence == 88)
        #expect(ride.maxCadence == 112)
        #expect(ride.vehiclePasses == 14)
        #expect(ride.routeName == "River Loop")
    }

    @Test("A stat the ride didn't record has no value, not 0 (#818)")
    func entityMissingStats() async throws {
        let ride = try #require(try await query { try await $0.entities(for: [Self.rides[0].id]) }.first)
        #expect(ride.elevationGain == nil)
        #expect(ride.elevationLoss == nil)
        #expect(ride.averageSpeed == nil)
        #expect(ride.maxSpeed == nil)
        #expect(ride.averageCadence == nil)
        #expect(ride.maxCadence == nil)
        #expect(ride.vehiclePasses == nil)
        #expect(ride.routeName == nil)
    }

    @Test("An indoor ride has no elevation, route or vehicle passes, as S15 hides them, and keeps the rest (#831)")
    func entityIndoorRide() {
        var trainer = Self.climb(38)
        trainer.descentMeters = 36
        trainer.averageSpeedMPS = 7.2
        trainer.averageCadenceRPM = 88
        trainer.vehiclePassCount = 2
        trainer.routeName = "River Loop"
        trainer.isIndoor = true

        let ride = RideEntity(trainer, unitSystem: .metric)
        #expect(ride.elevationGain == nil)
        #expect(ride.elevationLoss == nil)
        #expect(ride.vehiclePasses == nil)
        #expect(ride.routeName == nil)
        #expect(ride.averageSpeed == Measurement(value: 7.2, unit: .metersPerSecond))
        #expect(ride.averageCadence == 88)
        #expect(ride.subtitle.hasSuffix("· 1:00"))
    }

    // MARK: - What Spotlight and Siri show (#819)

    static func climb(_ ascentMeters: Double?) -> RideListSummary {
        var ride = rides[0]
        ride.ascentMeters = ascentMeters
        return ride
    }

    @Test("The subtitle has date, distance and duration, then elevation gain, in the rider's units")
    func subtitle() {
        let date = Self.rides[0].startedAt.formatted(date: .abbreviated, time: .omitted)
        let distance = 20.0.formatted(.number.precision(.fractionLength(1)))
        let miles = 12.4.formatted(.number.precision(.fractionLength(1)))
        let feet = 1_352.formatted()
        #expect(RideEntity(Self.climb(412), unitSystem: .metric).subtitle == "\(date) · \(distance) km · 1:00 · 412 m gain")
        #expect(RideEntity(Self.climb(412), unitSystem: .imperial).subtitle == "\(date) · \(miles) mi · 1:00 · \(feet) ft gain")
    }

    @Test("The subtitle leaves out a gain that wasn't recorded, and shows a recorded 0")
    func subtitleMissingGain() {
        #expect(RideEntity(Self.climb(nil), unitSystem: .metric).subtitle.hasSuffix("· 1:00"))
        #expect(RideEntity(Self.climb(0), unitSystem: .metric).subtitle.hasSuffix("· 1:00 · 0 m gain"))
    }

    @Test("A ride's index entry has its subtitle where Spotlight draws it, its map image, and no expiry")
    func rideIndexEntry() async {
        let image = Data([1, 2, 3])
        let ride = RideEntity(Self.climb(412), unitSystem: .metric, indexedMapImage: image)
        let item = await SpotlightSearchIndexSink.item(for: ride)
        #expect(item.attributeSet.title == ride.title)
        #expect(item.attributeSet.contentDescription == ride.subtitle)
        #expect(item.attributeSet.thumbnailData == image)
        #expect(item.expirationDate == .distantFuture)
    }

    @Test("A route's index entry has its subtitle where Spotlight draws it, and no expiry")
    func routeIndexEntry() async {
        let route = RouteEntity(
            RouteSummary(
                id: UUID(), name: "River Loop", importedAt: Self.saturday, distanceMeters: 30_000,
                coordinateCount: 2, elevationGainMeters: 120,
                bounds: RouteBounds(minLatitude: 1, maxLatitude: 2, minLongitude: 1, maxLongitude: 2)
            ),
            unitSystem: .metric
        )
        let item = await SpotlightSearchIndexSink.item(for: route)
        #expect(route.subtitle.hasSuffix("· 120 m gain"))
        #expect(item.attributeSet.contentDescription == route.subtitle)
        #expect(item.expirationDate == .distantFuture)
    }

    @Test("The image is the light thumbnail, and nil for a ride without one or a read that fails")
    func mapImage() async {
        struct ReadFailed: Error {}
        let id = Self.rides[0].id
        let light = Data([1])
        func image(_ client: PersistenceClient) async -> Data? {
            await withDependencies { $0.persistenceClient = client } operation: {
                await RideEntity.mapImageData(for: id)
            }
        }
        #expect(await image(.mock(mapThumbnails: [id: RideMapThumbnailData(light: light, dark: Data([2]))])) == light)
        #expect(await image(.mock()) == nil)
        var failing = PersistenceClient.mock()
        failing.fetchRideMapThumbnail = { _ in throw ReadFailed() }
        #expect(await image(failing) == nil)
    }

    @Test("An untitled ride is named \"Ride\", as S14 names it, and string search finds it")
    func untitledRide() async throws {
        var untitled = Self.rides[0]
        untitled.title = ""
        let found = try await query(rides: [untitled]) { try await $0.entities(matching: "ride") }
        #expect(found.map(\.title) == ["Ride"])
    }

    // MARK: - Find Rides (start date)

    @Test("\"Is\" a day finds the ride that started that calendar day")
    func onDay() async throws {
        // Late the same day: the comparator is the day, not the instant.
        let found = try await query {
            try await $0.entities(
                matching: [.onDay(Self.saturday.addingTimeInterval(10 * 3_600))],
                mode: .and, oldestFirst: false, limit: nil
            )
        }
        #expect(found.map(\.id) == [Self.rides[0].id])
    }

    @Test("Bounds are whole days: a midnight end includes that day, a late start excludes it")
    func boundsAreDays() async throws {
        let midnight = Self.calendar.startOfDay(for: Self.saturday)
        let lateSaturday = midnight.addingTimeInterval(23 * 3_600)
        func find(_ comparator: RideDateComparator) async throws -> [UUID] {
            try await query {
                try await $0.entities(matching: [comparator], mode: .and, oldestFirst: false, limit: nil)
            }.map(\.id)
        }

        // Saturday's 09:00 ride is inside "between Friday and Saturday 00:00", and in reverse order.
        let friday = midnight.addingTimeInterval(-Self.day)
        #expect(try await find(.between(friday, midnight)) == [Self.rides[0].id, Self.rides[1].id])
        #expect(try await find(.between(midnight, friday)) == [Self.rides[0].id, Self.rides[1].id])
        // "After Saturday" starts once Saturday ends, whatever time came with the date.
        #expect(try await find(.after(midnight)).isEmpty)
        // "Before Saturday" ends when Saturday starts, even given 23:00.
        #expect(try await find(.before(lateSaturday)).first == Self.rides[1].id)
    }

    @Test("Before, after and between bound the start date")
    func dateBounds() async throws {
        let before = try await query {
            try await $0.entities(matching: [.before(Self.rides[9].startedAt)], mode: .and, oldestFirst: false, limit: nil)
        }
        #expect(before.map(\.id) == [Self.rides[10].id, Self.rides[11].id])

        let after = try await query {
            try await $0.entities(matching: [.after(Self.rides[2].startedAt)], mode: .and, oldestFirst: false, limit: nil)
        }
        #expect(after.map(\.id) == [Self.rides[0].id, Self.rides[1].id])

        let between = try await query {
            try await $0.entities(
                matching: [.between(Self.rides[5].startedAt, Self.rides[3].startedAt)],
                mode: .and, oldestFirst: false, limit: nil
            )
        }
        #expect(between.map(\.id) == [Self.rides[3].id, Self.rides[4].id, Self.rides[5].id])
    }

    @Test("All conditions must hold in .and; any one in .or")
    func modes() async throws {
        let conditions: [RideDateComparator] = [.after(Self.rides[6].startedAt), .before(Self.rides[4].startedAt)]
        let all = try await query { try await $0.entities(matching: conditions, mode: .and, oldestFirst: false, limit: nil) }
        #expect(all.map(\.id) == [Self.rides[5].id])

        let any = try await query { try await $0.entities(matching: conditions, mode: .or, oldestFirst: false, limit: nil) }
        #expect(any.count == Self.rides.count)
    }

    @Test("No condition finds every ride, in either mode")
    func noConditions() async throws {
        for mode in [RideEntityQuery.ComparatorMode.and, .or] {
            let found = try await query { try await $0.entities(matching: [], mode: mode, oldestFirst: false, limit: nil) }
            #expect(found.count == Self.rides.count)
        }
    }

    @Test("Oldest first when asked, newest first otherwise, and honours the limit")
    func sortAndLimit() async throws {
        let oldest = try await query {
            try await $0.entities(
                matching: [], mode: .and,
                oldestFirst: true, limit: 2
            )
        }
        #expect(oldest.map(\.id) == [Self.rides[11].id, Self.rides[10].id])

        let newest = try await query {
            try await $0.entities(
                matching: [], mode: .and,
                oldestFirst: false, limit: 2
            )
        }
        #expect(newest.map(\.id) == [Self.rides[0].id, Self.rides[1].id])
    }
}
