import SwiftUI
import ComposableArchitecture

/// S12.1 Strava Account (UX.md §S12.1, Design.sketch "12.1 - Strava"), #629.
///
/// Strava's Connect button and "Powered by Strava" mark are its own unaltered assets
/// (`Assets.xcassets/strava`), and Strava orange appears only inside them (PRD §8.12 branding).
/// S12's row mark, in the same folder, is a template glyph drawn in the label colour, not one of
/// Strava's downloads.
struct AccountsView: View {
    @Bindable var store: StoreOf<AccountsFeature>

    var body: some View {
        Group {
            if let account = store.account {
                ConnectedContent(store: store, account: account)
            } else {
                NotConnectedContent(store: store)
            }
        }
        .navigationTitle("Strava")
        // Not awaited: the athlete fetch is cancelled with the screen when it is popped.
        .task { store.send(.task) }
        .alert($store.scope(state: \.alert, action: \.alert))
        .sheet(item: $store.scope(state: \.paywall, action: \.paywall), onDismiss: {
            store.send(.paywallClosed)
        }) { paywall in
            PaywallView(store: paywall)
        }
    }
}

/// Also what a disconnected account shows: Strava's button alone, with no explanation or footer,
/// unless S12.1 was opened for a reason (#678), which shows under it.
private struct NotConnectedContent: View {
    let store: StoreOf<AccountsFeature>

    var body: some View {
        VStack(spacing: Spacing.md) {
            ConnectWithStravaButton(store: store)
            if let reason = store.connectReason {
                Text(reason)
                    .font(.footnote)
                    .foregroundStyle(Color.cyTextSecondary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, Spacing.lg)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground))
    }
}

private struct ConnectedContent: View {
    let store: StoreOf<AccountsFeature>
    let account: ConnectedService

    var body: some View {
        Form {
            Section {
                AthleteCard(athlete: store.athlete, connectedAt: account.connectedAt)
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())

            // Only while something is on its way or failed (#632).
            let uploads = store.uploads
            if !uploads.isEmpty {
                Section("Uploads") {
                    ForEach(uploads) { upload in
                        UploadRow(upload: upload) { store.send(.retryTapped(rideId: upload.rideId)) }
                    }
                }
            }

            Section {
                Button("Disconnect", role: .destructive) { store.send(.disconnectTapped) }
                    .buttonStyle(.borderedProminent)
                    .tint(Color.cyDestructive)
                    .frame(maxWidth: .infinity)
            }
            .listRowBackground(Color.clear)

            if !store.missingPermissions.isEmpty {
                Section("Permissions") {
                    ForEach(store.missingPermissions) { permission in
                        Text(permission.explanation)
                    }
                    Button("Reconnect") { store.send(.connectTapped) }
                        .disabled(store.isConnecting)
                }
            }

            Section {
                PoweredByStravaFooter()
            }
            .listRowBackground(Color.clear)
        }
    }
}

/// One ride on its way to Strava, or failed (#632): its name, and where it stands.
private struct UploadRow: View {
    let upload: StravaWorkItem
    let retry: () -> Void

