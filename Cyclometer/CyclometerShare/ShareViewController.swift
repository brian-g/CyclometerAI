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

    override func viewDidLoad() {
        super.viewDidLoad()
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)

        let items = extensionContext?.inputItems.compactMap { $0 as? NSExtensionItem } ?? []
        Task {
            let link = await Self.link(in: items)
            if case .route(let id) = link, let defaults = SharedRouteInbox.defaults {
                SharedRouteInbox.put(SharedRoute(stravaRouteID: id, sharedAt: .now), in: defaults)
            }
            host.rootView = rootView(link == .unsupported ? .unsupported : .routeReady)
        }
    }

    private func rootView(_ outcome: ShareRouteView.Outcome) -> ShareRouteView {
        ShareRouteView(outcome: outcome) { [weak self] in
            self?.extensionContext?.completeRequest(returningItems: nil)
        }
    }

    /// The first Strava route among the shared links, then in the shared text. The Strava app sends
    /// the route's URL alone; other apps may send it as text, or as the item's content text.
    private static func link(in items: [NSExtensionItem]) async -> StravaRouteLink {
        let providers = items.flatMap { $0.attachments ?? [] }
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
            if let url = try? await provider.loadItem(forTypeIdentifier: UTType.url.identifier) as? URL {
                let link = StravaRouteLink(url: url)
                if link != .unsupported { return link }
            }
        }
        var texts = items.compactMap { $0.attributedContentText?.string }
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
            switch try? await provider.loadItem(forTypeIdentifier: UTType.plainText.identifier) {
            case let text as String: texts.append(text)
            case let data as Data: texts.append(String(decoding: data, as: UTF8.self))
            default: break
            }
        }
        return texts.lazy.map(StravaRouteLink.init(text:)).first { $0 != .unsupported } ?? .unsupported
    }
}
