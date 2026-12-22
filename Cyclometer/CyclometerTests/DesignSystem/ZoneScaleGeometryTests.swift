import CoreGraphics
import Testing
@testable import Cyclometer

/// #746 — S12's Zones bars drawn to scale: each segment as wide as its zone, and the labels under
/// them moved apart where they crowd. Pure geometry, so it's checked here rather than read off a
/// snapshot.
@Suite("ZoneScale geometry")
struct ZoneScaleGeometryTests {
    let gap = ZoneScaleGeometry.gap
    let labelGap = ZoneScaleGeometry.labelGap
    let floor = ZoneScaleGeometry.minimumSegment

    // MARK: - Segments

    @Test("Segments share the bar by width, less the hairlines, and end at its trailing edge")
    func segmentsAreToScale() {
        let segments = ZoneScaleGeometry.segments(widths: [1, 1, 2], totalWidth: 100 + 2 * gap)

        #expect(segments == [0...25, (25 + gap)...(50 + gap), (50 + 2 * gap)...(100 + 2 * gap)])
    }

    @Test("A zone too narrow to show is drawn at the minimum, and the others share what is left")
    func narrowZoneIsRaisedToTheMinimum() {
        // Unraised, the 1 and the 2 would be 1 pt and 2 pt.
        let segments = ZoneScaleGeometry.segments(widths: [97, 1, 2], totalWidth: 100 + 2 * gap)
        let sizes = segments.map { $0.upperBound - $0.lowerBound }

        #expect(sizes == [100 - 2 * floor, floor, floor])
        #expect(segments.last?.upperBound == 100 + 2 * gap)
    }

    @Test("Zero and negative widths count as zero, and all zero is equal segments")
    func zeroWidths() {
        let allZero = ZoneScaleGeometry.segments(widths: [0, -3], totalWidth: 100 + gap)
        #expect(allZero.map { $0.upperBound - $0.lowerBound } == [50, 50])

        let oneNegative = ZoneScaleGeometry.segments(widths: [10, -3], totalWidth: 100 + gap)
        #expect(oneNegative.map { $0.upperBound - $0.lowerBound } == [100 - floor, floor])
    }

    @Test("Real zones: Zone 3 three bpm wide still shows, and the bar fills its width")
    func realZones() {
        let segments = ZoneScaleGeometry.segments(widths: [66, 11, 3, 19, 12], totalWidth: 300)
        let sizes = segments.map { $0.upperBound - $0.lowerBound }

        #expect(sizes.allSatisfy { $0 >= floor })
        #expect(sizes[0] > sizes[3] && sizes[3] > sizes[4] && sizes[4] > sizes[1] && sizes[1] > sizes[2])
        #expect(segments.last?.upperBound == 300)
    }

    // MARK: - Labels

    @Test("Uncrowded labels: the first at the leading edge, the rest centred on joins, the last at the trailing edge")
    func uncrowdedLabels() {
        let segments = ZoneScaleGeometry.segments(widths: [1, 1], totalWidth: 100 + gap)
        let origins = ZoneScaleGeometry.labelOrigins(segments: segments, labelWidths: [10, 10, 10],
                                                     totalWidth: 100 + gap)

        #expect(origins == [0, 50 + gap / 2 - 5, 100 + gap - 10])
    }

    @Test("Without a trailing-edge label, the last label centres on the last join")
    func openEndedLastZone() {
        let segments = ZoneScaleGeometry.segments(widths: [1, 1], totalWidth: 100 + gap)
        let origins = ZoneScaleGeometry.labelOrigins(segments: segments, labelWidths: [10, 10],
                                                     totalWidth: 100 + gap)

        #expect(origins == [0, 50 + gap / 2 - 5])
    }

    @Test("Two crowded labels move apart evenly, a label gap apart, centred where they wanted to be")
    func crowdedPairMovesApartEvenly() {
        // Joins at 99.5 and 102.5: three points apart, for labels 20 wide.
        let segments: [ClosedRange<CGFloat>] = [0...99, 100...102, 103...200]
        let origins = ZoneScaleGeometry.labelOrigins(segments: segments, labelWidths: [20, 20, 20],
                                                     totalWidth: 200)

        #expect(origins[0] == 0)
        #expect(origins[2] - (origins[1] + 20) == labelGap)
        // The pair's middle stays where its joins' middle is.
        #expect(abs((origins[1] + origins[2] + 20) / 2 - (99.5 + 102.5) / 2) < 0.001)
    }

    @Test("A crowd at the trailing edge stays inside the bar, in order, a label gap apart")
    func crowdStaysInsideTheBar() {
        let segments: [ClosedRange<CGFloat>] = [0...180, 181...190, 191...200]
        let origins = ZoneScaleGeometry.labelOrigins(segments: segments, labelWidths: [20, 20, 20, 20],
                                                     totalWidth: 200)

        // The last three, packed a label gap apart, end at the bar's trailing edge.
        #expect(origins == [0, 200 - 60 - 2 * labelGap, 200 - 40 - labelGap, 180])
        for index in origins.indices.dropFirst() {
            #expect(origins[index] - (origins[index - 1] + 20) >= labelGap)
        }
    }

    @Test("Real zones: no two labels overlap, and none leaves the bar")
    func realZonesLabelsFit() {
        let segments = ZoneScaleGeometry.segments(widths: [66, 11, 3, 19, 12], totalWidth: 300)
        let widths: [CGFloat] = [16, 24, 24, 24, 24, 24]
        let origins = ZoneScaleGeometry.labelOrigins(segments: segments, labelWidths: widths, totalWidth: 300)

        #expect(origins.first == 0)
        #expect(origins.last.map { $0 + 24 } == 300)
        for index in origins.indices.dropFirst() {
            #expect(origins[index] - (origins[index - 1] + widths[index - 1]) >= labelGap)
        }
    }
}
