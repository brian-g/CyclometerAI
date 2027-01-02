import ComposableArchitecture
import Foundation
import SwiftData
import UIKit
import os

// Stream live: Console.app / Xcode console, filter subsystem "xyz.acmeapps.ride".
private let logger = Logger.cyclometer(.persistence)

extension PersistenceClient {
    /// `fetchRides`, reduced to the rider-facing `PersistenceFailure` — mirrors `loadRoutes`
    /// (`RouteLibrary.swift`). No log here: `RidePersistenceActor.fetchRides()` already logs
    /// the failure before rethrowing, and a second line under the same category would read
    /// as two failures for one root cause. One consumer (this tab), so this lives here
    /// rather than in a shared library file.
    func loadRides() async -> Result<[RideListSummary], PersistenceFailure> {
        do {
            return .success(try await fetchRides())
        } catch {
            return .failure(PersistenceFailure())
        }
    }
}

@Reducer
struct RidesFeature {
    @ObservableState
    struct State: Equatable {
        /// Row distances follow the S12 units picker, the same read-through
        /// `RoutesFeature.State.unitSystem` does.
        @Shared(.appPreferences) var preferences

        var rides: [RideListSummary] = []

        /// Where the list's date groups begin (#813), as of the last read, return to the app or
        /// midnight. Nil until the first read.
        var periods: RideListPeriods?

        /// `rides` under their date headers. Derived, so deleting a group's last ride drops its header.
        var sections: [RideListSection] { periods?.sections(of: rides) ?? [] }

        /// False until the first read comes back — same reason as
        /// `RoutesFeature.State.hasLoaded`: without it, the empty state briefly claims
        /// "No Rides Yet" on every launch before `.task`'s first read lands.
        var hasLoaded = false

        /// Thumbnails of the rows that have been on screen, by ride id. Absent until a row
        /// first appears, so a long history never reads images nobody scrolled to.
        var thumbnails: [UUID: MapThumbnail] = [:]

        /// Rides removed optimistically whose delete hasn't finished. It can wait behind a workout
        /// backfill (#452), and a read that lands meanwhile still has the row, so reads skip them.
        var deletingRideIds: Set<UUID> = []

        /// The ride open in the detail column (#747): S15, picked from a row or by Open Ride. The
        /// root of that column's stack, beside the list on a wide display and pushed over it on a
        /// narrow one. Nil shows the column's placeholder.
        @Presents var detail: RideDetailFeature.State?

        /// What `detail`'s cross-links push over it: S20 from S15's Route row (#426), and S15 again
        /// from that S20's Previous Rides — the same shape as `RoutesFeature.path`.
        var path = StackState<RideRoutePath.State>()

        /// The row the detail column shows, for the list's selection.
        var selectedRideID: UUID? { detail?.summary.id }

        /// See `AppFeature.State.closeTabPresentations()` (#691).
        var hasUnfinishedPresentation: Bool {
            (detail?.hasUnfinishedPresentation ?? false) || path.hasUnfinishedPresentation
        }
        /// See `AppFeature.State.hasBusyTabPaywall`.
        var hasBusyPaywall: Bool {
            (paywall?.isBusy ?? (syncAwaitingUnlock != nil)) || (detail?.hasBusyPaywall ?? false) || path.hasBusyPaywall
        }
        mutating func closePresentations() {
            paywall = nil
            syncAwaitingUnlock = nil
            detail?.closePresentations()
            path.closePresentations()
        }

        /// Back to the list alone (#747): no ride in the detail column, nothing pushed over it.
        mutating func showList() {
            detail = nil
            path.removeAll()
        }

        /// The trial ended (#667): Strava's routes close, as their tab hides. Not under an Edit sheet
        /// holding changes, which closing would drop unasked (#691).
        mutating func closeStravaRoutes() {
            guard !hasUnfinishedPresentation else { return }
            path.closeStravaRoutes()
        }

        /// Shows `ride` in the detail column, over nothing (#747): a row, or Open Ride. Not over
        /// S15's Edit holding changes, which replacing would drop unasked (#691): Open Ride pushes
        /// the ride beneath that sheet instead, unless it's the screen on top already.
        mutating func open(_ ride: RideListSummary) {
            guard !hasUnfinishedPresentation else {
                let top = path.isEmpty ? detail?.summary.id : path.last?.rideID
                if top != ride.id { path.append(.ride(RideDetailFeature.State(summary: ride))) }
                return
            }
            path.removeAll()
            guard detail?.summary.id != ride.id else { return }
            detail = RideDetailFeature.State(summary: ride)
        }

