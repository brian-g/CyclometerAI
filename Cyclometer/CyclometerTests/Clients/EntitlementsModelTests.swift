import Testing
import Foundation
import ComposableArchitecture
@testable import Cyclometer

/// The live `EntitlementsClient`'s logic over fake sources (Monetization.md §3, §7, §8). StoreKit is
/// a flag here: what the model does with it is the point, not StoreKit itself.
@Suite("EntitlementsModel")
struct EntitlementsModelTests {
    static let calendar = TrialClockTests.calendar
    static func date(_ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        TrialClockTests.date(month, day, hour)
    }

    struct Fixture {
        let now: LockIsolated<Date>
        let start: LockIsolated<Date?>
        let fallbackStart: LockIsolated<Date?>
        let unlocked: LockIsolated<Bool>
        let purchaseResult: LockIsolated<PurchaseResult>
        /// Whether StoreKit lists a purchase as soon as it's made. It can lag (#790).
        let listsPurchaseAtOnce = LockIsolated(true)
        /// Nil: the App Store can't be reached.
        let price: LockIsolated<String?>
        let changes: AsyncStream<EntitlementsModel.Change>
        let change: AsyncStream<EntitlementsModel.Change>.Continuation
        let model: EntitlementsModel

        init(
            now: Date = EntitlementsModelTests.date(3, 1),
            storedStart: Date? = nil,
            storedFallback: Date? = nil,
            originalPurchaseDate: Date? = nil,
            hasRideHistory: Bool = false
        ) {
            let now = LockIsolated(now)
            let start = LockIsolated(storedStart)
            let fallbackStart = LockIsolated(storedFallback)
            let unlocked = LockIsolated(false)
            let purchaseResult = LockIsolated(PurchaseResult.unlocked)
            let price = LockIsolated<String?>("$9.99")
            let (changes, change) = AsyncStream<EntitlementsModel.Change>.makeStream()
            self.now = now
            self.start = start
            self.fallbackStart = fallbackStart
            self.unlocked = unlocked
            self.purchaseResult = purchaseResult
            self.price = price
            self.changes = changes
            self.change = change
            model = EntitlementsModel(sources: .init(
                isUnlocked: { unlocked.value },
                purchase: { [listsPurchaseAtOnce] in
                    if purchaseResult.value == .unlocked, listsPurchaseAtOnce.value { unlocked.setValue(true) }
                    return purchaseResult.value
                },
                restore: { unlocked.setValue(true) },
                displayPrice: {
                    guard let price = price.value else { throw EntitlementsError.productUnavailable }
                    return price
                },
                originalPurchaseDate: { originalPurchaseDate },
                hasRideHistory: { hasRideHistory },
                trialStart: .inMemory(start),
                fallbackStart: .inMemory(fallbackStart),
                changes: { changes },
                now: { now.value },
                calendar: EntitlementsModelTests.calendar
            ))
        }
    }

    @Test("The trial starts on the first recorded ride, not at install")
    func trialStartsOnFirstRide() async {
        let fixture = Fixture()
        // Installed and left for 40 days: still the whole trial.
        fixture.now.setValue(Self.date(4, 10))
        #expect(await fixture.model.state() == .trial(daysRemaining: 28))

        await fixture.model.recordFirstRide(Self.date(4, 10, 7))
        #expect(fixture.start.value == Self.date(4, 10, 7))
        #expect(await fixture.model.state() == .trial(daysRemaining: 28))

        // A later ride doesn't move it.
        await fixture.model.recordFirstRide(Self.date(4, 12))
        #expect(fixture.start.value == Self.date(4, 10, 7))
    }

    @Test("A start already stored, as after a reinstall, is the one used")
    func storedStartSurvivesReinstall() async {
        let fixture = Fixture(now: Self.date(3, 15), storedStart: Self.date(3, 1))
        #expect(await fixture.model.state() == .trial(daysRemaining: 14))
        await fixture.model.recordFirstRide(Self.date(3, 15))
        #expect(fixture.start.value == Self.date(3, 1))
    }

    @Test("Day 28 is the trial; day 29 is Free")
    func day28And29() async {
        let fixture = Fixture(now: Self.date(3, 28, 23), storedStart: Self.date(3, 1, 8))
        #expect(await fixture.model.state() == .trial(daysRemaining: 1))
        fixture.now.setValue(Self.date(3, 29, 0))
        #expect(await fixture.model.state() == .free)
    }

    @Test("An unlock bought during the trial wins; restore unlocks; a refund drops back to Free")
    func unlockRestoreRefund() async throws {
        let fixture = Fixture(now: Self.date(3, 10), storedStart: Self.date(3, 1))
        #expect(try await fixture.model.purchase() == .unlocked)
        #expect(await fixture.model.state() == .unlocked)

        // Refunded after the trial ran out: StoreKit stops listing it.
        fixture.unlocked.setValue(false)
        fixture.now.setValue(Self.date(5, 1))
        #expect(await fixture.model.state() == .free)

        try await fixture.model.restore()
        #expect(await fixture.model.state() == .unlocked)
    }

