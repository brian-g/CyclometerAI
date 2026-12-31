# Monetization Spec

**Status:** Draft v0.2 · 2026-11-22 · Milestone: M12 — App Store Submission
**Model:** Free download · 28-day full-feature trial · $9.99 one-time Lifetime Unlock · No subscription

---

## 1. Summary

Cyclometer is free to download. Every feature is unlocked for 28 days. After the trial, the app drops to a Free tier that still records rides with up to 3 sensors on one dashboard page. A single non-consumable in-app purchase unlocks everything permanently.

The trial is tracked by the app itself. It does **not** use a $0 "XX-day Trial" IAP. There is nothing for the rider to start, nothing to cancel, and no auto-billing.

---

## 2. Tiers

| Capability | Trial (28 days) | Free (after trial) | Unlocked |
|---|---|---|---|
| Ride recording, live dashboard | ✓ | ✓ | ✓ |
| Ride history & Ride Detail | ✓ | ✓ | ✓ |
| Apple Health workout write | ✓ | 🔒 | ✓ |
| GPX ride export | ✓ | ✓ | ✓ |
| Routes (import, navigate) | ✓ Unlimited | ✓ Unlimited | ✓ Unlimited |
| Sensors (HR, speed, cadence, power) | Unlimited | **Up to 3** | Unlimited |
| Dashboard pages | Unlimited | **1** | Unlimited |
| Radar (Garmin Varia) | ✓ | 🔒 | ✓ |
| AR glasses | ✓ | 🔒 | ✓ |
| Weather (WeatherKit) | ✓ | 🔒 | ✓ |
| Services (Strava, RideWithGPS, etc.) | ✓ | 🔒 | ✓ |

### Counting rules
- **Sensors** are counted per physical paired device (`PairedSensor`). A combined speed/cadence (CSC) sensor counts as **1**, even though it feeds both `SpeedFeature` and `CadenceFeature`.
- **Radar** and **AR glasses** are gated separately and **do not count** toward the 3-sensor limit.
- **Apple Watch** as a heart rate source does **not** count toward the limit.
- **The limit can't be reached yet** (#790, deferred to #802): the app pairs one sensor per role, and only heart rate, speed and cadence count, so 3 is the most a rider can have. The count, its paywall and the choose-3 prompt come with per-bike sensors (Phase 2) or power meters (Phase 3), whichever is first.
- **Routes are never gated**, except Strava's: they come from a service, so the unlock includes them (Brian, #667).

---

## 3. Trial mechanics

- **Length:** 28 days of calendar time.
- **Start:** the first time a ride is recorded, not at download. A rider who installs and waits a week still gets the full 28 days.
- **Persistence:** the trial start date is written to iCloud key-value storage (`NSUbiquitousKeyValueStore`) and to an iCloud-synchronized Keychain item. Deleting and reinstalling the app, or moving to another device on the same Apple ID, does not restart the trial.
- **Fallback:** if no stored start date can be found but `AppTransaction.shared.originalPurchaseDate` is more than 28 days old **and** local ride history exists, treat the trial as expired. If the App Store can't be reached to give that date, nothing is decided or written: the rider keeps the trial's access, and it's asked again when the app next comes forward or launches. The purchase date is a stand-in, kept in that phone's Keychain, so a reinstall doesn't clear it, and never written to iCloud. A real start replaces it whenever iCloud delivers one, even a later date, so a new iPhone gets back the rest of its trial (#806). Two real starts resolve to the earlier.
- **Clock tampering:** not defended against beyond the above. Not worth the complexity at $9.99.
- **Mid-ride expiry:** never take a feature away during an active ride. If the trial ends mid-ride, the ride finishes fully unlocked and the new state applies when the next ride starts.

### Trial UI
Built in #789; layout in UX.md §S12, §S14 and §S24. Nothing on the ride dashboard, and all of it goes on the unlock.

- **From install:** a quiet Settings row, "Unlock Acme Ride" with "X days left in trial". It shows before the first ride too: App Review starts on a fresh install with nothing locked, so it's the only way to the purchase (Guideline 2.1(b)). It stays while Free, without the days, so Restore Purchase keeps a fixed place (Brian, 2026-12-29).
- **Days 19–28:** a dismissible banner on the Rides tab: "Trial ends in X days — Unlock for $9.99" (localized price). Dismissed, it stays away.
- **Day 29, first launch:** a one-time sheet explains what changed and what stays free, with Unlock and "Continue with Free" buttons of equal weight. It waits for a ride and its S10 to close.

---

