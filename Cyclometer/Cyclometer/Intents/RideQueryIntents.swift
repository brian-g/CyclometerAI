import AppIntents
import ComposableArchitecture
import Foundation

// Spoken answers about rides (PRD §8.11, #526): the ride in progress, the last ride, and totals for
// this or last week, month or year. Dialogs only, no snippets. They read; they never change the store.
// App target only: the widget extension compiles none of this.

/// What a query intent answers with. Plain strings, so tests read exactly what Siri says.
///
/// Distance and speed go through `UnitSystem`'s spoken helpers, the ones the dashboard's
/// VoiceOver reading uses, so the numbers round as the dashboard shows them, with the units
/// written in full ("kilometers per hour", never "km/h" read letter by letter). Time is hours and
/// minutes, rounded down: a dashboard showing 52:40 says "52 minutes".
enum RideQueryDialog {
    /// "18.4 kilometers in 52 minutes, averaging 21.2 kilometers per hour."
    static func currentStats(_ ride: IntentRideSnapshot, unit: UnitSystem) -> String {
        let distance = unit.spokenDistance(fromMeters: ride.distance.converted(to: .meters).value)
        let time = spokenTime(seconds: TimeInterval(ride.elapsed.components.seconds))
        let speed = unit.spokenSpeed(fromMPS: ride.averageSpeed.converted(to: .metersPerSecond).value)
        return "\(distance) in \(time), averaging \(speed)."
    }

    /// "Your last ride was 42.3 kilometers in 1 hour, 52 minutes, on Saturday."
    static func lastRide(_ ride: RideListSummary, unit: UnitSystem, now: Date, calendar: Calendar) -> String {
        let distance = unit.spokenDistance(fromMeters: ride.distanceMeters)
        let time = spokenTime(seconds: ride.durationSeconds)
        return "Your last ride was \(distance) in \(time), \(day(of: ride.startedAt, now: now, calendar: calendar))."
    }

    /// "This week: 3 rides, 96.0 kilometers in 4 hours, 10 minutes." With no rides, "You haven't
    /// ridden this week." or "You didn't ride last month.", in the tense of the period, whichever
    /// metric was asked for. One metric alone: "This week: 96.0 kilometers over 3 rides."
    static func totals(
        _ totals: RideTotals, metric: RideTotalsMetric = .summary, period: RidePeriod, unit: UnitSystem
    ) -> String {
        guard totals.count > 0 else {
            return period.isCurrent ? "You haven't ridden \(period.name)." : "You didn't ride \(period.name)."
        }
        let rides = rideCount(totals.count)
        let distance = unit.spokenDistance(fromMeters: totals.distanceMeters)
        let time = spokenTime(seconds: totals.durationSeconds)
        let answer = switch metric {
        case .summary: "\(rides), \(distance) in \(time)."
        case .distance: "\(distance) over \(rides)."
        case .time: "\(time) over \(rides)."
        case .elevationGain: elevationGain(totals, unit: unit)
        }
        return "\(period.name.prefix(1).uppercased() + period.name.dropFirst()): \(answer)"
    }

    /// "15,992 feet of climbing over 48 rides." Rides that recorded no altitude aren't in the total,
    /// and the answer says so: "… over 46 rides. 2 rides without elevation weren't counted."
    private static func elevationGain(_ totals: RideTotals, unit: UnitSystem) -> String {
        guard totals.ascentRideCount > 0 else {
            return "no elevation recorded on \(rideCount(totals.count))."
        }
        let gain = unit.spokenElevation(fromMeters: totals.ascentMeters)
        let answer = "\(gain) of climbing over \(rideCount(totals.ascentRideCount))."
        let uncounted = totals.count - totals.ascentRideCount
        guard uncounted > 0 else { return answer }
        return "\(answer) \(rideCount(uncounted)) without elevation \(uncounted == 1 ? "wasn't" : "weren't") counted."
    }

    private static func rideCount(_ count: Int) -> String {
        count == 1 ? "1 ride" : "\(count.formatted()) rides"
    }

    /// "1 hour, 52 minutes", "52 minutes", "1 hour". Seconds are dropped, never rounded up.
    static func spokenTime(seconds: TimeInterval) -> String {
        Duration.seconds(max(seconds, 0)).formatted(.units(
            allowed: [.hours, .minutes],
            width: .wide,
            fractionalPart: .hide(rounded: .down)
        ))
    }

