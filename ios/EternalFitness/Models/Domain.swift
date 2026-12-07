import Foundation

// Ports of the web's pure functions. Each names its source so the two can be
// kept in step: the numbers a person sees must not depend on which app they
// opened.

// MARK: utils/levels.ts

enum Levels {
    /// Level 2 comes at 250 XP and level 3 at 875; from there, level N to N+1
    /// costs 400 + 25·N.
    /// See utils/levels.ts for the pacing. Keep the two in step.
    private static let firstLevel = 250
    private static let costBase = 400
    private static let costStep = 25

    static func level(for points: Int) -> Int {
        guard points >= firstLevel else { return 1 }
        let a = Double(costStep) / 2, b = Double(costBase) + Double(costStep) / 2
        var level = Int((-b + (b * b + 4 * a * Double(points)).squareRoot()) / (2 * a)) + 1
        while xp(forLevel: level + 1) <= points { level += 1 }
        while level > 2 && xp(forLevel: level) > points { level -= 1 }
        return max(2, level)
    }

    /// XP at which `level` starts.
    static func xp(forLevel level: Int) -> Int {
        guard level > 1 else { return 0 }
        guard level > 2 else { return firstLevel }
        let n = level - 1
        return costBase * n + costStep * n * (n + 1) / 2
    }

    /// 0...1 through the current level.
    static func progress(points: Int) -> Double {
        let l = level(for: points)
        let lo = xp(forLevel: l), hi = xp(forLevel: l + 1)
        guard hi > lo else { return 1 }
        return min(1, max(0, Double(points - lo) / Double(hi - lo)))
    }

    /// The rank's name: the heat this level has reached.
    static func title(for level: Int) -> String { MetalTier.of(level).name }
}

/// Ranks are metals, in the order of the heat it takes to melt them
/// (METAL_TIERS in utils/levels.ts). Gallium melts in your hand; tungsten
/// holds out past 3,400 °C; neutron-star matter doesn't melt at all.
enum MetalTier: Int, CaseIterable, Identifiable, Comparable {
    case gallium, bismuth, lead, magnesium, aluminium, bronze, gold, inconel
    case damascus, titanium, iridium, osmium, tungsten, carbide, neutronium

    var id: Int { rawValue }
    static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }

    static func of(_ level: Int) -> MetalTier {
        allCases.last { level >= $0.minLevel } ?? .gallium
    }

    var name: String {
        switch self {
        case .gallium: "Gallium"; case .bismuth: "Bismuth"; case .lead: "Lead"; case .magnesium: "Magnesium"
        case .aluminium: "Aluminium"; case .bronze: "Bronze"; case .gold: "Gold"; case .inconel: "Inconel"
        case .damascus: "Damascus"; case .titanium: "Titanium"; case .iridium: "Iridium"; case .osmium: "Osmium"
        case .tungsten: "Tungsten"; case .carbide: "Carbide"; case .neutronium: "Neutronium"
        }
    }

    var minLevel: Int {
        [1, 3, 5, 10, 15, 20, 25, 30, 40, 50, 60, 70, 80, 90, 100][rawValue]
    }

    /// The first level of the next rank, if there is one.
    var nextLevel: Int? { MetalTier(rawValue: rawValue + 1)?.minLevel }

    /// Melting point in °C; nil for neutronium, which no forge melts.
    var celsius: Int? {
        [30, 271, 327, 650, 660, 950, 1064, 1330, 1425, 1668, 2446, 3033, 3422, 3990, nil][rawValue]
    }

    /// Alloys and the carbide melt over a range, so their figure is approximate.
    private var approximate: Bool { [.bronze, .inconel, .damascus, .carbide].contains(self) }

    /// "melts at 660°C", or what neutronium does instead.
    func meltingPoint(metric: Bool) -> String {
        guard let c = celsius else { return "never melts" }
        let value = metric ? c : Int((Double(c) * 9 / 5 + 32).rounded())
        return "melts at " + (approximate ? "~" : "") + value.formatted() + (metric ? "°C" : "°F")
    }

    /// How hot the reward screen's billet stays for this rank: hotter the
    /// further up the scale, so a veteran's metal still glows.
    var heat: Double { 0.28 + 0.72 * Double(rawValue) / Double(Self.allCases.count - 1) }
}

