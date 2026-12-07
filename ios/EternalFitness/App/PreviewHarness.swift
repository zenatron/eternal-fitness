#if DEBUG
import SwiftUI

/// Debug builds only: opens one screen filled with sample data, with no server
/// or sign-in, so a design can be looked at in the simulator.
///
///     xcrun simctl launch booted com.eternalfitness.app -preview setEditor
///
/// Screens: setEditor, superset, finished. `-previewScroll bottom|center`
/// starts the finished screen scrolled, since a headless simulator can't swipe.
enum PreviewHarness {
    static var screen: String? { value(after: "-preview") }
    static var scrollAnchor: UnitPoint? {
        switch value(after: "-previewScroll") {
        case "bottom": .bottom
        case "center": .center
        default: nil
        }
    }

    private static func value(after flag: String) -> String? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    // MARK: Sample workout

    static let library = """
    {"exercises":[
     {"key":"cable_fly","name":"Cable Chest Flys","muscles":["chest"],"equipment":["cable"],"perSide":false,"exerciseType":"strength","barbell":false,"defaultBar":"none","regions":{"chest":1}},
     {"key":"incline_bench","name":"Incline Bench Press","muscles":["chest"],"equipment":["barbell"],"perSide":false,"exerciseType":"strength","barbell":true,"defaultBar":"olympic","regions":{"chest":1}},
     {"key":"pushdown","name":"Tricep Pushdowns","muscles":["triceps"],"equipment":["cable"],"perSide":false,"exerciseType":"strength","barbell":false,"defaultBar":"none","regions":{"triceps":1}},
     {"key":"lateral_raise","name":"Lateral Raises","muscles":["shoulders"],"equipment":["dumbbell"],"perSide":false,"exerciseType":"strength","barbell":false,"defaultBar":"none","regions":{"shoulders":1}}
    ]}
    """

    private static func set(_ id: String, _ reps: RepTarget, _ w: Double) -> TemplateSet {
        TemplateSet(id: id, targetReps: reps, targetWeight: w)
    }

    private static func exercise(_ id: String, _ key: String, _ name: String, _ sets: [TemplateSet]) -> TemplateExercise {
        TemplateExercise(id: id, exerciseKey: key, name: name, sets: sets, restBetweenSets: 90)
    }

    private static func done(_ id: String, _ w: Double, _ r: Int, _ completed: Bool, rpe: Double? = nil) -> PerformedSet {
        var s = PerformedSet(setId: id, actualReps: r, actualWeight: w, completed: completed)
        s.actualRpe = rpe
        return s
    }

    /// "Chest and Tris": flys, incline bench, and a pushdown + lateral superset.
    /// `finished` ticks every set; otherwise it's mid-workout.
    static func session(supersetFirst: Bool, finished: Bool) -> ActiveSession {
        let flys = exercise("e1", "cable_fly", "Cable Chest Flys", (1...3).map { set("f\($0)", .range(min: 8, max: 10), 57.5) })
        let incline = exercise("e2", "incline_bench", "Incline Bench Press", (1...3).map { set("i\($0)", .exact(10), 135) })
        let push = exercise("e3", "pushdown", "Tricep Pushdowns", (1...3).map { set("p\($0)", .range(min: 10, max: 12), 57.5) })
        let lat = exercise("e4", "lateral_raise", "Lateral Raises", (1...3).map { set("l\($0)", .range(min: 10, max: 12), 12.5) })
        var data = TemplateData(metadata: TemplateMetadata(name: "Chest and Tris", workoutType: "strength"),
                                exercises: supersetFirst ? [push, lat, flys, incline] : [flys, incline, push, lat])
        data.supersets = [Superset(id: "ss1", name: "Superset", exercises: ["e3", "e4"])]
        let f = finished
        let performance: [String: ExercisePerformance] = [
            "e1": ExercisePerformance(exerciseKey: "cable_fly", sets: [done("f1", 57.5, 7, true), done("f2", 52.5, 8, true), done("f3", 42.5, 10, true)]),
            "e2": ExercisePerformance(exerciseKey: "incline_bench", sets: [done("i1", 135, 10, true, rpe: 8), done("i2", 135, 10, f, rpe: 8), done("i3", 135, 10, f, rpe: f ? 9 : nil)]),
            "e3": ExercisePerformance(exerciseKey: "pushdown", sets: [done("p1", 67.5, 10, true), done("p2", 57.5, 10, f), done("p3", 57.5, 10, f)]),
            "e4": ExercisePerformance(exerciseKey: "lateral_raise", sets: [done("l1", 14, 12, true), done("l2", 12.5, 10, f), done("l3", 12.5, 10, f)]),
        ]
        return ActiveSession(templateId: "t-chest", templateName: "Chest and Tris", originalTemplate: data, modifiedTemplate: data,
                             startedAt: .now.addingTimeInterval(-1140), performance: performance, isTimerActive: true,
                             accumulatedSeconds: 0, segmentStartedAt: .now.addingTimeInterval(-1140))
    }

