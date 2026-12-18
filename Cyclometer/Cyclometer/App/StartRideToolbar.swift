import SwiftUI

/// The button itself, so a screen with toolbar items of its own can place it among them.
/// Items in separate `.toolbar` modifiers sort by ancestry — the outermost lands leftmost,
/// wherever it sits in the chain — while items inside one modifier keep their written order.
/// Routes wants Start Ride *last*, so it declares this alongside its own items (S19, #193).
struct StartRideButton: View {
    let action: () -> Void
    @Environment(\.isStartRideIconOnly) private var isIconOnly

    var body: some View {
        Button(action: action) {
            if isIconOnly {
                Image(systemName: "play.fill")
            } else {
                Label("Start Ride", systemImage: "play.fill")
                    .labelStyle(.titleAndIcon)
            }
        }
        .buttonStyle(.bordered)
        .foregroundStyle(Color.cyPrimary)
        .accessibilityLabel("Start ride")
    }
}

extension EnvironmentValues {
    /// Start Ride shows only its play glyph (#747). On a wide display, such as an open iPhone Duo,
    /// Rides and Routes put their list in a narrow column whose toolbar can't hold the title too.
    /// Set from the scene's width class, above the split views, because a sidebar column doesn't
    /// see the scene's.
    @Entry var isStartRideIconOnly = false
}

extension View {
    /// Adds the global `play.fill` "Start ride" toolbar button. Any tab opts in with one line.
    /// Hidden while a ride is active.
    func startRideToolbarItem(isHidden: Bool, action: @escaping () -> Void) -> some View {
        toolbar {
            if !isHidden {
                ToolbarItem(placement: .topBarTrailing) {
                    StartRideButton(action: action)
                }
            }
        }
    }
}

#Preview("Start Ride Toolbar") {
    NavigationStack {
        Text("Rides")
            .navigationTitle("Rides")
            .startRideToolbarItem(isHidden: false) {}
    }
}

#Preview("Start Ride Toolbar — icon only") {
    NavigationStack {
        Text("Rides")
            .navigationTitle("Rides")
            .startRideToolbarItem(isHidden: false) {}
    }
    .environment(\.isStartRideIconOnly, true)
}

#Preview("Start Ride Toolbar — hidden") {
    NavigationStack {
        Text("Rides")
            .navigationTitle("Rides")
            .startRideToolbarItem(isHidden: true) {}
    }
}
