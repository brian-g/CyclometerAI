import Foundation

/// A Strava scope the rider can untick on Strava's consent screen, with what it turns off
/// (PRD §8.12). Named at sign-in (#669), and on S12.1's Permissions section.
///
/// `read` can't be unticked, and `profile:read_all` serves only gear, which waits for Multi-bike,
/// so neither is listed. The quoted names are Strava's consent-screen labels.
struct StravaPermission: Equatable, Identifiable, Sendable {
    let scope: String
    let explanation: String
    /// A sign-in without it isn't saved (#669): uploading is what connecting Strava is for, and an
    /// account that can't would offer Strava on S10 and leave every ride sent there pending.
    var isRequired = false
    var id: String { scope }

    /// In the order the Permissions section and the sign-in alert list them.
    static let all: [StravaPermission] = [
        StravaPermission(scope: StravaConfig.uploadScope, explanation: "Uploads need “Upload your activities”.", isRequired: true),
        StravaPermission(scope: StravaConfig.privateActivitiesScope, explanation: "Segments on private rides need “View data about your private activities”."),
        StravaPermission(scope: StravaConfig.privateDataScope, explanation: "Private routes and segments need “View data about your private routes, segments, and events”."),
    ]

    static func missing(from granted: Set<String>) -> [StravaPermission] {
        all.filter { !granted.contains($0.scope) }
    }

    /// Whether a sign-in granting `granted` can be saved.
    static func grantsRequired(_ granted: Set<String>) -> Bool {
        !missing(from: granted).contains(where: \.isRequired)
    }
}
