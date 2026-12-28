import Foundation

// What `StravaClient` hands features (TCA.md §4.15, PRD §8.12). These are Cyclometer's shapes, not
// Strava's: `StravaWire` decodes Strava's JSON and maps it here, so the efforts and segments cached
// on `Ride` and `Route` (DataModel.md §3.8.1) don't change when Strava's answers do.

/// A ride to upload: its GPX (§8.7), gzipped by the client, with the name and description from S10.
struct StravaUpload: Equatable, Sendable {
    var gpx: Data
    var name: String
    var description: String?
    /// The ride's UUID. Strava doesn't use it to catch a second upload of the same file, but its
    /// activity carries it (as `<uuid>.gpx`), so an upload whose answer was lost can be found (#663).
    var externalID: String
    /// Ridden on a trainer (`IndoorRide`): Strava marks the activity as indoor.
    var isTrainer = false
}

/// The id Strava gives an upload, polled until the activity exists.
struct StravaUploadID: Hashable, Codable, Sendable, RawRepresentable {
    var rawValue: String
}

/// Where an upload stands (`GET /uploads/:id`).
enum StravaUploadStatus: Equatable, Sendable {
    /// Strava hasn't finished processing the file.
    case processing
    /// Processed into this activity.
    case ready(activityID: String)
    /// The ride is already on Strava, as this activity (often imported from Apple Health). Recorded
    /// as synced with it (PRD §8.12).
    case duplicate(activityID: String)
    /// Strava couldn't process the file, or deleted the activity. `reason` is Strava's text, for
    /// the log.
    case failed(reason: String)
}

/// One of the rider's activities (`GET /athlete/activities`): enough to find a ride's own upload
/// by the `external_id` it was sent with (#663).
struct StravaActivitySummary: Equatable, Sendable {
    var activityID: String
    /// What the upload was sent with, as Strava keeps it; nil for an activity recorded in Strava.
    var externalID: String?

    /// The activity Strava made from this ride's upload. Matched as a prefix, case aside: Strava
    /// keeps the id with `.gpx` added, `<uuid>.gpx`, not as sent (`StravaLiveTests.externalIDShapes`,
    /// 2026-11-29).
    func isUpload(of rideId: UUID) -> Bool {
        externalID?.lowercased().hasPrefix(rideId.uuidString.lowercased()) ?? false
    }
}

/// One segment effort Strava matched on a ride's activity. Cached as JSON on `Ride`
/// (DataModel.md §3.8.1).
struct StravaSegmentEffort: Codable, Equatable, Sendable {
    var effortID: String
    var segmentID: String
    var name: String
    var distanceMeters: Double
    var averageGradePercent: Double
    var elapsedSeconds: Int
    /// The track point the effort starts at, which orders the list by the ride.
    var startIndex: Int
    /// 0 = uncategorized … 5 = HC. S20 lists ride-derived segments too.
    var climbCategory: Int
    /// The segment's start and end: S20 keeps a segment only when both lie within 30 m of the route.
    var startLatitude: Double
    var startLongitude: Double
    var endLatitude: Double
    var endLongitude: Double
    /// 1–3: the rider's best, second and third times on the segment.
    var prRank: Int?
    /// 1–10 on the segment's leaderboard.
    var komRank: Int?
    /// Strava's `hidden` flag: `include_all_efforts` returns efforts that Strava's own activity page
    /// hides. Cached as Strava sent it; S15 leaves them out too (#633).
    var isHidden: Bool
}

/// One segment on a route from Strava (`GET /routes/:id`). Cached as JSON on `Route`
/// (DataModel.md §3.8.1).
struct StravaRouteSegment: Codable, Equatable, Sendable {
    var segmentID: String
    var name: String
    var distanceMeters: Double
    var averageGradePercent: Double
    /// 0 = uncategorized … 5 = HC.
    var climbCategory: Int
    /// Strava's route answer doesn't carry it, so `StravaClient` leaves it nil. Unused: S20's
    /// segments were dropped (#637), and S15 doesn't show a best time (#633).
    var bestElapsedSeconds: Int?
    var bestDate: Date?
}

/// A row in the rider's Strava routes (`GET /athletes/:id/routes`).
struct StravaRouteSummary: Equatable, Sendable, Identifiable {
    var routeID: String
    var name: String
    var distanceMeters: Double
    var elevationGainMeters: Double
    /// Strava's route type and subtype, passed through: the values aren't documented, so the
    /// browser (#634) decides which are rides.
    var type: Int
    var subType: Int?
    var isPrivate: Bool
    var isStarred: Bool
    var updatedAt: Date?
    /// Strava's encoded summary polyline (`map.summary_polyline`), drawn as the row's thumbnail
    /// on S19's Strava tab (#634). Decoded by `EncodedPolyline`.
    var summaryPolyline: String? = nil

    var id: String { routeID }

    /// Strava's route type for a ride (2 is a run). The browser lists rides only (UX.md §S19).
    static let rideType = 1
}

/// A route with its segments (`GET /routes/:id`).
struct StravaRouteDetail: Equatable, Sendable {
    var summary: StravaRouteSummary
    var segments: [StravaRouteSegment]
}

/// The connected athlete (`GET /athlete`), for S12.1's card. Fetched each time S12.1 appears and
/// never stored (PRD §8.12).
struct StravaAthlete: Equatable, Sendable {
    /// The athlete's name as the rider's locale writes it; nil when Strava has none.
    var name: String?
    /// The profile photo; nil when the athlete has none and Strava answers its default avatar.
    var photoURL: URL?

    init(name: String?, photoURL: URL?) {
        self.name = name
        self.photoURL = photoURL
    }

    /// From Strava's name fields. Blank parts count as missing, so a name of spaces is nil.
    init(firstName: String?, lastName: String?, photoURL: URL?) {
        let name = PersonNameComponents(givenName: firstName, familyName: lastName)
            .formatted()
            .trimmingCharacters(in: .whitespaces)
        self.init(name: name.isEmpty ? nil : name, photoURL: photoURL)
    }
}

/// One of the rider's Strava bikes (`GET /athlete`), for gear once Multi-bike lands.
struct StravaGear: Equatable, Sendable, Identifiable {
    var gearID: String
    var name: String
    var isPrimary: Bool
    var distanceMeters: Double

    var id: String { gearID }
}

/// Why a Strava request failed. A missing or disconnected account throws `StravaAuthError`
/// instead, from the token.
enum StravaError: Error, Equatable {
    /// Strava refused the request for the app's rate limit, which every rider shares (PRD §8.12).
    /// Nothing should call Strava again before `until`.
    case rateLimited(until: Date)
    /// Strava answered 401 again after the token was refreshed: most likely the request needs a
    /// scope the rider didn't grant.
    case unauthorized
    /// Any other status outside 2xx.
    case http(status: Int)
    /// A 2xx answer that doesn't decode.
    case invalidResponse
}
