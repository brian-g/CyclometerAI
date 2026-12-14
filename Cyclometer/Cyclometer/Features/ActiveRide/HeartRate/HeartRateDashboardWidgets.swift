import SwiftUI
import ComposableArchitecture

/// W4 Heart Rate on the dashboard.
struct HeartRateDashboardWidget: DashboardWidget {
    static let id = "heartRate"
    static let title = "Heart Rate"
    static let supportedSizes: [WidgetSize] = [.oneByOne, .twoByOne]
    static let category = WidgetCategory.heartRate

    let size: WidgetSize
    let store: StoreOf<ActiveRideFeature>

    var body: some View {
        HeartRateWidget(
            bpm: store.heartRate.displayHeartRateBPM,
            zone: store.heartRate.displayHRZone,
            source: store.heartRate.hrSource,
            history: store.hrWatermark,
            watermarkWindow: store.watermarkWindow,
            zoneBounds: store.heartRate.hrZoneBounds,
            trend: store.heartRate.hrTrend,
            averageBPM: store.heartRate.averageHeartRateBPM,
            maxBPM: store.heartRate.maxHeartRateBPM,
            size: size,
            metrics: { store.heartRateMetrics }
        )
    }
}

/// W12 HR Zones on the dashboard.
struct HRZonesDashboardWidget: DashboardWidget {
    static let id = "hrZones"
    static let title = "HR Zones"
    static let supportedSizes: [WidgetSize] = [.oneByOne, .twoByOne]
    static let category = WidgetCategory.heartRate

    let size: WidgetSize
    let store: StoreOf<ActiveRideFeature>

    var body: some View {
        HRZonesWidget(
            zone: store.heartRate.displayHRZone,
            source: store.heartRate.hrSource,
            zoneSeconds: store.heartRate.hrZoneSeconds,
            size: size,
            metrics: { store.heartRateMetrics }
        )
    }
}
