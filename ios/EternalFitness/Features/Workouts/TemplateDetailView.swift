import SwiftUI

struct TemplateDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let templateId: String
    let openWorkout: () -> Void

    @State private var editing = false
    @State private var confirmingDelete = false
    @State private var starting = false
    @State private var startError: String?
    @State private var lastTime: [String: LastPerformance] = [:]

    private var template: WorkoutTemplate? { model.templates.first { $0.id == templateId } }

    var body: some View {
        Group {
            if let template {
                content(template)
            } else {
                ContentUnavailableView("Workout not found", systemImage: "dumbbell")
            }
        }
        .background(Theme.background)
        .task { await loadLastTime() }
    }

    private func content(_ t: WorkoutTemplate) -> some View {
        List {
            // A header, not a clear row, so the card's rounded clip can't shave text.
            Section {
            } header: {
                VStack(alignment: .leading, spacing: 12) {
                    if let d = t.description, !d.isEmpty { Text(d).foregroundStyle(.secondary) }
                    HStack {
                        Figure(value: "\(t.exerciseCount)", label: t.exerciseCount == 1 ? "exercise" : "exercises")
                        Figure(value: "\(t.setCount)", label: t.setCount == 1 ? "set" : "sets")
                        Figure(value: "~\(Int(t.estimatedDuration))", label: "minutes")
                    }
                    if let r = Recovery.readiness(of: t, library: Dictionary(model.library.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a }), recovery: model.recovery), !r.tired.isEmpty {
                        Label("\(r.tired.map(\.label).formatted(.list(type: .and))) still recovering", systemImage: "thermometer.high")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .textCase(nil)
                .font(.body)
                .foregroundStyle(Color(.label))
                .padding(.bottom, 4)
            }

            ForEach(t.exercises) { ex in
                Section {
                    ForEach(Array(ex.sets.enumerated()), id: \.element.id) { i, set in
                        HStack {
                            Text("Set \(i + 1)").foregroundStyle(.secondary)
                            if set.type != "standard" && set.type != "working" {
                                Text(set.type.capitalized).font(.caption.weight(.semibold))
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(.quaternary, in: .capsule)
                            }
                            Spacer()
                            Text(setTarget(set, cardio: model.exercise(ex.exerciseKey)?.isCardio ?? false))
                                .monospacedDigit()
                        }
                    }
                } header: {
                    NavigationLink(value: ExerciseRoute(key: ex.exerciseKey)) {
                        HStack {
                            Text(ex.name).font(.headline).foregroundStyle(.primary).textCase(nil)
                            Spacer()
                            Image(systemName: "chart.line.uptrend.xyaxis").font(.caption)
                        }
                    }
                } footer: {
                    if let last = lastTime[ex.exerciseKey] ?? lastTime[ex.name], let best = last.bestWeight, best > 0 {
                        Text("Last time \(lastWhen(last.performedAt)): best \(Format.weight(best, metric: model.useMetric))")
                    }
                }
                .listRowBackground(Theme.card)
            }
        }
        .scrollContentBackground(.hidden)
        .navigationTitle(t.name)
        .navigationDestination(for: ExerciseRoute.self) { ExerciseDetailView(exerciseKey: $0.key) }
        .safeAreaInset(edge: .bottom) {
            if model.workout.active == nil {
                Button {
                    Task { await start(t) }
                } label: {
                    Text(starting ? "Starting…" : "Start workout").frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .foregroundStyle(model.accent.onAccent)
                .controlSize(.large)
                .disabled(starting)
                .padding()
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { editing = true } label: { Label("Edit", systemImage: "pencil") }
                    Button { Task { await model.toggleFavorite(t) } } label: {
                        Label(t.favorite ? "Unfavorite" : "Favorite", systemImage: t.favorite ? "star.slash" : "star")
                    }
                    Divider()
                    Button(role: .destructive) { confirmingDelete = true } label: { Label("Delete", systemImage: "trash") }
                } label: { Image(systemName: "ellipsis") }
                .accessibilityLabel("More")
            }
        }
        .sheet(isPresented: $editing) { TemplateEditor(template: t) }
        .confirmationDialog("Delete \(t.name)?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete workout", role: .destructive) { Task { await delete(t) } }
        } message: {
            Text("Workouts you've already done with it stay in your history.")
        }
        .alert("Couldn't start", isPresented: Binding(get: { startError != nil }, set: { if !$0 { startError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(startError ?? "") }
    }

    private func setTarget(_ set: TemplateSet, cardio: Bool) -> String {
        if cardio || (set.targetReps == nil && set.targetDuration != nil) {
            var parts: [String] = []
            if let d = set.targetDuration { parts.append(Format.duration(seconds: d)) }
            if let m = set.targetDistance { parts.append(Format.distance(meters: m, metric: model.useMetric)) }
            return parts.isEmpty ? "—" : parts.joined(separator: " · ")
        }
        let reps = set.targetReps?.label ?? "—"
        if let w = set.targetWeight, w > 0 { return "\(Format.weight(w, metric: model.useMetric)) × \(reps)" }
        return reps == "1" ? "1 rep" : "\(reps) reps"
    }

    /// "today" and "yesterday" sit mid-sentence; a weekday or a date keeps its capital.
    private func lastWhen(_ date: Date?) -> String {
        let r = Format.relative(date)
        return r == "Today" || r == "Yesterday" ? r.lowercased() : "on " + r
    }

    private func start(_ t: WorkoutTemplate) async {
        starting = true
        defer { starting = false }
        do {
            try await model.workout.start(t)
            openWorkout()
        } catch {
            startError = error.localizedDescription
        }
    }

    private func delete(_ t: WorkoutTemplate) async {
        dismiss()
        model.templates.removeAll { $0.id == t.id }
        try? await model.api.sendIgnoringResult("DELETE", "api/template/\(t.id)")
        await model.loadTemplates()
    }

    private func loadLastTime() async {
        guard let t = template else { return }
        let keys = Array(Set(t.exercises.map(\.exerciseKey))).sorted().joined(separator: ",")
        if let payload: LastPerformancePayload = try? await model.api.get("api/exercise/last-performance", query: ["keys": keys]) {
            lastTime = payload.performances
        }
    }
}

struct ExerciseRoute: Hashable { let key: String }
