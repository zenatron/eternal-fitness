import ActivityKit
import Foundation

/// The Live Activity shown while a workout runs: on the Lock Screen and in the
/// Dynamic Island. It carries only what a glance needs — which lift is next,
/// how far through the workout you are, and the rest countdown when one runs.
nonisolated struct WorkoutActivityAttributes: ActivityAttributes, Sendable {
    nonisolated struct ContentState: Codable, Hashable, Sendable {
        /// Name of the exercise with work left, or nil when everything is done.
        var currentExercise: String?
        /// "135 lbs × 10" for the next set, if there is one.
        var nextSet: String?
        var completedSets: Int
        var totalSets: Int
        /// When the rest countdown ends. Nil when no rest is running.
        var restEndsAt: Date?
        /// Start of the running timer segment, shifted back by time already
        /// trained, so `Text(timerInterval:)` counts the real elapsed time.
        /// Nil while paused.
        var elapsedOrigin: Date?
        /// Elapsed seconds frozen at the moment of pausing.
        var pausedElapsed: Int
    }

    var workoutName: String
}
