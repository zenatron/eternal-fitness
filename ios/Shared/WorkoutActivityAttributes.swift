import ActivityKit
import Foundation

/// The Live Activity shown while a workout runs: on the Lock Screen and in the
/// Dynamic Island. It carries only what a glance needs — which lift is next,
/// how far through the workout you are, and the rest countdown when one runs.
nonisolated struct WorkoutActivityAttributes: ActivityAttributes, Sendable {
    nonisolated struct ContentState: Codable, Hashable, Sendable {
        /// Name of the exercise with work left, or nil when everything is done.
        var currentExercise: String?
        /// "10 × 135 lbs" for the next set, if there is one.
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
        /// From the Watch, while it records alongside. Optional so state from
        /// an older build decodes.
        var heartRate: Int? = nil
        var activeCalories: Int? = nil

        /// Whether a rest countdown is running, as of when this is drawn.
        var isResting: Bool { restEndsAt.map { $0 > .now } ?? false }
    }

    var workoutName: String
    /// The person's accent, as its dark-appearance 0xRRGGBB: the extension
    /// cannot read the app's settings, and the Lock Screen and Dynamic Island
    /// are dark. Optional so an activity started by an older build decodes.
    var accentHex: UInt32?
}

extension WorkoutActivityAttributes {
    /// Forge amber when the activity carries no accent.
    nonisolated var accentRGB: (red: Double, green: Double, blue: Double) {
        let hex = accentHex ?? 0xED7B16
        return (Double((hex >> 16) & 0xFF) / 255, Double((hex >> 8) & 0xFF) / 255, Double(hex & 0xFF) / 255)
    }
}
