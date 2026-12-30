#if DEBUG && targetEnvironment(simulator)
import ComposableArchitecture
import Foundation
import MapKit
import SwiftUI

/// Runs the app on a recorded ride instead of the sensors, for App Store captures (#655,
/// `scripts/app-store-screenshots.sh`).
///
///     -replayRide cruise -replayFile <GPX on the Mac> -replayScreen dashboard1 -replayReady <file>
///
/// Simulator only. The stores are in memory and empty but for the ride, and the launch sweep removes
/// every ride export no store names (#346), so on a rider's phone this could cost them their files.
struct Replay: Sendable {
    /// What to put on screen.
    enum Screen: String, CaseIterable, Sendable {
        case dashboard1, dashboard2, addWidget, startSheet, rideDetail, routeDetail

        /// The ride in progress is on screen, rather than over and in the history.
        var isRiding: Bool {
            switch self {
            case .dashboard1, .dashboard2, .addWidget: true
            case .startSheet, .rideDetail, .routeDetail: false
            }
        }
    }

    static let rideId = UUID(uuidString: "00000000-0000-0000-0000-000000000655")!
    static let finishedRideId = UUID(uuidString: "00000000-0000-0000-0000-000000000656")!
    static let rideName = "Blue Ridge Parkway"

    let moment: ReplayMoment
    let screen: Screen
    let ride: ReplayRide
    /// Written once the screen is up and time has stopped, with the numbers on it.
    let readyFile: URL?
    let clock: ReplayClock
    /// Seconds the clock runs: with no ride in progress there is nothing to play.
    let playing: TimeInterval
    /// Where in the ride the replay starts, in seconds.
    var startsAt: TimeInterval { moment.holdsAt - playing }

    /// When the ride started, so that the moment falls at 9:41, as the status bar reads.
    var startedAt: Date { clock.startDate.addingTimeInterval(-startsAt) }

    /// The end from the start: these views redraw on the system's minute, which may never come.
    static let timelineNow: TimelineNow = {
        guard let end = current?.clock.endDate else { return TimelineNow() }
        return TimelineNow { _ in end }
    }()

    /// Where W8's map looks during a replay: at the rider when time stops, turned the way they are
    /// going. The simulator has no compass, so MapKit's own heading-up follow stays north-up there.
    /// MapKit clamps the pitch to what the distance allows, as it does when following.
    @MainActor static let mapPosition: MapCameraPosition? = {
        guard let replay = current,
              let index = replay.ride.seconds.lastIndex(where: { $0.offset <= replay.moment.holdsAt })
        else { return nil }
        let second = replay.ride.seconds[index]
        return .camera(MapCamera(
            centerCoordinate: CLLocationCoordinate2D(latitude: second.latitude, longitude: second.longitude),
            distance: 1_600, heading: replay.ride.course(at: index), pitch: LiveMapCamera.navigationPitchDegrees
        ))
    }()

    /// The launch's replay. Nil without `-replayRide`. A bad argument stops the launch: a capture of
    /// anything else would look like it worked.
    static let current: Replay? = {
        let arguments = UserDefaults.standard
        guard let name = arguments.string(forKey: "replayRide") else { return nil }
        guard let moment = ReplayMoment(rawValue: name) else { fatalError("No replay moment \(name)") }
        guard let screen = Screen(rawValue: arguments.string(forKey: "replayScreen") ?? "dashboard1") else {
            fatalError("Unknown -replayScreen")
        }
        guard let path = arguments.string(forKey: "replayFile") else { fatalError("-replayFile is missing") }
        do {
            let ride = try ReplayRide(gpx: GPXParsing.parse(Data(contentsOf: URL(filePath: path))))
            return Replay(
                moment: moment, screen: screen, ride: ride,
                readyFile: arguments.string(forKey: "replayReady").map { URL(filePath: $0) }
            )
        } catch {
            fatalError("Can't replay \(path): \(error)")
        }
    }()

    init(moment: ReplayMoment, screen: Screen, ride: ReplayRide, readyFile: URL?) {
        self.moment = moment
        self.screen = screen
        self.ride = ride
        self.readyFile = readyFile
        let heldAt = Calendar.current.date(
            from: DateComponents(year: 2026, month: 10, day: 16, hour: 9, minute: 41, second: 30)
        )!
        playing = screen.isRiding ? moment.playing : 1
        clock = ReplayClock(startDate: heldAt.addingTimeInterval(-playing), playing: .seconds(playing))
    }
}
#endif
