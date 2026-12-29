import Testing
import Foundation
import ComposableArchitecture
@testable import Cyclometer

/// S12.1 Strava Account (#629): connect, reconnect, disconnect, and what the screen reads.
@MainActor
@Suite("AccountsFeature")
struct AccountsFeatureTests {
    static let connectedAt = Date(timeIntervalSince1970: 1_795_996_800)
    static let ada = StravaAthlete(name: "Ada Lovelace", photoURL: URL(string: "https://example.com/ada.jpg"))

    static func record(
        scopes: Set<String> = Set(StravaConfig.requestedScopes),
        isDisconnected: Bool = false
    ) -> ConnectedService {
        ConnectedService(
            serviceType: .strava,
            keychainIdentifier: StravaConfig.keychainAccount,
            athleteID: "134815",
            grantedScopes: scopes,
            connectedAt: connectedAt,
            isDisconnected: isDisconnected
        )
    }

    /// What `connect` does to the document, as `StravaSession.connect` does: the new record
    /// replaces any earlier one.
    ///
    /// A success waits for `gate` before it writes. Otherwise the write could land while
    /// `send(.connectTapped)` is still running, and TestStore would expect it there, so whether
    /// the test passed would depend on timing. The stream buffers, so the test can open the gate
    /// before or after the script starts waiting.
    enum ConnectScript {
        case succeeds(ConnectedService, gate: AsyncStream<Void>)
        case fails(StravaAuthError)
    }

    /// Each store gets its own in-memory file system, seeded in the same scope (the
    /// `SettingsFeatureTests.makeStore` idiom). The scripted `connect` writes through the same
    /// `Shared`, as the live client writes the document the feature reads.
    private func makeStore(
        record: ConnectedService?,
        connect: ConnectScript = .fails(.cancelled),
        strava: StravaClient = .mock(athlete: ada),
        persistenceClient: PersistenceClient = .testValue,
        initialEntitlement: EntitlementState = .unlocked,
        initialState: (inout AccountsFeature.State) -> Void = { _ in }
    ) -> TestStoreOf<AccountsFeature> {
        let storage = FileStorage.inMemory
        let memory = InMemoryStorage()
        return withDependencies {
            $0.defaultFileStorage = storage
            $0.defaultInMemoryStorage = memory
        } operation: {
            @Shared(.appPreferences) var preferences
            $preferences.withLock { $0.connectedServices = record.map { [$0] } ?? [] }
            @Shared(.entitlement) var entitlement
            $entitlement.withLock { $0 = initialEntitlement }
            var auth = StravaAuthClient.testValue
            auth.connect = { [preferences = $preferences] in
                switch connect {
                case .succeeds(let record, let gate):
                    for await _ in gate { break }
                    preferences.withLock { $0.connectedServices = [record] }
                    return record
                case .fails(let error):
                    throw error
                }
            }
            var state = AccountsFeature.State()
            initialState(&state)
            return TestStore(initialState: state) {
                AccountsFeature()
            } withDependencies: {
                $0.defaultFileStorage = storage
                $0.defaultInMemoryStorage = memory
                $0.stravaAuth = auth
                $0.strava = strava
                $0.persistenceClient = persistenceClient
            }
        }
    }

    // MARK: - Appearing

    @Test("Appearing connected fetches the athlete's name and photo")
    func appearingConnectedFetchesAthlete() async {
        let store = makeStore(record: Self.record())

        await store.send(.task)
        await store.receive(\.uploadsFetched)
        await store.receive(\.athleteFetched) { $0.athlete = Self.ada }
    }

    @Test("Appearing with no account fetches nothing")
    func appearingNotConnectedFetchesNothing() async {
        let store = makeStore(record: nil)
        await store.send(.task)
    }

    /// Strava revoked access: the screen shows Connect, and a fetch would only be refused.
    @Test("Appearing with an account Strava revoked fetches nothing")
    func appearingDisconnectedFetchesNothing() async {
        let store = makeStore(record: Self.record(isDisconnected: true))
        #expect(store.state.account == nil)
        await store.send(.task)
    }