    @Test("A purchase unlocks at once, though StoreKit doesn't list it yet (#790)")
    func purchaseStoreKitHasNotListed() async throws {
        let fixture = Fixture(now: Self.date(5, 1), storedStart: Self.date(3, 1))
        fixture.listsPurchaseAtOnce.setValue(false)
        #expect(try await fixture.model.purchase() == .unlocked)
        #expect(await fixture.model.state() == .unlocked)
        #expect(await fixture.model.fullAccess(atRideStart: Self.date(5, 1)))

        // Once StoreKit lists it, StoreKit is the only answer again.
        fixture.unlocked.setValue(true)
        #expect(await fixture.model.state() == .unlocked)
        fixture.unlocked.setValue(false)
        #expect(await fixture.model.state() == .free)
    }

    @Test("Subscribers hear an unlock StoreKit doesn't list yet, and its refund (#790)")
    func unlistedUnlockReachesSubscribers() async throws {
        let fixture = Fixture(now: Self.date(5, 1), storedStart: Self.date(3, 1))
        fixture.listsPurchaseAtOnce.setValue(false)
        await fixture.model.listen()
        var updates = fixture.model.updates().makeAsyncIterator()
        #expect(await updates.next() == .free)

        _ = try await fixture.model.purchase()
        #expect(await updates.next() == .unlocked)
        fixture.change.yield(.refunded)
        #expect(await updates.next() == .free)
        // Ask to Buy approved.
        fixture.change.yield(.unlocked)
        #expect(await updates.next() == .unlocked)
    }

    @Test("A cancelled or pending purchase unlocks nothing")
    func cancelledAndPending() async throws {
        let fixture = Fixture(now: Self.date(5, 1), storedStart: Self.date(3, 1))
        fixture.purchaseResult.setValue(.cancelled)
        #expect(try await fixture.model.purchase() == .cancelled)
        fixture.purchaseResult.setValue(.pending)
        #expect(try await fixture.model.purchase() == .pending)
        #expect(await fixture.model.state() == .free)
    }

