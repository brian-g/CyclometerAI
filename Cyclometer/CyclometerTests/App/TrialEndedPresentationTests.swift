import ComposableArchitecture
import Foundation
import Testing
@testable import Cyclometer

/// The day-29 sheet (#789, UX.md §S24): once, never over a ride or anything else on screen, and gone
/// as the app is unlocked.
@MainActor
@Suite("AppFeature — trial ended")
struct TrialEndedPresentationTests {

    /// Launched, on the trial's last day, with nothing on screen. `change` alters that inside the
    /// store's storage.
    private func makeStore(
        hasSeen: Bool = false,
        entitlements: EntitlementsClient = .free,
        deferredRides: Int = 0,
        _ change: (inout AppFeature.State) -> Void = { _ in }
    ) -> TestStoreOf<AppFeature> {
        let storage = FileStorage.inMemory
        let store = withDependencies {
            $0.defaultFileStorage = storage
        } operation: {
            @Shared(.appPreferences) var preferences
            $preferences.withLock {
                $0.hasCompletedOnboarding = true
                $0.hasSeenTrialEnded = hasSeen
            }
            var state = AppFeature.State(entitlement: .trial(daysRemaining: 1))
            state.hasCheckedForResumableRide = true
            change(&state)
            return TestStore(initialState: state) {
                AppFeature()
            } withDependencies: {
                $0.defaultFileStorage = storage
                $0.persistenceClient = .mock(deferredHealthRideCount: deferredRides)
                $0.entitlements = entitlements
                $0.bleCSCClient = .testValue
                $0.bleHRClient = .testValue
                $0.variaRadarClient = .testValue
                $0.healthKitClient = .testValue
                $0.date = .constant(Date(timeIntervalSince1970: 2_000_000))
                $0.continuousClock = TestClock()
                $0.uuid = .incrementing
            }
        }
        store.exhaustivity = .off
        return store
    }

    @Test("Shown as the trial ends, and never again once closed")
    func shownOnce() async {
        let store = makeStore()
        await store.send(.entitlementChanged(.free))
        #expect(store.state.trialEnded != nil)
        #expect(!store.state.preferences.hasSeenTrialEnded, "not seen until it's closed")

        await store.send(.trialEnded(.presented(.continueWithFreeTapped)))
        await store.receive(\.trialEnded.dismiss)
        await store.send(.trialEndedDismissalCompleted)
        #expect(store.state.trialEnded == nil)
        #expect(store.state.preferences.hasSeenTrialEnded)

        await store.send(.entitlementChanged(.free))
        #expect(store.state.trialEnded == nil)
    }

    @Test("Not on a launch after it was seen, nor in the trial, nor unlocked", arguments: [
        (true, EntitlementState.free), (false, .trial(daysRemaining: 1)), (false, .unlocked),
    ])
    func notShown(hasSeen: Bool, entitlement: EntitlementState) async {
        let store = makeStore(hasSeen: hasSeen)
        await store.send(.entitlementChanged(entitlement))
        #expect(store.state.trialEnded == nil)
        await store.skipInFlightEffects(strict: false)
    }

    enum Blocker: CaseIterable {
        case ride, minimizedRide, pendingSummary, summary, summaryClosing, startSheet, tabPaywall, storeReset, resumeCheck, importing

        func set(in state: inout AppFeature.State) {
            switch self {
            case .ride:
                state.activeRide = ActiveRideFeature.State(recordingState: .active)
                state.isDashboardPresented = true
            case .minimizedRide: state.activeRide = ActiveRideFeature.State(recordingState: .active)
            case .pendingSummary: state.pendingRideSummary = RideSummaryFeature.State(rideId: UUID(1))
            case .summary: state.rideSummary = RideSummaryFeature.State(rideId: UUID(1))
            case .summaryClosing: state.isSummaryClosing = true
            case .startSheet: state.startSheet = StartSheetFeature.State()
            case .tabPaywall: state.rides.paywall = PaywallFeature.State(feature: .services)
            case .storeReset: state.storeReset = .confirmReset(.available)
            case .resumeCheck: state.hasCheckedForResumableRide = false
            case .importing: state.routes.isImporting = true
            }
        }
    }

    @Test("It waits for whatever is on screen, a recording ride above all", arguments: Blocker.allCases)
    func waits(_ blocker: Blocker) async {
        let store = makeStore { blocker.set(in: &$0) }
        await store.send(.entitlementChanged(.free))
        #expect(store.state.trialEnded == nil)
        #expect(store.state.isTrialEndedDue)
        await store.skipInFlightEffects(strict: false)
    }

    @Test("Held through a ride, it shows only once S10's sheet has gone, deleted or finished", arguments: [true, false])
    func followsSummary(deletes: Bool) async {
        let store = makeStore { $0.rideSummary = RideSummaryFeature.State(rideId: UUID(1)) }
        store.dependencies.healthKitClient.deleteWorkout = { _ in }
        await store.send(.entitlementChanged(.free))
        await store.send(deletes ? .rideSummary(.presented(.delegate(.deleteRide))) : .rideSummary(.dismiss))
        #expect(store.state.rideSummary == nil)
        #expect(store.state.trialEnded == nil, "S10 is still sliding away")

        await store.send(.summaryDismissalCompleted)
        #expect(store.state.trialEnded != nil)
        await store.skipInFlightEffects(strict: false)
    }

