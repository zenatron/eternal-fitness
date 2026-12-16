import SwiftUI

/// A workout the app built, before it's yours. Everything can be changed in
/// place: drop a lift, shuffle one for another that works the same muscle,
/// or change the length and level and the whole plan rebuilds. Then start it
/// as it is, or keep it as a saved workout.
struct PlanView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let openWorkout: () -> Void

    @State private var plan: Plan
    @State private var understood: [PlanParser.Understood]
    /// Built from a request, so it can rebuild; a starter is a fixed list.
    private let rebuildable: Bool
    @State private var name: String
    @State private var busy = false
    @State private var problem: String?
    @State private var editing = false
    @State private var saved = false
    @State private var swaps = 0

    init(plan: Plan, understood: [PlanParser.Understood] = [], rebuildable: Bool = true, openWorkout: @escaping () -> Void) {
        _plan = State(initialValue: plan)
        _understood = State(initialValue: understood)
        _name = State(initialValue: plan.name)
        self.rebuildable = rebuildable
        self.openWorkout = openWorkout
    }

    var body: some View {
        List {
            Section {
                header
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 8, trailing: 0))

            Section {
                ForEach(Array(plan.items.enumerated()), id: \.element.id) { i, item in
                    row(item, number: i + 1)
                }
                .onDelete { plan.items.remove(atOffsets: $0) }
                .onMove { plan.items.move(fromOffsets: $0, toOffset: $1) }
            } header: {
                Text("\(Format.count(plan.items.count, "exercise")) · about \(plan.minutes) min")
            } footer: {
                if plan.items.isEmpty {
                    Text("Nothing here fits. Try fewer limits, or another gym.")
                } else if let gym = model.gyms.current, plan.request.equipment == nil {
                    Text("Picked from what \(gym.name) has. Shuffle swaps a lift for another that works the same muscle.")
                } else {
                    Text("Shuffle swaps a lift for another that works the same muscle.")
                }
            }
        }
        .listSectionSpacing(12)
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) { actions }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { editing = true } label: { Label("Edit sets and weights", systemImage: "slider.horizontal.3") }
                    Button { Task { await save() } } label: { Label("Save to my workouts", systemImage: "tray.and.arrow.down") }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .accessibilityLabel("More")
            }
        }
        .sheet(isPresented: $editing) {
            TemplateEditor(template: nil, seed: (name, plan.request.level.label.lowercased(), plan.drafts()), onSaved: { dismiss() })
        }
        .alert("Couldn't do that", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(problem ?? "") }
        .sensoryFeedback(.selection, trigger: swaps)
        .sensoryFeedback(.success, trigger: saved)
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                TextField("Name", text: $name)
                    .font(.largeTitle.weight(.bold))
                    .submitLabel(.done)
                // A generated "40 min · beginner" line only repeats the pills.
                if !(rebuildable && plan.subtitle.contains(" min · ")) {
                    Text(plan.subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if !understood.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Understood").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    ScrollView(.horizontal) {
                        HStack(spacing: 6) {
                            ForEach(understood) { u in
                                FilterChip(title: u.label, symbol: "xmark", on: true, trailingSymbol: true) {
                                    withAnimation(.snappy) {
                                        understood.removeAll { $0 == u }
                                        rebuild(PlanParser.remove(u, from: plan.request))
                                    }
                                }
                                .accessibilityLabel("\(u.label). Remove")
                            }
                        }
                        .padding(.horizontal, 20)
                    }
                    .scrollIndicators(.hidden)
                    .scrollClipDisabled()
                    .padding(.horizontal, -20)
                }
            }

            if rebuildable {
                Wrap(spacing: 8) {
                    Menu {
                        Picker("Length", selection: Binding(get: { plan.request.minutes }, set: { m in var r = plan.request; r.minutes = m; rebuild(r) })) {
                            ForEach([20, 30, 45, 60, 75, 90], id: \.self) { Text("\($0) min").tag($0) }
                        }
                    } label: { menuLabel("\(plan.request.minutes) min", "clock") }
                    Menu {
                        Picker("Level", selection: Binding(get: { plan.request.level }, set: { l in
                            var r = plan.request; r.level = l
                            UserDefaults.standard.set(String(l.rawValue), forKey: "planLevel")
                            rebuild(r)
                        })) {
                            ForEach(ExerciseTraits.Level.allCases, id: \.self) { Text($0.label).tag($0) }
                        }
                    } label: { menuLabel(plan.request.level.label, "chart.bar") }
                    Menu {
                        Picker("Goal", selection: Binding(get: { plan.request.goal }, set: { g in var r = plan.request; r.goal = g; rebuild(r) })) {
                            Text("Strength · heavy, fewer reps").tag(PlanRequest.Goal.strength)
                            Text("Muscle · moderate reps").tag(PlanRequest.Goal.muscle)
                            Text("Endurance · light, more reps").tag(PlanRequest.Goal.endurance)
                        }
                    } label: { menuLabel(plan.request.goal.label, "target") }
                }
            }

            if !load.isEmpty {
                MuscleStrip(load: load, recovery: model.recovery)
                    .padding(.top, 2)
            }
        }
        // The row runs edge to edge so the pill rails can scroll off the
        // screen's edge instead of being cut at the margin.
        .padding(.horizontal, 20)
    }

    private func menuLabel(_ title: String, _ symbol: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).font(.caption.weight(.semibold))
            Text(title).font(.subheadline.weight(.medium))
            Image(systemName: "chevron.down").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, 12)
        .frame(minHeight: 36)
        .foregroundStyle(Color(.label))
        .background(Theme.card, in: .capsule)
        .overlay { Capsule().strokeBorder(Theme.hairline, lineWidth: 1) }
    }

    private var load: [BodyRegion: Double] {
        var load: [BodyRegion: Double] = [:]
        for item in plan.items where item.minutes == nil {
            for (k, w) in item.exercise.regions {
                if let r = BodyRegion(rawValue: k) { load[r, default: 0] += w * Double(item.sets) }
            }
        }
        return load
    }

    // MARK: Rows

    private func row(_ item: Plan.Item, number: Int) -> some View {
        HStack(alignment: .center, spacing: 14) {
            Text("\(number)")
                .font(.figure(.title2))
                .foregroundStyle(.tertiary)
                .monospacedDigit()
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.exercise.name).font(.body.weight(.semibold))
                    .contentTransition(.opacity)
                Text(prescription(item))
                    .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                Text((item.exercise.muscles.prefix(2) + item.exercise.equipment.prefix(1)).joined(separator: " · "))
                    .font(.caption).foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if item.minutes == nil {
                Button {
                    shuffle(item)
                } label: {
                    Image(systemName: "shuffle")
                        .font(.body.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Swap \(item.exercise.name) for another lift")
            }
        }
        .padding(.vertical, 2)
        .listRowBackground(Theme.card)
    }

    private func prescription(_ item: Plan.Item) -> String {
        if let m = item.minutes { return "\(m) min" }
        var parts = ["\(item.sets) × \(item.reps.label)"]
        if let w = item.weight { parts.append(Format.weight(w, metric: model.useMetric)) }
        parts.append("rest \(Format.clock(seconds: Int(item.rest)))")
        return parts.joined(separator: " · ")
    }

    // MARK: Actions

    private var actions: some View {
        HStack(spacing: 10) {
            Button {
                Task { await save() }
            } label: {
                Label(saved ? "Saved" : "Save", systemImage: saved ? "checkmark" : "tray.and.arrow.down")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .disabled(busy || saved || plan.items.isEmpty)
            .frame(maxWidth: 130)

            Button {
                Task { await start() }
            } label: {
                Label("Start workout", systemImage: "play.fill")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .disabled(busy || plan.items.isEmpty || model.workout.active != nil)
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 6)
        .background(alignment: .top) {
            Rectangle().fill(Theme.background).ignoresSafeArea()
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.3)], startPoint: .top, endPoint: .bottom))
                .padding(.top, -20)
        }
    }

    private func rebuild(_ request: PlanRequest) {
        var next = model.builder.build(request)
        // A name the person typed survives; a generated one follows the muscles.
        let typed = name != plan.name
        // A generated subtitle follows the new plan; a suggestion's reason stays.
        if !(plan.subtitle.hasPrefix("“") || plan.subtitle.contains(" min · ")) { next.subtitle = plan.subtitle }
        withAnimation(.snappy) {
            plan = next
            if !typed { name = next.name }
        }
    }

    private func shuffle(_ item: Plan.Item) {
        guard let i = plan.items.firstIndex(where: { $0.id == item.id }),
              let next = model.builder.swap(item, in: plan) else { return }
        withAnimation(.snappy) { plan.items[i] = next }
        swaps += 1
    }

    private func start() async {
        busy = true
        defer { busy = false }
        var data = plan.templateData()
        data.metadata.name = name
        do {
            try await model.workout.startPlan(name: name, data: data)
            dismiss()
            openWorkout()
        } catch {
            problem = error.localizedDescription
        }
    }

    private func save() async {
        busy = true
        defer { busy = false }
        let body = TemplateDraft.payload(name: name.isEmpty ? plan.name : name, description: nil, favorite: false,
                                         workoutType: "strength", difficulty: plan.request.level.label.lowercased(),
                                         tags: [], exercises: plan.drafts())
        do {
            try await model.api.sendIgnoringResult("POST", "api/template/create", body: body)
            await model.loadTemplates()
            saved = true
        } catch {
            problem = error.localizedDescription
        }
    }
}

