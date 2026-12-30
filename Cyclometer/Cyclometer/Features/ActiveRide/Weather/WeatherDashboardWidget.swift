import SwiftUI
import ComposableArchitecture

/// W10 Weather on the dashboard (#150): the wind first, as the rider meets it, or rain when it is
/// forecast.
struct WeatherDashboardWidget: DashboardWidget {
    static let id = "weather"
    static let title = "Weather"
    static let supportedSizes: [WidgetSize] = [.oneByOne, .twoByOne]
    static let category = WidgetCategory.weather
    static let gatedFeature: GatedFeature? = .weather

    let size: WidgetSize
    let store: StoreOf<ActiveRideFeature>
    @Environment(\.timelineNow) private var timelineNow

    var body: some View {
        // Once a minute, as W21 does: rain turns to "Now" on the hour, and a forecast an hour old
        // goes, whether or not a fix arrives.
        if store.hasFullAccess {
            TimelineView(.everyMinute) { context in
                widget(at: timelineNow(context.date))
            }
        } else {
            LockedWidget(title: Self.title) { store.send(.unlockTapped(.weather)) }
        }
    }

    private func widget(at now: Date) -> WeatherWidget {
        let forecast = store.weather.forecast(at: now)
        return WeatherWidget(
            reading: forecast?.current,
            course: store.weather.course,
            unit: store.unitSystem,
            rain: forecast.flatMap { RainOutlook($0, now: now) },
            metrics: { date in
                // The minute's fix, as W21 reads it: the map only opens on the rider, and the live
                // coordinate would redraw it, route and all, on every fix.
                store.weather.metrics(at: date, unit: store.unitSystem, rider: store.sunsetFix?.coordinate,
                                      route: store.navigation.activeRoute?.coordinates ?? [])
            },
            onSheetAppear: { store.send(.weatherSheetOpened) },
            size: size
        )
    }
}
