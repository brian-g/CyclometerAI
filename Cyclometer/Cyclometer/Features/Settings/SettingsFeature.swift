import ComposableArchitecture
import UIKit
import os

// Stream live: Console.app / Xcode console, filter subsystem "xyz.acmeapps.ride".
private let logger = Logger.cyclometer(.accounts)

/// What the wheel-size picker is showing: one of the PRD §8.9 presets, or a
/// manually entered circumference.
enum WheelSelection: Hashable, Sendable {
    case preset(WheelPreset)
    case custom
}

@Reducer
struct SettingsFeature {
    @Dependency(\.bleCSCClient) var bleCSCClient
    @Dependency(\.healthKitClient) var healthKitClient
    @Dependency(\.liveActivityClient) var liveActivityClient
    @Dependency(\.openURL) var openURL
    @Dependency(\.date) var date
    @Dependency(\.screenClient) var screenClient
    @Dependency(\.stravaAuth) var stravaAuth
    @Dependency(\.persistenceClient) var persistenceClient
    @Dependency(\.entitlements) var entitlements

    private enum CancelID { case dimPreview }

    /// One row of the HR Zones page's table (#714) — what `SettingsView` reads to build it.
    /// Rows 1-4 carry a working `Stepper` on that row's upper boundary; row 5 (Anaerobic) is
    /// display-only, so `isSteppable` is false only for it.
    struct HRZoneRow: Identifiable, Equatable {
        let zone: HeartRateZone
        var id: Int { zone.rawValue }
        let displayName: String
        let range: ClosedRange<Int>
        let isSteppable: Bool

        var rangeText: String { "\(range.lowerBound)-\(range.upperBound) bpm" }
    }

    /// One row of the Cadence Zones page's table (#79, #714), shaped like `HRZoneRow`: rows 1-4
    /// step the row's upper boundary, and row 5 (Sprint) is display-only.
    struct CadenceZoneRow: Identifiable, Equatable {
        let zone: CadenceZone
        var id: Int { zone.rawValue }
        let displayName: String
        let rangeText: String
        let isSteppable: Bool
    }

    @ObservableState
    struct State: Equatable {
        @Shared(.appPreferences) var preferences
        @Shared(.riderProfile) var riderProfile
        /// S11 subset, pushed from the Sensors row. Non-optional like AppFeature's
        /// tab children — its effects only run while the screen's `.task` is alive.
        var deviceManagement = DeviceManagementFeature.State()
        /// Settings' navigation stack: S12.1, pushed from the Accounts row (#629). Reducer state, so
        /// Disconnect can pop it.
        var path = StackState<Path.State>()
        /// The trial and the unlock, kept current by `AppFeature` (Monetization.md §7).
        var entitlement: EntitlementState = .trial(daysRemaining: TrialClock.length)
        /// Rides finished while Free that wait to be added to Apple Health (#793). Read on
        /// appearance, and set by `AppFeature` when it offers or adds them.
        var deferredHealthRideCount = 0
        /// The row that adds them, once the app has full access: while Free it could add nothing.
        var showsAddDeferredRides: Bool { entitlement.hasFullAccess && deferredHealthRideCount > 0 }
        /// Unlock Acme Ride, until it is (#789): in the trial, and while Free, where it keeps Restore
        /// Purchase in reach.
        var showsUnlockRow: Bool { entitlement != .unlocked }
        /// Settings → Debug (Monetization.md §7). Debug builds only; a snapshot turns it off, so
        /// a reference never shows what a rider never sees.
        var isDebugMenuShown = Self.isDebugBuild
        /// Unlock Acme Ride's (#789), or Settings → Debug → Show Paywall's (#788).
        @Presents var paywall: PaywallFeature.State?

        static var isDebugBuild: Bool {
            #if DEBUG
            true
            #else
            false
            #endif
        }

        /// A sensor prompt is up (#691). A presentation from outside the tab waits rather than close
        /// it: cancelling is what releases a sensor part-way through pairing, and that runs only
        /// from the prompt's own `.dismiss`.
        var hasUnfinishedPresentation: Bool {
            deviceManagement.roleDialog != nil || deviceManagement.collisionAlert != nil
        }

