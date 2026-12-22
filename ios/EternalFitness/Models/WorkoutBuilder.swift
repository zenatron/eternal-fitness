import Foundation

/// What someone asked for, from the sentence box, the body map or a starter.
nonisolated struct PlanRequest: Hashable, Sendable {
    enum Goal: String, CaseIterable, Sendable {
        case strength, muscle, endurance
        var label: String {
            switch self { case .strength: "Strength"; case .muscle: "Muscle"; case .endurance: "Endurance" }
        }
    }

    /// In the order asked: the first gets the first lift.
    var regions: [BodyRegion] = []
    var minutes = 45
    var level: ExerciseTraits.Level = .intermediate
    var goal: Goal = .muscle
    /// Nil: the gym's own gear.
    var equipment: Set<EquipmentKind>?
    /// Library names to leave out: "no squats".
    var avoid: [String] = []
    /// Regions to keep the load off: "bad knees", "my back hurts".
    var spare: Set<BodyRegion> = []
    var cardio = false
    /// The words it came from, for the plan's subtitle.
    var phrase: String?
}

/// A built workout, before it is saved or started.
nonisolated struct Plan: Hashable, Identifiable, Sendable {
    struct Item: Hashable, Identifiable, Sendable {
        var id = UUID()
        var exercise: LibraryExercise
        /// The region this lift was picked to train; swaps stay on it.
        var region: BodyRegion?
        var sets: Int
        var reps: RepTarget
        var rest: Double
        var weight: Double?
        /// Cardio: minutes on the machine.
        var minutes: Int?
    }

    var id = UUID()
    var name: String
    var subtitle: String
    var items: [Item]
    var request: PlanRequest

    var minutes: Int {
        let lifting = items.reduce(0.0) { sum, item in
            if let m = item.minutes { return sum + Double(m) }
            // ~45 s under the bar a set, the rest after it, and a minute to
            // set up the next lift.
            return sum + Double(item.sets) * (45 + item.rest) / 60 + 1
        }
        return max(5, Int((lifting / 5).rounded()) * 5)
    }

    /// As the template the session and the editor take.
    func templateData() -> TemplateData {
        let stamp = Int(Date.now.timeIntervalSince1970 * 1000)
        let exercises = items.enumerated().map { i, item in
            let sets = (0..<item.sets).map { s in
                item.minutes != nil
                    ? TemplateSet(id: "set-\(stamp)-\(i)-\(s)", targetWeight: 0, targetDuration: Double((item.minutes ?? 10) * 60), restTime: 0)
                    : TemplateSet(id: "set-\(stamp)-\(i)-\(s)", targetReps: item.reps, targetWeight: item.weight ?? 0, restTime: item.rest)
            }
            return TemplateExercise(id: "exercise-\(stamp)-\(i)", exerciseKey: item.exercise.key, name: item.exercise.name,
                                    muscles: item.exercise.muscles, equipment: item.exercise.equipment,
                                    perSide: item.exercise.perSide, sets: sets, restBetweenSets: item.rest)
        }
        return TemplateData(metadata: TemplateMetadata(name: name, description: subtitle, estimatedDuration: Double(minutes),
                                                       difficulty: request.level.label.lowercased(),
                                                       workoutType: items.allSatisfy { $0.minutes != nil } ? "cardio" : "strength"),
                            exercises: exercises)
    }

    /// As the editor's rows, for "Edit before saving".
    func drafts() -> [TemplateDraft.DraftExercise] {
        items.map { item in
            let ex = item.exercise
            return TemplateDraft.DraftExercise(
                key: ex.key, name: ex.name,
                subtitle: (ex.muscles.prefix(2) + ex.equipment.prefix(1)).joined(separator: " · "),
                cardio: ex.isCardio, perSide: ex.perSide, rest: item.rest,
                sets: (0..<item.sets).map { _ in
                    ex.isCardio
                        ? TemplateDraft.DraftSet(reps: 0, duration: Double((item.minutes ?? 10) * 60))
                        : TemplateDraft.DraftSet(reps: item.reps.low, weight: item.weight ?? 0)
                })
        }
    }
}

