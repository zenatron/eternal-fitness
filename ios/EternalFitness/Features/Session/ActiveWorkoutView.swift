import SwiftUI

/// The workout in progress, full screen. Built for one hand between sets:
/// the check button completes a set with the numbers already shown (last
/// time's, or the template's), so most sets are one tap; tapping the numbers
/// opens a sheet with big steppers for when they changed.
struct ActiveWorkoutView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .footnote) private var roundWidth: CGFloat = 64

    @State private var editing: SetRef?
    @State private var addingExercise = false
    @State private var finishing = false
    @State private var confirmDiscard = false
    @State private var lastTime: [String: LastPerformance] = [:]
    @State private var notesFor: TemplateExercise?
    @State private var reordering = false
    /// Finished superset rounds opened back up (they fold to one line when done).
    @State private var openRounds: Set<String> = []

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
                ExercisePicker(startWith: workout.active.map { workout.watchActivity(for: $0.template).isCardio } == true ? .cardio : .all) { lib in
                    Task { await add(lib) }
                }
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
        // Always in reach without a bar over the list. Once every set is done
        // it's the thing to do next, and the big button takes over below.
        if hasExercises && !allDone {
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
            ToolbarItem(placement: .topBarTrailing) {
                Button("Finish") { finishing = true }
                    .accessibilityHint("Review and save the workout")
            }
        }
    }

    // Nothing to finish until there's a lift on the page; until then the
    // empty state's Add exercise is the only prominent action.
    private var hasExercises: Bool { !(workout.active?.template.exercises.isEmpty ?? true) }
    private var allDone: Bool { hasExercises && workout.nextUp == nil }

    private func list(_ active: ActiveSession) -> some View {
        List {
            Section {
                WorkoutHeader()
                    .listRowBackground(Color.clear)
                    // Side insets as wide as a card's text, so "lbs" isn't clipped at the row's edge.
                    .listRowInsets(.init(top: 4, leading: 8, bottom: 4, trailing: 12))
            }
            // A superset is one section, trained round by round; any other lift its own.
            ForEach(Array(active.template.blocks.enumerated()), id: \.element.first?.id) { _, block in
                if block.count > 1, let template = workout.active?.template {
                    supersetSection(block, template: template)
                } else if let ex = block.first {
                    exerciseSection(ex)
                }
            }
            if active.template.exercises.isEmpty {
                Section {
                    // Started empty: the one thing to do is pick the first lift.
                    VStack(spacing: Space.l) {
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
                        .primaryAction()
                    }
                    .padding(.vertical, Space.xl)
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
                .listRowBackground(Theme.card)
                .modifier(SetActions(exercise: ex, set: set, setCount: perf.sets.count,
                                     kind: ex.sets.first { $0.id == set.setId }?.type) {
                    editing = SetRef(exerciseId: ex.id, setId: set.setId)
                })
                .swipeActions(edge: .trailing) {
                    if perf.sets.count > 1 {
                        Button(role: .destructive) { remove(set, from: ex) } label: { Label("Delete", systemImage: "trash") }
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
            .listRowBackground(Theme.card)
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
                    if let template { supersetMenu(for: ex, in: template, title: "Superset with…") }
                    if superset != nil {
                        Button { withAnimation(.snappy) { workout.removeFromSuperset(ex) } } label: {
                            Label("Remove from superset", systemImage: "link.badge.plus")
                        }
                    }
                    if (workout.active?.template.exercises.count ?? 0) > 1 {
                        Button(role: .destructive) { remove(ex) } label: { Label("Remove exercise", systemImage: "trash") }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle").frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel("\(ex.name) options")
            }
            .textCase(nil)
        } footer: {
            VStack(alignment: .leading, spacing: 2) {
                if let last = lastTime[ex.exerciseKey], !last.sets.isEmpty {
                    Text("Last time: " + last.summary(cardio: cardio, metric: model.useMetric))
                }
                if let note = perf.exerciseNotes { Text(note).italic() }
            }
        }
    }

    /// Lifts that `ex` could superset with: any not already in its superset.
    /// The pick moves to sit right after it.
    @ViewBuilder
    private func supersetMenu(for ex: TemplateExercise, in template: TemplateData, title: String) -> some View {
        let mine = template.superset(containing: ex.id)?.exercises ?? [ex.id]
        let partners = template.exercises.filter { !mine.contains($0.id) }
        if !partners.isEmpty {
            Menu {
                ForEach(partners) { other in
                    Button(other.name) { withAnimation(.snappy) { workout.superset(ex, with: other) } }
                }
            } label: {
                Label(title, systemImage: "link")
            }
        }
    }

    /// A superset as it's trained: round by round, one set of each lift per
    /// round. A finished round folds to one line; tap it to open it again.
    @ViewBuilder
    private func supersetSection(_ block: [TemplateExercise], template: TemplateData) -> some View {
        let perfs = block.map { workout.performance(for: $0) }
        let rounds = perfs.map(\.sets.count).max() ?? 0
        let letter = SupersetMark.of(block[0].id, in: template).map { String($0.prefix(1)) } ?? "A"
        let isDone: (Int) -> Bool = { r in perfs.allSatisfy { r >= $0.sets.count || $0.sets[r].completed || $0.sets[r].isSkipped } }
        let current = (0..<rounds).first { !isDone($0) }
        Section {
            ForEach(0..<rounds, id: \.self) { r in
                let key = "\(block[0].id)/\(r)"
                if isDone(r) && !openRounds.contains(key) {
                    Button { withAnimation(.snappy) { _ = openRounds.insert(key) } } label: {
                        HStack(spacing: Space.m) {
                            // Side by side while it fits; stacked at the
                            // accessibility sizes, where it can't.
                            let line = typeSize.isAccessibilitySize
                                ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.xs)) : AnyLayout(HStackLayout(spacing: Space.l))
                            line {
                                Text("Round \(r + 1)").font(.footnote.weight(.semibold))
                                    .frame(width: typeSize.isAccessibilitySize ? nil : roundWidth, alignment: .leading)
                                ForEach(Array(perfs.enumerated()), id: \.offset) { i, perf in
                                    if r < perf.sets.count {
                                        HStack(spacing: Space.xs) {
                                            Text("\(letter)\(i + 1)").font(.caption.weight(.semibold))
                                            Text(roundValue(perf.sets[r])).font(.subheadline)
                                        }
                                    }
                                }
                            }
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .lineLimit(1).minimumScaleFactor(0.8)
                            Spacer(minLength: 0)
                            Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(.tint)
                        }
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Theme.card)
                    .accessibilityLabel("Round \(r + 1), done")
                    .accessibilityHint("Shows its sets")
                } else {
                    // An opened finished round folds back up from its label.
                    // Any other is plain text: a disabled button dims it past reading.
                    Group {
                        if isDone(r) {
                            Button { withAnimation(.snappy) { _ = openRounds.remove(key) } } label: {
                                HStack {
                                    Text("Round \(r + 1)")
                                    Spacer()
                                    Image(systemName: "chevron.up").font(.caption.weight(.bold))
                                }
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                        } else {
                            Text(r == current ? "Round \(r + 1) · now" : "Round \(r + 1)")
                        }
                    }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(r == current ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                        .listRowBackground(Theme.card)
                        .listRowSeparator(.hidden, edges: .bottom)
                        .listRowInsets(.init(top: 10, leading: 20, bottom: 0, trailing: 20))
                        .accessibilityAddTraits(.isHeader)
                    ForEach(Array(block.enumerated()), id: \.element.id) { i, ex in
                        let perf = perfs[i]
                        if r < perf.sets.count {
                            let set = perf.sets[r]
                            SetRow(index: r, set: set, cardio: isCardio(ex), metric: model.useMetric,
                                   isNext: workout.nextUp?.set.setId == set.setId && workout.nextUp?.exercise.id == ex.id,
                                   kind: ex.sets.first { $0.id == set.setId }?.type,
                                   label: "\(letter)\(i + 1)", caption: ex.name) {
                                workout.toggleComplete(exercise: ex, setId: set.setId)
                            } onEdit: {
                                editing = SetRef(exerciseId: ex.id, setId: set.setId)
                            }
                            .listRowBackground(Theme.card)
                            .listRowSeparator(i < block.count - 1 ? .hidden : .visible, edges: .bottom)
                            .modifier(SetActions(exercise: ex, set: set, setCount: perf.sets.count,
                                                 kind: ex.sets.first { $0.id == set.setId }?.type) {
                                editing = SetRef(exerciseId: ex.id, setId: set.setId)
                            })
                            .swipeActions(edge: .trailing) {
                                if perf.sets.count > 1 {
                                    Button(role: .destructive) { remove(set, from: ex) } label: { Label("Delete", systemImage: "trash") }
                                }
                                if !set.completed {
                                    Button { workout.skip(exercise: ex, setId: set.setId) } label: { Label("Skip", systemImage: "forward") }
                                        .tint(.gray)
                                }
                            }
                        }
                    }
                }
            }
            HStack(spacing: Space.xl) {
                Button { withAnimation(.snappy) { block.forEach { workout.addSet(to: $0) } } } label: {
                    Label("Add round", systemImage: "plus").font(.subheadline.weight(.medium))
                }
                .buttonStyle(.borderless)
                Menu {
                    let partners = template.exercises.filter { ex in !block.contains { $0.id == ex.id } }
                    ForEach(partners) { other in
                        Button(other.name) { withAnimation(.snappy) { workout.superset(block[block.count - 1], with: other) } }
                    }
                } label: {
                    Label("Add lift", systemImage: "link").font(.subheadline.weight(.medium))
                }
                .disabled(template.exercises.count <= block.count)
                Spacer()
            }
            .listRowBackground(Theme.card)
        } header: {
            HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                Text(letter).font(.figure(.title3, weight: .bold)).foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Superset").font(.title3.weight(.semibold)).foregroundStyle(Color(.label))
                    Text(current.map { "Round \($0 + 1) of \(rounds)" } ?? "Done")
                        .font(.subheadline).monospacedDigit().foregroundStyle(Color(.secondaryLabel))
                }
                Spacer()
                Menu {
                    ForEach(Array(block.enumerated()), id: \.element.id) { i, ex in
                        Menu("\(letter)\(i + 1) \(ex.name)") {
                            NavigationLink(value: ExerciseRoute(key: ex.exerciseKey)) { Label("History", systemImage: "chart.line.uptrend.xyaxis") }
                            Button { notesFor = ex } label: {
                                Label(workout.performance(for: ex).exerciseNotes == nil ? "Add note" : "Edit note", systemImage: "note.text")
                            }
                            Button { withAnimation(.snappy) { workout.removeFromSuperset(ex) } } label: {
                                Label("Take out of superset", systemImage: "link.badge.plus")
                            }
                            Button(role: .destructive) { remove(ex) } label: { Label("Remove exercise", systemImage: "trash") }
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle").frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel("Superset \(letter) options")
            }
            .textCase(nil)
        } footer: {
            VStack(alignment: .leading, spacing: 2) {
                Text("Rest after each round, not between its lifts.")
                ForEach(Array(block.enumerated()), id: \.element.id) { i, ex in
                    if let last = lastTime[ex.exerciseKey], !last.sets.isEmpty {
                        Text("\(letter)\(i + 1) last time: " + last.summary(cardio: isCardio(ex), metric: model.useMetric, limit: 3))
                    }
                    if let note = workout.performance(for: ex).exerciseNotes { Text("\(letter)\(i + 1): \(note)").italic() }
                }
            }
        }
    }

    private func remove(_ set: PerformedSet, from ex: TemplateExercise) {
        withAnimation(.snappy) {
            if let undo = workout.removeSet(from: ex, setId: set.setId) { model.notices.undo("Set removed", undo) }
        }
    }

    private func remove(_ ex: TemplateExercise) {
        withAnimation(.snappy) {
            if let undo = workout.removeExercise(ex) { model.notices.undo("\(ex.name) removed", undo) }
        }
    }

    private func isCardio(_ ex: TemplateExercise) -> Bool {
        model.exercise(ex.exerciseKey)?.isCardio ?? (ex.sets.first?.targetReps == nil && ex.sets.first?.targetDuration != nil)
    }

    private func roundValue(_ set: PerformedSet) -> String {
        if set.isSkipped { return "skipped" }
        guard let r = set.actualReps else { return "—" }
        return "\(r) × \(Format.number(set.actualWeight ?? 0, maxFraction: 2))"
    }

    @ViewBuilder
    private var bottomBar: some View {
        VStack(spacing: Space.m) {
            NoticeBar()
            if workout.restEndsAt != nil {
                RestBar()
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if allDone {
                Button("Finish workout") { finishing = true }
                    .primaryAction()
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(.horizontal)
        .padding(.bottom, Space.s)
        .animation(.snappy, value: workout.restEndsAt)
        .animation(.snappy, value: allDone)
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
        VStack(alignment: .leading, spacing: Space.m) {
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
                VStack(alignment: .trailing, spacing: Space.xs) {
                    SyncBadge(state: workout.syncState)
                    WatchBadge()
                }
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
            case .phoneOnly: Label("On this phone. Another device has a workout open", systemImage: "iphone")
            }
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(.secondary)
        .labelStyle(.titleAndIcon)
    }
}

/// Whether the Watch is recording alongside. Says nothing when it isn't in
/// play; offers a retry when it was asked and didn't answer.
struct WatchBadge: View {
    @State private var bridge = WatchWorkoutBridge.shared

    var body: some View {
        Group {
            switch bridge.status {
            case .off: EmptyView()
            case .starting: Label("Starting Watch", systemImage: "applewatch")
            case .running:
                if let figures {
                    Label(figures, systemImage: "applewatch").monospacedDigit()
                        .accessibilityLabel("From your Watch: \(figures)")
                } else {
                    Label("On Watch", systemImage: "applewatch.radiowaves.left.and.right")
                }
            case .savedOnWatch: Label("Saved on Watch", systemImage: "applewatch")
            case .unreachable:
                Button { Task { await bridge.retry() } } label: {
                    Label("Watch didn't start · Retry", systemImage: "applewatch.slash")
                }
                .buttonStyle(.borderless)
                .accessibilityHint("Tries again to start the workout on your Apple Watch.")
            }
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(.secondary)
        .labelStyle(.titleAndIcon)
    }

    /// "♥ 128 · 212 kcal · 3.10 km" once the Watch has measured something.
    private var figures: String? {
        let metric = AppModel.useMetricSnapshot
        let parts = [bridge.heartRate.map { "♥ \(Int($0.rounded()))" },
                     bridge.activeCalories.map { "\(Int($0.rounded())) kcal" },
                     bridge.cardio?.distance.flatMap { $0 > 0 ? CardioFormat.distance($0, metric: metric, swim: bridge.activity == .poolSwim) : nil },
                     bridge.cardio?.elevationGain.flatMap { $0 >= 1 ? CardioFormat.climb($0, metric: metric) : nil }].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// Touch and hold a set for everything you can do to it.
struct SetActions: ViewModifier {
    @Environment(AppModel.self) private var model
    let exercise: TemplateExercise
    let set: PerformedSet
    let setCount: Int
    let kind: String?
    let onEdit: () -> Void

    func body(content: Content) -> some View {
        let workout = model.workout
        content.contextMenu {
            Section {
                Button { workout.toggleComplete(exercise: exercise, setId: set.setId) } label: {
                    set.completed ? Label("Mark not done", systemImage: "arrow.uturn.backward")
                                  : Label("Mark done", systemImage: "checkmark.circle")
                }
                Button(action: onEdit) { Label("Edit…", systemImage: "slider.horizontal.3") }
                if workout.cardioTimer?.setId == set.setId {
                    Button { workout.restartCardioTimer() } label: { Label("Restart the clock", systemImage: "arrow.counterclockwise") }
                }
            }
            Section {
                Button { withAnimation(.snappy) { workout.duplicateSet(in: exercise, setId: set.setId) } } label: {
                    Label("Duplicate", systemImage: "plus.square.on.square")
                }
                Button { workout.copyToFollowing(in: exercise, setId: set.setId) } label: {
                    Label("Use for the sets below", systemImage: "arrow.down.to.line")
                }
                Picker(selection: Binding(get: { kind ?? "standard" },
                                          set: { workout.setType($0, in: exercise, setId: set.setId) })) {
                    Label("Working set", systemImage: "number").tag("standard")
                    Label("Warm-up", systemImage: "flame").tag("warmup")
                    Label("Drop set", systemImage: "arrow.down.right").tag("dropset")
                } label: { Label("Set type", systemImage: "tag") }
                .pickerStyle(.menu)
            }
            Section {
                if set.isSkipped {
                    Button { workout.unskip(exercise: exercise, setId: set.setId) } label: { Label("Don't skip", systemImage: "arrow.uturn.backward") }
                } else if !set.completed {
                    Button { workout.skip(exercise: exercise, setId: set.setId) } label: { Label("Skip", systemImage: "forward") }
                }
                if setCount > 1 {
                    Button(role: .destructive) { withAnimation(.snappy) {
                            if let undo = workout.removeSet(from: exercise, setId: set.setId) { model.notices.undo("Set removed", undo) }
                        } } label: {
                        Label("Delete", systemImage: "trash")
                    }
                }
            }
        }
    }
}

struct SetRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let index: Int
    let set: PerformedSet
    let cardio: Bool
    let metric: Bool
    let isNext: Bool
    let kind: String?
    /// Overrides the set number: "A1" in a superset round.
    var label: String? = nil
    /// The lift's name above the numbers, where rows of different lifts mix.
    var caption: String? = nil
    let onToggle: () -> Void
    let onEdit: () -> Void

    @ScaledMetric(relativeTo: .subheadline) private var markWidth: CGFloat = 28
    @ScaledMetric(relativeTo: .title) private var scaledCheck: CGFloat = 30
    private var check: CGFloat { min(scaledCheck, 44) }

    var body: some View {
        HStack(spacing: Space.m) {
            Text(label ?? kindMark)
                .font(label == nil ? .subheadline.weight(.semibold) : .figure(.subheadline, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(isNext ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .lineLimit(1)
                .frame(width: markWidth, alignment: .leading)

            Button(action: onEdit) {
                VStack(alignment: .leading, spacing: 0) {
                    if let caption {
                        Text(caption).font(.footnote).foregroundStyle(.secondary)
                            .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                            .multilineTextAlignment(.leading)
                    }
                    if isLive {
                        LiveCardio(metric: metric)
                    } else {
                        HStack(spacing: Space.s) {
                            Text(valueText)
                                .font(isEmpty ? .body : .figure(.title2, weight: .bold))
                                .monospacedDigit()
                                .strikethrough(set.isSkipped)
                                .foregroundStyle(set.isSkipped || isEmpty || set.completed ? .secondary : .primary)
                            if let rpe = set.actualRpe {
                                Text("RPE \(Format.number(rpe))").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                    }
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(caption.map { "\($0), " } ?? "")Set \(index + 1), \(valueText)\(set.isSkipped ? ", skipped" : "")")
            .accessibilityHint(cardio ? "Edit time and distance" : "Edit weight and reps")

            Button(action: onToggle) {
                Image(systemName: set.completed ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: check, weight: .semibold))
                    .foregroundStyle(set.completed ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    .symbolEffect(.bounce, value: set.completed)
                    .frame(width: max(48, check + 8), height: max(48, check + 8))
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(set.completed ? "Completed" : "Mark set \(index + 1) done")
        }
    }

    private var kindMark: String {
        switch kind {
        case "warmup": "W"
        case "dropset": "D"
        default: "\(index + 1)"
        }
    }

    private var isEmpty: Bool { cardio && set.actualDuration == nil && (set.actualDistance ?? 0) <= 0 }

    /// The cardio set on the clock.
    private var isLive: Bool { cardio && !set.completed && model.workout.cardioTimer?.setId == set.setId }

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

/// A cardio set as it happens: its own time, counting, and with a Watch the
/// distance and pace since it began. Ticking it off logs both.
struct LiveCardio: View {
    @Environment(AppModel.self) private var model
    let metric: Bool

    var body: some View {
        let workout = model.workout
        let bridge = WatchWorkoutBridge.shared
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let seconds = workout.cardioSeconds(at: context.date) ?? 0
            HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                Image(systemName: workout.isRunning ? "record.circle" : "pause.circle")
                    .font(.footnote).foregroundStyle(.tint)
                    .symbolEffect(.pulse, isActive: workout.isRunning)
                    .accessibilityHidden(true)
                Text(CardioFormat.elapsed(seconds))
                    .font(.figure(.title2, weight: .bold)).monospacedDigit()
                if let meters = workout.cardioDistance {
                    Text(CardioFormat.distance(meters, metric: metric, swim: bridge.activity == .poolSwim))
                        .font(.figure(.headline, weight: .semibold)).monospacedDigit()
                    if let pace = CardioFormat.pace(bridge.cardio?.speed, style: bridge.activity?.pace, metric: metric) {
                        Text(pace).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                    }
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Running, \(Int(seconds / 60)) minutes \(Int(seconds) % 60) seconds"
                                + (workout.cardioDistance.map { ", " + CardioFormat.distance($0, metric: metric) } ?? ""))
        }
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
                // The buttons go under the countdown when they don't fit beside it.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Space.m) {
                        countdown(remaining, of: workout.restTotal)
                        Spacer(minLength: Space.s)
                        HStack(spacing: Space.s) { buttons }.fixedSize()
                    }
                    VStack(alignment: .leading, spacing: Space.s) {
                        countdown(remaining, of: workout.restTotal)
                        HStack(spacing: Space.s) { buttons }
                            .buttonSizing(.flexible)
                            .minimumScaleFactor(0.6)
                    }
                }
                .secondaryAction()
                .lineLimit(1)
                .padding(.horizontal, Space.l)
                .padding(.vertical, Space.m)
                // Glass tinted with the page's own near-black: clear glass let large
                // lift names scrolling beneath read through the countdown, and a
                // grey fill turned it into a slab.
                .glassEffect(.regular.tint(Theme.background.opacity(0.72)), in: .rect(cornerRadius: Radius.card, style: .continuous))
                .sensoryFeedback(.selection, trigger: restTaps)
                .onChange(of: remaining <= 0) { _, done in if done { workout.restFinished() } }
                // Three soft knocks for the last three seconds: time to pick the bar up, eyes free.
                .sensoryFeedback(trigger: Int(remaining.rounded(.up))) { _, s in
                    (1...3).contains(s) ? .impact(flexibility: .soft, intensity: 0.6) : nil
                }
            }
        }
    }

    private func countdown(_ remaining: TimeInterval, of total: TimeInterval) -> some View {
        HStack(spacing: Space.m) {
            ZStack {
                Circle().stroke(.quaternary, lineWidth: 4)
                Circle()
                    .trim(from: 0, to: total > 0 ? remaining / total : 0)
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
            .fixedSize()
            .accessibilityElement(children: .combine)
        }
    }

    @ViewBuilder
    private var buttons: some View {
        let workout = model.workout
        let step = Int(RestStep.seconds)
        Button("−\(step)") { workout.adjustRest(by: -RestStep.seconds); restTaps += 1 }
            .accessibilityLabel("\(step) seconds less")
        Button("+\(step)") { workout.adjustRest(by: RestStep.seconds); restTaps += 1 }
            .accessibilityLabel("\(step) seconds more")
        Button("Skip") { workout.skipRest() }
            .fontWeight(.semibold)
    }
}

/// The running workout, docked above the tab bar like a mini player.
struct WorkoutAccessory: View {
    @Environment(AppModel.self) private var model
    let open: () -> Void

    var body: some View {
        let workout = model.workout
        Button(action: open) {
            HStack(spacing: Space.m) {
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
            .padding(.horizontal, Space.l)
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

/// The lifts in order, to drag into a new one, and to link into supersets.
/// Each lift is a card; a superset is one card holding its lifts, and it
/// moves as one. Between two cards sits a link to join them; inside a
/// superset, the link between two lifts splits them apart there.
struct ReorderExercisesSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    /// Cards and the joints between them, as one list so they can be dragged.
    private enum Item: Hashable { case block(Int), joint(Int) }

    var body: some View {
        let workout = model.workout
        let template = workout.active?.template
        let blocks = template?.blocks ?? []
        let items: [Item] = blocks.indices.flatMap { i in i == 0 ? [Item.block(0)] : [.joint(i - 1), .block(i)] }
        NavigationStack {
            List {
                ForEach(items, id: \.self) { item in
                    switch item {
                    case .block(let i):
                        card(blocks[i], template: template)
                            .listRowInsets(EdgeInsets(top: 0, leading: 32, bottom: 0, trailing: 24))
                            .listRowBackground(RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                                .fill(Theme.card).padding(.horizontal, Space.l))
                            .listRowSeparator(.hidden)
                    case .joint(let i):
                        joint(above: blocks[i], below: blocks[i + 1])
                            .listRowInsets(EdgeInsets(top: 0, leading: 32, bottom: 0, trailing: 24))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .moveDisabled(true)
                    }
                }
                .onMove { source, destination in
                    // Rows alternate card, joint, card…: count cards, not rows.
                    let from = IndexSet(source.compactMap { $0.isMultiple(of: 2) ? $0 / 2 : nil })
                    guard !from.isEmpty else { return }
                    withAnimation(.snappy) { workout.moveBlocks(fromOffsets: from, toOffset: (destination + 1) / 2) }
                }
                Text("Drag a card to move it. Tap a link to superset two cards: one set of each per round, resting after the round. Tap it again to split them.")
                    .font(.footnote).foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 12, leading: 20, bottom: 12, trailing: 20))
                    .moveDisabled(true)
            }
            .listStyle(.plain)
            .environment(\.editMode, .constant(.active))
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Order")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    @ViewBuilder
    private func card(_ block: [TemplateExercise], template: TemplateData?) -> some View {
        if block.count == 1 {
            liftRow(block[0], mark: nil, template: template)
                .padding(.vertical, Space.l)
                .accessibilityElement(children: .combine)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                let letter = template.flatMap { SupersetMark.of(block[0].id, in: $0) }.map { String($0.prefix(1)) } ?? "A"
                Text("Superset \(letter)").font(.caption.weight(.semibold)).foregroundStyle(.tint)
                    .padding(.top, Space.m).padding(.bottom, Space.s)
                ForEach(Array(block.enumerated()), id: \.element.id) { i, ex in
                    if i > 0 { split(before: ex, after: block[i - 1]) }
                    liftRow(ex, mark: "\(letter)\(i + 1)", template: template)
                }
            }
            .padding(.bottom, Space.m)
        }
    }

    private func liftRow(_ ex: TemplateExercise, mark: String?, template: TemplateData?) -> some View {
        HStack(spacing: Space.m) {
            if let mark {
                Text(mark)
                    .font(.figure(.subheadline, weight: .bold))
                    .foregroundStyle(model.accent.onAccent)
                    // The rail between the badges keeps them one size.
                    .dynamicTypeSize(...DynamicTypeSize.xLarge)
                    .frame(width: 34, height: 26)
                    .background(.tint, in: .rect(cornerRadius: Radius.chip, style: .continuous))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(ex.name).font(.body.weight(.medium))
                Text(Format.count(ex.sets.count, "set")).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    /// Inside a superset: the rail between two badges, with the link on it.
    private func split(before ex: TemplateExercise, after previous: TemplateExercise) -> some View {
        Button { withAnimation(.snappy) { model.workout.splitSuperset(before: ex) } } label: {
            ZStack {
                Rectangle().fill(.tint).frame(width: 3)
                Image(systemName: "link")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(model.accent.onAccent)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(.tint))
            }
            .frame(width: 34, height: 34)
            .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("Split \(previous.name) and \(ex.name)")
    }

    /// Between two cards: a dashed link that joins them into one superset.
    private func joint(above: [TemplateExercise], below: [TemplateExercise]) -> some View {
        Button {
            withAnimation(.snappy) { model.workout.supersetWithNext(above[above.count - 1]) }
        } label: {
            HStack(spacing: Space.m) {
                Image(systemName: "link")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Color(.secondaryLabel))
                    .frame(width: 24, height: 24)
                    .background(Circle().strokeBorder(Color(.tertiaryLabel), style: StrokeStyle(lineWidth: 1.5, dash: [3, 2.5])))
                    .frame(width: 34)
                // A colour, not `.secondary`: that dims the button's accent instead.
                Text("Superset").font(.caption.weight(.medium)).foregroundStyle(Color(.secondaryLabel))
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("Superset \(above[above.count - 1].name) with \(below[0].name)")
    }
}