        /// See `AppFeature.State.hasBusyTabPaywall`.
        var hasBusyPaywall: Bool {
            (deviceManagement.paywall?.isBusy ?? (deviceManagement.radarAwaitingUnlock != nil))
                || (paywall?.isBusy ?? false)
                || path.contains { $0.hasBusyPaywall }
        }

        /// Closes S12.1's alert and paywall, and S11's and this screen's paywalls, so a presentation from
        /// outside the tab can show (#691). The sensor prompts are `hasUnfinishedPresentation`'s, and stay.
        /// S11's takes its Pair tap with it: finished under the new presentation, its prompt couldn't show.
        mutating func closePresentations() {
            for id in path.ids { path[id: id]?.closePresentations() }
            deviceManagement.paywall = nil
            deviceManagement.radarAwaitingUnlock = nil
            paywall = nil
        }

        /// In-progress manual entry. `nil` means the rider is not editing, so the
        /// field shows the persisted value — which is why no lifecycle action is
        /// needed to seed it, and why reverting a bad entry is just clearing this.
        var customCircumferenceDraft: String? = nil
        /// Only matters when the stored circumference happens to equal a preset —
        /// it keeps the custom field on screen while the rider is typing.
        var userChoseCustom: Bool = false
        /// In-progress manual HR override entry (#162). Same shape as
        /// `customCircumferenceDraft`, but an invalid commit leaves the draft (and
        /// its live validation error) in place rather than reverting it — the
        /// wheel-circumference field silently drops a bad entry, which is exactly
        /// what this issue's AC rules out for HR ("rejected... not silently
        /// clamped or dropped").
        var restingOverrideDraft: String? = nil
        var maxOverrideDraft: String? = nil
        /// HealthKit-resolved terms fetched once on screen appearance (#160), threaded
        /// into `hrZoneRows` and the boundary stepper instead of the defaulted `nil`.
        var healthRestingBPM: Int? = nil
        var healthMaxBPM: Int? = nil
        /// Health's preferred zones as ceilings (#238), the middle term of every zone boundary.
        var healthZoneCeilingsBPM: [Int]? = nil
        /// The system's setting for this app's Live Activities (#313). Read on appearance and
        /// whenever the app comes forward, since the rider changes it in iOS Settings. Starts
        /// true so the explainer doesn't flash before the first read.
        var isSystemLiveActivityEnabled = true
        /// The rider's own backlight level while the Auto-dim slider is being dragged (#471),
        /// captured when the drag starts and given back when it ends. Non-nil means the
        /// backlight is showing the dim.
        var dimPreviewRestoreBrightness: Double? = nil

        /// Read through to storage rather than mirrored in feature state: both have
        /// to survive a relaunch, and `preferredUnit` also has to agree with whatever
        /// `ActiveRideFeature` eventually reads (#8). `isAutoDimEnabled` is read by
        /// `AppFeature`, which runs the dim countdown, off the same document (#110), as is
        /// `autoDimBrightness` (#471).
        var preferredUnit: UnitSystem { preferences.preferredUnit }
        var isAutoPauseEnabled: Bool { preferences.isAutoPauseEnabled }
        /// Read by `ActiveRideFeature` on every speed reading (#267).
        var isResumeWhenMovingEnabled: Bool { preferences.isResumeWhenMovingEnabled }
        var isAutoDimEnabled: Bool { preferences.isAutoDimEnabled }
        var autoDimBrightness: Double { preferences.autoDimBrightness }
        /// Read by S10 when it names a ride (#283).
        var isPlaceNameLookupEnabled: Bool { preferences.isPlaceNameLookupEnabled }
        /// Read by `LiveActivityFeature` (#313).
        var isLiveActivityEnabled: Bool { preferences.isLiveActivityEnabled }

        /// S12.1 for the Accounts row to push.
        var stravaAccount: Path.State { .stravaAccount(AccountsFeature.State()) }

        /// Strava refused a refresh or the Keychain item is missing: the Accounts row reads
        /// "Reconnect" (UX §S12).
        var stravaNeedsReconnect: Bool {
            preferences.connectedServices.first { $0.serviceType == .strava }?.isDisconnected ?? false
        }

