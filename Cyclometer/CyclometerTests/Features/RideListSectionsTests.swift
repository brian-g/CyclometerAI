import Foundation
import Testing
@testable import Cyclometer

/// S14's date groups (#813, UX.md §S14), against fixed days in UTC.
@MainActor
@Suite("Rides list date groups")
struct RideListSectionsTests {
    private typealias Fixtures = RideQueryTests

    /// Titles over the start dates of their rides.
    private struct Group: Equatable {
        let title: String
        let dates: [Date]
        init(_ title: String, _ dates: [Date]) {
            self.title = title
            self.dates = dates
        }
    }

    private static func groups(_ dates: [Date], now: Date, calendar: Calendar = Fixtures.calendar()) -> [Group] {
        let periods = RideListPeriods(now: now, calendar: calendar)
        return periods.sections(of: dates.map { Fixtures.ride($0) }).map { section in
            Group(periods.title(of: section.id), section.rides.map(\.startedAt))
        }
    }

    @Test("each ride is in the first group it matches, newest first, and empty groups are left out")
    func groupsInOrder() {
        // Saturday 28 November 2026; the week began on Sunday the 22nd.
        let now = Fixtures.saturday
        let today = Fixtures.date(2026, 11, 28, 8), monday = Fixtures.date(2026, 11, 23)
        let lastWeek = Fixtures.date(2026, 11, 17)
        let early = Fixtures.date(2026, 11, 10), first = Fixtures.date(2026, 11, 1)
        let september = Fixtures.date(2026, 9, 30, 23, 59)
        let december = Fixtures.date(2025, 12, 31, 23), decemberFirst = Fixtures.date(2025, 12, 1)
        let dates = [today, monday, lastWeek, early, first, september, december, decemberFirst]

        let groups = Self.groups(dates, now: now)
        #expect(groups == [
            Group("This Week", [today, monday]),
            Group("Last Week", [lastWeek]),
            Group("Earlier This Month", [early, first]),
            Group("September", [september]),
            Group("December 2025", [december, decemberFirst]),
        ])
        #expect(groups.flatMap(\.dates) == dates)
    }

    @Test("no rides, no groups")
    func empty() {
        #expect(Self.groups([], now: Fixtures.saturday).isEmpty)
    }

    /// Sunday 22 November ends the week that starts on Monday, and starts the one that starts on Sunday.
    @Test("the week starts on the calendar's first weekday", arguments: [(1, "This Week"), (2, "Last Week")])
    func firstWeekday(_ weekday: Int, _ title: String) {
        let sunday = Fixtures.date(2026, 11, 22, 10)
        let groups = Self.groups([sunday], now: Fixtures.saturday, calendar: Fixtures.calendar(firstWeekday: weekday))
        #expect(groups == [Group(title, [sunday])])
    }

    @Test("a group starts at its first instant; the moment before is the next group's")
    func boundaries() {
        let week = Fixtures.date(2026, 11, 22), previous = Fixtures.date(2026, 11, 15), month = Fixtures.date(2026, 11, 1)
        func before(_ date: Date) -> Date { date.addingTimeInterval(-1) }
        #expect(Self.groups([week, before(week), previous, before(previous), month, before(month)], now: Fixtures.saturday) == [
            Group("This Week", [week]),
            Group("Last Week", [before(week), previous]),
            Group("Earlier This Month", [before(previous), month]),
            Group("October", [before(month)]),
        ])
    }

    /// Wednesday 4 November 2026: this week began on the 1st, so last week is all October.
    @Test("last week's rides from the previous month are under Last Week, the rest under the month's name")
    func lastWeekInPreviousMonth() {
        let lastWeek = Fixtures.date(2026, 10, 27), october = Fixtures.date(2026, 10, 20)
        #expect(Self.groups([lastWeek, october], now: Fixtures.date(2026, 11, 4)) == [
            Group("Last Week", [lastWeek]), Group("October", [october]),
        ])
    }

    /// Friday 2 January 2026: the week began on Sunday 28 December.
    @Test("a week across New Year holds both years' rides, and the old year's months carry the year")
    func weekAcrossNewYear() {
        let january = Fixtures.date(2026, 1, 1), december = Fixtures.date(2025, 12, 29)
        let lastWeek = Fixtures.date(2025, 12, 22), earlier = Fixtures.date(2025, 12, 20)
        #expect(Self.groups([january, december, lastWeek, earlier], now: Fixtures.date(2026, 1, 2)) == [
            Group("This Week", [january, december]),
            Group("Last Week", [lastWeek]),
            Group("December 2025", [earlier]),
        ])
    }

    @Test("a ride dated in the future, after the clock was set back, is under This Week")
    func futureRide() {
        let future = Fixtures.date(2027, 2, 1)
        #expect(Self.groups([future], now: Fixtures.saturday) == [Group("This Week", [future])])
    }

    @Test("month names follow the calendar's locale")
    func localeMonthNames() {
        var calendar = Fixtures.calendar()
        calendar.locale = Locale(identifier: "de_DE")
        let groups = Self.groups([Fixtures.date(2026, 10, 5), Fixtures.date(2025, 12, 5)], now: Fixtures.saturday, calendar: calendar)
        #expect(groups.map(\.title) == ["Oktober", "Dezember 2025"])
    }

    @Test("the week matches the one Siri's ride totals count")
    func agreesWithSiri() {
        let dates = (0..<21).map { Fixtures.saturday.addingTimeInterval(-Double($0) * 86_400) }
        let rides = dates.map { Fixtures.ride($0) }
        let calendar = Fixtures.calendar(firstWeekday: 2)
        let sections = RideListPeriods(now: Fixtures.saturday, calendar: calendar).sections(of: rides)
        for (id, period) in [(RideListSection.Period.thisWeek, RidePeriod.thisWeek), (.lastWeek, .lastWeek)] {
            let totals = RideTotals(rides: rides, in: period.interval(containing: Fixtures.saturday, in: calendar))
            #expect(sections.first { $0.id == id }?.rides.count == totals.count)
        }
    }
}
