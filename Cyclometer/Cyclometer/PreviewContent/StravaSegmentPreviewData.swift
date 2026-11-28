import Foundation

// Sample efforts for S15's Strava Segments row and S15.1's previews (#633).

extension StravaSegmentEffort {
    /// A sample effort for previews.
    static func sample(
        _ index: Int, name: String, distanceMeters: Double = 1_200, grade: Double = 4.5,
        elapsedSeconds: Int = 274, prRank: Int? = nil, komRank: Int? = nil, isHidden: Bool = false
    ) -> StravaSegmentEffort {
        StravaSegmentEffort(
            effortID: "e\(index)", segmentID: "s\(index)", name: name, distanceMeters: distanceMeters,
            averageGradePercent: grade, elapsedSeconds: elapsedSeconds, startIndex: index * 100,
            climbCategory: 0, startLatitude: 0, startLongitude: 0, endLatitude: 0, endLongitude: 0,
            prRank: prRank, komRank: komRank, isHidden: isHidden, bestElapsedSeconds: nil, bestDate: nil
        )
    }

    static let samples: [StravaSegmentEffort] = [
        .sample(0, name: "Tunnel Road Climb", distanceMeters: 3_400, grade: 5.2, elapsedSeconds: 814, prRank: 1),
        .sample(1, name: "Grizzly Peak — Upper Section from the Steam Trains to the Lomas Cantadas Junction",
                distanceMeters: 2_100, grade: 6.8, elapsedSeconds: 655, prRank: 2, komRank: 4),
        .sample(2, name: "Skyline Sprint", distanceMeters: 450, grade: -0.4, elapsedSeconds: 41, komRank: 9),
        .sample(3, name: "Pinehurst Descent", distanceMeters: 1_800, grade: -5.1, elapsedSeconds: 155),
        .sample(4, name: "Wildcat Canyon", distanceMeters: 4_900, grade: 3.1, elapsedSeconds: 3_725, prRank: 3),
    ]
}