    static func last(_ key: String, _ sets: [(Double, Int)]) -> LastPerformance {
        LastPerformance(exerciseKey: key, performedAt: .now.addingTimeInterval(-3 * 86_400),
                        sets: sets.map { .init(reps: $0.1, weight: $0.0) }, bestWeight: sets.map(\.0).max())
    }

    static let lastTime: [String: LastPerformance] = [
        "cable_fly": last("cable_fly", [(57.5, 9), (57.5, 9), (57.5, 8)]),
        "incline_bench": last("incline_bench", [(135, 10), (135, 10), (135, 8)]),
        "pushdown": last("pushdown", [(67.5, 10), (67.5, 10), (67.5, 10)]),
        "lateral_raise": last("lateral_raise", [(12.5, 10), (12.5, 10), (12.5, 10)]),
    ]

    static let result = """
    {"session":{"id":"s-today"},"workoutXP":300,"totalAwarded":300,
     "achievements":{"newAchievements":["workouts_platinum","exercises_gold"],"pointsAwarded":750},"newPRs":[
     {"exerciseName":"Incline Bench Press","type":"volume","value":4050},
     {"exerciseName":"Incline Bench Press","type":"e1rm","value":180},
     {"exerciseName":"Lateral Raises","type":"volume","value":1092}]}
    """

    private static func trend(_ key: String, _ name: String, _ values: [Double]) -> String {
        let pts = values.enumerated().map { i, v in "{\"day\":\"2026-1\(i < 4 ? "0" : "1")-\(String(format: "%02d", 3 + i * 3))\",\"e1rm\":\(v),\"weight\":\(v * 0.75),\"reps\":10}" }
        return """
        {"key":"\(key)","name":"\(name)","points":[\(pts.joined(separator: ","))],"start":\(values[0]),"current":\(values.last!),"best":\(values.max()!),
         "bestDay":"2026-12-06","status":"improving","sessions":\(values.count),"lastDay":"2026-12-03"}
        """
    }

    static let insights = """
    {"period":"quarter","weeks":[],"regions":[],"exercises":[
     \(trend("incline_bench", "Incline Bench Press", [160, 164, 163, 168, 171, 170, 175, 176])),
     \(trend("cable_fly", "Cable Chest Flys", [66, 68, 70, 71, 72, 72, 73])),
     \(trend("pushdown", "Tricep Pushdowns", [80, 82, 85, 86, 88, 89, 90])),
     \(trend("lateral_raise", "Lateral Raises", [16.5, 17, 17.2, 18, 18.4, 18.6, 19.1]))]}
    """

    static let sessions = """
    {"sessions":[{"id":"s-prev","completedAt":"2026-12-03T17:40:00Z","duration":3960,"totalVolume":10180,"totalSets":15,"totalExercises":4,
     "workoutTemplateId":"t-chest","workoutTemplate":{"id":"t-chest","name":"Chest and Tris"}}]}
    """

    /// Fills the model and the response cache the screens paint from.
    @MainActor
    static func seed(_ model: AppModel, finished: Bool, supersetFirst: Bool) {
        if let lib = try? JSONCoding.decoder.decode(LibraryPayload.self, from: Data(library.utf8)) { model.previewLibrary(lib.exercises) }
        model.workout.previewAdopt(session(supersetFirst: supersetFirst, finished: finished))
        // The cache key with no server configured: "|path?query".
        ResponseCache.write(Data(insights.utf8), key: "|api/insights?period=quarter")
        ResponseCache.write(Data(sessions.utf8), key: "|api/session-json?limit=30")
        ResponseCache.write(Data(achievements.utf8), key: "|api/user/achievements?")
        ResponseCache.write(Data(leaderboard.utf8), key: "|api/leaderboard?")
    }
}

