import Foundation

// Read-only payloads. Field names follow the server routes one-for-one.

/// A workout on the schedule, not done yet, so it has no totals.
nonisolated struct PlannedWorkout: Decodable, Hashable, Identifiable, Sendable {
    var id: String
    var scheduledAt: Date?
    var notes: String?
    var workoutTemplateId: String?
    var workoutTemplate: SessionSummary.TemplateRef?

    var title: String { workoutTemplate?.name ?? "Workout" }
}

nonisolated struct Dashboard: Decodable, Sendable {
    struct ActivityDay: Decodable, Hashable, Sendable { var date: String; var completed: Bool }
    struct Activity: Decodable, Hashable, Identifiable, Sendable {
        var id: String
        var title: String
        var completedAt: Date?
        var volumeLabel: String?
        /// The raw figure; older servers send only the label.
        var volume: Double?
        /// From a linked Watch workout.
        var activeCalories: Double?
    }
    struct WeightProgress: Decodable, Sendable {
        var current: Double
        var goal: Double
        var unit: String
        var startingWeight: Double?
        var percentage: Double?
        var remaining: Double
        var direction: String
        var reached: Bool
    }
    struct Progress: Decodable, Sendable {
        var workoutsCompleted: Int
        /// This calendar month's; older servers send only the lifetime total.
        var workoutsThisMonth: Int?
        var personalRecords: Int
        var weightProgress: WeightProgress
    }
    struct Volume: Decodable, Sendable { var amount: Double; var unit: String; var percentIncrease: Double? }
    struct Stats: Decodable, Sendable {
        var totalWorkouts: Int
        var hoursTrained: Double
        var totalExercises: Int
        var activeWeeks: Int
        var totalVolume: Volume
    }

    var activityData: [ActivityDay]
    /// Days the forge has stayed lit, rest days included.
    var streak: Int
    /// 0…1. Each workout adds heat; it halves every 52 hours.
    var forgeHeat: Double?
    /// When the forge goes out if nothing stokes it; nil when it already has.
    var forgeCoolsAt: Date?
    var progress: Progress
    var recentActivity: [Activity]
    var upcomingWorkouts: [PlannedWorkout]?
    var stats: Stats
    var totalPoints: Int
    var level: Int
}

nonisolated enum ProgressPeriod: String, CaseIterable, Identifiable, Sendable {
    case week = "7d", month = "30d", quarter = "90d", year = "1y", all = "all"
    var id: String { rawValue }
    var label: String {
        switch self {
        case .week: "7D"; case .month: "30D"; case .quarter: "90D"; case .year: "1Y"; case .all: "All"
        }
    }
}

nonisolated struct ProgressReport: Decodable, Sendable {
    struct Period: Decodable, Sendable { var label: String; var start: Date?; var end: Date?; var groupBy: String }
    struct Metric: Decodable, Sendable { var value: Double; var change: Double; var isNew: Bool }
    struct Summary: Decodable, Sendable {
        var workouts: Metric
        var volume: Metric
        var hours: Metric
        var distance: Metric
        var sets: Metric
        /// Active calories from linked Watch workouts; nil on older servers.
        var calories: Calories?
    }
    struct Calories: Decodable, Sendable { var value: Double; var change: Double; var isNew: Bool; var measured: Int }
    struct Bucket: Decodable, Hashable, Identifiable, Sendable {
        var date: String
        var workouts: Int
        var volume: Double
        var hours: Double
        var distance: Double
        var id: String { date }
    }
    struct TopExercise: Decodable, Hashable, Identifiable, Sendable {
        var name: String; var volume: Double; var sets: Int; var sessions: Int
        var id: String { name }
    }
    var period: Period
    var summary: Summary
    var frequency: [Bucket]
    var topExercises: [TopExercise]
}

nonisolated enum InsightsPeriod: String, CaseIterable, Identifiable, Sendable {
    case quarter = "90d", half = "180d", year = "1y", all = "all"
    var id: String { rawValue }
    var label: String {
        switch self { case .quarter: "3M"; case .half: "6M"; case .year: "1Y"; case .all: "All" }
    }
}

