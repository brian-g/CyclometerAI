import Testing
import Foundation
import ComposableArchitecture
@testable import Cyclometer

/// `HeartRateFeature` on its own (#726). Its wiring into the ride (the 1 Hz `.tick`, the track
/// point it claims, the Health read at ride start, recording state) is tested in
/// `ActiveRideFeatureTests`.
@MainActor
@Suite("HeartRateFeature")
struct HeartRateFeatureTests {

    /// The fixed `@Dependency(\.date)` every store in this suite is built with.
    nonisolated private static let fixedNow = Date(timeIntervalSince1970: 1_800_000_000)

    /// Storage is quarantined per store because the zone derives from the shared
    /// `RiderProfile` (#96) — without this the assertions would depend on whatever
    /// `rider-profile.json` happens to exist on the machine. The state is built
    /// inside the same scope as the seed, since `@SharedReader` resolves when the
    /// state is constructed. Recording by default, as the ride's readings mostly are.
    private func makeStore(
        profile: RiderProfile = RiderProfile(),
        healthKitClient: HealthKitClient = .testValue,
        _ state: @autoclosure () -> HeartRateFeature.State = HeartRateFeature.State(isRecording: true)
    ) -> TestStoreOf<HeartRateFeature> {
        let storage = FileStorage.inMemory
        return withDependencies {
            $0.defaultFileStorage = storage
        } operation: {
            @Shared(.riderProfile) var stored
            $stored.withLock { $0 = profile }
            return TestStore(initialState: state()) {
                HeartRateFeature()
            } withDependencies: {
                $0.bleHRClient = .testValue
                $0.healthKitClient = healthKitClient
                $0.date = .constant(Self.fixedNow)
                $0.defaultFileStorage = storage
            }
        }
    }

    @Test("heartRateUpdated stores bpm and derives the Karvonen zone")
    func heartRateUpdatesZone() async {
        let store = makeStore()
        // An empty profile resolves to maxHR 190 / restingHR 60 → HRR 130.
        // (150 − 60) / 130 = 0.692 → zone 2 (endurance, 60–70% HRR).
        await store.send(.heartRateUpdated(150)) {
            $0.heartRateBPM = 150
            $0.heartRateProvenance = .bleHR
            $0.hrZone = 2
            $0.hrSampleCount = 1
            $0.hrSampleSum = 150
            $0.maxHeartRateBPM = 150
            $0.heldHR = HeldHeartRate(bpm: 150, zone: 2, heldSince: Self.fixedNow)
            $0.hrSamples.append(HeartRateSample(time: Self.fixedNow, bpm: 150))
        }
    }

    /// The wiring #96 added: the dashboard reads the rider's profile rather than a
    /// hardcoded pair, so the same bpm lands in a different zone for a fitter rider.
    @Test("An override moves the same reading into a different zone")
    func overrideChangesDerivedZone() async {
        let store = makeStore(
            profile: RiderProfile(restingOverrideBPM: 45, maxOverrideBPM: 200)
        )
        // HRR 155 → (165 − 45) / 155 = 0.774 → zone 3. The same reading is zone 4
        // under the defaults ((165 − 60) / 130 = 0.808), which is the point.
        await store.send(.heartRateUpdated(165)) {
            $0.heartRateBPM = 165
            $0.heartRateProvenance = .bleHR
            $0.hrZone = 3
            $0.hrSampleCount = 1
            $0.hrSampleSum = 165
            $0.maxHeartRateBPM = 165
            $0.heldHR = HeldHeartRate(bpm: 165, zone: 3, heldSince: Self.fixedNow)
            $0.hrSamples.append(HeartRateSample(time: Self.fixedNow, bpm: 165))
        }
        #expect(store.state.riderProfile.resolvedMaxBPM() == 200)
        #expect(store.state.riderProfile.resolvedRestingBPM() == 45)
    }

    @Test("Unpairing clears both bpm and zone")
    func unpairClearsHeartRate() async {
        let store = makeStore(
            HeartRateFeature.State(heartRateBPM: 150, hrZone: 3, isHRPaired: true, isRecording: true)
        )
        await store.send(.hrPairingChanged(false)) {
            $0.isHRPaired = false
            $0.heartRateBPM = 0
            $0.hrZone = 0
        }
    }

