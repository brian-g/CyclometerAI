import Testing
import Foundation
import ComposableArchitecture
@testable import Cyclometer

/// The trial start's two homes (Monetization.md §3 "Persistence"): either one alone is enough, and
/// the earlier date wins.
@Suite("TrialStartStore")
struct TrialStartStoreTests {
    let early = Date(timeIntervalSince1970: 1_800_000_000)
    let late = Date(timeIntervalSince1970: 1_800_500_000)

    @Test("A start in only one place is read, and copied to the other")
    func oneSideHeals() {
        let kvs = LockIsolated<Date?>(nil)
        let keychain = LockIsolated<Date?>(early)
        let store = TrialStartStore.mirrored(.inMemory(kvs), .inMemory(keychain))
        #expect(store.read() == early)
        #expect(kvs.value == early)
    }

    @Test("Two different starts resolve to the earlier, on both sides")
    func earlierWins() {
        let kvs = LockIsolated<Date?>(late)
        let keychain = LockIsolated<Date?>(early)
        let store = TrialStartStore.mirrored(.inMemory(kvs), .inMemory(keychain))
        #expect(store.read() == early)
        #expect(kvs.value == early)
        #expect(keychain.value == early)
    }

    @Test("A write goes to both; nil clears both")
    func writeAndClear() {
        let kvs = LockIsolated<Date?>(nil)
        let keychain = LockIsolated<Date?>(nil)
        let store = TrialStartStore.mirrored(.inMemory(kvs), .inMemory(keychain))
        #expect(store.read() == nil)
        store.write(early)
        #expect(kvs.value == early && keychain.value == early)
        store.write(nil)
        #expect(kvs.value == nil && keychain.value == nil)
    }

    /// The live Keychain, under an account of its own so a run can't touch the simulator's trial.
    @Test("A date kept on this device only round-trips through the Keychain, apart from a synced one")
    func deviceOnlyKeychainItem() {
        let account = "test-\(UUID().uuidString)"
        let slot = TrialStartStore.Slot.keychainItem(account: account, isSynchronizable: false)
        let synced = TrialStartStore.Slot.keychainItem(account: account, isSynchronizable: true)
        defer { slot.write(nil) }

        #expect(slot.read() == nil)
        slot.write(late)
        slot.write(early)
        #expect(slot.read() == early)
        #expect(synced.read() == nil)
        slot.write(nil)
        #expect(slot.read() == nil)
    }
}
