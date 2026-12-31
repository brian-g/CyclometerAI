import ComposableArchitecture
import Foundation
import os
import StoreKit
import UIKit

// Stream live: Console.app / Xcode console, filter subsystem "xyz.acmeapps.ride".
private let logger = Logger.cyclometer(.purchases)

/// The live `EntitlementsClient`'s logic (Monetization.md §3, §7), over sources a test replaces:
/// StoreKit, the trial's stored start, the app's purchase date and the ride history.
actor EntitlementsModel {
    struct Sources: Sendable {
        /// A verified, unrevoked Lifetime Unlock, bought or family-shared.
        var isUnlocked: @Sendable () async -> Bool
        var purchase: @Sendable () async throws -> PurchaseResult
        /// A sign-in the rider cancels throws `CancellationError`.
        var restore: @Sendable () async throws -> Void
        /// The Lifetime Unlock's price, as the App Store gives it for the rider's storefront.
        var displayPrice: @Sendable () async throws -> String
        /// The app's original purchase date, in production only: sandbox and Xcode builds report a
        /// fixed 2013 date, which would expire every tester and developer with rides on the spot.
        /// Throws when the App Store can't be reached to say.
        var originalPurchaseDate: @Sendable () async throws -> Date?
        var hasRideHistory: @Sendable () async -> Bool
        var trialStart: TrialStartStore
        /// The purchase date adopted when no start was stored (§3 "Fallback"). On this phone only and
        /// apart from `trialStart`: it's a guess, so a real start wins whenever iCloud delivers one,
        /// and it can't end the trial on the rider's other phones (#806).
        var fallbackStart: TrialStartStore.Slot
        /// Something the state may have moved with: a transaction, another device writing the
        /// trial start, or the calendar day turning.
        var changes: @Sendable () -> AsyncStream<Change>
        var now: @Sendable () -> Date
        var calendar: Calendar
    }

    enum Change: Sendable {
        /// A verified Lifetime Unlock transaction: Ask to Buy approved, or bought on another device.
        case unlocked
        case refunded
        case other
    }

    private let sources: Sources
    private var subscribers: [UUID: AsyncStream<EntitlementState>.Continuation] = [:]
    private var published: EntitlementState?
    /// StoreKit has handed over a verified unlock that `isUnlocked` may not list yet: its
    /// `currentEntitlements` can lag the purchase (#790). Read alone, the app stayed Free after the
    /// paywall closed, with nothing due to read it again. Cleared once it's listed, or refunded.
    private var hasUnlistedUnlock = false
    /// Counts the reads `publish` starts. Each awaits StoreKit, so they can finish out of order: a
    /// read that finishes after a later one began is stale, and dropped for the later one's.
    private var reads = 0
    /// The fallback is decided once a launch, before anything reads or writes a start (§3).
    private var fallback: Task<Void, Never>?
    /// The rider has rides and no stored start, and the App Store couldn't give the purchase date. Decided
    /// on a later change, such as the app coming forward, or the next launch.
    private var isFallbackUndecided = false
    private var listener: Task<Void, Never>?

    init(sources: Sources) {
        self.sources = sources
    }

    /// The app's one model. Created on first use, which is `AppFeature.task` at launch, so
    /// `Transaction.updates` is heard from launch on, as StoreKit asks.
    static let live: EntitlementsModel = {
        let model = EntitlementsModel(sources: .live)
        Task { await model.listen() }
        return model
    }()

    func listen() {
        guard listener == nil else { return }
        let changes = sources.changes()
        listener = Task { [weak self] in
            for await change in changes { await self?.received(change) }
        }
    }

    private func received(_ change: Change) async {
        switch change {
        case .unlocked: hasUnlistedUnlock = true
        case .refunded: hasUnlistedUnlock = false
        case .other: break
        }
        if isFallbackUndecided {
            isFallbackUndecided = false
            fallback = nil
        }
        await publish()
    }

    private func isUnlocked() async -> Bool {
        guard await sources.isUnlocked() else { return hasUnlistedUnlock }
        hasUnlistedUnlock = false
        return true
    }

    func state() async -> EntitlementState {
        if await isUnlocked() { return .unlocked }
        return TrialClock.state(start: await trialStart(), now: sources.now(), calendar: sources.calendar)
    }

    func fullAccess(atRideStart startedAt: Date) async -> Bool {
        if await isUnlocked() { return true }
        return TrialClock.state(start: await trialStart(), now: startedAt, calendar: sources.calendar)
            .hasFullAccess
    }

    func recordFirstRide(_ date: Date) async {
        // Undecided, this ride isn't the first: a start written now would give an old install a fresh
        // trial for good.
        guard await trialStart() == nil, !isFallbackUndecided else { return }
        logger.info("trial started by the first ride")
        sources.trialStart.write(date)
        await publish()
    }

    func purchase() async throws -> PurchaseResult {
        let result = try await sources.purchase()
        logger.info("purchase: \(String(describing: result), privacy: .public)")
        if result == .unlocked { hasUnlistedUnlock = true }
        await publish()
        return result
    }

    func restore() async throws {
        try await sources.restore()
        await publish()
    }

    nonisolated func displayPrice() async throws -> String {
        try await sources.displayPrice()
    }

    func debugSetTrialDay(_ day: Int?) async {
        await settleFallback()
        sources.fallbackStart.write(nil)
        sources.trialStart.write(day.map {
            TrialClock.start(onDay: $0, now: sources.now(), calendar: sources.calendar)
        })
        await publish()
    }

    nonisolated func updates() -> AsyncStream<EntitlementState> {
        AsyncStream { continuation in
            let id = UUID()
            let subscription = Task { await self.subscribe(id, continuation) }
            continuation.onTermination = { _ in
                subscription.cancel()
                Task { await self.unsubscribe(id) }
            }
        }
    }

    // MARK: - Private

    /// What the other subscribers last heard, then anything that has moved since, through `publish`:
    /// a read of its own could finish after a newer one and overwrite it.
    private func subscribe(_ id: UUID, _ continuation: AsyncStream<EntitlementState>.Continuation) async {
        guard !Task.isCancelled else { return }
        subscribers[id] = continuation
        if let published { continuation.yield(published) }
        await publish()
    }

    private func unsubscribe(_ id: UUID) {
        subscribers[id] = nil
    }

    /// Sends the state to every subscriber when it differs from the last one sent.
    private func publish() async {
        reads += 1
        let read = reads
        let current = await state()
        guard read == reads, current != published else { return }
        published = current
        for continuation in subscribers.values { continuation.yield(current) }
    }

    private func trialStart() async -> Date? {
        await settleFallback()
        return storedStart()
    }

    /// The real start, or the fallback's stand-in while there's none.
    private func storedStart() -> Date? {
        sources.trialStart.read() ?? sources.fallbackStart.read()
    }

    private func settleFallback() async {
        if fallback == nil {
            fallback = Task { await self.adoptFallbackIfNeeded() }
        }
        await fallback?.value
    }

    /// §3 "Fallback": no stored start, an install more than 28 days old, and rides already on the
    /// phone. The date is kept, so the next ride can't start a fresh trial, even on a launch that
    /// can't reach the App Store.
    private func adoptFallbackIfNeeded() async {
        guard storedStart() == nil else { return }
        // History first: it's local and answers at launch, while the purchase date can wait on the
        // App Store. Read after it, a first ride saved meanwhile would count as history, and an old
        // install would adopt its purchase date over that ride's own trial.
        guard await sources.hasRideHistory() else { return }
        let originalPurchaseDate: Date?
        do {
            originalPurchaseDate = try await sources.originalPurchaseDate()
        } catch {
            logger.error("purchase date unavailable: \(error.localizedDescription, privacy: .public)")
            isFallbackUndecided = true
            return
        }
        guard let start = TrialClock.fallbackStart(
            originalPurchaseDate: originalPurchaseDate,
            hasRideHistory: true,
            now: sources.now(),
            calendar: sources.calendar
        ), storedStart() == nil else { return }
        logger.info("no stored trial start; adopting the app's purchase date")
        sources.fallbackStart.write(start)
    }
}