    @Test("A failed athlete fetch leaves the placeholder")
    func athleteFetchFailureKeepsPlaceholder() async {
        var strava = StravaClient.mock()
        strava.athlete = { throw URLError(.notConnectedToInternet) }
        let store = makeStore(record: Self.record(), strava: strava)

        await store.send(.task)
        await store.receive(\.uploadsFetched)
        await store.receive(\.athleteFetched)
        #expect(store.state.athlete == nil)
    }

    // MARK: - Connect

    @Test("Connecting saves the account and fetches the athlete")
    func connectSucceeds() async {
        let (gate, openGate) = AsyncStream.makeStream(of: Void.self)
        let store = makeStore(record: nil, connect: .succeeds(Self.record(), gate: gate))

        await store.send(.connectTapped) { $0.isConnecting = true }
        openGate.yield()
        await store.receive(\.connectFinished) {
            $0.isConnecting = false
            $0.$preferences.withLock { $0.connectedServices = [Self.record()] }
        }
        await store.receive(\.delegate.connected)
        await store.receive(\.uploadsFetched)
        await store.receive(\.athleteFetched) { $0.athlete = Self.ada }
        #expect(store.state.account == Self.record())
    }

    @Test("Closing sign-in, or declining on Strava, says nothing", arguments: [StravaAuthError.cancelled, .denied])
    func connectCancelled(error: StravaAuthError) async {
        let store = makeStore(record: nil, connect: .fails(error))

        await store.send(.connectTapped) { $0.isConnecting = true }
        await store.receive(\.connectFinished) { $0.isConnecting = false }
    }

    @Test("A failed connect says so")
    func connectFails() async {
        let store = makeStore(record: nil, connect: .fails(.tokenService(status: 502)))

        await store.send(.connectTapped) { $0.isConnecting = true }
        await store.receive(\.connectFinished) {
            $0.isConnecting = false
            $0.alert = .stravaConnectFailed
        }
    }

    // MARK: - Permissions at sign-in (#669)

    static let withoutUpload: Set<String> = Set(StravaConfig.requestedScopes).subtracting([StravaConfig.uploadScope])
    static let withoutPrivateRoutes: Set<String> = Set(StravaConfig.requestedScopes).subtracting([StravaConfig.privateDataScope])

    @Test("A sign-in granting every scope says nothing more")
    func connectGrantingEveryScope() async {
        let (gate, openGate) = AsyncStream.makeStream(of: Void.self)
        let store = makeStore(record: nil, connect: .succeeds(Self.record(), gate: gate))

        await store.send(.connectTapped) { $0.isConnecting = true }
        openGate.yield()
        await store.receive(.connectFinished(.connected(missing: []))) {
            $0.isConnecting = false
            $0.$preferences.withLock { $0.connectedServices = [Self.record()] }
        }
        await store.receive(\.delegate.connected)
        await store.receive(\.uploadsFetched)
        await store.receive(\.athleteFetched) { $0.athlete = Self.ada }
        #expect(store.state.alert == nil)
    }

    @Test("A sign-in without the upload scope isn't saved, says so, and offers to sign in again")
    func connectWithoutUploadScope() async {
        let store = makeStore(record: nil, connect: .fails(.requiredScopeMissing(granted: Self.withoutUpload)))
        let missing = StravaPermission.all.filter { $0.scope == StravaConfig.uploadScope }

        await store.send(.connectTapped) { $0.isConnecting = true }
        await store.receive(.connectFinished(.missingRequired(missing))) {
            $0.isConnecting = false
            $0.alert = .stravaPermissionsMissing(missing, result: .notConnected, signInAgain: .signInAgain)
        }
        // No `connected` delegate: nothing can upload, and no record was written.
        #expect(store.state.account == nil)
    }

