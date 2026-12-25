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
}
