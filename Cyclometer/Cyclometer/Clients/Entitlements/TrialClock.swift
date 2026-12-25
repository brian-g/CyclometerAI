import Foundation

/// The trial's arithmetic (Monetization.md §3), kept apart from where the dates come from so it can
/// be tested at every boundary.
///
/// Days are calendar days in the rider's time zone: day 1 is the day of the first ride, and the
/// trial ends at the local midnight that closes day 28. "X days left" then counts down once a
/// day, at midnight, rather than at whatever hour the first ride began.
enum TrialClock {
    static let length = 28

    /// The trial's state on `now`, for a trial that started on `start`. No start yet is a trial
    /// with every day left. A clock set back before the start reads as day 1.
    static func state(start: Date?, now: Date, calendar: Calendar) -> EntitlementState {
        guard let start else { return .trial(daysRemaining: length) }
        let remaining = length - max(0, daysElapsed(from: start, to: now, calendar: calendar))
        return remaining > 0 ? .trial(daysRemaining: remaining) : .free
    }

    /// The trial day `now` falls on: 1 on the start's own day.
    static func day(start: Date, now: Date, calendar: Calendar) -> Int {
        max(0, daysElapsed(from: start, to: now, calendar: calendar)) + 1
    }

    /// The start that puts `now` on trial day `day` (Settings → Debug).
    static func start(onDay day: Int, now: Date, calendar: Calendar) -> Date {
        calendar.date(byAdding: .day, value: -(day - 1), to: calendar.startOfDay(for: now)) ?? now
    }

    /// The start to adopt when nothing is stored (§3 "Fallback"): the app's purchase date, when it
    /// is more than 28 days old and the rider already has rides. Otherwise nil, and the first ride
    /// starts the trial.
    ///
    /// Asked once, before the first ride is written: that ride's own row is not history.
    static func fallbackStart(
        originalPurchaseDate: Date?,
        hasRideHistory: Bool,
        now: Date,
        calendar: Calendar
    ) -> Date? {
        guard let originalPurchaseDate, hasRideHistory,
              state(start: originalPurchaseDate, now: now, calendar: calendar) == .free
        else { return nil }
        return originalPurchaseDate
    }

    private static func daysElapsed(from start: Date, to now: Date, calendar: Calendar) -> Int {
        calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: start), to: calendar.startOfDay(for: now)
        ).day ?? 0
    }
}
