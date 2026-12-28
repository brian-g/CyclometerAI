import CoreGraphics

/// How the dashboard's pages fill the pager (#747): one page a screen, or two side by side when the
/// pager is wider than tall, as on an open iPhone Duo.
///
/// Two-up pairs pages into spreads, 1–2, 3–4 and so on, and an odd last page is a spread of its own
/// at half width. The pager's selection is a spread; the rider's page (`dashboardPage`) stays a page,
/// so minimising, editing and folding keep working in pages. A spread's first page is what a swipe
/// selects, and any page maps to the spread that shows it.
struct DashboardSpreads: Equatable {
    let pageCount: Int
    let isTwoUp: Bool

    /// Two pages a spread when the pager is wider than tall: the shape, not the device.
    init(pageCount: Int, pagerSize: CGSize) {
        self.init(pageCount: pageCount, isTwoUp: pagerSize.width > pagerSize.height)
    }

    init(pageCount: Int, isTwoUp: Bool) {
        self.pageCount = pageCount
        self.isTwoUp = isTwoUp
    }

    var pagesPerSpread: Int { isTwoUp ? 2 : 1 }

    /// The page indices of each spread, in order.
    var spreads: [Range<Int>] {
        stride(from: 0, to: pageCount, by: pagesPerSpread).map { $0..<min($0 + pagesPerSpread, pageCount) }
    }

    var count: Int { spreads.count }

    /// The spread that shows `page`.
    func spread(containing page: Int) -> Int {
        page / pagesPerSpread
    }

    /// The page a swipe to `spread` selects: its first.
    func firstPage(of spread: Int) -> Int {
        spread * pagesPerSpread
    }

    /// The first page on screen with `page`: itself, unless two-up shows another to its left.
    func firstPageBeside(_ page: Int) -> Int {
        firstPage(of: spread(containing: page))
    }
}