        /// The ride is gone (#747): with the list beside it, a swipe can delete the ride the
        /// detail column shows. Every screen of it closes, and whatever was pushed over one.
        mutating func closeScreens(ofRide id: UUID) {
            if detail?.summary.id == id {
                showList()
            } else if let index = path.firstIndex(where: { $0.rideID == id }) {
                path.removeSubrange(index...)
            }
        }

        /// Which store failed to open at launch (#206). The list is replaced when history did,
        /// and led by a notice when only tracks did.
        @SharedReader(.persistentStoreStatus) var storeStatus

        /// Strava records written since launch (#632), laid over the statuses the list read, so
        /// a row's Sync swipe follows an upload.
        @SharedReader(.liveStravaSyncRecords) var liveSyncRecords

        /// While Free, a row's Sync swipe opens the paywall instead of sending the ride (#667).
        @SharedReader(.entitlement) var entitlement
        @Presents var paywall: PaywallFeature.State?
        /// The ride whose Sync swipe opened the paywall, sent once an unlock has closed it (#814).
        /// Kept until `accessResolved`, so the app's own alerts wait for it.
        var syncAwaitingUnlock: UUID?

        /// The App Store's price for the trial banner, nil until it answers.
        var trialBannerPrice: String?
        /// The trial's last days, when the banner counts them down (Monetization.md §3): 19 to 28.
        static let trialBannerDays = 1...10
        /// The days the trial banner counts, or nil when it isn't shown (#789).
        var trialBannerDaysLeft: Int? {
            guard case .trial(let daysRemaining) = entitlement, Self.trialBannerDays.contains(daysRemaining),
                  !preferences.hasDismissedTrialBanner else { return nil }
            return daysRemaining
        }

        var unitSystem: UnitSystem { preferences.preferredUnit }

        /// Whether a row offers the Sync swipe (#632, UX §S14): a failed upload, or a ride never
        /// sent while Strava is connected, as S15's Synced To row offers it. Not one on its way or
        /// on Strava: a second upload would be a second activity.
        func offersSync(_ ride: RideListSummary) -> Bool {
            switch liveSyncRecords.status(for: ride.id, stored: ride.stravaSyncStatus) {
            case .failed: true
            case nil: preferences.stravaAccount != nil
            case .pending, .uploading, .processing, .synced: false
            }
        }
    }

    enum Action: Equatable {
        case task
        case reloadRides
        /// The app is in front again, maybe on a new day: the date groups follow (#813).
        case appBecameActive
        /// Midnight passed with the list open: the date groups follow, as the rows' dates do (#291).
        case dayChanged
        case ridesResponse(Result<[RideListSummary], PersistenceFailure>)
        /// A Finish's ride has been finalized (#725), from `AppFeature`'s ride-end save: it is
        /// in the list now, and owed its map thumbnail.
        case rideFinalized(UUID)
        /// Finds the indoor rides (#831), then renders the map thumbnail of every finished ride
        /// without one (#177), once a Finish's ride is finalized. `AppFeature` runs the same backfill at launch.
        case captureMapThumbnails
        /// A capture stored at least one image; sent here and by `AppFeature`'s launch
        /// backfill.
        case mapThumbnailsCaptured
        case rowAppeared(UUID)
        /// The list's selection (#747): a row tapped, or nil as the rider goes back to the list.
        case selectionChanged(UUID?)
        /// Open Ride (#529), from `AppFeature`: an action rather than a write to `detail`, so the
        /// `.ifLet` here sees the S15 it replaces and cancels that screen's reads (#747).
        case open(RideListSummary)
        case detail(PresentationAction<RideDetailFeature.Action>)
        case thumbnailLoaded(UUID, MapThumbnailImages?)
        case deleteRecordedRide(UUID)
        /// The delete is over, whether it succeeded or not. Sent before `deleteFailed`.
        case deleteFinished(UUID)
        case deleteFailed
        case resetStoreButtonTapped
        case path(StackActionOf<RideRoutePath>)
        /// The row's Sync swipe (#632).
        case syncSwiped(UUID)
        case paywall(PresentationAction<PaywallFeature.Action>)
        case paywallClosed
        /// The trial banner is on screen (#789): only then is its price asked for.
        case trialBannerAppeared
        case trialBannerPriceLoaded(String?)
        case trialBannerTapped
        case trialBannerDismissed
        case accessResolved(hasFullAccess: Bool)
        case delegate(Delegate)

