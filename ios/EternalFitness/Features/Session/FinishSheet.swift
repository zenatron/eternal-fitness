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
            Form {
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
                        Label("No signal. It's saved on this phone and will upload when you're back online.", systemImage: "icloud.slash")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .listSectionSpacing(.compact)
            .background(Theme.background)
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
                .buttonStyle(.glassProminent)
                .foregroundStyle(model.accent.onAccent)
                .controlSize(.large)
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
        let exercises = active.template.exercises.compactMap { ex -> TemplateDraft.DraftExercise? in
            let perf = model.workout.performance(for: ex)
            let done = perf.sets.filter(\.isDone)
            if anyDone && done.isEmpty { return nil }
            let sets = (done.isEmpty ? perf.sets : done).map { s in
                TemplateDraft.DraftSet(reps: s.actualReps ?? 0, weight: s.actualWeight ?? 0,
                                       duration: s.actualDuration ?? 300, distance: s.actualDistance ?? 0)
            }
            let cardio = model.exercise(ex.exerciseKey)?.isCardio ?? false
            return TemplateDraft.DraftExercise(key: ex.exerciseKey, name: ex.name, cardio: cardio,
                                               perSide: ex.perSide ?? false, rest: ex.restBetweenSets ?? 90, sets: sets)
        }
        let name = templateName.trimmingCharacters(in: .whitespaces)
        return TemplateDraft.payload(name: name.isEmpty ? active.templateName : name, description: nil, favorite: false,
                                     workoutType: "strength", difficulty: "intermediate", tags: [], exercises: exercises)
    }

    /// Only this session: ticked sets, weighted by how much each lift works each
    /// region, scaled so the hardest-worked muscle reads as just worked.
    private func sessionHeat() -> [BodyRegion: RegionRecovery] {
        guard let active = model.workout.active else { return [:] }
        var load: [BodyRegion: Double] = [:]
        for ex in active.template.exercises {
            let done = model.workout.performance(for: ex).sets.filter(\.isDone).count
            guard done > 0, let lib = model.exercise(ex.exerciseKey) else { continue }
            for (key, weight) in lib.regions {
                if let region = BodyRegion(rawValue: key) { load[region, default: 0] += weight * Double(done) }
            }
        }
        guard let peak = load.values.max(), peak > 0 else { return [:] }
        return Dictionary(uniqueKeysWithValues: load.map { region, l in
            (region, RegionRecovery(region: region, freshness: 1 - 0.95 * (l / peak), hoursSinceTrained: 0))
        })
    }

    private func finish() async {
        if queued { dismiss(); onFinished(); return }
        finishing = true
        // Read the session before finishing clears it.
        let template = saveAsTemplate ? draftFromSession() : nil
        model.lastSessionHeat = sessionHeat()
        let t = model.workout.totals
        model.lastSessionTotals = (model.workout.elapsed(), t.done, t.volume)
        let result = await model.workout.finish(notes: notes)
        if let template, !template.exercises.isEmpty {
            try? await model.api.sendIgnoringResult("POST", "api/template/create", body: template)
            await model.loadTemplates()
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

/// What the workout earned. The one celebratory moment in the app: records
/// first, because that is what a lifter wants to know.
struct FinishedSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let result: CompletionResult
    @State private var shownXP = 0.0
    /// id → definition, so "prs_bronze" reads as its real name and tier.
    @State private var definitions: [String: AchievementsPayload.Achievement] = [:]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if result.deduplicated == true && result.workoutXP == nil {
                        Text("This workout was already saved.").font(.title3.weight(.semibold))
                    } else {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("+\(Int(shownXP)) XP")
                                .font(.figure(.largeTitle))
                                .foregroundStyle(.tint)
                                .contentTransition(.numericText(value: shownXP))
                                .monospacedDigit()
                            Text("Saved to your history.").foregroundStyle(.secondary)
                        }
                    }

                    if let totals = model.lastSessionTotals {
                        HStack {
                            Figure(value: Format.duration(seconds: totals.seconds), label: "time")
                            Figure(value: "\(totals.sets)", label: totals.sets == 1 ? "set" : "sets")
                            if totals.volume > 0 {
                                Figure(value: Format.volumeFigure(totals.volume),
                                       label: Format.unit(model.useMetric) + " lifted")
                            }
                        }
                    }

                    if let prs = result.newPRs, !prs.isEmpty {
                        Card {
                            VStack(alignment: .leading, spacing: 10) {
                                Label(prs.count == 1 ? "New record" : "\(prs.count) new records", systemImage: "trophy.fill")
                                    .font(.headline).foregroundStyle(Theme.award)
                                ForEach(prs, id: \.self) { pr in
                                    HStack {
                                        VStack(alignment: .leading) {
                                            Text(pr.exerciseName).font(.body.weight(.medium))
                                            Text(Format.prType(pr.type)).font(.caption).foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Text(pr.type.contains("olume") ? Format.volume(pr.value, metric: model.useMetric) : Format.weight(pr.value, metric: model.useMetric))
                                            .font(.figure(.title3)).monospacedDigit()
                                    }
                                }
                            }
                        }
                    }

                    if let unlocked = result.achievements?.newAchievements, !unlocked.isEmpty {
                        Card {
                            VStack(alignment: .leading, spacing: 8) {
                                Label("Achievement unlocked", systemImage: "rosette").font(.headline).foregroundStyle(Theme.award)
                                ForEach(unlocked, id: \.self) { id in
                                    if let a = definitions[id] {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text("\(a.name) · \(a.tier.capitalized)").font(.body.weight(.semibold))
                                            Text(model.useMetric ? a.description : (a.imperialDescription ?? a.description))
                                                .font(.subheadline).foregroundStyle(.secondary)
                                        }
                                    } else {
                                        Text(id.replacingOccurrences(of: "_", with: " ").capitalized)
                                    }
                                }
                            }
                        }
                    }

                    if !model.lastSessionHeat.isEmpty {
                        Card {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("What you just heated up").font(.headline)
                                BodyHeatMap(recovery: model.lastSessionHeat).frame(maxHeight: 220)
                            }
                        }
                    }
                }
                .padding()
            }
            .background(Theme.background)
            .navigationTitle("Workout saved")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .task {
            if result.achievements?.newAchievements?.isEmpty == false,
               let payload: AchievementsPayload = try? await model.api.get("api/user/achievements") {
                definitions = Dictionary(payload.achievements.values.joined().map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            }
        }
        .task {
            // Records get their own knock per PR; otherwise a plain success as the XP lands.
            Haptics.records(result.newPRs?.count ?? 0)
            let target = result.totalAwarded ?? result.workoutXP ?? 0
            if reduceMotion { shownXP = target; return }
            try? await Task.sleep(for: .milliseconds(250))
            withAnimation(.easeOut(duration: 0.9)) { shownXP = target }
        }
    }
}
