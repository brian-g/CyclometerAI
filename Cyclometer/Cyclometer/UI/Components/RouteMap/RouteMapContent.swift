import CoreLocation
import MapKit
import SwiftUI

/// One route drawn on a map: its polyline, direction-of-travel arrows, and flags at the ends.
///
/// A `MapContent` rather than a `View`, so both screens drop it straight into their own
/// `Map { }` — S19 inside a `ForEach` over every saved route, S20 (#195) once for the route
/// being viewed. UX.md §S20 asks for the start flag, the checkered finish flag and the
/// direction of travel; #194 puts the same treatment on S19 so a route reads the same way
/// wherever the rider meets it.
///
/// The flags, like the arrows, draw only when the map is zoomed in (#715): zoomed out, every
/// saved route's pair of flags piles up into noise.
///
/// Everything that could be *wrong* — where the arrows go, which way they point — lives in
/// `RouteDirectionMarkers` as pure arithmetic, because a live `Map` cannot be pixel-snapshot
/// tested reliably (`RoutesMapCamera.swift:6-9`). This type only draws what it is handed, and
/// hands the arrows themselves to `RouteDirectionArrows`, which the live ride map draws too
/// (#258).
struct RouteMapContent: MapContent {
    let coordinates: [RouteCoordinate]
    /// S19 puts the route's name here, since that is how a rider tells eight polylines apart.
    /// S20 shows one route and says "Start".
    var startTitle: String = ""
    /// Empty on S19, where a second label per route is noise. "Finish" on S20.
    var finishTitle: String = ""
    var strokeWidth: CGFloat = 5
    /// The direction arrows, placed by the caller for its viewport. Placed there rather than here
    /// because placing walks the whole route, and this body is redrawn whenever the map's scale
    /// changes — on every few frames of a pinch (#341).
    var arrows: RouteDirectionMarkers.Arrows = .none
    /// What one screen point covers on the ground, measured from the map. Nil, before the map has
    /// reported a camera, means no arrows.
    var metersPerPoint: Double?
    /// S20's map sheet's route coloring (#570): the route as runs of one band each, drawn in
    /// place of the plain line. Empty, the default, draws the line in the brand color.
    var coloring: RouteColoring = .plain
    var coloredRuns: [ColoredRun] = []

    /// Start and finish closer together than this is a loop, and a loop has no finish to mark.
    /// Without this every loop route stacks a checkered flag on top of its start flag, which
    /// reads as one smudged marker rather than as "you end where you began".
    static let loopClosureMeters = 25.0

    /// Whether the map, at `metersPerPoint`, is zoomed in far enough to draw the flags. Nil, before
    /// the map has reported a camera, means no flags, as it means no arrows.
    ///
    /// The arrows' cutoff on purpose (#715): route detail, flags and arrows alike, comes in at one
    /// zoom on every map, so there is one threshold to tune rather than two.
    static func drawsFlags(atMetersPerPoint metersPerPoint: Double?) -> Bool {
        metersPerPoint.map(RouteDirectionMarkers.drawsArrows(atMetersPerPoint:)) ?? false
    }

    @MapContentBuilder
    var body: some MapContent {
        if coloredRuns.isEmpty {
            if coordinates.count > 1 {
                MapPolyline(coordinates: coordinates.map(\.coordinate2D))
                    .stroke(Color.cyPrimary, lineWidth: strokeWidth)
            }
        } else {
            ForEach(Array(coloredRuns.enumerated()), id: \.offset) { _, run in
                MapPolyline(coordinates: run.coordinates.map(\.coordinate2D))
                    .stroke(coloring.color(band: run.band), lineWidth: strokeWidth)
            }
        }

        RouteDirectionArrows(
            placements: arrows.placements,
            pointSize: arrows.pointSize,
            metersPerPoint: metersPerPoint,
            tint: .cyPrimary
        )

        if Self.drawsFlags(atMetersPerPoint: metersPerPoint) {
            if let start = coordinates.first {
                Marker(startTitle, systemImage: "flag.fill", coordinate: start.coordinate2D)
                    .tint(Color.cyPrimary)
            }

            if let finish = coordinates.last, !isLoop {
                // Checkered rather than tinted blue: UX.md §S20 asks for a blue checkered flag,
                // but there is no blue in `colors.md` that means "finish" — `info` means info
                // badges — and inventing a hex here would be exactly what the colour-token rule
                // forbids. The checkered pattern is what carries the meaning, so it is drawn in
                // the foreground token and reads against map tiles in both schemes.
                Marker(finishTitle, systemImage: "flag.checkered", coordinate: finish.coordinate2D)
                    .tint(Color.cyTextPrimary)
            }
        }
    }

    private var isLoop: Bool {
        guard let start = coordinates.first, let finish = coordinates.last,
              coordinates.count > 1
        else { return false }
        return RouteGeometry.distanceMeters([start, finish]) < Self.loopClosureMeters
    }
}

/// The bridge lives in the UI layer, not on `RouteCoordinate`: the route models import
/// Foundation only, which is what keeps CoreLocation out of the layer doing the geometry
/// arithmetic. Moved here from `RoutesView`, where it was private, so S20 can reuse it.
extension RouteCoordinate {
    var coordinate2D: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    /// The way back, for a point MapKit reports: `MapProxy.metersPerPoint(mapSize:)` (#341).
    init(_ coordinate: CLLocationCoordinate2D) {
        self.init(latitude: coordinate.latitude, longitude: coordinate.longitude, elevationMeters: nil)
    }
}
