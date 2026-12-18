import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// The share extension's entry point (#678): Acme Ride in the share sheet for a web link or text.
///
/// Reads what was shared, leaves a Strava route in `SharedRouteInbox` for the app, and shows the
/// outcome in `ShareRouteView`. iOS gives a share extension no supported way to open its app, so
/// the sheet asks the rider to (UX.md §S19).
final class ShareViewController: UIViewController {
    private lazy var host = UIHostingController(rootView: rootView(.reading))
    /// Reading what was shared. Closed while it runs, nothing is left for the app.
    private var reading: Task<Void, Never>?

    override func viewDidLoad() {
        super.viewDidLoad()
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)

        let items = extensionContext?.inputItems.compactMap { $0 as? NSExtensionItem } ?? []
        reading = Task {
            let link = await Self.link(in: items)
            guard !Task.isCancelled else { return }
            if case .route(let id) = link, let defaults = SharedRouteInbox.defaults {
                SharedRouteInbox.put(SharedRoute(stravaRouteID: id, sharedAt: .now), in: defaults)
            }
            host.rootView = rootView(link == .unsupported ? .unsupported : .routeReady)
        }
    }

    private func rootView(_ outcome: ShareRouteView.Outcome) -> ShareRouteView {
        ShareRouteView(outcome: outcome) { [weak self] in
            self?.reading?.cancel()
            self?.extensionContext?.completeRequest(returningItems: nil)
        }
    }

    /// The first Strava route among the shared links, then in the shared text. The Strava app sends
    /// the route's URL alone; other apps may send it as text, or as the item's content text.
    private static func link(in items: [NSExtensionItem]) async -> StravaRouteLink {
        let providers = items.flatMap { $0.attachments ?? [] }
        // A URL item usually loads as a URL, but a provider may hold it as a string.
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
            let link: StravaRouteLink
            if let url = await provider.loadObject(ofClass: URL.self) {
                link = StravaRouteLink(url: url)
            } else {
                link = await provider.archivedString(as: .url).map(StravaRouteLink.init(text:)) ?? .unsupported
            }
            if link != .unsupported { return link }
        }
        var texts = items.compactMap { $0.attributedContentText?.string }
        // Text may come as a string object (a share sheet's `String` item), which only its archive holds.
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
            if let text = await provider.loadObject(ofClass: String.self) {
                texts.append(text)
            } else if let text = await provider.archivedString(as: .plainText) {
                texts.append(text)
            }
        }
        return texts.lazy.map(StravaRouteLink.init(text:)).first { $0 != .unsupported } ?? .unsupported
    }
}

private extension NSItemProvider {
    /// `loadObject(ofClass:completionHandler:)`, awaited: nil when the item doesn't load as `T`.
    /// Replaces `loadItem(forTypeIdentifier:)`, deprecated in iOS 27 (#750). `T`'s reader decodes
    /// the item's bytes, but not an item filed as a string object: see `archivedString(as:)`.
    func loadObject<T: Sendable & _ObjectiveCBridgeable>(ofClass: T.Type) async -> T?
    where T._ObjectiveCType: NSItemProviderReading {
        await withCheckedContinuation { continuation in
            _ = loadObject(ofClass: T.self) { object, _ in continuation.resume(returning: object) }
        }
    }

    /// A string filed as a `type` item, `NSItemProvider(item: string as NSString, typeIdentifier:)`:
    /// neither `URL` nor `String` loads it, but its data is the archived string.
    func archivedString(as type: UTType) async -> String? {
        let data: Data? = await withCheckedContinuation { continuation in
            _ = loadDataRepresentation(for: type) { data, _ in continuation.resume(returning: data) }
        }
        return data.flatMap { try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSString.self, from: $0) as String? }
    }
}