/// Builds workouts out of the library. No model behind it: a scoring pass
/// over every lift that fits the gym, picking per muscle, then ordering big
/// lifts first. The same inputs always give the same plan, so a person can
/// trust what "Shuffle" changes and what it leaves alone.
nonisolated struct WorkoutBuilder {
    let library: [LibraryExercise]
    let gear: Set<EquipmentKind>?
    let favorites: Set<String>
    /// What the person already does: exercise key → the last weight they planned with it.
    let familiar: [String: Double]
    var recovery: [BodyRegion: RegionRecovery] = [:]

    init(library: [LibraryExercise], gear: Set<EquipmentKind>?, favorites: Set<String>, templates: [WorkoutTemplate],
         recovery: [BodyRegion: RegionRecovery] = [:]) {
        self.library = library
        self.gear = gear
        self.favorites = favorites
        self.recovery = recovery
        var familiar: [String: Double] = [:]
        for t in templates.sorted(by: { ($0.updatedAt ?? .distantPast) < ($1.updatedAt ?? .distantPast) }) {
            for ex in t.exercises {
                familiar[ex.exerciseKey] = ex.sets.compactMap(\.targetWeight).max() ?? familiar[ex.exerciseKey] ?? 0
            }
        }
        self.familiar = familiar
    }

    // MARK: Splits

    /// The named groupings people train by, for names and suggestions.
    enum Split: String, CaseIterable, Sendable {
        case push, pull, legs, upper, lower, fullBody, arms, core

        var regions: [BodyRegion] {
            switch self {
            case .push: [.chest, .shoulders, .triceps]
            case .pull: [.lats, .upperBack, .biceps]
            case .legs: [.quads, .hamstrings, .glutes, .calves]
            case .upper: [.chest, .lats, .shoulders, .upperBack, .biceps, .triceps]
            case .lower: [.quads, .glutes, .hamstrings, .calves, .abs]
            case .fullBody: [.quads, .chest, .lats, .hamstrings, .shoulders, .abs]
            case .arms: [.biceps, .triceps, .forearms]
            case .core: [.abs, .lowerBack]
            }
        }

        var name: String {
            switch self {
            case .push: "Push"; case .pull: "Pull"; case .legs: "Legs"; case .upper: "Upper body"
            case .lower: "Lower body"; case .fullBody: "Full body"; case .arms: "Arms"; case .core: "Core"
            }
        }
    }

    // MARK: Building

    func build(_ request: PlanRequest) -> Plan {
        let gear = request.equipment ?? self.gear
        var regions = request.regions.isEmpty ? Split.fullBody.regions : request.regions
        regions.removeAll { request.spare.contains($0) }
        if regions.isEmpty { regions = [.abs] }

        let pool = library.filter { ex in
            !ex.isCardio
                && !ExerciseTraits.isTimed(ex)
                && ExerciseTraits.fits(ex, gear)
                && ExerciseTraits.level(ex) <= request.level
                && !request.avoid.contains { ExerciseTraits.stem(ex.name).contains(ExerciseTraits.stem($0)) }
                && !request.spare.contains { ExerciseTraits.emphasis(ex, on: $0) >= 0.5 }
        }

        let cardioMinutes = request.cardio ? min(15, max(8, request.minutes / 5)) : 0
        let perLift: Double = request.level == .beginner ? 10 : request.goal == .strength ? 11 : 8.5
        let slots = min(9, max(request.level == .beginner ? 3 : 4, Int((Double(request.minutes - cardioMinutes) / perLift).rounded())))

        // Big muscles first and twice; small ones once; around again if there's time.
        var plan: [BodyRegion] = []
        let ordered = regions.enumerated().sorted { a, b in
            let sa = a.element.size == .large ? 0 : a.element.size == .medium ? 1 : 2
            let sb = b.element.size == .large ? 0 : b.element.size == .medium ? 1 : 2
            return sa != sb ? sa < sb : a.offset < b.offset
        }.map(\.element)
        var round = 0
        while plan.count < slots && round < 4 {
            for r in ordered where plan.count < slots {
                let share = r.size == .large ? 2 : 1
                if round < share || (round >= 2 && regions.count < slots / 2) { plan.append(r) }
            }
            round += 1
        }

        var items: [Plan.Item] = []
        var used = Set<String>()
        for region in plan {
            guard let pick = best(for: region, in: pool, request: request, used: used, first: !items.contains { $0.region == region }) else { continue }
            used.insert(ExerciseTraits.movement(pick.name))
            items.append(item(pick, region: region, request: request))
        }
        // A thin gym can leave slots empty: go round the muscles again for a
        // second or third lift each until the time is used or nothing is left.
        var progress = true
        while items.count < slots && progress {
            progress = false
            for region in ordered where items.count < slots {
                guard let pick = best(for: region, in: pool, request: request, used: used, first: false) else { continue }
                used.insert(ExerciseTraits.movement(pick.name))
                items.append(item(pick, region: region, request: request))
                progress = true
            }
        }
        // Slots are a guess; top up while another lift still fits the time
        // asked for, so "30 minutes" doesn't come back as twenty.
        var topping = true
        while topping && items.count < 9 {
            topping = false
            for region in ordered where items.count < 9 {
                guard let pick = best(for: region, in: pool, request: request, used: used, first: false) else { continue }
                let next = item(pick, region: region, request: request)
                let trial = Plan(name: "", subtitle: "", items: items + [next], request: request)
                guard trial.minutes <= request.minutes - cardioMinutes else { continue }
                used.insert(ExerciseTraits.movement(pick.name))
                items.append(next)
                topping = true
            }
        }
        items = order(items)

        if request.cardio, let finisher = cardioFinisher(gear: gear, level: request.level) {
            items.append(Plan.Item(exercise: finisher, region: nil, sets: 1, reps: .exact(0), rest: 0, minutes: cardioMinutes))
        }

        var plan_ = Plan(name: Self.name(for: request.regions), subtitle: "", items: items, request: request)
        plan_.subtitle = request.phrase.map { "“\($0)”" } ?? "\(plan_.minutes) min · \(request.level.label.lowercased())"
        return plan_
    }

    /// The next-best lift for the same job, for Shuffle.
    func swap(_ item: Plan.Item, in plan: Plan) -> Plan.Item? {
        guard let region = item.region ?? ExerciseTraits.primary(item.exercise) else { return nil }
        let gear = plan.request.equipment ?? self.gear
        let pool = library.filter { !$0.isCardio && ExerciseTraits.fits($0, gear) && ExerciseTraits.level($0) <= plan.request.level }
        var used = Set(plan.items.map { ExerciseTraits.movement($0.exercise.name) })
        used.remove(ExerciseTraits.movement(item.exercise.name))
        // Rank as the build would, then take the one after the current lift, wrapping.
        let ranked = candidates(for: region, in: pool, request: plan.request, used: used, first: ExerciseTraits.isCompound(item.exercise))
        guard ranked.count > 1, let i = ranked.firstIndex(where: { $0.key == item.exercise.key }) else {
            return ranked.first { $0.key != item.exercise.key }.map { self.item($0, region: region, request: plan.request, keeping: item) }
        }
        return self.item(ranked[(i + 1) % ranked.count], region: region, request: plan.request, keeping: item)
    }

    /// Lifts that would train a region, best first.
    func candidates(for region: BodyRegion, in pool: [LibraryExercise], request: PlanRequest, used: Set<String>, first: Bool) -> [LibraryExercise] {
        pool.compactMap { ex -> (LibraryExercise, Double)? in
            let emphasis = ExerciseTraits.emphasis(ex, on: region)
            // Secondary movers count (a row for the lats), primary movers score higher.
            guard emphasis >= 0.45, !used.contains(ExerciseTraits.movement(ex.name)) else { return nil }
            var score = emphasis * 2
            let compound = ExerciseTraits.isCompound(ex)
            // A big lift opens each muscle; the second pick for it isolates.
            if first { score += compound ? 1.2 : 0 } else { score += compound ? 0 : 0.6 }
            // A small muscle's slot goes to a lift aimed at it: Pull day gets
            // a curl, not a third row that happens to bend the elbows.
            if region.size == .small && !ExerciseTraits.aims(ex, at: region) { score -= 1.6 }
            if favorites.contains(ex.key) { score += 1.0 }
            if familiar[ex.key] != nil { score += 0.6 }
            let level = ExerciseTraits.level(ex)
            if request.level == .beginner && level == .beginner { score += 0.8 }
            if request.level == .advanced && level == .advanced && first { score += 0.3 }
            if request.goal == .strength && compound { score += 0.4 }
            // Strays onto muscles it wasn't asked for.
            let stray = ex.regions.filter { k, v in
                guard let r = BodyRegion(rawValue: k) else { return false }
                return r != region && !request.regions.contains(r) && v >= 0.3
            }.count
            score -= Double(stray) * 0.25
            // Gear-heavy lifts in a plan built from a sentence: plain gear wins ties.
            score -= Double(ex.equipment.count) * 0.05
            return (ex, score)
        }
        .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.name < $1.0.name }
        .map(\.0)
    }

    private func best(for region: BodyRegion, in pool: [LibraryExercise], request: PlanRequest, used: Set<String>, first: Bool) -> LibraryExercise? {
        candidates(for: region, in: pool, request: request, used: used, first: first).first
    }

    private func item(_ ex: LibraryExercise, region: BodyRegion?, request: PlanRequest, keeping old: Plan.Item? = nil) -> Plan.Item {
        let compound = ExerciseTraits.isCompound(ex)
        let (sets, reps, rest): (Int, RepTarget, Double) = switch (request.level, request.goal) {
        case (.beginner, _): (3, .range(min: 8, max: 12), 90)
        case (_, .strength): compound ? (4, .exact(5), 180) : (3, .range(min: 6, max: 8), 120)
        case (_, .endurance): (3, .range(min: 15, max: 20), 45)
        case (_, .muscle): compound ? (3, .range(min: 6, max: 10), 120) : (3, .range(min: 10, max: 12), 75)
        }
        let known = familiar[ex.key].flatMap { $0 > 0 ? $0 : nil }
        return Plan.Item(id: old?.id ?? UUID(), exercise: ex, region: region, sets: sets, reps: reps, rest: rest, weight: known)
    }

    /// Compounds before isolation, bigger muscles first, core and calves last.
    private func order(_ items: [Plan.Item]) -> [Plan.Item] {
        func rank(_ i: Plan.Item) -> Int {
            let last: Set<BodyRegion> = [.abs, .calves, .forearms]
            if let r = i.region, last.contains(r) { return 3 }
            if ExerciseTraits.isCompound(i.exercise) { return i.region?.size == .large ? 0 : 1 }
            return 2
        }
        return items.enumerated().sorted { a, b in
            let ra = rank(a.element), rb = rank(b.element)
            return ra != rb ? ra < rb : a.offset < b.offset
        }.map(\.element)
    }

    private func cardioFinisher(gear: Set<EquipmentKind>?, level: ExerciseTraits.Level) -> LibraryExercise? {
        let prefer = ["Rowing Machine", "Stationary Bike", "Assault Bike", "Elliptical", "Treadmill Running", "Stair Climber", "Jump Rope", "Jumping Jacks", "High Knees"]
        let options = library.filter { $0.isCardio && ExerciseTraits.fits($0, gear) && !["None"].elementsEqual($0.equipment) }
        return prefer.lazy.compactMap { name in options.first { $0.name == name } }.first ?? options.first
    }

    /// "Chest & triceps", "Push", "Full body": the split's name when the
    /// muscles make one, else the muscles themselves.
    static func name(for regions: [BodyRegion]) -> String {
        guard !regions.isEmpty else { return "Full body" }
        let set = Set(regions)
        let exact = Split.allCases.first { Set($0.regions) == set }
        if let exact { return exact.name }
        let close = Split.allCases.filter { set.isSubset(of: Set($0.regions)) && Set($0.regions).count - set.count <= 1 && set.count >= 3 }.first
        if let close { return close.name }
        if set.count >= 7 { return "Full body" }
        let labels = regions.prefix(3).map(\.label)
        let joined = labels.count > 1 ? labels.dropLast().joined(separator: ", ") + " & " + labels.last!.lowercased() : labels[0]
        return regions.count > 3 ? joined + " +\(regions.count - 3)" : joined
    }

    // MARK: Today

    /// Plans for today: each common split scored by how rested its muscles
    /// are, the best two built for the gym. A split leaning on anything still
    /// hot drops down the list.
    func suggestions(level: ExerciseTraits.Level, minutes: Int = 45) -> [(plan: Plan, readiness: Double)] {
        let splits: [Split] = [.push, .pull, .legs, .upper, .lower, .fullBody]
        let ready: [(Split, Double)] = splits.map { split -> (Split, Double) in
            let f = split.regions.map { recovery[$0]?.freshness ?? 1 }
            let mean = f.reduce(0, +) / Double(f.count)
            // The tiredest muscle counts double: one sore group spoils the day.
            return (split, (mean * 2 + (f.min() ?? 1)) / 3)
        }
        let scored = ready.sorted { (a: (Split, Double), b: (Split, Double)) -> Bool in
            // Among equally fresh splits, the narrower one is the better suggestion:
            // when everything's rested, Push beats Full body for variety's sake.
            let gap: Double = a.1 - b.1
            if abs(gap) > 0.04 { return gap > 0 }
            return a.0.regions.count < b.0.regions.count
        }
        var out: [(Plan, Double)] = []
        var covered = Set<BodyRegion>()
        for (split, score) in scored where out.count < 2 {
            // The second suggestion trains something else.
            if !covered.isEmpty && Set(split.regions).intersection(covered).count > 1 { continue }
            var plan = build(PlanRequest(regions: split.regions, minutes: minutes, level: level))
            plan.name = split.name
            plan.subtitle = Self.why(split: split, recovery: recovery)
            out.append((plan, score))
            covered.formUnion(split.regions)
        }
        return out
    }

    private static func why(split: Split, recovery: [BodyRegion: RegionRecovery]) -> String {
        let hours = split.regions.compactMap { recovery[$0]?.hoursSinceTrained }.min()
        guard let hours else { return "Not trained recently" }
        let days = Int(hours / 24)
        if days >= 2 { return "Last trained \(days) days ago" }
        let tired = split.regions.filter { (recovery[$0]?.freshness ?? 1) < 0.7 }
        if tired.isEmpty { return "Recovered since you last trained it" }
        return tired.map(\.label).joined(separator: ", ") + " still recovering"
    }
}

