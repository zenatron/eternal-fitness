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
        Screen(id: "picker", title: "Add exercise"),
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
            case "picker":
                ExercisePicker { _ in open = nil }
            case "achievementDone":
                NavigationStack {
                    AchievementsView(openTrack: "dedication").toolbar { Button("Done") { open = nil } }
                }
            case "crew":
                CrewView(sample: try? JSONCoding.decoder.decode(Leaderboard.self, from: Data(PreviewHarness.leaderboard.utf8))).overlay(alignment: .topTrailing) {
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
{"achievements":{"workouts_completed":[{"id":"workouts_bronze","category":"workouts_completed","name":"First Five","description":"Complete 5 workouts","imperialDescription":null,"tier":"bronze","requirement":5.0,"icon":null,"points":50,"isUnlocked":true,"progress":5.0,"progressPercentage":100},{"id":"workouts_silver","category":"workouts_completed","name":"Habit Forming","description":"Complete 25 workouts","imperialDescription":null,"tier":"silver","requirement":25.0,"icon":null,"points":100,"isUnlocked":true,"progress":25.0,"progressPercentage":100},{"id":"workouts_gold","category":"workouts_completed","name":"Fifty Sessions","description":"Complete 50 workouts","imperialDescription":null,"tier":"gold","requirement":50.0,"icon":null,"points":250,"isUnlocked":true,"progress":50.0,"progressPercentage":100},{"id":"workouts_platinum","category":"workouts_completed","name":"Part of the Week","description":"Complete 150 workouts","imperialDescription":null,"tier":"platinum","requirement":150.0,"icon":null,"points":500,"isUnlocked":true,"progress":150.0,"progressPercentage":100},{"id":"workouts_diamond","category":"workouts_completed","name":"Three Hundred","description":"Complete 300 workouts","imperialDescription":null,"tier":"diamond","requirement":300.0,"icon":null,"points":1000,"isUnlocked":true,"progress":300.0,"progressPercentage":100},{"id":"workouts_legendary","category":"workouts_completed","name":"Five Hundred","description":"Complete 500 workouts","imperialDescription":null,"tier":"legendary","requirement":500.0,"icon":null,"points":2500,"isUnlocked":false,"progress":320.0,"progressPercentage":64.0},{"id":"workouts_mythic","category":"workouts_completed","name":"A Thousand Sessions","description":"Complete 1,000 workouts","imperialDescription":null,"tier":"mythic","requirement":1000.0,"icon":null,"points":5000,"isUnlocked":false,"progress":320.0,"progressPercentage":32.0},{"id":"workouts_eternal","category":"workouts_completed","name":"Built for Life","description":"Complete 1,500 workouts","imperialDescription":null,"tier":"eternal","requirement":1500.0,"icon":null,"points":10000,"isUnlocked":false,"progress":320.0,"progressPercentage":21.3}],"volume_lifted":[{"id":"volume_bronze","category":"volume_lifted","name":"Moving Metal","description":"Lift 20,000 kg total volume","imperialDescription":"Lift 50,000 lbs total volume","tier":"bronze","requirement":20000.0,"icon":null,"points":50,"isUnlocked":true,"progress":50000.0,"progressPercentage":100},{"id":"volume_silver","category":"volume_lifted","name":"Stacking Plates","description":"Lift 100,000 kg total volume","imperialDescription":"Lift 250,000 lbs total volume","tier":"silver","requirement":100000.0,"icon":null,"points":100,"isUnlocked":true,"progress":250000.0,"progressPercentage":100},{"id":"volume_gold","category":"volume_lifted","name":"Heavy Hauler","description":"Lift 500,000 kg total volume","imperialDescription":"Lift 1,000,000 lbs total volume","tier":"gold","requirement":500000.0,"icon":null,"points":250,"isUnlocked":true,"progress":1000000.0,"progressPercentage":100},{"id":"volume_platinum","category":"volume_lifted","name":"Freight Load","description":"Lift 1,000,000 kg total volume","imperialDescription":"Lift 2,500,000 lbs total volume","tier":"platinum","requirement":1000000.0,"icon":null,"points":500,"isUnlocked":true,"progress":2500000.0,"progressPercentage":100},{"id":"volume_diamond","category":"volume_lifted","name":"Mountain Mover","description":"Lift 2,500,000 kg total volume","imperialDescription":"Lift 5,000,000 lbs total volume","tier":"diamond","requirement":2500000.0,"icon":null,"points":1000,"isUnlocked":true,"progress":5000000.0,"progressPercentage":100},{"id":"volume_legendary","category":"volume_lifted","name":"Tectonic","description":"Lift 5,000,000 kg total volume","imperialDescription":"Lift 10,000,000 lbs total volume","tier":"legendary","requirement":5000000.0,"icon":null,"points":2500,"isUnlocked":false,"progress":5400000.0,"progressPercentage":54.0},{"id":"volume_mythic","category":"volume_lifted","name":"Moved the Earth","description":"Lift 10,000,000 kg total volume","imperialDescription":"Lift 25,000,000 lbs total volume","tier":"mythic","requirement":10000000.0,"icon":null,"points":5000,"isUnlocked":false,"progress":5400000.0,"progressPercentage":21.6}],"consistency_streak":[{"id":"streak_bronze","category":"consistency_streak","name":"Struck a Spark","description":"Keep the forge lit for 7 days","imperialDescription":null,"tier":"bronze","requirement":7.0,"icon":null,"points":50,"isUnlocked":true,"progress":7.0,"progressPercentage":100},{"id":"streak_silver","category":"consistency_streak","name":"Kindling","description":"Keep the forge lit for 14 days","imperialDescription":null,"tier":"silver","requirement":14.0,"icon":null,"points":100,"isUnlocked":true,"progress":14.0,"progressPercentage":100},{"id":"streak_gold","category":"consistency_streak","name":"Banked Coals","description":"Keep the forge lit for 30 days","imperialDescription":null,"tier":"gold","requirement":30.0,"icon":null,"points":250,"isUnlocked":true,"progress":30.0,"progressPercentage":100},{"id":"streak_platinum","category":"consistency_streak","name":"Steady Flame","description":"Keep the forge lit for 60 days","imperialDescription":null,"tier":"platinum","requirement":60.0,"icon":null,"points":500,"isUnlocked":true,"progress":60.0,"progressPercentage":100},{"id":"streak_diamond","category":"consistency_streak","name":"Forge Fire","description":"Keep the forge lit for 100 days","imperialDescription":null,"tier":"diamond","requirement":100.0,"icon":null,"points":1000,"isUnlocked":true,"progress":100.0,"progressPercentage":100},{"id":"streak_legendary","category":"consistency_streak","name":"Held the Heat","description":"Keep the forge lit for 180 days","imperialDescription":null,"tier":"legendary","requirement":180.0,"icon":null,"points":2500,"isUnlocked":false,"progress":120.0,"progressPercentage":66.7},{"id":"streak_mythic","category":"consistency_streak","name":"Never Went Out","description":"Keep the forge lit for a full year","imperialDescription":null,"tier":"mythic","requirement":365.0,"icon":null,"points":5000,"isUnlocked":false,"progress":120.0,"progressPercentage":32.9},{"id":"streak_eternal","category":"consistency_streak","name":"Eternal Flame","description":"Keep the forge lit for 1,000 days","imperialDescription":null,"tier":"eternal","requirement":1000.0,"icon":null,"points":10000,"isUnlocked":false,"progress":120.0,"progressPercentage":12.0}],"personal_records":[{"id":"prs_bronze","category":"personal_records","name":"New Ground","description":"Hold 10 personal records","imperialDescription":null,"tier":"bronze","requirement":10.0,"icon":null,"points":50,"isUnlocked":true,"progress":10.0,"progressPercentage":100},{"id":"prs_silver","category":"personal_records","name":"Record Setter","description":"Hold 25 personal records","imperialDescription":null,"tier":"silver","requirement":25.0,"icon":null,"points":100,"isUnlocked":true,"progress":25.0,"progressPercentage":100},{"id":"prs_gold","category":"personal_records","name":"Raising the Bar","description":"Hold 50 personal records","imperialDescription":null,"tier":"gold","requirement":50.0,"icon":null,"points":250,"isUnlocked":true,"progress":50.0,"progressPercentage":100},{"id":"prs_platinum","category":"personal_records","name":"PR Machine","description":"Hold 100 personal records","imperialDescription":null,"tier":"platinum","requirement":100.0,"icon":null,"points":500,"isUnlocked":false,"progress":84.0,"progressPercentage":84.0},{"id":"prs_diamond","category":"personal_records","name":"Record Book","description":"Hold 150 personal records","imperialDescription":null,"tier":"diamond","requirement":150.0,"icon":null,"points":1000,"isUnlocked":false,"progress":84.0,"progressPercentage":56.0},{"id":"prs_legendary","category":"personal_records","name":"Hall of Records","description":"Hold 250 personal records","imperialDescription":null,"tier":"legendary","requirement":250.0,"icon":null,"points":2500,"isUnlocked":false,"progress":84.0,"progressPercentage":33.6}],"unique_exercises":[{"id":"exercises_bronze","category":"unique_exercises","name":"Explorer","description":"Train 5 different exercises","imperialDescription":null,"tier":"bronze","requirement":5.0,"icon":null,"points":50,"isUnlocked":true,"progress":5.0,"progressPercentage":100},{"id":"exercises_silver","category":"unique_exercises","name":"Branching Out","description":"Train 10 different exercises","imperialDescription":null,"tier":"silver","requirement":10.0,"icon":null,"points":100,"isUnlocked":true,"progress":10.0,"progressPercentage":100},{"id":"exercises_gold","category":"unique_exercises","name":"Well Rounded","description":"Train 20 different exercises","imperialDescription":null,"tier":"gold","requirement":20.0,"icon":null,"points":250,"isUnlocked":true,"progress":20.0,"progressPercentage":100},{"id":"exercises_platinum","category":"unique_exercises","name":"Full Toolkit","description":"Train 35 different exercises","imperialDescription":null,"tier":"platinum","requirement":35.0,"icon":null,"points":500,"isUnlocked":false,"progress":33.0,"progressPercentage":94.3},{"id":"exercises_diamond","category":"unique_exercises","name":"Fifty Movements","description":"Train 50 different exercises","imperialDescription":null,"tier":"diamond","requirement":50.0,"icon":null,"points":1000,"isUnlocked":false,"progress":33.0,"progressPercentage":66.0},{"id":"exercises_legendary","category":"unique_exercises","name":"Deep Catalogue","description":"Train 75 different exercises","imperialDescription":null,"tier":"legendary","requirement":75.0,"icon":null,"points":2500,"isUnlocked":false,"progress":33.0,"progressPercentage":44.0},{"id":"exercises_mythic","category":"unique_exercises","name":"A Hundred Movements","description":"Train 100 different exercises","imperialDescription":null,"tier":"mythic","requirement":100.0,"icon":null,"points":5000,"isUnlocked":false,"progress":33.0,"progressPercentage":33.0}],"workout_hours":[{"id":"hours_bronze","category":"workout_hours","name":"First Ten Hours","description":"Train for 10 hours in total","imperialDescription":null,"tier":"bronze","requirement":10.0,"icon":null,"points":50,"isUnlocked":true,"progress":10.0,"progressPercentage":100},{"id":"hours_silver","category":"workout_hours","name":"Clocking In","description":"Train for 25 hours in total","imperialDescription":null,"tier":"silver","requirement":25.0,"icon":null,"points":100,"isUnlocked":true,"progress":25.0,"progressPercentage":100},{"id":"hours_gold","category":"workout_hours","name":"Fifty Hours","description":"Train for 50 hours in total","imperialDescription":null,"tier":"gold","requirement":50.0,"icon":null,"points":250,"isUnlocked":true,"progress":50.0,"progressPercentage":100},{"id":"hours_platinum","category":"workout_hours","name":"A Hundred Hours","description":"Train for 100 hours in total","imperialDescription":null,"tier":"platinum","requirement":100.0,"icon":null,"points":500,"isUnlocked":true,"progress":100.0,"progressPercentage":100},{"id":"hours_diamond","category":"workout_hours","name":"Time Under the Bar","description":"Train for 250 hours in total","imperialDescription":null,"tier":"diamond","requirement":250.0,"icon":null,"points":1000,"isUnlocked":false,"progress":210.0,"progressPercentage":84.0},{"id":"hours_legendary","category":"workout_hours","name":"Five Hundred Hours","description":"Train for 500 hours in total","imperialDescription":null,"tier":"legendary","requirement":500.0,"icon":null,"points":2500,"isUnlocked":false,"progress":210.0,"progressPercentage":42.0},{"id":"hours_mythic","category":"workout_hours","name":"A Thousand Hours","description":"Train for 1,000 hours in total","imperialDescription":null,"tier":"mythic","requirement":1000.0,"icon":null,"points":5000,"isUnlocked":false,"progress":210.0,"progressPercentage":21.0},{"id":"hours_eternal","category":"workout_hours","name":"Two Thousand Hours","description":"Train for 2,000 hours in total","imperialDescription":null,"tier":"eternal","requirement":2000.0,"icon":null,"points":10000,"isUnlocked":false,"progress":210.0,"progressPercentage":10.5}],"dedication":[{"id":"weeks_bronze","category":"dedication","name":"Showing Up","description":"Work out in 4 different weeks","imperialDescription":null,"tier":"bronze","requirement":4.0,"icon":null,"points":50,"isUnlocked":true,"progress":4.0,"progressPercentage":100},{"id":"weeks_silver","category":"dedication","name":"A Season In","description":"Work out in 12 different weeks","imperialDescription":null,"tier":"silver","requirement":12.0,"icon":null,"points":100,"isUnlocked":true,"progress":12.0,"progressPercentage":100},{"id":"weeks_gold","category":"dedication","name":"Half a Year","description":"Work out in 26 different weeks","imperialDescription":null,"tier":"gold","requirement":26.0,"icon":null,"points":250,"isUnlocked":true,"progress":26.0,"progressPercentage":100},{"id":"weeks_platinum","category":"dedication","name":"Year Round","description":"Work out in 52 different weeks","imperialDescription":null,"tier":"platinum","requirement":52.0,"icon":null,"points":500,"isUnlocked":true,"progress":52.0,"progressPercentage":100},{"id":"weeks_diamond","category":"dedication","name":"Two Years Strong","description":"Work out in 104 different weeks","imperialDescription":null,"tier":"diamond","requirement":104.0,"icon":null,"points":1000,"isUnlocked":true,"progress":104.0,"progressPercentage":100},{"id":"weeks_legendary","category":"dedication","name":"Three Years Strong","description":"Work out in 156 different weeks","imperialDescription":null,"tier":"legendary","requirement":156.0,"icon":null,"points":2500,"isUnlocked":true,"progress":156.0,"progressPercentage":100},{"id":"weeks_mythic","category":"dedication","name":"Five Years Strong","description":"Work out in 260 different weeks","imperialDescription":null,"tier":"mythic","requirement":260.0,"icon":null,"points":5000,"isUnlocked":true,"progress":260.0,"progressPercentage":100},{"id":"weeks_eternal","category":"dedication","name":"A Decade at the Forge","description":"Work out in 520 different weeks","imperialDescription":null,"tier":"eternal","requirement":520.0,"icon":null,"points":10000,"isUnlocked":true,"progress":520.0,"progressPercentage":100}],"early_bird":[{"id":"early_bird_bronze","category":"early_bird","name":"Dawn Riser","description":"Complete 5 workouts before 8 AM","imperialDescription":null,"tier":"bronze","requirement":5.0,"icon":null,"points":50,"isUnlocked":true,"progress":5.0,"progressPercentage":100},{"id":"early_bird_silver","category":"early_bird","name":"Morning Regular","description":"Complete 15 workouts before 8 AM","imperialDescription":null,"tier":"silver","requirement":15.0,"icon":null,"points":100,"isUnlocked":false,"progress":12.0,"progressPercentage":80.0},{"id":"early_bird_gold","category":"early_bird","name":"First Light","description":"Complete 30 workouts before 8 AM","imperialDescription":null,"tier":"gold","requirement":30.0,"icon":null,"points":250,"isUnlocked":false,"progress":12.0,"progressPercentage":40.0},{"id":"early_bird_platinum","category":"early_bird","name":"Dawn Patrol","description":"Complete 60 workouts before 8 AM","imperialDescription":null,"tier":"platinum","requirement":60.0,"icon":null,"points":500,"isUnlocked":false,"progress":12.0,"progressPercentage":20.0},{"id":"early_bird_diamond","category":"early_bird","name":"Before the Alarm","description":"Complete 100 workouts before 8 AM","imperialDescription":null,"tier":"diamond","requirement":100.0,"icon":null,"points":1000,"isUnlocked":false,"progress":12.0,"progressPercentage":12.0},{"id":"early_bird_legendary","category":"early_bird","name":"Owns the Morning","description":"Complete 200 workouts before 8 AM","imperialDescription":null,"tier":"legendary","requirement":200.0,"icon":null,"points":2500,"isUnlocked":false,"progress":12.0,"progressPercentage":6.0}],"night_owl":[{"id":"night_owl_bronze","category":"night_owl","name":"Late Lifter","description":"Complete 5 workouts after 10 PM","imperialDescription":null,"tier":"bronze","requirement":5.0,"icon":null,"points":50,"isUnlocked":true,"progress":5.0,"progressPercentage":100},{"id":"night_owl_silver","category":"night_owl","name":"Night Regular","description":"Complete 15 workouts after 10 PM","imperialDescription":null,"tier":"silver","requirement":15.0,"icon":null,"points":100,"isUnlocked":false,"progress":6.0,"progressPercentage":40.0},{"id":"night_owl_gold","category":"night_owl","name":"Lights On Late","description":"Complete 30 workouts after 10 PM","imperialDescription":null,"tier":"gold","requirement":30.0,"icon":null,"points":250,"isUnlocked":false,"progress":6.0,"progressPercentage":20.0},{"id":"night_owl_platinum","category":"night_owl","name":"Midnight Oil","description":"Complete 60 workouts after 10 PM","imperialDescription":null,"tier":"platinum","requirement":60.0,"icon":null,"points":500,"isUnlocked":false,"progress":6.0,"progressPercentage":10.0},{"id":"night_owl_diamond","category":"night_owl","name":"After Hours","description":"Complete 100 workouts after 10 PM","imperialDescription":null,"tier":"diamond","requirement":100.0,"icon":null,"points":1000,"isUnlocked":false,"progress":6.0,"progressPercentage":6.0},{"id":"night_owl_legendary","category":"night_owl","name":"Owns the Night","description":"Complete 200 workouts after 10 PM","imperialDescription":null,"tier":"legendary","requirement":200.0,"icon":null,"points":2500,"isUnlocked":false,"progress":6.0,"progressPercentage":3.0}],"template_mastery":[{"id":"template_mastery_bronze","category":"template_mastery","name":"Routine Builder","description":"Complete the same workout 5 times","imperialDescription":null,"tier":"bronze","requirement":5.0,"icon":null,"points":50,"isUnlocked":true,"progress":5.0,"progressPercentage":100},{"id":"template_mastery_silver","category":"template_mastery","name":"Creature of Habit","description":"Complete the same workout 10 times","imperialDescription":null,"tier":"silver","requirement":10.0,"icon":null,"points":100,"isUnlocked":true,"progress":10.0,"progressPercentage":100},{"id":"template_mastery_gold","category":"template_mastery","name":"Dialed In","description":"Complete the same workout 25 times","imperialDescription":null,"tier":"gold","requirement":25.0,"icon":null,"points":250,"isUnlocked":true,"progress":25.0,"progressPercentage":100},{"id":"template_mastery_platinum","category":"template_mastery","name":"Signature Session","description":"Complete the same workout 50 times","imperialDescription":null,"tier":"platinum","requirement":50.0,"icon":null,"points":500,"isUnlocked":false,"progress":30.0,"progressPercentage":60.0},{"id":"template_mastery_diamond","category":"template_mastery","name":"Well-Worn Plan","description":"Complete the same workout 100 times","imperialDescription":null,"tier":"diamond","requirement":100.0,"icon":null,"points":1000,"isUnlocked":false,"progress":30.0,"progressPercentage":30.0},{"id":"template_mastery_legendary","category":"template_mastery","name":"Second Nature","description":"Complete the same workout 200 times","imperialDescription":null,"tier":"legendary","requirement":200.0,"icon":null,"points":2500,"isUnlocked":false,"progress":30.0,"progressPercentage":15.0}],"monthly_warrior":[{"id":"monthly_warrior_bronze","category":"monthly_warrior","name":"Busy Month","description":"Complete 8 workouts in a single month","imperialDescription":null,"tier":"bronze","requirement":8.0,"icon":null,"points":50,"isUnlocked":true,"progress":8.0,"progressPercentage":100},{"id":"monthly_warrior_silver","category":"monthly_warrior","name":"Strong Month","description":"Complete 12 workouts in a single month","imperialDescription":null,"tier":"silver","requirement":12.0,"icon":null,"points":100,"isUnlocked":true,"progress":12.0,"progressPercentage":100},{"id":"monthly_warrior_gold","category":"monthly_warrior","name":"Big Month","description":"Complete 16 workouts in a single month","imperialDescription":null,"tier":"gold","requirement":16.0,"icon":null,"points":250,"isUnlocked":true,"progress":16.0,"progressPercentage":100},{"id":"monthly_warrior_platinum","category":"monthly_warrior","name":"Packed Month","description":"Complete 20 workouts in a single month","imperialDescription":null,"tier":"platinum","requirement":20.0,"icon":null,"points":500,"isUnlocked":false,"progress":18.0,"progressPercentage":90.0},{"id":"monthly_warrior_diamond","category":"monthly_warrior","name":"Relentless Month","description":"Complete 25 workouts in a single month","imperialDescription":null,"tier":"diamond","requirement":25.0,"icon":null,"points":1000,"isUnlocked":false,"progress":18.0,"progressPercentage":72.0},{"id":"monthly_warrior_legendary","category":"monthly_warrior","name":"Every Single Day","description":"Complete 30 workouts in a single month","imperialDescription":null,"tier":"legendary","requirement":30.0,"icon":null,"points":2500,"isUnlocked":false,"progress":18.0,"progressPercentage":60.0}],"total_distance":[{"id":"distance_bronze","category":"total_distance","name":"First Miles","description":"Cover 10 km in cardio workouts","imperialDescription":"Cover 5 mi in cardio workouts","tier":"bronze","requirement":10.0,"icon":null,"points":50,"isUnlocked":true,"progress":5.0,"progressPercentage":100},{"id":"distance_silver","category":"total_distance","name":"Ground Covered","description":"Cover 25 km in cardio workouts","imperialDescription":"Cover 15 mi in cardio workouts","tier":"silver","requirement":25.0,"icon":null,"points":100,"isUnlocked":true,"progress":15.0,"progressPercentage":100},{"id":"distance_gold","category":"total_distance","name":"Road Regular","description":"Cover 100 km in cardio workouts","imperialDescription":"Cover 50 mi in cardio workouts","tier":"gold","requirement":100.0,"icon":null,"points":250,"isUnlocked":false,"progress":40.0,"progressPercentage":80.0},{"id":"distance_platinum","category":"total_distance","name":"Long Road","description":"Cover 250 km in cardio workouts","imperialDescription":"Cover 150 mi in cardio workouts","tier":"platinum","requirement":250.0,"icon":null,"points":500,"isUnlocked":false,"progress":40.0,"progressPercentage":26.7},{"id":"distance_diamond","category":"total_distance","name":"Cross Country","description":"Cover 500 km in cardio workouts","imperialDescription":"Cover 300 mi in cardio workouts","tier":"diamond","requirement":500.0,"icon":null,"points":1000,"isUnlocked":false,"progress":40.0,"progressPercentage":13.3},{"id":"distance_legendary","category":"total_distance","name":"Far Horizons","description":"Cover 1,000 km in cardio workouts","imperialDescription":"Cover 600 mi in cardio workouts","tier":"legendary","requirement":1000.0,"icon":null,"points":2500,"isUnlocked":false,"progress":40.0,"progressPercentage":6.7},{"id":"distance_mythic","category":"total_distance","name":"Coast to Coast","description":"Cover 2,500 km in cardio workouts","imperialDescription":"Cover 1,500 mi in cardio workouts","tier":"mythic","requirement":2500.0,"icon":null,"points":5000,"isUnlocked":false,"progress":40.0,"progressPercentage":2.7}],"cardio_sessions":[{"id":"cardio_sessions_bronze","category":"cardio_sessions","name":"Cardio Starter","description":"Complete 5 cardio sessions","imperialDescription":null,"tier":"bronze","requirement":5.0,"icon":null,"points":50,"isUnlocked":true,"progress":5.0,"progressPercentage":100},{"id":"cardio_sessions_silver","category":"cardio_sessions","name":"Heart Pumper","description":"Complete 15 cardio sessions","imperialDescription":null,"tier":"silver","requirement":15.0,"icon":null,"points":100,"isUnlocked":true,"progress":15.0,"progressPercentage":100},{"id":"cardio_sessions_gold","category":"cardio_sessions","name":"Steady State","description":"Complete 30 cardio sessions","imperialDescription":null,"tier":"gold","requirement":30.0,"icon":null,"points":250,"isUnlocked":true,"progress":30.0,"progressPercentage":100},{"id":"cardio_sessions_platinum","category":"cardio_sessions","name":"Engine Room","description":"Complete 60 cardio sessions","imperialDescription":null,"tier":"platinum","requirement":60.0,"icon":null,"points":500,"isUnlocked":true,"progress":60.0,"progressPercentage":100},{"id":"cardio_sessions_diamond","category":"cardio_sessions","name":"A Hundred Sessions","description":"Complete 100 cardio sessions","imperialDescription":null,"tier":"diamond","requirement":100.0,"icon":null,"points":1000,"isUnlocked":false,"progress":70.0,"progressPercentage":70.0},{"id":"cardio_sessions_legendary","category":"cardio_sessions","name":"Long Haul","description":"Complete 200 cardio sessions","imperialDescription":null,"tier":"legendary","requirement":200.0,"icon":null,"points":2500,"isUnlocked":false,"progress":70.0,"progressPercentage":35.0},{"id":"cardio_sessions_mythic","category":"cardio_sessions","name":"A Year of Cardio","description":"Complete 365 cardio sessions","imperialDescription":null,"tier":"mythic","requirement":365.0,"icon":null,"points":5000,"isUnlocked":false,"progress":70.0,"progressPercentage":19.2}],"cardio_duration":[{"id":"cardio_duration_bronze","category":"cardio_duration","name":"Getting Moving","description":"Spend 5 hours on cardio","imperialDescription":null,"tier":"bronze","requirement":5.0,"icon":null,"points":50,"isUnlocked":true,"progress":5.0,"progressPercentage":100},{"id":"cardio_duration_silver","category":"cardio_duration","name":"Sweat Session","description":"Spend 15 hours on cardio","imperialDescription":null,"tier":"silver","requirement":15.0,"icon":null,"points":100,"isUnlocked":true,"progress":15.0,"progressPercentage":100},{"id":"cardio_duration_gold","category":"cardio_duration","name":"Thirty Hours","description":"Spend 30 hours on cardio","imperialDescription":null,"tier":"gold","requirement":30.0,"icon":null,"points":250,"isUnlocked":false,"progress":20.0,"progressPercentage":66.7},{"id":"cardio_duration_platinum","category":"cardio_duration","name":"Aerobic Base","description":"Spend 60 hours on cardio","imperialDescription":null,"tier":"platinum","requirement":60.0,"icon":null,"points":500,"isUnlocked":false,"progress":20.0,"progressPercentage":33.3},{"id":"cardio_duration_diamond","category":"cardio_duration","name":"A Hundred Hours Moving","description":"Spend 100 hours on cardio","imperialDescription":null,"tier":"diamond","requirement":100.0,"icon":null,"points":1000,"isUnlocked":false,"progress":20.0,"progressPercentage":20.0},{"id":"cardio_duration_legendary","category":"cardio_duration","name":"Endurance Engine","description":"Spend 250 hours on cardio","imperialDescription":null,"tier":"legendary","requirement":250.0,"icon":null,"points":2500,"isUnlocked":false,"progress":20.0,"progressPercentage":8.0},{"id":"cardio_duration_mythic","category":"cardio_duration","name":"Perpetual Motion","description":"Spend 500 hours on cardio","imperialDescription":null,"tier":"mythic","requirement":500.0,"icon":null,"points":5000,"isUnlocked":false,"progress":20.0,"progressPercentage":4.0}]},"unlockedCount":49,"totalCount":97}
"""#

    /// The crew with a week in it: a close race at the top, a long tail, and
    /// most of the crew not yet on the rail.
    static var leaderboard: String { #"""
{"leaderboard":[{"rank":1,"userId":"u0","name":"Sam Okafor","points":48210,"level":48,"totalWorkouts":212,"isCurrentUser":false,"weekXp":1240,"weekWorkouts":4,"recent":[\#(ago(0)),\#(ago(1)),\#(ago(3)),\#(ago(5))]},{"rank":2,"userId":"u1","name":"Priya Natarajan","points":31120,"level":37,"totalWorkouts":151,"isCurrentUser":false,"weekXp":1180,"weekWorkouts":4,"recent":[\#(ago(0)),\#(ago(2)),\#(ago(4)),\#(ago(6))]},{"rank":3,"userId":"u2","name":"Phil","points":24890,"level":32,"totalWorkouts":118,"isCurrentUser":true,"weekXp":860,"weekWorkouts":3,"recent":[\#(ago(0)),\#(ago(2)),\#(ago(5))]},{"rank":4,"userId":"u3","name":"Marco Bellini","points":23950,"level":31,"totalWorkouts":140,"isCurrentUser":false,"weekXp":610,"weekWorkouts":2,"recent":[\#(ago(1)),\#(ago(4))]},{"rank":5,"userId":"u4","name":"Dee Walsh","points":9400,"level":16,"totalWorkouts":52,"isCurrentUser":false,"weekXp":300,"weekWorkouts":1,"recent":[\#(ago(3))]},{"rank":6,"userId":"u5","name":"Jonah Reyes","points":2100,"level":5,"totalWorkouts":14,"isCurrentUser":false,"weekXp":0,"weekWorkouts":0,"recent":[]},{"rank":7,"userId":"x0","name":"Ana Lima","points":1900,"level":5,"totalWorkouts":11,"isCurrentUser":false,"weekXp":150,"weekWorkouts":1,"recent":[\#(ago(6))]},{"rank":8,"userId":"x1","name":"Theo Park","points":1650,"level":4,"totalWorkouts":10,"isCurrentUser":false,"weekXp":0,"weekWorkouts":0,"recent":[]},{"rank":9,"userId":"x2","name":"Rosa Diaz","points":1400,"level":4,"totalWorkouts":8,"isCurrentUser":false,"weekXp":0,"weekWorkouts":0,"recent":[]},{"rank":10,"userId":"x3","name":"Kofi Mensah","points":1210,"level":3,"totalWorkouts":7,"isCurrentUser":false,"weekXp":0,"weekWorkouts":0,"recent":[]},{"rank":11,"userId":"x4","name":"Lena Brandt","points":980,"level":3,"totalWorkouts":6,"isCurrentUser":false,"weekXp":0,"weekWorkouts":0,"recent":[]},{"rank":12,"userId":"x5","name":"Omar Haddad","points":760,"level":2,"totalWorkouts":4,"isCurrentUser":false,"weekXp":0,"weekWorkouts":0,"recent":[]},{"rank":13,"userId":"x6","name":"Ivy Chen","points":620,"level":2,"totalWorkouts":3,"isCurrentUser":false,"weekXp":0,"weekWorkouts":0,"recent":[]},{"rank":14,"userId":"x7","name":"Niko Varga","points":480,"level":2,"totalWorkouts":3,"isCurrentUser":false,"weekXp":0,"weekWorkouts":0,"recent":[]},{"rank":15,"userId":"x8","name":"Sara Holm","points":350,"level":2,"totalWorkouts":2,"isCurrentUser":false,"weekXp":0,"weekWorkouts":0,"recent":[]},{"rank":16,"userId":"x9","name":"Ben Adeyemi","points":240,"level":1,"totalWorkouts":1,"isCurrentUser":false,"weekXp":0,"weekWorkouts":0,"recent":[]},{"rank":17,"userId":"x10","name":"Mia Rossi","points":120,"level":1,"totalWorkouts":1,"isCurrentUser":false,"weekXp":0,"weekWorkouts":0,"recent":[]},{"rank":18,"userId":"x11","name":"Eli Novak","points":60,"level":1,"totalWorkouts":1,"isCurrentUser":false,"weekXp":0,"weekWorkouts":0,"recent":[]}],"currentUserRank":3}
"""# }

    /// `days` ago at 7:30 in the morning, as the server writes it.
    private static func ago(_ days: Int) -> String {
        let d = Calendar.current.date(byAdding: .day, value: -days, to: Calendar.current.date(bySettingHour: 7, minute: 30, second: 0, of: .now)!)!
        return "\"" + d.ISO8601Format() + "\""
    }

}
#endif
