import SwiftUI

/// Big steppers for one set, plus the plate breakdown on bar lifts and the
/// estimated 1RM the numbers would make.
struct SetEditSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let exercise: TemplateExercise
    let setId: String
    let lastTime: LastPerformance?

    @AppStorage("barChoices") private var barChoicesRaw = "{}"

    private var set: PerformedSet? {
        model.workout.performance(for: exercise).sets.first { $0.setId == setId }
    }
    private var index: Int {
        (model.workout.performance(for: exercise).sets.firstIndex { $0.setId == setId } ?? 0) + 1
    }
    private var library: LibraryExercise? { model.exercise(exercise.exerciseKey) }
    private var cardio: Bool { library?.isCardio ?? (set?.actualReps == nil && set?.actualDuration != nil) }
    private var metric: Bool { model.useMetric }
    /// 100 m, or a tenth of a mile.
    private var distanceStep: Double { metric ? 100 : 160.9344 }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    if let set {
                        if cardio {
                            BigStepper(title: "Time", value: Format.clock(seconds: Int(set.actualDuration ?? 0)),
                                       decrement: { change { $0.actualDuration = max(0, ($0.actualDuration ?? 0) - 30) } },
                                       increment: { change { $0.actualDuration = ($0.actualDuration ?? 0) + 30 } },
                                       wheel: WheelSpec(label: "Time", range: 0...10_800, step: 30, current: set.actualDuration ?? 0,
                                                        display: { Format.clock(seconds: Int($0)) },
                                                        pick: { v in change { $0.actualDuration = v } }))
                            BigStepper(title: "Distance", value: Format.distance(meters: set.actualDistance ?? 0, metric: metric),
                                       decrement: { change { $0.actualDistance = max(0, ($0.actualDistance ?? 0) - distanceStep) } },
                                       increment: { change { $0.actualDistance = ($0.actualDistance ?? 0) + distanceStep } },
                                       wheel: WheelSpec(label: "Distance", range: 0...(distanceStep * 300), step: distanceStep,
                                                        current: set.actualDistance ?? 0,
                                                        display: { Format.distance(meters: $0, metric: metric) },
                                                        pick: { v in change { $0.actualDistance = v } }))
                        } else {
                            WeightField(weight: set.actualWeight ?? 0, metric: metric) { w in change { $0.actualWeight = w } }
                            BigStepper(title: "Reps", value: "\(set.actualReps ?? 0)",
                                       decrement: { change { $0.actualReps = max(0, ($0.actualReps ?? 0) - 1) } },
                                       increment: { change { $0.actualReps = ($0.actualReps ?? 0) + 1 } },
                                       wheel: WheelSpec(label: "Reps", range: 0...100, step: 1, current: Double(set.actualReps ?? 0),
                                                        display: { Format.number($0, maxFraction: 0) },
                                                        pick: { v in change { $0.actualReps = Int(v) } }))
                            rpePicker(set)
                            insights(set)
                            if library?.barbell ?? false, let w = set.actualWeight, w > 0 {
                                PlatesView(target: w, metric: metric, barId: barBinding)
                            }
                        }
                        if let last = lastTime, !last.sets.isEmpty {
                            Text("Last time: " + last.sets.prefix(5).map { Format.set(weight: $0.weight, reps: $0.reps, metric: metric) }.joined(separator: ", "))
                                .font(.footnote).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .padding()
            }
            .navigationTitle("\(exercise.name) · Set \(index)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if let set, !set.completed {
                        Button("Done set") {
                            model.workout.toggleComplete(exercise: exercise, setId: setId)
                            dismiss()
                        }
                        .fontWeight(.semibold)
                    }
                }
            }
        }
    }

    private func change(_ f: (inout PerformedSet) -> Void) {
        model.workout.update(exercise: exercise, setId: setId, f)
    }

    private func rpePicker(_ set: PerformedSet) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Effort (RPE)").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            Picker("Effort", selection: Binding(get: { set.actualRpe ?? 0 }, set: { v in change { $0.actualRpe = v == 0 ? nil : v } })) {
                Text("—").tag(0.0)
                ForEach([6.0, 7, 8, 9, 10], id: \.self) { Text(Format.number($0)).tag($0) }
            }
            .pickerStyle(.segmented)
            .sensoryFeedback(.selection, trigger: set.actualRpe)
        }
    }

    @ViewBuilder
    private func insights(_ set: PerformedSet) -> some View {
        if let w = set.actualWeight, let r = set.actualReps, let e1rm = OneRepMax.estimate(weight: w, reps: r) {
            let best = lastTime?.sets.compactMap { s in s.weight.flatMap { w in s.reps.flatMap { OneRepMax.estimate(weight: w, reps: $0) } } }.max()
            let beats = best.map { $0 > 0 && e1rm > $0 } ?? false
            HStack {
                Figure(value: Format.weight(e1rm, metric: metric), label: "estimated 1RM")
                if let best, best > 0 {
                    Figure(value: Format.percent(e1rm / best - 1), label: "vs last time",
                           tint: e1rm > best * 1.005 ? Theme.success : .secondary)
                }
            }
            // A firm knock the moment the numbers overtake last time — felt without looking down.
            .sensoryFeedback(trigger: beats) { old, new in !old && new ? .impact(weight: .heavy) : nil }
        }
    }

    private var barBinding: Binding<String> {
        Binding {
            let map = (try? JSONDecoder().decode([String: String].self, from: Data(barChoicesRaw.utf8))) ?? [:]
            return map[exercise.exerciseKey] ?? library?.defaultBar ?? "olympic"
        } set: { id in
            var map = (try? JSONDecoder().decode([String: String].self, from: Data(barChoicesRaw.utf8))) ?? [:]
            map[exercise.exerciseKey] = id
            barChoicesRaw = String(data: (try? JSONEncoder().encode(map)) ?? Data(), encoding: .utf8) ?? "{}"
        }
    }
}