        @CasePathable
        enum Delegate: Equatable {
            /// "Use Route" from an S20 opened on this tab's stack (#426), on its way to
            /// `AppFeature` — `RoutesFeature`'s delegate of the same name.
            case useRoute(RouteReference)
            /// Send the ride to Strava (#632), from a row's Sync swipe or S15's Synced To row:
            /// `AppFeature` queues it.
            case uploadToStrava(rideId: UUID)
            /// A ride waits on Strava being reconnected, from S15's Synced To row.
            case reconnectStrava
            /// Write the ride's workout to Apple Health, from S15's Synced To row (#632).
            case addToAppleHealth(rideId: UUID)
            /// The rider asked to reset a store that failed to open (#206). `AppFeature`
            /// confirms and runs it, since it knows whether a ride is writing to it.
            case resetHistoryRequested
        }
    }

    @Dependency(\.persistenceClient) var persistenceClient
    @Dependency(\.entitlements) var entitlements
    @Dependency(\.date.now) var now
    @Dependency(\.calendar) var calendar

    private enum CancelID { case reload, capture }

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .task:
                return .send(.reloadRides)

            case .reloadRides:
                return .run { send in
                    await send(.ridesResponse(await persistenceClient.loadRides()))
                }
                .cancellable(id: CancelID.reload, cancelInFlight: true)

            case .ridesResponse(.success(let rides)):
                state.hasLoaded = true
                let deleting = state.deletingRideIds
                state.rides = rides.filter { !deleting.contains($0.id) }
                state.periods = RideListPeriods(now: now, calendar: calendar)
                return .none

            case .appBecameActive, .dayChanged:
                // Before the first read there is nothing to group, and that read sets it.
                guard state.periods != nil else { return .none }
                state.periods = RideListPeriods(now: now, calendar: calendar)
                return .none

            case .ridesResponse(.failure):
                state.hasLoaded = true
                return .none

            // The reload under `CancelID.reload`, so a delete stops a late read resurrecting its
            // row. The capture under its own, so a delete or a reload in the seconds after a
            // Finish doesn't cancel it (#248).
            case .rideFinalized:
                return .merge(.send(.reloadRides), .send(.captureMapThumbnails))

            // A second Finish's capture replaces the first's: each run re-reads the whole
            // list of rides missing an image, so the newer covers everything the older
            // would have. Overlap with `AppFeature`'s launch backfill is `backfill`'s own
            // to prevent — it runs one at a time (#248 review).
            case .captureMapThumbnails:
                return .run { send in
                    // First, as it needs no network: an indoor ride's row shows an icon, not its map (#831).
                    if await IndoorRide.backfill() > 0 {
                        await send(.reloadRides)
                    }
                    if await RideMapThumbnail.backfill() > 0 {
                        await send(.mapThumbnailsCaptured)
                    }
                }
                .cancellable(id: CancelID.capture, cancelInFlight: true)

            // Rows on screen with no image take another look. The list itself is unchanged,
            // so it isn't reloaded; rows not yet shown read theirs when they appear.
            case .mapThumbnailsCaptured:
                let missing = state.thumbnails.filter { $0.value == .missing }.map(\.key)
                for id in missing { state.thumbnails[id] = .loading }
                return .merge(missing.map(loadThumbnail))

            case .rowAppeared(let id):
                // An indoor ride's row has no map to load (#831).
                guard state.thumbnails[id] == nil,
                      state.rides.first(where: { $0.id == id })?.isIndoor != true else { return .none }
                state.thumbnails[id] = .loading
                return loadThumbnail(id)

            case .thumbnailLoaded(let id, let images):
                // The ride may have been deleted while its image was read.
                guard state.thumbnails[id] != nil else { return .none }
                state.thumbnails[id] = images.map(MapThumbnail.loaded) ?? .missing
                return .none

            // Optimistic, mirroring `RoutesFeature.deleteButtonTapped`: a swiped row that
            // lingers while SwiftData saves reads as a gesture that didn't take. Cancels
            // any in-flight reload first — one of those landing after
            // this optimistic removal would otherwise resurrect the row it just dropped.
            case .deleteRecordedRide(let id):
                state.rides.removeAll { $0.id == id }
                state.closeScreens(ofRide: id)
                state.thumbnails[id] = nil
                state.deletingRideIds.insert(id)
                return .merge(
                    .cancel(id: CancelID.reload),
                    .run { send in
                        do {
                            // Its Health workout goes with it (#452).
                            try await RideHealthWorkout.deleteRide(id)
                            await send(.deleteFinished(id))
                        } catch {
                            logger.error("deleteRide failed: \(error.localizedDescription, privacy: .public)")
                            await send(.deleteFinished(id))
                            await send(.deleteFailed)
                        }
                    }
                )

