import SwiftUI

/// The side column the ride controls stack in (#797), or `nil` when they keep their row along the
/// bottom.
///
/// An iPhone Duo puts the status bar and Dynamic Island in a column down one side, and the grid
/// stops where it begins (#747), so the space under them is free. The side safe area is that
/// column: no other iPhone has one in portrait, and the Duo's inner display has none when turned
/// to portrait. The decision follows the safe area, never the device model.
struct RideControlsColumn: Equatable {
    /// Leading for the left-hand app in Split View, where the system puts the column on its outer edge.
    let edge: HorizontalEdge
    let width: CGFloat

    /// The wider side inset, when a control fits in it.
    init?(safeArea: EdgeInsets) {
        edge = safeArea.leading > safeArea.trailing ? .leading : .trailing
        width = max(safeArea.leading, safeArea.trailing)
        guard width >= Spacing.tapTarget else { return nil }
    }

    var alignment: Alignment { edge == .leading ? .bottomLeading : .bottomTrailing }

    /// How far down the column the island and status icons reach, which a Live Activity in the
    /// island extends. The side safe area runs the full height and doesn't say; the container's
    /// corner on this side does.
    func statusHeight(in corners: RectangleCornerInsets) -> CGFloat {
        edge == .leading ? corners.topLeading.height : corners.topTrailing.height
    }
}

extension EnvironmentValues {
    /// Whether the system puts its bars, the status bar among them, in a column down one side
    /// here, as on an iPhone Duo folded or open. False before iOS 27.1, which first says.
    var hasSideStatusColumn: Bool {
        guard #available(iOS 27.1, *) else { return false }
        return toolbarVerticalEdge != nil
    }
}
