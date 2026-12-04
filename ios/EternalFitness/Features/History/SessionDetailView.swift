import SwiftUI

struct SessionDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let sessionId: String

    @State private var detail: SessionDetail?
    @State private var error: Error?
    @State private var editing = false
    @State private var confirmDelete = false
    @State private var pickingWatch = false

    var body: some View {
        Group {
            if let detail { content(detail) }
            else if let error { LoadFailed(error: error, retry: load) }
            else { ProgressView() }
        }
        .background(Theme.background)
        .navigationTitle(detail?.title ?? "Workout")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(for: ExerciseRoute.self) { ExerciseDetailView(exerciseKey: $0.key) }
        .task { await load() }
        .toolbar {
            if detail != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { editing = true } label: { Label("Edit", systemImage: "pencil") }
                        if HealthSync.shared.isEnabled {
                            Button { pickingWatch = true } label: {
                                Label(detail?.healthWorkoutId == nil ? "Link Watch workout…" : "Change Watch workout…", systemImage: "applewatch")
                            }
                        }
                        if detail?.healthWorkoutId != nil {
                            Button { Task { await unlink() } } label: { Label("Unlink Watch workout", systemImage: "applewatch.slash") }
                        }
                        if let d = detail {
                            ShareLink(item: shareText(d)) { Label("Share", systemImage: "square.and.arrow.up") }
                        }
                        Divider()
                        Button(role: .destructive) { confirmDelete = true } label: { Label("Delete", systemImage: "trash") }
                    } label: { Image(systemName: "ellipsis") }
                    .accessibilityLabel("More")
                }
            }
        }
        .sheet(isPresented: $pickingWatch) {
            if let detail { WatchWorkoutPicker(detail: detail) { await load() } }
        }
        .sheet(isPresented: $editing) {
            if let detail { EditSessionView(detail: detail) { await load() } }
        }
        .confirmationDialog("Delete this workout?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete workout", role: .destructive) { Task { await delete() } }
        } message: {
            Text("Totals, streaks and records are recalculated without it. This can't be undone.")
        }
    }

    private func content(_ d: SessionDetail) -> some View {
        List {
            // A header, not a row: rows are clipped to the card's rounded corner,
            // which shaved the first letter of the date off a clear row.
            Section {
            } header: {
                VStack(alignment: .leading, spacing: 12) {
                    Text(d.completedAt?.formatted(.dateTime.weekday(.wide).month(.wide).day().hour().minute()) ?? "")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    HStack {
                        Figure(value: d.duration.map { Format.clock(seconds: Int($0)) } ?? "—", label: "time")
                        Figure(value: "\(d.totalSets)", label: d.totalSets == 1 ? "set" : "sets")
                        Figure(value: Format.volumeFigure(d.totalVolume), label: Format.unit(model.useMetric))
                    }
                    if d.healthWorkoutId != nil { watchLine(d) }
                    if let notes = d.notes, !notes.isEmpty, !notes.hasPrefix("seed:") {
                        Text(notes).font(.body).foregroundStyle(Color(.label))
                    }
                }
                .textCase(nil)
                .foregroundStyle(Color(.label))
                .padding(.bottom, 4)
            }
            ForEach(d.orderedExercises, id: \.id) { item in
                let cardio = model.exercise(item.performance.exerciseKey)?.isCardio ?? false
                Section {
                    ForEach(Array(item.performance.sets.enumerated()), id: \.offset) { i, set in
                        HStack {
                            Text("\(i + 1)").foregroundStyle(.secondary).frame(width: 24, alignment: .leading)
                            Text(cardio ? cardioText(set) : Format.set(weight: set.actualWeight, reps: set.actualReps, metric: model.useMetric))
                                .monospacedDigit()
                                .strikethrough(!set.isDone)
                                .foregroundStyle(set.isDone ? .primary : .secondary)
                            Spacer()
                            if !cardio, set.isDone, let w = set.actualWeight, let r = set.actualReps, let e = OneRepMax.estimate(weight: w, reps: r), r > 1 {
                                Text("e1RM \(Format.number(e, maxFraction: 0))").font(.caption).foregroundStyle(.secondary).monospacedDigit()
                            }
                        }
                    }
                } header: {
                    NavigationLink(value: ExerciseRoute(key: item.performance.exerciseKey)) {
                        HStack {
                            Text(item.name).font(.headline).foregroundStyle(.primary).textCase(nil)
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption)
                        }
                    }
                } footer: {
                    if let n = item.performance.exerciseNotes { Text(n) }
                }
                .listRowBackground(Theme.card)
            }
        }
        .scrollContentBackground(.hidden)
    }

    /// What the linked Watch workout measured. The heart stands for Health,
    /// where the numbers came from.
    private func watchLine(_ d: SessionDetail) -> some View {
        let parts = [d.activeCalories.map { "\(Int($0.rounded())) kcal" },
                     d.avgHeartRate.map { "\(Int($0.rounded())) bpm avg" },
                     d.maxHeartRate.map { "\(Int($0.rounded())) max" }].compactMap { $0 }
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "heart.fill").foregroundStyle(.pink).font(.footnote).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(parts.isEmpty ? "Linked to a Health workout" : parts.joined(separator: " · "))
                    .font(.subheadline.weight(.semibold)).monospacedDigit()
                Text("From \(d.healthSource ?? "Apple Health")").font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func unlink() async {
        guard let d = detail else { return }
        do {
            try await model.api.sendIgnoringResult("DELETE", "api/session/\(d.id)/health")
            HealthSync.shared.markUnlinked(sessionId: d.id)
            model.historyRevision += 1
            await load()
        } catch {}
    }

    private func cardioText(_ set: PerformedSet) -> String {
        [set.actualDuration.map { Format.duration(seconds: $0) }, set.actualDistance.flatMap { $0 > 0 ? Format.distance(meters: $0, metric: model.useMetric) : nil }]
            .compactMap { $0 }.joined(separator: " · ")
    }

    private func shareText(_ d: SessionDetail) -> String {
        var lines = ["\(d.title) — \(d.completedAt?.formatted(date: .abbreviated, time: .omitted) ?? "")"]
        for item in d.orderedExercises {
            let sets = item.performance.sets.filter(\.isDone).map { Format.set(weight: $0.actualWeight, reps: $0.actualReps, metric: model.useMetric) }
            if !sets.isEmpty { lines.append("\(item.name): \(sets.joined(separator: ", "))") }
        }
        return lines.joined(separator: "\n")
    }

    private func load() async {
        do {
            detail = try await model.api.get("api/session/\(sessionId)")
            error = nil
        } catch { self.error = error }
    }

    private func delete() async {
        try? await model.api.sendIgnoringResult("DELETE", "api/session/\(sessionId)")
        model.historyRevision += 1
        await model.loadRecovery()
        dismiss()
    }
}

