import SwiftUI
import WidgetKit

/// The extension holds the ride's Live Activity (PRD §8.10) and two controls for Control Center,
/// the Lock Screen and the Action Button: Start Ride and Pause or Resume Ride (§8.11, #528). It has
/// no Home Screen widgets.
@main
struct CyclometerWidgetsBundle: WidgetBundle {
    var body: some Widget {
        RideLiveActivity()
        StartRideControl()
        PauseResumeRideControl()
    }
}
