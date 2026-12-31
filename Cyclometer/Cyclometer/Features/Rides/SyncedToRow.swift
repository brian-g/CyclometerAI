import SwiftUI

/// S15's Synced To row (#632, UX §S15), as Design.sketch — S15 - Ride Detail (Alternative) draws it:
/// "Synced To" with one capsule per destination, filled once the ride is sent or on its way. A
/// failed upload, one waiting on a reconnect, or a deleted activity says so on a line under the
/// capsules; a failure has Retry, and a lost connection Reconnect.
/// While Free, a destination the ride wasn't sent to is locked (#667). No progress: S12.1 shows that.
///
/// The last row of the card that starts with Strava Segments (#633); `RideDetailList` builds the card.
struct SyncedToRow: View {
    let syncedTo: RideDetailFeature.SyncedTo
    let tap: (SyncDestination) -> Void
    let retry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            // Side by side as drawn, or the capsules under the label when they don't fit.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Spacing.md) {
                    label
                    Spacer(minLength: 0)
                    HStack(spacing: Spacing.xs) { capsules }
                }
                VStack(alignment: .leading, spacing: Spacing.sm) {
                    label
                    HStack(spacing: Spacing.xs) { capsules }
                }
                VStack(alignment: .leading, spacing: Spacing.sm) {
                    label
                    VStack(alignment: .leading, spacing: Spacing.xs) { capsules }
                }
            }
            if let status = syncedTo.status {
                StatusLine(status: status, retry: retry)
            }
        }
    }

    private var label: some View {
        Text("Synced To")
    }

    private var capsules: some View {
        ForEach(syncedTo.capsules) { capsule in
            SyncToCapsule(destination: capsule.destination, isFilled: capsule.isSent, isLocked: capsule.isLocked, size: .compact, hint: capsule.hint) {
                tap(capsule.destination)
            }
        }
    }
}

/// What went wrong, under the capsules. A failure's Retry sits beside the reason, or under it
/// when the two don't fit side by side (large text).
private struct StatusLine: View {
    let status: RideDetailFeature.SyncedTo.Status
    let retry: () -> Void

    var body: some View {
        Group {
            switch status {
            case .failed(let reason):
                failure(reason, button: Text("Retry"))
            case .notConnected:
                failure(SyncReason.notConnected, button: Text("Reconnect"))
            case .deletedOnStrava:
                Text("Deleted on Strava. Tap Strava to upload it again.")
            }
        }
        .font(.footnote)
        .foregroundStyle(Color.cyTextSecondary)
    }

    /// The reason with its button beside it, or under it when they don't fit.
    private func failure(_ reason: String, button: Text) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.sm) {
                reasonLabel(reason)
                Spacer(minLength: 0)
                retryButton(button)
            }
            VStack(alignment: .leading, spacing: Spacing.xs) {
                reasonLabel(reason)
                retryButton(button)
            }
        }
    }

    /// The glyph and the reason, close together: a list's `Label` spaces its icon as a row's.
    private func reasonLabel(_ reason: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.xs) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.cyRatingBad)
            Text(reason)
        }
    }

    private func retryButton(_ title: Text) -> some View {
        Button(action: retry) { title }
            .buttonStyle(.borderless)
            .fontWeight(.semibold)
    }
}

private extension RideDetailFeature.SyncedTo.Capsule {
    /// What a tap does, for VoiceOver: the capsule's look alone doesn't say.
    var hint: Text? {
        switch (destination, isSent) {
        case (.appleHealth, true): Text("Opens Health")
        case (.appleHealth, false): Text("Adds this ride to Apple Health")
        case (.service(.strava), true): Text("Opens the ride on Strava")
        case (.service(.strava), false): Text("Uploads this ride to Strava")
        case (.service, _): nil
        }
    }
}

// MARK: - Previews

@MainActor
private func syncedToPreview(_ syncedTo: RideDetailFeature.SyncedTo) -> some View {
    List {
        Section {
            SyncedToRow(syncedTo: syncedTo, tap: { _ in }, retry: {})
        }
    }
}

#Preview("Synced") {
    syncedToPreview(.init(capsules: [.init(destination: .appleHealth, isSent: true),
                                     .init(destination: .service(.strava), isSent: true)], status: nil))
}

#Preview("Never sent") {
    syncedToPreview(.init(capsules: [.init(destination: .appleHealth, isSent: false),
                                     .init(destination: .service(.strava), isSent: false)], status: nil))
}

#Preview("Failed") {
    syncedToPreview(.init(capsules: [.init(destination: .appleHealth, isSent: true),
                                     .init(destination: .service(.strava), isSent: false)],
                          status: .failed("The file was empty.")))
}

#Preview("Not connected") {
    syncedToPreview(.init(capsules: [.init(destination: .appleHealth, isSent: true),
                                     .init(destination: .service(.strava), isSent: false)],
                          status: .notConnected))
}

#Preview("Deleted on Strava") {
    syncedToPreview(.init(capsules: [.init(destination: .appleHealth, isSent: true),
                                     .init(destination: .service(.strava), isSent: false)],
                          status: .deletedOnStrava))
}

#Preview("Never sent, Free") {
    syncedToPreview(.init(capsules: [.init(destination: .appleHealth, isSent: false, isLocked: true),
                                     .init(destination: .service(.strava), isSent: false, isLocked: true)], status: nil))
}

#Preview("Health only — dark") {
    syncedToPreview(.init(capsules: [.init(destination: .appleHealth, isSent: true)], status: nil))
        .preferredColorScheme(.dark)
}