    @Test("The price is the App Store's; no App Store, no price")
    func displayPrice() async throws {
        let fixture = Fixture()
        #expect(try await fixture.model.displayPrice() == "$9.99")
        fixture.price.setValue(nil)
        await #expect(throws: EntitlementsError.productUnavailable) {
            try await fixture.model.displayPrice()
        }
    }

    @Test("A ride that started inside the trial has full access, even once it has run out")
    func fullAccessAtRideStart() async {
        let fixture = Fixture(now: Self.date(3, 29, 1), storedStart: Self.date(3, 1))
        #expect(await fixture.model.state() == .free)
        #expect(await fixture.model.fullAccess(atRideStart: Self.date(3, 28, 22)))
        #expect(await !fixture.model.fullAccess(atRideStart: Self.date(3, 29, 0)))
        fixture.unlocked.setValue(true)
        #expect(await fixture.model.fullAccess(atRideStart: Self.date(3, 29, 0)))
    }

    @Test("No stored start, an old install and rides: expired, and the date is kept on this phone only")
    func fallbackExpires() async {
        let fixture = Fixture(
            now: Self.date(6, 1), originalPurchaseDate: Self.date(3, 1), hasRideHistory: true
        )
        #expect(await fixture.model.state() == .free)
        #expect(fixture.fallbackStart.value == Self.date(3, 1))
        // The next ride can't start a fresh trial over it.
        await fixture.model.recordFirstRide(Self.date(6, 1))
        #expect(await fixture.model.state() == .free)
        // Nothing a sync could carry to the rider's other phones.
        #expect(fixture.start.value == nil)
    }

    @Test("A ride started before the App Store can give the purchase date doesn't start a fresh trial")
    func undecidedFallbackStartsNoTrial() async {
        let purchaseDate = LockIsolated<Date?>(nil)
        let start = LockIsolated<Date?>(nil)
        let (changes, change) = AsyncStream<EntitlementsModel.Change>.makeStream()
        let model = EntitlementsModel(sources: .init(
            isUnlocked: { false },
            purchase: { .cancelled },
            restore: {},
            displayPrice: { "$9.99" },
            originalPurchaseDate: {
                guard let date = purchaseDate.value else { throw EntitlementsError.productUnavailable }
                return date
            },
            hasRideHistory: { true },
            trialStart: .inMemory(start),
            fallbackStart: .inMemory(),
            changes: { changes },
            now: { Self.date(6, 1) },
            calendar: Self.calendar
        ))
        await model.listen()
        var updates = model.updates().makeAsyncIterator()
        #expect(await updates.next() == .trial(daysRemaining: 28))
        await model.recordFirstRide(Self.date(6, 1))
        #expect(start.value == nil)

        // Back online, and the app comes forward.
        purchaseDate.setValue(Self.date(3, 1))
        change.yield(.other)
        #expect(await updates.next() == .free)
    }

    @Test("The fallback holds on a later launch that can't read the purchase date (#806)")
    func fallbackHoldsAcrossLaunches() async {
        let fixture = Fixture(
            now: Self.date(6, 2), storedFallback: Self.date(3, 1), hasRideHistory: true
        )
        #expect(await fixture.model.state() == .free)
        await fixture.model.recordFirstRide(Self.date(6, 2))
        #expect(await fixture.model.state() == .free)
        #expect(fixture.start.value == nil)
    }

    @Test("The fallback holds after a reinstall, which takes the rides with it (#806)")
    func fallbackHoldsAfterReinstall() async {
        let fixture = Fixture(
            now: Self.date(6, 2), storedFallback: Self.date(3, 1), originalPurchaseDate: Self.date(3, 1)
        )
        #expect(await fixture.model.state() == .free)
        await fixture.model.recordFirstRide(Self.date(6, 2))
        #expect(await fixture.model.state() == .free)
    }

    @Test("A real start iCloud delivers after the fallback replaces it, without a relaunch (#806)")
    func lateStartReplacesFallback() async {
        let fixture = Fixture(
            now: Self.date(7, 5), originalPurchaseDate: Self.date(6, 1), hasRideHistory: true
        )
        await fixture.model.listen()
        var updates = fixture.model.updates().makeAsyncIterator()
        #expect(await updates.next() == .free)

        fixture.start.setValue(Self.date(6, 20))
        fixture.change.yield(.other)
        #expect(await updates.next() == .trial(daysRemaining: 13))
        #expect(await fixture.model.fullAccess(atRideStart: Self.date(7, 5)))
        // The later, real date is untouched.
        #expect(fixture.start.value == Self.date(6, 20))
    }

    @Test("An old install that has never ridden still gets the whole trial")
    func fallbackSkippedWithoutRides() async {
        let fixture = Fixture(now: Self.date(6, 1), originalPurchaseDate: Self.date(3, 1))
        await fixture.model.recordFirstRide(Self.date(6, 1))
        #expect(await fixture.model.state() == .trial(daysRemaining: 28))
    }

    @Test("A first ride saved while the App Store is slow to give the purchase date isn't history")
    func fallbackIgnoresARideSavedMeanwhile() async {
        let hasRides = LockIsolated(false)
        let start = LockIsolated<Date?>(nil)
        let model = EntitlementsModel(sources: .init(
            isUnlocked: { false },
            purchase: { .cancelled },
            restore: {},
            displayPrice: { "$9.99" },
            // An old install; the rider's first ride is saved while this is still answering.
            originalPurchaseDate: {
                hasRides.setValue(true)
                return Self.date(3, 1)
            },
            hasRideHistory: { hasRides.value },
            trialStart: .inMemory(start),
            fallbackStart: .inMemory(),
            changes: { AsyncStream { $0.finish() } },
            now: { Self.date(6, 1) },
            calendar: Self.calendar
        ))
        await model.recordFirstRide(Self.date(6, 1))
        #expect(start.value == Self.date(6, 1))
        #expect(await model.state() == .trial(daysRemaining: 28))
    }

    @Test("updates sends the state, then each change, once")
    func updates() async throws {
        let fixture = Fixture(now: Self.date(3, 28, 23), storedStart: Self.date(3, 1))
        await fixture.model.listen()
        var updates = fixture.model.updates().makeAsyncIterator()
        #expect(await updates.next() == .trial(daysRemaining: 1))

        // A change that moves nothing sends nothing; the day turning does.
        fixture.change.yield(.other)
        fixture.now.setValue(Self.date(3, 29, 0))
        fixture.change.yield(.other)
        #expect(await updates.next() == .free)

        // A purchase reaches subscribers without waiting on StoreKit's own update.
        _ = try await fixture.model.purchase()
        #expect(await updates.next() == .unlocked)
    }

    @Test("Debug: set a day, expire, reset")
    func debugTrialDay() async {
        let fixture = Fixture(now: Self.date(3, 20))
        await fixture.model.debugSetTrialDay(19)
        #expect(await fixture.model.state() == .trial(daysRemaining: 10))
        await fixture.model.debugSetTrialDay(29)
        #expect(await fixture.model.state() == .free)
        await fixture.model.debugSetTrialDay(nil)
        #expect(fixture.start.value == nil)
        #expect(await fixture.model.state() == .trial(daysRemaining: 28))
    }

    @Test("Debug's Reset clears the fallback's date too (#806)")
    func debugResetClearsFallback() async {
        let fixture = Fixture(
            now: Self.date(6, 1), originalPurchaseDate: Self.date(3, 1), hasRideHistory: true
        )
        #expect(await fixture.model.state() == .free)
        await fixture.model.debugSetTrialDay(nil)
        #expect(fixture.fallbackStart.value == nil)
        #expect(await fixture.model.state() == .trial(daysRemaining: 28))
        await fixture.model.recordFirstRide(Self.date(6, 1))
        #expect(fixture.start.value == Self.date(6, 1))
    }
}