/// A menu of sample screens. Each opens full screen, so its own Done or
/// minimize button brings you back here; "Leave preview" drops the sample
/// workout and returns to the real app.
struct PreviewRoot: View {
    @Environment(AppModel.self) private var model
    let initial: String
    let leave: () -> Void
    @State private var open: Screen?
    @State private var editing = true
    /// Carries its own result: a cover opened in the same moment as a separate
    /// state change can render before that change reaches it.
    struct Screen: Identifiable { let id: String; let title: String; var result: CompletionResult? = nil }
    private let screens = [
        Screen(id: "setEditor", title: "Set editor"),
        Screen(id: "superset", title: "Workout with a superset"),
        Screen(id: "order", title: "Reorder and superset"),
        Screen(id: "finished", title: "Workout saved"),
        Screen(id: "achievements", title: "Achievements"),
        Screen(id: "achievementTrack", title: "Achievements · one track"),
        Screen(id: "achievementDone", title: "Achievements · finished track"),
        Screen(id: "crew", title: "Crew"),
    ]

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(screens) { screen in
                        Button(screen.title) { show(screen) }
                    }
                } footer: {
                    Text("Sample data, no server. Debug builds only.")
                }
                Section {
                    Button("Leave preview", role: .destructive) {
                        Task { await model.workout.discard(); leave() }
                    }
                }
            }
            .navigationTitle("Preview")
        }
        .fullScreenCover(item: $open) { screen in
            switch screen.id {
            case "setEditor":
                ActiveWorkoutView()
                    .sheet(isPresented: $editing) {
                        if let ex = model.workout.active?.template.exercises.first(where: { $0.id == "e2" }) {
                            SetEditSheet(exercise: ex, setId: "i2", lastTime: PreviewHarness.lastTime["incline_bench"])
                                .presentationDetents([.fraction(0.72), .large])
                                .presentationBackground(Theme.background)
                        }
                    }
            case "finished":
                if let result = screen.result { FinishedSheet(result: result) }
            case "achievements":
                NavigationStack {
                    AchievementsView().toolbar { Button("Done") { open = nil } }
                }
            case "achievementTrack":
                NavigationStack {
                    AchievementsView(openTrack: "personal_records").toolbar { Button("Done") { open = nil } }
                }
            case "achievementDone":
                NavigationStack {
                    AchievementsView(openTrack: "workouts_completed").toolbar { Button("Done") { open = nil } }
                }
            case "crew":
                CrewView().overlay(alignment: .topTrailing) {
                    Button("Done") { open = nil }.buttonStyle(.glass).padding(.trailing, 16)
                }
            case "order":
                ActiveWorkoutView()
                    .sheet(isPresented: $editing) { ReorderExercisesSheet() }
            default:
                ActiveWorkoutView()
            }
        }
        .task {
            if let first = screens.first(where: { $0.id == initial }) { show(first) }
        }
    }

    private func show(_ screen: Screen) {
        var screen = screen
        let finished = screen.id == "finished"
        PreviewHarness.seed(model, finished: finished, supersetFirst: screen.id == "superset" || screen.id == "order")
        editing = true
        if finished, let active = model.workout.active {
            model.pointsBefore = 18_465
            model.lastSessionTotals = (3_600, 15, 10_605)
            model.lastSessionRecap = SessionRecap.make(from: active, controller: model.workout, metric: false,
                                                       lastTime: PreviewHarness.lastTime, lookup: { model.exercise($0) })
            screen.result = try? JSONCoding.decoder.decode(CompletionResult.self, from: Data(PreviewHarness.result.utf8))
        }
        open = screen
    }
}
#endif