        /// Deduped by peripheral (`AppPreferences.pairedRoles`), so a combo
        /// speed+cadence sensor counts once rather than twice.
        var pairedSensorCount: Int { preferences.pairedRoles.count }

        /// The S12 HR Zones table, derived from `riderProfile` via Karvonen (#103).
        var hrZoneRows: [HRZoneRow] {
            HeartRateZone.allCases.map { zone in
                HRZoneRow(
                    zone: zone,
                    displayName: zone.s12DisplayName,
                    range: riderProfile.bounds(for: zone, healthResting: healthRestingBPM, healthMax: healthMaxBPM,
                                               healthZoneCeilings: healthZoneCeilingsBPM),
                    isSteppable: zone != .zone5
                )
            }
        }

        /// The S12 Cadence Zones table, read straight from the stored boundaries (#79).
        var cadenceZoneRows: [CadenceZoneRow] {
            CadenceZone.allCases.map { zone in
                CadenceZoneRow(
                    zone: zone,
                    displayName: zone.displayName,
                    rangeText: "\(preferences.cadenceZones.rangeText(for: zone)) rpm",
                    isSteppable: zone != .zone5
                )
            }
        }

        /// The numbers under S12's HR Zones bar (#714): each zone's start, then Anaerobic's top.
        var hrZoneScaleBoundaries: [String] {
            let rows = hrZoneRows
            return rows.map { String($0.range.lowerBound) } + rows.suffix(1).map { String($0.range.upperBound) }
        }

        /// How wide each zone is drawn on S12's HR Zones bar (#746): its count of whole bpm.
        var hrZoneScaleWidths: [Double] {
            hrZoneRows.map { Double($0.range.count) }
        }

        /// How wide each zone is drawn on S12's Cadence Zones bar (#746): its count of whole rpm.
        /// Sprint has no top, so it is drawn as wide as Zone 4.
        var cadenceZoneScaleWidths: [Double] {
            let zones = preferences.cadenceZones
            let bounded = CadenceZone.allCases.compactMap { zone in
                zones.upperBound(of: zone).map { Double(max(0, $0 - zones.lowerBound(of: zone) + 1)) }
            }
            return bounded + bounded.suffix(1)
        }

        /// The numbers under S12's Cadence Zones bar (#714): each zone's start. Sprint has no top,
        /// so its start reads "110+", as its row does.
        var cadenceZoneScaleBoundaries: [String] {
            CadenceZone.allCases.map { zone in
                let start = preferences.cadenceZones.lowerBound(of: zone)
                return zone == .zone5 ? "\(start)+" : String(start)
            }
        }

        /// Derived from the stored value, so a manual or auto-calibrated (#70)
        /// circumference still reads as Custom after a relaunch.
        var wheelSelection: WheelSelection {
            if userChoseCustom { return .custom }
            return WheelPreset(rawValue: preferences.wheelCircumferenceMM)
                .map(WheelSelection.preset) ?? .custom
        }

        /// What the manual-entry field shows: the live draft while editing,
        /// otherwise whatever is persisted.
        var customCircumferenceText: String {
            customCircumferenceDraft ?? String(preferences.wheelCircumferenceMM)
        }

        /// True while the rider has typed something that cannot be committed.
        var isCustomCircumferenceInvalid: Bool {
            guard case .custom = wheelSelection, !customCircumferenceText.isEmpty else { return false }
            guard let mm = Int(customCircumferenceText) else { return true }
            return !WheelPreset.validRange.contains(mm)
        }

        // MARK: - Resting/max HR overrides (#162)

        /// The live draft while editing, otherwise whatever override is on file —
        /// empty when there is none, so the field falls through to its placeholder.
        var restingOverrideText: String {
            restingOverrideDraft ?? riderProfile.restingOverrideBPM.map(String.init) ?? ""
        }

        /// What the field hints at when no override is set: the resolved
        /// Health-sourced-or-default value, so clearing an override visibly reverts
        /// to this rather than to an empty field.
        var restingOverridePlaceholder: String {
            String(riderProfile.resolvedRestingBPM(healthResting: healthRestingBPM))
        }

