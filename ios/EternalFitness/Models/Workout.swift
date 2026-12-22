import Foundation

// Mirrors src/types/workout.ts. Optional wherever the server's JSON may omit a
// key, because templates written by older builds do.

/// `targetReps` is either a number or a `{ min, max }` range.
nonisolated enum RepTarget: Codable, Hashable, Sendable {
    case exact(Int)
    case range(min: Int, max: Int)

    var low: Int {
        switch self { case .exact(let n): n; case .range(let min, _): min }
    }

    var label: String {
        switch self {
        case .exact(let n): "\(n)"
        case .range(let a, let b): "\(a)–\(b)"
        }
    }

    private struct Range: Codable { let min: Int; let max: Int }

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let n = try? c.decode(Double.self) { self = .exact(Int(n.rounded())) }
        else { let r = try c.decode(Range.self); self = .range(min: r.min, max: r.max) }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .exact(let n): try c.encode(n)
        case .range(let a, let b): try c.encode(Range(min: a, max: b))
        }
    }
}

nonisolated struct TemplateSet: Codable, Hashable, Identifiable, Sendable {
    var id: String
    var type: String = "standard"
    var targetReps: RepTarget?
    var targetWeight: Double?
    var targetDuration: Double?
    var targetDistance: Double?
    var targetRpe: Double?
    var restTime: Double?
    var notes: String?
}

nonisolated struct TemplateExercise: Codable, Hashable, Identifiable, Sendable {
    var id: String
    var exerciseKey: String
    var name: String
    var muscles: [String] = []
    var equipment: [String] = []
    var perSide: Bool?
    var sets: [TemplateSet]
    var instructions: String?
    var restBetweenSets: Double?
    var tempo: String?
    var rpeTarget: Double?
}

nonisolated struct TemplateMetadata: Codable, Hashable, Sendable {
    var name: String
    var description: String?
    var tags: [String]?
    var estimatedDuration: Double?
    var difficulty: String?
    var workoutType: String?
    var targetMuscleGroups: [String]?
    var equipment: [String]?
    var notes: String?
}

nonisolated struct TemplateData: Codable, Hashable, Sendable {
    var metadata: TemplateMetadata
    var exercises: [TemplateExercise]
    var structure: JSONValue?
    var progression: JSONValue?
}

nonisolated struct WorkoutTemplate: Codable, Hashable, Identifiable, Sendable {
    var id: String
    var name: String
    var description: String?
    var favorite: Bool
    var createdAt: Date?
    var updatedAt: Date?
    var workoutData: TemplateData?
    var totalVolume: Double
    var estimatedDuration: Double
    var exerciseCount: Int
    var difficulty: String
    var workoutType: String
    var tags: [String]?

    var exercises: [TemplateExercise] { workoutData?.exercises ?? [] }
    var setCount: Int { exercises.reduce(0) { $0 + $1.sets.count } }
}

// MARK: - Performance

nonisolated struct PerformedSet: Codable, Hashable, Sendable {
    var setId: String
    var actualReps: Int?
    var actualWeight: Double?
    var actualDuration: Double?
    var actualDistance: Double?
    var actualRpe: Double?
    var restTime: Double?
    var completed: Bool
    var skipped: Bool?
    var notes: String?

    var isSkipped: Bool { skipped ?? false }
    var isDone: Bool { completed && !isSkipped }

    enum CodingKeys: String, CodingKey {
        case setId, actualReps, actualWeight, actualDuration, actualDistance, actualRpe, restTime, completed, skipped, notes
    }

    init(setId: String, actualReps: Int? = nil, actualWeight: Double? = nil, actualDuration: Double? = nil, actualDistance: Double? = nil, completed: Bool = false) {
        self.setId = setId
        self.actualReps = actualReps
        self.actualWeight = actualWeight
        self.actualDuration = actualDuration
        self.actualDistance = actualDistance
        self.completed = completed
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        setId = try c.decode(String.self, forKey: .setId)
        // Older web builds stored reps from a number input as a float.
        actualReps = (try? c.decodeIfPresent(Double.self, forKey: .actualReps)).flatMap { $0.map { Int($0.rounded()) } }
        actualWeight = try c.decodeIfPresent(Double.self, forKey: .actualWeight)
        actualDuration = try c.decodeIfPresent(Double.self, forKey: .actualDuration)
        actualDistance = try c.decodeIfPresent(Double.self, forKey: .actualDistance)
        actualRpe = try c.decodeIfPresent(Double.self, forKey: .actualRpe)
        restTime = try c.decodeIfPresent(Double.self, forKey: .restTime)
        completed = (try? c.decode(Bool.self, forKey: .completed)) ?? false
        skipped = try c.decodeIfPresent(Bool.self, forKey: .skipped)
        notes = try c.decodeIfPresent(String.self, forKey: .notes)
    }
}

