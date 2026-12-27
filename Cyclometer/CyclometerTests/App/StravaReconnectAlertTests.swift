import ComposableArchitecture
import Foundation
import Testing
@testable import Cyclometer

/// "Ride Not Sent to Strava": an upload Strava refuses the account for tells the rider, on whatever
/// screen they are, and Reconnect leads to S12.1.
@MainActor
@Suite("Strava reconnect alert")
struct StravaReconnectAlertTests {
    private static let rideId = UUID(0)
    private static let other = UUID(1)

    private func makeStore(
        isDisconnected: Bool = true,
        state change: (inout AppFeature.State) -> Void = { _ in }
    ) -> TestStoreOf<AppFeature> {
        let storage = FileStorage.inMemory
        let memory = InMemoryStorage()
        let store = withDependencies {
            $0.defaultFileStorage = storage
            $0.defaultInMemoryStorage = memory
        } operation: {
            @Shared(.appPreferences) var preferences
            $preferences.withLock { $0.connectedServices = [RideDetailSyncedToTests.account(isDisconnected: isDisconnected)] }
            var state = AppFeature.State()
            state.hasCheckedForResumableRide = true
            change(&state)
            return TestStore(initialState: state) {
                AppFeature()
            } withDependencies: {
                $0.defaultFileStorage = storage
                $0.defaultInMemoryStorage = memory
                $0.persistenceClient = .mock()
                $0.date = .constant(Date(timeIntervalSince1970: 2_000_000))
                $0.continuousClock = TestClock()
            }
        }
        store.exhaustivity = .off
        return store
    }

    private func refuse(_ rideId: UUID = rideId) -> AppFeature.Action {
        .syncQueue(.jobFinished(rideId: rideId, outcome: .waitingOnRider))
    }

    @Test("a refused upload says so, and several refused together say it once")
    func asksOnce() async {
        let store = makeStore()
        await store.send(refuse())
        #expect(store.state.stravaReconnect == .rideNotSentToStrava)
        await store.send(refuse(Self.other))
        await store.send(.stravaReconnect(.dismiss))
        #expect(store.state.stravaReconnect == nil)
        #expect(!store.state.isStravaReconnectDue)
    }

    @Test("an upload that can pass by itself says nothing")
    func waitingSaysNothing() async {
        let store = makeStore(isDisconnected: false)
        await store.send(.syncQueue(.jobFinished(rideId: Self.rideId, outcome: .waiting)))
        #expect(store.state.stravaReconnect == nil)
        #expect(!store.state.isStravaReconnectDue)
        await store.skipInFlightEffects(strict: false)
    }

    @Test("the rider disconnecting Strava themselves, mid-upload, isn't told about it")
    func ownDisconnectSaysNothing() async {
        let store = makeStore()
        store.state.settings.$preferences.withLock { $0.connectedServices = [] }
        await store.send(refuse())
        #expect(store.state.stravaReconnect == nil)
        #expect(!store.state.isStravaReconnectDue)
    }

    @Test("it waits for a tab's sheet to close")
    func waitsForSheet() async {
        let store = makeStore { $0.rides.paywall = PaywallFeature.State(feature: .services) }
        await store.send(refuse())
        #expect(store.state.stravaReconnect == nil)
        await store.send(.rides(.paywall(.dismiss)))
        #expect(store.state.stravaReconnect == .rideNotSentToStrava)
    }

    @Test("reconnected before it could show, it never does")
    func reconnectedFirst() async {
        let store = makeStore { $0.rides.paywall = PaywallFeature.State(feature: .services) }
        await store.send(refuse())
        store.state.settings.$preferences.withLock { $0.connectedServices = [RideDetailSyncedToTests.account()] }
        await store.send(.rides(.paywall(.dismiss)))
        #expect(store.state.stravaReconnect == nil)
        #expect(!store.state.isStravaReconnectDue)
    }

    @Test("Reconnect opens S12.1, from the alert and from S15 on either tab", arguments: [
        AppFeature.Action.stravaReconnect(.presented(.reconnect)),
        .rides(.delegate(.reconnectStrava)), .routes(.delegate(.reconnectStrava)),
    ])
    func reconnectOpensAccount(_ action: AppFeature.Action) async {
        let store = makeStore { $0.stravaReconnect = .rideNotSentToStrava }
        await store.send(action)
        #expect(store.state.selectedTab == .settings)
        #expect(store.state.settings.path.count == 1)
        #expect(store.state.settings.path.first?.is(\.stravaAccount) == true)
    }
}
