import Testing
import Foundation
@testable import Cyclometer

/// The trial's arithmetic (Monetization.md §3, §8): 28 calendar days from the first ride's day.
@Suite("TrialClock")
struct TrialClockTests {
    /// Chicago, so a trial runs across a daylight-saving change (8 March 2026).
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        return calendar
    }()

    static func date(_ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    func state(start: Date?, now: Date) -> EntitlementState {
        TrialClock.state(start: start, now: now, calendar: Self.calendar)
    }

    @Test("Before the first ride, every day is left")
    func noStartIsAFullTrial() {
        #expect(state(start: nil, now: Self.date(12, 1)) == .trial(daysRemaining: 28))
    }

    @Test("Day 1 has 28 days left; day 28 has 1, to its last minute; day 29 is Free")
    func boundaries() {
        let start = Self.date(3, 1, 18) // An evening ride: the hour doesn't shorten day 1.
        #expect(state(start: start, now: Self.date(3, 1, 23, 59)) == .trial(daysRemaining: 28))
        #expect(state(start: start, now: Self.date(3, 2, 0, 1)) == .trial(daysRemaining: 27))
        // Across the 8 March clock change, still whole calendar days.
        #expect(state(start: start, now: Self.date(3, 28, 23, 59)) == .trial(daysRemaining: 1))
        #expect(state(start: start, now: Self.date(3, 29, 0, 0)) == .free)
        #expect(state(start: start, now: Self.date(6, 1)) == .free)
    }

    @Test("A clock set back before the start reads as day 1")
    func clockSetBack() {
        #expect(state(start: Self.date(3, 10), now: Self.date(3, 1)) == .trial(daysRemaining: 28))
    }

    @Test("The debug start puts today on the day asked for", arguments: 1...30)
    func debugStartRoundTrips(day: Int) {
        let now = Self.date(3, 20, 15)
        let start = TrialClock.start(onDay: day, now: now, calendar: Self.calendar)
        #expect(TrialClock.day(start: start, now: now, calendar: Self.calendar) == day)
        #expect(state(start: start, now: now).hasFullAccess == (day <= 28))
    }

    @Test("The fallback adopts an old purchase date only when rides exist")
    func fallback() {
        let now = Self.date(6, 1)
        let old = Self.date(3, 1)
        let recent = Self.date(5, 20)
        func fallback(_ purchase: Date?, rides: Bool) -> Date? {
            TrialClock.fallbackStart(originalPurchaseDate: purchase, hasRideHistory: rides, now: now, calendar: Self.calendar)
        }
        #expect(fallback(old, rides: true) == old)
        // Installed long ago, never ridden: the first ride still gets all 28 days.
        #expect(fallback(old, rides: false) == nil)
        #expect(fallback(recent, rides: true) == nil)
        #expect(fallback(nil, rides: true) == nil)
    }
}
