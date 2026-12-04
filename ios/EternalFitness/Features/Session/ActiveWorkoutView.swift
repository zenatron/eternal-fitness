import SwiftUI

/// The workout in progress, full screen. Built for one hand between sets:
/// the check button completes a set with the numbers already shown (last
/// time's, or the template's), so most sets are one tap; tapping the numbers
/// opens a sheet with big steppers for when they changed.
struct ActiveWorkoutView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var editing: SetRef?
    @State private var addingExercise = false
    @State private var finishing = false
    @State private var confirmDiscard = false
    @State private var lastTime: [String: LastPerformance] = [:]
    @State private var notesFor: TemplateExercise?
    @State private var reordering = false

    struct SetRef: Identifiable, Hashable {
        let exerciseId: String
        let setId: String
        var id: String { exerciseId + "/" + setId }
    }

    private var workout: WorkoutController { model.workout }

    var body: some View {
        NavigationStack {
            Group {
                if let active = workout.active {
                    list(active)
                } else {
                    ContentUnavailableView("No workout running", systemImage: "dumbbell", description: Text("Start one from Today or Workouts."))
                }
            }
            .background(Theme.background)
            .navigationTitle(workout.active?.templateName ?? "Workout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .navigationDestination(for: ExerciseRoute.self) { ExerciseDetailView(exerciseKey: $0.key) }
            // A safe-area bar, not an inset: the system fades the list beneath it
            // with the scroll edge effect, so the rest countdown's glass stays
            // clear glass and still reads over big exercise titles.
            .safeAreaBar(edge: .bottom) { bottomBar }
            .sheet(item: $editing) { ref in
                if let ex = workout.active?.template.exercises.first(where: { $0.id == ref.exerciseId }) {
                    SetEditSheet(exercise: ex, setId: ref.setId, lastTime: lastTime[ex.exerciseKey])
                        // Tall enough for weight, reps, effort and the 1RM line; medium cut that line in half.
                        .presentationDetents([.fraction(0.72), .large])
                        // Numbers are being read mid-set; the Finish button glowing through glass hurts that.
                        .presentationBackground(Theme.background)
                }
            }
            .sheet(isPresented: $addingExercise) {
                ExercisePicker { lib in Task { await add(lib) } }
            }
            .sheet(isPresented: $finishing) {
                // An empty-start workout has a choice to make here (save it as a
                // workout?), so it opens tall enough to show it.
                FinishSheet { dismiss() }
                    .presentationDetents(workout.isAdhoc ? [.large] : [.fraction(0.72), .large])
                    .presentationBackground(Theme.background)
            }
            .sheet(isPresented: $reordering) {
                ReorderExercisesSheet()
                    .presentationDetents([.medium, .large])
            }
            .sheet(item: $notesFor) { ex in
                ExerciseNotesSheet(exercise: ex)
                    .presentationDetents([.medium])
            }
            .confirmationDialog("Discard this workout?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Discard workout", role: .destructive) {
                    Task { await workout.discard(); dismiss() }
                }
            } message: {
                Text("Nothing from it will be saved, on this phone or the web.")
            }
            .task { await loadLastTime() }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button { dismiss() } label: { Image(systemName: "chevron.down") }
                .accessibilityLabel("Minimize workout")
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Button { workout.togglePause() } label: {
                    workout.isRunning ? Label("Pause timer", systemImage: "pause") : Label("Resume timer", systemImage: "play")
                }
                Button { addingExercise = true } label: { Label("Add exercise", systemImage: "plus") }
                if (workout.active?.template.exercises.count ?? 0) > 1 {
                    Button { reordering = true } label: { Label("Reorder and superset", systemImage: "arrow.up.arrow.down") }
                }
                Divider()
                Button(role: .destructive) { confirmDiscard = true } label: { Label("Discard workout", systemImage: "trash") }
            } label: { Image(systemName: "ellipsis") }
            .accessibilityLabel("Workout options")
        }
    }

    private func list(_ active: ActiveSession) -> some View {
        List {
            Section {
                WorkoutHeader()
                    .listRowBackground(Color.clear)
                    .listRowInsets(.init(top: 4, leading: 4, bottom: 4, trailing: 4))
            }
            ForEach(active.template.exercises) { ex in
                exerciseSection(ex)
            }
            if active.template.exercises.isEmpty {
                Section {
                    // Started empty: the one thing to do is pick the first lift.
                    VStack(spacing: 14) {
                        Image(systemName: "dumbbell.fill")
                            .font(.system(size: 40, weight: .semibold))
                            .foregroundStyle(.tint)
                            .symbolEffect(.bounce, options: .nonRepeating)
                        Text("What are you starting with?").font(.title3.weight(.semibold))
                        Text("Add exercises as you go. The clock is already running.")
                            .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        Button { addingExercise = true } label: {
                            Label("Add exercise", systemImage: "plus").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glassProminent)
                        .foregroundStyle(model.accent.onAccent)
                        .controlSize(.large)
                    }
                    .padding(.vertical, 20)
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Theme.card)
                }
            } else {
                Section {
                    Button { addingExercise = true } label: { Label("Add exercise", systemImage: "plus.circle.fill") }
                        .listRowBackground(Theme.card)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .listSectionSpacing(14)
    }

    @ViewBuilder
    private func exerciseSection(_ ex: TemplateExercise) -> some View {
        let perf = workout.performance(for: ex)
        let cardio = model.exercise(ex.exerciseKey)?.isCardio ?? (ex.sets.first?.targetReps == nil && ex.sets.first?.targetDuration != nil)
        let doneCount = perf.sets.filter(\.isDone).count
        let template = workout.active?.template
        let superset = template?.superset(containing: ex.id)
        let mark = template.flatMap { SupersetMark.of(ex.id, in: $0) }
        Section {
            ForEach(Array(perf.sets.enumerated()), id: \.element.setId) { index, set in
                SetRow(index: index, set: set, cardio: cardio, metric: model.useMetric,
                       isNext: workout.nextUp?.set.setId == set.setId && workout.nextUp?.exercise.id == ex.id,
                       kind: ex.sets.first { $0.id == set.setId }?.type) {
                    workout.toggleComplete(exercise: ex, setId: set.setId)
                } onEdit: {
                    editing = SetRef(exerciseId: ex.id, setId: set.setId)
                }
                .listRowBackground(SupersetRowBackground(linked: superset != nil))
                .swipeActions(edge: .trailing) {
                    if perf.sets.count > 1 {
                        Button(role: .destructive) { workout.removeSet(from: ex, setId: set.setId) } label: { Label("Delete", systemImage: "trash") }
                    }
                    if !set.completed {
                        Button { workout.skip(exercise: ex, setId: set.setId) } label: { Label("Skip", systemImage: "forward") }
                            .tint(.gray)
                    }
                }
            }
            Button { workout.addSet(to: ex) } label: {
                Label("Add set", systemImage: "plus").font(.subheadline.weight(.medium))
            }
            .listRowBackground(SupersetRowBackground(linked: superset != nil))
        } header: {
            HStack(alignment: .firstTextBaseline) {
                if let mark {
                    Text(mark)
                        .font(.figure(.headline, weight: .bold))
                        .foregroundStyle(.tint)
                        .accessibilityLabel("Superset \(mark)")
                }
                NavigationLink(value: ExerciseRoute(key: ex.exerciseKey)) {
                    Text(ex.name).font(.title3.weight(.semibold)).foregroundStyle(Color(.label))
                }
                .buttonStyle(.plain)
                Spacer()
                Text("\(doneCount)/\(perf.sets.count)").font(.subheadline).monospacedDigit().foregroundStyle(Color(.secondaryLabel))
                Menu {
                    Button { notesFor = ex } label: { Label(perf.exerciseNotes == nil ? "Add note" : "Edit note", systemImage: "note.text") }
                    if let template, let i = template.exercises.firstIndex(where: { $0.id == ex.id }),
                       i + 1 < template.exercises.count,
                       superset == nil || superset != template.superset(containing: template.exercises[i + 1].id) {
                        Button { withAnimation(.snappy) { workout.supersetWithNext(ex) } } label: {
                            Label("Superset with \(template.exercises[i + 1].name)", systemImage: "link")
                        }
                    }
                    if superset != nil {
                        Button { withAnimation(.snappy) { workout.removeFromSuperset(ex) } } label: {
                            Label("Remove from superset", systemImage: "link.badge.plus")
                        }
                    }
                    if (workout.active?.template.exercises.count ?? 0) > 1 {
                        Button(role: .destructive) { workout.removeExercise(ex) } label: { Label("Remove exercise", systemImage: "trash") }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle").frame(minWidth: 44, minHeight: 32)
                }
                .accessibilityLabel("\(ex.name) options")
            }
            .textCase(nil)
        } footer: {
            VStack(alignment: .leading, spacing: 2) {
                if let superset, superset.exercises.last == ex.id {
                    Text("Rest after each round of the superset, not between its lifts.")
                }
                if let last = lastTime[ex.exerciseKey], !last.sets.isEmpty {
                    Text("Last time: " + last.summary(cardio: cardio, metric: model.useMetric))
                }
                if let note = perf.exerciseNotes { Text(note).italic() }
            }
        }
    }

    @ViewBuilder
    private var bottomBar: some View {
        VStack(spacing: 10) {
            if workout.restEndsAt != nil {
                RestBar()
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            // Nothing to finish until there's a lift on the page; until then the
            // empty state's Add exercise is the only prominent action.
            if let active = workout.active, !active.template.exercises.isEmpty {
                Button { finishing = true } label: {
                    Text("Finish workout").frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .foregroundStyle(model.accent.onAccent)
                .controlSize(.large)
            }
        }
        .padding(.horizontal)
        .padding(.bottom, 8)
        .animation(.snappy, value: workout.restEndsAt)
    }

    /// Looks up last time first so the new lift can start from it; a slow or
    /// failed lookup still adds the lift, just with default numbers.
    private func add(_ lib: LibraryExercise) async {
        let payload: LastPerformancePayload? = try? await model.api.get("api/exercise/last-performance", query: ["keys": lib.key])
        let last = payload?.performances[lib.key]
        if let last { lastTime[lib.key] = last }
        withAnimation(.snappy) { workout.addExercise(lib, last: last) }
    }

    private func loadLastTime() async {
        guard let keys = workout.active?.template.exercises.map(\.exerciseKey), !keys.isEmpty else { return }
        if let payload: LastPerformancePayload = try? await model.api.get("api/exercise/last-performance", query: ["keys": Array(Set(keys)).sorted().joined(separator: ",")]) {
            lastTime = payload.performances
        }
    }
}

/// Elapsed time, progress and save state.
struct WorkoutHeader: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let workout = model.workout
        let t = workout.totals
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    Text(Format.clock(seconds: Int(workout.elapsed(at: ctx.date))))
                        .font(.figure(.largeTitle))
                        .monospacedDigit()
                        .foregroundStyle(workout.isRunning ? .primary : .secondary)
                        .contentTransition(.numericText())
                }
                .accessibilityLabel("Elapsed")
                if !workout.isRunning {
                    Text("Paused").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                }
                Spacer()
                SyncBadge(state: workout.syncState)
            }
            ProgressView(value: Double(t.done), total: Double(max(t.total, 1)))
                .tint(model.accent.color)
            HStack {
                Text("\(t.done) of \(t.total) sets")
                Spacer()
                // A run or a ride lifts nothing; "0 lbs" there reads as a fault.
                if !allCardio { Text(Format.volume(t.volume, metric: model.useMetric)) }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .monospacedDigit()
        }
    }
}

