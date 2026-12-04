import UIKit

/// The app icon's Home Screen quick actions (#692), declared statically in `Info.plist`'s
/// `UIApplicationShortcutItems`. Each raw value is an item's `UIApplicationShortcutItemType`.
///
/// A quick action is a `UIApplicationShortcutItem`, not an App Intent, so it can't name an intent.
/// It sends the command the matching control sends, through the same command center, and
/// `AppFeature` decides exactly as it does for the control.
enum QuickAction: String, CaseIterable {
    /// Start Ride: the Start Ride control's `openStartSheet` (#528).
    case startRide = "xyz.acmeapps.ride.start-ride"

    var command: IntentCommand {
        switch self {
        case .startRide: .openStartSheet
        }
    }

    /// Sends the item's command. False for a type the app doesn't declare, which sends nothing.
    @MainActor
    static func perform(_ item: UIApplicationShortcutItem, with commandCenter: any IntentCommandCenterProtocol) -> Bool {
        guard let action = QuickAction(rawValue: item.type) else { return false }
        commandCenter.send(action.command)
        return true
    }
}