## 4. Day-29 downgrade behavior

Nothing the rider set up during the trial is deleted. Everything returns the moment they unlock.

| Item | Behavior after trial |
|---|---|
| Sensors beyond 3 | Stay paired. The rider chooses which 3 are active (prompted on the next ride start). The rest show a lock and "Unlock to use." Not built (#802): see §2 "Counting rules". |
| Dashboard pages beyond 1 | Saved and obscured. Page 1 stays active. Obscured pages are restored on unlock. Each Obscured page is overlayed with a layer that obscures the dashboard and has information to purchase on top. See S05 - Obscured in Sketch, and UX.md §S05 "Obscured pages" for what was built (#791). |
| Radar | Stays paired, with a lock and "Unlock to use" in Manage Sensors (#790). The radar column (W7) shows a lock state that opens the paywall. No radar alerts and no pass count (#792). |
| AR glasses | Stay paired, no output. Lock shown in Settings → Sensors. |
| Weather | No WeatherKit call from any surface: the ride, the Start Sheet, Route Detail or Ride Detail. The weather widget shows a lock state, the Start Sheet and Route Detail one locked row, and Add Widget doesn't list Weather. Ride Detail keeps the weather recorded during the trial (#792). |
| Apple Health | No workout is written when S10 closes. The Apple Health row in Sync To (S10) shows a lock. Workouts written during the trial stay in Health. Each ride finished while Free with the rider's remembered Apple Health choice on is marked `isHealthWorkoutDeferred`, so it can be added later (§4.1). |
| Services | Accounts stay connected (tokens kept). Sync To in Ride Summary (S10) shows the services locked, as do Ride Detail's unsent capsules (S15). No new uploads: one queued before the trial ended finishes sending (Brian, #667). Strava's routes and segments are hidden, as if it weren't connected. |

### 4.1 Apple Health backfill on unlock

- When the unlock lands (purchase or restore) and any ride is `isHealthWorkoutDeferred`, the app asks once: **"Add N rides to Apple Health?"**, with **Add Rides** and **Not Now** of equal weight. It waits until nothing else is on screen: the paywall, a ride, S10. An unlock that landed while the app was closed is asked about at the next launch; unlocking again after a refund asks again (#793)
- **Add Rides** moves those rides to `isHealthWorkoutOwed` and clears the deferred flag; #277's `RideHealthWorkout.backfill` writes them, skipping any that overlap another source's workout, as it does today
- **Not Now** leaves them deferred. Settings keeps an **Add N Rides to Apple Health** row until they are added or deleted; it disappears at zero. Only with full access: a Free rider doesn't see it (Brian, 2026-12-26)
- A deferred ride deleted before backfill is simply gone; nothing is written for it
- A ride started in the trial and finished after it is owed, not deferred (§3 "Mid-ride expiry")
- `isHealthWorkoutDeferred` is never set while trial or unlocked, so #277's launch backfill never touches a Free ride on its own

---

## 5. Paywall moments

Show the unlock prompt only when the rider reaches for a locked feature, or for the unlock itself (§3 "Trial UI"). No paywall on launch.

| Trigger | Headline |
|---|---|
| Settings' Unlock Acme Ride, the Rides banner, the day-29 sheet's Unlock (#789) | "Get everything in Acme Ride" |
| Pairing a 4th sensor (can't happen yet, §2) | "Use more than 3 sensors" |
| Pairing a radar / tapping the locked radar column | "Radar alerts on your dashboard" |
| Pairing AR glasses | "Ride data in your glasses" |
| Adding a 2nd dashboard page | "Build more dashboard pages" |
| Tapping a weather lock: the widget, the Start Sheet or Route Detail | "Live weather on your ride" |
| Tapping the locked Apple Health capsule in Sync To or Synced To | "Save rides to Apple Health" |
| Connecting a service / tapping a locked Sync To or Synced To capsule / S14's Sync swipe / Retry on a failed upload / opening a shared Strava route | "Send rides to Strava and more" |

An unlock finishes the tap that opened the prompt, with no second tap (#814, UX.md §S23).

Every paywall shows:
- What this specific tap unlocks (headline above)
- A short list of everything else included, except what the app doesn't do yet: AR glasses (#788) and extra sensors (#790)
- **"Unlock Acme Ride — $9.99 once"** (localized price from StoreKit; the rider-facing name, #788)
- "No subscription. Yours forever."
- **Restore Purchase** link (required by Apple for non-consumables)
- A close button

Radar copy stays factual, not fear-based. Layout and outcomes: UX.md §S23.

---

## 6. App Store Connect setup

| Field | Value |
|---|---|
| App price | Free |
| IAP type | Non-consumable |
| Reference name | Lifetime Unlock |
| Product ID | xyz.acmeapps.ride.lifetime |
| Price | $9.99 (US base) |
| Family Sharing | On |

**App Store listing:** the store page won't show a trial badge, so put the offer in the copy. Subtitle or first line: "28-day free trial, then $9.99 once. No subscription."

**App Review notes:** "Free download. All features are unlocked for 28 days, starting with the first recorded ride. After that, ride recording with up to 3 sensors and 1 dashboard page remains free. A one-time non-consumable IAP (Lifetime Unlock) unlocks radar, AR glasses, weather, Apple Health workouts, services and unlimited dashboard pages. The purchase and Restore Purchase are in Settings → Unlock Acme Ride from first launch, with nothing locked yet. To test the expired state, use Settings → Debug → Expire Trial (debug builds only)."

---

## 7. Architecture

One TCA dependency owns all entitlement logic. Views and reducers ask it; they never check dates or StoreKit directly.

```swift
struct EntitlementsClient {
    var state: @Sendable () async -> EntitlementState
    var updates: @Sendable () -> AsyncStream<EntitlementState>
    var purchase: @Sendable () async throws -> PurchaseResult
    var restore: @Sendable () async throws -> Void
    var displayPrice: @Sendable () async throws -> String   // the paywall's localized price (#788)
    var recordFirstRide: @Sendable (Date) async -> Void
}

enum EntitlementState: Equatable {
    case trial(daysRemaining: Int)
    case free
    case unlocked
}

enum Limits {
    static let freeSensors = 3
    static let freeDashboardPages = 1
}

enum GatedFeature: CaseIterable {
    case radar, arGlasses, weather, appleHealth, services
    case extraSensors, extraDashboardPages
}
```

- **Live client:** StoreKit 2 `Transaction.currentEntitlements` + `Transaction.updates` for the unlock, plus iCloud KVS / Keychain for the trial start. `currentEntitlements` can lag a purchase, so a verified transaction unlocks by itself until it's listed or refunded (#790).
- **Mock clients:** `.trial(days:)`, `.free`, `.unlocked` for Simulator, previews and tests.
- **Unlock always wins:** any verified Lifetime Unlock transaction → `.unlocked`, whatever the trial state.
- **Refunds:** a revoked transaction (`revocationDate` set) → back to `.free`. Downgrade rules from §4 apply.
- **Debug menu:** Settings → Debug → Set trial day / Expire trial / Reset (debug builds only). StoreKit sandbox returns a fixed `originalPurchaseDate`, so trial logic must be testable without it.

---

## 8. Tests

- Trial starts on the first recorded ride, not at install
- Trial start survives reinstall (KVS/Keychain read)
- Day 28 → trial; day 29 → free
- Trial expiring mid-ride keeps features until the ride ends
- Unlock purchased during the trial → unlocked, trial UI hidden
- Refund/revocation → free
- Restore → unlocked
- Free: pairing a radar opens the paywall and pairs nothing; one already paired stays paired, locked (#790)
- Deferred (§2): 4th sensor pairing triggers the paywall; a CSC sensor counts as 1; radar and glasses don't count toward 3
- Deferred (§2): Free with more than 3 sensors paired, the ride start prompts the rider to choose 3
- Free: pages 2+ are obscured, not deleted; restored on unlock
- Free: no WeatherKit calls; no HKWorkout write; no new service uploads; tokens kept
- Free: a finished ride is `isHealthWorkoutDeferred`, not `isHealthWorkoutOwed`; launch backfill skips it
- Unlock with deferred rides → the prompt; Add Rides writes them; Not Now leaves the Settings row; no prompt with none deferred
- Deferred (§2): Free, an Apple Watch HR source doesn't count toward 3
- Routes: no limit in any state; Strava's hidden while Free

---

## 9. Resolved

1. Family Sharing for Lifetime Unlock: **on** (2026-11-22)
2. Apple Watch as an HR source: **doesn't count** as a sensor (2026-11-22)
3. Milestone: **M12 — App Store Submission** (2026-11-22)
4. Launch discount: **none** (2026-11-22)
5. Trial length: **28 days**, up from 14; Apple Health workouts move into the unlock (2026-11-22)
6. Rides recorded while Free: **prompt to backfill** their Health workouts on unlock (§4.1) (2026-11-22)
7. Bundle ID is `xyz.acmeapps.ride`; the product ID follows it (2026-11-22)
