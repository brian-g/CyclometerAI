import SwiftUI

/// The light grey lines around a page's widgets, drawn as one path over the whole grid.
///
/// Each widget contributes its frame's edges, so two neighbours put the same line at the same
/// place and share it rather than doubling it. Empty cells have no placement, so nothing draws
/// around them — only the side of a widget that faces one. Edges on the grid's outside are left
/// out: the grid runs to the screen's edges, where a line would be half cut off and fight the
/// display's rounded corners.
struct DashboardWidgetBorders: Shape {
    let placements: [WidgetPlacement]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        for placement in placements {
            let frame = DashboardGrid.frame(for: placement, in: rect.size).offsetBy(dx: rect.minX, dy: rect.minY)
            if placement.row > 0 {
                path.addLines([CGPoint(x: frame.minX, y: frame.minY), CGPoint(x: frame.maxX, y: frame.minY)])
            }
            if placement.row + placement.size.rows < DashboardGrid.rows {
                path.addLines([CGPoint(x: frame.minX, y: frame.maxY), CGPoint(x: frame.maxX, y: frame.maxY)])
            }
            if placement.column > 0 {
                path.addLines([CGPoint(x: frame.minX, y: frame.minY), CGPoint(x: frame.minX, y: frame.maxY)])
            }
            if placement.column + placement.size.columns < DashboardGrid.columns {
                path.addLines([CGPoint(x: frame.maxX, y: frame.minY), CGPoint(x: frame.maxX, y: frame.maxY)])
            }
        }
        return path
    }
}

// MARK: - Previews

#Preview("Shared and Empty-Cell Edges") {
    // A 2×2, a 2×1, a pair of 1×1s sharing a line, and a 1×1 beside an empty cell.
    DashboardWidgetBorders(placements: [
        WidgetPlacement(widgetID: "a", size: .twoByTwo, row: 0, column: 0),
        WidgetPlacement(widgetID: "b", size: .twoByOne, row: 2, column: 0),
        WidgetPlacement(widgetID: "c", size: .oneByOne, row: 3, column: 0),
        WidgetPlacement(widgetID: "d", size: .oneByOne, row: 3, column: 1),
        WidgetPlacement(widgetID: "e", size: .oneByOne, row: 4, column: 0),
    ])
    .stroke(Color.cyBorder, style: StrokeStyle(lineWidth: Spacing.strokeHairline, lineCap: .square))
    .ignoresSafeArea()
}