    /// When a past ride was: "today", "yesterday", "on Saturday" within the last six days, and the
    /// date beyond that ("on November 12", with the year once it isn't this year). A bare weekday
    /// for a ride three weeks old would name the wrong Saturday.
    static func day(of date: Date, now: Date, calendar: Calendar) -> String {
        let days = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)
        ).day ?? .max
        var style = Date.FormatStyle(
            locale: calendar.locale ?? .autoupdatingCurrent, calendar: calendar, timeZone: calendar.timeZone
        )
        switch days {
        case 0: return "today"
        case 1: return "yesterday"
        case 2...6: return "on \(date.formatted(style.weekday(.wide)))"
        default:
            style = style.month(.wide).day()
            if !calendar.isDate(date, equalTo: now, toGranularity: .year) { style = style.year() }
            return "on \(date.formatted(style))"
        }
    }
}

/// A calendar period for ride totals: this or last week, month or year, in the device calendar, so
/// a week starts on the rider's first weekday. Raw values are what Shortcuts stores: never rename them.
enum RidePeriod: String, AppEnum {
    case thisWeek, thisMonth, thisYear, lastWeek, lastMonth, lastYear

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Period"
    /// Lowercase, as the phrase reads it: "How far have I ridden last month".
    static let caseDisplayRepresentations: [RidePeriod: DisplayRepresentation] = [
        .thisWeek: "this week",
        .thisMonth: "this month",
        .thisYear: "this year",
        .lastWeek: "last week",
        .lastMonth: "last month",
        .lastYear: "last year",
    ]

    /// As the dialog says it: "this week", "last month".
    var name: String {
        switch self {
        case .thisWeek: "this week"
        case .thisMonth: "this month"
        case .thisYear: "this year"
        case .lastWeek: "last week"
        case .lastMonth: "last month"
        case .lastYear: "last year"
        }
    }

    /// The period containing today, rather than the one before it.
    var isCurrent: Bool {
        switch self {
        case .thisWeek, .thisMonth, .thisYear: true
        case .lastWeek, .lastMonth, .lastYear: false
        }
    }

    private var component: Calendar.Component {
        switch self {
        case .thisWeek, .lastWeek: .weekOfYear
        case .thisMonth, .lastMonth: .month
        case .thisYear, .lastYear: .year
        }
    }

    /// The period as `[start, end)`: the one containing `now`, or the one just before it.
    func interval(containing now: Date, in calendar: Calendar) -> DateInterval {
        let empty = DateInterval(start: now, duration: 0)
        guard let current = calendar.dateInterval(of: component, for: now) else { return empty }
        if isCurrent { return current }
        // The instant before this period starts is the last one of the period before.
        return calendar.dateInterval(of: component, for: current.start.addingTimeInterval(-1)) ?? empty
    }
}

/// What ride totals answer with. Raw values are what Shortcuts stores: never rename them.
enum RideTotalsMetric: String, AppEnum {
    case summary, distance, time, elevationGain

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Metric"
    /// Lowercase, as the Shortcuts action reads it: "Get ride elevation gain for last month".
    static let caseDisplayRepresentations: [RideTotalsMetric: DisplayRepresentation] = [
        .summary: "summary",
        .distance: "distance",
        .time: "time",
        .elevationGain: "elevation gain",
    ]
}

/// Finished rides that started in a period, counted and summed.
struct RideTotals: Equatable, Sendable {
    var count: Int
    var distanceMeters: Double
    var durationSeconds: TimeInterval
    /// S15's ascent, summed over the `ascentRideCount` rides it shows one for: those that recorded
    /// altitude, apart from indoor rides, whose altitude is only drift (#831).
    var ascentMeters: Double
    var ascentRideCount: Int

    init(
        count: Int, distanceMeters: Double, durationSeconds: TimeInterval,
        ascentMeters: Double = 0, ascentRideCount: Int = 0
    ) {
        self.count = count
        self.distanceMeters = distanceMeters
        self.durationSeconds = durationSeconds
        self.ascentMeters = ascentMeters
        self.ascentRideCount = ascentRideCount
    }

