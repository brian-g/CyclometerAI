import ComposableArchitecture
import Foundation
import SwiftUI
import Testing
@testable import Cyclometer

/// A Strava route shared to Acme Ride from another app (#678): the share extension leaves it in
/// `SharedRouteInbox`, and the app takes it as it becomes active and opens S20, or S12.1 first
/// when Strava isn't connected.
///
/// How the Strava tab opens the route is `StravaRoutesFeatureTests`' business; here, that it gets
/// there, and that the rider is looking at it.
@MainActor
@Suite("AppFeature — a route shared from Strava")
struct AppSharedRouteTests {
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)
    private static let routeID = "3533271018670171846"

    private static let account = ConnectedService(
        serviceType: .strava, keychainIdentifier: "strava", athleteID: "1",
        grantedScopes: Set(StravaConfig.requestedScopes), connectedAt: now
    )

    /// A cached copy fetched an hour ago, so the Strava tab opens it without a fetch.
    private static let cached = RouteSummary.cachedStrava(
        try! GPXRouteImporter.route(from: StravaRoutesFeatureTests.gpx),
        stravaRouteID: routeID, fetchedAt: now.addingTimeInterval(-3_600)
    )

    private static func shared(ago age: TimeInterval) -> SharedRoute {
        SharedRoute(stravaRouteID: routeID, sharedAt: now.addingTimeInterval(-age))
    }

    /// The store, and a way to connect Strava mid-test. `configure` runs inside the storage scope,
    /// so the state's `@SharedReader` preferences read the seeded account and onboarding.
    private func makeStore(
        connected: Bool,
        onboarded: Bool = true,
        inbox: SharedRoute?,
        takes: LockIsolated<Int> = LockIsolated(0),
        _ configure: (inout AppFeature.State) -> Void = { _ in }
    ) -> (TestStoreOf<AppFeature>, connect: () -> Void) {
        let storage = FileStorage.inMemory
        let waiting = LockIsolated(inbox)
        return withDependencies {
            $0.defaultFileStorage = storage
        } operation: {
            @Shared(.appPreferences) var preferences
            $preferences.withLock {
                $0.hasCompletedOnboarding = onboarded
                if connected { $0.connectedServices = [Self.account] }
            }
            var initial = AppFeature.State()
            configure(&initial)
            let store = TestStore(initialState: initial) {
                AppFeature()
            } withDependencies: {
                $0.defaultFileStorage = storage
                $0.date = .constant(Self.now)
                $0.continuousClock = TestClock()
                $0.uuid = .incrementing
                $0.bleCSCClient = .testValue
                $0.bleHRClient = .testValue
                $0.variaRadarClient = .testValue
                $0.locationClient = .testValue
                $0.hapticsClient = .testValue
                $0.healthKitClient = .testValue
                $0.mapSnapshotClient = .testValue
                $0.persistenceClient = .mock(stravaRoutes: [Self.cached])
                $0.strava = .mock()
                $0.sharedRouteInbox.take = {
                    takes.withValue { $0 += 1 }
                    return waiting.withValue { route in defer { route = nil }; return route }
                }
            }
            // The rest of `scenePhaseChanged` is covered elsewhere.
            store.exhaustivity = .off(showSkippedAssertions: false)
            return (store, { $preferences.withLock { $0.connectedServices = [Self.account] } })
        }
    }

    @Test("Connected: becoming active opens the shared route's S20 from the Strava tab, popping what was there")
    func connectedOpensS20() async {
        let (store, _) = makeStore(connected: true, inbox: Self.shared(ago: 60)) {
            $0.selectedTab = .rides
            $0.routes.path.append(.route(RouteDetailFeature.State(summary: RouteSummary.previewRoutes[0])))
        }

        await store.send(.scenePhaseChanged(.active))
        await store.receive(\.sharedRouteReceived) {
            $0.selectedTab = .routes
            $0.routes.source = .strava
            $0.routes.path.removeAll()
        }
        await store.receive(\.routes.strava.openSharedRoute)
        await store.receive(\.routes.strava.delegate.open)
        #expect(store.state.routes.path.count == 1)
        #expect(store.state.routes.path.last?.route?.summary.stravaRouteID == Self.routeID)
        await store.finish()
    }

    @Test("A route shared more than ten minutes ago doesn't open")
    func expiredRouteIgnored() async {
        let (store, _) = makeStore(connected: true, inbox: Self.shared(ago: AppFeature.sharedRouteLifetime + 1))

        await store.send(.scenePhaseChanged(.active))
        await store.receive(\.sharedRouteReceived)
        await store.finish()
        #expect(store.state.selectedTab == .rides)
        #expect(store.state.routes.path.isEmpty)
    }

    @Test("Over onboarding, a shared route is dropped")
    func onboardingDropsTheRoute() async {
        let takes = LockIsolated(0)
        let (store, _) = makeStore(connected: true, onboarded: false, inbox: Self.shared(ago: 60), takes: takes) {
            $0.onboarding = OnboardingFeature.State(step: .welcome)
        }

        await store.send(.scenePhaseChanged(.active))
        await store.receive(\.sharedRouteReceived)
        await store.finish()
        #expect(takes.value == 1, "Taken, so it doesn't open at a later `.active`")
        #expect(store.state.selectedTab == .rides)
        #expect(store.state.routes.path.isEmpty)
        #expect(store.state.pendingSharedStravaRouteID == nil)
    }

    @Test("Not onboarded, before `.task` has presented onboarding, a shared route is dropped")
    func notOnboardedAheadOfTaskDropsTheRoute() async {
        let (store, _) = makeStore(connected: false, onboarded: false, inbox: Self.shared(ago: 60))

        await store.send(.scenePhaseChanged(.active))
        await store.receive(\.sharedRouteReceived)
        await store.finish()
        #expect(store.state.selectedTab == .rides)
        #expect(store.state.settings.path.isEmpty)
        #expect(store.state.pendingSharedStravaRouteID == nil)
    }

    @Test("Not connected: S12.1 opens with the reason, and its connect opens the route")
    func notConnectedConnectsFirst() async {
        let (store, connect) = makeStore(connected: false, inbox: Self.shared(ago: 60))

        await store.send(.sharedRouteReceived(Self.shared(ago: 60))) {
            $0.selectedTab = .settings
            $0.pendingSharedStravaRouteID = Self.routeID
        }
        let account = store.state.settings.path.last?.stravaAccount
        #expect(store.state.settings.path.count == 1)
        #expect(account?.connectReason == AccountsFeature.sharedRouteReason)

        connect()
        await store.send(.settings(.delegate(.stravaConnected))) {
            $0.pendingSharedStravaRouteID = nil
            $0.selectedTab = .routes
            $0.routes.source = .strava
        }
        await store.receive(\.routes.strava.openSharedRoute)
        await store.receive(\.routes.strava.delegate.open)
        #expect(store.state.routes.path.last?.route?.summary.stravaRouteID == Self.routeID)
        await store.finish()
    }

    @Test("Leaving S12.1 without connecting drops the shared route; a later connect opens nothing")
    func leavingS121DropsTheRoute() async throws {
        let (store, connect) = makeStore(connected: false, inbox: nil)

        await store.send(.sharedRouteReceived(Self.shared(ago: 60)))
        let id = try #require(store.state.settings.path.ids.last)
        await store.send(.settings(.path(.popFrom(id: id)))) {
            $0.pendingSharedStravaRouteID = nil
        }

        connect()
        await store.send(.settings(.delegate(.stravaConnected)))
        await store.finish()
        #expect(store.state.selectedTab == .settings)
    }

    @Test("Changing tab without connecting drops the shared route, and S12.1 stops giving the reason")
    func changingTabDropsTheRoute() async {
        let (store, _) = makeStore(connected: false, inbox: nil)

        await store.send(.sharedRouteReceived(Self.shared(ago: 60)))
        await store.send(.tabSelected(.rides)) {
            $0.selectedTab = .rides
            $0.pendingSharedStravaRouteID = nil
        }
        #expect(store.state.settings.path.count == 1, "S12.1 stays on the Settings stack")
        #expect(store.state.settings.path.last?.stravaAccount?.connectReason == nil)
    }
}
