import Foundation

/// Reads a sentence like "30 minutes of chest and arms, dumbbells only, I'm a
/// beginner" into a `PlanRequest`. Plain word matching, on the device, with
/// no network: it understands a few hundred phrasings well rather than
/// everything vaguely, and it reports what it understood so the person can
/// see and correct it.
nonisolated enum PlanParser {
    /// One thing understood, shown as a token the person can remove.
    struct Understood: Hashable, Identifiable, Sendable {
        enum Kind: Hashable, Sendable { case region(BodyRegion), minutes, level, goal, gear, avoid(String), spare(BodyRegion), cardio }
        let kind: Kind
        let label: String
        var id: String { "\(kind)" }
    }

    static func parse(_ text: String, base: PlanRequest = PlanRequest()) -> (request: PlanRequest, understood: [Understood]) {
        var request = base
        request.phrase = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var understood: [Understood] = []
        let s = " " + text.lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "&", with: " and ")
            .replacingOccurrences(of: ",", with: " , ")
            .replacingOccurrences(of: ".", with: " . ") + " "

        // MARK: What to leave out, read first so "no legs" isn't read as "legs".
        var masked = s
        for (pattern, kind) in negations {
            for match in matches(pattern, in: masked) {
                let phrase = match.trimmingCharacters(in: .whitespaces)
                if case .avoid(let name) = kind {
                    request.avoid.append(name)
                    understood.append(Understood(kind: kind, label: "No \(name.lowercased())"))
                } else if case .spare(let region) = kind, !request.spare.contains(region) {
                    request.spare.insert(region)
                    understood.append(Understood(kind: kind, label: "Easy on \(region.label.lowercased())"))
                }
                masked = masked.replacingOccurrences(of: phrase, with: " ")
            }
        }

        // MARK: Muscles
        var regions: [BodyRegion] = []
        func add(_ rs: [BodyRegion]) { for r in rs where !regions.contains(r) && !request.spare.contains(r) { regions.append(r) } }
        // Longest phrases first, so "upper back" wins over "back".
        // Named exercises aren't splits: "push-ups" is chest, not a push day.
        var text = masked
            .replacingOccurrences(of: "(push[ -]?ups?|press[ -]?ups?)", with: " chest ", options: .regularExpression)
            .replacingOccurrences(of: "(pull[ -]?ups?|chin[ -]?ups?)", with: " lats ", options: .regularExpression)
        for (words, rs) in regionWords.sorted(by: { $0.0.count > $1.0.count }) {
            if text.range(of: "(?<![a-z])\(words)(?![a-z])", options: .regularExpression) != nil {
                add(rs)
                text = text.replacingOccurrences(of: words, with: " ")
            }
        }
        if !regions.isEmpty {
            request.regions = regions
            let name = WorkoutBuilder.name(for: regions)
            understood.append(contentsOf: [Understood(kind: .region(regions[0]), label: name)])
        }

        // MARK: Time
        if let minutes = minutes(in: s) {
            request.minutes = minutes
            understood.append(Understood(kind: .minutes, label: "\(minutes) min"))
        }

        // MARK: Level
        let level: ExerciseTraits.Level? =
            has(s, ["beginner", "new to", "never lifted", "first time", "just starting", "starting out", "easy", "gentle", "noob", "novice"]) ? .beginner
            : has(s, ["advanced", "experienced", "hard", "brutal", "intense", "killer", "veteran"]) ? .advanced
            : has(s, ["intermediate"]) ? .intermediate : nil
        if let level {
            request.level = level
            understood.append(Understood(kind: .level, label: level.label))
        }

        // MARK: Goal
        let goal: PlanRequest.Goal? =
            has(s, ["strength", "strong", "heavy", "power", "1rm", "max out", "low rep"]) ? .strength
            : has(s, ["endurance", "tone", "toning", "light", "high rep", "burn", "sweat", "conditioning", "circuit"]) ? .endurance
            : has(s, ["muscle", "size", "hypertrophy", "bulk", "grow", "pump"]) ? .muscle : nil
        if let goal {
            request.goal = goal
            understood.append(Understood(kind: .goal, label: goal.label))
        }

        // MARK: Gear
        if let gear = gear(in: s) {
            request.equipment = gear.set
            understood.append(Understood(kind: .gear, label: gear.label))
        }

        // MARK: Cardio
        if has(s, ["cardio", "finisher", "conditioning", "run after", "some running", "bike after", "row after"]) {
            request.cardio = true
            understood.append(Understood(kind: .cardio, label: "Cardio to finish"))
        }

        return (request, understood)
    }

    /// Takes one understood thing back out.
    static func remove(_ item: Understood, from request: PlanRequest, base: PlanRequest = PlanRequest()) -> PlanRequest {
        var r = request
        switch item.kind {
        case .region: r.regions = []
        case .minutes: r.minutes = base.minutes
        case .level: r.level = base.level
        case .goal: r.goal = base.goal
        case .gear: r.equipment = base.equipment
        case .avoid(let name): r.avoid.removeAll { $0 == name }
        case .spare(let region): r.spare.remove(region)
        case .cardio: r.cardio = false
        }
        return r
    }

    // MARK: Vocabulary

    private static let regionWords: [(String, [BodyRegion])] = [
        ("full body", WorkoutBuilder.Split.fullBody.regions), ("full-body", WorkoutBuilder.Split.fullBody.regions),
        ("whole body", WorkoutBuilder.Split.fullBody.regions), ("everything", WorkoutBuilder.Split.fullBody.regions),
        ("total body", WorkoutBuilder.Split.fullBody.regions),
        ("upper body", WorkoutBuilder.Split.upper.regions), ("upper", WorkoutBuilder.Split.upper.regions),
        ("lower body", WorkoutBuilder.Split.lower.regions), ("lower", WorkoutBuilder.Split.lower.regions),
        ("push", WorkoutBuilder.Split.push.regions), ("pull", WorkoutBuilder.Split.pull.regions),
        ("legs", WorkoutBuilder.Split.legs.regions), ("leg day", WorkoutBuilder.Split.legs.regions), ("leg", WorkoutBuilder.Split.legs.regions),
        ("arms", WorkoutBuilder.Split.arms.regions), ("arm", WorkoutBuilder.Split.arms.regions), ("guns", [.biceps, .triceps]),
        ("chest", [.chest]), ("pecs", [.chest]), ("pec", [.chest]),
        ("shoulders", [.shoulders]), ("shoulder", [.shoulders]), ("delts", [.shoulders]), ("delt", [.shoulders]),
        ("biceps", [.biceps]), ("bicep", [.biceps]), ("bis", [.biceps]),
        ("triceps", [.triceps]), ("tricep", [.triceps]), ("tris", [.triceps]),
        ("forearms", [.forearms]), ("forearm", [.forearms]), ("grip", [.forearms]),
        ("abs", [.abs]), ("core", [.abs]), ("stomach", [.abs]), ("six pack", [.abs]), ("obliques", [.abs]),
        ("lats", [.lats]), ("lat", [.lats]), ("wings", [.lats]),
        ("upper back", [.upperBack, .lats]), ("traps", [.upperBack]), ("posture", [.upperBack, .shoulders]),
        ("lower back", [.lowerBack]), ("back", [.lats, .upperBack]),
        ("glutes", [.glutes]), ("glute", [.glutes]), ("butt", [.glutes]), ("booty", [.glutes]), ("bum", [.glutes]),
        ("quads", [.quads]), ("quad", [.quads]), ("thighs", [.quads, .hamstrings]),
        ("hamstrings", [.hamstrings]), ("hamstring", [.hamstrings]), ("hammies", [.hamstrings]),
        ("calves", [.calves]), ("calf", [.calves]),
        ("hips", [.hips, .glutes]),
    ]

    /// "no squats", "skip deadlifts", "bad knees": things to keep out.
    private static let negations: [(String, Understood.Kind)] = [
        (" (no|without|skip|avoid|not|hate|but no) (back )?squats?", .avoid("Squat")),
        (" (no|without|skip|avoid|not|hate|but no) (barbell )?deadlifts?", .avoid("Deadlift")),
        (" (no|without|skip|avoid|not|hate|but no) (pull ups?|pull-ups?|pullups?|chin ups?|chin-ups?)", .avoid("Pull-Up")),
        (" (no|without|skip|avoid|not|hate|but no) (push ups?|push-ups?|pushups?)", .avoid("Push-Up")),
        (" (no|without|skip|avoid|not|hate|but no) lunges?", .avoid("Lunge")),
        (" (no|without|skip|avoid|not|hate|but no) dips?", .avoid("Dip")),
        (" (no|without|skip|avoid|but no) (legs?|leg day)", .spare(.quads)),
        (" (bad|sore|hurt|injured|dodgy|weak|tweaked) knees?|knee (pain|injury|issues?)", .spare(.quads)),
        (" (bad|sore|hurt|injured|dodgy|tweaked) (lower )?back|(lower )?back (pain|injury|issues?)", .spare(.lowerBack)),
        (" (bad|sore|hurt|injured|dodgy|tweaked) shoulders?|shoulder (pain|injury|issues?)", .spare(.shoulders)),
        (" (bad|sore|hurt|injured|dodgy|tweaked) wrists?|wrist (pain|injury|issues?)", .spare(.forearms)),
        (" (sore|tired|fried|dead) (legs?|quads)", .spare(.quads)),
        (" (sore|tired|fried|dead) chest", .spare(.chest)),
        (" (sore|tired|fried|dead) arms?", .spare(.biceps)),
    ]

    private static let numberWords: [String: Int] = [
        "ten": 10, "fifteen": 15, "twenty": 20, "thirty": 30, "forty": 40, "forty five": 45, "forty-five": 45,
        "fifty": 50, "sixty": 60, "ninety": 90,
    ]

    private static func minutes(in s: String) -> Int? {
        if let m = firstGroup("(\\d{1,3})\\s*(-|to)?\\s*(min|mins|minutes|minute|m)(?![a-z])", in: s).flatMap(Int.init) { return clamp(m) }
        if let h = firstGroup("(\\d(\\.\\d)?)\\s*(h|hr|hrs|hour|hours)(?![a-z])", in: s).flatMap(Double.init) { return clamp(Int(h * 60)) }
        for (word, value) in numberWords.sorted(by: { $0.key.count > $1.key.count }) where s.contains(" \(word) min") { return value }
        if has(s, ["half an hour", "half hour"]) { return 30 }
        if has(s, ["an hour and a half", "hour and a half"]) { return 90 }
        if has(s, ["an hour", "one hour", "1 hour"]) { return 60 }
        if has(s, ["quick", "short", "fast", "lunch break", "no time"]) { return 25 }
        if has(s, ["long", "big session", "marathon"]) { return 75 }
        return nil
    }

    private static func clamp(_ m: Int) -> Int { min(120, max(10, m)) }

    private static func gear(in s: String) -> (set: Set<EquipmentKind>, label: String)? {
        if has(s, ["no equipment", "bodyweight", "body weight", "no weights", "calisthenics", "nothing but", "at home with nothing", "hotel room", "no gym"]) {
            return ([], "No equipment")
        }
        var set = Set<EquipmentKind>()
        if has(s, ["dumbbell", "db ", "dbs"]) { set.formUnion([.dumbbells, .bench]) }
        if has(s, ["kettlebell", "kb "]) { set.insert(.kettlebells) }
        if has(s, ["band"]) { set.insert(.bands) }
        if has(s, ["barbell", "bar and plates", "power rack", "squat rack"]) { set.formUnion([.barbell, .rack, .bench]) }
        if has(s, ["cable"]) { set.insert(.cables) }
        if has(s, ["machine"]) { set.formUnion([.machines, .cables]) }
        if has(s, ["pull up bar", "pull-up bar", "pullup bar"]) { set.insert(.pullUpBar) }
        guard !set.isEmpty else { return nil }
        // "Dumbbells only" means only; "with dumbbells" adds to nothing either, since
        // the request still runs through the gym, so treat both as the whole kit.
        let names = EquipmentKind.allCases.filter { set.contains($0) && $0 != .bench && $0 != .rack }.map { $0.label.lowercased() }
        return (set, (names.first.map { $0.prefix(1).uppercased() + $0.dropFirst() } ?? "Your gear") + (names.count > 1 ? " +\(names.count - 1)" : "") + (has(s, ["only", "just"]) ? " only" : ""))
    }

    // MARK: Matching

    private static func has(_ s: String, _ words: [String]) -> Bool {
        words.contains { s.contains($0) }
    }

    private static func matches(_ pattern: String, in s: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = s as NSString
        return re.matches(in: s, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range) }
    }

    private static func firstGroup(_ pattern: String, in s: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length)),
              m.numberOfRanges > 1 else { return nil }
        return (s as NSString).substring(with: m.range(at: 1))
    }
}
