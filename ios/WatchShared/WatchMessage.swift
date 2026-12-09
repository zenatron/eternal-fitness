import Foundation

/// What the phone and the Watch say to each other over a mirrored workout
/// session. Built into both apps; an unknown message decodes to nil and is
/// ignored, so either side can be a build ahead of the other.
nonisolated enum WatchMessage: Codable, Sendable {
    // Phone → Watch

    /// Once mirroring starts: which Eternal workout this is.
    case context(key: String, name: String)
    /// What to show: the next set, how far along, the rest countdown.
    case progress(WatchProgress)
    /// The Eternal workout finished; save the Watch's.
    case finish
    /// The Eternal workout was discarded; throw the Watch's away.
    case discard
    /// The Eternal timer paused or resumed.
    case pause
    case resume
    /// A workout started on the Watch could not be started on the phone.
    case startFailed(String)

    // Watch → Phone

    /// Sent once mirroring starts. A workout started on the Watch asks the
    /// phone to start the Eternal one: from a template, as one cardio
    /// exercise (a library key), or empty.
    case hello(startedOnWatch: Bool, templateId: String?, exerciseKey: String? = nil)
    /// Live heart rate (bpm) and active calories (kcal) so far.
    case metrics(heartRate: Double?, calories: Double?)
    /// Live distance, speed, climb, cadence and power, on a cardio workout.
    case cardio(WatchCardio)
    /// Buttons on the wrist.
    case completeSet
    /// Done on the wrist with the reps and weight as set there. Older phones
    /// ignore it, so the Watch only sends it when the progress offered them.
    case logSet(setId: String, reps: Int?, weight: Double?)
    /// Done on a cardio set from the wrist, with the Watch's whole-workout
    /// distance at that moment; the phone takes the set's share and its time.
    case logCardio(setId: String, distance: Double?)
    case skipRest
    case addRest
    case pausedOnWatch
    case resumedOnWatch
    /// The Watch's workout is saved to Health.
    case saved(WatchWorkoutResult)
    /// The Watch's workout was thrown away.
    case discarded

    /// Metadata key on the Watch's HKWorkout holding the phone's workout key,
    /// so it can be told apart from a workout started by hand.
    static let metadataKey = "EternalWorkoutKey"

    var data: Data? { try? JSONEncoder().encode(self) }

    init?(data: Data) {
        guard let message = try? JSONDecoder().decode(Self.self, from: data) else { return nil }
        self = message
    }
}

/// The workout as the Watch shows it.
nonisolated struct WatchProgress: Codable, Hashable, Sendable {
    /// Exercise with work left, nil when every set is done.
    var exercise: String?
    /// "135 lbs × 8" for the next set, when there is something to show.
    var detail: String?
    var done: Int
    var total: Int
    /// When the rest countdown ends; nil when none runs.
    var restEndsAt: Date?
    var paused: Bool
    /// The next set's numbers, for changing on the wrist before Done. Weight
    /// is in the lifter's units; nil weight means a bodyweight set, and no
    /// setId means the set can't be changed there (a timed set, or an older phone).
    var setId: String?
    var reps: Int?
    var weight: Double?
    var metric: Bool?
    /// "Set 2 of 4" within the exercise.
    var setNumber: Int?
    var setCount: Int?
    /// On a cardio set the phone times: when it started, shifted for pauses
    /// (nil while paused, with `cardioSeconds` frozen), and the Watch's
    /// distance when it started, so the set's own distance is the difference.
    var cardioSince: Date?
    var cardioSeconds: Double?
    var cardioDistanceBase: Double?
    /// The goal for the set, seconds and meters, when the template had one.
    var cardioGoalSeconds: Double?
    var cardioGoalDistance: Double?

    var isCardioSet: Bool { cardioSince != nil || cardioSeconds != nil }

    /// The set's running time at `now`.
    func cardioElapsed(at now: Date) -> Double {
        if let since = cardioSince { return max(0, now.timeIntervalSince(since)) }
        return cardioSeconds ?? 0
    }
}

/// How finely weight moves, from the weight itself: half pounds on a 15 lb
/// raise, five on a 225 squat. Each step is roughly 1–3% of the load.
nonisolated enum WeightStep {
    static func step(for weight: Double, metric: Bool) -> Double {
        if metric {
            switch weight { case ..<12: 0.5; case ..<40: 1; default: 2.5 }
        } else {
            switch weight { case ..<25: 0.5; case ..<80: 1; case ..<150: 2.5; default: 5 }
        }
    }
}

/// The Watch's finished workout, with what it measured. Carried over the
/// mirrored session so the phone can link it before Health has synced the
/// workout across.
nonisolated struct WatchWorkoutResult: Codable, Hashable, Sendable {
    var workoutId: String
    /// The phone's workout key, when the Watch received it.
    var key: String?
    var start: Date
    var end: Date
    /// Seconds recording, pauses excluded.
    var activeSeconds: Double
    var activeCalories: Double?
    var avgHeartRate: Double?
    var maxHeartRate: Double?
    /// What the Watch recorded it as, and the cardio it measured.
    var activity: WatchActivity? = nil
    /// Meters.
    var distance: Double? = nil
    var elevationGain: Double? = nil
    var avgCadence: Double? = nil
    var avgPower: Double? = nil
    var hasRoute: Bool? = nil
}

/// A template the Watch can start from, sent in the phone's application context.
nonisolated struct WatchTemplate: Codable, Hashable, Identifiable, Sendable {
    var id: String
    var name: String
    var exercises: Int

    static let contextKey = "templates"
}
