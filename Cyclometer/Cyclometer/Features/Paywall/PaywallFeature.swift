import ComposableArchitecture
import Foundation
import os

// Stream live: Console.app / Xcode console, filter subsystem "xyz.acmeapps.ride".
private let logger = Logger.cyclometer(.purchases)

/// The unlock prompt every locked feature opens (Monetization.md §5, UX.md §S23, #788), and the trial's
/// own surfaces (#789). Its headline is the feature the rider tapped, if any. Purchase and restore go through `EntitlementsClient`; the price
/// comes from the App Store, never from here.
///
/// It closes itself once the app is unlocked, by its own purchase or restore, or by anything else
/// while it's open (Ask to Buy approved, Family Sharing, another device). Parents need no delegate:
/// `AppFeature`'s entitlement subscription already carries the unlock to them.
@Reducer
struct PaywallFeature {
    @ObservableState
    struct State: Equatable {
        /// What the rider tapped, or nil when they asked for the unlock itself (#789): Settings' row,
        /// the Rides banner, the day-29 sheet.
        let feature: GatedFeature?
        var price: Price = .loading
        var inFlight: InFlight?
        /// A purchase waiting on Ask to Buy or Strong Customer Authentication.
        var isAwaitingApproval = false
        @Presents var alert: AlertState<Never>?

        init(feature: GatedFeature?) {
            self.feature = feature
        }

        var canPurchase: Bool {
            guard case .loaded = price else { return false }
            return inFlight == nil
        }

        /// A purchase or restore is running, or its alert is waiting to be read. Auto-end waits for
        /// both: it tries again every second, so it would close the alert as it appeared.
        var isBusy: Bool { inFlight != nil || alert != nil }
    }

    enum Price: Equatable {
        case loading
        case loaded(String)
        /// The App Store couldn't be reached, or doesn't have the product yet.
        case unavailable
    }

    enum InFlight: Equatable {
        case purchase, restore
    }

    enum RestoreOutcome: Equatable {
        case unlocked, nothingFound, cancelled, failed
    }

    enum Action: Equatable {
        case task
        case priceLoaded(String?)
        case retryPriceTapped
        case unlockTapped
        case purchaseFinished(PurchaseResult)
        case purchaseFailed
        /// The App Store took the purchase, but its transaction couldn't be verified.
        case purchaseUnverified
        case restoreTapped
        case restoreFinished(RestoreOutcome)
        case entitlementChanged(EntitlementState)
        case alert(PresentationAction<Never>)
    }

    enum CancelID {
        case price, updates
    }

    @Dependency(\.entitlements) var entitlements
    @Dependency(\.dismiss) var dismiss

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .task:
                return .merge(
                    loadPrice(),
                    .run { send in
                        for await entitlement in entitlements.updates() {
                            await send(.entitlementChanged(entitlement))
                        }
                    }
                    .cancellable(id: CancelID.updates, cancelInFlight: true)
                )

            case .priceLoaded(let price):
                state.price = price.map(Price.loaded) ?? .unavailable
                return .none

            case .retryPriceTapped:
                guard state.price == .unavailable else { return .none }
                state.price = .loading
                return loadPrice()

            case .unlockTapped:
                guard state.canPurchase else { return .none }
                state.inFlight = .purchase
                return .run { send in
                    do {
                        await send(.purchaseFinished(try await entitlements.purchase()))
                    } catch EntitlementsError.purchaseUnverified {
                        await send(.purchaseUnverified)
                    } catch {
                        logger.error("purchase failed: \(error.localizedDescription, privacy: .public)")
                        await send(.purchaseFailed)
                    }
                }

            case .purchaseFinished(let result):
                state.inFlight = nil
                switch result {
                case .unlocked:
                    return .run { _ in await dismiss() }
                case .pending:
                    state.isAwaitingApproval = true
                    return .none
                case .cancelled:
                    return .none
                }

            case .purchaseFailed:
                state.inFlight = nil
                state.alert = .purchaseFailed
                return .none

            case .purchaseUnverified:
                state.inFlight = nil
                state.alert = .purchaseUnverified
                return .none

            case .restoreTapped:
                guard state.inFlight == nil else { return .none }
                state.inFlight = .restore
                return .run { send in
                    do {
                        try await entitlements.restore()
                        let restored = await entitlements.state() == .unlocked
                        await send(.restoreFinished(restored ? .unlocked : .nothingFound))
                    } catch is CancellationError {
                        await send(.restoreFinished(.cancelled))
                    } catch {
                        logger.error("restore failed: \(error.localizedDescription, privacy: .public)")
                        await send(.restoreFinished(.failed))
                    }
                }

            case .restoreFinished(let outcome):
                state.inFlight = nil
                switch outcome {
                case .unlocked:
                    return .run { _ in await dismiss() }
                case .nothingFound:
                    state.alert = .nothingToRestore
                case .failed:
                    state.alert = .restoreFailed
                case .cancelled:
                    break
                }
                return .none

            case .entitlementChanged(let entitlement):
                guard entitlement == .unlocked else { return .none }
                return .run { _ in await dismiss() }

            case .alert:
                return .none
            }
        }
        .ifLet(\.$alert, action: \.alert)
    }

    private func loadPrice() -> Effect<Action> {
        .run { send in
            do {
                await send(.priceLoaded(try await entitlements.displayPrice()))
            } catch {
                logger.error("price unavailable: \(error.localizedDescription, privacy: .public)")
                await send(.priceLoaded(nil))
            }
        }
        .cancellable(id: CancelID.price, cancelInFlight: true)
    }
}

extension AlertState where Action == Never {
    static var purchaseFailed: Self {
        AlertState {
            TextState("Purchase Didn't Go Through")
        } message: {
            TextState("You haven't been charged. Try again in a moment.")
        }
    }

    static var purchaseUnverified: Self {
        AlertState {
            TextState("Couldn't Verify Purchase")
        } message: {
            TextState("The App Store completed your purchase, but this iPhone couldn't verify it. Tap Restore Purchase to try again. You won't be charged twice.")
        }
    }

    static var nothingToRestore: Self {
        AlertState {
            TextState("No Purchase Found")
        } message: {
            TextState("This Apple Account hasn't unlocked Acme Ride.")
        }
    }

    static var restoreFailed: Self {
        AlertState {
            TextState("Couldn't Restore")
        } message: {
            TextState("Can't reach the App Store. Try again in a moment.")
        }
    }
}
