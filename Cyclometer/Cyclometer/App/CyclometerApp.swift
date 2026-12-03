import AppIntents
import SwiftUI
import ComposableArchitecture

@main
struct CyclometerApp: App {
    /// Built here rather than in the `WindowGroup`: an intent can launch the app in the
    /// background without a scene, and the command center needs the store then too (#523).
    private let store = Store(initialState: AppFeature.State()) {
        AppFeature()
    }

    init() {
        AppFonts.registerFonts()
        DocumentFolders.create()
        // In `init`, which every launch runs, scene or not: an intent that reads an
        // unregistered dependency traps.
        let commandCenter: any IntentCommandCenterProtocol = IntentCommandCenter(store: store)
        AppDependencyManager.shared.add(dependency: commandCenter)
        // The route names "Start a ride on <route>" hears, as the library stands (#525).
        CyclometerShortcuts.routeLibraryChanged()
    }

    var body: some Scene {
        WindowGroup {
            AppView(store: store)
        }
        // No `.modelContainer`: no view reads SwiftData directly (no `@Query`, no
        // `modelContext`). Every read goes through `PersistenceClient`, whose stores a reset
        // can replace (#206), and a scene-wide container would pin the one opened at launch.
    }
}
