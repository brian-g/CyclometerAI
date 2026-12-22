import Foundation

/// Strava's OAuth settings (PRD §8.12). Nothing here is secret: the client id and redirect appear
/// in every authorize URL. The client secret lives only in the token service (`AppLinks`).
enum StravaConfig {
    /// The Strava API application's client id.
    static let clientID = "300241"

    /// Where Strava sends the rider back. The host must match the Authorization Callback Domain
    /// in Strava's API settings; the scheme is registered in `CFBundleURLTypes`, which the Strava
    /// app's redirect needs (the web session catches it without registration). The scheme is the
    /// bundle id: iOS picks no defined winner when two apps register one scheme, and a common word
    /// could hand the rider's authorization code to another app (#730).
    static let redirectScheme = "xyz.acmeapps.ride"
    static let redirectHost = "acmeapps.xyz"
    static let redirectPath = "/strava"
    static let redirectURI = "\(redirectScheme)://\(redirectHost)\(redirectPath)"

    /// Requested at connect. Strava's consent screen lets the rider untick any of them, so what
    /// was granted is read from the callback, never assumed from this list.
    static let requestedScopes = ["read", privateDataScope, "profile:read_all", privateActivitiesScope, uploadScope]

    /// The scope listing the rider's private routes (and private segments). Without it S19's
    /// Strava tab lists public routes only and says so in a footer (#634).
    static let privateDataScope = "read_all"

    /// The scope reading a private activity needs. Without it Strava answers 404 for one, so S15
    /// can't tell a private activity from a deleted one (#632).
    static let privateActivitiesScope = "activity:read_all"

    /// The scope `POST /uploads` needs. Without it the queue holds uploads (#630) and S12.1 names it.
    static let uploadScope = "activity:write"

    /// `kSecAttrAccount` of the Keychain item holding Strava's `OAuthTokens`.
    static let keychainAccount = "strava"

    /// Strava's API. Every call goes through `StravaClient`.
    static let apiBaseURL = URL(string: "https://www.strava.com/api/v3/")!

    /// Routes per page in the S19 browser; Strava's default.
    static let routesPerPage = 30

    /// Activities in one lookup for an upload whose answer was lost (#663). The window is a day
    /// around one ride, so one page holds it; a rider with more than this in a day is unheard of.
    static let activitiesPerPage = 50

    /// The namespace of a cached Strava route's local id (DataModel.md §3.8.1). Fixed forever:
    /// changing it would orphan every ride that followed a Strava route (`Ride.routeId`).
    static let routeIDNamespace = UUID(uuidString: "CE72C2F9-AC67-4AF7-8709-ADC91E4BB8C7")!

    /// A cached Strava route's local id: the version 5 UUID of `strava-route:<routeID>`. Every
    /// fetch of the same route gets the same id, so the rides that followed it link to it again
    /// after it expired or after a reconnect, with no Strava id stored on the ride.
    static func routeUUID(_ routeID: String) -> UUID {
        UUID(namespace: routeIDNamespace, name: "strava-route:\(routeID)")
    }

    /// Whether a route id is a cached Strava route's (#636): `routeUUID` is the app's only
    /// version 5 UUID, and a library route's id is random (version 4). Read from the id alone, so
    /// it holds wherever a `RouteReference` came from: S05.2, S20's Use This Route, or a ride.
    static func isRouteUUID(_ id: UUID) -> Bool {
        id.uuid.6 >> 4 == 5
    }

    /// A token with less than this left is refreshed before use (PRD §8.12).
    static let refreshMargin: TimeInterval = 5 * 60

    /// The Strava app's authorize URL, tried first: opening it fails when the Strava app isn't installed.
    static func appAuthorizeURL(state: String) -> URL {
        authorizeURL(base: "strava://oauth/mobile/authorize", state: state)
    }

    /// The web authorize URL, shown in an `ASWebAuthenticationSession` when the Strava app isn't
    /// installed.
    static func webAuthorizeURL(state: String) -> URL {
        authorizeURL(base: "https://www.strava.com/oauth/mobile/authorize", state: state)
    }

    /// Whether `url` is Strava sending the rider back, rather than another URL the app was
    /// handed.
    static func isRedirect(_ url: URL) -> Bool {
        url.scheme?.lowercased() == redirectScheme
            && url.host()?.lowercased() == redirectHost
            && url.path() == redirectPath
    }

    private static func authorizeURL(base: String, state: String) -> URL {
        var components = URLComponents(string: base)!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "approval_prompt", value: "auto"),
            URLQueryItem(name: "scope", value: requestedScopes.joined(separator: ",")),
            URLQueryItem(name: "state", value: state),
        ]
        return components.url!
    }
}