    @Test("Pairing alone does not synthesise a reading")
    func pairDoesNotSetHeartRate() async {
        let store = makeStore()
        await store.send(.hrPairingChanged(true)) {
            $0.isHRPaired = true
            $0.hrWarmUpEndsAt = Self.fixedNow + HeartRateFeature.hrWarmUpWindow
        }
    }

    // MARK: - HealthKit-sourced resting/max (#160)

    @Test("A HealthKit-scripted resting HR and date of birth resolve the zone, not the 60/190 defaults")
    func healthKitTermsResolveZone() async {
        let store = makeStore()
        store.exhaustivity = .off

        // A rider born 1990-01-01, 37 on the ride's date: 220 − 37 = 183. `ActiveRideFeature`
        // reads the terms at ride start (`ActiveRideFeatureHeartRateWiringTests`).
        await store.send(.healthProfileFetched(restingBPM: 48, maxBPM: 183, zoneCeilingsBPM: nil)) {
            $0.healthRestingBPM = 48
            $0.healthMaxBPM = 183
        }
        // HRR 135 → (150 − 48) / 135 = 0.756 → zone 3, not the zone 2 the 60/190
        // defaults would give the same reading.
        await store.send(.heartRateUpdated(150)) {
            $0.heartRateBPM = 150
            $0.hrZone = 3
        }
    }

    @Test("A manual override still wins over a HealthKit-scripted value")
    func overrideBeatsHealthKitTerm() async {
        let store = makeStore(profile: RiderProfile(restingOverrideBPM: 45, maxOverrideBPM: 200))
        store.exhaustivity = .off

        await store.send(.healthProfileFetched(restingBPM: 48, maxBPM: 183, zoneCeilingsBPM: nil)) {
            $0.healthRestingBPM = 48
            $0.healthMaxBPM = 183
        }
        // Same case as `overrideChangesDerivedZone`: HRR 155 → (165 − 45) / 155 =
        // 0.774 → zone 3, using the override pair rather than the fetched 48/183.
        await store.send(.heartRateUpdated(165)) {
            $0.heartRateBPM = 165
            $0.hrZone = 3
        }
    }

    @Test("No date of birth on file falls back to the 190 default, not a crash or placeholder")
    func noDateOfBirthFallsBackToDefaultMax() async {
        let store = makeStore()

        await store.send(.healthProfileFetched(restingBPM: 48, maxBPM: nil, zoneCeilingsBPM: nil)) {
            $0.healthRestingBPM = 48
        }
        #expect(store.state.riderProfile.resolvedMaxBPM(healthMax: store.state.healthMaxBPM) == 190)
    }

    @Test("Health's preferred zones classify the dashboard's zone (#238)")
    func healthZonesClassifyTheDashboardZone() async {
        let store = makeStore()
        store.exhaustivity = .off

        await store.send(.healthProfileFetched(restingBPM: nil, maxBPM: nil, zoneCeilingsBPM: [120, 140, 160, 175])) {
            $0.healthZoneCeilingsBPM = [120, 140, 160, 175]
        }
        // Zone 1 under the 60/190 Karvonen defaults (its ceiling is 137); zone 2 under Health's.
        await store.send(.heartRateUpdated(130)) {
            $0.heartRateBPM = 130
            $0.hrZone = 2
        }
    }

    // MARK: - BLE → HealthKit fallback (#161)

    @Test("A live HealthKit BPM reaches the dashboard when nothing is paired")
    func healthKitStreamFeedsDashboardWhenUnpaired() async {
        let store = makeStore(healthKitClient: .mock(heartRateSamples: [72]))
        store.exhaustivity = .off

        await store.send(.startListening)
        // An empty profile resolves to maxHR 190 / restingHR 60 → HRR 130.
        // (72 − 60) / 130 = 0.092 → zone 1.
        await store.receive(\.healthKitHeartRateUpdated) {
            $0.healthKitHRSample = HealthKitHRSample(bpm: 72, receivedAt: Self.fixedNow)
            $0.heartRateBPM = 72
            $0.hrZone = 1
        }
        #expect(store.state.hrSource == .healthKit)
        await store.skipInFlightEffects(strict: false)
    }