    @Test("A sign-in without the upload scope names every other scope unticked too")
    func connectWithoutUploadNamesEverything() async {
        let granted = Self.withoutUpload.subtracting([StravaConfig.privateDataScope])
        let store = makeStore(record: nil, connect: .fails(.requiredScopeMissing(granted: granted)))
        let missing = StravaPermission.missing(from: granted)
        #expect(missing.map(\.scope) == [StravaConfig.uploadScope, StravaConfig.privateDataScope])

        await store.send(.connectTapped) { $0.isConnecting = true }
        await store.receive(.connectFinished(.missingRequired(missing))) {
            $0.isConnecting = false
            $0.alert = .stravaPermissionsMissing(missing, result: .notConnected, signInAgain: .signInAgain)
        }
    }

    @Test("A Reconnect without the upload scope over an account Strava revoked says Strava isn't connected")
    func reconnectWithoutUploadOverRevokedAccount() async {
        let store = makeStore(record: Self.record(isDisconnected: true), connect: .fails(.requiredScopeMissing(granted: Self.withoutUpload)))

        await store.send(.connectTapped) { $0.isConnecting = true }
        await store.receive(\.connectFinished) {
            $0.isConnecting = false
            $0.alert = .stravaPermissionsMissing(
                StravaPermission.missing(from: Self.withoutUpload), result: .notConnected, signInAgain: .signInAgain
            )
        }
    }

    /// The review of #669: the earlier account still uploads, so "isn't connected" would be wrong.
    @Test("A Reconnect without the upload scope leaves the earlier account as it was, and says so")
    func reconnectWithoutUploadKeepsAccount() async {
        let store = makeStore(record: Self.record(), connect: .fails(.requiredScopeMissing(granted: Self.withoutUpload)))

        await store.send(.connectTapped) { $0.isConnecting = true }
        await store.receive(\.connectFinished) {
            $0.isConnecting = false
            $0.alert = .stravaPermissionsMissing(
                StravaPermission.missing(from: Self.withoutUpload), result: .unchanged, signInAgain: .signInAgain
            )
        }
        #expect(store.state.account == Self.record())
    }

    @Test("A sign-in without an optional scope is saved, and says what it turns off")
    func connectWithoutOptionalScope() async {
        let (gate, openGate) = AsyncStream.makeStream(of: Void.self)
        let partial = Self.record(scopes: Self.withoutPrivateRoutes)
        let store = makeStore(record: nil, connect: .succeeds(partial, gate: gate))
        let missing = StravaPermission.all.filter { $0.scope == StravaConfig.privateDataScope }

        await store.send(.connectTapped) { $0.isConnecting = true }
        openGate.yield()
        await store.receive(.connectFinished(.connected(missing: missing))) {
            $0.isConnecting = false
            $0.$preferences.withLock { $0.connectedServices = [partial] }
            $0.alert = .stravaPermissionsMissing(missing, result: .connected, signInAgain: .signInAgain)
        }
        await store.receive(\.delegate.connected)
        await store.receive(\.uploadsFetched)
        await store.receive(\.athleteFetched) { $0.athlete = Self.ada }
    }

    @Test("Sign In Again on the permissions alert starts sign-in")
    func signInAgainFromAlert() async {
        let missing = StravaPermission.missing(from: Self.withoutUpload)
        let store = makeStore(record: nil) {
            $0.alert = .stravaPermissionsMissing(missing, result: .notConnected, signInAgain: .signInAgain)
        }

        await store.send(.alert(.presented(.signInAgain))) {
            $0.alert = nil
            $0.isConnecting = true
        }
        await store.receive(.connectFinished(.cancelled)) { $0.isConnecting = false }
    }

    @Test("The permissions alert's copy")
    func permissionsAlertCopy() {
        let missing = StravaPermission.missing(from: ["read", "profile:read_all"])
        let expected = AlertState<AccountsFeature.Action.Alert> {
            TextState("Strava Isn't Connected")
        } actions: {
            ButtonState(action: .signInAgain) { TextState("Sign In Again") }
            ButtonState(role: .cancel) { TextState("Cancel") }
        } message: {
            TextState("""
            Uploads need “Upload your activities”.
            Segments on private rides need “View data about your private activities”.
            Private routes and segments need “View data about your private routes, segments, and events”.
            """)
        }
        #expect(AlertState<AccountsFeature.Action.Alert>.stravaPermissionsMissing(missing, result: .notConnected, signInAgain: .signInAgain) == expected)
    }

