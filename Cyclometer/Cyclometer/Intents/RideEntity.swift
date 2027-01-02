@preconcurrency import AppIntents
import ComposableArchitecture
import CoreSpotlight
import Foundation

/// A finished ride, as Shortcuts, Siri and Spotlight see it (PRD §8.11). A view of the row,
/// never a copy: the system keeps only `id` and asks `RideEntityQuery` for the rest each time.
/// Spotlight indexes its display representation, kept by `EntitySearchIndex` (#529).
struct RideEntity: IndexedEntity {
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
    // Each is nil when the ride didn't record it, never 0 (#818): see `RideListSummary`. Elevation,
    // route and vehicle passes are nil for an indoor ride too, as S15 hides them (#831).
    @Property(title: "Elevation Gain") var elevationGain: Measurement<UnitLength>?
    @Property(title: "Elevation Loss") var elevationLoss: Measurement<UnitLength>?
    @Property(title: "Average Speed") var averageSpeed: Measurement<UnitSpeed>?
    @Property(title: "Max Speed") var maxSpeed: Measurement<UnitSpeed>?
    @Property(title: "Average Cadence (rpm)") var averageCadence: Int?
    @Property(title: "Max Cadence (rpm)") var maxCadence: Int?
    @Property(title: "Route") var routeName: String?
    @Property(title: "Vehicle Passes") var vehiclePasses: Int?
    /// The rider's units when the ride was resolved, for `displayRepresentation` only.
    let unitSystem: UnitSystem
    /// The map image as `EntitySearchIndex` read it, for `attributeSet` only. Nil everywhere else.
    let indexedMapImage: Data?

    init(_ ride: RideListSummary, unitSystem: UnitSystem, indexedMapImage: Data? = nil) {
        self.id = ride.id
        self.unitSystem = unitSystem
        self.indexedMapImage = indexedMapImage
        // As S14's row names it: a ride recorded before S10, or closed out at launch, has a ""
        // title, which would show blank and never match a search.
        self.title = ride.title.isEmpty ? "Ride" : ride.title
        self.startDate = ride.startedAt
        self.distance = Measurement(value: ride.distanceMeters, unit: .meters)
        self.duration = Measurement(value: ride.durationSeconds, unit: .seconds)
        self.averageSpeed = ride.averageSpeedMPS.map { Measurement(value: $0, unit: .metersPerSecond) }
        self.maxSpeed = ride.maxSpeedMPS.map { Measurement(value: $0, unit: .metersPerSecond) }
        self.averageCadence = ride.averageCadenceRPM
        self.maxCadence = ride.maxCadenceRPM
        let outdoorRide = ride.isIndoor ? nil : ride
        self.elevationGain = outdoorRide?.ascentMeters.map { Measurement(value: $0, unit: .meters) }
        self.elevationLoss = outdoorRide?.descentMeters.map { Measurement(value: $0, unit: .meters) }
        self.routeName = outdoorRide?.routeName
        self.vehiclePasses = outdoorRide?.vehiclePassCount
    }

    /// What tells two rides with the same title apart: date, distance, duration, and elevation
    /// gain when the entity has one.
    var subtitle: String {
        let date = startDate.formatted(date: .abbreviated, time: .omitted)
        let distance = unitSystem.distance(fromMeters: self.distance.converted(to: .meters).value)
            .formatted(.number.precision(.fractionLength(1)))
        // As S14's row shows it.
        let duration = Duration.seconds(self.duration.converted(to: .seconds).value)
            .formatted(.time(pattern: .hourMinute(padHourToLength: 1, roundSeconds: .down)))
        let stats = "\(date) · \(distance) \(unitSystem.distanceLabel) · \(duration)"
        guard let elevationGain else { return stats }
        let gain = unitSystem.elevation(fromMeters: elevationGain.converted(to: .meters).value)
            .formatted(.number.precision(.fractionLength(0)))
        return "\(stats) · \(gain) \(unitSystem.elevationLabel) gain"
    }

    var displayRepresentation: DisplayRepresentation {
        // The image is read only when the system asks for it, so a list of rides stays cheap.
        DisplayRepresentation(title: "\(title)", subtitle: "\(subtitle)", image: { [id] in
            await Self.mapImage(for: id)
        })
    }

    /// The framework indexes the subtitle under a key Spotlight doesn't draw (#819).
    /// `contentDescription` is the line it shows beneath a title. Nor does indexing run
    /// `displayRepresentation`'s image closure, so the image is handed over as data.
    var attributeSet: CSSearchableItemAttributeSet {
        let attributes = defaultAttributeSet
        attributes.contentDescription = subtitle
        attributes.thumbnailData = indexedMapImage
        return attributes
    }

