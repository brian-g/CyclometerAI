import AppIntents
import ComposableArchitecture
import Foundation

/// A finished ride, as Shortcuts, Siri and Spotlight see it (PRD §8.11). A view of the row,
/// never a copy: the system keeps only `id` and asks `RideEntityQuery` for the rest each time.
struct RideEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(
        name: "Ride",
        numericFormat: "\(placeholder: .int) rides"
    )
    static let defaultQuery = RideEntityQuery()

    let id: UUID
    @Property(title: "Title") var title: String
    @Property(title: "Start Date") var startDate: Date
    @Property(title: "Distance") var distance: Measurement<UnitLength>
    @Property(title: "Duration") var duration: Measurement<UnitDuration>
    /// The rider's units when the ride was resolved, for `displayRepresentation` only.
    let unitSystem: UnitSystem

    init(_ ride: RideListSummary, unitSystem: UnitSystem) {
        self.id = ride.id
        self.unitSystem = unitSystem
        // As S14's row names it: a ride recorded before S10, or closed out at launch, has a ""
        // title, which would show blank and never match a search.
        self.title = ride.title.isEmpty ? "Ride" : ride.title
        self.startDate = ride.startedAt
        self.distance = Measurement(value: ride.distanceMeters, unit: .meters)
        self.duration = Measurement(value: ride.durationSeconds, unit: .seconds)
    }

    var displayRepresentation: DisplayRepresentation {
        let date = startDate.formatted(date: .abbreviated, time: .omitted)
        let distance = unitSystem.distance(fromMeters: self.distance.converted(to: .meters).value)
            .formatted(.number.precision(.fractionLength(1)))
        // As S14's row shows it.
        let duration = Duration.seconds(self.duration.converted(to: .seconds).value)
            .formatted(.time(pattern: .hourMinute(padHourToLength: 1, roundSeconds: .down)))
        return DisplayRepresentation(
            title: "\(title)",
            subtitle: "\(date) · \(distance) \(unitSystem.distanceLabel) · \(duration)"
        )
    }
}

/// Finished rides, newest first, from `PersistenceClient.fetchRides`. Its `EntityPropertyQuery`
/// on start date is Shortcuts' "Find Rides", which is also how a shortcut picks a ride by day.
struct RideEntityQuery: EntityStringQuery, EntityPropertyQuery {
    /// How many of the newest rides a picker offers before the rider searches.
    static let suggestedCount = 10

    // AppIntents declares a `@Dependency` too; these are swift-dependencies'.
    @Dependencies.Dependency(\.persistenceClient) private var persistenceClient
    @Dependencies.Dependency(\.calendar) private var calendar

    func entities(for identifiers: [UUID]) async throws -> [RideEntity] {
        let wanted = Set(identifiers)
        return try await rides().filter { wanted.contains($0.id) }
    }

    func suggestedEntities() async throws -> [RideEntity] {
        Array(try await rides().prefix(Self.suggestedCount))
    }

    func entities(matching string: String) async throws -> [RideEntity] {
        try await rides().filter { $0.title.localizedStandardContains(string) }
    }

    static var properties: QueryProperties {
        QueryProperties {
            Property(\RideEntity.$startDate) {
                EqualToComparator { RideDateComparator.onDay($0) }
                LessThanComparator { RideDateComparator.before($0) }
                GreaterThanComparator { RideDateComparator.after($0) }
                IsBetweenComparator { RideDateComparator.between($0, $1) }
            }
        }
    }

    static var sortingOptions: SortingOptions {
        SortingOptions {
            SortableBy(\RideEntity.$startDate)
        }
    }

    func entities(
        matching comparators: [RideDateComparator],
        mode: ComparatorMode,
        sortedBy: [Sort<RideEntity>],
        limit: Int?
    ) async throws -> [RideEntity] {
        // Start date is the only sort. `EntityQuerySort` has no public initializer, so the
        // tests drive the overload below.
        try await entities(
            matching: comparators, mode: mode,
            oldestFirst: sortedBy.first?.order == .ascending, limit: limit
        )
    }

    func entities(
        matching comparators: [RideDateComparator],
        mode: ComparatorMode,
        oldestFirst: Bool,
        limit: Int?
    ) async throws -> [RideEntity] {
        var matches = try await rides().filter { ride in
            let results = comparators.lazy.map { $0.matches(ride.startDate, in: calendar) }
            // No filter at all finds every ride, in either mode.
            return comparators.isEmpty || (mode == .or ? results.contains(true) : !results.contains(false))
        }
        // `fetchRides` is newest first already.
        if oldestFirst { matches.reverse() }
        return limit.map { Array(matches.prefix($0)) } ?? matches
    }

    private func rides() async throws -> [RideEntity] {
        @SharedReader(.appPreferences) var preferences
        let unitSystem = preferences.preferredUnit
        return try await persistenceClient.fetchRides().map { RideEntity($0, unitSystem: unitSystem) }
    }
}

/// One condition on a ride's start date, as Shortcuts' "Find Rides" builds it.
enum RideDateComparator: Equatable, Sendable {
    /// Shortcuts' "is": the same calendar day, since no ride starts at the exact instant asked.
    case onDay(Date)
    case before(Date)
    case after(Date)
    case between(Date, Date)

    func matches(_ date: Date, in calendar: Calendar) -> Bool {
        switch self {
        case .onDay(let day): calendar.isDate(date, inSameDayAs: day)
        case .before(let bound): date < bound
        case .after(let bound): date > bound
        case .between(let lower, let upper): lower <= date && date <= upper
        }
    }
}
