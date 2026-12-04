import SwiftUI

struct WorkoutsView: View {
    @Environment(AppModel.self) private var model
    let openWorkout: () -> Void

    @State private var query = ""
    @State private var editing: EditorTarget?
    @State private var deleting: WorkoutTemplate?
    @State private var loaded = false
    @Namespace private var zoom
    @State private var startError: String?

    enum EditorTarget: Identifiable {
        case new, edit(WorkoutTemplate)
        var id: String { if case .edit(let t) = self { t.id } else { "new" } }
    }

    private var filtered: [WorkoutTemplate] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return model.templates }
        return model.templates.filter { t in
            t.name.lowercased().contains(q) || t.exercises.contains { $0.name.lowercased().contains(q) }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                let favorites = filtered.filter(\.favorite)
                let rest = filtered.filter { !$0.favorite }
                if !favorites.isEmpty {
                    Section("Favorites") { ForEach(favorites) { row($0) } }
                }
                if !rest.isEmpty {
                    Section(favorites.isEmpty ? "" : "All workouts") { ForEach(rest) { row($0) } }
                }
            }
            .overlay {
                if model.templates.isEmpty && loaded {
                    ContentUnavailableView {
                        Label("No workouts yet", systemImage: "dumbbell")
                    } description: {
                        Text("Build one from the exercise library, or just start lifting and save it afterwards.")
                    } actions: {
                        Button("New workout") { editing = .new }.buttonStyle(.borderedProminent)
                        Button("Start empty workout") { Task { await startEmpty() } }
                    }
                } else if !query.isEmpty && filtered.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Workouts")
            .searchable(text: $query, prompt: "Workouts or exercises")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { editing = .new } label: { Label("New workout", systemImage: "square.and.pencil") }
                        Button { Task { await startEmpty() } } label: {
                            Label("Start empty workout", systemImage: "bolt.fill")
                        }
                        .disabled(model.workout.active != nil)
                    } label: { Image(systemName: "plus") }
                    .accessibilityLabel("New")
                }
            }
            .navigationDestination(for: WorkoutTemplate.self) {
                TemplateDetailView(templateId: $0.id, openWorkout: openWorkout)
                    .navigationTransition(.zoom(sourceID: $0.id, in: zoom))
            }
            .refreshable { await model.loadTemplates() }
            .task { await model.loadTemplates(); loaded = true }
            .sheet(item: $editing) { target in
                switch target {
                case .new: TemplateEditor(template: nil)
                case .edit(let t): TemplateEditor(template: t)
                }
            }
            .alert("Couldn't start", isPresented: Binding(get: { startError != nil }, set: { if !$0 { startError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(startError ?? "") }
            .confirmationDialog("Delete \(deleting?.name ?? "")?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
                Button("Delete workout", role: .destructive) {
                    if let t = deleting { Task { await delete(t) } }
                }
            } message: {
                Text("Workouts you've already done with it stay in your history.")
            }
        }
    }

    private func row(_ t: WorkoutTemplate) -> some View {
        NavigationLink(value: t) {
            TemplateRow(template: t,
                        load: Recovery.load(of: t, library: model.libraryByKey),
                        recovery: model.recovery,
                        readiness: Recovery.readiness(of: t, library: model.libraryByKey, recovery: model.recovery)?.score)
        }
        .matchedTransitionSource(id: t.id, in: zoom)
        .listRowBackground(Theme.card)
        .swipeActions(edge: .leading) {
            Button { Task { await model.toggleFavorite(t) } } label: {
                Label(t.favorite ? "Unfavorite" : "Favorite", systemImage: t.favorite ? "star.slash" : "star")
            }
            .tint(Theme.award)
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) { deleting = t } label: { Label("Delete", systemImage: "trash") }
            Button { editing = .edit(t) } label: { Label("Edit", systemImage: "pencil") }
        }
        .contextMenu {
            Button { editing = .edit(t) } label: { Label("Edit", systemImage: "pencil") }
            Button { Task { await model.toggleFavorite(t) } } label: {
                Label(t.favorite ? "Unfavorite" : "Favorite", systemImage: t.favorite ? "star.slash" : "star")
            }
            Button(role: .destructive) { deleting = t } label: { Label("Delete", systemImage: "trash") }
        }
    }

    private func startEmpty() async {
        do {
            try await model.workout.startEmpty()
            openWorkout()
        } catch {
            startError = error.localizedDescription
        }
    }

    private func delete(_ t: WorkoutTemplate) async {
        model.templates.removeAll { $0.id == t.id }
        try? await model.api.sendIgnoringResult("DELETE", "api/template/\(t.id)")
        await model.loadTemplates()
    }
}

struct TemplateRow: View {
    let template: WorkoutTemplate
    var load: [BodyRegion: Double] = [:]
    var recovery: [BodyRegion: RegionRecovery] = [:]
    var readiness: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(template.name).font(.title3.weight(.semibold))
                        if template.favorite {
                            Image(systemName: "star.fill").font(.caption).foregroundStyle(Theme.award)
                                .accessibilityLabel("Favorite")
                        }
                    }
                    Text("\(Format.count(template.exerciseCount, "exercise")) · \(Format.count(template.setCount, "set")) · about \(Int(template.estimatedDuration)) min")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if let readiness {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text("\(Int((readiness * 100).rounded()))%")
                            .font(.figure(.title2)).monospacedDigit()
                        Text("ready").font(.caption2).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(Int((readiness * 100).rounded())) percent recovered")
                }
            }
            if !load.isEmpty { MuscleStrip(load: load, recovery: recovery) }
        }
        .padding(.vertical, 6)
    }
}

/// A workout's load split by muscle, each share drawn in that muscle's current heat.
/// A fully rested workout reads as cold metal; one that leans on sore muscles glows
/// exactly where it would hurt. Labels name the biggest shares so colour isn't the only signal.
struct MuscleStrip: View {
    let load: [BodyRegion: Double]
    let recovery: [BodyRegion: RegionRecovery]

    private var parts: [(region: BodyRegion, share: Double)] {
        let total = load.values.reduce(0, +)
        guard total > 0 else { return [] }
        return load.map { ($0.key, $0.value / total) }.filter { $0.1 >= 0.04 }.sorted { $0.1 > $1.1 }
    }

    var body: some View {
        let parts = parts
        VStack(alignment: .leading, spacing: 5) {
            GeometryReader { geo in
                let gap: CGFloat = 2
                let usable = geo.size.width - gap * CGFloat(max(parts.count - 1, 0))
                let shareSum = parts.reduce(0) { $0 + $1.share }
                HStack(spacing: gap) {
                    ForEach(parts, id: \.region) { part in
                        let heat = recovery[part.region]?.heat ?? 0
                        Capsule()
                            .fill(Forge.ramp(heat))
                            .shadow(color: Heat.color(heat).opacity(heat > 0.45 ? 0.7 : 0), radius: 4)
                            .frame(width: max(4, usable * part.share / shareSum))
                    }
                }
            }
            .frame(height: 6)
            Text(parts.prefix(3).map(\.region.label).joined(separator: " · "))
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .accessibilityElement()
        .accessibilityLabel("Works " + parts.prefix(4).map { r in
            let state = recovery[r.region].map { $0.freshness < 0.45 ? "still recovering" : $0.freshness < 0.9 ? "nearly recovered" : "rested" } ?? "rested"
            return "\(r.region.label.lowercased()), \(state)"
        }.joined(separator: "; "))
    }
}