        /// Computed live off the draft — not just at commit — so the field's error
        /// text tracks every keystroke the way `isCustomCircumferenceInvalid` does.
        var restingOverrideValidationError: RiderProfile.ValidationError? {
            guard let draft = restingOverrideDraft, !draft.isEmpty else { return nil }
            guard let bpm = Int(draft) else { return .restingOutOfRange }
            do {
                _ = try riderProfile.settingRestingOverride(bpm, healthMax: healthMaxBPM)
                return nil
            } catch {
                return error
            }
        }

        var maxOverrideText: String {
            maxOverrideDraft ?? riderProfile.maxOverrideBPM.map(String.init) ?? ""
        }

        var maxOverridePlaceholder: String {
            String(riderProfile.resolvedMaxBPM(healthMax: healthMaxBPM))
        }

        var maxOverrideValidationError: RiderProfile.ValidationError? {
            guard let draft = maxOverrideDraft, !draft.isEmpty else { return nil }
            guard let bpm = Int(draft) else { return .maxOutOfRange }
            do {
                _ = try riderProfile.settingMaxOverride(bpm, healthResting: healthRestingBPM)
                return nil
            } catch {
                return error
            }
        }
    }
    enum Action: Equatable {
        case task
        case appBecameActive
        case healthProfileFetched(restingBPM: Int?, maxBPM: Int?, zoneCeilingsBPM: [Int]?)
        case deferredHealthRidesCounted(Int)
        case addDeferredRidesTapped
        /// Unlock Acme Ride (#789). In release builds too: on a fresh install it's the only way to
        /// the purchase.
        case unlockRowTapped
        case unitSelected(UnitSystem)
        case wheelSelectionChanged(WheelSelection)
        case customCircumferenceChanged(String)
        case customCircumferenceCommitted
        case autoPauseChanged(Bool)
        case resumeWhenMovingChanged(Bool)
        case autoDimChanged(Bool)
        case autoDimBrightnessChanged(Double)
        /// The Auto-dim slider's drag starting and ending (#471). While it runs, the backlight
        /// shows the dim the slider's level would give.
        case dimPreviewBegan
        case dimPreviewBrightnessCaptured(Double)
        case dimPreviewEnded
        case placeNameLookupChanged(Bool)
        case liveActivityChanged(Bool)
        case liveActivitySettingsTapped
        case hrZoneBoundaryStepped(zone: HeartRateZone, delta: Int)
        case hrZoneResetTapped
        case cadenceZoneBoundaryStepped(zone: CadenceZone, delta: Int)
        case cadenceZoneResetTapped
        case restingOverrideChanged(String)
        case restingOverrideCommitted
        case maxOverrideChanged(String)
        case maxOverrideCommitted
        case deviceManagement(DeviceManagementFeature.Action)
        case path(StackActionOf<Path>)
        /// Settings → Debug: today becomes this trial day, past 28 being expired; nil resets the
        /// trial, so the next ride starts it.
        case debugTrialDaySet(Int?)
        case debugPaywallTapped(GatedFeature)
        case paywall(PresentationAction<PaywallFeature.Action>)
        case delegate(Delegate)