struct BigStepper: View {
    let title: String
    let value: String
    let decrement: () -> Void
    let increment: () -> Void
    /// Hold the number to spin through values instead of tapping.
    var wheel: WheelSpec? = nil
    // Each press ticks; held buttons repeat, so the feedback repeats with them like a detent.
    @State private var ups = 0
    @State private var downs = 0
    @State private var spinning = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            HStack {
                stepButton("minus", label: "Less \(title.lowercased())") { downs += 1; decrement() }
                Text(value)
                    .font(.figure(.largeTitle))
                    .monospacedDigit()
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .contentTransition(.numericText())
                    .contentShape(.rect)
                    .onLongPressGesture(minimumDuration: 0.35) { if wheel != nil { spinning = true } }
                    .popover(isPresented: $spinning) { if let wheel { ValueWheel(spec: wheel) } }
                    .accessibilityLabel(title)
                    .accessibilityValue(value)
                    .accessibilityAction(named: "Choose from a list") { if wheel != nil { spinning = true } }
                stepButton("plus", label: "More \(title.lowercased())") { ups += 1; increment() }
            }
            .padding(8)
            .sensoryFeedback(.increase, trigger: ups)
            .sensoryFeedback(.decrease, trigger: downs)
            .sensoryFeedback(.impact(weight: .medium), trigger: spinning) { _, on in on }
            .background(Theme.cardRaised, in: .rect(cornerRadius: 18, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(.tint, lineWidth: spinning ? 1.5 : 0)
            }
        }
    }

    private func stepButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.title2.weight(.bold)).frame(width: 56, height: 56)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.circle)
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(label)
    }
}

/// Weight, with steppers in plate-sized jumps. Tap the number to type an
/// exact value; hold it to spin a wheel in half-plate steps.
struct WeightField: View {
    let weight: Double
    let metric: Bool
    let onChange: (Double) -> Void
    @State private var text = ""
    @State private var typing = false
    @State private var spinning = false
    @FocusState private var focused: Bool
    @State private var ups = 0
    @State private var downs = 0

