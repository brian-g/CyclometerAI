import ComposableArchitecture
import Foundation

/// Where the rider stands with the trial and the Lifetime Unlock (Monetization.md §2, §7).
enum EntitlementState: Equatable, Sendable {
    /// Inside the 28-day trial, or before it: it starts with the first recorded ride (§3), so a
    /// rider who hasn't ridden yet has all 28 days left.
    case trial(daysRemaining: Int)
    case free
    case unlocked

    /// Every feature is available: the trial or the unlock. What the gates ask.
    var hasFullAccess: Bool {
        switch self {
        case .trial, .unlocked: true
        case .free: false
        }
    }
}

/// How far the Free tier goes (Monetization.md §2).
enum Limits {
    static let freeSensors = 3
    static let freeDashboardPages = 1
}

/// What the Free tier locks (Monetization.md §2, §5). Routes are never gated, so there's no case.
enum GatedFeature: CaseIterable, Sendable {
    case radar, arGlasses, weather, appleHealth, services
    case extraSensors, extraDashboardPages
}

/// How a purchase ended. A failure throws instead.
enum PurchaseResult: Equatable, Sendable {
    case unlocked
    /// Waiting on Ask to Buy or Strong Customer Authentication. The unlock arrives later through
    /// `updates`, if it's approved.
    case pending
    case cancelled
}

/// The one dependency that owns the trial and the Lifetime Unlock (Monetization.md §7). Views and
/// reducers ask it; they never check dates or StoreKit themselves.
struct EntitlementsClient: Sendable {
    var state: @Sendable () async -> EntitlementState
    /// The current state first, then each change: an unlock, a refund, the trial's day turning, or
    /// another device on the same Apple ID starting the trial.
    var updates: @Sendable () -> AsyncStream<EntitlementState>
    var purchase: @Sendable () async throws -> PurchaseResult
    /// Asks the App Store for the rider's transactions. A sign-in the rider cancels throws
    /// `CancellationError`; finding nothing doesn't throw, so read `state` after.
    var restore: @Sendable () async throws -> Void
    /// The Lifetime Unlock's localized price ("$9.99", "9,99 €"), for the paywall (§5). Never
    /// hard-coded: it throws when the App Store can't be reached.
    var displayPrice: @Sendable () async throws -> String
    /// Starts the trial at the first recorded ride (§3). Every later call does nothing.
    var recordFirstRide: @Sendable (Date) async -> Void
    /// Whether a ride that started at this date has every feature (§3 "Mid-ride expiry"). The
    /// unlock now, or the trial at the ride's start: so a ride resumed after the trial ran out
    /// while the app was gone keeps what it started with.
    var fullAccessAtRideStart: @Sendable (Date) async -> Bool
    /// Settings → Debug (debug builds only, §7): puts today on this trial day, 29 or later being
    /// expired. Nil resets the trial so the next ride starts it.
    var debugSetTrialDay: @Sendable (Int?) async -> Void
}

extension EntitlementsClient: DependencyKey {
    static let productID = "xyz.acmeapps.ride.lifetime"

    static var liveValue: EntitlementsClient { .live(EntitlementsModel.live) }

    /// Unlocked and silent, so no existing test sees an entitlement action, a lock, or a trial
    /// write. A test about entitlements sets its own client.
    static var testValue: EntitlementsClient {
        EntitlementsClient(
            state: { .unlocked },
            updates: { AsyncStream { $0.finish() } },
            purchase: unimplemented("EntitlementsClient.purchase", placeholder: .cancelled),
            restore: unimplemented("EntitlementsClient.restore"),
            displayPrice: unimplemented("EntitlementsClient.displayPrice", placeholder: ""),
            recordFirstRide: { _ in },
            fullAccessAtRideStart: { _ in true },
            debugSetTrialDay: { _ in }
        )
    }

    static var previewValue: EntitlementsClient { .mock(.unlocked) }

    static func trial(days: Int) -> EntitlementsClient { .mock(.trial(daysRemaining: days)) }
    static var free: EntitlementsClient { .mock(.free) }
    static var unlocked: EntitlementsClient { .mock(.unlocked) }

    /// A client held in memory, for the Simulator, previews and tests. A purchase or restore
    /// unlocks it; `current` lets a test change the state and see it reach `updates`.
    static func mock(
        _ initial: EntitlementState,
        current: LockIsolated<EntitlementState>? = nil,
        price: String = "$9.99"
    ) -> EntitlementsClient {
        let current = current ?? LockIsolated(initial)
        let subscribers = LockIsolated<[UUID: AsyncStream<EntitlementState>.Continuation]>([:])
        @Sendable func set(_ state: EntitlementState) {
            current.setValue(state)
            for continuation in subscribers.value.values { continuation.yield(state) }
        }
        return EntitlementsClient(
            state: { current.value },
            updates: {
                AsyncStream { continuation in
                    let id = UUID()
                    subscribers.withValue { $0[id] = continuation }
                    continuation.yield(current.value)
                    continuation.onTermination = { _ in subscribers.withValue { $0[id] = nil } }
                }
            },
            purchase: {
                set(.unlocked)
                return .unlocked
            },
            restore: { set(.unlocked) },
            displayPrice: { price },
            recordFirstRide: { _ in },
            fullAccessAtRideStart: { _ in current.value.hasFullAccess },
            debugSetTrialDay: { day in
                guard let day else { return set(.trial(daysRemaining: TrialClock.length)) }
                set(day > TrialClock.length ? .free : .trial(daysRemaining: TrialClock.length - day + 1))
            }
        )
    }

    /// The live client over a model, which tests build from fakes.
    static func live(_ model: EntitlementsModel) -> EntitlementsClient {
        EntitlementsClient(
            state: { await model.state() },
            updates: { model.updates() },
            purchase: { try await model.purchase() },
            restore: { try await model.restore() },
            displayPrice: { try await model.displayPrice() },
            recordFirstRide: { await model.recordFirstRide($0) },
            fullAccessAtRideStart: { await model.fullAccess(atRideStart: $0) },
            debugSetTrialDay: { await model.debugSetTrialDay($0) }
        )
    }
}

extension SharedKey where Self == InMemoryKey<EntitlementState>.Default {
    /// The entitlement as `AppFeature` last heard it, for a screen no parent hands it to: S15 on
    /// either tab's stack, S12.1, S05.2 (#667). `AppFeature` alone writes it. In memory, and a full
    /// trial until the launch's first answer, so nothing locks before it.
    static var entitlement: Self {
        Self[.inMemory("entitlement"), default: .trial(daysRemaining: TrialClock.length)]
    }
}

extension DependencyValues {
    var entitlements: EntitlementsClient {
        get { self[EntitlementsClient.self] }
        set { self[EntitlementsClient.self] = newValue }
    }
}
