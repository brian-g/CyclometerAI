import SwiftUI
import UIKit

/// A list row's map thumbnail: a ride's (S14), a library route's (S19, S05.2) or a Strava
/// route's (#634). Lives here rather than in a feature so every list can hold one.
enum MapThumbnail: Equatable {
    case loading
    /// No image: recorded before #177, no GPS track, not captured yet, or a render that failed.
    case missing
    case loaded(MapThumbnailImages)
}

/// A map thumbnail, decoded for both appearances. Decoded once, off the main thread, when the
/// row first shows — never per render (#248).
struct MapThumbnailImages: Equatable, Sendable {
    let light: UIImage
    let dark: UIImage

    /// Both appearances decoded and prepared for display, or nil when either doesn't decode.
    /// Shared by S14, S19 and S05.2's rows (#273).
    static func decode(_ data: RideMapThumbnailData) async -> MapThumbnailImages? {
        guard let light = await UIImage(data: data.light)?.byPreparingForDisplay(),
              let dark = await UIImage(data: data.dark)?.byPreparingForDisplay()
        else { return nil }
        return MapThumbnailImages(light: light, dark: dark)
    }
}

/// The thumbnail in the current appearance, or a placeholder while it loads and when there's
/// none. Same frame either way, so a missing image never collapses the row.
struct MapThumbnailView: View {
    let thumbnail: MapThumbnail?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Group {
            if case .loaded(let images) = thumbnail {
                Image(uiImage: colorScheme == .dark ? images.dark : images.light)
                    .resizable()
                    .scaledToFill()
            } else {
                Color.cyBgTertiary
                    .overlay {
                        Image(systemName: "map")
                            .font(.title3)
                            .foregroundStyle(Color.cyTextTertiary)
                    }
                    .accessibilityHidden(true)
            }
        }
        .frame(width: Spacing.rideThumbnail, height: Spacing.rideThumbnail)
        .clipShape(RoundedRectangle(cornerRadius: Spacing.cornerSm, style: .continuous))
    }
}

// MARK: - Previews

#Preview("Map thumbnail") {
    HStack {
        MapThumbnailView(thumbnail: .loading)
        MapThumbnailView(thumbnail: .missing)
    }
    .padding()
}