    /// S14's map thumbnail. The light one: an entity has one image for both appearances. Nil, which
    /// shows the app's icon, for a ride with no track, one not rendered yet, and a failed read.
    static func mapImage(for id: UUID) async -> DisplayRepresentation.Image? {
        await mapImageData(for: id).map { DisplayRepresentation.Image(data: $0) }
    }

    static func mapImageData(for id: UUID) async -> Data? {
        // AppIntents declares a `@Dependency` too; this is swift-dependencies'.
        @Dependencies.Dependency(\.persistenceClient) var persistenceClient
        return try? await persistenceClient.fetchRideMapThumbnail(id)?.light
    }
}

/// Finished rides, newest first, from `PersistenceClient.fetchRides`. Its `EntityPropertyQuery`
/// on start date is Shortcuts' "Find Rides", which is also how a shortcut picks a ride by day.
struct RideEntityQuery: EntityStringQuery, EntityPropertyQuery, IndexedEntityQuery {
    /// How many of the newest rides a picker offers before the rider searches.
    static let suggestedCount = 10

    // AppIntents declares a `@Dependency` too; these are swift-dependencies'.
    @Dependencies.Dependency(\.persistenceClient) private var persistenceClient
    @Dependencies.Dependency(\.calendar) private var calendar

    // One row per id, not the whole history: this runs on every Spotlight tap. An unknown id or a
    // ride still in progress is dropped, as `fetchRides` would.
    func entities(for identifiers: [UUID]) async throws -> [RideEntity] {
        let unitSystem = Self.unitSystem()
        var found: [RideEntity] = []
        for id in Set(identifiers) {
            if let ride = try await persistenceClient.fetchRideSummary(id) {
                found.append(RideEntity(ride, unitSystem: unitSystem))
            }
        }
        return found
    }

    func suggestedEntities() async throws -> [RideEntity] {
        Array(try await rides().prefix(Self.suggestedCount))
    }

    func entities(matching string: String) async throws -> [RideEntity] {
        try await rides().filter { $0.title.localizedStandardContains(string) }
    }

    // Stored with the builder as the initial value: the App Intents metadata extractor reads that
    // expression at build time, and Xcode 27.1's rejects a computed property returning it.
    static let properties = QueryProperties {
        Property(\RideEntity.$startDate) {
            EqualToComparator { RideDateComparator.onDay($0) }
            LessThanComparator { RideDateComparator.before($0) }
            GreaterThanComparator { RideDateComparator.after($0) }
            IsBetweenComparator { RideDateComparator.between($0, $1) }
        }
    }

    static let sortingOptions = SortingOptions {
        SortableBy(\RideEntity.$startDate)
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

    // The system's reindex (#529). Both rebuild rides and routes: one path, and cheap at a
    // library's size. Each returns once the rebuild has landed, not just been queued.
    func reindexEntities(for identifiers: [UUID], indexDescription: CSSearchableIndexDescription) async throws {
        await persistenceClient.rebuildSearchIndex()
        await persistenceClient.waitForSearchIndex()
    }

    func reindexAllEntities(indexDescription: CSSearchableIndexDescription) async throws {
        await persistenceClient.rebuildSearchIndex()
        await persistenceClient.waitForSearchIndex()
    }

    private func rides() async throws -> [RideEntity] {
        let unitSystem = Self.unitSystem()
        return try await persistenceClient.fetchRides().map { RideEntity($0, unitSystem: unitSystem) }
    }

    private static func unitSystem() -> UnitSystem {
        @SharedReader(.appPreferences) var preferences
        return preferences.preferredUnit
    }
}

/// One condition on a ride's start date, as Shortcuts' "Find Rides" builds it. Every bound is a
/// calendar day, not an instant: a rider picks rides by day, and a date typed without a time
/// could otherwise arrive as midnight and drop the end day's rides from "between".
enum RideDateComparator: Equatable, Sendable {
    /// Shortcuts' "is".
    case onDay(Date)
    /// Before that day starts.
    case before(Date)
    /// After that day ends.
    case after(Date)
    /// From the first day's start to the last day's end, both days included, in either order.
    case between(Date, Date)

    func matches(_ date: Date, in calendar: Calendar) -> Bool {
        let start = { calendar.startOfDay(for: $0) }
        let end = { (day: Date) in calendar.date(byAdding: .day, value: 1, to: start(day)) ?? day }
        switch self {
        case .onDay(let day): return calendar.isDate(date, inSameDayAs: day)
        case .before(let day): return date < start(day)
        case .after(let day): return date >= end(day)
        case .between(let first, let last):
            return start(min(first, last)) <= date && date < end(max(first, last))
        }
    }
}
