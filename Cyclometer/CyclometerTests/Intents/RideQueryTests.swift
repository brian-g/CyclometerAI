import AppIntents
import ComposableArchitecture
import Foundation
import Testing
@testable import Cyclometer

/// What the ride query intents say, and which rides they count (#526).
@MainActor
@Suite("Ride query intents")
struct RideQueryTests {
    static func calendar(firstWeekday: Int = 1) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.locale = Locale(identifier: "en_US")
        calendar.firstWeekday = firstWeekday
        return calendar
    }

    /// `y-M-d H:m` in UTC.
    static func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        calendar().date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    /// 2026-11-28 09:00 UTC, a Saturday.
    static let saturday = date(2026, 11, 28, 9)

    static func ride(
        _ startedAt: Date, meters: Double = 20_000, seconds: TimeInterval = 3_600, ascent: Double? = nil
    ) -> RideListSummary {
        RideListSummary(id: UUID(), title: "Ride", startedAt: startedAt, distanceMeters: meters,
                        durationSeconds: seconds, ascentMeters: ascent)
    }

    static func snapshot(meters: Double, seconds: Int64, mps: Double) -> IntentRideSnapshot {
        IntentRideSnapshot(
            status: .recording,
            distance: Measurement(value: meters, unit: .meters),
            elapsed: .seconds(seconds),
            averageSpeed: Measurement(value: mps, unit: .metersPerSecond)
        )
    }

    // MARK: - Dialogs

    @Test("Current stats: distance, time and average speed in full, metric and imperial")
    func currentStats() {
        // 18.4 km in 52:40 → 21.2 km/h, as the dashboard shows them; the 40 seconds are dropped.
        let ride = Self.snapshot(meters: 18_400, seconds: 3_160, mps: 21.2 / 3.6)
        #expect(RideQueryDialog.currentStats(ride, unit: .metric)
            == "18.4 kilometers in 52 minutes, averaging 21.2 kilometers per hour.")
        #expect(RideQueryDialog.currentStats(ride, unit: .imperial)
            == "11.4 miles in 52 minutes, averaging 13.2 miles per hour.")

        let long = Self.snapshot(meters: 42_300, seconds: 6_779, mps: 6.24)
        #expect(RideQueryDialog.currentStats(long, unit: .metric)
            == "42.3 kilometers in 1 hour, 52 minutes, averaging 22.5 kilometers per hour.")
    }

    @Test("Time: hours and minutes, seconds dropped and never rounded up")
    func spokenTime() {
        #expect(RideQueryDialog.spokenTime(seconds: 3_159.9) == "52 minutes")
        #expect(RideQueryDialog.spokenTime(seconds: 3_600) == "1 hour")
        #expect(RideQueryDialog.spokenTime(seconds: 7_199) == "1 hour, 59 minutes")
        #expect(RideQueryDialog.spokenTime(seconds: 15_000) == "4 hours, 10 minutes")
    }

    @Test("Last ride: distance, time and when")
    func lastRide() {
        let ride = Self.ride(Self.saturday, meters: 42_300, seconds: 6_760)
        let tuesday = Self.saturday.addingTimeInterval(3 * 86_400)
        #expect(RideQueryDialog.lastRide(ride, unit: .metric, now: tuesday, calendar: Self.calendar())
            == "Your last ride was 42.3 kilometers in 1 hour, 52 minutes, on Saturday.")
        #expect(RideQueryDialog.lastRide(ride, unit: .imperial, now: tuesday, calendar: Self.calendar())
            == "Your last ride was 26.3 miles in 1 hour, 52 minutes, on Saturday.")
    }

    @Test("When: today, yesterday, the weekday up to six days back, then the date, with the year once it differs")
    func day() {
        let calendar = Self.calendar()
        func day(_ ride: Date, now: Date) -> String { RideQueryDialog.day(of: ride, now: now, calendar: calendar) }

        let ride = Self.saturday
        #expect(day(ride, now: Self.date(2026, 11, 28, 23, 59)) == "today")
        #expect(day(ride, now: Self.date(2026, 11, 29, 0, 1)) == "yesterday")
        #expect(day(ride, now: Self.date(2026, 11, 30)) == "on Saturday")
        #expect(day(ride, now: Self.date(2026, 12, 4, 23, 59)) == "on Saturday")
        #expect(day(ride, now: Self.date(2026, 12, 5)) == "on November 28")
        #expect(day(ride, now: Self.date(2027, 1, 10)) == "on November 28, 2026")
    }

    @Test("Totals: count, distance and time; one ride; none")
    func totalsDialog() {
        let three = RideTotals(count: 3, distanceMeters: 96_000, durationSeconds: 15_000)
        #expect(RideQueryDialog.totals(three, period: .thisWeek, unit: .metric)
            == "This week: 3 rides, 96.0 kilometers in 4 hours, 10 minutes.")
        #expect(RideQueryDialog.totals(three, period: .thisYear, unit: .imperial)
            == "This year: 3 rides, 59.7 miles in 4 hours, 10 minutes.")

        let one = RideTotals(count: 1, distanceMeters: 21_000, durationSeconds: 3_000)
        #expect(RideQueryDialog.totals(one, period: .thisMonth, unit: .metric)
            == "This month: 1 ride, 21.0 kilometers in 50 minutes.")

        let none = RideTotals(count: 0, distanceMeters: 0, durationSeconds: 0)
        #expect(RideQueryDialog.totals(none, period: .thisWeek, unit: .metric) == "You haven't ridden this week.")
    }

    @Test("Totals for a past period: named \"last\", and in the past tense when empty")
    func lastPeriodDialog() {
        let four = RideTotals(count: 4, distanceMeters: 120_500, durationSeconds: 18_000)
        #expect(RideQueryDialog.totals(four, period: .lastMonth, unit: .metric)
            == "Last month: 4 rides, 120.5 kilometers in 5 hours.")
        #expect(RideQueryDialog.totals(four, period: .lastWeek, unit: .imperial)
            == "Last week: 4 rides, 74.9 miles in 5 hours.")

        let none = RideTotals(count: 0, distanceMeters: 0, durationSeconds: 0)
        #expect(RideQueryDialog.totals(none, period: .lastYear, unit: .metric) == "You didn't ride last year.")
        #expect(RideQueryDialog.totals(none, period: .thisYear, unit: .metric) == "You haven't ridden this year.")
    }

    @Test("One metric alone: distance, time, or elevation gain in whole feet or meters (#820)")
    func metricDialogs() {
        let totals = RideTotals(count: 48, distanceMeters: 96_000, durationSeconds: 15_000,
                                ascentMeters: 4_874.31, ascentRideCount: 48)
        func dialog(_ metric: RideTotalsMetric, _ unit: UnitSystem) -> String {
            RideQueryDialog.totals(totals, metric: metric, period: .thisYear, unit: unit)
        }
        #expect(dialog(.distance, .metric) == "This year: 96.0 kilometers over 48 rides.")
        #expect(dialog(.time, .metric) == "This year: 4 hours, 10 minutes over 48 rides.")
        #expect(dialog(.elevationGain, .imperial) == "This year: 15,992 feet of climbing over 48 rides.")
        #expect(dialog(.elevationGain, .metric) == "This year: 4,874 meters of climbing over 48 rides.")
    }

    @Test("Elevation gain says how many rides had none recorded; a flat ride still counts (#820)")
    func elevationDisclosure() {
        func dialog(count: Int, ascent: Double, recorded: Int) -> String {
            let totals = RideTotals(count: count, distanceMeters: 1, durationSeconds: 1,
                                    ascentMeters: ascent, ascentRideCount: recorded)
            return RideQueryDialog.totals(totals, metric: .elevationGain, period: .lastMonth, unit: .metric)
        }
        #expect(dialog(count: 4, ascent: 812, recorded: 2)
            == "Last month: 812 meters of climbing over 2 rides. 2 rides without elevation weren't counted.")
        #expect(dialog(count: 2, ascent: 300, recorded: 1)
            == "Last month: 300 meters of climbing over 1 ride. 1 ride without elevation wasn't counted.")
        #expect(dialog(count: 3, ascent: 0, recorded: 0) == "Last month: no elevation recorded on 3 rides.")
        #expect(dialog(count: 1, ascent: 0, recorded: 1) == "Last month: 0 meters of climbing over 1 ride.")
    }

    @Test("No rides reads the same whatever was asked", arguments: RideTotalsMetric.allCases)
    func noRidesPerMetric(_ metric: RideTotalsMetric) {
        let none = RideTotals(count: 0, distanceMeters: 0, durationSeconds: 0)
        #expect(RideQueryDialog.totals(none, metric: metric, period: .thisYear, unit: .metric)
            == "You haven't ridden this year.")
    }

    @Test("The intent answers with the summary unless told otherwise, as shortcuts saved before #820 expect")
    func metricDefault() {
        #expect(GetRideTotalsIntent().metric == .summary)
        #expect(GetRideTotalsIntent(metric: .elevationGain).metric == .elevationGain)
        #expect(GetRideTotalsIntent(metric: .elevationGain).period == .thisWeek)
    }

    @Test("Every period's display name is what the dialog says, so the phrase and the answer agree")
    func periodNames() {
        for period in RidePeriod.allCases {
            let title = RidePeriod.caseDisplayRepresentations[period]?.title
            #expect(title.map { String(localized: $0) } == period.name)
        }
    }

    @Test("No dialog abbreviates a unit or names the app (#683)")
    func noAbbreviationsOrAppName() {
        let ride = Self.ride(Self.saturday)
        let totals = RideTotals(count: 2, distanceMeters: 40_000, durationSeconds: 7_200,
                                ascentMeters: 500, ascentRideCount: 1)
        var dialogs: [String] = []
        for unit in UnitSystem.allCases {
            dialogs.append(RideQueryDialog.currentStats(Self.snapshot(meters: 18_400, seconds: 3_160, mps: 5.9), unit: unit))
            dialogs.append(RideQueryDialog.lastRide(ride, unit: unit, now: Self.saturday, calendar: Self.calendar()))
            for period in RidePeriod.allCases {
                for metric in RideTotalsMetric.allCases {
                    dialogs.append(RideQueryDialog.totals(totals, metric: metric, period: period, unit: unit))
                }
            }
        }
        dialogs += [
            String(localized: RideQueryError.noRides.localizedStringResource),
            String(localized: RideControlError.noRide.localizedStringResource),
        ]
        let abbreviation = try! Regex(#"\b(km|mi|mph|h|min)\b|km/h"#)
        for dialog in dialogs {
            #expect(dialog.firstMatch(of: abbreviation) == nil, "\(dialog)")
            #expect(!dialog.localizedCaseInsensitiveContains("Cyclometer"), "\(dialog)")
        }
    }

    // MARK: - Periods

    @Test("Week: starts on the calendar's first weekday; a ride at the start is in, one at the end is out")
    func weekBoundaries() {
        // Sunday 2026-11-29 and Monday 2026-11-30, midnight UTC.
        let sunday = Self.date(2026, 11, 29)
        let monday = Self.date(2026, 11, 30)
        let wednesday = Self.date(2026, 12, 2, 12)

        let sundayStart = RidePeriod.thisWeek.interval(containing: wednesday, in: Self.calendar(firstWeekday: 1))
        #expect(sundayStart.start == sunday)
        let mondayStart = RidePeriod.thisWeek.interval(containing: wednesday, in: Self.calendar(firstWeekday: 2))
        #expect(mondayStart.start == monday)

        // The same Sunday-morning ride is this week with a Sunday start, last week with a Monday start.
        let sundayRide = [Self.ride(sunday.addingTimeInterval(8 * 3_600))]
        #expect(RideTotals(rides: sundayRide, in: sundayStart).count == 1)
        #expect(RideTotals(rides: sundayRide, in: mondayStart).count == 0)

        // Half-open: the first instant is in, the next week's first instant is out.
        let edges = [Self.ride(sundayStart.start), Self.ride(sundayStart.end), Self.ride(sundayStart.start - 1)]
        #expect(RideTotals(rides: edges, in: sundayStart).count == 1)
    }

    @Test("Month and year: edges at midnight on the 1st")
    func monthAndYearBoundaries() {
        let now = Self.date(2026, 12, 15, 12)
        let month = RidePeriod.thisMonth.interval(containing: now, in: Self.calendar())
        #expect(month.start == Self.date(2026, 12, 1))
        #expect(month.end == Self.date(2027, 1, 1))

        let year = RidePeriod.thisYear.interval(containing: now, in: Self.calendar())
        #expect(year.start == Self.date(2026, 1, 1))
        #expect(year.end == Self.date(2027, 1, 1))

        let rides = [
            Self.ride(Self.date(2026, 11, 30, 23, 59)),  // last month
            Self.ride(Self.date(2026, 12, 1)),           // this month's first instant
            Self.ride(Self.date(2026, 12, 31, 23, 59)),  // this month, this year
            Self.ride(Self.date(2027, 1, 1)),            // next year
            Self.ride(Self.date(2026, 1, 1)),            // this year's first instant
            Self.ride(Self.date(2025, 12, 31, 23, 59)),  // last year
        ]
        #expect(RideTotals(rides: rides, in: month).count == 2)
        #expect(RideTotals(rides: rides, in: year).count == 4)
    }

    @Test("Last week, month and year: the period just before today's, across a year boundary")
    func lastPeriodBoundaries() {
        let calendar = Self.calendar(firstWeekday: 2)
        // Wednesday 2027-01-06: last week is Monday 2026-12-28 to Monday 2027-01-04.
        let now = Self.date(2027, 1, 6, 12)
        let week = RidePeriod.lastWeek.interval(containing: now, in: calendar)
        #expect(week.start == Self.date(2026, 12, 28))
        #expect(week.end == Self.date(2027, 1, 4))

        let month = RidePeriod.lastMonth.interval(containing: now, in: calendar)
        #expect(month.start == Self.date(2026, 12, 1))
        #expect(month.end == Self.date(2027, 1, 1))

        let year = RidePeriod.lastYear.interval(containing: now, in: calendar)
        #expect(year.start == Self.date(2026, 1, 1))
        #expect(year.end == Self.date(2027, 1, 1))

        // Last period ends where this one starts: a ride at the join counts in this period only.
        let join = [Self.ride(Self.date(2027, 1, 1))]
        #expect(RideTotals(rides: join, in: month).count == 0)
        #expect(RideTotals(rides: join, in: RidePeriod.thisMonth.interval(containing: now, in: calendar)).count == 1)

        // March's last month is February, 28 days in 2027.
        let february = RidePeriod.lastMonth.interval(containing: Self.date(2027, 3, 31), in: calendar)
        #expect(february.start == Self.date(2027, 2, 1))
        #expect(february.end == Self.date(2027, 3, 1))
    }

    @Test("Totals sum the rides in the period only")
    func totalsSums() {
        let week = RidePeriod.thisWeek.interval(containing: Self.saturday, in: Self.calendar())
        let rides = [
            Self.ride(Self.saturday, meters: 30_000, seconds: 4_000),
            Self.ride(Self.saturday - 86_400, meters: 25_500, seconds: 3_500),
            Self.ride(Self.saturday - 8 * 86_400, meters: 99_000, seconds: 9_999),
        ]
        #expect(RideTotals(rides: rides, in: week) == RideTotals(count: 2, distanceMeters: 55_500, durationSeconds: 7_500))
    }

    @Test("Ascent sums the period's rides that recorded it, and counts only those (#820)")
    func ascentSums() {
        let week = RidePeriod.thisWeek.interval(containing: Self.saturday, in: Self.calendar())
        let totals = RideTotals(rides: [
            Self.ride(Self.saturday, ascent: 412.4),
            Self.ride(Self.saturday - 3_600, ascent: 0),
            Self.ride(Self.saturday - 86_400),
            Self.ride(Self.saturday - 2 * 86_400, ascent: 100.3),
            Self.ride(Self.saturday - 8 * 86_400, ascent: 999),
        ], in: week)
        #expect(totals.count == 4)
        #expect(totals.ascentRideCount == 3)
        #expect(abs(totals.ascentMeters - 512.7) < 0.001)
    }

    @Test("An indoor ride counts toward rides, distance and time but not ascent, as S15 shows none (#831)")
    func indoorRideHasNoAscent() {
        let week = RidePeriod.thisWeek.interval(containing: Self.saturday, in: Self.calendar())
        var trainer = Self.ride(Self.saturday - 86_400, meters: 25_000, seconds: 3_000, ascent: 38)
        trainer.isIndoor = true
        let totals = RideTotals(rides: [Self.ride(Self.saturday, ascent: 412), trainer], in: week)
        #expect(totals == RideTotals(count: 2, distanceMeters: 45_000, durationSeconds: 6_600,
                                     ascentMeters: 412, ascentRideCount: 1))
    }

    // MARK: - Reads

    @Test("Last ride is the newest finished ride; with none, says so")
    func lastRideRead() async throws {
        let rides = [Self.ride(Self.saturday), Self.ride(Self.saturday - 86_400)]
        let found = try await withDependencies {
            $0.persistenceClient = .mock(rides: rides)
        } operation: {
            try await RideQuery.lastRide()
        }
        #expect(found == rides[0])

        await #expect(throws: RideQueryError.noRides) {
            try await withDependencies {
                $0.persistenceClient = .mock(rides: [])
            } operation: {
                try await RideQuery.lastRide()
            }
        }
    }

    @Test("Totals read today's period from the store")
    func totalsRead() async throws {
        let rides = [
            Self.ride(Self.saturday, meters: 30_000, seconds: 4_000),
            Self.ride(Self.date(2026, 11, 1), meters: 10_000, seconds: 1_000),
            Self.ride(Self.date(2026, 10, 31, 23, 59)),
        ]
        let totals = try await withDependencies {
            $0.persistenceClient = .mock(rides: rides)
            $0.date.now = Self.saturday
            $0.calendar = Self.calendar()
        } operation: {
            try await RideQuery.totals(for: .thisMonth)
        }
        #expect(totals == RideTotals(count: 2, distanceMeters: 40_000, durationSeconds: 5_000))

        let lastMonth = try await withDependencies {
            $0.persistenceClient = .mock(rides: rides)
            $0.date.now = Self.saturday
            $0.calendar = Self.calendar()
        } operation: {
            try await RideQuery.totals(for: .lastMonth)
        }
        #expect(lastMonth == RideTotals(count: 1, distanceMeters: 20_000, durationSeconds: 3_600))
    }

    @Test("Current stats speak about a recording or paused ride; with none, no ride in progress")
    func currentRideRead() throws {
        for status in [IntentRideSnapshot.Status.recording, .paused] {
            #expect(try RideQuery.currentRide(RecordingCommandCenter(status)).status == status)
        }
        #expect(throws: RideControlError.noRide) { try RideQuery.currentRide(RecordingCommandCenter(nil)) }
    }
}
