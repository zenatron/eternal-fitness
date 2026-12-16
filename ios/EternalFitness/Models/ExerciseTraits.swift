import Foundation

/// What the library doesn't say outright about an exercise, read from what it
/// does: which gear it needs, how hard it is to learn, whether it's a big
/// compound lift, and where most of its work lands.
nonisolated enum ExerciseTraits {
    // MARK: Equipment

    /// The library names equipment two ways in one list: things you load
    /// ("Barbell, Dumbbells" — either will do) and stations the lift happens
    /// on ("Bench", "Pull-up Bar" — needed). Attachments ride with the cable
    /// stack and are never the reason a lift is out.
    private enum Role { case load, station, attachment }

    private static let table: [String: (EquipmentKind?, Role)] = [
        "Dumbbells": (.dumbbells, .load),
        "Barbell": (.barbell, .load), "Olympic Barbell": (.barbell, .load), "Weight Plates": (.barbell, .load),
        "EZ-Curl Bar": (.barbell, .load), "Trap Bar": (.barbell, .load),
        "Landmine": (.barbell, .station), "Chains": (.barbell, .station),
        "Power Rack": (.rack, .station), "Squat Rack": (.rack, .station),
        "Bench": (.bench, .station), "Incline Bench": (.bench, .station), "Decline Bench": (.bench, .station),
        "Adjustable Bench": (.bench, .station), "Preacher Bench": (.bench, .station),
        "Kettlebell": (.kettlebells, .load),
        "Cable Machine": (.cables, .load), "Cable Crossover": (.cables, .load), "Lat Pulldown Machine": (.cables, .load),
        "Seated Row Machine": (.cables, .load), "Functional Trainer": (.cables, .load), "Pulley System": (.cables, .load),
        "Rope Attachment": (nil, .attachment), "D-Handle": (nil, .attachment), "V-Bar": (nil, .attachment),
        "Lat Bar": (nil, .attachment), "Ankle Strap": (nil, .attachment),
        "Pull-up Bar": (.pullUpBar, .station), "Bar": (.pullUpBar, .station),
        "Dip Bars": (.dipStation, .station), "Parallel Bars": (.dipStation, .station), "Captain's Chair": (.dipStation, .station),
        "Roman Chair": (.machines, .station), "GHD": (.machines, .station),
        "Resistance Band": (.bands, .load), "TRX Suspension Trainer": (.bands, .load), "Gymnastic Rings": (.pullUpBar, .station),
        "Plyometric Box": (.smallGear, .station), "Box": (.smallGear, .station), "Medicine Ball": (.smallGear, .load),
        "Slam Ball": (.smallGear, .load), "Ab Wheel": (.smallGear, .load), "Jump Rope": (.smallGear, .load), "Grip Trainer": (.smallGear, .load),
        "Treadmill": (.cardioMachines, .load), "Stationary Bike": (.cardioMachines, .load), "Rowing Machine": (.cardioMachines, .load),
        "Elliptical": (.cardioMachines, .load), "Stair Climber": (.cardioMachines, .load), "Assault Bike": (.cardioMachines, .load),
        "Ski Erg": (.cardioMachines, .load),
        "Battle Ropes": (.conditioning, .load), "Prowler Sled": (.conditioning, .load), "Tire": (.conditioning, .station),
        "Sledgehammer": (.conditioning, .load), "Sandbag": (.conditioning, .load),
        // Bodyweight, the outdoors and the pool are never ruled out by a gym.
        "Body Weight": (nil, .load), "None": (nil, .load), "Bicycle": (nil, .load), "Pool": (nil, .load),
    ]

    /// The group a library equipment name belongs to; machines by name.
    static func kind(of equipment: String) -> EquipmentKind? {
        if let hit = table[equipment] { return hit.0 }
        return equipment.localizedCaseInsensitiveContains("machine") ? .machines : nil
    }

    private static func role(of equipment: String) -> Role {
        table[equipment]?.1 ?? .load
    }

    /// Can this be done with that gear? Every station it needs, and at least
    /// one thing to load it with. Nil gear means no limit.
    static func fits(_ exercise: LibraryExercise, _ gear: Set<EquipmentKind>?) -> Bool {
        guard let gear else { return true }
        var loads: [EquipmentKind?] = []
        for name in exercise.equipment {
            switch role(of: name) {
            case .attachment: continue
            case .station: if let k = kind(of: name), !gear.contains(k) { return false }
            case .load: loads.append(kind(of: name))
            }
        }
        return loads.isEmpty || loads.contains { $0 == nil || gear.contains($0!) }
    }

    /// The groups a lift would need at a minimum, for "needs a cable stack".
    static func missing(_ exercise: LibraryExercise, _ gear: Set<EquipmentKind>?) -> [EquipmentKind] {
        guard let gear, !fits(exercise, gear) else { return [] }
        let kinds = exercise.equipment.compactMap { role(of: $0) == .attachment ? nil : kind(of: $0) }
        return Array(Set(kinds).subtracting(gear)).sorted { $0.rawValue < $1.rawValue }
    }

    // MARK: Difficulty

    enum Level: Int, Comparable, CaseIterable, Sendable {
        case beginner, intermediate, advanced
        static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
        var label: String {
            switch self { case .beginner: "Beginner"; case .intermediate: "Intermediate"; case .advanced: "Advanced" }
        }
    }

    /// Lifts that are safe to learn alone and hard to get badly wrong:
    /// machines and cables guide the path, and these free-weight and
    /// bodyweight moves are the ones coaches start people on.
    private static let beginnerNames: Set<String> = [
        "Dumbbell Bench Press", "Push-Ups", "Incline Push-Ups", "Chest Press Machine", "Pec Deck Flys", "Cable Chest Flys",
        "Lat Pulldown", "Close-Grip Lat Pulldown", "Seated Cable Rows", "Dumbbell Rows", "Single-Arm Dumbbell Row",
        "Chest-Supported Row", "Band Pull-Aparts", "Face Pulls", "Dumbbell Shrugs",
        "Shoulder Press Machine", "Seated Dumbbell Press", "Dumbbell Shoulder Press", "Lateral Raises", "Dumbbell Lateral Raises",
        "Cable Lateral Raises", "Machine Lateral Raises", "Rear Delt Flys", "Front Raises",
        "Bicep Curls", "Dumbbell Bicep Curls", "Hammer Curls", "Cable Curls", "Concentration Curls", "Preacher Curls",
        "Tricep Pushdowns", "Overhead Tricep Extension", "Cable Overhead Extension", "Kickbacks", "Bench Dips",
        "Goblet Squats", "Leg Press", "Leg Extensions", "Hamstring Curls", "Seated Leg Curls", "Lying Leg Curls",
        "Reverse Lunges", "Step-Ups", "Glute Bridges", "Machine Hip Thrusts", "Hip Adductions", "Hip Abductions",
        "Calf Raises", "Standing Calf Raises", "Seated Calf Raises", "Wall Sits", "Smith Machine Squats",
        "Planks", "Side Planks", "Dead Bug", "Bird Dog", "Crunches", "Cable Crunches", "Ab Crunch Machine", "Pallof Press",
        "Back Extensions", "Superman", "Farmer's Walk",
        "Treadmill Running", "Walking", "Stationary Bike", "Elliptical", "Rowing Machine", "Stair Climber",
    ]

    /// Skills before they're exercises: they need coaching, mobility or a
    /// strength base first.
    private static let advancedNames: Set<String> = [
        "Handstand Push-Ups", "Toes to Bar", "Nordic Curls", "Nordic Hamstring Curl", "Glute Ham Raise", "Front Squats",
        "Zercher Squat", "Good Mornings", "Clean and Press", "Turkish Get-Ups", "Pendlay Row", "Sissy Squat", "JM Press",
        "Tire Flips", "Sledgehammer Swings", "Weighted Chains Squats", "Deadlifts", "Conventional Deadlifts", "Sumo Deadlifts",
        "Wide-Grip Pull-Ups", "Meadows Row", "Viking Press", "Decline Bench Press", "Thrusters",
    ]

    static func level(_ exercise: LibraryExercise) -> Level {
        if advancedNames.contains(exercise.name) { return .advanced }
        if beginnerNames.contains(exercise.name) { return .beginner }
        // A machine guides the path whatever it's called.
        let guided = !exercise.equipment.isEmpty && exercise.equipment.allSatisfy { e in
            let k = kind(of: e)
            return k == .machines || k == .cables || role(of: e) == .attachment
        }
        return guided ? .beginner : .intermediate
    }

    // MARK: Shape

    /// Several muscles at once: squats, presses, rows, hinges.
    static func isCompound(_ exercise: LibraryExercise) -> Bool {
        // Single-joint movements by name first: a curl lists biceps, brachialis
        // and forearms but is still one joint, and gets isolation reps and rest.
        let name = exercise.name.lowercased()
        if isolationWords.contains(where: { name.contains($0) }) { return false }
        return exercise.regions.filter { $0.value >= 0.25 }.count >= 2 || exercise.muscles.count >= 3
    }

    private static let isolationWords = [
        "curl", "raise", "fly", "flye", "extension", "pushdown", "push down", "kickback", "shrug",
        "crunch", "pec deck", "face pull", "wrist", "adduct", "abduct", "calf", "reverse fly",
    ]

    /// Where most of the work lands.
    static func primary(_ exercise: LibraryExercise) -> BodyRegion? {
        exercise.regions.max { $0.value < $1.value }.flatMap { BodyRegion(rawValue: $0.key) }
    }

    /// Carries and holds are done for time, not reps; a built plan only
    /// prescribes reps, so it leaves them out.
    static func isTimed(_ exercise: LibraryExercise) -> Bool {
        let name = exercise.name.lowercased()
        return ["farmer", "carry", "suitcase walk", "plank", " hold", "dead hang", "wall sit", "l-sit"].contains { name.contains($0) }
    }

    /// Whether the lift is mainly for this region: it carries clearly more
    /// than any other. A seal row spreads evenly over back and biceps; a curl doesn't.
    static func aims(_ exercise: LibraryExercise, at region: BodyRegion) -> Bool {
        let mine = exercise.regions[region.rawValue] ?? 0
        let rest = exercise.regions.filter { $0.key != region.rawValue }.values.max() ?? 0
        return mine > 0 && mine >= rest * 1.4
    }

    /// How much of the lift's work lands on a region, 0…1, against its own biggest.
    static func emphasis(_ exercise: LibraryExercise, on region: BodyRegion) -> Double {
        let top = exercise.regions.values.max() ?? 0
        guard top > 0 else { return 0 }
        return (exercise.regions[region.rawValue] ?? 0) / top
    }

    /// The library lists a few lifts twice ("Lateral Raises" and "Dumbbell
    /// Lateral Raises"). This folds them so a plan never holds both.
    static func stem(_ name: String) -> String {
        var words = name.lowercased()
            .replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: "(cardio)", with: "")
            .split(separator: " ").map(String.init)
        words.removeAll { ["dumbbell", "barbell", "the"].contains($0) }
        return words.map { $0.hasSuffix("s") && $0.count > 3 ? String($0.dropLast()) : $0 }.joined(separator: " ")
    }

    /// The movement a lift belongs to, so a plan doesn't hold Chin-Ups and
    /// Pull-Ups side by side. Lifts outside a known movement are their own.
    static func movement(_ name: String) -> String {
        let s = stem(name)
        if s.contains("pull up") || s.contains("pullup") || s.contains("chin up") || s.contains("chinup") || s.contains("pulldown") || s.contains("pull down") {
            return "vertical pull"
        }
        if s.contains("dip") && !s.contains("hip") { return "dip" }
        return s
    }

    /// How the muscle groups read on the picker's filter, in the order a
    /// person scans a body: top to bottom, front before back.
    static let regionOrder: [BodyRegion] = [
        .chest, .shoulders, .biceps, .triceps, .forearms, .abs, .lats, .upperBack, .lowerBack, .glutes, .quads, .hamstrings, .calves, .hips,
    ]
}