#if DEBUG
extension PreviewHarness {
    static let achievements = #"""
{"achievements":{"volume_lifted":[{"id":"volume_bronze","category":"volume_lifted","name":"Getting Started","description":"Lift 10,000 kg total volume","imperialDescription":"Lift 10,000 lbs total volume","tier":"bronze","requirement":10000.0,"icon":"\ud83c\udfcb\ufe0f\u200d\u2642\ufe0f","points":50,"isUnlocked":true,"progress":10000.0,"progressPercentage":100.0},{"id":"volume_silver","category":"volume_lifted","name":"Strong Foundation","description":"Lift 100,000 kg total volume","imperialDescription":"Lift 100,000 lbs total volume","tier":"silver","requirement":100000.0,"icon":"\ud83d\udcaa","points":100,"isUnlocked":true,"progress":100000.0,"progressPercentage":100.0},{"id":"volume_gold","category":"volume_lifted","name":"Power Lifter","description":"Lift 1,000,000 kg total volume","imperialDescription":"Lift 1,000,000 lbs total volume","tier":"gold","requirement":1000000.0,"icon":"\ud83c\udfc6","points":250,"isUnlocked":false,"progress":410000.0,"progressPercentage":41.0},{"id":"volume_platinum","category":"volume_lifted","name":"Volume Master","description":"Lift 10,000,000 kg total volume","imperialDescription":"Lift 10,000,000 lbs total volume","tier":"platinum","requirement":10000000.0,"icon":"\ud83d\udc8e","points":500,"isUnlocked":false,"progress":600000.0,"progressPercentage":6.0},{"id":"volume_diamond","category":"volume_lifted","name":"Legendary Lifter","description":"Lift 100,000,000 kg total volume","imperialDescription":"Lift 100,000,000 lbs total volume","tier":"diamond","requirement":100000000.0,"icon":"\ud83d\udc51","points":1000,"isUnlocked":false,"progress":4000000.0,"progressPercentage":4.0}],"workouts_completed":[{"id":"workouts_bronze","category":"workouts_completed","name":"First Steps","description":"Complete 5 workouts","imperialDescription":null,"tier":"bronze","requirement":5.0,"icon":"\ud83c\udfaf","points":50,"isUnlocked":true,"progress":5.0,"progressPercentage":100.0},{"id":"workouts_silver","category":"workouts_completed","name":"Building Habits","description":"Complete 25 workouts","imperialDescription":null,"tier":"silver","requirement":25.0,"icon":"\ud83d\udcc8","points":100,"isUnlocked":true,"progress":25.0,"progressPercentage":100.0},{"id":"workouts_gold","category":"workouts_completed","name":"Fitness Enthusiast","description":"Complete 100 workouts","imperialDescription":null,"tier":"gold","requirement":100.0,"icon":"\ud83d\udd25","points":250,"isUnlocked":true,"progress":100.0,"progressPercentage":100.0},{"id":"workouts_platinum","category":"workouts_completed","name":"Workout Warrior","description":"Complete 500 workouts","imperialDescription":null,"tier":"platinum","requirement":500.0,"icon":"\u26a1","points":500,"isUnlocked":true,"progress":305.0,"progressPercentage":100.0},{"id":"workouts_diamond","category":"workouts_completed","name":"Training Legend","description":"Complete 1,000 workouts","imperialDescription":null,"tier":"diamond","requirement":1000.0,"icon":"\ud83c\udf1f","points":1000,"isUnlocked":true,"progress":100.0,"progressPercentage":100.0}],"unique_exercises":[{"id":"exercises_bronze","category":"unique_exercises","name":"Explorer","description":"Try 5 different exercises","imperialDescription":null,"tier":"bronze","requirement":5.0,"icon":"\ud83e\udded","points":50,"isUnlocked":true,"progress":5.0,"progressPercentage":100.0},{"id":"exercises_silver","category":"unique_exercises","name":"Variety Seeker","description":"Try 15 different exercises","imperialDescription":null,"tier":"silver","requirement":15.0,"icon":"\ud83c\udfaa","points":100,"isUnlocked":true,"progress":15.0,"progressPercentage":100.0},{"id":"exercises_gold","category":"unique_exercises","name":"Movement Master","description":"Try 30 different exercises","imperialDescription":null,"tier":"gold","requirement":30.0,"icon":"\ud83e\udd38\u200d\u2642\ufe0f","points":250,"isUnlocked":true,"progress":30.0,"progressPercentage":100.0},{"id":"exercises_platinum","category":"unique_exercises","name":"Exercise Encyclopedia","description":"Try 75 different exercises","imperialDescription":null,"tier":"platinum","requirement":75.0,"icon":"\ud83d\udcda","points":500,"isUnlocked":false,"progress":33.75,"progressPercentage":45.0},{"id":"exercises_diamond","category":"unique_exercises","name":"Ultimate Athlete","description":"Try 100 different exercises","imperialDescription":null,"tier":"diamond","requirement":100.0,"icon":"\ud83c\udfc5","points":1000,"isUnlocked":false,"progress":7.0,"progressPercentage":7.0}],"workout_hours":[{"id":"hours_bronze","category":"workout_hours","name":"Time Starter","description":"Work out for 10 total hours","imperialDescription":null,"tier":"bronze","requirement":10.0,"icon":"\u23f0","points":50,"isUnlocked":true,"progress":10.0,"progressPercentage":100.0},{"id":"hours_silver","category":"workout_hours","name":"Time Investor","description":"Work out for 50 total hours","imperialDescription":null,"tier":"silver","requirement":50.0,"icon":"\u23f3","points":100,"isUnlocked":true,"progress":50.0,"progressPercentage":100.0},{"id":"hours_gold","category":"workout_hours","name":"Time Dedicated","description":"Work out for 200 total hours","imperialDescription":null,"tier":"gold","requirement":200.0,"icon":"\ud83d\udd50","points":250,"isUnlocked":false,"progress":110.0,"progressPercentage":55.0},{"id":"hours_platinum","category":"workout_hours","name":"Time Master","description":"Work out for 500 total hours","imperialDescription":null,"tier":"platinum","requirement":500.0,"icon":"\u231a","points":500,"isUnlocked":false,"progress":45.0,"progressPercentage":9.0},{"id":"hours_diamond","category":"workout_hours","name":"Time Legend","description":"Work out for 1,000 total hours","imperialDescription":null,"tier":"diamond","requirement":1000.0,"icon":"\ud83d\udd70\ufe0f","points":1000,"isUnlocked":false,"progress":60.0,"progressPercentage":6.0}],"consistency_streak":[{"id":"streak_bronze","category":"consistency_streak","name":"Struck a Spark","description":"Keep the forge lit for 7 days","imperialDescription":null,"tier":"bronze","requirement":7.0,"icon":"\ud83d\udcc5","points":50,"isUnlocked":true,"progress":7.0,"progressPercentage":100.0},{"id":"streak_silver","category":"consistency_streak","name":"Banked Coals","description":"Keep the forge lit for 30 days","imperialDescription":null,"tier":"silver","requirement":30.0,"icon":"\ud83d\uddd3\ufe0f","points":100,"isUnlocked":false,"progress":21.0,"progressPercentage":70.0},{"id":"streak_gold","category":"consistency_streak","name":"White Heat","description":"Keep the forge lit for 100 days","imperialDescription":null,"tier":"gold","requirement":100.0,"icon":"\ud83d\udd17","points":250,"isUnlocked":false,"progress":11.0,"progressPercentage":11.0},{"id":"streak_platinum","category":"consistency_streak","name":"Never Went Out","description":"Keep the forge lit for a full year","imperialDescription":null,"tier":"platinum","requirement":365.0,"icon":"\ud83d\ude80","points":500,"isUnlocked":false,"progress":25.55,"progressPercentage":7.0}],"personal_records":[{"id":"prs_bronze","category":"personal_records","name":"Record Setter","description":"Set 25 personal records","imperialDescription":null,"tier":"bronze","requirement":25.0,"icon":"\ud83d\udcca","points":50,"isUnlocked":true,"progress":25.0,"progressPercentage":100.0},{"id":"prs_silver","category":"personal_records","name":"Progress Tracker","description":"Set 50 personal records","imperialDescription":null,"tier":"silver","requirement":50.0,"icon":"\ud83d\udcc8","points":100,"isUnlocked":true,"progress":50.0,"progressPercentage":100.0},{"id":"prs_gold","category":"personal_records","name":"PR Machine","description":"Set 100 personal records","imperialDescription":null,"tier":"gold","requirement":100.0,"icon":"\ud83c\udf96\ufe0f","points":250,"isUnlocked":false,"progress":84.0,"progressPercentage":84.0}],"early_bird":[{"id":"early_bird_bronze","category":"early_bird","name":"Dawn Riser","description":"Complete 5 workouts before 8 AM","imperialDescription":null,"tier":"bronze","requirement":5.0,"icon":"\ud83c\udf05","points":50,"isUnlocked":false,"progress":2.0,"progressPercentage":40.0},{"id":"early_bird_silver","category":"early_bird","name":"Morning Regular","description":"Complete 15 workouts before 8 AM","imperialDescription":null,"tier":"silver","requirement":15.0,"icon":"\ud83c\udf04","points":100,"isUnlocked":false,"progress":0.9,"progressPercentage":6.0},{"id":"early_bird_gold","category":"early_bird","name":"Sunrise Warrior","description":"Complete 50 workouts before 8 AM","imperialDescription":null,"tier":"gold","requirement":50.0,"icon":"\u2600\ufe0f","points":250,"isUnlocked":false,"progress":2.0,"progressPercentage":4.0},{"id":"early_bird_platinum","category":"early_bird","name":"Dawn Champion","description":"Complete 100 workouts before 8 AM","imperialDescription":null,"tier":"platinum","requirement":100.0,"icon":"\ud83d\udd06","points":500,"isUnlocked":false,"progress":3.0,"progressPercentage":3.0}],"night_owl":[{"id":"night_owl_bronze","category":"night_owl","name":"Late Lifter","description":"Complete 5 workouts after 10 PM","imperialDescription":null,"tier":"bronze","requirement":5.0,"icon":"\ud83c\udf19","points":50,"isUnlocked":true,"progress":5.0,"progressPercentage":100.0},{"id":"night_owl_silver","category":"night_owl","name":"Night Regular","description":"Complete 15 workouts after 10 PM","imperialDescription":null,"tier":"silver","requirement":15.0,"icon":"\ud83c\udf1c","points":100,"isUnlocked":false,"progress":1.8,"progressPercentage":12.0},{"id":"night_owl_gold","category":"night_owl","name":"Midnight Grinder","description":"Complete 50 workouts after 10 PM","imperialDescription":null,"tier":"gold","requirement":50.0,"icon":"\ud83e\udd89","points":250,"isUnlocked":false,"progress":1.0,"progressPercentage":2.0},{"id":"night_owl_platinum","category":"night_owl","name":"Night Owl Legend","description":"Complete 100 workouts after 10 PM","imperialDescription":null,"tier":"platinum","requirement":100.0,"icon":"\ud83c\udf11","points":500,"isUnlocked":false,"progress":1.0,"progressPercentage":1.0}],"template_mastery":[{"id":"template_mastery_bronze","category":"template_mastery","name":"Routine Builder","description":"Complete the same template 5 times","imperialDescription":null,"tier":"bronze","requirement":5.0,"icon":"\ud83d\udccb","points":50,"isUnlocked":true,"progress":5.0,"progressPercentage":100.0},{"id":"template_mastery_silver","category":"template_mastery","name":"Creature of Habit","description":"Complete the same template 15 times","imperialDescription":null,"tier":"silver","requirement":15.0,"icon":"\ud83d\udcdd","points":100,"isUnlocked":true,"progress":15.0,"progressPercentage":100.0},{"id":"template_mastery_gold","category":"template_mastery","name":"Template Expert","description":"Complete the same template 30 times","imperialDescription":null,"tier":"gold","requirement":30.0,"icon":"\ud83c\udf93","points":250,"isUnlocked":false,"progress":9.9,"progressPercentage":33.0},{"id":"template_mastery_platinum","category":"template_mastery","name":"Routine Master","description":"Complete the same template 50 times","imperialDescription":null,"tier":"platinum","requirement":50.0,"icon":"\ud83c\udfdb\ufe0f","points":500,"isUnlocked":false,"progress":2.5,"progressPercentage":5.0}],"monthly_warrior":[{"id":"monthly_warrior_bronze","category":"monthly_warrior","name":"Monthly Starter","description":"Complete 10 workouts in a single month","imperialDescription":null,"tier":"bronze","requirement":10.0,"icon":"\ud83d\udcc6","points":50,"isUnlocked":true,"progress":10.0,"progressPercentage":100.0},{"id":"monthly_warrior_silver","category":"monthly_warrior","name":"Dedicated Month","description":"Complete 15 workouts in a single month","imperialDescription":null,"tier":"silver","requirement":15.0,"icon":"\ud83d\uddd3\ufe0f","points":100,"isUnlocked":false,"progress":9.0,"progressPercentage":60.0},{"id":"monthly_warrior_gold","category":"monthly_warrior","name":"Monthly Beast","description":"Complete 20 workouts in a single month","imperialDescription":null,"tier":"gold","requirement":20.0,"icon":"\ud83d\udca5","points":250,"isUnlocked":false,"progress":2.0,"progressPercentage":10.0},{"id":"monthly_warrior_platinum","category":"monthly_warrior","name":"Iron Month","description":"Complete 25 workouts in a single month","imperialDescription":null,"tier":"platinum","requirement":25.0,"icon":"\u2694\ufe0f","points":500,"isUnlocked":false,"progress":1.5,"progressPercentage":6.0}],"total_distance":[{"id":"distance_bronze","category":"total_distance","name":"First Mile","description":"Cover 10 km total distance in cardio workouts","imperialDescription":"Cover 10 mi total distance in cardio workouts","tier":"bronze","requirement":10.0,"icon":"\ud83c\udfc3","points":50,"isUnlocked":false,"progress":0.8,"progressPercentage":8.0},{"id":"distance_silver","category":"total_distance","name":"Road Runner","description":"Cover 50 km total distance in cardio workouts","imperialDescription":"Cover 50 mi total distance in cardio workouts","tier":"silver","requirement":50.0,"icon":"\ud83c\udfc3\u200d\u2642\ufe0f","points":100,"isUnlocked":false,"progress":0.5,"progressPercentage":1.0},{"id":"distance_gold","category":"total_distance","name":"Marathon Runner","description":"Cover 200 km total distance in cardio workouts","imperialDescription":"Cover 200 mi total distance in cardio workouts","tier":"gold","requirement":200.0,"icon":"\ud83c\udfc3\u200d\u2640\ufe0f","points":250,"isUnlocked":false,"progress":2.0,"progressPercentage":1.0},{"id":"distance_platinum","category":"total_distance","name":"Ultra Runner","description":"Cover 500 km total distance in cardio workouts","imperialDescription":"Cover 500 mi total distance in cardio workouts","tier":"platinum","requirement":500.0,"icon":"\ud83e\udd47","points":500,"isUnlocked":false,"progress":5.0,"progressPercentage":1.0},{"id":"distance_diamond","category":"total_distance","name":"Distance Legend","description":"Cover 1,000 km total distance in cardio workouts","imperialDescription":"Cover 1,000 mi total distance in cardio workouts","tier":"diamond","requirement":1000.0,"icon":"\ud83c\udf0d","points":1000,"isUnlocked":false,"progress":10.0,"progressPercentage":1.0}],"cardio_sessions":[{"id":"cardio_sessions_bronze","category":"cardio_sessions","name":"Cardio Starter","description":"Complete 5 cardio workout sessions","imperialDescription":null,"tier":"bronze","requirement":5.0,"icon":"\u2764\ufe0f","points":50,"isUnlocked":true,"progress":5.0,"progressPercentage":100.0},{"id":"cardio_sessions_silver","category":"cardio_sessions","name":"Heart Pumper","description":"Complete 25 cardio workout sessions","imperialDescription":null,"tier":"silver","requirement":25.0,"icon":"\ud83d\udc93","points":100,"isUnlocked":false,"progress":9.0,"progressPercentage":36.0},{"id":"cardio_sessions_gold","category":"cardio_sessions","name":"Cardio Machine","description":"Complete 75 cardio workout sessions","imperialDescription":null,"tier":"gold","requirement":75.0,"icon":"\ud83d\udc97","points":250,"isUnlocked":false,"progress":4.5,"progressPercentage":6.0},{"id":"cardio_sessions_platinum","category":"cardio_sessions","name":"Endurance King","description":"Complete 150 cardio workout sessions","imperialDescription":null,"tier":"platinum","requirement":150.0,"icon":"\ud83d\udc96","points":500,"isUnlocked":false,"progress":6.0,"progressPercentage":4.0},{"id":"cardio_sessions_diamond","category":"cardio_sessions","name":"Cardio Legend","description":"Complete 300 cardio workout sessions","imperialDescription":null,"tier":"diamond","requirement":300.0,"icon":"\ud83e\udec0","points":1000,"isUnlocked":false,"progress":9.0,"progressPercentage":3.0}],"cardio_duration":[{"id":"cardio_duration_bronze","category":"cardio_duration","name":"Getting Moving","description":"Spend 5 hours on cardio exercises","imperialDescription":null,"tier":"bronze","requirement":5.0,"icon":"\u23f1\ufe0f","points":50,"isUnlocked":false,"progress":0.9,"progressPercentage":18.0},{"id":"cardio_duration_silver","category":"cardio_duration","name":"Sweat Session","description":"Spend 25 hours on cardio exercises","imperialDescription":null,"tier":"silver","requirement":25.0,"icon":"\u23f2\ufe0f","points":100,"isUnlocked":false,"progress":0.75,"progressPercentage":3.0},{"id":"cardio_duration_gold","category":"cardio_duration","name":"Cardio Devotee","description":"Spend 100 hours on cardio exercises","imperialDescription":null,"tier":"gold","requirement":100.0,"icon":"\ud83d\udd50","points":250,"isUnlocked":false,"progress":2.0,"progressPercentage":2.0},{"id":"cardio_duration_platinum","category":"cardio_duration","name":"Endurance Master","description":"Spend 250 hours on cardio exercises","imperialDescription":null,"tier":"platinum","requirement":250.0,"icon":"\u231b","points":500,"isUnlocked":false,"progress":2.5,"progressPercentage":1.0}]},"unlockedCount":20,"totalCount":57}
"""#

    static let leaderboard = #"""
{"leaderboard":[{"rank":1,"userId":"u0","name":"Sam Okafor","points":48210,"level":48,"totalWorkouts":212,"isCurrentUser":false},{"rank":2,"userId":"u1","name":"Priya Natarajan","points":31120,"level":37,"totalWorkouts":151,"isCurrentUser":false},{"rank":3,"userId":"u2","name":"Phil","points":24890,"level":32,"totalWorkouts":118,"isCurrentUser":true},{"rank":4,"userId":"u3","name":"Marco Bellini","points":23950,"level":31,"totalWorkouts":140,"isCurrentUser":false},{"rank":5,"userId":"u4","name":"Dee Walsh","points":9400,"level":16,"totalWorkouts":52,"isCurrentUser":false},{"rank":6,"userId":"u5","name":"Jonah Reyes","points":2100,"level":5,"totalWorkouts":14,"isCurrentUser":false},{"rank":7,"userId":"x0","name":"Ana Lima","points":1900,"level":5,"totalWorkouts":11,"isCurrentUser":false},{"rank":8,"userId":"x1","name":"Theo Park","points":1650,"level":4,"totalWorkouts":10,"isCurrentUser":false},{"rank":9,"userId":"x2","name":"Rosa Diaz","points":1400,"level":4,"totalWorkouts":8,"isCurrentUser":false},{"rank":10,"userId":"x3","name":"Kofi Mensah","points":1210,"level":3,"totalWorkouts":7,"isCurrentUser":false},{"rank":11,"userId":"x4","name":"Lena Brandt","points":980,"level":3,"totalWorkouts":6,"isCurrentUser":false},{"rank":12,"userId":"x5","name":"Omar Haddad","points":760,"level":2,"totalWorkouts":4,"isCurrentUser":false},{"rank":13,"userId":"x6","name":"Ivy Chen","points":620,"level":2,"totalWorkouts":3,"isCurrentUser":false},{"rank":14,"userId":"x7","name":"Niko Varga","points":480,"level":2,"totalWorkouts":3,"isCurrentUser":false},{"rank":15,"userId":"x8","name":"Sara Holm","points":350,"level":2,"totalWorkouts":2,"isCurrentUser":false},{"rank":16,"userId":"x9","name":"Ben Adeyemi","points":240,"level":1,"totalWorkouts":1,"isCurrentUser":false},{"rank":17,"userId":"x10","name":"Mia Rossi","points":120,"level":1,"totalWorkouts":1,"isCurrentUser":false},{"rank":18,"userId":"x11","name":"Eli Novak","points":60,"level":1,"totalWorkouts":1,"isCurrentUser":false}],"currentUserRank":3}
"""#
}
#endif
