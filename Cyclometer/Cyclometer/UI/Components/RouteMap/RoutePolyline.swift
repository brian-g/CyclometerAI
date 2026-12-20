import MapKit
import SwiftUI

/// A route's line on a map: the plain line in one color, or S20's map sheet's colored runs (#570).
///
/// Its own `MapContent`, apart from the arrows and flags, because it doesn't depend on the map's scale
/// (#777). Every map that draws arrows re-runs its content each time a pinch moves the scale by a step
/// (`RouteDirectionMarkers.scaleStep`), and while the line sat in the same body as the arrows, each step
/// rebuilt every route's polyline and converted all its coordinates again. With none of its inputs
/// changing, this body is skipped.
struct RoutePolyline: MapContent, Equatable {
    let coordinates: [RouteCoordinate]
    var color: Color = .cyPrimary
    var strokeWidth: CGFloat = 5
    /// The route as runs of one band each, drawn in place of the plain line. Empty draws the plain
    /// line in `color`.
    var coloring: RouteColoring = .plain
    var coloredRuns: [ColoredRun] = []

    @MapContentBuilder
    var body: some MapContent {
        if coloredRuns.isEmpty {
            if coordinates.count > 1 {
                MapPolyline(coordinates: coordinates.map(\.coordinate2D))
                    .stroke(color, lineWidth: strokeWidth)
            }
        } else {
            ForEach(Array(coloredRuns.enumerated()), id: \.offset) { _, run in
                MapPolyline(coordinates: run.coordinates.map(\.coordinate2D))
                    .stroke(coloring.color(band: run.band), lineWidth: strokeWidth)
            }
        }
    }
}