nonisolated struct StrengthInsights: Decodable, Sendable {
    struct Point: Decodable, Hashable, Sendable { var day: String; var e1rm: Double; var weight: Double; var reps: Int }
    struct ExerciseTrend: Decodable, Hashable, Identifiable, Sendable {
        var key: String
        var name: String
        var region: String?
        var points: [Point]
        var start: Double
        var current: Double
        var best: Double
        var bestDay: String
        var change: Double?
        var perWeek: Double?
        var status: String
        var sessions: Int
        var lastDay: String
        var lastBestDay: String?
        var daysSinceBest: Int?
        var stalled: Bool?
        var id: String { key }
        /// Sessions logged after the last new best.
        var sessionsSinceBest: Int {
            guard let lastBestDay else { return 0 }
            return points.filter { $0.day > lastBestDay }.count
        }
        /// A new best of any kind in the last week, on a lift with a history.
        var bestThisWeek: Bool { status != "new" && (daysSinceBest ?? .max) < 7 }
    }
    struct WeekValue: Decodable, Hashable, Sendable { var week: String; var value: Double? }
    struct RegionTrend: Decodable, Hashable, Identifiable, Sendable {
        var region: String
        var label: String
        var index: [WeekValue]
        var change: Double?
        var exercises: [String]
        var weeklySets: [WeekValue]
        var recentSetsPerWeek: Double
        /// Older servers send only the four-week mean.
        var lastSevenDaysSets: Double?
        var setsThisWeek: Double { lastSevenDaysSets ?? recentSetsPerWeek }
        var id: String { region }
    }
    var period: String
    var weeks: [String]
    var exercises: [ExerciseTrend]
    var regions: [RegionTrend]
}

nonisolated struct RecordList: Decodable, Sendable {
    struct Record: Decodable, Hashable, Identifiable, Sendable {
        var exerciseKey: String
        var exerciseName: String
        var type: String
        var value: Double
        var achievedAt: Date?
        var reps: Int?
        var weight: Double?
        var sessionId: String?
        var id: String { "\(exerciseKey)|\(type)" }
    }
    var records: [Record]
    var total: Int?
}

/// A cheer for a finished workout.
nonisolated struct Reaction: Decodable, Hashable, Identifiable, Sendable {
    enum Kind: String, Codable, CaseIterable, Identifiable, Sendable {
        case fire, strong, clap
        var id: String { rawValue }
        var label: String {
            switch self { case .fire: "On fire"; case .strong: "Strong"; case .clap: "Well done" }
        }
        var symbol: String {
            switch self { case .fire: "flame.fill"; case .strong: "dumbbell.fill"; case .clap: "hands.clap.fill" }
        }
    }
    var userId: String
    var name: String
    var kind: Kind
    var id: String { userId }

    /// "Ana", "Ana and Ben", "Ana, Ben, and 3 others".
    static func names(_ reactions: [Reaction]) -> String {
        let first = reactions.prefix(2).map { $0.name.split(separator: " ").first.map(String.init) ?? $0.name }
        let more = reactions.count - first.count
        return (first + (more > 0 ? [more == 1 ? "1 other" : "\(more) others"] : [])).formatted(.list(type: .and))
    }
}

nonisolated struct Leaderboard: Decodable, Sendable {
    struct Entry: Decodable, Hashable, Identifiable, Sendable {
        var rank: Int
        var userId: String
        var name: String?
        var points: Int
        var level: Int
        var totalWorkouts: Int
        var isCurrentUser: Bool
        /// The last seven days; absent from servers older than the crew redesign.
        var weekXp: Int?
        var weekWorkouts: Int?
        var recent: [Date]?
        /// Their picture; a path on the server, or the sign-in provider's address.
        var avatarUrl: String?
        /// Their newest workout this week, and who cheered it.
        var latest: Latest?
        var id: String { userId }
    }
    struct Latest: Decodable, Hashable, Sendable {
        var sessionId: String
        var at: Date
        var reactions: [Reaction]
    }
    var leaderboard: [Entry]
    var currentUserRank: Int?
}

