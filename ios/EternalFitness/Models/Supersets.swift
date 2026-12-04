import Foundation
import SwiftUI // Array.move(fromOffsets:toOffset:)

/// Two or more lifts done back to back, one set of each per round, with the
/// rest taken after the round instead of after every set.
///
/// Stored where the web's types already put it: `structure.supersets` on the
/// template JSON (src/types/workout.ts › Superset), as a list of exercise ids.
/// Members are always adjacent in the exercise list; `normalisingSupersets()`
/// keeps it that way after a reorder.
nonisolated struct Superset: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var name: String
    var exercises: [String]
    var restBetweenSupersets: Double?
}

nonisolated extension TemplateData {
    var supersets: [Superset] {
        get { (try? structure?["supersets"]?.decode([Superset].self)) ?? [] }
        set {
            var object: [String: JSONValue] = [:]
            if case .object(let existing)? = structure { object = existing }
            object["supersets"] = newValue.isEmpty ? nil : (try? JSONValue.from(newValue))
            // `main` is the exercise order on the web; keep it in step.
            object["main"] = .array(exercises.map { .string($0.id) })
            structure = .object(object)
        }
    }

    func superset(containing exerciseId: String) -> Superset? {
        supersets.first { $0.exercises.contains(exerciseId) }
    }

    /// The exercises as they are trained: a superset is one block, any other
    /// exercise a block of one.
    var blocks: [[TemplateExercise]] {
        var out: [[TemplateExercise]] = []
        var lastGroup: String?
        for ex in exercises {
            let group = superset(containing: ex.id)?.id
            if let group, group == lastGroup { out[out.count - 1].append(ex) } else { out.append([ex]) }
            lastGroup = group
        }
        return out
    }

    /// Joins `exerciseId` with the exercise after it: into that one's superset,
    /// or a new superset of the two.
    mutating func supersetWithNext(_ exerciseId: String) {
        guard let i = exercises.firstIndex(where: { $0.id == exerciseId }), i + 1 < exercises.count else { return }
        let next = exercises[i + 1].id
        var groups = supersets
        let mine = groups.firstIndex { $0.exercises.contains(exerciseId) }
        let theirs = groups.firstIndex { $0.exercises.contains(next) }
        switch (mine, theirs) {
        case let (m?, t?) where m != t:
            groups[m].exercises += groups[t].exercises
            groups.remove(at: t)
        case let (m?, nil):
            groups[m].exercises.append(next)
        case let (nil, t?):
            groups[t].exercises.insert(exerciseId, at: 0)
        case (nil, nil):
            groups.append(Superset(id: "superset-\(Int(Date.now.timeIntervalSince1970 * 1000))", name: "Superset",
                                   exercises: [exerciseId, next]))
        default:
            return
        }
        supersets = groups
        normaliseSupersets()
    }

    /// Takes `exerciseId` out of its superset; a superset left with one lift ends.
    mutating func removeFromSuperset(_ exerciseId: String) {
        var groups = supersets
        for g in groups.indices { groups[g].exercises.removeAll { $0 == exerciseId } }
        supersets = groups
        normaliseSupersets()
    }

    mutating func moveExercises(fromOffsets source: IndexSet, toOffset destination: Int) {
        exercises.move(fromOffsets: source, toOffset: destination)
        normaliseSupersets()
    }

    /// Keeps each superset to one adjacent run of existing exercises, in list
    /// order, and drops any left with fewer than two. A lift dragged away from
    /// its partners leaves the superset rather than splitting it in two.
    mutating func normaliseSupersets() {
        let ids = exercises.map(\.id)
        var groups = supersets
        for g in groups.indices {
            let members = Set(groups[g].exercises)
            var best: [String] = [], run: [String] = []
            for id in ids {
                if members.contains(id) { run.append(id) } else {
                    if run.count > best.count { best = run }
                    run = []
                }
            }
            if run.count > best.count { best = run }
            groups[g].exercises = best
        }
        supersets = groups.filter { $0.exercises.count >= 2 }
    }
}