    @Test("The permissions alert's copy when the earlier account is kept")
    func permissionsAlertCopyUnchanged() {
        let missing = StravaPermission.missing(from: Self.withoutUpload)
        let expected = AlertState<AccountsFeature.Action.Alert> {
            TextState("Strava Wasn't Updated")
        } actions: {
            ButtonState(action: .signInAgain) { TextState("Sign In Again") }
            ButtonState(role: .cancel) { TextState("Cancel") }
        } message: {
            TextState("""
            Your account is still connected as before.

            Uploads need “Upload your activities”.
            """)
        }
        #expect(AlertState<AccountsFeature.Action.Alert>.stravaPermissionsMissing(missing, result: .unchanged, signInAgain: .signInAgain) == expected)
    }

    @Test("A tap while sign-in is showing doesn't start another")
    func connectWhileConnectingIsIgnored() async {
        let store = makeStore(record: nil) { $0.isConnecting = true }
        await store.send(.connectTapped)
    }

    /// Reconnect is Connect: the new record replaces the one Strava revoked.
    @Test("Reconnecting replaces an account Strava revoked")
    func reconnectReplacesDisconnectedAccount() async {
        let (gate, openGate) = AsyncStream.makeStream(of: Void.self)
        let store = makeStore(record: Self.record(isDisconnected: true), connect: .succeeds(Self.record(), gate: gate))

        await store.send(.connectTapped) { $0.isConnecting = true }
        openGate.yield()
        await store.receive(\.connectFinished) {
            $0.isConnecting = false
            $0.$preferences.withLock { $0.connectedServices = [Self.record()] }
        }
        await store.receive(\.delegate.connected)
        await store.receive(\.uploadsFetched)
        await store.receive(\.athleteFetched) { $0.athlete = Self.ada }
    }

    /// From the Permissions section, after the rider unticked a scope.
    @Test("Reconnecting with every scope empties the Permissions section")
    func reconnectGrantsMissingScope() async {
        let (gate, openGate) = AsyncStream.makeStream(of: Void.self)
        let store = makeStore(record: Self.record(scopes: ["read", "read_all"]), connect: .succeeds(Self.record(), gate: gate))
        #expect(store.state.missingPermissions.map(\.scope) == ["activity:write", "activity:read_all"])

        await store.send(.connectTapped) { $0.isConnecting = true }
        openGate.yield()
        await store.receive(\.connectFinished) {
            $0.isConnecting = false
            $0.$preferences.withLock { $0.connectedServices = [Self.record()] }
        }
        await store.receive(\.delegate.connected)
        await store.receive(\.uploadsFetched)
        await store.receive(\.athleteFetched) { $0.athlete = Self.ada }
        #expect(store.state.missingPermissions.isEmpty)
    }

    // MARK: - Disconnect

    @Test("Confirming Disconnect hands it to Settings")
    func disconnectConfirmed() async {
        let store = makeStore(record: Self.record())

        await store.send(.disconnectTapped) { $0.alert = .confirmDisconnect }
        await store.send(.alert(.presented(.confirmDisconnect))) { $0.alert = nil }
        await store.receive(\.delegate.disconnectConfirmed)
    }

    @Test("Cancelling Disconnect keeps the account")
    func disconnectCancelled() async {
        let store = makeStore(record: Self.record())

        await store.send(.disconnectTapped) { $0.alert = .confirmDisconnect }
        await store.send(.alert(.dismiss)) { $0.alert = nil }
        #expect(store.state.account == Self.record())
    }

    // MARK: - Permissions

    @Test("Each unticked scope is named, in order; read and profile:read_all never are")
    func missingPermissions() {
        #expect(StravaPermission.missing(from: []).map(\.scope) == ["activity:write", "activity:read_all", "read_all"])
        #expect(StravaPermission.missing(from: ["read", "activity:read_all"]).map(\.scope) == ["activity:write", "read_all"])
        #expect(StravaPermission.missing(from: Set(StravaConfig.requestedScopes)).isEmpty)
    }