nonisolated struct Profile: Decodable, Sendable {
    var id: String
    var email: String
    var name: String?
    var age: Int?
    var gender: String?
    var height: Double?
    var weight: Double?
    var useMetric: Bool
    var accentTheme: String?
    var timeZone: String?
    var weightGoal: Double?
    var startingWeight: Double?
    var points: Int
    var createdAt: Date?
    var image: String?
    var avatarUrl: String?
    var workoutsCompleted: Int?
}

nonisolated struct AchievementsPayload: Decodable, Sendable {
    struct Achievement: Decodable, Hashable, Identifiable, Sendable {
        var id: String
        var category: String
        var name: String
        var description: String
        var imperialDescription: String?
        var tier: String
        var requirement: Double
        var icon: String?
        var points: Int
        var isUnlocked: Bool
        var progress: Double?
        var progressPercentage: Double?
    }
    var achievements: [String: [Achievement]]
    var unlockedCount: Int
    var totalCount: Int
}

nonisolated struct ExerciseHistory: Decodable, Sendable {
    struct PR: Decodable, Sendable {
        var value: Double
        var reps: Int?
        var weight: Double?
        var sets: Int?
        var achievedAt: Date?
    }
    struct Records: Decodable, Sendable {
        var maxWeight: PR?
        var maxVolume: PR?
        var maxOneRepMax: PR?
    }
    struct BestSet: Decodable, Hashable, Sendable { var weight: Double; var reps: Int }
    struct Point: Decodable, Hashable, Identifiable, Sendable {
        var sessionId: String
        var performedAt: Date
        var oneRepMax: Double?
        var bestSet: BestSet?
        var heaviest: Double
        var volume: Double
        var sets: Int
        var totalReps: Int
        var duration: Double?
        var distance: Double?
        var id: String { sessionId }
    }
    var exerciseKey: String
    var name: String
    var muscles: [String]
    var equipment: [String]
    var exerciseType: String
    var personalRecords: Records?
    var history: [Point]
}

nonisolated struct LastPerformance: Decodable, Hashable, Sendable {
    struct SetValue: Decodable, Hashable, Sendable { var reps: Int?; var weight: Double?; var duration: Double?; var distance: Double? }
    var exerciseKey: String
    var performedAt: Date?
    var sets: [SetValue]
    var bestWeight: Double?
}

extension LastPerformance {
    /// "8 × 135 lbs, 8 × 135 lbs" for lifts; "20 min · 2.1 mi" for cardio.
    func summary(cardio: Bool, metric: Bool, limit: Int = 4) -> String {
        let parts = sets.prefix(limit).map { s in
            if cardio {
                var bits: [String] = []
                if let d = s.duration, d > 0 { bits.append(Format.duration(seconds: d)) }
                if let m = s.distance, m > 0 { bits.append(Format.distance(meters: m, metric: metric)) }
                return bits.joined(separator: " · ")
            }
            return Format.set(weight: s.weight, reps: s.reps, metric: metric)
        }.filter { !$0.isEmpty }
        return parts.isEmpty ? "—" : parts.joined(separator: ", ")
    }
}

nonisolated struct LastPerformancePayload: Decodable, Sendable {
    var performances: [String: LastPerformance]
}

nonisolated struct RecoveryPayload: Decodable, Sendable {
    struct Event: Decodable, Sendable { var sessionId: String; var at: Date; var load: [String: Double] }
    var events: [Event]
}

nonisolated struct LibraryExercise: Decodable, Hashable, Identifiable, Sendable {
    var key: String
    var name: String
    var muscles: [String]
    var equipment: [String]
    var perSide: Bool
    var exerciseType: String
    var barbell: Bool
    var defaultBar: String
    var regions: [String: Double]
    /// Stable id that survives a rename; absent from servers before it existed.
    var slug: String?
    /// Set for exercises the person added themselves.
    var customId: String?
    var id: String { key }
    var isCardio: Bool { exerciseType == "cardio" }
    var isCustom: Bool { customId != nil }
}

nonisolated struct LibraryPayload: Decodable, Sendable { var exercises: [LibraryExercise] }
nonisolated struct CreatedExercise: Decodable, Sendable { var exercise: LibraryExercise }
