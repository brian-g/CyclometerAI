import Foundation

/// What a share to Acme Ride carries (#678): a Strava route, or something the app can't open.
///
/// The Strava app shares a route as its bare web URL, `https://www.strava.com/routes/<id>`
/// (checked on device), and the website's share gives the same form. Other apps may wrap the link
/// in text, so text is searched for links. Strava's `strava.app.link` short links aren't resolved:
/// Strava doesn't send them for a route, and following one is a network call to a third party.
///
/// Compiled into the share extension as well as the app: Foundation only.
enum StravaRouteLink: Equatable, Sendable {
    /// A Strava route, by its id: digits, kept as a string (Strava's ids pass 2^53).
    case route(id: String)
    /// Anything else: an activity, a segment, another site, plain text.
    case unsupported

    init(url: URL) {
        self = Self.routeID(in: url).map { .route(id: $0) } ?? .unsupported
    }

    /// The first Strava route linked anywhere in `text`, which may be a bare URL.
    init(text: String) {
        let links = (try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue))?
            .matches(in: text, range: NSRange(text.startIndex..., in: text))
            .compactMap(\.url) ?? []
        self = links.lazy.compactMap(Self.routeID(in:)).first.map { .route(id: $0) } ?? .unsupported
    }

    private static let hosts: Set<String> = ["strava.com", "www.strava.com"]

    /// `http(s)://(www.)strava.com/routes/<digits>`, with any query or fragment.
    private static func routeID(in url: URL) -> String? {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = url.host()?.lowercased(), hosts.contains(host)
        else { return nil }
        let components = url.pathComponents.filter { $0 != "/" }
        guard components.count == 2, components[0] == "routes",
              let id = components.last, id.allSatisfy(\.isASCIIDigit), !id.isEmpty
        else { return nil }
        return id
    }
}

private extension Character {
    var isASCIIDigit: Bool { isASCII && isNumber }
}
