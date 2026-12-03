import AppIntents
import SwiftUI
import WidgetKit

// Control Center, Lock Screen and Action Button controls (PRD §8.11, #528). Both run their intent
// in the app's process, where the store is: the extension only shows the button.
//
// A control's `kind` is where iOS stores the rider's Control Center, Lock Screen and Action Button
// placement. Never change one once it has shipped, or every placement of that control is lost.
//
// No End Ride control: one stray tap must not end a ride (§8.11).

/// Opens the Start Sheet, or the ride if one is in progress.
struct StartRideControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "xyz.acmeapps.ride.control.start-ride") {
            ControlWidgetButton(action: OpenStartSheetIntent()) {
                // The app's own symbol, as on the Rides tab and the Live Activity. A control draws
                // one monochrome symbol, so the app icon itself can't go here.
                Label("Start Ride", image: "cyclometer.rider")
            }
        }
        .displayName("Start Ride")
        .description("Opens the Start Sheet. With a ride in progress, opens the ride.")
    }
}

/// One press pauses a moving ride or resumes a paused one. A button, not a toggle: a toggle's
/// value comes from the extension, which can't see the ride (§8.11).
struct PauseResumeRideControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "xyz.acmeapps.ride.control.pause-resume-ride") {
            ControlWidgetButton(action: ToggleRidePauseIntent()) {
                Label("Pause or Resume Ride", systemImage: "playpause.fill")
            }
        }
        .displayName("Pause or Resume Ride")
        .description("Pauses a moving ride, or resumes a paused one.")
    }
}
