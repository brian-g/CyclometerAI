import SwiftUI

/// The time a clock-driven view shows for a `TimelineView`'s date: that date itself, except in an
/// App Store replay (#655), whose ride happens at another time and holds still.
///
/// A `TimelineView` runs on the system clock and never sees the `date` dependency.
struct TimelineNow: Sendable {
    var resolve: @Sendable (Date) -> Date = { $0 }

    func callAsFunction(_ date: Date) -> Date { resolve(date) }
}

extension EnvironmentValues {
    @Entry var timelineNow = TimelineNow()
}
