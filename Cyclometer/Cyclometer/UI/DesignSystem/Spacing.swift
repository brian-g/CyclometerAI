import CoreGraphics

enum Spacing {
    static let unit: CGFloat = 4

    // Standard scale
    static let xs: CGFloat = unit       //  4 — tight gaps, small padding
    static let sm: CGFloat = unit * 2   //  8 — widget internal padding
    static let md: CGFloat = unit * 3   // 12 — control bar padding, stack spacing
    static let lg: CGFloat = unit * 4   // 16 — outer horizontal padding

    // Larger layout dimensions
    static let xl: CGFloat   = unit * 6  // 24
    static let xxl: CGFloat  = unit * 9  // 36 — grabber width, sensor icon size
    static let xxxl: CGFloat = unit * 10 // 40 — accessory ring progress view

    // Semantic component dimensions
    static let radarColumnWidth: CGFloat = xl  // 24 — Varia sidebar strip (S06 spec)

    // Fixed UI affordances (named, not forced onto the grid)
    static let tapTarget: CGFloat     = unit * 13 // 52 — HIG minimum button tap target
    static let mapControl: CGFloat    = unit * 11 // 44 — MapKit's own map-control size; the map sheet's buttons match it
    static let dynamicIsland: CGFloat = 37         // 37 — Dynamic Island height (iPhone 17 Pro); S07's Add/Done match it
    static let islandStatusMark: CGFloat = 26      // 26 — Live Activity status mark in the Dynamic Island (Sketch "S22 - Dynamic Island")
    static let turnOverlay: CGFloat   = unit * 34 // 136 — turn overlay card's minimum side (Sketch "Sxx - Route overlay")
    static let rideThumbnail: CGFloat = unit * 14 // 56 — S14 row's map thumbnail, square (UX.md §S14)
    static let rideMetric: CGFloat    = unit * 16 // 64 — S14 row's time and distance columns, minimum width (Sketch: 65)
    static let mapHeaderFade: CGFloat = unit * 20 // 80 — S15 map header: the bottom band that fades to the page, where the title starts (UX.md §S15)
    static let weatherMark: CGFloat = unit * 3    // 12 — Apple Weather mark in a list footer, beside caption2 text (UX.md §S05.1, #149, #151)
    static let grabberHeight: CGFloat = unit       //  4 — sheet grabber bar height
    static let pageIndicatorDot: CGFloat = 7       //  7 — dashboard paging indicator dot
    static let zoneDot: CGFloat = 10               // 10 — ZoneDot: a zone's colour key beside a row or reading (8 was too small to read, #768)
    static let rankBadgeGap: CGFloat = unit / 2    //  2 — S15.1: a rank badge beside its award symbol (#633)
    static let toolbarBadge: CGFloat  = unit * 5  // 20 — ride toolbar count badge (Sketch "sensor button": 22 on a 64 pt button)
    static let zoneBorderWidth: CGFloat = 6        //  6 — W4/W5 current-zone bar down the leading edge (3 was too thin to read, #745)
    static let strokeThin: CGFloat    = 1.5        //  1.5 — thin border stroke
    static let strokeHairline: CGFloat = 1         //  1 — hairline border (turn overlay)
    static let strokeDash: CGFloat = unit          //  4 — dash and gap of a dashed border (S07 empty-cell slot, #368)
    static let strokeMapTrack: CGFloat = 5         //  5 — live map: the track ridden so far
    static let strokeMapRoute: CGFloat = 8         //  8 — live map: the planned route, wider so the track sits inside it
    static let strokeMapThumbnail: CGFloat = 3     //  3 — ride thumbnail: the recorded track at 56pt
    static let mapThumbnailMargin: CGFloat = 3     //  3 — ride thumbnail: gap from the track's stroke to the image edge (#280)
    static let watermarkDot: CGFloat = unit        //  4 — dashboard watermark: a reading alone in its run, which a line can't draw
    static let gaugeMarker: CGFloat = 3            //  3 — speed gauge: the average and max ticks across its arc (Sketch "W1 - Speed (2x2) option b", #534)

    // Blur radii
    static let obscuredBlur: CGFloat = 14          // 14 — a dashboard page past the Free tier's (Sketch "S05 - Obscured", #791)

    // Corner radii
    static let cornerSm: CGFloat = unit      //  4
    static let cornerMd: CGFloat = unit * 3  // 12
    static let cornerLg: CGFloat = unit * 4  // 16 — turn overlay card
}
