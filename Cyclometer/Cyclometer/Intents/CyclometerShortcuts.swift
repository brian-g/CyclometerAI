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
    }
}
