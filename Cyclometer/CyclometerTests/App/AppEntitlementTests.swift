import Testing
import Foundation
import ComposableArchitecture
@testable import Cyclometer

/// `AppFeature`'s side of the entitlement (Monetization.md §3, §7): the one subscription, and a
/// ride's access, decided at its start and only ever raised mid-ride.
@MainActor
@Suite("AppFeature — entitlements")
struct AppEntitlementTests {

    @Test("An entitlement change reaches the app and Settings")
    func changeReachesSettings() async {
        let store = TestStore(initialState: AppFeature.State()) { AppFeature() }
        await store.send(.entitlementChanged(.free)) {
            $0.entitlement = .free
            $0.settings.entitlement = .free
        }
        // Read by the screens no parent hands it to (#667).
        #expect(store.state.rides.entitlement == .free)
        #expect(store.state.routes.entitlement == .free)
    }

    @Test("The trial running out mid-ride doesn't take a feature from the ride")
    func expiryWaitsForTheNextRide() async {
        let store = TestStore(initialState: AppFeature.State(
            activeRide: ActiveRideFeature.State(recordingState: .active)
        )) { AppFeature() }
        await store.send(.entitlementChanged(.free)) {
            $0.entitlement = .free
            $0.settings.entitlement = .free
        }
        #expect(store.state.activeRide?.hasFullAccess == true)
    }

    @Test("An unlock bought mid-ride applies at once")
    func unlockAppliesMidRide() async {
        var ride = ActiveRideFeature.State(recordingState: .active)
        ride.hasFullAccess = false
        let store = TestStore(initialState: AppFeature.State(activeRide: ride, entitlement: .free)) {
            AppFeature()
        }
        await store.send(.entitlementChanged(.unlocked)) {
            $0.entitlement = .unlocked
            $0.settings.entitlement = .unlocked
            $0.activeRide?.hasFullAccess = true
            // Asked once the ride is over (#793).
            $0.isHealthBackfillOfferDue = true
        }
    }

    /// The ride's locks go by its own access, so this is the whole of "keeps weather until it ends" (#792).
    @Test("A ride begun in the trial still fetches weather and shows its radar once the trial is over")
    func trialRideKeepsWeatherAndRadar() async {
        let car = RadarTarget(id: VariaRadarClient.vehicleSlotIDs[0], relativeVelocityMPS: -8, rangeMetres: 40,
                              threatLevel: .warning)
        let store = rideStore(AppFeature.State(activeRide: ActiveRideFeature.State(recordingState: .active)), .free)
        await store.send(.entitlementChanged(.free))
        await store.send(.activeRide(.radarTargetsUpdated([car])))
        #expect(store.state.activeRide?.radarTargets == [car])
        await store.send(.activeRide(.locationUpdated(LocationUpdate(
            coordinate: Coordinate(latitude: 36.05, longitude: -80), altitude: 100, speed: 6,
            horizontalAccuracy: 5, heading: 90, timestamp: Self.now
        ))))
        await store.receive(\.activeRide.weather.forecastLoaded)
        #expect(store.state.activeRide?.weather.forecast != nil)
        await store.skipInFlightEffects(strict: false)
    }

    @Test("An unlock bought mid-ride brings the obscured dashboard pages back as they were")
    func unlockRestoresDashboardPages() async {
        var ride = ActiveRideFeature.State(recordingState: .active)
        ride.hasFullAccess = false
        let store = TestStore(initialState: AppFeature.State(activeRide: ride, entitlement: .free)) {
            AppFeature()
        }
        store.exhaustivity = .off
        let layout = store.state.activeRide?.dashboardLayout
        #expect(store.state.activeRide?.obscuredPageIDs.isEmpty == false)
        await store.send(.entitlementChanged(.unlocked))
        #expect(store.state.activeRide?.obscuredPageIDs.isEmpty == true)
        #expect(store.state.activeRide?.dashboardLayout == layout)
    }

    @Test("A resolution for another ride, or one that would undo an unlock, changes nothing")
    func staleResolutionIgnored() async {
        let ride = ActiveRideFeature.State(rideId: UUID(1), recordingState: .active)
        let store = TestStore(initialState: AppFeature.State(activeRide: ride, entitlement: .unlocked)) {
            AppFeature()
        }
        await store.send(.rideAccessResolved(rideId: UUID(2), hasFullAccess: false))
        await store.send(.rideAccessResolved(rideId: UUID(1), hasFullAccess: false))
        #expect(store.state.activeRide?.hasFullAccess == true)
    }

    @Test("A fresh ride starts with the app's access")
    func freshRideWhileFree() async {
        let store = rideStore(AppFeature.State(entitlement: .free), .free)
        await store.send(.startRideButtonTapped)
        await store.send(.startSheet(.presented(.delegate(.startRide(rideId: UUID(0), route: nil)))))
        #expect(store.state.activeRide?.hasFullAccess == false)
        await store.receive(\.activeRide.task)
        await store.skipInFlightEffects()
    }

