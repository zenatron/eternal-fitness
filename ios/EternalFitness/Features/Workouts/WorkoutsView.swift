import SwiftUI

/// Three ways to a workout on one screen, for three kinds of people: say what
/// you want in a sentence, take what today's recovery suggests, or pick one
/// you've saved. Someone with nothing saved yet sees the starter workouts
/// first; once they have their own, those lead and the starters move down.
struct WorkoutsView: View {
    @Environment(AppModel.self) private var model
    let openWorkout: () -> Void

    @State private var query = ""
    @State private var editing: EditorTarget?
    @State private var deleting: WorkoutTemplate?
    @State private var loaded = false
    @Namespace private var zoom
    @State private var startError: String?

    @State private var ask = ""
    @FocusState private var asking: Bool
    @State private var planSheet: PlanSheet?
    @State private var pickingMuscles = false
    @State private var managingGyms = false
    @State private var today: [(plan: Plan, readiness: Double)] = []
    @State private var starters: [(starter: Starter, plan: Plan, swapped: Int)] = []

    enum EditorTarget: Identifiable {
        case new, edit(WorkoutTemplate)
        var id: String { if case .edit(let t) = self { t.id } else { "new" } }
    }

    struct PlanSheet: Identifiable {
        let id = UUID()
        let plan: Plan
        var understood: [PlanParser.Understood] = []
        var rebuildable = true
    }

