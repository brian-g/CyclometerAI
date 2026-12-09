import Foundation
import Testing
import UIKit
@testable import Cyclometer

/// The Home Screen quick actions (#692): what each item sends, and the `Info.plist` entries the
/// system shows. What the store does with the command is `StartRideTests`' Control tests: the quick
/// action sends the same `openStartSheet`.
@MainActor
@Suite("Home Screen quick actions")
struct QuickActionTests {

    @Test("Start Ride sends the Start Ride control's command")
    func startRideSendsOpenStartSheet() {
        let commandCenter = RecordingCommandCenter(nil)
        let item = UIApplicationShortcutItem(type: QuickAction.startRide.rawValue, localizedTitle: "Start Ride")

        #expect(QuickAction.perform(item, with: commandCenter))
        #expect(commandCenter.sent == [.openStartSheet])
    }

    @Test("An item the app doesn't declare sends nothing")
    func unknownTypeSendsNothing() {
        let commandCenter = RecordingCommandCenter(nil)
        let item = UIApplicationShortcutItem(type: "xyz.acmeapps.ride.unknown", localizedTitle: "Unknown")

        #expect(!QuickAction.perform(item, with: commandCenter))
        #expect(commandCenter.sent.isEmpty)
    }

    @Test("Info.plist declares each quick action, with its title and the rider symbol, and never says Cyclometer")
    func infoPlistDeclaresTheItems() throws {
        // `Any` values: an item can carry a non-string entry (`UIApplicationShortcutItemUserInfo` is a
        // dictionary), and a `[String: String]` cast would then fail the whole read.
        let items = try #require(
            Bundle.main.object(forInfoDictionaryKey: "UIApplicationShortcutItems") as? [[String: Any]]
        )
        let types = items.compactMap { $0["UIApplicationShortcutItemType"] as? String }
        #expect(types == QuickAction.allCases.map(\.rawValue))

        let startRide = try #require(
            items.first { $0["UIApplicationShortcutItemType"] as? String == QuickAction.startRide.rawValue }
        )
        #expect(startRide["UIApplicationShortcutItemTitle"] as? String == "Start Ride")
        #expect(startRide["UIApplicationShortcutItemIconFile"] as? String == "cyclometer.rider")
        #expect(UIImage(named: "cyclometer.rider") != nil)

        // The display name is "Acme Ride"; the project's old name must not reach the rider (#683).
        for item in items {
            for key in ["UIApplicationShortcutItemTitle", "UIApplicationShortcutItemSubtitle"] {
                #expect((item[key] as? String)?.localizedCaseInsensitiveContains("Cyclometer") != true)
            }
        }
    }
}
