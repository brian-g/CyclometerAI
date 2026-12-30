import ComposableArchitecture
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

    @Test("The status icons' reach is read from the corner on the column's side")
    func statusHeightFollowsTheEdge() throws {
        let corners = RectangleCornerInsets(
            topLeading: CGSize(width: 84, height: 259),
            topTrailing: CGSize(width: 84, height: 174),
            bottomLeading: .zero,
            bottomTrailing: .zero
        )
        #expect(try #require(RideControlsColumn(safeArea: insets(leading: 84))).statusHeight(in: corners) == 259)
        #expect(try #require(RideControlsColumn(safeArea: insets(trailing: 84))).statusHeight(in: corners) == 174)
    }

    /// Editing while paused with a sensor missing, the tallest the stack gets.
    @Test("The tallest stack fits what a Live Activity leaves of the column")
    @MainActor
    func tallestStackFitsBesideALiveActivity() {
        let host = sideControls(isSensorMissing: true, isEditing: true)

        // The outer display: 678 pt, less 34 at the bottom and 259 of island and status icons.
        let left: CGFloat = 385
        #expect(host.sizeThatFits(in: CGSize(width: 84, height: left)).height <= left)
        // With room for them, the full gaps, which don't fit there.
        #expect(host.sizeThatFits(in: CGSize(width: 84, height: 678)).height > left)
    }

    @Test("Sensors keeps its place while hidden, so it never moves Pause, Resume or Finish")
    @MainActor
    func sensorsPlaceIsKept() {
        let column = CGSize(width: 84, height: 678)
        let without = sideControls(isSensorMissing: false, isEditing: false).sizeThatFits(in: column)
        let with = sideControls(isSensorMissing: true, isEditing: false).sizeThatFits(in: column)
        #expect(without.height == with.height)
    }

    /// The side column's stack on a paused ride.
    @MainActor
    private func sideControls(isSensorMissing: Bool, isEditing: Bool) -> UIHostingController<DashboardSideControls> {
        let storage = FileStorage.inMemory
        let store = withDependencies {
            $0.defaultFileStorage = storage
            $0.persistenceClient = .mock()
        } operation: {
            @Shared(.appPreferences) var preferences
            $preferences.withLock {
                $0.pairedSensors = isSensorMissing
                    ? [PairedSensor(peripheralID: UUID(0), role: .radar, displayName: "Varia RTL515")]
                    : []
            }
            var state = ActiveRideFeature.State(recordingState: .paused)
            state.isEditingDashboard = isEditing
            return Store(initialState: state) {
                ActiveRideFeature()
            } withDependencies: {
                $0.defaultFileStorage = storage
                $0.persistenceClient = .mock()
            }
        }
        return UIHostingController(rootView: DashboardSideControls(
            store: store, spreads: DashboardSpreads(pageCount: 1, isTwoUp: true)
        ))
    }
}