// MARK: utils/oneRepMax.ts

nonisolated enum OneRepMax {
    static let maxReps = 12

    /// Mean of Epley and Brzycki; nil past 12 reps, where both stop meaning much.
    static func estimate(weight: Double, reps: Int) -> Double? {
        guard weight > 0, reps > 0, reps <= maxReps else { return nil }
        if reps == 1 { return weight }
        let epley = weight * (1 + Double(reps) / 30)
        let brzycki = weight * (36 / (37 - Double(reps)))
        return (epley + brzycki) / 2
    }
}

// MARK: lib/volume.ts

enum Volume {
    static func set(_ set: PerformedSet, perSide: Bool?) -> Double {
        guard set.isDone else { return 0 }
        return Double(set.actualReps ?? 0) * (set.actualWeight ?? 0) * ((perSide ?? false) ? 2 : 1)
    }

    static func sets(_ sets: [PerformedSet], perSide: Bool?) -> Double {
        sets.reduce(0) { $0 + set($1, perSide: perSide) }
    }
}

// MARK: utils/plates.ts

struct Bar: Identifiable, Hashable {
    let id: String
    let name: String
    let kg: Double
    let lb: Double
    func weight(metric: Bool) -> Double { metric ? kg : lb }

    static let all: [Bar] = [
        Bar(id: "olympic", name: "Olympic bar", kg: 20, lb: 45),
        Bar(id: "womens", name: "Women's bar", kg: 15, lb: 35),
        Bar(id: "training", name: "Training bar", kg: 10, lb: 25),
        Bar(id: "ez", name: "EZ-curl bar", kg: 7.5, lb: 15),
        Bar(id: "trap", name: "Trap bar", kg: 25, lb: 55),
        Bar(id: "none", name: "No bar", kg: 0, lb: 0),
    ]

    static func find(_ id: String?) -> Bar { all.first { $0.id == id } ?? all[0] }

    /// The name on a chip, where the weight follows it: "Olympic 45".
    var shortName: String { name.replacingOccurrences(of: " bar", with: "").replacingOccurrences(of: "-curl", with: "") }
}

struct PlateLoading {
    var perSide: [(plate: Double, count: Int)]
    var achieved: Double
    var target: Double
    var exact: Bool
    var belowBar: Bool
}

enum Plates {
    static let kg: [Double] = [25, 20, 15, 10, 5, 2.5, 1.25]
    static let lb: [Double] = [45, 35, 25, 10, 5, 2.5]

    static func load(target: Double, bar: Double, metric: Bool) -> PlateLoading {
        let eps = 1e-6
        let belowBar = target < bar - eps
        guard target > 0, !belowBar else {
            return PlateLoading(perSide: [], achieved: bar, target: target, exact: abs(bar - target) < eps, belowBar: belowBar)
        }
        var remaining = (target - bar) / 2
        var perSide: [(Double, Int)] = []
        for plate in metric ? kg : lb where remaining >= plate - eps {
            let count = Int(((remaining + eps) / plate).rounded(.down))
            guard count > 0 else { continue }
            perSide.append((plate, count))
            remaining -= Double(count) * plate
        }
        let achieved = bar + perSide.reduce(0) { $0 + $1.0 * Double($1.1) } * 2
        return PlateLoading(perSide: perSide, achieved: achieved, target: target, exact: abs(achieved - target) < eps, belowBar: false)
    }
}

// MARK: lib/muscleRegions.ts + utils/recovery.ts

