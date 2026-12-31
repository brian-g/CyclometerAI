import AppIntents
import SwiftUI
import ComposableArchitecture

@main
struct CyclometerApp: App {
    /// Installs the scene delegate that receives Home Screen quick actions (#692).
    @UIApplicationDelegateAdaptor private var appDelegate: AppDelegate

    /// Built here rather than in the `WindowGroup`: an intent can launch the app in the
    /// background without a scene, and the command center needs the store then too (#523).
    private let store: StoreOf<AppFeature>

    init() {
        #if DEBUG && targetEnvironment(simulator)
        // Before the store, which reads its dependencies as it is made (#655).
        Replay.current?.install()
        #endif
        store = Store(initialState: AppFeature.State()) {
            AppFeature()
        }
        #if DEBUG && targetEnvironment(simulator)
        Replay.current?.drive(store)
        #endif
        AppFonts.registerFonts()
        DocumentFolders.create()
        // In `init`, which every launch runs, scene or not: an intent that reads an
        // unregistered dependency traps.
        let commandCenter: any IntentCommandCenterProtocol = IntentCommandCenter(store: store)
        AppDependencyManager.shared.add(dependency: commandCenter)
        // The scene delegate's quick actions take the same one (#692, #697).
        SceneDelegate.commandCenter = commandCenter
        // The route names "Start a ride on <route>" hears, as the library stands (#525).
        CyclometerShortcuts.routeLibraryChanged()
        // Spotlight's rides and routes, as the stores hold them (#529). Each write keeps the index
        // current after this. Rebuilt only when stale (an update, a units or locale change, a
        // failed index write or a kill mid-write): this runs on every background intent launch.
        Task {
            // AppIntents declares a `@Dependency` too; this is swift-dependencies'.
            @Dependencies.Dependency(\.persistenceClient) var persistenceClient
            await persistenceClient.refreshSearchIndex()
        }
    }

    var body: some Scene {
        WindowGroup {
            AppView(store: store)
                #if DEBUG && targetEnvironment(simulator)
                .environment(\.timelineNow, Replay.timelineNow)
                #endif
        }
        // No `.modelContainer`: no view reads SwiftData directly (no `@Query`, no
        // `modelContext`). Every read goes through `PersistenceClient`, whose stores a reset
        // can replace (#206), and a scene-wide container would pin the one opened at launch.
    }
}