    var body: some View {
        HStack(spacing: Spacing.md) {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                // A ride S10 never named has a "" title: `RideRow`'s fallback.
                Text(upload.title.isEmpty ? "Ride" : upload.title)
                    .foregroundStyle(Color.cyTextPrimary)
                Text(state)
                    .font(.footnote)
                    .foregroundStyle(upload.record.status == .failed ? Color.cyRatingBad : Color.cyTextSecondary)
            }
            Spacer(minLength: 0)
            switch upload.record.status {
            case .failed:
                Button("Retry", action: retry)
                    .buttonStyle(.borderless)
                    .fontWeight(.semibold)
            case .uploading, .processing:
                // Not beside a reason it waits on ("Offline"): nothing is running until the next resume.
                if upload.record.errorMessage == nil { ProgressView() }
            case .pending, .synced:
                EmptyView()
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// What's happening, or why it's waiting: the queue's reason when it has one ("Offline"),
    /// Strava's own when it failed.
    private var state: String {
        switch upload.record.status {
        case .pending, .uploading: upload.record.errorMessage ?? String(localized: "Uploading…")
        case .processing: upload.record.errorMessage ?? String(localized: "Processing on Strava")
        case .failed: upload.record.errorMessage ?? String(localized: "Couldn't upload to Strava")
        case .synced: ""
        }
    }
}

/// The photo, the name and the connection date, on the screen's background as Sketch draws them.
private struct AthleteCard: View {
    let athlete: StravaAthlete?
    let connectedAt: Date

    /// Design.sketch "12.1 - Strava: connected".
    @ScaledMetric(relativeTo: .title2) private var photoSide: CGFloat = 64
    /// The environment's rather than the process's, so a snapshot can pin the date
    /// (`ETAWidgetView`'s pattern). `Date.formatted()` alone ignores both.
    @Environment(\.locale) private var locale
    @Environment(\.timeZone) private var timeZone

    var body: some View {
        HStack(spacing: Spacing.md) {
            AthletePhoto(url: athlete?.photoURL)
                .frame(width: photoSide, height: photoSide)
            VStack(alignment: .leading, spacing: Spacing.xs) {
                // "Strava" until the name arrives, or when it can't (UX §S12.1).
                Text(athlete?.name ?? "Strava")
                    .font(.title2)
                    .foregroundStyle(Color.cyTextPrimary)
                Text("Connected since: \(connectedAt.formatted(Date.FormatStyle(date: .numeric, time: .omitted, locale: locale, timeZone: timeZone)))")
                    .font(.caption)
                    .foregroundStyle(Color.cyTextSecondary)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Loads through a session with no URL cache, so the photo never reaches the disk (PRD §8.12:
/// the athlete's photo is never stored).
private struct AthletePhoto: View {
    let url: URL?

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }()

    var body: some View {
        AsyncImage(url: url) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill()
            } else {
                placeholder
            }
        }
        .asyncImageURLSession(Self.session)
        // A circle for every athlete. Strava draws subscribers in a shield, which isn't copied.
        .clipShape(.circle)
        .accessibilityHidden(true)
    }

    private var placeholder: some View {
        Rectangle()
            .fill(Color.cyBgTertiary)
            .overlay {
                Image(systemName: "person.fill")
                    .font(.title)
                    .foregroundStyle(Color.cyTextTertiary)
            }
    }
}

/// Strava's own "Connect with Strava" button, unaltered, at its 48 pt height.
private struct ConnectWithStravaButton: View {
    let store: StoreOf<AccountsFeature>

    var body: some View {
        Button { store.send(.connectTapped) } label: {
            Image(.stravaConnectButton)
        }
        .buttonStyle(.plain)
        .disabled(store.isConnecting)
        .accessibilityLabel("Connect with Strava")
    }
}

// MARK: - Previews

@MainActor
private func previewStore(
    account: ConnectedService?,
    athlete: StravaAthlete? = nil,
    uploads: [StravaWorkItem] = [],
    connectReason: String? = nil
) -> StoreOf<AccountsFeature> {
    var state = AccountsFeature.State()
    state.connectReason = connectReason
    state.$preferences.withLock { $0.connectedServices = account.map { [$0] } ?? [] }
    state.athlete = athlete
    state.fetchedUploads = uploads
    return Store(initialState: state) {
        AccountsFeature()
    } withDependencies: {
        $0.strava = .mock(athlete: athlete ?? StravaAthlete(name: nil, photoURL: nil))
        $0.persistenceClient = .mock(ridesWithStravaWork: uploads)
    }
}

/// One ride of each kind S12.1's Uploads section shows (#632).
private let previewUploads = [
    StravaWorkItem(rideId: UUID(), title: "River hill loop", record: RideSyncRecord(service: .strava, status: .processing, remoteUploadId: "1")),
    StravaWorkItem(rideId: UUID(), title: "Gnarly", record: RideSyncRecord(service: .strava, status: .pending, errorMessage: SyncReason.offline)),
    StravaWorkItem(rideId: UUID(), title: "Commute", record: RideSyncRecord(service: .strava, status: .uploading)),
    StravaWorkItem(rideId: UUID(), title: "Gravel loop", record: RideSyncRecord(service: .strava, status: .failed, errorMessage: "The file was empty.")),
]

private func previewAccount(scopes: Set<String> = Set(StravaConfig.requestedScopes), isDisconnected: Bool = false) -> ConnectedService {
    ConnectedService(
        serviceType: .strava,
        keychainIdentifier: StravaConfig.keychainAccount,
        athleteID: "134815",
        grantedScopes: scopes,
        connectedAt: Date(timeIntervalSince1970: 1_795_996_800),
        isDisconnected: isDisconnected
    )
}

#Preview("Not connected") {
    NavigationStack { AccountsView(store: previewStore(account: nil)) }
}

#Preview("Not connected, shared route waiting") {
    NavigationStack { AccountsView(store: previewStore(account: nil, connectReason: AccountsFeature.sharedRouteReason)) }
}

#Preview("Disconnected by Strava") {
    NavigationStack { AccountsView(store: previewStore(account: previewAccount(isDisconnected: true))) }
}

#Preview("Connected") {
    NavigationStack {
        AccountsView(store: previewStore(account: previewAccount(), athlete: StravaAthlete(name: "Ada Lovelace", photoURL: nil)))
    }
}

#Preview("Connected, uploads") {
    NavigationStack {
        AccountsView(store: previewStore(account: previewAccount(), athlete: StravaAthlete(name: "Ada Lovelace", photoURL: nil),
                                         uploads: previewUploads))
    }
}

#Preview("Connected, before the name arrives") {
    NavigationStack { AccountsView(store: previewStore(account: previewAccount())) }
}

#Preview("Connected, scopes unticked") {
    NavigationStack {
        AccountsView(store: previewStore(
            account: previewAccount(scopes: ["read", "profile:read_all"]),
            athlete: StravaAthlete(name: "Ada Lovelace", photoURL: nil)
        ))
    }
}

#Preview("Connected, dark") {
    NavigationStack {
        AccountsView(store: previewStore(account: previewAccount(), athlete: StravaAthlete(name: "Ada Lovelace", photoURL: nil)))
    }
    .preferredColorScheme(.dark)
}