    private var step: Double { metric ? 2.5 : 5 }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Weight (\(Format.unit(metric)))").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            HStack {
                button("minus", "Less weight") { downs += 1; onChange(max(0, weight - step)) }
                center.frame(maxWidth: .infinity, minHeight: 56)
                button("plus", "More weight") { ups += 1; onChange(weight + step) }
            }
            .padding(8)
            .sensoryFeedback(.increase, trigger: ups)
            .sensoryFeedback(.decrease, trigger: downs)
            .sensoryFeedback(.impact(weight: .medium), trigger: spinning) { _, on in on }
            .background(Theme.cardRaised, in: .rect(cornerRadius: 18, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(.tint, lineWidth: focused || spinning ? 1.5 : 0)
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { focused = false }
            }
        }
    }

    @ViewBuilder
    private var center: some View {
        if typing {
            TextField("0", text: $text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.center)
                .font(.figure(.largeTitle))
                .monospacedDigit()
                .focused($focused)
                .onAppear { text = weight == 0 ? "" : Format.number(weight, maxFraction: 2); focused = true }
                .onChange(of: text) { _, new in
                    guard focused else { return }
                    onChange(Double(new.replacingOccurrences(of: ",", with: ".")) ?? 0)
                }
                .onChange(of: focused) { _, on in if !on { typing = false } }
                .accessibilityLabel("Weight in \(Format.unit(metric))")
        } else {
            Text(Format.number(weight, maxFraction: 2))
                .font(.figure(.largeTitle))
                .monospacedDigit()
                .foregroundStyle(weight == 0 ? AnyShapeStyle(.tertiary) : AnyShapeStyle(Color(.label)))
                .contentTransition(.numericText(value: weight))
                .frame(maxWidth: .infinity, minHeight: 56)
                .contentShape(.rect)
                // One gesture, long press first, so lifting the finger doesn't also open the keyboard.
                .gesture(
                    LongPressGesture(minimumDuration: 0.35)
                        .onEnded { _ in spinning = true }
                        .exclusively(before: TapGesture().onEnded { typing = true })
                )
                .popover(isPresented: $spinning) {
                    ValueWheel(spec: WheelSpec(label: "Weight (\(Format.unit(metric)))",
                                               range: 0...(metric ? 500 : 1100), step: step / 2, current: weight,
                                               display: { Format.number($0, maxFraction: 2) },
                                               pick: onChange))
                }
                .accessibilityLabel("Weight in \(Format.unit(metric))")
                .accessibilityValue(Format.number(weight, maxFraction: 2))
                .accessibilityHint("Double-tap to type a weight.")
                .accessibilityAction(named: "Choose from a list") { spinning = true }
        }
    }

    private func button(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button { focused = false; withAnimation(.snappy(duration: 0.2)) { action() } } label: {
            Image(systemName: symbol).font(.title2.weight(.bold)).frame(width: 56, height: 56)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.circle)
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(label)
    }
}

/// What to load on each side of the bar, drawn as plates to scale.
struct PlatesView: View {
    let target: Double
    let metric: Bool
    @Binding var barId: String

    var body: some View {
        let bar = Bar.find(barId)
        let loading = Plates.load(target: target, bar: bar.weight(metric: metric), metric: metric)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Plates per side").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                Picker("Bar", selection: $barId) {
                    ForEach(Bar.all) { b in
                        Text(b.id == "none" ? b.name : "\(b.name) (\(Format.weight(b.weight(metric: metric), metric: metric)))").tag(b.id)
                    }
                }
                .pickerStyle(.menu)
                .sensoryFeedback(.selection, trigger: barId)
            }
            if loading.belowBar {
                Text("Lighter than the bar.").foregroundStyle(.secondary)
            } else if loading.perSide.isEmpty {
                Text("Empty bar.").foregroundStyle(.secondary)
            } else {
                HStack(alignment: .center, spacing: 3) {
                    Rectangle().fill(.secondary).frame(width: 22, height: 8)
                    Rectangle().fill(.secondary).frame(width: 6, height: 26)
                    ForEach(Array(loading.perSide.flatMap { p in Array(repeating: p.plate, count: p.count) }.enumerated()), id: \.offset) { _, plate in
                        let max = metric ? 25.0 : 45.0
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(.tint.opacity(0.35 + 0.65 * plate / max))
                            .frame(width: 14, height: 28 + 52 * plate / max)
                            .overlay { Text(Format.number(plate)).font(.system(size: 8, weight: .bold)).rotationEffect(.degrees(-90)).fixedSize() }
                    }
                }
                .accessibilityHidden(true)
                Text(loading.perSide.map { "\($0.count) × \(Format.number($0.plate))" }.joined(separator: " + "))
                    .font(.headline).monospacedDigit()
                if !loading.exact {
                    Text("Closest you can load is \(Format.weight(loading.achieved, metric: metric)).")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .padding(14)
        .background(Theme.cardRaised, in: .rect(cornerRadius: 18, style: .continuous))
    }
}

struct ExerciseNotesSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let exercise: TemplateExercise
    @State private var text = ""

    var body: some View {
        NavigationStack {
            TextField("Seat height, grip, how it felt…", text: $text, axis: .vertical)
                .lineLimit(4...10)
                .padding()
                .frame(maxHeight: .infinity, alignment: .top)
                .navigationTitle(exercise.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") { model.workout.setNotes(text, for: exercise); dismiss() }
                    }
                }
        }
        .onAppear { text = model.workout.performance(for: exercise).exerciseNotes ?? "" }
    }
}