/// Pick muscles on the body, or a split by name, then build.
struct MusclePlanView: View {
    @Environment(AppModel.self) private var model
    let openWorkout: () -> Void
    @State private var muscles: [BodyRegion] = []
    @State private var minutes = 45
    @State private var plan: Plan?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Tap the muscles you want to work. They light up the way they will after.")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                MuscleMap(selection: $muscles)
                    .frame(height: 300)
                    .padding(.vertical, 6)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Or a classic split").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            ForEach([WorkoutBuilder.Split.push, .pull, .legs, .upper, .lower, .fullBody, .arms, .core], id: \.self) { split in
                                let on = Set(muscles) == Set(split.regions)
                                FilterChip(title: split.name, symbol: on ? "checkmark" : "plus", on: on) {
                                    withAnimation(.snappy) { muscles = on ? [] : split.regions }
                                }
                            }
                        }
                        .padding(.horizontal, 20)
                    }
                    .scrollIndicators(.hidden)
                    .scrollClipDisabled()
                    .padding(.horizontal, -20)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Time you have").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    Picker("Time", selection: $minutes) {
                        ForEach([20, 30, 45, 60, 90], id: \.self) { Text("\($0) min").tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .background(Theme.background)
        .navigationTitle(muscles.isEmpty ? "Pick muscles" : WorkoutBuilder.name(for: muscles))
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            Button {
                plan = model.builder.build(PlanRequest(regions: muscles, minutes: minutes, level: model.planLevel))
            } label: {
                Text(muscles.isEmpty ? "Pick at least one muscle" : "Build workout")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .disabled(muscles.isEmpty)
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
        }
        .navigationDestination(item: $plan) { plan in
            PlanView(plan: plan, openWorkout: openWorkout)
        }
        .sensoryFeedback(.selection, trigger: muscles)
    }
}

/// Lays its children in rows, moving to a new row when one won't fit, so a
/// short set of options stays fully visible at any text size.
struct Wrap: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews)
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews) {
            var x = bounds.minX
            for i in row.items {
                let size = subviews[i].sizeThatFits(.unspecified)
                subviews[i].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var items: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, _ subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        for i in subviews.indices {
            let size = subviews[i].sizeThatFits(.unspecified)
            let extra = rows[rows.count - 1].items.isEmpty ? size.width : size.width + spacing
            if rows[rows.count - 1].width + extra > width, !rows[rows.count - 1].items.isEmpty {
                rows.append(Row())
            }
            let added = rows[rows.count - 1].items.isEmpty ? size.width : size.width + spacing
            rows[rows.count - 1].items.append(i)
            rows[rows.count - 1].width += added
            rows[rows.count - 1].height = max(rows[rows.count - 1].height, size.height)
        }
        return rows.filter { !$0.items.isEmpty }
    }
}