    @Test("An unlock closes it, paywall and all, and then asks about Apple Health")
    func unlockCloses() async {
        let store = makeStore(deferredRides: 2)
        await store.send(.entitlementChanged(.free))
        await store.send(.trialEnded(.presented(.unlockTapped)))
        #expect(store.state.trialEnded?.paywall == PaywallFeature.State(feature: nil))

        await store.send(.entitlementChanged(.unlocked))
        #expect(store.state.trialEnded == nil)
        #expect(store.state.preferences.hasSeenTrialEnded)
        #expect(store.state.isHealthBackfillOfferDue, "an alert can't show under a closing sheet")

        await store.send(.trialEndedDismissalCompleted)
        await store.receive(\.healthBackfillCounted)
        #expect(store.state.healthBackfill == .offerHealthBackfill(rideCount: 2))
    }

    @Test("Closing its paywall without unlocking goes back to it")
    func paywallClosedReturns() async {
        let store = makeStore()
        await store.send(.entitlementChanged(.free))
        await store.send(.trialEnded(.presented(.unlockTapped)))
        await store.send(.trialEnded(.presented(.paywall(.dismiss))))
        #expect(store.state.trialEnded == TrialEndedFeature.State())
        #expect(!store.state.preferences.hasSeenTrialEnded)
    }

    /// iCloud can deliver a real start late, with days left (#806).
    @Test("A trial start that arrives late closes it unseen, to show when that trial ends")
    func lateTrialCloses() async {
        let store = makeStore()
        await store.send(.entitlementChanged(.free))
        await store.send(.entitlementChanged(.trial(daysRemaining: 5)))
        #expect(store.state.trialEnded == nil)
        #expect(!store.state.preferences.hasSeenTrialEnded)

        await store.send(.trialEndedDismissalCompleted)
        await store.send(.entitlementChanged(.free))
        #expect(store.state.trialEnded != nil)
    }

    @Test("Start Ride from outside the app takes its place, and it comes back after")
    func startRideWins() async {
        let store = makeStore()
        await store.send(.entitlementChanged(.free))
        await store.send(.intent(.openStartSheet))
        #expect(store.state.startSheet != nil)
        #expect(store.state.trialEnded == nil)
        #expect(!store.state.preferences.hasSeenTrialEnded)

        await store.send(.trialEndedDismissalCompleted)
        #expect(store.state.trialEnded == nil)
        await store.send(.startSheet(.dismiss))
        #expect(store.state.trialEnded != nil)
        await store.skipInFlightEffects(strict: false)
    }

    @Test("A Strava route shared under it waits, and opens the paywall once it has gone")
    func sharedRouteWaits() async {
        let store = makeStore()
        await store.send(.entitlementChanged(.free))
        let route = SharedRoute(stravaRouteID: "42", sharedAt: Date(timeIntervalSince1970: 2_000_000))
        await store.send(.sharedRouteReceived(route, hasFullAccess: false))
        #expect(store.state.heldSharedStravaRouteID == "42")
        #expect(store.state.routes.paywall == nil)

        await store.send(.trialEnded(.dismiss))
        #expect(store.state.routes.paywall == nil)
        await store.send(.trialEndedDismissalCompleted)
        #expect(store.state.routes.paywall != nil)
        #expect(store.state.heldSharedStravaRouteID == nil)
        await store.skipInFlightEffects(strict: false)
    }

    /// The Start Sheet is in the paywall's way, so letting the route go then would lose it.
    @Test("A route waiting under it still waits when Start Ride takes its place")
    func sharedRouteOutlastsStartRide() async {
        let store = makeStore()
        await store.send(.entitlementChanged(.free))
        let route = SharedRoute(stravaRouteID: "42", sharedAt: Date(timeIntervalSince1970: 2_000_000))
        await store.send(.sharedRouteReceived(route, hasFullAccess: false))
        await store.send(.intent(.openStartSheet))
        await store.send(.trialEndedDismissalCompleted)
        #expect(store.state.heldSharedStravaRouteID == "42")

        await store.send(.startSheet(.dismiss))
        #expect(store.state.trialEnded != nil)
        await store.send(.trialEnded(.dismiss))
        await store.send(.trialEndedDismissalCompleted)
        #expect(store.state.routes.paywall != nil)
        #expect(store.state.routes.sharedStravaRouteIDAwaitingUnlock == "42")
        await store.skipInFlightEffects(strict: false)
    }

    /// SwiftUI closes a root sheet when an alert comes up in a tab: a file opened from Files, say.
    @Test("Closed by a tab's alert rather than the rider, it comes back after the alert")
    func tabAlertDoesNotCount() async {
        let store = makeStore()
        await store.send(.entitlementChanged(.free))
        await store.send(.routes(.importResponse(.failure(RouteImportFailure(GPXImportError.malformed)))))
        await store.send(.trialEnded(.dismiss))
        await store.send(.trialEndedDismissalCompleted)
        #expect(store.state.trialEnded == nil)
        #expect(!store.state.preferences.hasSeenTrialEnded)

        await store.send(.routes(.alert(.dismiss)))
        #expect(store.state.trialEnded != nil)
        await store.skipInFlightEffects(strict: false)
    }

    /// The system's sheet and this one can't both show.
    /// The launch's look for a ride can answer before the entitlement does, which reads as a trial until then.
    @Test("The launch doesn't ask for Health access while it's due", arguments: [true, false])
    func healthRequestWaits(isDue: Bool) async {
        let requests = LockIsolated(0)
        let store = makeStore(hasSeen: !isDue) {
            $0.entitlement = .trial(daysRemaining: TrialClock.length)
            $0.hasCheckedForResumableRide = false
        }
        store.dependencies.healthKitClient.requestAuthorization = { requests.withValue { $0 += 1 } }
        await store.send(.resumableRideCheckFinished(foundResumableRide: false))
        await store.finish()
        await store.send(.entitlementChanged(.free))
        #expect(requests.value == (isDue ? 0 : 1))
        #expect((store.state.trialEnded != nil) == isDue)
    }
}