    /// A ride belongs to the period it started in. Half-open: a ride starting at the next period's
    /// first instant is the next period's (`DateInterval.contains` would count it in both).
    init(rides: [RideListSummary], in period: DateInterval) {
        let inPeriod = rides.filter { period.start <= $0.startedAt && $0.startedAt < period.end }
        let ascents = inPeriod.filter { !$0.isIndoor }.compactMap(\.ascentMeters)
        self.init(
            count: inPeriod.count,
            distanceMeters: inPeriod.reduce(0) { $0 + $1.distanceMeters },
            durationSeconds: inPeriod.reduce(0) { $0 + $1.durationSeconds },
            ascentMeters: ascents.reduce(0, +),
            ascentRideCount: ascents.count
        )
    }
}

/// Why a query had nothing to answer with. Siri speaks the message.
enum RideQueryError: Error, Equatable, CustomLocalizedStringResourceConvertible {
    case noRides

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .noRides: "You haven't finished a ride yet."
        }
    }
}

/// The reads behind the query intents, from the live dependencies, so tests can drive them with
/// mocks. `PersistenceClient` works on a background launch (PRD §8.11 Architecture).
enum RideQuery {
    /// The rider's units, as S12 sets them.
    static var unitSystem: UnitSystem {
        @SharedReader(.appPreferences) var preferences
        return preferences.preferredUnit
    }

    /// The ride in progress, recording or paused, from the app's store.
    @MainActor
    static func currentRide(_ center: any IntentCommandCenterProtocol) throws -> IntentRideSnapshot {
        guard let ride = center.ride else { throw RideControlError.noRide }
        return ride
    }

    /// The most recent finished ride.
    static func lastRide() async throws -> RideListSummary {
        // AppIntents declares a `@Dependency` too; these are swift-dependencies'.
        @Dependencies.Dependency(\.persistenceClient) var persistenceClient
        // `fetchRides` is finished rides only, newest first.
        guard let ride = try await persistenceClient.fetchRides().first else { throw RideQueryError.noRides }
        return ride
    }

    /// Finished rides in `period`, counted from today.
    static func totals(for period: RidePeriod) async throws -> RideTotals {
        @Dependencies.Dependency(\.persistenceClient) var persistenceClient
        @Dependencies.Dependency(\.date.now) var now
        @Dependencies.Dependency(\.calendar) var calendar
        return RideTotals(
            rides: try await persistenceClient.fetchRides(),
            in: period.interval(containing: now, in: calendar)
        )
    }
}

struct GetCurrentRideStatsIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Current Ride Stats"
    static let description = IntentDescription(
        "Tells you the distance, time and average speed of the ride in progress."
    )

    @AppDependency private var commandCenter: any IntentCommandCenterProtocol

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let ride = try await RideQuery.currentRide(commandCenter)
        return .result(dialog: "\(RideQueryDialog.currentStats(ride, unit: RideQuery.unitSystem))")
    }
}

struct GetLastRideIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Last Ride"
    static let description = IntentDescription("Returns your most recent finished ride, and tells you about it.")

    func perform() async throws -> some IntentResult & ReturnsValue<RideEntity> & ProvidesDialog {
        @Dependencies.Dependency(\.date.now) var now
        @Dependencies.Dependency(\.calendar) var calendar
        let ride = try await RideQuery.lastRide()
        let unit = RideQuery.unitSystem
        return .result(
            value: RideEntity(ride, unitSystem: unit),
            dialog: "\(RideQueryDialog.lastRide(ride, unit: unit, now: now, calendar: calendar))"
        )
    }
}

struct GetRideTotalsIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Ride Totals"
    static let description = IntentDescription(
        "Tells you how many rides, how far, how long or how much you climbed this or last week, month or year."
    )

    @Parameter(title: "Period", default: .thisWeek)
    var period: RidePeriod

    /// Shortcuts saved before this existed (#820) keep the summary they had.
    @Parameter(title: "Metric", default: .summary)
    var metric: RideTotalsMetric

    init() {}

    /// For an App Shortcut whose phrase asks for one metric.
    init(metric: RideTotalsMetric) {
        self.metric = metric
    }

    static var parameterSummary: some ParameterSummary {
        Summary("Get ride \(\.$metric) for \(\.$period)")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let totals = try await RideQuery.totals(for: period)
        let answer = RideQueryDialog.totals(totals, metric: metric, period: period, unit: RideQuery.unitSystem)
        return .result(dialog: "\(answer)")
    }
}