        @CasePathable
        enum Delegate: Equatable {
            /// A ride already running starts or ends its Live Activity to match (#313).
            case liveActivityToggled
            /// S12.1 connected or reconnected Strava: `AppFeature` resumes the upload queue (#630).
            case stravaConnected
            /// Retry on a failed upload in S12.1's Uploads section (#632): `AppFeature` queues it.
            case uploadToStrava(rideId: UUID)
            /// Add N Rides to Apple Health (#793): `AppFeature` adds them as the unlock's alert does.
            case addDeferredRidesToHealth
        }
    }
    var body: some ReducerOf<Self> {
        Scope(state: \.deviceManagement, action: \.deviceManagement) {
            DeviceManagementFeature()
        }

        Reduce { state, action in
            switch action {
            case .task:
                state.isSystemLiveActivityEnabled = liveActivityClient.isEnabled()
                let countDeferredRides: Effect<Action> = .run { [persistenceClient, shown = state.deferredHealthRideCount] send in
                    // A failed read is logged in RidePersistenceActor, and leaves the row as it was.
                    guard let count = try? await persistenceClient.countRidesDeferredHealthWorkout(),
                          count != shown else { return }
                    await send(.deferredHealthRidesCounted(count))
                }
                return .merge(countDeferredRides, .run { [healthKitClient, date] send in
                    async let restingBPM = try? healthKitClient.fetchRestingHeartRate()
                    async let dob = try? healthKitClient.fetchDateOfBirth()
                    async let zoneCeilings = try? healthKitClient.fetchHeartRateZoneCeilings()
                    let maxBPM = RiderProfile.estimatedMaxBPM(fromDateOfBirth: await dob, on: date.now)
                    await send(.healthProfileFetched(restingBPM: await restingBPM, maxBPM: maxBPM, zoneCeilingsBPM: await zoneCeilings))
                })
            case .deferredHealthRidesCounted(let count):
                state.deferredHealthRideCount = count
                return .none
            case .addDeferredRidesTapped:
                guard state.showsAddDeferredRides else { return .none }
                return .send(.delegate(.addDeferredRidesToHealth))
            case .unlockRowTapped:
                guard state.showsUnlockRow else { return .none }
                state.paywall = PaywallFeature.State(feature: nil)
                return .none
            case .appBecameActive:
                state.isSystemLiveActivityEnabled = liveActivityClient.isEnabled()
                return .none
            case .debugTrialDaySet(let day):
                guard state.isDebugMenuShown else { return .none }
                // A new trial shows its banner and day-29 sheet again (#789).
                if day == nil {
                    state.$preferences.withLock {
                        $0.hasDismissedTrialBanner = false
                        $0.hasSeenTrialEnded = false
                    }
                }
                return .run { [entitlements] _ in await entitlements.debugSetTrialDay(day) }
            case .debugPaywallTapped(let feature):
                guard state.isDebugMenuShown else { return .none }
                state.paywall = PaywallFeature.State(feature: feature)
                return .none
            case .healthProfileFetched(let restingBPM, let maxBPM, let zoneCeilingsBPM):
                state.healthRestingBPM = restingBPM
                state.healthMaxBPM = maxBPM
                state.healthZoneCeilingsBPM = zoneCeilingsBPM
                return .none
            case .unitSelected(let unit):
                state.$preferences.withLock { $0.preferredUnit = unit }
                // Spotlight's subtitles carry the units (#529). A refresh, not a rebuild:
                // picking the units already shown leaves the index alone.
                return .run { [persistenceClient] _ in await persistenceClient.refreshSearchIndex() }
            case .wheelSelectionChanged(let selection):
                switch selection {
                case .preset(let preset):
                    state.userChoseCustom = false
                    return apply(preset.circumferenceMM, to: &state)
                case .custom:
                    state.userChoseCustom = true
                    return .none
                }
            case .customCircumferenceChanged(let text):
                state.customCircumferenceDraft = text; return .none
            case .customCircumferenceCommitted:
                guard let mm = Int(state.customCircumferenceText),
                      WheelPreset.validRange.contains(mm)
                else {
                    // Out of bounds or unparseable — dropping the draft falls the
                    // field back to the persisted value.
                    state.customCircumferenceDraft = nil
                    return .none
                }
                // Committing an unchanged value is a no-op: the field commits on
                // every blur, edited or not, and without this each one would push
                // the same circumference again.
                guard mm != state.preferences.wheelCircumferenceMM else { return .none }
                return apply(mm, to: &state)
            case .autoPauseChanged(let isOn):
                state.$preferences.withLock { $0.isAutoPauseEnabled = isOn }
                return .none
            case .resumeWhenMovingChanged(let isOn):
                state.$preferences.withLock { $0.isResumeWhenMovingEnabled = isOn }
                return .none
            case .autoDimChanged(let isOn):
                state.$preferences.withLock { $0.isAutoDimEnabled = isOn }
                return .none
            case .autoDimBrightnessChanged(let level):
                state.$preferences.withLock { $0.autoDimBrightness = level }
                guard let restore = state.dimPreviewRestoreBrightness else { return .none }
                return setPreviewBrightness(state.preferences.dimmedBrightness(from: restore))
            case .dimPreviewBegan:
                // As `AppFeature`'s dim: the read is async, so the preview starts in the next
                // action, and under the preview's ID, so a drag that ends first cancels it.
                return .run { [screenClient] send in
                    await send(.dimPreviewBrightnessCaptured(screenClient.brightness()))
                }
                .cancellable(id: CancelID.dimPreview, cancelInFlight: true)
            case .dimPreviewBrightnessCaptured(let level):
                guard state.dimPreviewRestoreBrightness == nil else { return .none }
                state.dimPreviewRestoreBrightness = level
                return setPreviewBrightness(state.preferences.dimmedBrightness(from: level))
            case .dimPreviewEnded:
                // A no-op when no preview is showing, so leaving the screen or the app can send it
                // regardless. Cancels a read still in flight, so a preview never starts after its drag.
                guard let restore = state.dimPreviewRestoreBrightness else {
                    return .cancel(id: CancelID.dimPreview)
                }
                state.dimPreviewRestoreBrightness = nil
                // The restore itself isn't cancellable: a drag starting straight after would
                // cancel it, then capture the dim as the rider's own level.
                return .merge(
                    .cancel(id: CancelID.dimPreview),
                    .run { [screenClient] _ in await screenClient.setBrightness(restore) }
                )
            case .placeNameLookupChanged(let isOn):
                state.$preferences.withLock { $0.isPlaceNameLookupEnabled = isOn }
                return .none
            case .liveActivityChanged(let isOn):
                // The delegate says it toggled, so an unchanged value doesn't send it.
                guard isOn != state.isLiveActivityEnabled else { return .none }
                state.$preferences.withLock { $0.isLiveActivityEnabled = isOn }
                return .send(.delegate(.liveActivityToggled))
            case .liveActivitySettingsTapped:
                return .run { [openURL] _ in
                    guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                    _ = await openURL(url)
                }
            case .hrZoneBoundaryStepped(let zone, let delta):
                // An out-of-range step is a silent no-op — what makes the Stepper
                // stop naturally at a clamp, with no separate disabled-state to track.
                guard let current = state.riderProfile.resolvedBoundaryBPM(
                    afterZone: zone,
                    healthResting: state.healthRestingBPM,
                    healthMax: state.healthMaxBPM,
                    healthZoneCeilings: state.healthZoneCeilingsBPM
                ), let updated = try? state.riderProfile.settingBoundaryOverride(
                    current + delta,
                    afterZone: zone,
                    healthResting: state.healthRestingBPM,
                    healthMax: state.healthMaxBPM,
                    healthZoneCeilings: state.healthZoneCeilingsBPM
                )
                else { return .none }
                state.$riderProfile.withLock { $0 = updated }
                return .none
            case .hrZoneResetTapped:
                state.$riderProfile.withLock { $0 = $0.resettingHRZones() }
                // A half-typed resting or max would otherwise still fill its field over the
                // Health placeholder the reset is meant to bring back.
                state.restingOverrideDraft = nil
                state.maxOverrideDraft = nil
                return .none
            case .cadenceZoneBoundaryStepped(let zone, let delta):
                // A refused step is a silent no-op, as `hrZoneBoundaryStepped`'s is.
                guard let updated = state.preferences.cadenceZones.stepping(afterZone: zone, by: delta)
                else { return .none }
                state.$preferences.withLock { $0.cadenceZones = updated }
                return .none
            case .cadenceZoneResetTapped:
                state.$preferences.withLock { $0.cadenceZones = .default }
                return .none
            case .restingOverrideChanged(let text):
                state.restingOverrideDraft = text
                return .none
            case .restingOverrideCommitted:
                guard let draft = state.restingOverrideDraft else { return .none }
                guard !draft.isEmpty else {
                    state.$riderProfile.withLock { $0.restingOverrideBPM = nil }
                    state.restingOverrideDraft = nil
                    return .none
                }
                guard let bpm = Int(draft),
                      let updated = try? state.riderProfile.settingRestingOverride(bpm, healthMax: state.healthMaxBPM)
                else { return .none }   // invalid — the draft and its live error stay exactly as typed
                state.$riderProfile.withLock { $0 = updated }
                state.restingOverrideDraft = nil
                return .none
            case .maxOverrideChanged(let text):
                state.maxOverrideDraft = text
                return .none
            case .maxOverrideCommitted:
                guard let draft = state.maxOverrideDraft else { return .none }
                guard !draft.isEmpty else {
                    state.$riderProfile.withLock { $0.maxOverrideBPM = nil }
                    state.maxOverrideDraft = nil
                    return .none
                }
                guard let bpm = Int(draft),
                      let updated = try? state.riderProfile.settingMaxOverride(bpm, healthResting: state.healthRestingBPM)
                else { return .none }
                state.$riderProfile.withLock { $0 = updated }
                state.maxOverrideDraft = nil
                return .none
            case .path(.element(id: _, action: .stravaAccount(.delegate(.connected)))):
                return .send(.delegate(.stravaConnected))
            case let .path(.element(id: _, action: .stravaAccount(.delegate(.uploadToStrava(rideId))))):
                return .send(.delegate(.uploadToStrava(rideId: rideId)))
            case let .path(.element(id: id, action: .stravaAccount(.delegate(.disconnectConfirmed)))):
                // Pops first, and disconnects here rather than in S12.1, whose effects end with it:
                // the revoke is a network call, and the account is gone before it answers.
                state.path.pop(from: id)
                return .run { [stravaAuth] _ in
                    do {
                        try await stravaAuth.disconnect()
                    } catch {
                        // The client runs every step whatever fails, so the record is gone. What
                        // can be left is a Keychain item whose delete failed, or Strava data that
                        // failed to clear.
                        logger.error("Strava disconnect: \(error.localizedDescription, privacy: .public)")
                    }
                }
            case .deviceManagement, .path, .paywall, .delegate:
                return .none
            }
        }
        .forEach(\.path, action: \.path)
        .ifLet(\.$paywall, action: \.paywall) {
            PaywallFeature()
        }
    }

