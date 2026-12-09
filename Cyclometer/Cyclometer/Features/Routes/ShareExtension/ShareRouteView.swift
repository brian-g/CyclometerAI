import SwiftUI

/// The share extension's sheet (#678, UX.md §S19 "From the share sheet"): what became of a link
/// shared to Acme Ride. A Strava route is left for the app (`SharedRouteInbox`), which iOS won't let
/// the extension open, so the sheet asks the rider to open it; anything else says it can't be opened.
///
/// Lives in the app's tree so its previews and snapshots run with the app's; compiled into the
/// share extension through target membership.
struct ShareRouteView: View {
    enum Outcome: Equatable {
        /// Reading what was shared.
        case reading
        /// A Strava route, left for the app.
        case routeReady
        /// Not a Strava route.
        case unsupported
    }

    let outcome: Outcome
    let onClose: () -> Void

    var body: some View {
        NavigationStack {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.cyBgPrimary)
                .navigationTitle("Acme Ride")
                .navigationBarTitleDisplayMode(.inline)
                .sheetCloseButton(action: onClose)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch outcome {
        case .reading:
            ProgressView()
        case .routeReady:
            ContentUnavailableView {
                Label("Route Ready", systemImage: RouteLibrary.symbolName)
            } description: {
                Text("Open Acme Ride to see it.")
            }
        case .unsupported:
            ContentUnavailableView {
                Label("Can't Open This", systemImage: "link")
            } description: {
                Text("Acme Ride opens routes shared from Strava.")
            }
        }
    }
}

// MARK: - Previews

#Preview("Route ready") {
    ShareRouteView(outcome: .routeReady, onClose: {})
}

#Preview("Route ready, dark") {
    ShareRouteView(outcome: .routeReady, onClose: {})
        .preferredColorScheme(.dark)
}

#Preview("Unsupported") {
    ShareRouteView(outcome: .unsupported, onClose: {})
}

#Preview("Reading") {
    ShareRouteView(outcome: .reading, onClose: {})
}
