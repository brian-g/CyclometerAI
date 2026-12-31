import Testing
import Foundation
import ComposableArchitecture
@testable import Cyclometer

/// The paywall's purchase and restore outcomes (Monetization.md §5, UX.md §S23, #788): an unlock
/// closes the sheet, anything else leaves it open and says what happened, or says nothing for a
/// cancel.
@MainActor
@Suite("PaywallFeature")
struct PaywallFeatureTests {

    /// A Free client whose `updates` stays open and quiet, and a dismiss that counts.
    @MainActor
    struct Fixture {
        var client = EntitlementsClient.free
        let dismissals = LockIsolated(0)
        let updates: AsyncStream<EntitlementState>
        let update: AsyncStream<EntitlementState>.Continuation

        init() {
            (updates, update) = AsyncStream<EntitlementState>.makeStream()
            let updates = updates
            client.updates = { updates }
        }

        func store(
            _ state: PaywallFeature.State = PaywallFeatureTests.loaded(.radar)
        ) -> TestStoreOf<PaywallFeature> {
            TestStore(initialState: state) {
                PaywallFeature()
            } withDependencies: { [client, dismissals] in
                $0.entitlements = client
                $0.dismiss = DismissEffect { dismissals.withValue { $0 += 1 } }
            }
        }
    }

    static func loaded(_ feature: GatedFeature) -> PaywallFeature.State {
        var state = PaywallFeature.State(feature: feature)
        state.price = .loaded("$9.99")
        return state
    }

    // MARK: Price

    @Test("The price comes from the App Store")
    func priceLoads() async {
        let fixture = Fixture()
        let store = fixture.store(PaywallFeature.State(feature: .weather))
        let task = await store.send(.task)
        await store.receive(\.priceLoaded) { $0.price = .loaded("$9.99") }
        #expect(store.state.canPurchase)
        await task.cancel()
    }

    @Test("No App Store, no price and no purchase; Try Again loads it")
    func priceUnavailableThenRetry() async {
        var fixture = Fixture()
        let calls = LockIsolated(0)
        fixture.client.displayPrice = {
            calls.withValue { $0 += 1 }
            guard calls.value > 1 else { throw EntitlementsError.productUnavailable }
            return "9,99 €"
        }
        let store = fixture.store(PaywallFeature.State(feature: .weather))
        let task = await store.send(.task)
        await store.receive(\.priceLoaded) { $0.price = .unavailable }
        #expect(!store.state.canPurchase)
        await store.send(.unlockTapped)

        await store.send(.retryPriceTapped) { $0.price = .loading }
        await store.receive(\.priceLoaded) { $0.price = .loaded("9,99 €") }
        await task.cancel()
    }

    // MARK: Purchase

    @Test("A purchase that unlocks closes the sheet")
    func purchaseSuccessDismisses() async {
        let fixture = Fixture()
        let store = fixture.store()
        await store.send(.unlockTapped) { $0.inFlight = .purchase }
        await store.receive(\.purchaseFinished) { $0.inFlight = nil }
        #expect(fixture.dismissals.value == 1)
    }

    @Test("A cancelled purchase leaves the sheet open, saying nothing")
    func purchaseCancelStaysOpen() async {
        var fixture = Fixture()
        fixture.client.purchase = { .cancelled }
        let store = fixture.store()
        await store.send(.unlockTapped) { $0.inFlight = .purchase }
        await store.receive(\.purchaseFinished) { $0.inFlight = nil }
        #expect(fixture.dismissals.value == 0)
    }

    @Test("A pending purchase waits for approval; the approval closes the sheet")
    func purchasePendingThenApproved() async {
        var fixture = Fixture()
        fixture.client.purchase = { .pending }
        let store = fixture.store()
        let task = await store.send(.task)
        await store.receive(\.priceLoaded)

        await store.send(.unlockTapped) { $0.inFlight = .purchase }
        await store.receive(\.purchaseFinished) {
            $0.inFlight = nil
            $0.isAwaitingApproval = true
        }
        #expect(fixture.dismissals.value == 0)

        fixture.update.yield(.unlocked)
        await store.receive(\.entitlementChanged)
        #expect(fixture.dismissals.value == 1)
        await task.cancel()
    }

    @Test("A failed purchase shows an alert and stays open")
    func purchaseFailureAlerts() async {
        var fixture = Fixture()
        fixture.client.purchase = { throw EntitlementsError.productUnavailable }
        let store = fixture.store()
        await store.send(.unlockTapped) { $0.inFlight = .purchase }
        await store.receive(\.purchaseFailed) {
            $0.inFlight = nil
            $0.alert = .purchaseFailed
        }
        #expect(fixture.dismissals.value == 0)
    }

