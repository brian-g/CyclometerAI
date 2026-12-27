import SwiftUI
import Testing
@testable import Cyclometer

struct RideControlsColumnTests {
    private func insets(leading: CGFloat = 0, trailing: CGFloat = 0) -> EdgeInsets {
        EdgeInsets(top: 62, leading: leading, bottom: 34, trailing: trailing)
    }

    @Test("No side safe area keeps the controls in their row (#797)")
    func rowWithoutSideInset() {
        #expect(RideControlsColumn(safeArea: insets()) == nil)
    }

    @Test("The iPhone Duo's status column takes the controls, on whichever side it is")
    func columnFollowsTheInset() throws {
        let trailing = try #require(RideControlsColumn(safeArea: insets(trailing: 84)))
        #expect(trailing.edge == .trailing)
        #expect(trailing.width == 84)

        // The left-hand app in Split View.
        let leading = try #require(RideControlsColumn(safeArea: insets(leading: 84)))
        #expect(leading.edge == .leading)
        #expect(leading.width == 84)
    }

    @Test("A side inset too narrow for a control keeps the row")
    func narrowInset() {
        #expect(RideControlsColumn(safeArea: insets(trailing: Spacing.tapTarget - 1)) == nil)
        #expect(RideControlsColumn(safeArea: insets(trailing: Spacing.tapTarget)) != nil)
    }
}