    private var filtered: [WorkoutTemplate] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return model.templates }
        return model.templates.filter { t in
            t.name.lowercased().contains(q) || t.exercises.contains { $0.name.lowercased().contains(q) }
        }
    }

    /// What the suggestions and starters depend on; they rebuild when it changes.
    private var inputs: [String] {
        [String(model.library.count), String(model.templates.count), model.gyms.current?.id.uuidString ?? "",
         model.gyms.available.map { $0.map(\.rawValue).sorted().joined() } ?? "all",
         String(model.gyms.favoriteExercises.count), String(model.planLevel.rawValue),
         model.recovery.values.map { String(Int($0.freshness * 20)) }.sorted().joined()]
    }

    var body: some View {
        NavigationStack {
            List {
                let searching = !query.trimmingCharacters(in: .whitespaces).isEmpty
                if !searching {
                    Section { composer }
                        .listRowBackground(Theme.card)
                    if model.templates.isEmpty && loaded { startersSection }
                    if !today.isEmpty { todaySection }
                }
                let favorites = filtered.filter(\.favorite)
                let rest = filtered.filter { !$0.favorite }
                if !favorites.isEmpty {
                    Section { ForEach(favorites) { row($0) } } header: { Text("Favorites").listHeader() }
                }
                if !rest.isEmpty {
                    Section { ForEach(rest) { row($0) } } header: { Text(favorites.isEmpty ? "Your workouts" : "All workouts").listHeader() }
                }
                if !searching && !model.templates.isEmpty { startersSection }
            }
            .overlay {
                if !query.isEmpty && filtered.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
            }
            .listSectionSpacing(18)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.immediately)
            .background(Theme.background)
            .navigationTitle("Workouts")
            .searchable(text: $query, prompt: "Your workouts or exercises")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { gymMenu }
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
            .refreshable { await model.loadTemplates(); await model.loadRecovery() }
            .task {
                await model.loadTemplates()
                if model.library.isEmpty { await model.loadLibrary() }
                loaded = true
                if model.gyms.gyms.contains(where: \.isPinned), let here = await GymLocator.shared.locate(askingPermission: false) {
                    model.gyms.arrive(at: here)
                }
            }
            .task(id: inputs) { rebuildSuggestions() }
            .sheet(item: $editing) { target in
                switch target {
                case .new: TemplateEditor(template: nil)
                case .edit(let t): TemplateEditor(template: t)
                }
            }
            .sheet(item: $planSheet) { sheet in
                NavigationStack {
                    PlanView(plan: sheet.plan, understood: sheet.understood, rebuildable: sheet.rebuildable, openWorkout: openWorkout)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) { Button("Close") { planSheet = nil } }
                        }
                }
                .presentationBackground(Theme.background)
            }
            .sheet(isPresented: $pickingMuscles) {
                NavigationStack {
                    MusclePlanView(openWorkout: { pickingMuscles = false; openWorkout() })
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) { Button("Close") { pickingMuscles = false } }
                        }
                }
                .presentationBackground(Theme.background)
            }
            .sheet(isPresented: $managingGyms) { GymsView() }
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

    // MARK: Gym

    private var gymMenu: some View {
        Menu {
            if !model.gyms.gyms.isEmpty {
                Picker("Gym", selection: Binding(get: { model.gyms.current?.id }, set: { id in
                    model.gyms.select(model.gyms.gyms.first { $0.id == id })
                })) {
                    ForEach(model.gyms.gyms) { g in
                        Label(g.name, systemImage: g.isPinned ? "mappin.circle" : "building.2").tag(Optional(g.id))
                    }
                }
            }
            Button { managingGyms = true } label: {
                Label(model.gyms.gyms.isEmpty ? "Set up your gym" : "Edit gyms", systemImage: "slider.horizontal.3")
            }
        } label: {
            HStack(spacing: Space.xs) {
                Image(systemName: model.gyms.pickedByLocation ? "location.fill" : "mappin.and.ellipse")
                    .font(.caption.weight(.semibold))
                Text(model.gyms.current?.name ?? "Set up your gym")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Image(systemName: "chevron.down").font(.caption2.weight(.bold))
            }
            .padding(.horizontal, Space.s)
            .fixedSize()
        }
        .accessibilityLabel("Gym: \(model.gyms.current?.name ?? "any gym")")
    }

    // MARK: Composer

    private static let examples = [
        "30 min chest and triceps, dumbbells only",
        "Legs, I'm a beginner, bad knees",
        "Quick full body with a cardio finisher",
    ]

    private var composer: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(alignment: .bottom, spacing: Space.m) {
                TextField("What do you feel like training?", text: $ask, axis: .vertical)
                    .font(.title3.weight(.medium))
                    .lineLimit(1...4)
                    .focused($asking)
                    .submitLabel(.go)
                    .onSubmit(build)
                    .onChange(of: ask) { _, new in
                        // Return in a vertical field arrives as a newline: treat it as Go.
                        if new.contains("\n") { ask = new.replacingOccurrences(of: "\n", with: ""); build() }
                    }
                if !ask.trimmingCharacters(in: .whitespaces).isEmpty {
                    Button(action: build) {
                        Image(systemName: "arrow.up")
                            .font(.body.weight(.bold))
                            .frame(width: 34, height: 34)
                            .foregroundStyle(model.accent.onAccent)
                            .background(.tint, in: .circle)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Build workout")
                    .transition(.scale.combined(with: .opacity))
                }
            }
            .animation(.snappy, value: ask.isEmpty)

            if asking && ask.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Self.examples, id: \.self) { example in
                        Button {
                            ask = example
                            build()
                        } label: {
                            HStack(spacing: Space.s) {
                                Image(systemName: "text.quote").font(.caption).foregroundStyle(.tertiary)
                                Text(example).font(.subheadline).foregroundStyle(.secondary)
                                Spacer(minLength: 0)
                            }
                            .frame(minHeight: 36)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .transition(.opacity)
            } else {
                HStack(spacing: Space.s) {
                    composerButton("Pick muscles", symbol: "figure.arms.open") { pickingMuscles = true }
                    composerButton("From scratch", symbol: "square.and.pencil") { editing = .new }
                }
                .transition(.opacity)
            }
        }
        .padding(.vertical, Space.s)
        .animation(.snappy, value: asking)
    }

    private func composerButton(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Space.s) {
                Image(systemName: symbol).foregroundStyle(.tint)
                Text(title)
            }
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(Theme.cardRaised, in: .rect(cornerRadius: Radius.control, style: .continuous))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func build() {
        let text = ask.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let (request, understood) = PlanParser.parse(text, base: PlanRequest(level: model.planLevel))
        let plan = model.builder.build(request)
        asking = false
        planSheet = PlanSheet(plan: plan, understood: understood)
    }

    // MARK: Today

    private var todaySection: some View {
        Section {
            ForEach(today, id: \.plan.id) { item in
                Button { planSheet = PlanSheet(plan: item.plan) } label: {
                    PlanRow(plan: item.plan, recovery: model.recovery, readiness: item.readiness)
                }
                .buttonStyle(.plain)
                .listRowBackground(Theme.card)
            }
        } header: {
            Text("Built for today").listHeader()
        } footer: {
            Text("From what's recovered and what \(model.gyms.current?.name ?? "your gym") has.")
        }
    }

    // MARK: Starters

    private var startersSection: some View {
        Section {
            ForEach(starters, id: \.starter.id) { s in
                Button { planSheet = PlanSheet(plan: s.plan, rebuildable: false) } label: {
                    StarterRow(starter: s.starter, plan: s.plan, swapped: s.swapped)
                }
                .buttonStyle(.plain)
                .listRowBackground(Theme.card)
            }
        } header: {
            Text(model.templates.isEmpty ? "Start here" : "Starter workouts").listHeader()
        } footer: {
            if model.templates.isEmpty {
                Text("Short, proven sessions with lifts that are easy to learn. Start one as it is, or save it and make it yours.")
            }
        }
    }

    private func rebuildSuggestions() {
        guard !model.library.isEmpty else { return }
        let builder = model.builder
        today = model.recovery.isEmpty ? [] : builder.suggestions(level: model.planLevel)
        starters = Starter.all.map { s in
            let built = s.plan(using: builder)
            return (s, built.plan, built.swapped)
        }
        // Lifts the gym can't do much of drop to the end; nothing is hidden.
        .sorted { a, b in
            let fa = a.swapped * 2 + (a.plan.items.count < 4 ? 10 : 0), fb = b.swapped * 2 + (b.plan.items.count < 4 ? 10 : 0)
            return fa != fb ? fa < fb : (Starter.all.firstIndex(of: a.starter) ?? 0) < (Starter.all.firstIndex(of: b.starter) ?? 0)
        }
    }

    // MARK: Saved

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
        await model.deleteTemplate(t)
    }
}

