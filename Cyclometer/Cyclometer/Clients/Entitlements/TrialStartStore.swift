import ComposableArchitecture
import Foundation
import os
import Security

// Stream live: Console.app / Xcode console, filter subsystem "xyz.acmeapps.ride".
private let logger = Logger.cyclometer(.purchases)

/// Where the trial's start date lives (Monetization.md §3 "Persistence"): iCloud key-value storage
/// and an iCloud-synchronized Keychain item, so neither a reinstall nor a new iPhone on the same
/// Apple ID starts the trial again.
///
/// Each is a fallback for the other: KVS can be off with iCloud Drive, and a Keychain read fails
/// before the first unlock since boot. A read takes the earlier of the two and copies it to a side
/// that's missing it or holds a later date, so the trial only ever moves back to its true start.
struct TrialStartStore: Sendable {
    var read: @Sendable () -> Date?
    /// Writes both sides. Nil clears them: Settings → Debug's Reset.
    var write: @Sendable (Date?) -> Void

    /// One place a date can be kept.
    struct Slot: Sendable {
        var read: @Sendable () -> Date?
        var write: @Sendable (Date?) -> Void
    }

    static func mirrored(_ slots: Slot...) -> TrialStartStore {
        TrialStartStore(
            read: {
                let dates = slots.map { $0.read() }
                guard let earliest = dates.compactMap(\.self).min() else { return nil }
                for (slot, date) in zip(slots, dates) where date != earliest {
                    slot.write(earliest)
                }
                return earliest
            },
            write: { date in
                for slot in slots { slot.write(date) }
            }
        )
    }

    static var live: TrialStartStore { .mirrored(.keyValueStore, .keychain) }

    /// A store held in memory. `date` lets a test seed or inspect it.
    static func inMemory(_ date: LockIsolated<Date?> = LockIsolated(nil)) -> TrialStartStore {
        TrialStartStore(read: { date.value }, write: { date.setValue($0) })
    }
}

extension TrialStartStore.Slot {
    static func inMemory(_ date: LockIsolated<Date?> = LockIsolated(nil)) -> Self {
        Self(read: { date.value }, write: { date.setValue($0) })
    }

    private static let key = "xyz.acmeapps.ride.trialStart"

    static let keyValueStore = Self(
        read: { NSUbiquitousKeyValueStore.default.object(forKey: key) as? Date },
        write: { date in
            let store = NSUbiquitousKeyValueStore.default
            if let date { store.set(date, forKey: key) } else { store.removeObject(forKey: key) }
            store.synchronize()
        }
    )

    /// Synchronizable, so iCloud Keychain carries it to the rider's other devices.
    static let keychain = keychainItem(account: "trialStart", isSynchronizable: true)

    /// The fallback's stand-in (`EntitlementsModel.Sources.fallbackStart`): this device only, so never
    /// synced or in a backup. Not `UserDefaults`, which goes with a deleted app: a reinstall would
    /// start the trial again (Monetization.md §3).
    static let fallbackKeychain = keychainItem(account: "fallbackTrialStart", isSynchronizable: false)

    /// A date in the Keychain, readable once the iPhone has been unlocked since boot. Its own service,
    /// apart from `KeychainClient`'s OAuth items, which must never leave the phone.
    static func keychainItem(account: String, isSynchronizable: Bool) -> Self {
        Self(
            read: {
                var query = keychainQuery(account, isSynchronizable)
                query[kSecReturnData as String] = true
                query[kSecMatchLimit as String] = kSecMatchLimitOne
                var result: CFTypeRef?
                let status = SecItemCopyMatching(query as CFDictionary, &result)
                guard status == errSecSuccess else {
                    if status != errSecItemNotFound {
                        logger.error("\(account, privacy: .public) keychain read failed: \(status, privacy: .public)")
                    }
                    return nil
                }
                guard let data = result as? Data,
                      let seconds = Double(String(decoding: data, as: UTF8.self))
                else { return nil }
                return Date(timeIntervalSince1970: seconds)
            },
            write: { date in
                let query = keychainQuery(account, isSynchronizable)
                guard let date else {
                    let status = SecItemDelete(query as CFDictionary)
                    if status != errSecSuccess, status != errSecItemNotFound {
                        logger.error("\(account, privacy: .public) keychain delete failed: \(status, privacy: .public)")
                    }
                    return
                }
                // Whole seconds, rounded down so the start never moves to a later day. A fractional
                // `timeIntervalSince1970` often reads back as a slightly different `Date` (it keeps its
                // time from 2001), and `mirrored` would then rewrite a side on every read.
                let seconds = date.timeIntervalSince1970.rounded(.down)
                let attributes: [String: Any] = [
                    kSecValueData as String: Data(String(seconds).utf8),
                    // A synchronizable item can't be this-device-only.
                    kSecAttrAccessible as String: isSynchronizable
                        ? kSecAttrAccessibleAfterFirstUnlock
                        : kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
                ]
                var status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
                if status == errSecItemNotFound {
                    status = SecItemAdd(query.merging(attributes) { $1 } as CFDictionary, nil)
                }
                if status != errSecSuccess {
                    logger.error("\(account, privacy: .public) keychain write failed: \(status, privacy: .public)")
                }
            }
        )
    }

    private static func keychainQuery(_ account: String, _ isSynchronizable: Bool) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "xyz.acmeapps.ride.trial",
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: isSynchronizable,
        ]
    }
}
