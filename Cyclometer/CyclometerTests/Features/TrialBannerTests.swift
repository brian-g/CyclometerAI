import ComposableArchitecture
import Foundation
import Testing
@testable import Cyclometer

/// S14's trial banner (#789, UX.md §S14): days 19 to 28, until dismissed or unlocked.
@MainActor
@Suite("RidesFeature — trial banner")
struct TrialBannerTests {
    private func makeStore(_ initialEntitlement: EntitlementState) -> TestStoreOf<RidesFeature> {
        let storage = FileStorage.inMemory
        let memory = InMemoryStorage()
        return withDependencies {
            $0.defaultFileStorage = storage
            $0.defaultInMemoryStorage = memory
        } operation: {
            @Shared(.entitlement) var entitlement
            $entitlement.withLock { $0 = initialEntitlement }
            return TestStore(initialState: RidesFeature.State()) {
                RidesFeature()
            } withDependencies: {
                $0.defaultFileStorage = storage
                $0.defaultInMemoryStorage = memory
            }
        }
    }

    @Test("Counts the trial's last ten days", arguments: [
        (EntitlementState.trial(daysRemaining: 28), Int?.none), (.trial(daysRemaining: 11), nil),
        (.trial(daysRemaining: 10), 10), (.trial(daysRemaining: 1), 1), (.free, nil), (.unlocked, nil),
    ])
    func days(_ entitlement: EntitlementState, _ expected: Int?) {
        #expect(makeStore(entitlement).state.trialBannerDaysLeft == expected)
    }

    @Test("Dismissed, it's put away and saved")
    func dismissed() async {
        let store = makeStore(.trial(daysRemaining: 10))
        await store.send(.trialBannerDismissed) {
            $0.$preferences.withLock { $0.hasDismissedTrialBanner = true }
        }
        #expect(store.state.trialBannerDaysLeft == nil)
    }

    @Test("A tap opens the paywall, and closing it sends no ride")
    func tapped() async {
        let store = makeStore(.trial(daysRemaining: 3))
        await store.send(.trialBannerTapped) { $0.paywall = PaywallFeature.State(feature: nil) }
        await store.send(.paywall(.dismiss)) { $0.paywall = nil }
        await store.send(.paywallClosed)
    }

    @Test("Its price is the App Store's, or none when that can't be reached", arguments: ["9,99 €", nil])
    func price(_ price: String?) async {
        let store = makeStore(.trial(daysRemaining: 3))
        store.dependencies.entitlements.displayPrice = {
            guard let price else { throw EntitlementsError.productUnavailable }
            return price
        }
        await store.send(.trialBannerAppeared)
        if let price {
            await store.receive(\.trialBannerPriceLoaded) { $0.trialBannerPrice = price }
        } else {
            await store.receive(\.trialBannerPriceLoaded)
        }
    }
}