// MARK: - Starters

/// Workouts for someone who doesn't know where to start: short lists of
/// lifts a coach would hand a new member, with the gear each one needs.
/// If the gym lacks a lift, the builder swaps in one for the same muscle.
nonisolated struct Starter: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let pitch: String
    let minutes: Int
    let level: ExerciseTraits.Level
    let lifts: [String]
    let symbol: String

    static let all: [Starter] = [
        Starter(id: "first-day", name: "First day", pitch: "One lift per major muscle, nothing to learn twice.",
                minutes: 35, level: .beginner,
                lifts: ["Leg Press", "Chest Press Machine", "Lat Pulldown", "Seated Leg Curls", "Shoulder Press Machine", "Planks"],
                symbol: "1.circle"),
        Starter(id: "dumbbell-full", name: "Dumbbells only", pitch: "A full body session from one pair of dumbbells and a bench.",
                minutes: 40, level: .beginner,
                lifts: ["Goblet Squats", "Dumbbell Bench Press", "Single-Arm Dumbbell Row", "Romanian Deadlifts", "Dumbbell Shoulder Press", "Dead Bug"],
                symbol: "dumbbell"),
        Starter(id: "no-equipment", name: "No equipment", pitch: "Floor, wall and a bit of space. Good for a hotel room.",
                minutes: 25, level: .beginner,
                lifts: ["Push-Ups", "Reverse Lunges", "Glute Bridges", "Superman", "Wall Sits", "Planks"],
                symbol: "figure.cooldown"),
        Starter(id: "upper-basics", name: "Upper body basics", pitch: "Press, pull, shoulders and arms, in that order.",
                minutes: 45, level: .beginner,
                lifts: ["Dumbbell Bench Press", "Lat Pulldown", "Seated Cable Rows", "Seated Dumbbell Press", "Hammer Curls", "Tricep Pushdowns"],
                symbol: "figure.arms.open"),
        Starter(id: "lower-basics", name: "Lower body basics", pitch: "Legs and glutes with machines that guide the path.",
                minutes: 40, level: .beginner,
                lifts: ["Leg Press", "Seated Leg Curls", "Leg Extensions", "Machine Hip Thrusts", "Standing Calf Raises", "Dead Bug"],
                symbol: "figure.step.training"),
        Starter(id: "barbell-big-three", name: "The big lifts", pitch: "Squat, bench, row and hinge. For once the machines feel easy.",
                minutes: 60, level: .intermediate,
                lifts: ["Back Squats", "Bench Press", "Barbell Rows", "Romanian Deadlifts", "Overhead Press", "Hanging Knee Raises"],
                symbol: Symbol.newest("barbell", else: "figure.strengthtraining.traditional")),
    ]

    /// The starter as a plan for this gym. `swapped` counts lifts replaced
    /// because the gym doesn't have their gear.
    func plan(using builder: WorkoutBuilder) -> (plan: Plan, swapped: Int) {
        let request = PlanRequest(regions: [], minutes: minutes, level: level, goal: .muscle)
        var items: [Plan.Item] = []
        var swapped = 0
        var used = Set<String>()
        let pool = builder.library.filter { !$0.isCardio && ExerciseTraits.fits($0, builder.gear) && ExerciseTraits.level($0) <= max(level, .intermediate) }
        for name in lifts {
            guard let ex = builder.library.first(where: { $0.name == name }) else { continue }
            let region = ExerciseTraits.primary(ex)
            var pick = ex
            if !ExerciseTraits.fits(ex, builder.gear) || used.contains(ExerciseTraits.movement(ex.name)) {
                guard let region, let alt = builder.candidates(for: region, in: pool, request: request, used: used, first: ExerciseTraits.isCompound(ex)).first else { continue }
                pick = alt
                swapped += 1
            }
            used.insert(ExerciseTraits.movement(pick.name))
            let compound = ExerciseTraits.isCompound(pick)
            let reps: RepTarget = level == .beginner ? .range(min: 8, max: 12) : compound ? .range(min: 5, max: 8) : .range(min: 8, max: 12)
            items.append(Plan.Item(exercise: pick, region: region, sets: 3, reps: reps,
                                   rest: compound ? 120 : 75, weight: builder.familiar[pick.key].flatMap { $0 > 0 ? $0 : nil }))
        }
        return (Plan(name: name, subtitle: pitch, items: items, request: request), swapped)
    }
}
