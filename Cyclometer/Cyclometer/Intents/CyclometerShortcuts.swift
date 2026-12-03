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
