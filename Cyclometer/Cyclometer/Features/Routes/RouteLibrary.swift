import Foundation

/// What every screen that shows the saved-route library shares: its symbol, and what a failed read
/// says. S19 and S05.2 read the same library and fail the same way (#196), so a wording change made
/// in one and not the other would be a rider meeting two apps.
///
/// Compiled into the share extension too (#678), for its symbol: the library's read is in
/// `RouteLibrary+Load.swift`.
enum RouteLibrary {
    static let symbolName = "point.topleft.down.curvedto.point.bottomright.up"

    static let loadFailedTitle = "Couldn't Load Routes"
    static let loadFailedMessage = "Your saved routes couldn't be read. Try again in a moment."
}