nonisolated enum BodyRegion: String, CaseIterable, Identifiable, Sendable {
    case chest, shoulders, biceps, triceps, forearms, abs, lats, upperBack, lowerBack, glutes, quads, hamstrings, calves, hips
    var id: String { rawValue }

    enum Size { case large, medium, small }

    var label: String {
        switch self {
        case .chest: "Chest"; case .shoulders: "Shoulders"; case .biceps: "Biceps"; case .triceps: "Triceps"
        case .forearms: "Forearms"; case .abs: "Core"; case .lats: "Lats"; case .upperBack: "Upper back"
        case .lowerBack: "Lower back"; case .glutes: "Glutes"; case .quads: "Quads"; case .hamstrings: "Hamstrings"
        case .calves: "Calves"; case .hips: "Hips"
        }
    }

    var size: Size {
        switch self {
        case .chest, .lats, .upperBack, .glutes, .quads, .hamstrings: .large
        case .shoulders, .abs, .lowerBack: .medium
        case .biceps, .triceps, .forearms, .calves, .hips: .small
        }
    }

    var halfLifeHours: Double {
        switch size { case .large: 30; case .medium: 24; case .small: 18 }
    }

    var capacity: Double {
        switch size { case .large: 7; case .medium: 5; case .small: 3.5 }
    }
}

struct RegionRecovery: Identifiable, Hashable {
    let region: BodyRegion
    /// 1 is fully recovered, 0 is spent.
    let freshness: Double
    let hoursSinceTrained: Double?
    var id: BodyRegion { region }

    enum Status: String {
        case fresh, ready, moderate, fatigued, spent
        var label: String {
            switch self {
            case .fresh: "Fresh"; case .ready: "Ready"; case .moderate: "Moderate"; case .fatigued: "Fatigued"; case .spent: "Needs rest"
            }
        }
    }

    var status: Status {
        switch freshness {
        case 0.9...: .fresh
        case 0.7...: .ready
        case 0.45...: .moderate
        case 0.2...: .fatigued
        default: .spent
        }
    }

    /// How hot the region still is: the share of its capacity not yet shed.
    var heat: Double { 1 - freshness }
}

enum Recovery {
    static func compute(events: [RecoveryPayload.Event], now: Date = .now) -> [BodyRegion: RegionRecovery] {
        var fatigue: [BodyRegion: Double] = [:]
        var last: [BodyRegion: Double] = [:]
        for event in events {
            let hours = max(0, now.timeIntervalSince(event.at) / 3600)
            for region in BodyRegion.allCases {
                let load = event.load[region.rawValue] ?? 0
                guard load > 0 else { continue }
                fatigue[region, default: 0] += load * pow(0.5, hours / region.halfLifeHours)
                if last[region].map({ hours < $0 }) ?? true { last[region] = hours }
            }
        }
        var out: [BodyRegion: RegionRecovery] = [:]
        for region in BodyRegion.allCases {
            let freshness = max(0, min(1, 1 - (fatigue[region] ?? 0) / region.capacity))
            out[region] = RegionRecovery(region: region, freshness: freshness, hoursSinceTrained: last[region])
        }
        return out
    }

    /// How well a template suits today: the load-weighted freshness of the
    /// regions it would work. Mirrors the intent of utils/trainingSuggestions.ts.
    /// How much of a template's work lands on each region (sets × region weight).
    static func load(of template: WorkoutTemplate, library: [String: LibraryExercise]) -> [BodyRegion: Double] {
        var load: [BodyRegion: Double] = [:]
        for exercise in template.exercises {
            guard let lib = library[exercise.exerciseKey] ?? library.values.first(where: { $0.name == exercise.name }) else { continue }
            for (key, weight) in lib.regions {
                if let region = BodyRegion(rawValue: key) { load[region, default: 0] += weight * Double(exercise.sets.count) }
            }
        }
        return load
    }

    static func readiness(of template: WorkoutTemplate, library: [String: LibraryExercise], recovery: [BodyRegion: RegionRecovery]) -> (score: Double, tired: [BodyRegion])? {
        let load = load(of: template, library: library)
        let total = load.values.reduce(0, +)
        guard total > 0 else { return nil }
        let score = load.reduce(0) { $0 + $1.value * (recovery[$1.key]?.freshness ?? 1) } / total
        let tired = load.keys
            .filter { (load[$0] ?? 0) / total > 0.12 && (recovery[$0]?.freshness ?? 1) < 0.45 }
            .sorted { (recovery[$0]?.freshness ?? 1) < (recovery[$1]?.freshness ?? 1) }
        return (score, tired)
    }
}