// MARK: - Live sources

extension EntitlementsModel.Sources {
    static var live: Self {
        @Dependency(\.persistenceClient) var persistenceClient
        NSUbiquitousKeyValueStore.default.synchronize()
        return Self(
            isUnlocked: {
                for await result in Transaction.currentEntitlements(for: EntitlementsClient.productID) {
                    if case .verified(let transaction) = result, transaction.revocationDate == nil {
                        return true
                    }
                }
                return false
            },
            purchase: {
                // Should a sign-in the rider cancels throw instead of returning `.userCancelled`, it's
                // still a cancel, never the paywall's failure alert. Restore maps it the same way.
                do {
                    switch try await lifetimeProduct().purchase() {
                    case .success(.verified(let transaction)):
                        await transaction.finish()
                        return .unlocked
                    case .success(.unverified(_, let error)):
                        // It unlocks nothing, but the App Store has taken the purchase: its own error,
                        // so the paywall never says the rider wasn't charged.
                        logger.error("purchase unverified: \(error.localizedDescription, privacy: .public)")
                        throw EntitlementsError.purchaseUnverified
                    case .pending:
                        return .pending
                    case .userCancelled:
                        return .cancelled
                    @unknown default:
                        return .cancelled
                    }
                } catch StoreKitError.userCancelled {
                    return .cancelled
                }
            },
            restore: {
                do {
                    try await AppStore.sync()
                } catch StoreKitError.userCancelled {
                    throw CancellationError()
                }
            },
            displayPrice: { try await lifetimeProduct().displayPrice },
            originalPurchaseDate: {
                guard case .verified(let appTransaction) = try await AppTransaction.shared,
                      appTransaction.environment == .production
                else { return nil }
                return appTransaction.originalPurchaseDate
            },
            hasRideHistory: {
                (try? await persistenceClient.fetchRides().isEmpty == false) ?? false
            },
            trialStart: .live,
            fallbackStart: .fallbackKeychain,
            changes: liveChanges,
            now: { Date() },
            calendar: .autoupdatingCurrent
        )
    }