    @Test("A ride started before the launch's first answer records the first ride, then is corrected")
    func freshRideBeforeFirstAnswer() async {
        let firstRides = LockIsolated<[Date]>([])
        var entitlements = EntitlementsClient.free
        entitlements.recordFirstRide = { date in firstRides.withValue { $0.append(date) } }
        // Still the launch's guess, a full trial, but the client says Free.
        let store = rideStore(AppFeature.State(), entitlements)
        await store.send(.startRideButtonTapped)
        await store.send(.startSheet(.presented(.delegate(.startRide(rideId: UUID(0), route: nil)))))
        #expect(store.state.activeRide?.hasFullAccess == true)
        await store.receive(\.rideAccessResolved)
        #expect(store.state.activeRide?.hasFullAccess == false)
        // Recorded first, in the same effect.
        #expect(firstRides.value == [Self.now])
        await store.skipInFlightEffects()
    }

    @Test("A ride resumed after the trial ran out keeps what it started with")
    func resumedRideKeepsTrialAccess() async {
        let rideId = UUID(7)
        let rideStart = Date(timeIntervalSince1970: 900_000)
        let asked = LockIsolated<[Date]>([])
        var entitlements = EntitlementsClient.free
        entitlements.fullAccessAtRideStart = { date in
            asked.withValue { $0.append(date) }
            return date == rideStart
        }
        let summary = RideSummaryUpdate(
            rideId: rideId, recordingState: .active,
            durationSeconds: 120, distanceMeters: 800, averageSpeedMPS: 5, maxSpeedMPS: 9
        )
        let store = rideStore(AppFeature.State(entitlement: .free), entitlements) {
            $0.persistenceClient = .mock(
                rideExportMetadata: [rideId: RideExportMetadata(title: "", startedAt: rideStart)],
                resumableRide: summary
            )
        }

        await store.send(.resumableRideFetched(summary))
        #expect(store.state.activeRide?.hasFullAccess == false)
        await store.receive(\.rideAccessResolved)
        #expect(store.state.activeRide?.hasFullAccess == true)
        #expect(asked.value == [rideStart])
        await store.skipInFlightEffects()
    }

    @Test("A resumed ride starts the trial at its own start, if the kill came before that was recorded")
    func resumedFirstRideStartsTheTrial() async {
        let rideId = UUID(7)
        let rideStart = Date(timeIntervalSince1970: 900_000)
        let firstRides = LockIsolated<[Date]>([])
        // Free against the launch's guess, so an action marks the effect's end.
        var entitlements = EntitlementsClient.free
        entitlements.recordFirstRide = { date in firstRides.withValue { $0.append(date) } }
        let summary = RideSummaryUpdate(
            rideId: rideId, recordingState: .active,
            durationSeconds: 120, distanceMeters: 800, averageSpeedMPS: 5, maxSpeedMPS: 9
        )
        let store = rideStore(AppFeature.State(), entitlements) {
            $0.persistenceClient = .mock(
                rideExportMetadata: [rideId: RideExportMetadata(title: "", startedAt: rideStart)],
                resumableRide: summary
            )
        }

        await store.send(.resumableRideFetched(summary))
        await store.receive(\.rideAccessResolved)
        // Recorded first, in the same effect.
        #expect(firstRides.value == [rideStart])
        await store.skipInFlightEffects()
    }

    @Test("Settings → Debug hands the trial day to the client")
    func debugMenuSetsTrialDay() async {
        let days = LockIsolated<[Int?]>([])
        let store = TestStore(initialState: SettingsFeature.State()) {
            SettingsFeature()
        } withDependencies: {
            $0.entitlements.debugSetTrialDay = { day in days.withValue { $0.append(day) } }
        }
        await store.send(.debugTrialDaySet(19))
        await store.send(.debugTrialDaySet(29))
        await store.send(.debugTrialDaySet(nil))
        await store.finish()
        #expect(days.value == [19, 29, nil])
    }

    // MARK: - Helpers

    static let now = Date(timeIntervalSince1970: 1_000_000)

    private func rideStore(
        _ state: AppFeature.State,
        _ entitlements: EntitlementsClient,
        dependencies: (inout DependencyValues) -> Void = { _ in }
    ) -> TestStoreOf<AppFeature> {
        let store = TestStore(initialState: state) {
            AppFeature()
        } withDependencies: {
            $0.calendar = Calendar(identifier: .gregorian)
            $0.continuousClock = TestClock()
            $0.date = .constant(Self.now)
            $0.uuid = .incrementing
            $0.bleCSCClient = .testValue
            $0.bleHRClient = .testValue
            $0.variaRadarClient = .testValue
            $0.locationClient = .testValue
            $0.hapticsClient = .testValue
            $0.screenClient = .testValue
            $0.entitlements = entitlements
            dependencies(&$0)
        }
        store.exhaustivity = .off
        return store
    }
}