/// Edit a logged workout: when, how long, notes, and each set.
struct EditSessionView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let detail: SessionDetail
    let onSaved: () async -> Void

    @State private var date = Date.now
    @State private var minutes = 60
    /// The minutes as loaded: unless the stepper moves, the exact seconds go back untouched.
    @State private var loadedMinutes = 60
    @State private var notes = ""
    @State private var performance: [String: ExercisePerformance] = [:]
    @State private var saving = false
    @State private var error: String?
    @FocusState private var setFocus: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Finished", selection: $date, in: ...Date.now)
                    Stepper(value: $minutes, in: 1...600, step: 5) { LabeledContent("Duration", value: "\(minutes) min") }
                    TextField("Notes", text: $notes, axis: .vertical).lineLimit(1...5)
                }
                PerformanceEditor(exercises: detail.orderedExercises.map { ($0.id, $0.name) }, performance: $performance, focus: $setFocus)
                if let error { Section { Text(error).foregroundStyle(Theme.danger) } }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Edit workout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { setFocus = false }
                }
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "Saving…" : "Save") { Task { await save() } }.disabled(saving)
                }
            }
        }
        .onAppear {
            date = detail.completedAt ?? .now
            minutes = max(1, Int(((detail.duration ?? 3600) / 60).rounded()))
            loadedMinutes = minutes
            notes = detail.notes ?? ""
            performance = detail.performanceData?.performance ?? [:]
        }
    }

    private func save() async {
        saving = true
        defer { saving = false }
        struct Payload: Encodable { let duration: Int; let notes: String; let completedAt: Date; let performance: [String: ExercisePerformance] }
        do {
            try await model.api.sendIgnoringResult("PUT", "api/session/\(detail.id)",
                body: Payload(duration: minutes == loadedMinutes ? Int(detail.duration ?? Double(minutes * 60)) : minutes * 60,
                              notes: notes, completedAt: date, performance: performance))
            // A corrected time may now line up with a Watch workout. Checked
            // here because the app-wide check only looks back ten days.
            if detail.healthWorkoutId == nil {
                let trained = Double(minutes == loadedMinutes ? Int(detail.duration ?? Double(minutes * 60)) : minutes * 60)
                await HealthLinker(api: model.api).linkIfRecorded(
                    sessionId: detail.id, start: date.addingTimeInterval(-max(trained, 300)), end: date)
            }
            model.historyRevision += 1
            await onSaved()
            await model.loadRecovery()
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}

/// Compact per-set editing, shared by Edit and Log.
struct PerformanceEditor: View {
    @Environment(AppModel.self) private var model
    let exercises: [(id: String, name: String)]
    @Binding var performance: [String: ExercisePerformance]
    /// Owned by the form, which carries the keyboard's Done button: a toolbar
    /// here would be applied once per exercise and stack up copies.
    var focus: FocusState<Bool>.Binding

    var body: some View {
        ForEach(exercises, id: \.id) { ex in
            if let perf = performance[ex.id] {
                let cardio = model.exercise(perf.exerciseKey)?.isCardio ?? false
                Section {
                    ForEach(perf.sets.indices, id: \.self) { i in
                        CompactSetEditor(set: binding(ex.id, i), index: i, cardio: cardio, metric: model.useMetric, focus: focus)
                            // The fields are boxes already; a hairline under half of each row only adds noise.
                            .listRowSeparator(.hidden)
                    }
                } header: {
                    // The fields carry no unit, so the header does.
                    HStack(alignment: .firstTextBaseline) {
                        Text(ex.name)
                        Spacer()
                        Text(cardio ? "minutes" : "\(Format.unit(model.useMetric)) × reps").font(.caption)
                    }
                }
            }
        }
    }

    private func binding(_ id: String, _ i: Int) -> Binding<PerformedSet> {
        Binding {
            performance[id]!.sets[i]
        } set: {
            performance[id]!.sets[i] = $0
        }
    }
}

/// One logged set: done or not, then the same −/+ cells as the workout
/// editor, so a number can be nudged, typed or spun on a wheel.
struct CompactSetEditor: View {
    @Binding var set: PerformedSet
    let index: Int
    let cardio: Bool
    let metric: Bool
    var focus: FocusState<Bool>.Binding

    var body: some View {
        HStack(spacing: 8) {
            Button { set.completed.toggle(); set.skipped = false } label: {
                Image(systemName: set.completed ? "checkmark.circle.fill" : "circle").font(.title2)
                    .foregroundStyle(set.completed ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                    .frame(minWidth: 28, minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(set.completed ? "Set \(index + 1) done" : "Set \(index + 1) not done")
            if cardio {
                NumberCell(value: Binding(get: { (set.actualDuration ?? 0) / 60 }, set: { set.actualDuration = max(0, $0) * 60 }),
                           placeholder: "0", decimals: false, label: "Minutes, set \(index + 1)",
                           step: 1, fine: 1, range: 0...300, focus: focus)
            } else {
                NumberCell(value: Binding(get: { set.actualWeight ?? 0 }, set: { set.actualWeight = max(0, $0) }),
                           placeholder: "—", decimals: true, label: "Weight, set \(index + 1)",
                           step: metric ? 2.5 : 5, fine: metric ? 1.25 : 2.5, range: 0...(metric ? 500 : 1100), focus: focus)
                NumberCell(value: Binding(get: { Double(set.actualReps ?? 0) }, set: { set.actualReps = max(0, Int($0)) }),
                           placeholder: "0", decimals: false, label: "Reps, set \(index + 1)",
                           step: 1, fine: 1, range: 0...100, focus: focus)
            }
        }
    }
}

/// Log a workout after the fact, from one of your templates.
struct LogWorkoutView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var templateId: String?
    @State private var date = Date.now.addingTimeInterval(-3600)
    @State private var minutes = 60
    @State private var notes = ""
    @State private var performance: [String: ExercisePerformance] = [:]
    @State private var saving = false
    @State private var error: String?
    @FocusState private var setFocus: Bool

    private var template: WorkoutTemplate? { model.templates.first { $0.id == templateId } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Workout", selection: $templateId) {
                        Text("Choose…").tag(String?.none)
                        ForEach(model.templates) { Text($0.name).tag(String?.some($0.id)) }
                    }
                    DatePicker("Finished", selection: $date, in: ...Date.now)
                    Stepper(value: $minutes, in: 1...600, step: 5) { LabeledContent("Duration", value: "\(minutes) min") }
                    TextField("Notes", text: $notes, axis: .vertical).lineLimit(1...5)
                } footer: {
                    if template != nil { Text("Sets start at the workout's targets and ticked off. Change what was different.") }
                }
                if let template {
                    PerformanceEditor(exercises: template.exercises.map { ($0.id, $0.name) }, performance: $performance, focus: $setFocus)
                }
                if let error { Section { Text(error).foregroundStyle(Theme.danger) } }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Log a workout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { setFocus = false }
                }
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "Saving…" : "Save") { Task { await save() } }.disabled(template == nil || saving)
                }
            }
            .onChange(of: templateId) { _, _ in
                guard let template else { performance = [:]; return }
                minutes = max(10, Int(template.estimatedDuration))
                performance = Dictionary(uniqueKeysWithValues: template.exercises.map { ex in
                    var p = WorkoutController.seed(ex)
                    for i in p.sets.indices { p.sets[i].completed = true }
                    return (ex.id, p)
                })
            }
        }
    }

    private func save() async {
        guard let template else { return }
        saving = true
        defer { saving = false }
        struct Payload: Encodable {
            let templateId: String; let completedAt: Date; let duration: Int; let notes: String?
            let performance: [String: ExercisePerformance]
        }
        var perf = performance
        for ex in template.exercises { if let p = perf[ex.id] { perf[ex.id]?.totalVolume = Volume.sets(p.sets, perSide: ex.perSide) } }
        do {
            // The server awards XP and checks records for a logged workout just
            // as for a live one. This used to discard its answer, so neither
            // was ever shown and it looked as if nothing had been earned.
            let result: CompletionResult = try await model.api.send("POST", "api/session/log",
                body: Payload(templateId: template.id, completedAt: date, duration: minutes * 60, notes: notes.isEmpty ? nil : notes, performance: perf),
                headers: ["Idempotency-Key": "log:\(template.id):\(Int(date.timeIntervalSince1970))"])
            let done = template.exercises.map { ($0.exerciseKey, perf[$0.id]?.sets.filter(\.isDone).count ?? 0) }
            model.lastSessionHeat = model.sessionHeat(done)
            model.pointsBefore = model.profile?.points
            model.lastSessionTotals = (Double(minutes * 60), done.reduce(0) { $0 + $1.1 },
                                       template.exercises.reduce(0) { $0 + (perf[$1.id]?.totalVolume ?? 0) })
            // A past workout logged after the fact: the Watch's copy of it is
            // likely already in Health.
            if let id = result.session?.id {
                await HealthLinker(api: model.api).linkIfRecorded(
                    sessionId: id, start: date.addingTimeInterval(-Double(max(minutes * 60, 300))), end: date)
            }
            model.historyRevision += 1
            dismiss()
            await model.loadRecovery()
            await model.loadProfile()
            // After this sheet has gone: the results sheet hangs off the root view.
            try? await Task.sleep(for: .milliseconds(450))
            model.workout.lastResult = result
        } catch { self.error = error.localizedDescription }
    }
}