    /// A permission for a scope the app never asks for could never be granted by Reconnect.
    @Test("Every named permission is one the app requests")
    func permissionsAreRequested() {
        #expect(Set(StravaPermission.all.map(\.scope)).isSubset(of: Set(StravaConfig.requestedScopes)))
    }

    @Test("A revoked account names no permissions")
    func revokedAccountNamesNoPermissions() async {
        let store = makeStore(record: Self.record(scopes: ["read"], isDisconnected: true))
        #expect(store.state.missingPermissions.isEmpty)
    }

    // MARK: - Uploads (#632)

    private static let rideId = UUID()
    private static let processing = StravaWorkItem(
        rideId: rideId, title: "River hill loop", record: RideSyncRecord(service: .strava, status: .processing, remoteUploadId: "1")
    )
    private static let failed = StravaWorkItem(
        rideId: UUID(), title: "Gnarly", record: RideSyncRecord(service: .strava, status: .failed, errorMessage: "The file was empty.")
    )

    @Test("Appearing reads the rides on their way to Strava or failed, before the athlete")
    func appearingReadsUploads() async {
        let store = makeStore(record: Self.record(), persistenceClient: .mock(ridesWithStravaWork: [Self.processing, Self.failed]))

        await store.send(.task)
        await store.receive(\.uploadsFetched) { $0.fetchedUploads = [Self.processing, Self.failed] }
        await store.receive(\.athleteFetched) { $0.athlete = Self.ada }
        #expect(store.state.uploads == [Self.processing, Self.failed])
    }

    @Test("A row follows its record as the store writes it, and leaves once the ride is on Strava")
    func uploadsFollowLiveRecords() async {
        let store = makeStore(record: Self.record()) { $0.fetchedUploads = [Self.processing, Self.failed] }
        // Written from outside the store, as the live persistence client writes it.
        store.exhaustivity = .off
        let memory = store.dependencies.defaultInMemoryStorage
        func write(_ record: RideSyncRecord?, for rideId: UUID) {
            withDependencies { $0.defaultInMemoryStorage = memory } operation: {
                @Shared(.liveStravaSyncRecords) var live
                $live.withLock { $0.set(record, for: rideId) }
            }
        }

        let stillProcessing = RideSyncRecord(service: .strava, status: .processing, errorMessage: SyncReason.stillProcessing, remoteUploadId: "1")
        write(stillProcessing, for: Self.rideId)
        #expect(store.state.uploads.first?.record == stillProcessing)

        write(RideSyncRecord(service: .strava, status: .synced, remoteActivityId: "9"), for: Self.rideId)
        #expect(store.state.uploads == [Self.failed])

        write(nil, for: Self.failed.rideId)
        #expect(store.state.uploads.isEmpty)
    }

    @Test("Retry on a failed row sends it again; a row on its way has nothing to retry")
    func retry() async {
        let store = makeStore(record: Self.record()) { $0.fetchedUploads = [Self.processing, Self.failed] }

        await store.send(.retryTapped(rideId: Self.failed.rideId))
        await store.receive(\.delegate.uploadToStrava)
        await store.send(.retryTapped(rideId: Self.processing.rideId))
    }

    // MARK: - While Free (#667)

    /// Exhaustive: `isConnecting` stays false and no `connectFinished` follows, so no sign-in ran.
    @Test("While Free, Connect and Reconnect open the paywall, and the account is left as it was", arguments: [false, true])
    func freeConnectOpensPaywall(isConnected: Bool) async {
        let record = isConnected ? Self.record() : nil
        let store = makeStore(record: record, initialEntitlement: .free)
        await store.send(.connectTapped) {
            $0.tapAwaitingUnlock = .connect
            $0.paywall = PaywallFeature.State(feature: .services)
        }
        #expect(store.state.account == record)
    }