    @Test("BLE takes precedence over a concurrent HealthKit reading")
    func bleTakesPrecedenceOverConcurrentHealthKit() async {
        let store = makeStore(
            HeartRateFeature.State(heartRateBPM: 150, hrZone: 2, isHRPaired: true, isRecording: true)
        )
        // Recorded only as the shadow value — the displayed bpm/zone don't move.
        await store.send(.healthKitHeartRateUpdated(72)) {
            $0.healthKitHRSample = HealthKitHRSample(bpm: 72, receivedAt: Self.fixedNow)
        }
        #expect(store.state.heartRateBPM == 150)
        #expect(store.state.hrZone == 2)
        #expect(store.state.hrSource == .bleStrap)
    }

    @Test("Disconnecting the BLE strap falls back to the last known HealthKit reading")
    func disconnectFallsBackToHealthKitShadowValue() async {
        let store = makeStore(
            HeartRateFeature.State(heartRateBPM: 150, hrZone: 2, isHRPaired: true, isRecording: true)
        )
        await store.send(.healthKitHeartRateUpdated(72)) {
            $0.healthKitHRSample = HealthKitHRSample(bpm: 72, receivedAt: Self.fixedNow)
        }
        // Same zone math as `healthKitStreamFeedsDashboardWhenUnpaired`: 72 → zone 1.
        await store.send(.hrPairingChanged(false)) {
            $0.isHRPaired = false
            $0.heartRateBPM = 72
            $0.heartRateProvenance = .appleWatch
            $0.hrZone = 1
            $0.hrSampleCount = 1
            $0.hrSampleSum = 72
            $0.maxHeartRateBPM = 72
            $0.heldHR = HeldHeartRate(bpm: 72, zone: 1, heldSince: Self.fixedNow)
            $0.hrSamples.append(HeartRateSample(time: Self.fixedNow, bpm: 72))
        }
        #expect(store.state.hrSource == .healthKit)
    }

    @Test("A HealthKit reading older than the staleness window is not promoted on disconnect")
    func staleHealthKitSampleIsNotPromotedOnDisconnect() async {
        let store = makeStore(
            HeartRateFeature.State(
                heartRateBPM: 150,
                hrZone: 2,
                isHRPaired: true,
                healthKitHRSample: HealthKitHRSample(
                    bpm: 72,
                    receivedAt: Self.fixedNow.addingTimeInterval(-HeartRateFeature.healthKitHRStalenessWindow)
                ),
                isRecording: true
            )
        )
        await store.send(.hrPairingChanged(false)) {
            $0.isHRPaired = false
            $0.healthKitHRSample = nil
            $0.heartRateBPM = 0
            $0.hrZone = 0
        }
        #expect(store.state.hrSource == .none)
    }

    @Test("A HealthKit reading expires on its own once it goes stale as the active source")
    func staleHealthKitSampleExpiresOnTick() async {
        let store = makeStore(
            HeartRateFeature.State(
                heartRateBPM: 72,
                hrZone: 1,
                isHRPaired: false,
                healthKitHRSample: HealthKitHRSample(
                    bpm: 72,
                    receivedAt: Self.fixedNow.addingTimeInterval(-HeartRateFeature.healthKitHRStalenessWindow)
                ),
                isRecording: true
            )
        )
        await store.send(.tick) {
            $0.healthKitHRSample = nil
            $0.heartRateBPM = 0
            $0.hrZone = 0
        }
        #expect(store.state.hrSource == .none)
    }

    @Test("Reconnecting the BLE strap switches back over HealthKit immediately")
    func reconnectingSwitchesBackToBLE() async {
        let store = makeStore(
            HeartRateFeature.State(
                heartRateBPM: 72,
                hrZone: 1,
                isHRPaired: false,
                healthKitHRSample: HealthKitHRSample(bpm: 72, receivedAt: Self.fixedNow),
                isRecording: true
            )
        )
        #expect(store.state.hrSource == .healthKit)
        // `hrSource` is computed, so this flips the instant pairing does — no new
        // BLE sample has to arrive first.
        await store.send(.hrPairingChanged(true)) {
            $0.isHRPaired = true
            $0.hrWarmUpEndsAt = Self.fixedNow + HeartRateFeature.hrWarmUpWindow
        }
        #expect(store.state.hrSource == .bleStrap)
    }

