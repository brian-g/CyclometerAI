import ComposableArchitecture
import Foundation

/// The day-29 sheet (UX.md §S24, #789): the trial has ended, what that locks and what stays free. Shown
/// once, by `AppFeature`, when nothing is in its way.
///
/// Unlock opens the paywall over it, for the price and Restore Purchase. An unlock needs nothing here:
/// `AppFeature` closes the sheet, paywall and all, as its entitlement subscription reports it.
@Reducer
struct TrialEndedFeature {
    @ObservableState
    struct State: Equatable {
        @Presents var paywall: PaywallFeature.State?
    }

    enum Action: Equatable {
        case unlockTapped
        /// Also the close button. A swipe dismisses the sheet the same way, without it.
        case continueWithFreeTapped
        case paywall(PresentationAction<PaywallFeature.Action>)
    }

    @Dependency(\.dismiss) var dismiss

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .unlockTapped:
                state.paywall = PaywallFeature.State(feature: nil)
                return .none

            case .continueWithFreeTapped:
                return .run { _ in await dismiss() }

            case .paywall:
                return .none
            }
        }
        .ifLet(\.$paywall, action: \.paywall) { PaywallFeature() }
    }
}