            case .deleteFinished(let id):
                state.deletingRideIds.remove(id)
                return .none

            // No alert in this screen's design (unchanged from #261) — resync from the
            // store, which is the authority on what survived the failed write.
            case .deleteFailed:
                return .send(.reloadRides)

            case .resetStoreButtonTapped:
                return .send(.delegate(.resetHistoryRequested))

            case .selectionChanged(let id):
                guard let id else {
                    state.showList()
                    return .none
                }
                guard let ride = state.rides.first(where: { $0.id == id }) else { return .none }
                state.open(ride)
                return .none

            case .open(let ride):
                state.open(ride)
                return .none

            case .path(.element(id: _, action: .route(.delegate(.useRoute(let route))))):
                return .send(.delegate(.useRoute(route)))

            // S14 lists the ride under its title. Any other S15 or S20 of the ride on the stack
            // reads the new title back when it next appears (#538).
            case .path(.element(id: _, action: .ride(.delegate(.rideEdited)))),
                 .detail(.presented(.delegate(.rideEdited))):
                return .send(.reloadRides)

            case .syncSwiped(let id):
                guard let ride = state.rides.first(where: { $0.id == id }), state.offersSync(ride) else { return .none }
                guard state.entitlement.hasFullAccess else {
                    state.syncAwaitingUnlock = id
                    state.paywall = PaywallFeature.State(feature: .services)
                    return .none
                }
                return .send(.delegate(.uploadToStrava(rideId: id)))

            case .trialBannerAppeared:
                return .run { [entitlements] send in
                    await send(.trialBannerPriceLoaded(try? await entitlements.displayPrice()))
                }

            case .trialBannerPriceLoaded(let price):
                state.trialBannerPrice = price
                return .none

            case .trialBannerTapped:
                state.syncAwaitingUnlock = nil
                state.paywall = PaywallFeature.State(feature: nil)
                return .none

            case .trialBannerDismissed:
                state.$preferences.withLock { $0.hasDismissedTrialBanner = true }
                return .none

            case .paywallClosed:
                guard state.syncAwaitingUnlock != nil else { return .none }
                // Asked, not read from `entitlement`: the unlock can close the paywall before that updates.
                return .run { [entitlements] send in
                    await send(.accessResolved(hasFullAccess: await entitlements.state().hasFullAccess))
                }

            case .accessResolved(let hasFullAccess):
                // Opened again before the answer came: this close's answer waits for that one's.
                guard state.paywall == nil, let id = state.syncAwaitingUnlock else { return .none }
                state.syncAwaitingUnlock = nil
                guard hasFullAccess, let ride = state.rides.first(where: { $0.id == id }), state.offersSync(ride)
                else { return .none }
                return .send(.delegate(.uploadToStrava(rideId: id)))

            case .path(.element(id: _, action: .ride(.delegate(.uploadToStrava(let id))))),
                 .detail(.presented(.delegate(.uploadToStrava(let id)))):
                return .send(.delegate(.uploadToStrava(rideId: id)))

            case .path(.element(id: _, action: .ride(.delegate(.reconnectStrava)))),
                 .detail(.presented(.delegate(.reconnectStrava))):
                return .send(.delegate(.reconnectStrava))

            case .path(.element(id: _, action: .ride(.delegate(.addToAppleHealth(let id))))),
                 .detail(.presented(.delegate(.addToAppleHealth(let id)))):
                return .send(.delegate(.addToAppleHealth(rideId: id)))

            case .path, .detail, .paywall, .delegate:
                return .none
            }
        }
        .ifLet(\.$detail, action: \.detail) { RideDetailFeature() }
        .ifLet(\.$paywall, action: \.paywall) { PaywallFeature() }
        .forEach(\.path, action: \.path)
    }

    /// Reads one ride's stored image and decodes both appearances off the main thread. A
    /// failed read shows as missing; it's logged inside `RidePersistenceActor`.
    private func loadThumbnail(_ id: UUID) -> Effect<Action> {
        .run { [persistenceClient] send in
            guard let data = try? await persistenceClient.fetchRideMapThumbnail(id) else {
                await send(.thumbnailLoaded(id, nil))
                return
            }
            await send(.thumbnailLoaded(id, await MapThumbnailImages.decode(data)))
        }
    }
}
