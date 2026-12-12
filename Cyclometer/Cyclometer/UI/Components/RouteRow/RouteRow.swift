import SwiftUI

/// One route in a list: a map thumbnail, the name over an optional subtitle, and the distance
/// on the trailing edge as a `HeroNumber`, matching `RideRow` (#252). Shared by S19's Local tab,
/// S05.2's picker (#196) and S19's Strava tab (#634), which build the subtitle from what they
/// have: a library route its summary line, a Strava route its gain.
struct RouteRow: View {
    let name: String
    let subtitle: String?
    let distanceMeters: Double
    /// Drawn by the same thumbnail view as S14's rows, so a route and a ride share one size and
    /// one placeholder.
    let thumbnail: MapThumbnail?
    let unitSystem: UnitSystem
    /// Imported in the last half hour (#706): a "New" badge on the thumbnail's top-right corner,
    /// which says why the route is listed first rather than by distance.
    let isNew: Bool

    init(name: String, subtitle: String?, distanceMeters: Double, thumbnail: MapThumbnail?, unitSystem: UnitSystem,
         isNew: Bool = false) {
        self.name = name
        self.subtitle = subtitle
        self.distanceMeters = distanceMeters
        self.thumbnail = thumbnail
        self.unitSystem = unitSystem
        self.isNew = isNew
    }

    var body: some View {
        HStack(spacing: Spacing.md) {
            MapThumbnailView(thumbnail: thumbnail)
                .overlay(alignment: .topTrailing) {
                    if isNew { NewBadge().padding(Spacing.xs) }
                }
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(name).font(.headline)
                if let subtitle {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(2)
                }
            }
            Spacer(minLength: Spacing.sm)
            HeroNumber(unitSystem.distance(fromMeters: distanceMeters),
                       unit: unitSystem.distanceLabel)
                .heroNumberSize(.small)
                .layout(.horizontal)
        }
        .padding(.vertical, Spacing.xs)
    }
}

extension RouteRow {
    /// A route saved on the device (#273). The subtitle is its summary line without the distance,
    /// which sits on the trailing edge, falling back to the file's own `<desc>` for a route with
    /// no elevation whose surface has not been looked up, which has nothing else to say about itself.
    init(route: RouteSummary, thumbnail: MapThumbnail?, unitSystem: UnitSystem, isNew: Bool = false) {
        self.init(
            name: route.name,
            subtitle: Self.subtitle(for: route, unitSystem: unitSystem),
            distanceMeters: route.distanceMeters,
            thumbnail: thumbnail,
            unitSystem: unitSystem,
            isNew: isNew
        )
    }

    private static func subtitle(for route: RouteSummary, unitSystem: UnitSystem) -> String? {
        let line = RouteSummaryLine.text(for: route, unit: unitSystem, includesDistance: false)
        if !line.isEmpty { return line }
        guard let terrain = route.terrainDescription, !terrain.isEmpty else { return nil }
        return terrain
    }
}

/// The app's capsule badge (`SensorStatusBadge`'s Connected colours), a size down to sit inside
/// the 56 pt thumbnail. Capped below the accessibility sizes, where it would cover the map.
private struct NewBadge: View {
    var body: some View {
        Text("New")
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, Spacing.xs)
            .foregroundStyle(Color.cyTextOnPrimary)
            .background(Color.cyPrimary, in: Capsule())
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}

// MARK: - Previews

#Preview("Route rows") {
    List {
        RouteRow(name: "River Hill Loop", subtitle: "1,240 ft gain · rolling", distanceMeters: 42_000,
                 thumbnail: .missing, unitSystem: .imperial)
        RouteRow(name: "Coffee Run", subtitle: nil, distanceMeters: 8_500,
                 thumbnail: .loading, unitSystem: .metric)
    }
}

#Preview("New route") {
    List {
        RouteRow(name: "Tour de Tahoe", subtitle: "3,900 ft gain · hilly", distanceMeters: 116_000,
                 thumbnail: .missing, unitSystem: .imperial, isNew: true)
        RouteRow(name: "River Hill Loop", subtitle: "1,240 ft gain · rolling", distanceMeters: 42_000,
                 thumbnail: .missing, unitSystem: .imperial)
    }
}

#Preview("New route, dark") {
    List {
        RouteRow(name: "Tour de Tahoe", subtitle: "3,900 ft gain · hilly", distanceMeters: 116_000,
                 thumbnail: .missing, unitSystem: .imperial, isNew: true)
    }
    .preferredColorScheme(.dark)
}
