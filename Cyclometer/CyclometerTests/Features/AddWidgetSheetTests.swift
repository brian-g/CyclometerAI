import Testing
@testable import Cyclometer

/// S08's picker (#142): what it lists, and in what order.
@MainActor
struct AddWidgetSheetTests {
    private func names(_ entries: [AddWidgetEntry]) -> [String] {
        entries.map { "\($0.widget.id) \($0.size)" }
    }

    @Test("A category lists every 2×2, then every 2×1, then every 1×1, each in catalog order")
    func entriesLargestFirst() {
        #expect(names(AddWidgetEntry.entries(in: .ride)) == [
            "speed twoByTwo", "speedGauge twoByTwo",
            "speed twoByOne", "cadence twoByOne",
            "speed oneByOne", "averageSpeed oneByOne", "duration oneByOne", "distance oneByOne",
            "cadence oneByOne", "pace oneByOne", "sunset oneByOne",
        ])
        #expect(names(AddWidgetEntry.entries(in: .heartRate)) == [
            "heartRate twoByOne", "hrZones twoByOne", "heartRate oneByOne", "hrZones oneByOne",
        ])
        #expect(names(AddWidgetEntry.entries(in: .fitness)) == ["activeCalories oneByOne"])
        #expect(names(AddWidgetEntry.entries(in: .elevation)) == [
            "elevation twoByOne", "ascent oneByOne", "descent oneByOne", "grade oneByOne",
        ])
        // No widgets yet (#517): the picker doesn't draw the section.
        #expect(AddWidgetEntry.entries(in: .power).isEmpty)
        #expect(names(AddWidgetEntry.entries(in: .weather)) == ["weather twoByOne", "weather oneByOne"])
        #expect(names(AddWidgetEntry.entries(in: .route)) == [
            "map twoByTwo", "directions twoByOne", "routeElevation twoByOne", "climb twoByOne",
            "directions oneByOne", "distanceRemaining oneByOne", "eta oneByOne",
        ])
    }

    /// #517: a widget whose sensor isn't paired isn't listed; Watch heart rate has no pairing,
    /// so the HR widgets always are.
    @Test("Cadence is listed only with a cadence sensor paired; every other widget always")
    func sensorGatedListing() {
        #expect(!CadenceDashboardWidget.isListed(pairedRoles: [.speed, .heartRate], hasFullAccess: true))
        #expect(CadenceDashboardWidget.isListed(pairedRoles: [.cadence], hasFullAccess: true))
        let ungated = DashboardWidgetCatalog.all.filter { $0.id != CadenceDashboardWidget.id }
        #expect(ungated.allSatisfy { $0.isListed(pairedRoles: [], hasFullAccess: true) })
    }

    @Test("While Free, Weather alone isn't listed (#792)")
    func freeListing() {
        let roles = Set(SensorRole.allCases)
        let hidden = DashboardWidgetCatalog.all.filter { !$0.isListed(pairedRoles: roles, hasFullAccess: false) }
        #expect(hidden.map { $0.id } == [WeatherDashboardWidget.id])
    }

    /// Issue AC: every widget appears, at every size it supports — once.
    @Test("Every widget appears at every supported size exactly once")
    func everyWidgetAndSizeOnce() {
        let listed = WidgetCategory.allCases.flatMap { names(AddWidgetEntry.entries(in: $0)) }
        let expected = DashboardWidgetCatalog.all.flatMap { widget in widget.supportedSizes.map { "\(widget.id) \($0)" } }
        #expect(listed.count == Set(listed).count)
        #expect(Set(listed) == Set(expected))
    }

    @Test("Full-width entries sit alone; 1×1s pair up, a lone one last")
    func rowsPairOneByOnes() {
        let rows = AddWidgetEntry.rows(AddWidgetEntry.entries(in: .ride)).map(names)
        #expect(rows == [
            ["speed twoByTwo"],
            ["speedGauge twoByTwo"],
            ["speed twoByOne"],
            ["cadence twoByOne"],
            ["speed oneByOne", "averageSpeed oneByOne"],
            ["duration oneByOne", "distance oneByOne"],
            ["cadence oneByOne", "pace oneByOne"],
            ["sunset oneByOne"],
        ])
        #expect(AddWidgetEntry.rows(AddWidgetEntry.entries(in: .route)).map(names) == [
            ["map twoByTwo"],
            ["directions twoByOne"],
            ["routeElevation twoByOne"],
            ["climb twoByOne"],
            ["directions oneByOne", "distanceRemaining oneByOne"],
            ["eta oneByOne"],
        ])
    }
}