    /// What Settings can push (#629). `Equatable` in extensions below, as TCA asks.
    @Reducer
    enum Path {
        case stravaAccount(AccountsFeature)
    }

    /// Single funnel for every circumference change — persisting and pushing to
    /// the CSC client happen together so the stored value and the value driving
    /// the speed derivation cannot drift apart.
    /// Under the preview's ID with `cancelInFlight`, so an earlier slider tick's write that
    /// hasn't run yet is dropped rather than racing the later one.
    private func setPreviewBrightness(_ level: Double) -> Effect<Action> {
        .run { [screenClient] _ in await screenClient.setBrightness(level) }
            .cancellable(id: CancelID.dimPreview, cancelInFlight: true)
    }

    private func apply(_ mm: Int, to state: inout State) -> Effect<Action> {
        state.$preferences.withLock { $0.wheelCircumferenceMM = mm }
        state.customCircumferenceDraft = nil
        return .run { [bleCSCClient] _ in
            await bleCSCClient.setWheelCircumference(mm)
        }
    }
}

extension SettingsFeature.Path.State: Equatable {}
extension SettingsFeature.Path.Action: Equatable {}

extension SettingsFeature.Path.State {
    /// See `AppFeature.State.hasBusyTabPaywall`.
    var hasBusyPaywall: Bool {
        switch self {
        case .stravaAccount(let account):
            // The dashboard can't open over the sign-in either.
            account.paywall?.isBusy ?? (account.tapAwaitingUnlock != nil || account.isConnecting)
        }
    }

    /// Strava's sign-in is showing: an alert from the root can't show over it (#814).
    var isConnecting: Bool {
        switch self {
        case .stravaAccount(let account): account.isConnecting
        }
    }

    /// Closes what the pushed screen has presented (#691). A switch, so a screen added to the
    /// stack has to say what it closes.
    mutating func closePresentations() {
        switch self {
        case .stravaAccount(var account):
            account.alert = nil
            account.paywall = nil
            account.tapAwaitingUnlock = nil
            self = .stravaAccount(account)
        }
    }
}
