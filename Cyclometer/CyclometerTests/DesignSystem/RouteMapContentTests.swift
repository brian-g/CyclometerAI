import Foundation
import Testing
@testable import Cyclometer

/// #715 — the start and finish flags hide when the map is zoomed out.
///
/// The scale check is pure arithmetic rather than something read off a rendered map, because a
/// live `Map` cannot be pixel-snapshotted reliably.
@MainActor
@Suite("RouteMapContent")
struct RouteMapContentTests {

    @Test("no measured scale means no flags")
    func nilScaleDrawsNoFlags() {
        #expect(!RouteMapContent.drawsFlags(atMetersPerPoint: nil))
    }

    @Test("flags draw zoomed in, up to and including the cutoff")
    func zoomedInDrawsFlags() {
        #expect(RouteMapContent.drawsFlags(atMetersPerPoint: 10))
        #expect(RouteMapContent.drawsFlags(atMetersPerPoint: RouteDirectionMarkers.maximumArrowMetersPerPoint))
    }

    @Test("flags hide zoomed out, and at a scale the map can't have measured")
    func zoomedOutOrInvalidDrawsNoFlags() {
        #expect(!RouteMapContent.drawsFlags(atMetersPerPoint: RouteDirectionMarkers.maximumArrowMetersPerPoint + 0.01))
        #expect(!RouteMapContent.drawsFlags(atMetersPerPoint: 400))
        #expect(!RouteMapContent.drawsFlags(atMetersPerPoint: 0))
        #expect(!RouteMapContent.drawsFlags(atMetersPerPoint: .infinity))
        #expect(!RouteMapContent.drawsFlags(atMetersPerPoint: .nan))
    }

    /// One threshold for route detail (#715): flags and arrows come and go at the same zoom, so
    /// moving the arrows' cutoff moves the flags' with it.
    @Test("flags and arrows share one cutoff")
    func flagsShareTheArrowCutoff() {
        let cutoff = RouteDirectionMarkers.maximumArrowMetersPerPoint
        let scales = Array(stride(from: 0.0, through: cutoff * 4, by: cutoff / 20)) + [cutoff.nextDown, cutoff.nextUp]
        for scale in scales {
            #expect(RouteMapContent.drawsFlags(atMetersPerPoint: scale)
                    == RouteDirectionMarkers.drawsArrows(atMetersPerPoint: scale), "at \(scale) m/pt")
        }
    }

    /// #777 — a pinch moves the scale by a step every few frames, and the map re-runs its content at
    /// each one. The line is content of its own with none of the scale in its inputs, so its body is
    /// skipped and the polylines aren't rebuilt.
    @Test("a scale step leaves the line's inputs as they were")
    func scaleStepLeavesThePolyline() {
        let coordinates = (0..<50).map {
            RouteCoordinate(latitude: 36 + Double($0) / 1_000, longitude: -79.5, elevationMeters: nil)
        }
        let runs = [ColoredRun(coordinates: Array(coordinates.prefix(20)), band: 2)]
        let cases: [(RouteColoring, [ColoredRun])] = [(.plain, []), (.heartRate, runs)]
        for (coloring, coloredRuns) in cases {
            let line = { (metersPerPoint: Double?) in
                RouteMapContent(
                    coordinates: coordinates, startTitle: "Start", finishTitle: "Finish",
                    metersPerPoint: metersPerPoint, coloring: coloring, coloredRuns: coloredRuns
                ).polyline
            }
            let scales: [Double?] = [nil, 4, RouteDirectionMarkers.quantizedScale(4 * 1.02), 49, 51, 400]
            for scale in scales {
                #expect(line(scale) == line(nil), "\(coloring) at \(String(describing: scale)) m/pt")
            }
            #expect(line(4).coordinates == coordinates)
            #expect(line(4).coloredRuns == coloredRuns)
        }
    }
}
