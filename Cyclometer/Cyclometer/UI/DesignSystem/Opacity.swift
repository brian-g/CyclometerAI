import Foundation

/// Opacity design tokens. Documented in `assets/UX.md` → Opacity. Prefer these
/// over inline literals so washes stay consistent and tunable in one place.
enum Opacity {
    /// Background sparkline / watermark behind a dashboard hero number.
    static let watermark: Double = 0.2
    /// Coloured zone band wash behind a watermark history chart (e.g. cadence zones).
    static let zoneBand: Double = 0.12
    /// History trace line drawn over zone bands — fainter than foreground text but
    /// readable against the band wash.
    static let lineWatermark: Double = 0.35
    /// Tinted square behind a sensor row's SF Symbol (`SensorListRowView`).
    static let iconTile: Double = 0.14
    /// Drop shadow under a `RangeSlider` thumb, matching the lift a system `Slider` gives its
    /// own so the two read as the same control.
    static let thumbShadow: Double = 0.25
    /// The centred turn overlay's card (Sketch "Sxx - Route overlay") — solid, not a material, and
    /// just short of opaque so the dashboard stays visible under it.
    static let turnOverlay: Double = 0.9
    /// An S08 picker entry the current page can't take (#142): already on it, or no room.
    static let unavailable: Double = 0.4
    /// The Live Activity's `cyBgPrimary` card on the Lock Screen (#309). The least that keeps its
    /// text at WCAG AA over any wallpaper; `LiveActivityContrastTests` holds it there. Sketch's
    /// 67% doesn't.
    static let liveActivityCard: Double = 0.85
    /// The page-coloured wash over an obscured dashboard page's blur (#791), so the unlock offer
    /// reads over any widget, a map included.
    static let obscuredPage: Double = 0.6
}