    private static func lifetimeProduct() async throws -> Product {
        guard let product = try await Product.products(for: [EntitlementsClient.productID]).first
        else { throw EntitlementsError.productUnavailable }
        return product
    }

    /// Transactions (each finished once heard), KVS changes from iCloud, the day turning, and the
    /// app coming forward: iCloud Keychain delivers a trial start without a notification.
    private static func liveChanges() -> AsyncStream<EntitlementsModel.Change> {
        AsyncStream { continuation in
            let transactions = Task {
                for await result in Transaction.updates {
                    guard case .verified(let transaction) = result else {
                        continuation.yield(.other)
                        continue
                    }
                    await transaction.finish()
                    if transaction.productID == EntitlementsClient.productID {
                        continuation.yield(transaction.revocationDate == nil ? .unlocked : .refunded)
                    } else {
                        continuation.yield(.other)
                    }
                }
            }
            // Only the default store posts the KVS change: the app uses no other.
            let names: [Notification.Name] = [
                NSUbiquitousKeyValueStore.didChangeExternallyNotification,
                .NSCalendarDayChanged,
                .NSSystemTimeZoneDidChange,
                UIApplication.willEnterForegroundNotification,
            ]
            let notifications = names.map { name in
                Task {
                    for await _ in NotificationCenter.default.notifications(named: name) {
                        continuation.yield(.other)
                    }
                }
            }
            continuation.onTermination = { _ in
                transactions.cancel()
                notifications.forEach { $0.cancel() }
            }
        }
    }
}

enum EntitlementsError: Error, Equatable {
    /// StoreKit doesn't know the Lifetime Unlock: no network, or the product isn't live yet.
    case productUnavailable
    /// The purchase went through, and StoreKit couldn't verify its transaction.
    case purchaseUnverified
}
