import SwiftUI
import ComposableArchitecture

/// A widget the rider can place on the dashboard (UX.md §S05 "Widget Details"). Each widget
/// declares its own facts — its persisted id and the sizes it has a layout for — and reads what it
/// needs from the ride, beside its view in its own folder. The widget view itself keeps plain value
/// inputs, so it stays snapshot-testable without a store.
///
/// W7 Radar is not one: it is the full-height lane beside the grid on every page (PRD §8.2,
/// UX.md §S06), so it can't be placed, moved or removed.
protocol DashboardWidget: View, SendableMetatype {
    /// Saved in the rider's layout. Never rename one: a layout naming an id this build doesn't
    /// have drops that widget.
    nonisolated static var id: String { get }
    /// The widget's name as the rider reads it: S07's remove button ("Remove Speed"), and S08's
    /// picker (#142).
    nonisolated static var title: String { get }
    /// The sizes this widget has a layout for. The validator rejects any other, and S08 (#142)
    /// filters its picker by them.
    nonisolated static var supportedSizes: [WidgetSize] { get }
    /// The section of S08's picker (#142) this widget is listed under.
    nonisolated static var category: WidgetCategory { get }
    /// The sensor this widget reads, without which S08 doesn't list it (#517). `nil`, the
    /// default, for a widget that works with the phone alone or with a source that has no
    /// pairing record (Watch heart rate comes through HealthKit).
    nonisolated static var requiredSensor: SensorRole? { get }
    /// What locks this widget while Free (#792): S08 doesn't list it, and one already on a page draws
    /// `LockedWidget`. `nil`, the default, for a widget that is always free.
    nonisolated static var gatedFeature: GatedFeature? { get }

    init(size: WidgetSize, store: StoreOf<ActiveRideFeature>)
}

/// S08's picker sections (#142, #517), in the order it lists them. A section with nothing to list
/// isn't drawn, so Power stays hidden until it has widgets.
///
/// The raw value is saved in the rider's collapsed sections (#517). Never rename one: a saved
/// name this build doesn't have reopens every section.
enum WidgetCategory: String, Codable, CaseIterable, Sendable {
    case ride
    case heartRate
    case power
    case fitness
    case elevation
    case weather
    case route

    var title: String {
        switch self {
        case .ride: "Ride"
        case .heartRate: "Heart"
        case .power: "Power"
        case .fitness: "Fitness"
        case .elevation: "Elevation"
        case .weather: "Weather"
        case .route: "Route"
        }
    }
}

/// Every placeable widget. Swift can't discover conforming types at runtime, so adding a widget
/// is its `DashboardWidget` type plus one line here.
enum DashboardWidgetCatalog {
    static let all: [any DashboardWidget.Type] = [
        SpeedDashboardWidget.self,
        SpeedGaugeDashboardWidget.self,
        AverageSpeedDashboardWidget.self,
        DurationDashboardWidget.self,
        DistanceDashboardWidget.self,
        CadenceDashboardWidget.self,
        HeartRateDashboardWidget.self,
        HRZonesDashboardWidget.self,
        PaceDashboardWidget.self,
        DirectionsDashboardWidget.self,
        MapDashboardWidget.self,
        AscentDashboardWidget.self,
        DescentDashboardWidget.self,
        GradeDashboardWidget.self,
        ElevationDashboardWidget.self,
        RouteElevationDashboardWidget.self,
        DistanceRemainingDashboardWidget.self,
        ETADashboardWidget.self,
        SunsetDashboardWidget.self,
        ClimbDashboardWidget.self,
        CaloriesDashboardWidget.self,
        WeatherDashboardWidget.self,
    ]

    private static let byID = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })

    static func widget(id: String) -> (any DashboardWidget.Type)? { byID[id] }
}

extension DashboardWidget {
    nonisolated static var requiredSensor: SensorRole? { nil }
    nonisolated static var gatedFeature: GatedFeature? { nil }

    /// Whether S08 lists this widget for a rider with `pairedRoles` paired (#517), and with full
    /// access or not (#792). Only the picker asks: a widget already on a page stays there when its
    /// sensor is unpaired or the trial ends.
    static func isListed(pairedRoles: Set<SensorRole>, hasFullAccess: Bool) -> Bool {
        (hasFullAccess || gatedFeature == nil) && (requiredSensor.map(pairedRoles.contains) ?? true)
    }

    /// This widget at `size`, type-erased so a page can hold any mix of widgets.
    static func view(size: WidgetSize, store: StoreOf<ActiveRideFeature>) -> AnyView {
        AnyView(Self(size: size, store: store))
    }
}
