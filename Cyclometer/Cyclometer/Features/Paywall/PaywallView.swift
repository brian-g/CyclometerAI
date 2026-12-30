import ComposableArchitecture
import SwiftUI

/// The paywall sheet (UX.md §S23, #788): what the tap unlocks, everything else included, and the
/// one purchase. The button and its small print sit pinned under the list, so they stay in reach
/// at any text size. A bar, not an inset: the list scrolls under it at large sizes, and only a bar
/// gets the scroll edge effect that keeps the rows from showing through the small print.
struct PaywallView: View {
    @Bindable var store: StoreOf<PaywallFeature>

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Spacing.xl) {
                    hero
                    included
                }
                .padding(.horizontal, Spacing.lg)
                .padding(.vertical, Spacing.lg)
                .frame(maxWidth: .infinity)
            }
            .safeAreaBar(edge: .bottom) { purchase }
            .sheetCloseButton()
            .alert($store.scope(state: \.alert, action: \.alert))
        }
        .task { await store.send(.task).finish() }
    }

    private var hero: some View {
        VStack(spacing: Spacing.md) {
            Image(systemName: store.feature?.paywallSymbol ?? "lock.open.fill")
                .font(.largeTitle)
                .imageScale(.large)
                .foregroundStyle(Color.cyPrimary)
                .accessibilityHidden(true)
            Text(store.feature?.paywallHeadline ?? "Get everything in Acme Ride")
                .font(.title.bold())
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private var included: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            Text(store.feature == nil ? "Included" : "Also included")
                .font(.subheadline.weight(.semibold))
                .textCase(.uppercase)
                .foregroundStyle(Color.cyTextSecondary)
                .accessibilityAddTraits(.isHeader)
            // A grid, so each symbol sits in one column and the titles line up after it.
            Grid(alignment: .leading, horizontalSpacing: Spacing.md, verticalSpacing: Spacing.md) {
                ForEach(GatedFeature.paywallIncluded(besides: store.feature), id: \.self) { feature in
                    GridRow {
                        Image(systemName: feature.paywallSymbol)
                            .foregroundStyle(Color.cyPrimary)
                            .gridColumnAlignment(.center)
                            .accessibilityHidden(true)
                        Text(feature.paywallIncludedTitle)
                    }
                }
            }
            .font(.body)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var purchase: some View {
        VStack(spacing: Spacing.sm) {
            Button { store.send(.unlockTapped) } label: {
                HStack(spacing: Spacing.sm) {
                    if store.price == .loading || store.inFlight == .purchase {
                        ProgressView()
                    }
                    Text(unlockTitle)
                }
                .frame(maxWidth: .infinity)
            }
            .font(.headline)
            .buttonStyle(.glassProminent)
            .tint(.cyPrimary)
            .controlSize(.large)
            .disabled(!store.canPurchase)

            Text("No subscription. Yours forever.")
                .font(.footnote)
                .foregroundStyle(Color.cyTextSecondary)

            if store.price == .unavailable {
                HStack(spacing: Spacing.xs) {
                    Text("Can't reach the App Store.")
                        .foregroundStyle(Color.cyTextSecondary)
                    Button("Try Again") { store.send(.retryPriceTapped) }
                }
                .font(.footnote)
            } else if store.isAwaitingApproval {
                Text("Waiting for approval. Acme Ride unlocks when it's approved.")
                    .font(.footnote)
                    .foregroundStyle(Color.cyTextSecondary)
            }

            Button { store.send(.restoreTapped) } label: {
                if store.inFlight == .restore {
                    ProgressView()
                } else {
                    Text("Restore Purchase")
                }
            }
            .font(.subheadline)
            .disabled(store.inFlight != nil)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, Spacing.lg)
        .padding(.bottom, Spacing.sm)
    }

    /// The price only once the App Store has given it: never a hard-coded one.
    private var unlockTitle: String {
        guard case .loaded(let price) = store.price else { return "Unlock Acme Ride" }
        return "Unlock Acme Ride — \(price) once"
    }
}

// MARK: - Previews

@MainActor
private func paywallPreview(
    _ feature: GatedFeature?,
    price: PaywallFeature.Price = .loaded("$9.99"),
    inFlight: PaywallFeature.InFlight? = nil,
    isAwaitingApproval: Bool = false
) -> some View {
    var state = PaywallFeature.State(feature: feature)
    state.price = price
    state.inFlight = inFlight
    state.isAwaitingApproval = isAwaitingApproval
    // Held, so the sheet's .task loads nothing over the state shown.
    return Color.cyBgSecondary
        .sheet(isPresented: .constant(true)) {
            PaywallView(store: Store(initialState: state) { EmptyReducer() })
        }
}

#Preview("Loaded — Radar") {
    paywallPreview(.radar)
}

#Preview("Loaded — No trigger") {
    paywallPreview(nil)
}

#Preview("Loaded — Sensors") {
    paywallPreview(.extraSensors)
}

#Preview("Loading") {
    paywallPreview(.weather, price: .loading)
}

#Preview("Price unavailable") {
    paywallPreview(.appleHealth, price: .unavailable)
}

#Preview("Purchasing") {
    paywallPreview(.services, inFlight: .purchase)
}

#Preview("Pending") {
    paywallPreview(.extraDashboardPages, isAwaitingApproval: true)
}

#Preview("Dark") {
    paywallPreview(.radar)
        .preferredColorScheme(.dark)
}