private extension WorkoutHeader {
    var allCardio: Bool {
        guard let exercises = model.workout.active?.template.exercises, !exercises.isEmpty else { return false }
        return exercises.allSatisfy { model.exercise($0.exerciseKey)?.isCardio ?? false }
    }
}

struct SyncBadge: View {
    let state: WorkoutController.SyncState
    var body: some View {
        Group {
            switch state {
            case .synced: Label("Saved", systemImage: "checkmark.icloud")
            case .saving: Label("Saving", systemImage: "arrow.triangle.2.circlepath.icloud")
            case .offline: Label("On this phone", systemImage: "icloud.slash")
            case .conflict: Label("Merging", systemImage: "arrow.triangle.merge")
            }
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(.secondary)
        .labelStyle(.titleAndIcon)
    }
}

struct SetRow: View {
    let index: Int
    let set: PerformedSet
    let cardio: Bool
    let metric: Bool
    let isNext: Bool
    let kind: String?
    let onToggle: () -> Void
    let onEdit: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text(kindMark)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(isNext ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .frame(width: 28, alignment: .leading)

            Button(action: onEdit) {
                HStack(spacing: 6) {
                    Text(valueText)
                        .font(isEmpty ? .body : .figure(.title2, weight: .bold))
                        .monospacedDigit()
                        .strikethrough(set.isSkipped)
                        .foregroundStyle(set.isSkipped || isEmpty ? .secondary : .primary)
                    if let rpe = set.actualRpe {
                        Text("RPE \(Format.number(rpe))").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Set \(index + 1), \(valueText)\(set.isSkipped ? ", skipped" : "")")
            .accessibilityHint("Edit weight and reps")

            Button(action: onToggle) {
                Image(systemName: set.completed ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(set.completed ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                    .symbolEffect(.bounce, value: set.completed)
                    .frame(width: 48, height: 48)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(set.completed ? "Completed" : "Mark set \(index + 1) done")
        }
        .opacity(set.completed ? 0.75 : 1)
    }

    private var kindMark: String {
        switch kind {
        case "warmup": "W"
        case "dropset": "D"
        default: "\(index + 1)"
        }
    }

    private var isEmpty: Bool { cardio && set.actualDuration == nil && (set.actualDistance ?? 0) <= 0 }

    private var valueText: String {
        if cardio {
            var parts: [String] = []
            if let d = set.actualDuration { parts.append(Format.duration(seconds: d)) }
            if let m = set.actualDistance, m > 0 { parts.append(Format.distance(meters: m, metric: metric)) }
            return parts.isEmpty ? "Add time" : parts.joined(separator: " · ")
        }
        return Format.set(weight: set.actualWeight, reps: set.actualReps, metric: metric)
    }
}

/// The rest countdown: a glass bar over the content, the one floating control
/// besides Finish while it runs.
struct RestBar: View {
    @Environment(AppModel.self) private var model
    @State private var restTaps = 0

    var body: some View {
        let workout = model.workout
        if let end = workout.restEndsAt {
            TimelineView(.periodic(from: .now, by: 0.25)) { ctx in
                let remaining = max(0, end.timeIntervalSince(ctx.date))
                HStack(spacing: 14) {
                    ZStack {
                        Circle().stroke(.quaternary, lineWidth: 4)
                        Circle()
                            .trim(from: 0, to: workout.restTotal > 0 ? remaining / workout.restTotal : 0)
                            .stroke(.tint, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                    .frame(width: 34, height: 34)
                    .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Rest").font(.caption).foregroundStyle(.secondary)
                        Text(Format.clock(seconds: Int(remaining.rounded(.up))))
                            .font(.figure(.title2)).monospacedDigit()
                    }
                    .accessibilityElement(children: .combine)
                    Spacer()
                    Button("−15") { workout.adjustRest(by: -15); restTaps += 1 }
                        .accessibilityLabel("15 seconds less")
                    Button("+15") { workout.adjustRest(by: 15); restTaps += 1 }
                        .accessibilityLabel("15 seconds more")
                    Button("Skip") { workout.skipRest() }
                        .fontWeight(.semibold)
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                // Plain Liquid Glass. The bar sits in a safeAreaBar, whose scroll edge
                // effect keeps what scrolls beneath from competing with the countdown;
                // an opaque fill here turned the glass into a grey slab.
                .glassEffect(.regular, in: .rect(cornerRadius: 24, style: .continuous))
                .sensoryFeedback(.selection, trigger: restTaps)
                .onChange(of: remaining <= 0) { _, done in if done { workout.restFinished() } }
                // Three soft knocks for the last three seconds: time to pick the bar up, eyes free.
                .sensoryFeedback(trigger: Int(remaining.rounded(.up))) { _, s in
                    (1...3).contains(s) ? .impact(flexibility: .soft, intensity: 0.6) : nil
                }
            }
        }
    }
}

/// The running workout, docked above the tab bar like a mini player.
struct WorkoutAccessory: View {
    @Environment(AppModel.self) private var model
    let open: () -> Void

    var body: some View {
        let workout = model.workout
        Button(action: open) {
            HStack(spacing: 10) {
                Image(systemName: workout.restEndsAt != nil ? "timer" : "flame.fill")
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 0) {
                    Text(workout.active?.templateName ?? "Workout").font(.subheadline.weight(.semibold)).lineLimit(1)
                    if let next = workout.nextUp {
                        Text(next.exercise.name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer()
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    if let end = workout.restEndsAt, end > ctx.date {
                        Text(Format.clock(seconds: Int(end.timeIntervalSince(ctx.date).rounded(.up))))
                    } else {
                        Text(Format.clock(seconds: Int(workout.elapsed(at: ctx.date))))
                    }
                }
                .font(.figure(.headline, weight: .bold))
                .monospacedDigit()
            }
            .padding(.horizontal, 16)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        // The accessory's height is the system's, like the tab bar's, so its text
        // stops growing where the tab bar's does; VoiceOver still hears all of it.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityLabel("Open \(workout.active?.templateName ?? "workout"), in progress")
        .accessibilityValue(workout.nextUp.map { "Next: \($0.exercise.name)" } ?? "")
    }
}

/// "A1", "A2", "B1": a superset's letter (in order among the workout's
/// supersets) and the lift's place in it — how programmes write them.
enum SupersetMark {
    static func of(_ exerciseId: String, in template: TemplateData) -> String? {
        let ordered = template.blocks.filter { $0.count > 1 }
        for (n, block) in ordered.enumerated() {
            if let i = block.firstIndex(where: { $0.id == exerciseId }) {
                let letter = String(UnicodeScalar(UInt8(65 + n % 26)))
                return "\(letter)\(i + 1)"
            }
        }
        return nil
    }
}

/// A card row, with the accent rail down its leading edge when the lift is in
/// a superset, so its sections read as one block.
struct SupersetRowBackground: View {
    let linked: Bool
    var body: some View {
        Theme.card.overlay(alignment: .leading) {
            if linked { Rectangle().fill(.tint).frame(width: 4).accessibilityHidden(true) }
        }
    }
}

/// The lifts in order, to drag into a new one, and to link into supersets.
struct ReorderExercisesSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let workout = model.workout
        let template = workout.active?.template
        let exercises = template?.exercises ?? []
        NavigationStack {
            List {
                Section {
                    ForEach(Array(exercises.enumerated()), id: \.element.id) { index, ex in
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(ex.name).font(.body.weight(.medium))
                                Text(subtitle(ex, template: template)).font(.footnote).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if index + 1 < exercises.count {
                                let linked = template.map { t in
                                    t.superset(containing: ex.id).map { $0.exercises.contains(exercises[index + 1].id) } ?? false
                                } ?? false
                                Button {
                                    withAnimation(.snappy) {
                                        if linked { workout.removeFromSuperset(exercises[index + 1]) } else { workout.supersetWithNext(ex) }
                                    }
                                } label: {
                                    Image(systemName: linked ? "link.circle.fill" : "link.circle")
                                        .font(.title2)
                                        .foregroundStyle(linked ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                                        .frame(minWidth: 44, minHeight: 44)
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel(linked ? "Unlink from \(exercises[index + 1].name)" : "Superset with \(exercises[index + 1].name)")
                            }
                        }
                        .listRowBackground(SupersetRowBackground(linked: template?.superset(containing: ex.id) != nil))
                    }
                    .onMove { workout.moveExercises(fromOffsets: $0, toOffset: $1) }
                } footer: {
                    Text("Drag to reorder. Link a lift to the one below to superset them: one set of each per round, resting after the round.")
                }
            }
            .environment(\.editMode, .constant(.active))
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Order")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private func subtitle(_ ex: TemplateExercise, template: TemplateData?) -> String {
        let sets = Format.count(ex.sets.count, "set")
        guard let template, let mark = SupersetMark.of(ex.id, in: template) else { return sets }
        return "Superset \(mark) · \(sets)"
    }
}