    @Test("With neither source available, the dashboard reports no HR source")
    func noSourceShowsNoHRSource() async {
        let store = makeStore()
        #expect(store.state.hrSource == .none)
        #expect(store.state.heartRateBPM == 0)
        #expect(store.state.hrZone == 0)
    }

    // MARK: - Ride aggregate tracking (#171)

    @Test("heartRateUpdated accumulates into HR sample sum/count/max")
    func heartRateAccumulatesAggregates() async {
        let store = makeStore()
        await store.send(.heartRateUpdated(140)) {
            $0.heartRateBPM = 140
            $0.heartRateProvenance = .bleHR
            $0.hrZone = 2
            $0.hrSampleCount = 1
            $0.hrSampleSum = 140
            $0.maxHeartRateBPM = 140
            $0.heldHR = HeldHeartRate(bpm: 140, zone: 2, heldSince: Self.fixedNow)
            $0.hrSamples.append(HeartRateSample(time: Self.fixedNow, bpm: 140))
        }
        await store.send(.heartRateUpdated(160)) {
            $0.heartRateBPM = 160
            $0.hrZone = 3
            $0.hrSampleCount = 2
            $0.hrSampleSum = 300
            $0.maxHeartRateBPM = 160
            $0.heldHR = HeldHeartRate(bpm: 160, zone: 3, heldSince: Self.fixedNow)
            $0.hrSamples.append(HeartRateSample(time: Self.fixedNow, bpm: 160))
        }
        // A drop below the running max doesn't move maxHeartRateBPM.
        await store.send(.heartRateUpdated(120)) {
            $0.heartRateBPM = 120
            $0.hrZone = 1
            $0.hrSampleCount = 3
            $0.hrSampleSum = 420
            $0.maxHeartRateBPM = 160
            $0.heldHR = HeldHeartRate(bpm: 120, zone: 1, heldSince: Self.fixedNow)
            $0.hrSamples.append(HeartRateSample(time: Self.fixedNow, bpm: 120))
        }
    }

    /// #379: a café stop with the strap still on. The rider still sees their heart rate, but
    /// the paused minutes are not part of the ride, so they must not pull Avg HR toward resting.
    @Test("A reading while paused shows, but stays out of the HR average and max")
    func pausedReadingStaysOutOfAggregates() async {
        let store = makeStore(HeartRateFeature.State(isRecording: false))
        await store.send(.heartRateUpdated(140)) {
            $0.heartRateBPM = 140
            $0.heartRateProvenance = .bleHR
            $0.hrZone = 2
            $0.heldHR = HeldHeartRate(bpm: 140, zone: 2, heldSince: Self.fixedNow)
            $0.hrSamples.append(HeartRateSample(time: Self.fixedNow, bpm: 140))
            // No hrSampleCount/hrSampleSum/maxHeartRateBPM change.
        }
        // The Apple Watch source goes through the same path and is gated the same way.
        await store.send(.healthKitHeartRateUpdated(150)) {
            $0.healthKitHRSample = HealthKitHRSample(bpm: 150, receivedAt: Self.fixedNow)
            $0.heartRateBPM = 150
            $0.heartRateProvenance = .appleWatch
            $0.heldHR = HeldHeartRate(bpm: 150, zone: 2, heldSince: Self.fixedNow)
            $0.hrSamples.append(HeartRateSample(time: Self.fixedNow, bpm: 150))
        }
    }

    @Test("Zero bpm does not count toward the HR average")
    func zeroBPMDoesNotAccumulate() async {
        let store = makeStore()
        // A contact-loss zero is not a reading: it moves no aggregate, and — since
        // nothing was on screen to begin with — no displayed field either (#221).
        // Before #221 it also landed in Karvonen zone 1, tinting both HR widgets
        // green while the hero number read "—".
        await store.send(.heartRateUpdated(0))
        #expect(store.state.hrSampleCount == 0)
        #expect(store.state.hrSampleSum == 0)
        #expect(store.state.maxHeartRateBPM == 0)
        #expect(store.state.hrZone == 0)
        #expect(store.state.displayHRZone == 0)
    }

