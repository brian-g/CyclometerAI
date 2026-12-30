import ComposableArchitecture
import Foundation

/// The app's side of `SharedRouteInbox` (#678): the route the share extension left, if any.
struct SharedRouteInboxClient: Sendable {
    /// The waiting route, removed as it's read.
    var take: @Sendable () -> SharedRoute?
}

extension SharedRouteInboxClient: DependencyKey {
    static let liveValue = SharedRouteInboxClient(
        take: { SharedRouteInbox.defaults.flatMap(SharedRouteInbox.take(from:)) }
    )

    /// Empty: every `.active` asks, and a test that isn't about sharing has nothing waiting.
    static let testValue: SharedRouteInboxClient = SharedRouteInboxClient(take: { nil })
    static let previewValue: SharedRouteInboxClient = testValue
}

extension DependencyValues {
    var sharedRouteInbox: SharedRouteInboxClient {
        get { self[SharedRouteInboxClient.self] }
        set { self[SharedRouteInboxClient.self] = newValue }
    }
}
