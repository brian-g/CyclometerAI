import AppIntents
import UIKit

/// Installs `SceneDelegate` (#692). It exists only for that; prefer SwiftUI's own lifecycle
/// (`scenePhase`, `.task`, `onOpenURL`) for anything else.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        if connectingSceneSession.role == .windowApplication {
            configuration.delegateClass = SceneDelegate.self
        }
        return configuration
    }
}

/// Receives Home Screen quick actions (#692). SwiftUI still builds the window and forwards every
/// other callback; this implements nothing more, so `onOpenURL` (GPX, Strava's OAuth return) and
/// Spotlight's continuation stay SwiftUI's.
final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    /// The one `CyclometerApp.init` registers for the intents. `init` runs before any scene
    /// connects, so it is there on a cold launch.
    @AppDependency private var commandCenter: any IntentCommandCenterProtocol

    /// A cold launch from a quick action. UIKit doesn't call `performActionFor` for it.
    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let shortcutItem = connectionOptions.shortcutItem else { return }
        _ = QuickAction.perform(shortcutItem, with: commandCenter)
    }

    /// A quick action with the app already running, foreground or background. The completion-handler
    /// form, not the `async` one: that one sends the non-Sendable item across isolation.
    func windowScene(
        _ windowScene: UIWindowScene,
        performActionFor shortcutItem: UIApplicationShortcutItem,
        completionHandler: @escaping (Bool) -> Void
    ) {
        completionHandler(QuickAction.perform(shortcutItem, with: commandCenter))
    }
}
