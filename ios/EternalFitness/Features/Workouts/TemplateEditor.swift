import SwiftUI

/// The editable shape of a workout, and how it is sent: the flat body
/// /api/template/create and PUT /api/template/[id] validate (the server
/// rebuilds the JSON template). Shared by the editor and by "save as a
/// workout" when an ad-hoc session finishes.
enum TemplateDraft {
    struct DraftSet: Identifiable, Hashable {
        var id = UUID()
        var reps = 10
        var weight: Double = 0
        var duration: Double = 300
        var distance: Double = 0
        var type = "standard"
    }

    struct DraftExercise: Identifiable, Hashable {
        var id = UUID()
        var key: String
        var name: String
        var subtitle: String = ""
        var cardio: Bool
        var perSide: Bool
        var rest: Double = 90
        var sets: [DraftSet]
        /// Shared with its superset partners, which are always adjacent.
        var supersetGroup: String?
    }

    struct SetBody: Encodable {
        let reps: Int
        let weight: Double?
        let duration: Double?
        let distance: Double?
        let type: String
        let restTime: Double
    }
    struct ExerciseBody: Encodable {
        let exerciseKey: String
        let sets: [SetBody]
        let restBetweenSets: Double
        let perSide: Bool
        let supersetGroup: String?
    }
    struct Payload: Encodable {
        let name: String
        let description: String?
        let favorite: Bool
        let workoutType: String
        let difficulty: String
        let tags: [String]
        let exercises: [ExerciseBody]
    }

    static func payload(name: String, description: String?, favorite: Bool, workoutType: String,
                        difficulty: String, tags: [String], exercises: [DraftExercise]) -> Payload {
        Payload(
            name: name.trimmingCharacters(in: .whitespaces),
            description: description?.isEmpty == false ? description : nil,
            favorite: favorite, workoutType: workoutType, difficulty: difficulty, tags: tags,
            exercises: exercises.map { ex in
                ExerciseBody(exerciseKey: ex.key, sets: ex.sets.map { s in
                    ex.cardio
                        ? SetBody(reps: 0, weight: nil, duration: max(1, s.duration), distance: s.distance > 0 ? s.distance : nil, type: s.type, restTime: ex.rest)
                        : SetBody(reps: s.reps, weight: s.weight, duration: nil, distance: nil, type: s.type, restTime: ex.rest)
                }, restBetweenSets: ex.rest, perSide: ex.perSide, supersetGroup: ex.supersetGroup)
            })
    }

    /// Keeps each superset to one adjacent run (the longest) and ends any left
    /// with a single lift, after a move or a removal.
    static func normaliseSupersets(_ exercises: inout [DraftExercise]) {
        let groups = Set(exercises.compactMap(\.supersetGroup))
        for group in groups {
            var best: Range<Int>?, start: Int?
            for i in 0...exercises.count {
                let member = i < exercises.count && exercises[i].supersetGroup == group
                if member, start == nil { start = i }
                if !member, let s = start {
                    if (best?.count ?? 0) < i - s { best = s..<i }
                    start = nil
                }
            }
            for i in exercises.indices where exercises[i].supersetGroup == group {
                if !(best?.contains(i) ?? false) || (best?.count ?? 0) < 2 { exercises[i].supersetGroup = nil }
            }
        }
    }

    /// "A1", "A2", "B1": the superset's letter and the lift's place in it.
    static func mark(at index: Int, in exercises: [DraftExercise]) -> String? {
        guard let group = exercises[index].supersetGroup else { return nil }
        var letter = -1, last: String?
        for i in 0...index {
            let g = exercises[i].supersetGroup
            if let g, g != last { letter += 1 }
            last = g
        }
        let position = exercises[...index].reversed().prefix { $0.supersetGroup == group }.count
        return "\(String(UnicodeScalar(UInt8(65 + max(0, letter) % 26))))\(position)"
    }

    static let kinds: [(tag: String, name: String, mark: String)] = [
        ("standard", "Working", ""), ("warmup", "Warm-up", "W"), ("dropset", "Drop set", "D"), ("amrap", "As many as possible", "A"),
    ]