nonisolated struct ExercisePerformance: Codable, Hashable, Sendable {
    var exerciseKey: String
    var perSide: Bool?
    var sets: [PerformedSet]
    var exerciseNotes: String?
    var totalVolume: Double?
    var averageRpe: Double?
}

// MARK: - Active session (userStats.activeWorkoutData)

nonisolated struct ActiveSession: Codable, Hashable, Sendable {
    var templateId: String
    var templateName: String
    var originalTemplate: TemplateData
    var modifiedTemplate: TemplateData?
    var startedAt: Date?
    var performance: [String: ExercisePerformance]
    var exerciseProgress: JSONValue?
    var sessionNotes: String?
    var isTimerActive: Bool?
    var accumulatedSeconds: Double?
    var segmentStartedAt: Date?
    var lastPauseTime: Date?
    var pausedTime: Double?
    var version: Int?

    var template: TemplateData { modifiedTemplate ?? originalTemplate }
}

nonisolated struct ActiveSessionEnvelope: Decodable, Sendable {
    let activeSession: ActiveSession?
}

nonisolated struct CompletionResult: Decodable, Sendable {
    struct Achievements: Decodable, Sendable {
        var newAchievements: [String]?
        var pointsAwarded: Double?
    }
    struct NewPR: Decodable, Hashable, Sendable {
        var exerciseName: String
        var type: String
        var value: Double
        var reps: Int?
        var weight: Double?
        /// The first time this was measured for the exercise: it sets the
        /// mark rather than beating one, so it isn't shown as a record.
        var baseline: Bool?
    }
    struct Created: Decodable, Sendable { var id: String }

    var session: Created?
    var achievements: Achievements?
    var newPRs: [NewPR]?
    var workoutXP: Double?
    var totalAwarded: Double?
    var deduplicated: Bool?
}

// MARK: - Logged sessions

nonisolated struct SessionSummary: Decodable, Hashable, Identifiable, Sendable {
    struct TemplateRef: Decodable, Hashable, Sendable { var id: String; var name: String }
    var id: String
    var completedAt: Date?
    var scheduledAt: Date?
    var duration: Double?
    var notes: String?
    var totalVolume: Double
    var totalSets: Int
    var totalExercises: Int
    var workoutTemplateId: String?
    var snapshotName: String?
    var workoutTemplate: TemplateRef?
    var healthWorkoutId: String?
    var healthSource: String?
    var activeCalories: Double?
    var healthMetrics: HealthLinker.MetricsPayload?

    var title: String { workoutTemplate?.name ?? snapshotName ?? "Quick workout" }
}

nonisolated struct SessionPage: Decodable, Sendable {
    var sessions: [SessionSummary]
    var nextCursor: String?
}

nonisolated struct SessionPerformanceData: Codable, Hashable, Sendable {
    var templateSnapshot: TemplateData?
    var performance: [String: ExercisePerformance]
}

nonisolated struct SessionDetail: Decodable, Hashable, Identifiable, Sendable {
    var id: String
    var completedAt: Date?
    var scheduledAt: Date?
    var duration: Double?
    var notes: String?
    var totalVolume: Double
    var totalSets: Int
    var totalExercises: Int
    var performanceData: SessionPerformanceData?
    var workoutTemplateId: String?
    var snapshotName: String?
    var workoutTemplate: SessionSummary.TemplateRef?
    var healthWorkoutId: String?
    var healthSource: String?
    var activeCalories: Double?
    var avgHeartRate: Double?
    var maxHeartRate: Double?
    /// The linked workout's distance, climb, cadence and power, for cardio.
    var healthMetrics: HealthLinker.MetricsPayload?
    /// Cheers from the crew; nil on older servers.
    var reactions: [Reaction]?

    var title: String { workoutTemplate?.name ?? snapshotName ?? performanceData?.templateSnapshot?.metadata.name ?? "Quick workout" }

    /// Exercises in the order the snapshot lists them, each paired with what was done.
    var orderedExercises: [(id: String, name: String, performance: ExercisePerformance)] {
        guard let data = performanceData else { return [] }
        var out: [(String, String, ExercisePerformance)] = []
        var seen = Set<String>()
        for ex in data.templateSnapshot?.exercises ?? [] {
            if let p = data.performance[ex.id] { out.append((ex.id, ex.name, p)); seen.insert(ex.id) }
        }
        for (id, p) in data.performance.sorted(by: { $0.key < $1.key }) where !seen.contains(id) {
            out.append((id, p.exerciseKey, p))
        }
        return out
    }
}
