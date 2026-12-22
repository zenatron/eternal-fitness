import SwiftUI

/// Review and finish.
struct FinishSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let onFinished: () -> Void

    @State private var notes = ""
    @State private var finishing = false
    @State private var queued = false
    @State private var saveAsTemplate = false
    @State private var templateName = ""

    var body: some View {
        let workout = model.workout
        let t = workout.totals
        NavigationStack {
            CardForm {
                Section {
                    HStack {
                        Figure(value: Format.clock(seconds: Int(workout.elapsed())), label: "time")
                        Figure(value: "\(t.done)", label: t.done == 1 ? "set" : "sets")
                        if t.volume > 0 {
                            Figure(value: Format.volumeFigure(t.volume),
                                   label: Format.unit(model.useMetric))
                        }
                    }
                    .listRowBackground(Color.clear)
                }
                if t.done < t.total {
                    Section {
                        Label("\(t.total - t.done) \(t.total - t.done == 1 ? "set isn't" : "sets aren't") ticked off. Only completed sets count.", systemImage: "info.circle")
                            .font(.subheadline)
                    }
                }
                Section("Notes") {
                    TextField("How did it go?", text: $notes, axis: .vertical).lineLimit(2...6)
                }
                if workout.isAdhoc && !queued {
                    Section {
                        Toggle("Save as a workout", isOn: $saveAsTemplate.animation())
                        if saveAsTemplate {
                            TextField("Workout name", text: $templateName)
                        }
                    } footer: {
                        Text("Keeps these exercises, with the weights and reps you just did, so next time is one tap.")
                    }
                }
                if queued {
                    Section {
                        if let problem = workout.completionProblem {
                            Label(problem, systemImage: "exclamationmark.icloud")
                        } else {
                            Label("Not sent yet. It's saved on this phone and will upload when your server can be reached.", systemImage: "icloud.slash")
                        }
                    }
                }
            }
            .listSectionSpacing(.compact)
            .navigationTitle("Finish workout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Keep going") { dismiss() } }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    Task { await finish() }
                } label: {
                    Text(finishing ? "Saving…" : queued ? "Done" : "Finish and save").frame(maxWidth: .infinity)
                }
                .primaryAction()
                .disabled(finishing || (t.done == 0 && !queued))
                .padding()
            }
        }
        .onAppear {
            notes = workout.active?.sessionNotes ?? ""
            templateName = workout.active?.templateName ?? ""
        }
    }

    /// What was done becomes the plan: completed sets with their actual numbers
    /// (every set, if none were ticked), rest from the session.
    private func draftFromSession() -> TemplateDraft.Payload? {
        guard let active = model.workout.active else { return nil }
        // Once anything is ticked, a lift with nothing ticked was added and never done.
        let anyDone = model.workout.totals.done > 0
        var exercises = active.template.exercises.compactMap { ex -> TemplateDraft.DraftExercise? in
            let perf = model.workout.performance(for: ex)
            let done = perf.sets.filter(\.isDone)
            if anyDone && done.isEmpty { return nil }
            let sets = (done.isEmpty ? perf.sets : done).map { s in
                TemplateDraft.DraftSet(reps: s.actualReps ?? 0, weight: s.actualWeight ?? 0,
                                       duration: s.actualDuration ?? 300, distance: s.actualDistance ?? 0)
            }
            let cardio = model.exercise(ex.exerciseKey)?.isCardio ?? false
            return TemplateDraft.DraftExercise(key: ex.exerciseKey, name: ex.name, cardio: cardio,
                                               perSide: ex.perSide ?? false, rest: ex.restBetweenSets ?? 90, sets: sets,
                                               supersetGroup: active.template.superset(containing: ex.id)?.id)
        }
        // Dropping an unticked lift can strand a superset partner.
        TemplateDraft.normaliseSupersets(&exercises)
        let name = templateName.trimmingCharacters(in: .whitespaces)
        return TemplateDraft.payload(name: name.isEmpty ? active.templateName : name, description: nil, favorite: false,
                                     workoutType: "strength", difficulty: "intermediate", tags: [], exercises: exercises)
    }

    /// Only this session: ticked sets, weighted by how much each lift works each
    /// region, scaled so the hardest-worked muscle reads as just worked.
    private func sessionHeat() -> [BodyRegion: RegionRecovery] {
        guard let active = model.workout.active else { return [:] }
        return model.sessionHeat(active.template.exercises.map {
            ($0.exerciseKey, model.workout.performance(for: $0).sets.filter(\.isDone).count)
        })
    }

    /// Lift by lift, against last time. Last time comes from the lookup the
    /// workout screen made when it opened (or when a lift was added), so this
    /// needs no network and sees the numbers from before today's save.
    private func recap() -> SessionRecap? {
        guard let active = model.workout.active else { return nil }
        let keys = Array(Set(active.template.exercises.map(\.exerciseKey))).sorted()
        var last = (model.api.cached("api/exercise/last-performance", query: ["keys": keys.joined(separator: ",")]) as LastPerformancePayload?)?.performances ?? [:]
        for key in keys where last[key] == nil {
            if let one: LastPerformancePayload = model.api.cached("api/exercise/last-performance", query: ["keys": key]) { last[key] = one.performances[key] }
        }
        return SessionRecap.make(from: active, controller: model.workout, metric: model.useMetric,
                                 lastTime: last, lookup: { model.exercise($0) })
    }

    private func save(_ template: TemplateDraft.Payload) async {
        let model = model
        do {
            try await model.api.sendIgnoringResult("POST", "api/template/create", body: template)
            await model.loadTemplates()
        } catch {
            // The workout itself is safe; only its copy as a plan is missing.
            model.notices.problem("“\(template.name)” wasn't saved to Workouts.", error) { Task { await save(template) } }
        }
    }

    private func finish() async {
        if queued { dismiss(); onFinished(); return }
        finishing = true
        // Read the session before finishing clears it.
        let template = saveAsTemplate ? draftFromSession() : nil
        model.lastSessionHeat = sessionHeat()
        let t = model.workout.totals
        model.lastSessionTotals = (model.workout.elapsed(), t.done, t.volume)
        model.lastSessionRecap = recap()
        model.pointsBefore = model.profile?.points
        let result = await model.workout.finish(notes: notes)
        if let template, !template.exercises.isEmpty {
            await save(template)
        }
        finishing = false
        if result == nil {
            queued = true
        } else {
            model.historyRevision += 1
            Task { await model.loadRecovery(); await model.loadProfile() }
            dismiss()
            onFinished()
        }
    }
}