    static let restChoices: [Double] = [0, 30, 45, 60, 75, 90, 120, 150, 180, 240, 300]
}

/// Create or edit a workout. Laid out like a training log: a card per
/// exercise with a set grid you type straight into.
struct TemplateEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let template: WorkoutTemplate?

    typealias DraftSet = TemplateDraft.DraftSet
    typealias DraftExercise = TemplateDraft.DraftExercise

    @State private var name = ""
    @State private var description = ""
    @State private var workoutType = "strength"
    @State private var difficulty = "intermediate"
    @State private var exercises: [DraftExercise] = []
    @State private var picking = false
    @State private var saving = false
    @State private var error: String?
    @State private var confirmDiscard = false
    @State private var initial: String = ""
    @State private var setsAdded = 0
    @FocusState private var focus: Bool

    private static let types = ["strength", "cardio", "hybrid", "flexibility", "sports"]
    private static let difficulties = ["beginner", "intermediate", "advanced"]

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        TextField("Workout name", text: $name)
                            .font(.title2.weight(.bold))
                            .submitLabel(.done)
                        TextField("Notes for future you (optional)", text: $description, axis: .vertical)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1...4)
                        HStack(spacing: 8) {
                            chipMenu(workoutType.capitalized, selection: $workoutType, options: Self.types)
                            chipMenu(difficulty.capitalized, selection: $difficulty, options: Self.difficulties)
                        }
                        if !exercises.isEmpty {
                            Text(summary).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                    .padding(.vertical, 6)
                    .listRowBackground(Theme.card)
                }

                ForEach($exercises) { $ex in
                    exerciseSection($ex)
                }

                Section {
                    Button { picking = true } label: {
                        Label(exercises.isEmpty ? "Add your first exercise" : "Add exercise", systemImage: "plus.circle.fill")
                            .font(.body.weight(.semibold))
                    }
                    .listRowBackground(Theme.card)
                } footer: {
                    if let error { Text(error).foregroundStyle(Theme.danger) }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .listSectionSpacing(16)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(template == nil ? "New workout" : "Edit workout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if fingerprint != initial { confirmDiscard = true } else { dismiss() } }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "Saving…" : "Save") { Task { await save() } }
                        .fontWeight(.semibold)
                        .disabled(!canSave || saving)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { focus = false }
                }
            }
            .sensoryFeedback(.increase, trigger: setsAdded)
            .interactiveDismissDisabled(fingerprint != initial)
            .confirmationDialog("Discard changes?", isPresented: $confirmDiscard) {
                Button("Discard changes", role: .destructive) { dismiss() }
                Button("Keep editing", role: .cancel) {}
            }
            .sheet(isPresented: $picking) {
                ExercisePicker { lib in
                    withAnimation(.snappy) {
                        exercises.append(DraftExercise(
                            key: lib.key, name: lib.name,
                            subtitle: (lib.muscles.prefix(2) + lib.equipment.prefix(1)).joined(separator: " · "),
                            cardio: lib.isCardio, perSide: lib.perSide, rest: lib.isCardio ? 0 : 90,
                            sets: lib.isCardio ? [DraftSet(reps: 0)] : (0..<3).map { _ in DraftSet() }))
                    }
                }
            }
            .onAppear(perform: populate)
        }
    }

    // MARK: Exercise card

    @ViewBuilder
    private func exerciseSection(_ ex: Binding<DraftExercise>) -> some View {
        let item = ex.wrappedValue
        Section {
            // Column labels sit inside the card so they line up with the cells below.
            HStack(spacing: 10) {
                Text("SET").frame(width: 34)
                Text(item.cardio ? "TIME (MIN)" : "WEIGHT (\(Format.unit(model.useMetric).uppercased()))").frame(maxWidth: .infinity)
                Text(item.cardio ? "DISTANCE (\(model.useMetric ? "KM" : "MI"))" : "REPS").frame(maxWidth: .infinity)
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
            .listRowBackground(Theme.card)
            .listRowSeparator(.hidden)
            .listRowInsets(.init(top: 4, leading: 16, bottom: 0, trailing: 16))

            ForEach(Array(ex.sets.enumerated()), id: \.element.id) { index, $set in
                SetGridRow(set: $set, number: workingNumber(item.sets, index), cardio: item.cardio,
                           metric: model.useMetric, focus: $focus)
                    .listRowBackground(Theme.card)
                    .listRowSeparator(.hidden)
                    .listRowInsets(.init(top: 3, leading: 16, bottom: 3, trailing: 16))
            }
            .onDelete { offsets in
                ex.wrappedValue.sets.remove(atOffsets: offsets)
                if ex.wrappedValue.sets.isEmpty { ex.wrappedValue.sets = [DraftSet()] }
            }

            HStack {
                Button {
                    var next = item.sets.last ?? DraftSet()
                    next.id = UUID()
                    if next.type == "warmup" { next.type = "standard" }
                    withAnimation(.snappy) { ex.wrappedValue.sets.append(next) }
                    setsAdded += 1
                } label: {
                    Label("Add set", systemImage: "plus")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Theme.cardRaised, in: .capsule)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.tint)
                Spacer()
                if !item.cardio {
                    Menu {
                        Picker("Rest between sets", selection: ex.rest) {
                            ForEach(TemplateDraft.restChoices, id: \.self) { r in
                                Text(r == 0 ? "No rest timer" : Format.clock(seconds: Int(r))).tag(r)
                            }
                        }
                    } label: {
                        Label(item.rest == 0 ? "No rest" : "Rest \(Format.clock(seconds: Int(item.rest)))", systemImage: "timer")
                            .font(.subheadline.weight(.medium))
                            .monospacedDigit()
                    }
                    .foregroundStyle(.secondary)
                }
            }
            .listRowBackground(Theme.card)
            .listRowSeparator(.hidden)
            .listRowInsets(.init(top: 8, leading: 16, bottom: 12, trailing: 16))
        } header: {
            HStack(alignment: .firstTextBaseline) {
                if let i = exercises.firstIndex(where: { $0.id == item.id }), let mark = TemplateDraft.mark(at: i, in: exercises) {
                    Text(mark)
                        .font(.figure(.headline, weight: .bold))
                        .foregroundStyle(.tint)
                        .accessibilityLabel("Superset \(mark)")
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.name).font(.title3.weight(.bold)).foregroundStyle(Color(.label))
                    let sub = [item.subtitle, item.perSide ? "weight per side" : ""].filter { !$0.isEmpty }.joined(separator: " · ")
                    if !sub.isEmpty { Text(sub).font(.caption).foregroundStyle(Color(.secondaryLabel)) }
                }
                Spacer()
                Menu {
                    if !item.cardio {
                        Toggle("Weight is per side", isOn: ex.perSide)
                    }
                    Divider()
                    if let i = exercises.firstIndex(where: { $0.id == item.id }), i + 1 < exercises.count,
                       item.supersetGroup == nil || item.supersetGroup != exercises[i + 1].supersetGroup {
                        Button { supersetWithNext(item.id) } label: {
                            Label("Superset with \(exercises[i + 1].name)", systemImage: "link")
                        }
                    }
                    if item.supersetGroup != nil {
                        Button { removeFromSuperset(item.id) } label: { Label("Remove from superset", systemImage: "link.badge.plus") }
                    }
                    Divider()
                    Button { move(item.id, by: -1) } label: { Label("Move up", systemImage: "arrow.up") }
                        .disabled(exercises.first?.id == item.id)
                    Button { move(item.id, by: 1) } label: { Label("Move down", systemImage: "arrow.down") }
                        .disabled(exercises.last?.id == item.id)
                    Divider()
                    Button(role: .destructive) {
                        withAnimation {
                            exercises.removeAll { $0.id == item.id }
                            TemplateDraft.normaliseSupersets(&exercises)
                        }
                    } label: {
                        Label("Remove exercise", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle.fill").font(.title3).symbolRenderingMode(.hierarchical)
                }
                .accessibilityLabel("\(item.name) options")
            }
            .textCase(nil)
            .padding(.bottom, 2)
        }
    }

    /// Warm-ups get "W" and don't use up a number, so working sets read 1, 2, 3.
    private func workingNumber(_ sets: [DraftSet], _ index: Int) -> String {
        let kind = TemplateDraft.kinds.first { $0.tag == sets[index].type }
        if let kind, !kind.mark.isEmpty, kind.tag != "amrap" { return kind.mark }
        return "\(sets[...index].filter { $0.type != "warmup" && $0.type != "dropset" }.count)"
    }

    private func chipMenu(_ label: String, selection: Binding<String>, options: [String]) -> some View {
        Menu {
            Picker(label, selection: selection) {
                ForEach(options, id: \.self) { Text($0.capitalized).tag($0) }
            }
        } label: {
            HStack(spacing: 4) {
                Text(label)
                Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.semibold))
            }
            .font(.subheadline.weight(.medium))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(Theme.cardRaised, in: .capsule)
        }
        .foregroundStyle(.primary)
    }

    private var summary: String {
        let sets = exercises.reduce(0) { $0 + $1.sets.count }
        return "\(Format.count(exercises.count, "exercise")) · \(Format.count(sets, "set"))"
    }

    private var canSave: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty && !exercises.isEmpty }

    private var fingerprint: String { "\(name)|\(description)|\(workoutType)|\(difficulty)|\(exercises.map { "\($0.key)\($0.sets.count)\($0.perSide)\($0.rest)\($0.supersetGroup ?? "")" })|\(exercises.flatMap(\.sets).map { "\($0.reps),\($0.weight),\($0.duration),\($0.distance),\($0.type)" })" }

    private func move(_ id: UUID, by delta: Int) {
        guard let i = exercises.firstIndex(where: { $0.id == id }) else { return }
        let j = i + delta
        guard exercises.indices.contains(j) else { return }
        withAnimation(.snappy) {
            // A lift moving within its superset stays in it; one moving past a
            // partner's group boundary leaves its old superset.
            exercises.swapAt(i, j)
            TemplateDraft.normaliseSupersets(&exercises)
        }
    }

    private func supersetWithNext(_ id: UUID) {
        guard let i = exercises.firstIndex(where: { $0.id == id }), i + 1 < exercises.count else { return }
        let group = exercises[i].supersetGroup ?? exercises[i + 1].supersetGroup ?? UUID().uuidString
        let absorbed = exercises[i + 1].supersetGroup
        withAnimation(.snappy) {
            for k in exercises.indices where absorbed != nil && exercises[k].supersetGroup == absorbed { exercises[k].supersetGroup = group }
            exercises[i].supersetGroup = group
            exercises[i + 1].supersetGroup = group
            TemplateDraft.normaliseSupersets(&exercises)
        }
    }

    private func removeFromSuperset(_ id: UUID) {
        guard let i = exercises.firstIndex(where: { $0.id == id }) else { return }
        withAnimation(.snappy) {
            let group = exercises[i].supersetGroup
            exercises[i].supersetGroup = nil
            // Taken from the middle, the lifts on either side become two groups.
            if let group, i + 1 < exercises.count, exercises[i + 1].supersetGroup == group {
                let fresh = UUID().uuidString
                var k = i + 1
                while k < exercises.count, exercises[k].supersetGroup == group { exercises[k].supersetGroup = fresh; k += 1 }
            }
            TemplateDraft.normaliseSupersets(&exercises)
        }
    }

    private func populate() {
        guard initial.isEmpty else { return }
        if let t = template {
            name = t.name
            description = t.description ?? ""
            workoutType = t.workoutType
            difficulty = t.difficulty
            let data = t.workoutData
            exercises = t.exercises.map { ex in
                let lib = model.exercise(ex.exerciseKey)
                let cardio = lib?.isCardio ?? (ex.sets.first?.targetDuration != nil && ex.sets.first?.targetReps == nil)
                return DraftExercise(
                    key: ex.exerciseKey, name: ex.name,
                    subtitle: lib.map { ($0.muscles.prefix(2) + $0.equipment.prefix(1)).joined(separator: " · ") } ?? "",
                    cardio: cardio, perSide: ex.perSide ?? false,
                    rest: ex.restBetweenSets ?? ex.sets.first?.restTime ?? 90,
                    sets: ex.sets.map { s in
                        DraftSet(reps: s.targetReps?.low ?? 0, weight: s.targetWeight ?? 0, duration: s.targetDuration ?? 300,
                                 distance: s.targetDistance ?? 0, type: s.type)
                    },
                    supersetGroup: data?.superset(containing: ex.id)?.id)
            }
        }
        initial = fingerprint
    }

    private func save() async {
        saving = true
        defer { saving = false }
        error = nil
        let body = TemplateDraft.payload(name: name, description: description, favorite: template?.favorite ?? false,
                                         workoutType: workoutType, difficulty: difficulty, tags: template?.tags ?? [],
                                         exercises: exercises)
        do {
            if let t = template {
                try await model.api.sendIgnoringResult("PUT", "api/template/\(t.id)", body: body)
            } else {
                try await model.api.sendIgnoringResult("POST", "api/template/create", body: body)
            }
            await model.loadTemplates()
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// One set as a row of the grid: kind badge, then two cells you type into.
struct SetGridRow: View {
    @Binding var set: TemplateDraft.DraftSet
    let number: String
    let cardio: Bool
    let metric: Bool
    var focus: FocusState<Bool>.Binding

    var body: some View {
        HStack(spacing: 10) {
            Menu {
                Picker("Kind", selection: $set.type) {
                    ForEach(TemplateDraft.kinds, id: \.tag) { Text($0.name).tag($0.tag) }
                }
            } label: {
                Text(number)
                    .font(.figure(.headline))
                    .foregroundStyle(set.type == "standard" ? AnyShapeStyle(.primary) : AnyShapeStyle(.tint))
                    .frame(width: 34, height: 40)
                    .background(set.type == "standard" ? AnyShapeStyle(.clear) : AnyShapeStyle(.tint.opacity(0.14)),
                                in: .rect(cornerRadius: 10, style: .continuous))
            }
            .accessibilityLabel("Set \(number), \(TemplateDraft.kinds.first { $0.tag == set.type }?.name ?? "Working")")
            .accessibilityHint("Change set type")

            if cardio {
                NumberCell(value: Binding(get: { set.duration / 60 }, set: { set.duration = max(0, $0) * 60 }),
                           placeholder: "0", decimals: false, label: "Minutes",
                           step: 1, fine: 1, range: 0...300, focus: focus)
                NumberCell(value: Binding(get: { set.distance / (metric ? 1000 : 1609.344) },
                                          set: { set.distance = max(0, $0) * (metric ? 1000 : 1609.344) }),
                           placeholder: "—", decimals: true, label: metric ? "Kilometres" : "Miles",
                           step: 0.5, fine: 0.1, range: 0...100, focus: focus)
            } else {
                NumberCell(value: $set.weight, placeholder: "—", decimals: true, label: "Weight",
                           step: metric ? 2.5 : 5, fine: metric ? 1.25 : 2.5, range: 0...(metric ? 500 : 1100), focus: focus)
                NumberCell(value: Binding(get: { Double(set.reps) }, set: { set.reps = max(0, Int($0)) }),
                           placeholder: "0", decimals: false, label: "Reps",
                           step: 1, fine: 1, range: 0...100, focus: focus)
            }
        }
    }
}

/// One number in the grid, three ways to set it: − and + nudge it (hold to
/// keep going), a tap types it, and a long press brings up a wheel like the
/// Clock app's timer. Zero shows as the placeholder, so an unloaded bar or
/// bodyweight set reads "—", not "0".
struct NumberCell: View {
    @Binding var value: Double
    let placeholder: String
    let decimals: Bool
    let label: String
    /// What − and + move it by.
    let step: Double
    /// The wheel's resolution, and what typed values snap to nothing: typing is exact.
    let fine: Double
    let range: ClosedRange<Double>
    var focus: FocusState<Bool>.Binding

    @State private var text = ""
    @State private var typing = false
    @State private var wheel = false
    @State private var ups = 0
    @State private var downs = 0
    @FocusState private var mine: Bool

    var body: some View {
        HStack(spacing: 0) {
            nudge(-1)
            center.frame(maxWidth: .infinity)
            nudge(1)
        }
        .frame(minHeight: 44)
        .background(Theme.cardRaised, in: .rect(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(.tint, lineWidth: mine || wheel ? 1.5 : 0)
        }
        .sensoryFeedback(.increase, trigger: ups)
        .sensoryFeedback(.decrease, trigger: downs)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(render(value).isEmpty ? "none" : render(value))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: bump(1)
            case .decrement: bump(-1)
            @unknown default: break
            }
        }
        .popover(isPresented: $wheel) { wheelPicker }
    }

    @ViewBuilder
    private var center: some View {
        if typing {
            TextField(placeholder, text: $text)
                .keyboardType(decimals ? .decimalPad : .numberPad)
                .multilineTextAlignment(.center)
                .font(.figure(.title3))
                .monospacedDigit()
                .focused($mine)
                .focused(focus)
                .onAppear { text = render(value); mine = true }
                .onChange(of: text) { _, t in
                    guard mine else { return }
                    value = min(max(Double(t.replacingOccurrences(of: ",", with: ".")) ?? 0, range.lowerBound), range.upperBound)
                }
                .onChange(of: mine) { _, on in if !on { typing = false } }
        } else {
            Text(render(value).isEmpty ? placeholder : render(value))
                .font(.figure(.title3))
                .monospacedDigit()
                .foregroundStyle(value == 0 ? AnyShapeStyle(.tertiary) : AnyShapeStyle(Color(.label)))
                .contentTransition(.numericText(value: value))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(.rect)
                // One gesture, long press first: with separate modifiers the tap
                // also fired on release and opened the keyboard over the wheel.
                .gesture(
                    LongPressGesture(minimumDuration: 0.35)
                        .onEnded { _ in wheel = true }
                        .exclusively(before: TapGesture().onEnded { typing = true })
                )
                .sensoryFeedback(.impact(weight: .medium), trigger: wheel) { _, on in on }
        }
    }

    private func nudge(_ direction: Int) -> some View {
        Button { bump(direction) } label: {
            Image(systemName: direction < 0 ? "minus" : "plus")
                .font(.footnote.weight(.bold))
                .frame(width: 30, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .foregroundStyle(.tint)
        .disabled(direction < 0 ? value <= range.lowerBound : value >= range.upperBound)
        .opacity(direction < 0 && value <= range.lowerBound ? 0.3 : 1)
    }

    private func bump(_ direction: Int) {
        // An off-grid value snaps to the grid first: 137 goes + to 140, − to 135.
        let snapped = (value / step).rounded(direction > 0 ? .up : .down) * step
        let next = abs(snapped - value) < 1e-9 ? value + Double(direction) * step : snapped
        let clamped = min(max(next, range.lowerBound), range.upperBound)
        guard clamped != value else { return }
        withAnimation(.snappy(duration: 0.2)) { value = clamped }
        if direction > 0 { ups += 1 } else { downs += 1 }
    }

    private var wheelPicker: some View {
        ValueWheel(spec: WheelSpec(label: label, range: range, step: fine, current: value,
                                   display: { Format.number($0, maxFraction: decimals ? 2 : 0) },
                                   pick: { value = $0 }))
    }

    private func render(_ v: Double) -> String {
        v == 0 ? "" : Format.number(v, maxFraction: decimals ? 2 : 0)
    }
}

/// Search the library by name, muscle or equipment.
struct ExercisePicker: View {
    enum Kind: Hashable { case all, strength, cardio }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let onPick: (LibraryExercise) -> Void
    @State private var query = ""
    @State private var muscle: String?
    /// Strength or cardio only; opens on cardio when the workout already is.
    @State private var kind: Kind

    init(startWith kind: Kind = .all, onPick: @escaping (LibraryExercise) -> Void) {
        self.onPick = onPick
        _kind = State(initialValue: kind)
    }
    @State private var creating = false
    /// Opening the picker is almost always to type a name, so the search
    /// field starts focused; a scroll puts the keyboard away for browsing.
    @FocusState private var searching: Bool

    private var muscles: [String] {
        Array(Set(model.library.compactMap(\.muscles.first))).sorted()
    }

    private var results: [LibraryExercise] {
        let terms = query.lowercased().split(separator: " ").map(String.init)
        return model.library.filter { ex in
            if kind == .cardio && !ex.isCardio || kind == .strength && ex.isCardio { return false }
            if let muscle, kind != .cardio, ex.muscles.first != muscle { return false }
            guard !terms.isEmpty else { return true }
            let haystack = ([ex.name] + ex.muscles + ex.equipment).joined(separator: " ").lowercased()
            return terms.allSatisfy { haystack.contains($0) }
        }
        .sorted { a, b in
            let q = query.lowercased()
            let ap = a.name.lowercased().hasPrefix(q), bp = b.name.lowercased().hasPrefix(q)
            return ap != bp ? ap : a.name < b.name
        }
    }

    /// What the person already trains, so the usual lifts are one tap away
    /// instead of a scroll through the whole library.
    private var yours: [LibraryExercise] {
        guard query.isEmpty, muscle == nil else { return [] }
        let keys = Set(model.templates.flatMap { $0.exercises.map(\.exerciseKey) })
        return model.library
            .filter { keys.contains($0.key) && (kind == .all || (kind == .cardio) == $0.isCardio) }
            .sorted { $0.name < $1.name }
    }

    /// Offered when the search names something the library lacks.
    private var canCreate: Bool {
        let name = query.trimmingCharacters(in: .whitespaces)
        return name.count >= 2 && !model.library.contains { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    private func row(_ ex: LibraryExercise) -> some View {
        Button {
            onPick(ex)
            dismiss()
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(ex.name).foregroundStyle(.primary)
                Text((ex.muscles.prefix(2) + ex.equipment.prefix(1)).joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        // A list of names, not a list of amber buttons: the row is the target.
        .buttonStyle(.plain)
        .listRowBackground(Theme.card)
        .swipeActions {
            if ex.isCustom {
                Button("Delete", role: .destructive) { Task { await model.deleteExercise(ex) } }
            }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if !yours.isEmpty {
                    Section("From your workouts") {
                        ForEach(yours) { row($0) }
                    }
                }
                Section(yours.isEmpty ? "" : "All exercises") {
                    ForEach(results) { row($0) }
                }
                if canCreate {
                    Section {
                        Button {
                            creating = true
                        } label: {
                            Label("New exercise “\(query.trimmingCharacters(in: .whitespaces))”", systemImage: "plus.circle")
                        }
                        .listRowBackground(Theme.card)
                    } footer: {
                        Text("Not in the library? Add it, and it's yours in every workout from now on.")
                    }
                }
            }
            .sheet(isPresented: $creating) {
                NewExerciseView(name: query.trimmingCharacters(in: .whitespaces)) { created in
                    onPick(created)
                    dismiss()
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .overlay {
                if model.library.isEmpty { ProgressView() }
                else if results.isEmpty && !canCreate { ContentUnavailableView.search(text: query) }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Exercise, muscle or equipment")
            .searchScopes($kind, activation: .onSearchPresentation) {
                Text("All").tag(Kind.all)
                Text("Strength").tag(Kind.strength)
                Text("Cardio").tag(Kind.cardio)
            }
            .searchFocused($searching)
            .scrollDismissesKeyboard(.immediately)
            .onAppear {
                // After the sheet has risen, so the keyboard doesn't fight the presentation.
                Task { try? await Task.sleep(for: .milliseconds(350)); searching = true }
            }
            .navigationTitle("Add exercise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Kind", selection: $kind) {
                            Label("All exercises", systemImage: "list.bullet").tag(Kind.all)
                            Label("Strength", systemImage: "dumbbell").tag(Kind.strength)
                            Label("Cardio", systemImage: "figure.run").tag(Kind.cardio)
                        }
                        Picker("Muscle", selection: $muscle) {
                            Text("All muscles").tag(String?.none)
                            ForEach(muscles, id: \.self) { Text($0).tag(String?.some($0)) }
                        }
                    } label: {
                        Image(systemName: muscle == nil && kind == .all ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                    }
                    .accessibilityLabel("Filter by kind or muscle")
                }
            }
            .task { if model.library.isEmpty { await model.loadLibrary() } }
        }
    }
}
