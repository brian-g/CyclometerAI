import Foundation

/// One date group of S14's list (#813): its period, and the rides that started in it, newest first.
struct RideListSection: Equatable, Identifiable {
    enum Period: Hashable {
        case thisWeek
        case lastWeek
        /// The current month's rides from before last week.
        case earlierThisMonth
        /// A calendar month, by its first instant.
        case month(start: Date, isCurrentYear: Bool)
    }

    let id: Period
    var rides: [RideListSummary]
}

/// Where S14's date groups begin, for one day and calendar (#813, UX.md §S14). The boundaries are
/// `RidePeriod`'s, so the list and Siri agree on what "this week" means.
struct RideListPeriods: Equatable {
    private let calendar: Calendar
    private let thisWeekStart: Date
    private let lastWeekStart: Date
    private let thisMonthStart: Date
    private let thisYearStart: Date

    init(now: Date, calendar: Calendar) {
        func start(_ period: RidePeriod) -> Date { period.interval(containing: now, in: calendar).start }
        self.calendar = calendar
        thisWeekStart = start(.thisWeek)
        lastWeekStart = start(.lastWeek)
        thisMonthStart = start(.thisMonth)
        thisYearStart = start(.thisYear)
    }

    /// Groups `rides`, which come newest first, as `fetchRides` sorts them. Each ride is in the
    /// first group it matches, and only groups with rides are returned.
    func sections(of rides: [RideListSummary]) -> [RideListSection] {
        var sections: [RideListSection] = []
        for ride in rides {
            // The list reads this on every render, so a month is worked out once, not per ride.
            if let last = sections.last?.id, starts(last, onOrBefore: ride.startedAt) {
                sections[sections.count - 1].rides.append(ride)
            } else {
                sections.append(RideListSection(id: period(of: ride.startedAt), rides: [ride]))
            }
        }
        return sections
    }

    /// Whether a ride no newer than the ones already in `period` still belongs to it.
    private func starts(_ period: RideListSection.Period, onOrBefore date: Date) -> Bool {
        switch period {
        case .thisWeek: thisWeekStart <= date
        case .lastWeek: lastWeekStart <= date
        case .earlierThisMonth: thisMonthStart <= date
        case .month(let start, _): start <= date
        }
    }

    /// A ride dated after this week, from a clock since set back, counts as this week's.
    private func period(of date: Date) -> RideListSection.Period {
        if thisWeekStart <= date { return .thisWeek }
        if lastWeekStart <= date { return .lastWeek }
        if thisMonthStart <= date { return .earlierThisMonth }
        let start = calendar.dateInterval(of: .month, for: date)?.start ?? date
        return .month(start: start, isCurrentYear: thisYearStart <= start)
    }

    /// The group's header: "This Week", "November", or "December 2025" for a prior year.
    func title(of period: RideListSection.Period) -> String {
        switch period {
        case .thisWeek: return String(localized: "This Week", comment: "Header over the current week's rides")
        case .lastWeek: return String(localized: "Last Week", comment: "Header over the previous week's rides")
        case .earlierThisMonth:
            return String(localized: "Earlier This Month", comment: "Header over this month's rides from before last week")
        case .month(let start, let isCurrentYear):
            let style = Date.FormatStyle(
                locale: calendar.locale ?? .autoupdatingCurrent, calendar: calendar, timeZone: calendar.timeZone
            ).month(.wide)
            return start.formatted(isCurrentYear ? style : style.year())
        }
    }
}
