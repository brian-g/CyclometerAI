import AppIntents
import ComposableArchitecture
import CoreSpotlight
import Foundation

/// A library route, as Shortcuts, Siri and Spotlight see it (PRD §8.11). A view of the row,
/// never a copy. Strava routes are not entities: Strava forbids its data in a search index
/// (§8.12), and `fetchRoutes` already leaves them out. Spotlight indexes its display
/// representation, kept by `EntitySearchIndex` (#529).
struct RouteEntity: IndexedEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(
        name: "Route",
        numericFormat: "\(placeholder: .int) routes"
    )
    static let defaultQuery = RouteEntityQuery()

    let id: UUID
    @Property(title: "Name") var name: String
    @Property(title: "Distance") var distance: Measurement<UnitLength>
    /// Nil for a route with no `<ele>` (#252).
    @Property(title: "Elevation Gain") var elevationGain: Measurement<UnitLength>?
    /// The rider's units when the route was resolved, for `displayRepresentation` only.
    let unitSystem: UnitSystem

    init(_ route: RouteSummary, unitSystem: UnitSystem) {
        self.id = route.id
        self.unitSystem = unitSystem
        self.name = route.name
        self.distance = Measurement(value: route.distanceMeters, unit: .meters)
        self.elevationGain = route.elevationGainMeters.map { Measurement(value: $0, unit: .meters) }
    }

    var subtitle: String {
        let distance = unitSystem.distance(fromMeters: self.distance.converted(to: .meters).value)
            .formatted(.number.precision(.fractionLength(1)))
        guard let elevationGain else { return "\(distance) \(unitSystem.distanceLabel)" }
        let gain = unitSystem.elevation(fromMeters: elevationGain.converted(to: .meters).value)
            .formatted(.number.precision(.fractionLength(0)))
        return "\(distance) \(unitSystem.distanceLabel) · \(gain) \(unitSystem.elevationLabel) gain"
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(subtitle)")
    }

    /// As `RideEntity.attributeSet`: the line Spotlight shows beneath the name (#819).
    var attributeSet: CSSearchableItemAttributeSet {
        let attributes = defaultAttributeSet
        attributes.contentDescription = subtitle
        return attributes
    }
}

/// Library routes, most recently imported first, from `PersistenceClient.fetchRoutes`.
/// `EnumerableEntityQuery` is Shortcuts' "Find Routes": the framework filters `allEntities()`
/// in memory, which suits a library that the picker already lists in full.
struct RouteEntityQuery: EntityStringQuery, EnumerableEntityQuery, IndexedEntityQuery {
    // AppIntents declares a `@Dependency` too; this is swift-dependencies'.
    @Dependencies.Dependency(\.persistenceClient) private var persistenceClient

    func entities(for identifiers: [UUID]) async throws -> [RouteEntity] {
        // One fetch for any number of ids, and one that can't return a Strava route.
        let wanted = Set(identifiers)
        return try await routes().filter { wanted.contains($0.id) }
    }

    func allEntities() async throws -> [RouteEntity] {
        try await routes()
    }

    func suggestedEntities() async throws -> [RouteEntity] {
        try await routes()
    }

    func entities(matching string: String) async throws -> [RouteEntity] {
        try await routes().filter { $0.name.localizedStandardContains(string) }
    }

    // The system's reindex (#529), as `RideEntityQuery`'s.
    func reindexEntities(for identifiers: [UUID], indexDescription: CSSearchableIndexDescription) async throws {
        await persistenceClient.rebuildSearchIndex()
        await persistenceClient.waitForSearchIndex()
    }

    func reindexAllEntities(indexDescription: CSSearchableIndexDescription) async throws {
        await persistenceClient.rebuildSearchIndex()
        await persistenceClient.waitForSearchIndex()
    }

    private func routes() async throws -> [RouteEntity] {
        @SharedReader(.appPreferences) var preferences
        let unitSystem = preferences.preferredUnit
        return try await persistenceClient.fetchRoutes().map { RouteEntity($0, unitSystem: unitSystem) }
    }
}
