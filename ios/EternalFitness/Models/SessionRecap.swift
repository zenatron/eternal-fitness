import Foundation

/// The finished workout lift by lift, for the "saved" screen: what each lift
/// came to, against last time, and what to load next time. Read from the
/// session before finishing clears it, with last time's numbers from the
/// lookup the workout screen already made.
nonisolated struct SessionRecap: Sendable {
    struct DoneSet: Hashable, Sendable {
        var weight: Double
        var reps: Int
        var rpe: Double?
        var e1rm: Double? { OneRepMax.estimate(weight: weight, reps: reps) }
        var volume: Double { weight * Double(reps) }
    }

    /// One bar in the "every set" strip.
    struct SetMark: Hashable, Sendable {
        var volume: Double
        var liftKey: String
    }

    /// Double progression: earn the reps at a weight, then add weight.
    enum NextTime: Hashable, Sendable {
        /// Every set reached the top of the range: load more.
        case add(weight: Double, reps: Int, reason: String)
        /// In range but not at the top: same weight, one more rep.
        case rep(weight: Double, reps: Int, reason: String)
        /// Reps fell short or the set was all-out: stay put.
        case hold(weight: Double, reps: Int, reason: String)

        var weight: Double { switch self { case .add(let w, _, _), .rep(let w, _, _), .hold(let w, _, _): w } }
        var reps: Int { switch self { case .add(_, let r, _), .rep(_, let r, _), .hold(_, let r, _): r } }
        var reason: String { switch self { case .add(_, _, let s), .rep(_, _, let s), .hold(_, _, let s): s } }
        var isIncrease: Bool { if case .add = self { true } else { false } }
    }

    struct Lift: Identifiable, Hashable, Sendable {
        var key: String
        var name: String
        var sets: [DoneSet]
        var previous: [DoneSet]
        var repTarget: RepTarget?
        /// The smallest jump worth suggesting: a pair of the small plates on a
        /// bar, otherwise the next dumbbell or pin.
        var step: Double
        var id: String { key }

        var top: DoneSet? { sets.max { ($0.e1rm ?? 0, $0.volume) < ($1.e1rm ?? 0, $1.volume) } }
        var e1rm: Double? { sets.compactMap(\.e1rm).max() }
        var previousE1rm: Double? { previous.compactMap(\.e1rm).max() }
        var volume: Double { sets.reduce(0) { $0 + $1.volume } }
        var previousVolume: Double { previous.reduce(0) { $0 + $1.volume } }

        /// Against last time, as a fraction: the top set's e1RM when it moved,
        /// else total volume, so a lift that matched its best set but did more
        /// work (a volume record) still shows its gain.
        var change: Double? {
            let strength = e1rm.flatMap { now in previousE1rm.flatMap { $0 > 0 ? now / $0 - 1 : nil } }
            let work = previousVolume > 0 && volume > 0 ? volume / previousVolume - 1 : nil
            if let strength, abs(strength) >= 0.005 { return strength }
            return work ?? strength
        }

        /// The weight most sets used (the heavier on a tie): a one-off heavy
        /// first set or a drop at the end doesn't set next time's weight.
        var workingWeight: Double? {
            let counts = Dictionary(sets.filter { $0.weight > 0 }.map { ($0.weight, 1) }, uniquingKeysWith: +)
            return counts.max { ($0.value, $0.key) < ($1.value, $1.key) }?.key
        }

        var nextTime: NextTime? {
            guard let heaviest = workingWeight else { return nil }
            let working = sets.enumerated().filter { $0.element.weight == heaviest }
            let reps = working.map(\.element.reps)
            guard let fewest = reps.min(), let most = reps.max() else { return nil }
            let (low, high): (Int, Int) = switch repTarget {
            case .range(let a, let b)?: (a, b)
            case .exact(let n)?: (n, n)
            // No target: whatever the best set managed is the bar to clear.
            case nil: (most, most)
            }
            let allOut = working.contains { ($0.element.rpe ?? 0) >= 10 }
            if let short = working.first(where: { $0.element.reps < low }) {
                return .hold(weight: heaviest, reps: high,
                             reason: "Set \(short.offset + 1) dropped to \(short.element.reps) reps. Repeat this weight.")
            }
            if fewest >= high && !allOut {
                return .add(weight: heaviest + step, reps: low,
                            reason: working.count == 1 ? "You hit \(fewest) reps. Time to add weight."
                                                       : "Every set hit \(high) reps. Time to add weight.")
            }
            if allOut {
                return .hold(weight: heaviest, reps: high, reason: "A set went to failure. Repeat this weight.")
            }
            let target = min(high, fewest + 1)
            return .rep(weight: heaviest, reps: target,
                        reason: fewest == most ? "You got \(fewest) reps on every set. Go for \(target)."
                                               : "Your weakest set was \(fewest) reps. Go for \(target) on every set.")
        }
    }

    var templateId: String
    var templateName: String
    var lifts: [Lift]
    var marks: [SetMark]
}

extension SessionRecap {
    @MainActor
    static func make(from active: ActiveSession, controller: WorkoutController, metric: Bool,
                     lastTime: [String: LastPerformance], lookup: (String) -> LibraryExercise?) -> SessionRecap {
        var lifts: [Lift] = []
        var marks: [SetMark] = []
        for ex in active.template.exercises {
            let library = lookup(ex.exerciseKey)
            guard !(library?.isCardio ?? false) else { continue }
            let done = controller.performance(for: ex).sets.filter(\.isDone).compactMap { s -> DoneSet? in
                guard let r = s.actualReps, r > 0 else { return nil }
                return DoneSet(weight: s.actualWeight ?? 0, reps: r, rpe: s.actualRpe)
            }
            guard !done.isEmpty else { continue }
            marks += done.map { SetMark(volume: $0.volume, liftKey: ex.exerciseKey) }
            let previous = (lastTime[ex.exerciseKey]?.sets ?? []).compactMap { s -> DoneSet? in
                guard let r = s.reps, r > 0 else { return nil }
                return DoneSet(weight: s.weight ?? 0, reps: r)
            }
            let barbell = library?.barbell ?? false
            let step = barbell ? (metric ? 2.5 : 5) : (metric ? 1 : 2.5)
            // A lift trained twice in one workout counts once, with all its sets.
            if let i = lifts.firstIndex(where: { $0.key == ex.exerciseKey }) {
                lifts[i].sets += done
            } else {
                lifts.append(Lift(key: ex.exerciseKey, name: ex.name, sets: done, previous: previous,
                                  repTarget: ex.sets.first(where: { $0.type == "standard" })?.targetReps ?? ex.sets.first?.targetReps,
                                  step: step))
            }
        }
        return SessionRecap(templateId: active.templateId, templateName: active.templateName, lifts: lifts, marks: marks)
    }
}