/// A built suggestion: why it's on offer today, and how it lands on the body.
private struct PlanRow: View {
    let plan: Plan
    let recovery: [BodyRegion: RegionRecovery]
    let readiness: Double

    private var load: [BodyRegion: Double] {
        var load: [BodyRegion: Double] = [:]
        for item in plan.items {
            for (k, w) in item.exercise.regions { if let r = BodyRegion(rawValue: k) { load[r, default: 0] += w * Double(item.sets) } }
        }
        return load
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(plan.name).font(.title3.weight(.semibold))
                    Text("\(plan.subtitle) · \(Format.count(plan.items.count, "exercise")) · about \(plan.minutes) min")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 0) {
                    Text("\(Int((readiness * 100).rounded()))%").font(.figure(.title2)).monospacedDigit()
                    Text("ready").font(.caption2).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(Int((readiness * 100).rounded())) percent recovered")
            }
            MuscleStrip(load: load, recovery: recovery)
        }
        .padding(.vertical, Space.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
    }
}

private struct StarterRow: View {
    let starter: Starter
    let plan: Plan
    let swapped: Int

    var body: some View {
        HStack(alignment: .top, spacing: Space.l) {
            Image(systemName: starter.symbol)
                .font(.title3.weight(.semibold))
                .foregroundStyle(.tint)
                .frame(width: 44, height: 44)
                .background(.tint.opacity(0.12), in: .rect(cornerRadius: Radius.control, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(starter.name).font(.body.weight(.semibold))
                Text(starter.pitch).font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: Space.s) {
                    Text("\(plan.minutes) min · \(Format.count(plan.items.count, "lift"))")
                    if swapped > 0 {
                        Text("·")
                        Text("\(swapped) swapped for your gym").foregroundStyle(.tint)
                    }
                }
                .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                .padding(.top, 2)
            }
            Spacer(minLength: 0)
            RowChevron()
                .padding(.top, Space.l)
        }
        .padding(.vertical, Space.xs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
    }
}

struct TemplateRow: View {
    let template: WorkoutTemplate
    var load: [BodyRegion: Double] = [:]
    var recovery: [BodyRegion: RegionRecovery] = [:]
    var readiness: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    HStack(spacing: Space.s) {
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
        .padding(.vertical, Space.s)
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
        VStack(alignment: .leading, spacing: Space.xs) {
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
