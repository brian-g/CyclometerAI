import Testing
import Foundation
import ComposableArchitecture
@testable import Cyclometer

/// `RouteEntityQuery` against a mock `PersistenceClient` (#523). The mock returns routes in the
/// order given, as `fetchRoutes` returns them: library routes only, newest import first.
@MainActor
@Suite("RouteEntityQuery")
struct RouteEntityQueryTests {
    static let routes: [RouteSummary] = ["Lakeshore Loop", "Ridge Climb", "Coffee Run"].enumerated().map { index, name in
        RouteSummary(
            id: UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", index))!,
            name: name,
            importedAt: Date(timeIntervalSince1970: 1_795_338_000 - Double(index) * 86_400),
            distanceMeters: 30_000,
            coordinateCount: 100,
            elevationGainMeters: index == 1 ? 640 : nil,
            elevationLossMeters: nil,
            bounds: RouteBounds(minLatitude: 0, maxLatitude: 1, minLongitude: 0, maxLongitude: 1)
        )
    }

    func query<T>(_ operation: (RouteEntityQuery) async throws -> T) async throws -> T {
        try await withDependencies {
            $0.persistenceClient = .mock(routes: Self.routes)
            $0.defaultFileStorage = .inMemory
        } operation: {
            try await operation(RouteEntityQuery())
        }
    }

    @Test("By id: returns the routes asked for and leaves out an id with no route")
    func entitiesForIdentifiers() async throws {
        let found = try await query { try await $0.entities(for: [Self.routes[2].id, UUID()]) }
        #expect(found.map(\.id) == [Self.routes[2].id])
    }

    @Test("Suggested: every route, most recently imported first")
    func suggestedEntities() async throws {
        let suggested = try await query { try await $0.suggestedEntities() }
        #expect(suggested.map(\.id) == Self.routes.map(\.id))
    }

    @Test("All entities, for Find Routes: every library route")
    func allEntities() async throws {
        let all = try await query { try await $0.allEntities() }
        #expect(all.map(\.id) == Self.routes.map(\.id))
    }

    @Test("String search matches the name, ignoring case")
    func stringSearch() async throws {
        let found = try await query { try await $0.entities(matching: "ridge") }
        #expect(found.map(\.id) == [Self.routes[1].id])
    }

    @Test("The entity carries the route's values; no elevation stays nil")
    func entityValues() async throws {
        let found = try await query { try await $0.entities(for: [Self.routes[1].id, Self.routes[0].id]) }
        let climb = try #require(found.first { $0.id == Self.routes[1].id })
        #expect(climb.name == "Ridge Climb")
        #expect(climb.distance == Measurement(value: 30_000, unit: .meters))
        #expect(climb.elevationGain == Measurement(value: 640, unit: .meters))
        #expect(found.first { $0.id == Self.routes[0].id }?.elevationGain == nil)
    }
}