    // MARK: - Parent-driven actions (#726)

    /// A Watch sample covering for the strap is recorded once (#221): the track point that carried
    /// it claims it, so the next second records absence rather than the same reading again.
    @Test("A recorded track point claims the HealthKit sample it carried, and is tallied")
    func trackPointRecordedClaimsTheSample() async {
        let sample = HealthKitHRSample(bpm: 72, receivedAt: Self.fixedNow)
        let store = makeStore(HeartRateFeature.State(
            heartRateBPM: 72, hrZone: 1, healthKitHRSample: sample, heartRateProvenance: .appleWatch,
            isRecording: true
        ))
        #expect(store.state.isHeartRateRecordable)
        var point = RideSummaryFeatureTests.track(count: 1) { _ in 72 }[0]
        point.heartRateSource = .appleWatch

        await store.send(.trackPointRecorded(point)) {
            $0.recordedHealthKitSampleAt = Self.fixedNow
            $0.hrSecondsTally.add(point)
        }
        #expect(!store.state.isHeartRateRecordable)
        // The sample still shows; only the per-second series is held to one row per measurement.
        #expect(store.state.displayHeartRateBPM == 72)
    }

    @Test("A strap's recorded point is tallied and claims nothing")
    func trackPointRecordedFromTheStrap() async {
        let store = makeStore(HeartRateFeature.State(
            heartRateBPM: 150, hrZone: 2, isHRPaired: true, heartRateProvenance: .bleHR, isRecording: true
        ))
        var point = RideSummaryFeatureTests.track(count: 1) { _ in 150 }[0]
        point.heartRateSource = .bleHR

        await store.send(.trackPointRecorded(point)) {
            $0.hrSecondsTally.add(point)
        }
        #expect(store.state.isHeartRateRecordable)
    }

    @Test("A resumed ride's saved seconds add to the tally")
    func seededAddsToTheTally() async {
        let store = makeStore()
        await store.send(.seeded([150: 2, 72: 3])) {
            $0.hrSecondsTally.add(secondsByBPM: [150: 2, 72: 3])
        }
        #expect(store.state.hrSecondsTally.secondsByBPM == [150: 2, 72: 3])
    }
}

// MARK: - HR dropout handling (#221)

/// Ride 2026-09-08 is the worked example behind every number in this suite. A healthy
/// TICKR notifying at a steady 1 Hz sent `bpm 0` — its no-contact sentinel, not a
/// measurement — on 134 of 491 packets, and the dashboard mirrored each one straight
/// into a `—`. Six of the twenty zero-runs were a single sample long.
@MainActor
@Suite("HeartRateFeature — dropout handling")
struct HeartRateFeatureDropoutTests {

    nonisolated private static let fixedNow = Date(timeIntervalSince1970: 1_800_000_000)

    /// An empty profile resolves to maxHR 190 / restingHR 60 → HRR 130, so
    /// (150 − 60) / 130 = 0.692 → zone 2. Every reading below is read against that.
    private static let heldAt150 = HeldHeartRate(bpm: 150, zone: 2, heldSince: fixedNow)

    /// Unlike the sibling suite's `.constant` generator, this one is advanceable:
    /// both windows under test are expiries, and an expiry can only be observed by
    /// moving the clock the reducer reads. Storage is quarantined per store for the
    /// same reason it is there — the zone derives from the shared `RiderProfile`.
    private func makeStore(
        now: LockIsolated<Date>,
        _ state: @autoclosure () -> HeartRateFeature.State
            = HeartRateFeature.State(isHRPaired: true, isRecording: true)
    ) -> TestStoreOf<HeartRateFeature> {
        let storage = FileStorage.inMemory
        return withDependencies {
            $0.defaultFileStorage = storage
        } operation: {
            @Shared(.riderProfile) var stored
            $stored.withLock { $0 = RiderProfile() }
            return TestStore(initialState: state()) {
                HeartRateFeature()
            } withDependencies: {
                $0.bleHRClient = .testValue
                $0.healthKitClient = .testValue
                $0.date = DateGenerator { now.value }
                $0.defaultFileStorage = storage
            }
        }
    }

    // MARK: Hold window


