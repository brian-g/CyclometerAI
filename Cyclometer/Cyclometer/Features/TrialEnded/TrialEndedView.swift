import ComposableArchitecture
import SwiftUI

/// S24 (#789), laid out as the paywall is: the lists scroll, and the two buttons stay pinned in reach at
/// any text size. The buttons are drawn alike, so neither choice carries more weight.
struct TrialEndedView: View {
    @Bindable var store: StoreOf<TrialEndedFeature>

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Spacing.xl) {
                    Text("Your Trial Has Ended")
                        .font(.title.bold())
                        .multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)
                    // One grid, so both lists' titles line up after one column of symbols.
                    Grid(alignment: .leading, horizontalSpacing: Spacing.md, verticalSpacing: Spacing.md) {
                        TrialEndedRows(title: "Now locked", rows: TrialEndedRows.Row.locked)
                        TrialEndedRows(title: "Still free", rows: TrialEndedRows.Row.stillFree)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text("Nothing you set up was deleted. It all comes back when you unlock.")
                        .foregroundStyle(Color.cyTextSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, Spacing.lg)
                .padding(.vertical, Spacing.lg)
            }
            .safeAreaBar(edge: .bottom) { choices }
            .sheetCloseButton { store.send(.continueWithFreeTapped) }
        }
        .sheet(item: $store.scope(state: \.paywall, action: \.paywall)) { paywall in
            PaywallView(store: paywall)
        }
    }

    private var choices: some View {
        VStack(spacing: Spacing.sm) {
            Button { store.send(.unlockTapped) } label: {
                Text("Unlock").frame(maxWidth: .infinity)
            }
            Button { store.send(.continueWithFreeTapped) } label: {
                Text("Continue with Free").frame(maxWidth: .infinity)
            }
        }
        .font(.headline)
        .buttonStyle(.glass)
        .controlSize(.large)
        .padding(.horizontal, Spacing.lg)
        .padding(.bottom, Spacing.sm)
    }
}

/// What the trial's end changes, or doesn't: a heading, then a grid row each.
private struct TrialEndedRows: View {
    struct Row: Identifiable {
        let title: String
        let symbol: String
        var id: String { title }

        /// The paywall's own list, so the two can't differ.
        static let locked = GatedFeature.paywallIncluded(besides: nil).map {
            Row(title: $0.paywallIncludedTitle, symbol: $0.paywallSymbol)
        }

        /// What the Free tier keeps (Monetization.md §2).
        static let stillFree = [
            Row(title: "Recording rides with your sensors", symbol: "record.circle"),
            Row(title: "One dashboard page", symbol: "rectangle.portrait"),
            Row(title: "Ride history", symbol: "clock.arrow.circlepath"),
            Row(title: "Routes", symbol: RouteLibrary.symbolName),
            Row(title: "GPX export", symbol: "square.and.arrow.up"),
        ]
    }

    let title: LocalizedStringKey
    let rows: [Row]

    var body: some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .textCase(.uppercase)
            .foregroundStyle(Color.cyTextSecondary)
            .accessibilityAddTraits(.isHeader)
            .padding(.top, Spacing.sm)
        ForEach(rows) { row in
            GridRow {
                Image(systemName: row.symbol)
                    .foregroundStyle(Color.cyPrimary)
                    .gridColumnAlignment(.center)
                    .accessibilityHidden(true)
                Text(row.title)
            }
        }
    }
}

// MARK: - Previews

@MainActor
private func trialEndedPreview() -> some View {
    Color.cyBgSecondary
        .sheet(isPresented: .constant(true)) {
            TrialEndedView(store: Store(initialState: TrialEndedFeature.State()) { TrialEndedFeature() })
        }
        .tint(.cyPrimary)
        .fontDesign(.rounded)
}

#Preview("Light") {
    trialEndedPreview()
}

#Preview("Dark") {
    trialEndedPreview().preferredColorScheme(.dark)
}

#Preview("Largest text") {
    trialEndedPreview().dynamicTypeSize(.accessibility5)
}
