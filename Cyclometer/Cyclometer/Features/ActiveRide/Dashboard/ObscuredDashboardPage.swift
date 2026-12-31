import ComposableArchitecture
import SwiftUI

/// A dashboard page past the Free tier's one (#791, Sketch "S05 - Obscured"): the rider's page,
/// blurred, under the offer that brings it back. The layout isn't touched (Monetization.md §4).
///
/// Only the page is covered. The radar lane, turn overlay, banners and ride controls sit outside it
/// (`RideDashboardView`), and a swipe still pages.
struct ObscuredDashboardPage: View {
    let page: DashboardPage
    let store: StoreOf<ActiveRideFeature>

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        ZStack {
            if !reduceTransparency {
                DashboardPageView(page: page, store: store)
                    // No wiggle, remove buttons or add-here slots: an obscured page isn't edited.
                    .environment(\.isEditingDashboard, false)
                    .blur(radius: Spacing.obscuredBlur)
                    // Keeps the blur off the neighbouring page. Not a plain clip, which would cut a
                    // map's bleed at the safe area (UX.md §S05).
                    .mask { Rectangle().ignoresSafeArea(edges: .vertical) }
                    .allowsHitTesting(false)
                    // Each widget hides itself: it sets `accessibilityHidden` for edit mode, and an
                    // explicit `false` in there wins over one hidden out here.
                    .environment(\.isDashboardPageObscured, true)
            }
            Color.cyBgSecondary
                .opacity(reduceTransparency ? 1 : Opacity.obscuredPage)
                .ignoresSafeArea(edges: .vertical)
                .accessibilityHidden(true)
            offer
        }
    }

    private var offer: some View {
        VStack(spacing: Spacing.xl) {
            Text("More Dashboard Pages")
                .font(.largeTitle)
                .foregroundStyle(Color.cyTextPrimary)
                .accessibilityAddTraits(.isHeader)
            Text("This page is saved. Unlock Acme Ride to use it again.")
                .font(.title3)
                .foregroundStyle(Color.cyTextPrimary)
            Button("Unlock") { store.send(.unlockTapped(.extraDashboardPages)) }
                .font(.headline)
                .buttonStyle(.glassProminent)
                .tint(.cyPrimary)
                .controlSize(.large)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, Spacing.xxl)
    }
}

extension EnvironmentValues {
    /// The page is drawn under the unlock offer (#791), so VoiceOver skips its widgets.
    @Entry var isDashboardPageObscured = false
}

// MARK: - Previews

@MainActor
private func obscuredPreview() -> some View {
    withDependencies {
        $0.defaultFileStorage = .inMemory
        $0.persistenceClient = .mock()
    } operation: {
        var state = ActiveRideFeature.State.addWidgetSample
        state.hasFullAccess = false
        // Map-free, so the canvas stays responsive.
        return ObscuredDashboardPage(
            page: DashboardLayout.factory.pages[2],
            store: Store(initialState: state) { EmptyReducer() }
        )
        .background(Color.cyBgSecondary)
    }
}

#Preview("Light") {
    obscuredPreview()
}

#Preview("Dark") {
    obscuredPreview()
        .preferredColorScheme(.dark)
}

#Preview("Large Text") {
    obscuredPreview()
        .dynamicTypeSize(.accessibility3)
}
