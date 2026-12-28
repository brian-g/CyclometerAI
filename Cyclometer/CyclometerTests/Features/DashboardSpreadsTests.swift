import CoreGraphics
import Testing
@testable import Cyclometer

struct DashboardSpreadsTests {
    @Test("Two-up only when the pager is wider than tall (#747)")
    func twoUpFollowsShape() {
        // An open iPhone Duo, less its trailing status column.
        #expect(DashboardSpreads(pageCount: 5, pagerSize: CGSize(width: 867, height: 669)).isTwoUp)
        // Folded, an iPhone 17 Pro, an open Duo turned, and a square.
        #expect(!DashboardSpreads(pageCount: 5, pagerSize: CGSize(width: 382, height: 678)).isTwoUp)
        #expect(!DashboardSpreads(pageCount: 5, pagerSize: CGSize(width: 402, height: 874)).isTwoUp)
        #expect(!DashboardSpreads(pageCount: 5, pagerSize: CGSize(width: 669, height: 951)).isTwoUp)
        #expect(!DashboardSpreads(pageCount: 5, pagerSize: CGSize(width: 500, height: 500)).isTwoUp)
        // Before the first layout pass.
        #expect(!DashboardSpreads(pageCount: 5, pagerSize: .zero).isTwoUp)
    }

    @Test("Two-up pairs pages, and an odd last page is a spread of its own")
    func twoUpSpreads() {
        #expect(DashboardSpreads(pageCount: 5, isTwoUp: true).spreads == [0..<2, 2..<4, 4..<5])
        #expect(DashboardSpreads(pageCount: 4, isTwoUp: true).spreads == [0..<2, 2..<4])
        #expect(DashboardSpreads(pageCount: 1, isTwoUp: true).spreads == [0..<1])
    }

    @Test("One page a spread when not two-up")
    func singleSpreads() {
        let spreads = DashboardSpreads(pageCount: 3, isTwoUp: false)
        #expect(spreads.spreads == [0..<1, 1..<2, 2..<3])
        #expect(spreads.count == 3)
        #expect((0..<3).map(spreads.spread(containing:)) == [0, 1, 2])
        #expect((0..<3).map(spreads.firstPage(of:)) == [0, 1, 2])
    }

    @Test("Each page maps to the spread that shows it, and a spread to its first page")
    func pageSpreadMapping() {
        let spreads = DashboardSpreads(pageCount: 5, isTwoUp: true)
        #expect(spreads.count == 3)
        #expect((0..<5).map(spreads.spread(containing:)) == [0, 0, 1, 1, 2])
        #expect((0..<3).map(spreads.firstPage(of:)) == [0, 2, 4])
        #expect((0..<5).map(spreads.firstPageBeside) == [0, 0, 2, 2, 4])
    }
}
