import AppIntents

/// Zero-setup phrases (PRD §8.11). Every phrase names the app through `.applicationName`, the
/// display name, or the system drops it; each control also has a short form ("Pause Acme Ride").
struct CyclometerShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: PauseRideIntent(),
            phrases: ["Pause my ride in \(.applicationName)", "Pause \(.applicationName)"],
            shortTitle: "Pause Ride",
            systemImageName: "pause.fill"
        )
        AppShortcut(
            intent: ResumeRideIntent(),
            phrases: ["Resume my ride in \(.applicationName)", "Resume \(.applicationName)"],
            shortTitle: "Resume Ride",
            systemImageName: "play.fill"
        )
        AppShortcut(
            intent: EndRideIntent(),
            phrases: ["End my ride in \(.applicationName)", "End \(.applicationName)"],
            shortTitle: "End Ride",
            systemImageName: "stop.fill"
        )
        AppShortcut(
            intent: StartRideIntent(),
            phrases: ["Start a ride in \(.applicationName)", "Start a ride on \(\.$route) in \(.applicationName)"],
            shortTitle: "Start Ride",
            systemImageName: "play.circle"
        )
        AppShortcut(
            intent: GetCurrentRideStatsIntent(),
            phrases: ["How's my ride in \(.applicationName)"],
            shortTitle: "Ride Stats",
            systemImageName: "speedometer"
        )
        AppShortcut(
            intent: GetLastRideIntent(),
            // "What was my last ride in Acme Ride" came back as the ride's GPX from Files on device
            // (#526): the app's Files folder is named for it. The other two don't read as a file.
            phrases: [
                "What was my last ride in \(.applicationName)",
                "Tell me about my last ride in \(.applicationName)",
                "How was my last ride in \(.applicationName)",
            ],
            shortTitle: "Last Ride",
            systemImageName: "clock.arrow.circlepath"
        )
        AppShortcut(
            intent: GetRideTotalsIntent(),
            phrases: ["How far have I ridden \(\.$period) in \(.applicationName)"],
            shortTitle: "Ride Totals",
            systemImageName: "chart.bar"
        )
        AppShortcut(
            intent: GetRideTotalsIntent(metric: .elevationGain),
            phrases: ["How much have I climbed \(\.$period) in \(.applicationName)"],
            shortTitle: "Elevation Gain",
            systemImageName: "mountain.2"
        )
        AppShortcut(
            intent: ExportRideIntent(),
            phrases: ["Export my last ride from \(.applicationName)"],
            shortTitle: "Export Ride",
            systemImageName: "square.and.arrow.up"
        )
    }
}

extension CyclometerShortcuts {
    /// Siri hears a route's name in "Start a ride on <route>" only once the system has read the
    /// routes (`RouteEntityQuery.suggestedEntities`) after this call. At launch, and from the live
    /// `PersistenceClient` whenever the library changes, so every writer is covered (#525).
    static func routeLibraryChanged() {
        updateAppShortcutParameters()
    }
}
