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
}