    @Test("A single contact-loss zero leaves the hero number unchanged")
    func singleZeroDoesNotBlankTheDisplay() async {
        let now = LockIsolated(Self.fixedNow)
        let store = makeStore(now: now)

        await store.send(.heartRateUpdated(150)) {
            $0.heartRateBPM = 150
            $0.heartRateProvenance = .bleHR
            $0.hrZone = 2
            $0.hrSampleCount = 1
            $0.hrSampleSum = 150
            $0.maxHeartRateBPM = 150
            $0.heldHR = Self.heldAt150
            $0.hrSamples.append(HeartRateSample(time: Self.fixedNow, bpm: 150))
        }
        // The live reading is gone — nothing may be recorded for this second — but the
        // held one carries the display, which is the whole point of the window.
        await store.send(.heartRateUpdated(0)) {
            $0.heartRateBPM = 0
            $0.heartRateProvenance = .none
            $0.hrZone = 0
        }
        #expect(store.state.displayHeartRateBPM == 150)
        #expect(store.state.displayHRZone == 2)
    }

    @Test("A zero-run inside the hold window survives a tick")
    func holdSurvivesWithinTheWindow() async {
        let now = LockIsolated(Self.fixedNow)
        let store = makeStore(now: now)
        store.exhaustivity = .off

        await store.send(.heartRateUpdated(150))
        await store.send(.heartRateUpdated(0))
        now.setValue(Self.fixedNow + HeartRateFeature.hrHoldWindow - 1)
        await store.send(.tick)

        #expect(store.state.heldHR == Self.heldAt150)
        #expect(store.state.displayHeartRateBPM == 150)
    }

    @Test("A zero-run past the hold window falls to no reading")
    func holdExpiresPastTheWindow() async {
        let now = LockIsolated(Self.fixedNow)
        let store = makeStore(now: now)
        store.exhaustivity = .off

        await store.send(.heartRateUpdated(150))
        await store.send(.heartRateUpdated(0))
        now.setValue(Self.fixedNow + HeartRateFeature.hrHoldWindow)
        await store.send(.tick)

        #expect(store.state.heldHR == nil)
        #expect(store.state.displayHeartRateBPM == 0)
        #expect(store.state.displayHRZone == 0)
        // Still a connected strap, so the widget shows "—" rather than "No HR Source".
        #expect(store.state.hrSource == .bleStrap)
    }

    @Test("A disconnect blanks immediately rather than riding out the hold")
    func disconnectClearsTheHold() async {
        let now = LockIsolated(Self.fixedNow)
        let store = makeStore(now: now)
        store.exhaustivity = .off

        await store.send(.heartRateUpdated(150))
        #expect(store.state.heldHR == Self.heldAt150)
        // The hold exists for a strap that is still there and momentarily not reading.
        // A disconnect is not that, and holding through one would be a lie about a
        // sensor that has left.
        await store.send(.hrPairingChanged(false))

        #expect(store.state.heldHR == nil)
        #expect(store.state.displayHeartRateBPM == 0)
        #expect(store.state.hrSource == .none)
    }

    // MARK: Post-connect warm-up

    @Test("The reconnect ramp reaches neither the display nor the ride average")
    func warmUpDiscardsTheReconnectRamp() async {
        let now = LockIsolated(Self.fixedNow)
        let store = makeStore(now: now, HeartRateFeature.State(isRecording: true))
        store.exhaustivity = .off

        await store.send(.hrPairingChanged(true))
        #expect(store.state.hrWarmUpEndsAt == Self.fixedNow + HeartRateFeature.hrWarmUpWindow)

        // The strap's own words after the 2026-09-08 reconnect, one per second. `41`
        // while climbing at 17 kph is its averaging window refilling, not the rider.
        for (offset, bpm) in [41, 70, 67, 77, 85, 85, 98, 113].enumerated() {
            now.setValue(Self.fixedNow + Double(offset + 1))
            await store.send(.heartRateUpdated(bpm))
        }
        #expect(store.state.hrSampleCount == 0)
        #expect(store.state.hrSampleSum == 0)
        #expect(store.state.maxHeartRateBPM == 0)
        #expect(store.state.displayHeartRateBPM == 0)

        // Past the window the strap is trusted again, on the very next packet.
        now.setValue(Self.fixedNow + HeartRateFeature.hrWarmUpWindow)
        await store.send(.heartRateUpdated(135))
        #expect(store.state.hrWarmUpEndsAt == nil)
        #expect(store.state.heartRateBPM == 135)
        #expect(store.state.hrSampleCount == 1)
        #expect(store.state.maxHeartRateBPM == 135)
    }