/// Every Health workout from the session's day, to link one by hand. For a
/// session logged with a rough time, where no overlap could find it.
struct WatchWorkoutPicker: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let detail: SessionDetail
    let onLinked: () async -> Void

    @State private var workouts: [ExternalWorkout]?
    @State private var linking: UUID?
    @State private var error: String?

    private var finished: Date { detail.completedAt ?? .now }

    var body: some View {
        NavigationStack {
            List {
                if let workouts {
                    if workouts.isEmpty {
                        ContentUnavailableView("No workouts in Health that day", systemImage: "applewatch",
                                               description: Text("Workouts from the Watch or other apps on \(finished.formatted(.dateTime.weekday(.wide).month().day())) show here."))
                    } else {
                        Section {
                            ForEach(workouts) { w in row(w) }
                        } footer: {
                            Text("This session finished at \(finished.formatted(date: .omitted, time: .shortened)). Pick the workout that recorded the same training; its calories and heart rate move to this session.")
                        }
                    }
                } else {
                    HStack { Spacer(); ProgressView(); Spacer() }
                }
                if let error { Section { Text(error).foregroundStyle(Theme.danger) } }
            }
            .navigationTitle("Link Watch workout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .task { await load() }
        }
        .presentationDetents([.medium, .large])
    }

    private func row(_ w: ExternalWorkout) -> some View {
        let current = detail.healthWorkoutId == w.id.uuidString
        let elsewhere = !current && HealthSync.shared.isLinked(workout: w.id)
        return Button {
            Task { await link(w) }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: w.activity.symbol).frame(width: 24).foregroundStyle(.secondary).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(w.title).font(.body.weight(.semibold)).foregroundStyle(.primary)
                    Text("\(w.start.formatted(date: .omitted, time: .shortened))–\(w.end.formatted(date: .omitted, time: .shortened)) · \(w.source)")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    if current { Text("Linked to this session").font(.caption).foregroundStyle(Theme.success) }
                    else if elsewhere { Text("Linked to another session").font(.caption).foregroundStyle(.secondary) }
                }
                Spacer(minLength: 8)
                if linking == w.id { ProgressView() }
                else if let kcal = w.activeCalories {
                    Text("\(Int(kcal.rounded())) kcal").font(.subheadline.weight(.semibold)).monospacedDigit()
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(current || elsewhere || linking != nil)
    }

    private func load() async {
        let cal = Calendar.current
        let day = cal.startOfDay(for: finished)
        // The whole day, with a margin for a late-night session either side of midnight.
        let found = await HealthSync.shared.externalWorkouts(from: day.addingTimeInterval(-3 * 3600),
                                                              to: day.addingTimeInterval(27 * 3600))
        // Nearest the session's finish first.
        workouts = found.sorted { abs($0.end.timeIntervalSince(finished)) < abs($1.end.timeIntervalSince(finished)) }
    }

    private func link(_ w: ExternalWorkout) async {
        linking = w.id
        defer { linking = nil }
        do {
            let outcome = try await HealthLinker(api: model.api).link([(detail.id, w)])
            if outcome.linked == 0 { error = "That workout is already linked to another session."; return }
            model.historyRevision += 1
            await onLinked()
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
