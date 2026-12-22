import SwiftUI

enum HeroUnitAlignment: Hashable { case vertical, horizontal }
enum HeroSize: Hashable { case small, medium, large }
/// Where `heroAccessory` sits beside the digits: on their baseline (a glyph, W9's turn arrow), or
/// centred on their height (a marker, the Heart rate sheet's zone dot, #494).
enum HeroAccessoryPlacement: Hashable { case baseline, capCenter }

struct HeroNumber<Label: View>: View {
    /// A `Text` rather than a `String`, so a self-updating one (the Live Activity's
    /// `Text(timerInterval:)`) gets the same type as a formatted value.
    let value: Text
    let unit: String
    var size: HeroSize = .large
    var alignment: HeroUnitAlignment = .horizontal
    var color: Color = .primary
    var accessory: AnyView? = nil
    var accessoryPlacement: HeroAccessoryPlacement = .baseline
    var capAccessory: ((CGFloat) -> AnyView)? = nil
    let label: Label

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    // MARK: - Plain-value inits

    init(_ value: String, unit: String) where Label == EmptyView {
        self.value = Text(verbatim: value)
        self.unit = unit
        self.label = EmptyView()
    }

    init(_ value: Double, decimals: Int = 1, unit: String) where Label == EmptyView {
        self.value = Text(verbatim: value.formatted(.number.precision(.fractionLength(decimals))))
        self.unit = unit
        self.label = EmptyView()
    }

    init(_ value: String, unit: String, @ViewBuilder label: () -> Label) {
        self.value = Text(verbatim: value)
        self.unit = unit
        self.label = label()
    }

    init(_ value: Double, decimals: Int = 1, unit: String, @ViewBuilder label: () -> Label) {
        self.value = Text(verbatim: value.formatted(.number.precision(.fractionLength(decimals))))
        self.unit = unit
        self.label = label()
    }

    /// A value that formats itself, e.g. `Text(timerInterval:)`.
    init(_ value: Text, unit: String) where Label == EmptyView {
        self.value = value
        self.unit = unit
        self.label = EmptyView()
    }

    // MARK: - Binding inits

    init(_ value: Binding<String>, unit: String) where Label == EmptyView {
        self.value = Text(verbatim: value.wrappedValue)
        self.unit = unit
        self.label = EmptyView()
    }

    init(_ value: Binding<Double>, decimals: Int = 1, unit: String) where Label == EmptyView {
        self.value = Text(verbatim: value.wrappedValue.formatted(.number.precision(.fractionLength(decimals))))
        self.unit = unit
        self.label = EmptyView()
    }

    init(_ value: Binding<String>, unit: String, @ViewBuilder label: () -> Label) {
        self.value = Text(verbatim: value.wrappedValue)
        self.unit = unit
        self.label = label()
    }

    init(_ value: Binding<Double>, decimals: Int = 1, unit: String, @ViewBuilder label: () -> Label) {
        self.value = Text(verbatim: value.wrappedValue.formatted(.number.precision(.fractionLength(decimals))))
        self.unit = unit
        self.label = label()
    }

    // MARK: - Modifiers

    func heroNumberSize(_ size: HeroSize) -> Self {
        var copy = self
        copy.size = size
        return copy
    }

    func layout(_ alignment: HeroUnitAlignment) -> Self {
        var copy = self
        copy.alignment = alignment
        return copy
    }

    func valueColor(_ color: Color) -> Self {
        var copy = self
        copy.color = color
        return copy
    }

    /// Optional view shown immediately before the value, on its baseline (e.g. W9's turn arrow)
    /// or centred on its digits (`.capCenter`, e.g. a sheet's zone dot). Lives inside HeroNumber so
    /// callers don't have to re-derive the value's baseline: `.baselineOffset` lowers the digits'
    /// glyphs but not the baseline the row aligns on, so the accessory takes the same offset to sit
    /// on the digits, not above them (#494).
    func heroAccessory<A: View>(
        _ placement: HeroAccessoryPlacement = .baseline, @ViewBuilder _ make: () -> A
    ) -> Self {
        var copy = self
        copy.accessory = AnyView(make())
        copy.accessoryPlacement = placement
        return copy
    }

    /// Optional view right of the value, level with the tops of its digits and handed their
    /// height (e.g. the trend ▲/▼, `heroTrend(_:)`). An overlay, so the unit keeps its place.
    /// For an `Image` or shape: a `Text` would also take the value's `.baselineOffset`. The height
    /// is measured after layout, so a single-pass render (likely a Live Activity's) may hand it 0.
    func heroCapAccessory<A: View>(@ViewBuilder _ make: @escaping (_ capHeight: CGFloat) -> A) -> Self {
        var copy = self
        copy.capAccessory = { AnyView(make($0)) }
        return copy
    }

    // MARK: - Layout constants

    private var ptSize: CGFloat {
        switch size {
        case .small:  34
        case .medium: 68
        case .large:  136
        }
    }

    /// Layout height offered to the parent. Smaller than `ptSize` so the text
    /// overflows the frame visually while the widget grid takes a compact slot.
    private var frameSize: CGFloat {
        switch size {
        case .small:  27
        case .medium: 50
        case .large:  100
        }
    }

    private var offset: CGFloat {
        switch size {
        case .small:  -4
        case .medium: -6
        case .large:  -8
        }
    }