    @Test("A ride whose strap paired before recording began is not warmed up mid-ride")
    func warmUpDoesNotPenaliseANormalRideStart() async {
        let now = LockIsolated(Self.fixedNow)
        // Pairing completes during the start sheet — on 2026-09-08, 14 s before the
        // first track point. `State(isHRPaired: true, isRecording: true)` is that
        // ride: already paired, no warm-up deadline outstanding.
        let store = makeStore(now: now)
        store.exhaustivity = .off

        await store.send(.heartRateUpdated(150))
        #expect(store.state.heartRateBPM == 150)
        #expect(store.state.hrSampleCount == 1)
    }

    // MARK: HealthKit covering a silent strap (#161 extended)

    @Test("A paired but silent strap is covered by HealthKit once the hold expires")
    func healthKitCoversASilentStrap() async {
        let now = LockIsolated(Self.fixedNow)
        let store = makeStore(now: now)
        store.exhaustivity = .off

        await store.send(.heartRateUpdated(150))
        await store.send(.healthKitHeartRateUpdated(72))
        await store.send(.heartRateUpdated(0))
        // Inside the hold the strap's own 1-second-old reading still beats a HealthKit
        // sample that may be minutes old, so nothing is promoted yet.
        #expect(store.state.displayHeartRateBPM == 150)

        now.setValue(Self.fixedNow + HeartRateFeature.hrHoldWindow)
        await store.send(.tick)

        // (72 − 60) / 130 = 0.092 → zone 1.
        #expect(store.state.displayHeartRateBPM == 72)
        #expect(store.state.displayHRZone == 1)
        #expect(store.state.heartRateProvenance == .appleWatch)
        // The rider is still wearing a connected strap; telling them to pair one would
        // be wrong, so `hrSource` — which reports connectivity — does not move.
        #expect(store.state.hrSource == .bleStrap)
    }

    @Test("A HealthKit cover is not re-counted into the average once per second")
    func healthKitCoverIsCountedOnce() async {
        let now = LockIsolated(Self.fixedNow)
        let store = makeStore(now: now)
        store.exhaustivity = .off

        await store.send(.healthKitHeartRateUpdated(72))
        await store.send(.heartRateUpdated(0))
        now.setValue(Self.fixedNow + HeartRateFeature.hrHoldWindow)
        await store.send(.tick)
        #expect(store.state.hrSampleCount == 1)

        // The strap keeps sending its zeros at 1 Hz while the cover stands. Each one
        // must leave the cover alone: knocking it down and re-promoting would count the
        // same single sample into the ride average once every second.
        for offset in 1...5 {
            now.setValue(Self.fixedNow + HeartRateFeature.hrHoldWindow + Double(offset))
            await store.send(.heartRateUpdated(0))
            await store.send(.tick)
        }
        #expect(store.state.hrSampleCount == 1)
        #expect(store.state.hrSampleSum == 72)
        #expect(store.state.displayHeartRateBPM == 72)
    }

    @Test("A cover that goes stale clears, rather than sitting on screen as current")
    func staleCoverClears() async {
        let now = LockIsolated(Self.fixedNow)
        let store = makeStore(now: now)
        store.exhaustivity = .off

        await store.send(.healthKitHeartRateUpdated(72))
        await store.send(.heartRateUpdated(0))
        now.setValue(Self.fixedNow + HeartRateFeature.hrHoldWindow)
        await store.send(.tick)
        #expect(store.state.displayHeartRateBPM == 72)

        now.setValue(Self.fixedNow + HeartRateFeature.healthKitHRStalenessWindow)
        await store.send(.tick)

        #expect(store.state.healthKitHRSample == nil)
        #expect(store.state.displayHeartRateBPM == 0)
        #expect(store.state.heartRateProvenance == .none)
    }
}
