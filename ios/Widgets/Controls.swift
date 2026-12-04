import AppIntents
import SwiftUI
import WidgetKit

/// Control Center, Lock Screen and Action button controls.
struct OpenWorkoutControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.eternalfitness.app.open-workout") {
            ControlWidgetButton(action: OpenWorkoutIntent()) {
                Label("Workout", systemImage: "flame.fill")
            }
        }
        .displayName("Open workout")
        .description("Opens the workout in progress, or your workouts when none is running.")
    }
}

/// Ticks off the next set without opening anything: on the Action button it
/// logs a set with the phone still in a pocket.
struct DoneSetControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.eternalfitness.app.done-set") {
            ControlWidgetButton(action: CompleteNextSetIntent()) {
                Label("Done set", systemImage: "checkmark.circle.fill")
            }
        }
        .displayName("Done set")
        .description("Ticks off the next set of the workout in progress, with the weight and reps it shows.")
    }
}