    /// The digits' cap height, from the point size Dynamic Type draws them at: known before
    /// layout, so a `.capCenter` accessory is centred in a single-pass render too.
    private var capHeight: CGFloat {
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(dynamicTypeSize))
        let pointSize = UIFontMetrics(forTextStyle: .largeTitle).scaledValue(for: ptSize, compatibleWith: traits)
        return pointSize * AppFonts.dDINCapHeightToPointSize
    }

    // MARK: - Body

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Label and unit stop growing at `cyCaptionMax`; the digits keep scaling (#499).
            label.heroLabel()
            if alignment == .vertical {
                VStack(alignment: .trailing, spacing: 0) {
                    HStack(alignment: .lastTextBaseline, spacing: Spacing.xs) {
                        placedAccessory
                        scaledValue
                    }
                    .digitBaselines(offset)
                    if !unit.isEmpty { unitLabel }
                }
            } else {
                HStack(alignment: .lastTextBaseline, spacing: Spacing.xs) {
                    placedAccessory
                    scaledValue
                    if !unit.isEmpty { unitLabel.baselineOffset(offset) }
                }
                .digitBaselines(offset)
            }
        }
    }

    // MARK: - Private helpers

    /// On the baseline, its bottom there; centred, its middle half the cap height above it. Then
    /// lowered with the digits' glyphs, which `.baselineOffset` draws below the row's baseline.
    @ViewBuilder
    private var placedAccessory: some View {
        if let accessory {
            switch accessoryPlacement {
            case .baseline:
                accessory.offset(y: -offset)
            case .capCenter:
                // Read here, not in the guide: the guide's closure is `Sendable`, and `capHeight`
                // is main-actor (#728).
                let halfCap = capHeight / 2
                accessory
                    .alignmentGuide(.lastTextBaseline) { $0[VerticalAlignment.center] + halfCap }
                    .offset(y: -offset)
            }
        }
    }

    private var scaledValue: some View {
        valueText
            .frame(height: frameSize)
            .baselineOffset(offset)
    }

    // The accessory goes on before the frame, so it measures the digits' own line rather than
    // `frameSize`. `.baselineOffset` moves the digits' glyphs but not an overlay, so the
    // accessory takes the same offset to stay level with them.
    @ViewBuilder
    private var valueText: some View {
        let text = value
            .dDINCondensed(size: ptSize, relativeTo: .largeTitle)
            .lineLimit(1)
            .foregroundStyle(color)
        if let capAccessory {
            text.dDINCapAccessory { capAccessory($0).offset(y: -offset) }
        } else {
            text
        }
    }

    private var unitLabel: some View {
        Text(unit).textCase(.lowercase).heroUnit()
    }
}

extension View {
    /// A hero's label: capitals, held at `cyCaptionMax` while the digits keep scaling (#499). For a
    /// label set above several heroes, as `ReadingColumn` does (#494).
    func heroLabel() -> some View {
        textCase(.uppercase).dynamicTypeSize(...DynamicTypeSize.cyCaptionMax)
    }

    /// A hero's unit size, held at `cyCaptionMax` (#499). For text set beside a hero as small as
    /// its unit, as `ReadingColumn`'s "/" (#494).
    func heroUnit() -> some View {
        font(.footnote).dynamicTypeSize(...DynamicTypeSize.cyCaptionMax)
    }
}

private extension View {
    /// `.baselineOffset` lowers the glyphs but not the baselines the row reports, so heroes of
    /// different sizes (different offsets) side by side on a baseline didn't line up: the S22 Live
    /// Activity's medium speed sat 2pt below its small time and distance (#309). Report the
    /// baselines where the digits are drawn.
    func digitBaselines(_ offset: CGFloat) -> some View {
        alignmentGuide(.firstTextBaseline) { $0[.firstTextBaseline] - offset }
            .alignmentGuide(.lastTextBaseline) { $0[.lastTextBaseline] - offset }
    }
}

// MARK: - Previews

#Preview("Sizes") {
    VStack(alignment: .leading, spacing: Spacing.lg) {
        HeroNumber(28.4, unit: "mph")
        HeroNumber(28.4, unit: "mph").heroNumberSize(.medium)
        HeroNumber(28.4, unit: "mph").heroNumberSize(.small)
    }
    .padding()
}

#Preview("With Labels") {
    VStack(alignment: .leading, spacing: Spacing.lg) {
        HeroNumber(12.3, unit: "mi") {
            Text("Distance").font(.caption)
        }
        .heroNumberSize(.small)

        HeroNumber("155", unit: "bpm") {
            Text("Heart Rate").font(.caption)
        }
        .heroNumberSize(.medium)

        HeroNumber(28.4, unit: "mph") {
            Text("Speed").font(.caption)
        }
    }
    .padding()
}

#Preview("Vertical Layout") {
    VStack(alignment: .leading, spacing: Spacing.lg) {
        HeroNumber(26.7, unit: "avg") {
            Text("Average").font(.caption)
        }
        .heroNumberSize(.small)
        .layout(.vertical)

        HeroNumber(34.1, unit: "mph") {
            Text("Maximum").font(.caption)
        }
        .heroNumberSize(.small)
        .layout(.vertical)

        HeroNumber(34.1, unit: "max") {
            Text("MAX").font(.caption)
        }
        .heroNumberSize(.medium)
        .layout(.vertical)

        HeroNumber(34.1, unit: "max") {
            Text("MAX").font(.caption)
        }
        .heroNumberSize(.large)
        .layout(.vertical)
    }
    .padding()
}

#Preview("Color + Empty State") {
    VStack(alignment: .leading, spacing: Spacing.sm) {
        HeroNumber(34.1, unit: "mph")
            .valueColor(.accentColor)
        HeroNumber("—", unit: "mph")
            .heroNumberSize(.medium)
        HeroNumber("—", unit: "bpm")
            .heroNumberSize(.small)
            .valueColor(.secondary)
    }
    .padding()
}