    @Test("While Free, Retry on a failed row opens the paywall and sends nothing")
    func freeRetryOpensPaywall() async {
        let store = makeStore(record: Self.record(), initialEntitlement: .free) { $0.fetchedUploads = [Self.failed] }
        await store.send(.retryTapped(rideId: Self.failed.rideId)) {
            $0.tapAwaitingUnlock = .retry(rideId: Self.failed.rideId)
            $0.paywall = PaywallFeature.State(feature: .services)
        }
    }

    // MARK: - An unlock finishes the tap (#814)

    /// The shared entitlement stays Free throughout: the unlock can close the paywall before it updates.
    @Test("An unlock from Connect or Sign In Again goes on to Strava's sign-in", arguments: [false, true])
    func unlockFinishesConnect(fromAlert: Bool) async {
        let store = makeStore(record: nil, initialEntitlement: .free) {
            if fromAlert { $0.alert = .stravaConnectFailed }
        }
        store.dependencies.entitlements = .unlocked
        store.exhaustivity = .off

        await store.send(fromAlert ? .alert(.presented(.signInAgain)) : .connectTapped)
        await store.send(.paywall(.dismiss))
        #expect(!store.state.isConnecting, "the sheet is still closing")
        await store.send(.paywallClosed)
        await store.receive(.accessResolved(hasFullAccess: true)) {
            $0.tapAwaitingUnlock = nil
            $0.isConnecting = true
        }
        await store.receive(\.connectFinished) { $0.isConnecting = false }
    }

    @Test("An unlock from Retry sends the ride once")
    func unlockFinishesRetry() async {
        let store = makeStore(record: Self.record(), initialEntitlement: .free) { $0.fetchedUploads = [Self.failed] }
        store.dependencies.entitlements = .unlocked

        await store.send(.retryTapped(rideId: Self.failed.rideId)) {
            $0.tapAwaitingUnlock = .retry(rideId: Self.failed.rideId)
            $0.paywall = PaywallFeature.State(feature: .services)
        }
        await store.send(.paywall(.dismiss)) { $0.paywall = nil }
        await store.send(.paywallClosed)
        await store.receive(.accessResolved(hasFullAccess: true)) { $0.tapAwaitingUnlock = nil }
        await store.receive(.delegate(.uploadToStrava(rideId: Self.failed.rideId)))
        await store.send(.paywallClosed)
    }

    @Test("An upload no longer failed by the time of the unlock isn't sent again")
    func unlockSkipsAnUploadNoLongerFailed() async {
        let store = makeStore(record: Self.record(), initialEntitlement: .free) {
            $0.fetchedUploads = [Self.processing]
            $0.tapAwaitingUnlock = .retry(rideId: Self.processing.rideId)
        }
        await store.send(.accessResolved(hasFullAccess: true)) { $0.tapAwaitingUnlock = nil }
    }

    /// Exhaustive: no sign-in and no upload follows, then or on a later unlock.
    @Test("Closing the paywall without unlocking does nothing and forgets the tap",
          arguments: [false, true])
    func closingForgetsTheTap(isRetry: Bool) async {
        let tap: AccountsFeature.TapAwaitingUnlock = isRetry ? .retry(rideId: Self.failed.rideId) : .connect
        let store = makeStore(record: Self.record(), initialEntitlement: .free) {
            $0.fetchedUploads = [Self.failed]
            $0.tapAwaitingUnlock = tap
            $0.paywall = PaywallFeature.State(feature: .services)
        }
        store.dependencies.entitlements = .free
        await store.send(.paywall(.dismiss)) { $0.paywall = nil }
        await store.send(.paywallClosed)
        await store.receive(.accessResolved(hasFullAccess: false)) { $0.tapAwaitingUnlock = nil }

        store.dependencies.entitlements = .unlocked
        await store.send(.paywallClosed)
    }

    @Test("While Free a connected account can still be disconnected")
    func freeDisconnects() async {
        let store = makeStore(record: Self.record(), initialEntitlement: .free)
        await store.send(.disconnectTapped) { $0.alert = .confirmDisconnect }
        await store.send(.alert(.presented(.confirmDisconnect))) { $0.alert = nil }
        await store.receive(\.delegate.disconnectConfirmed)
    }
}