    @Test("A purchase the App Store took but StoreKit can't verify never says the rider wasn't charged")
    func purchaseUnverifiedAlerts() async {
        var fixture = Fixture()
        fixture.client.purchase = { throw EntitlementsError.purchaseUnverified }
        let store = fixture.store()
        await store.send(.unlockTapped) { $0.inFlight = .purchase }
        await store.receive(\.purchaseUnverified) {
            $0.inFlight = nil
            $0.alert = .purchaseUnverified
        }
        #expect(fixture.dismissals.value == 0)
    }

    @Test("Nothing starts while a purchase or restore is in flight, or before the price")
    func secondTapIgnored() async {
        let fixture = Fixture()
        var state = Self.loaded(.radar)
        state.inFlight = .purchase
        let store = fixture.store(state)
        await store.send(.unlockTapped)
        await store.send(.restoreTapped)

        let loading = fixture.store(PaywallFeature.State(feature: .radar))
        await loading.send(.unlockTapped)
    }

    // MARK: Restore

    @Test("A restore that finds the unlock closes the sheet")
    func restoreUnlocks() async {
        let fixture = Fixture()
        let store = fixture.store()
        await store.send(.restoreTapped) { $0.inFlight = .restore }
        await store.receive(\.restoreFinished) { $0.inFlight = nil }
        #expect(fixture.dismissals.value == 1)
    }

    @Test("A restore that finds nothing says so")
    func restoreNothingFound() async {
        var fixture = Fixture()
        fixture.client.restore = {}
        let store = fixture.store()
        await store.send(.restoreTapped) { $0.inFlight = .restore }
        await store.receive(\.restoreFinished) {
            $0.inFlight = nil
            $0.alert = .nothingToRestore
        }
        #expect(fixture.dismissals.value == 0)
    }

    @Test("A restore the rider cancels at sign-in says nothing")
    func restoreCancelled() async {
        var fixture = Fixture()
        fixture.client.restore = { throw CancellationError() }
        let store = fixture.store()
        await store.send(.restoreTapped) { $0.inFlight = .restore }
        await store.receive(\.restoreFinished) { $0.inFlight = nil }
        #expect(fixture.dismissals.value == 0)
    }

    @Test("A restore that fails shows an alert")
    func restoreFailed() async {
        var fixture = Fixture()
        fixture.client.restore = { throw EntitlementsError.productUnavailable }
        let store = fixture.store()
        await store.send(.restoreTapped) { $0.inFlight = .restore }
        await store.receive(\.restoreFinished) {
            $0.inFlight = nil
            $0.alert = .restoreFailed
        }
    }

    // MARK: Updates

    @Test("Only an unlock from elsewhere closes the sheet")
    func unlockFromElsewhereDismisses() async {
        let fixture = Fixture()
        let store = fixture.store()
        await store.send(.entitlementChanged(.trial(daysRemaining: 3)))
        await store.send(.entitlementChanged(.free))
        #expect(fixture.dismissals.value == 0)
        await store.send(.entitlementChanged(.unlocked))
        #expect(fixture.dismissals.value == 1)
    }
}

/// What the paywall says per trigger (Monetization.md §5).
@Suite("GatedFeature — paywall copy")
struct GatedFeaturePaywallTests {

    @Test("One headline per feature, as §5's table", arguments: GatedFeature.allCases)
    func headline(_ feature: GatedFeature) {
        let expected: [GatedFeature: String] = [
            .extraSensors: "Use more than 3 sensors",
            .radar: "Radar alerts on your dashboard",
            .arGlasses: "Ride data in your glasses",
            .extraDashboardPages: "Build more dashboard pages",
            .weather: "Live weather on your ride",
            .appleHealth: "Save rides to Apple Health",
            .services: "Send rides to Strava and more",
        ]
        #expect(feature.paywallHeadline == expected[feature])
    }

    @Test("Also included: everything but the trigger, AR glasses and extra sensors (#790)", arguments: GatedFeature.allCases)
    func included(_ trigger: GatedFeature) {
        let included = GatedFeature.paywallIncluded(besides: trigger)
        #expect(Set(included) == Set(GatedFeature.allCases).subtracting([trigger, .arGlasses, .extraSensors]))
        #expect(included.count == Set(included).count)
    }

    @Test("Opened for the unlock itself, the list is everything it includes (#789)")
    func generalPaywallListsEverything() {
        #expect(GatedFeature.paywallIncluded(besides: nil) == [
            .extraDashboardPages, .radar, .weather, .appleHealth, .services,
        ])
    }
}
