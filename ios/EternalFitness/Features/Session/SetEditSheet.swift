import SwiftUI

/// One set, edited between sets with one thumb. The set reads as it does in
/// the list ("10 × 135 lbs"); reps and weight each slide on a ruler whose
/// steps suit the number, and effort is asked the way lifters think about
/// it: how many more reps were there.
struct SetEditSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let exercise: TemplateExercise
    let setId: String
    let lastTime: LastPerformance?

    @AppStorage("barChoices") private var barChoicesRaw = "{}"
    /// "one" or "rest": whether a change also goes to the sets after this one.
    @AppStorage("setEditScope") private var scopeRaw = "one"

    /// What the sheet shows and the dial moves. Edits land here first and
    /// reach the workout a moment after the thumb stops: writing the whole
    /// workout on every tick of the dial (to disk, the Watch and the Live
    /// Activity) is what made it stutter on older phones.
    @State private var draft: PerformedSet?
    /// This set and the ones after it as they were when the sheet opened.
    @State private var originals: [String: PerformedSet] = [:]
    @State private var touched: Set<WorkoutController.SetField> = []
    @State private var pending = 0

    private var performance: ExercisePerformance { model.workout.performance(for: exercise) }
    private var stored: PerformedSet? { performance.sets.first { $0.setId == setId } }
    private var set: PerformedSet? { draft ?? stored }
    private var index: Int { (performance.sets.firstIndex { $0.setId == setId } ?? 0) + 1 }
    private var library: LibraryExercise? { model.exercise(exercise.exerciseKey) }
    private var cardio: Bool { library?.isCardio ?? (set?.actualReps == nil && set?.actualDuration != nil) }
    private var metric: Bool { model.useMetric }
    /// 100 m, or a tenth of a mile.
    private var distanceStep: Double { metric ? 100 : 160.9344 }
    /// Last time's matching set, else its first.
    private var lastSet: LastPerformance.SetValue? {
        guard let sets = lastTime?.sets, !sets.isEmpty else { return nil }
        return sets.indices.contains(index - 1) ? sets[index - 1] : sets[0]
    }
    /// Later sets not done yet: what "remaining" would change.
    private var remaining: Int {
        performance.sets.dropFirst(index).filter { !$0.isDone }.count
    }
    private var following: Bool { scopeRaw == "rest" && remaining > 0 }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    if let set {
                        if cardio { cardioEditor(set) } else { liftEditor(set) }
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 24)
            }
            .navigationTitle(exercise.name)
            .navigationSubtitle("Set \(index) of \(performance.sets.count)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { flush(); dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if let set, !set.completed {
                        Button("Log set") {
                            flush()
                            model.workout.toggleComplete(exercise: exercise, setId: setId)
                            dismiss()
                        }
                        .fontWeight(.semibold)
                    }
                }
            }
        }
        .onAppear {
            draft = stored
            originals = Dictionary(uniqueKeysWithValues: performance.sets.dropFirst(index - 1).map { ($0.setId, $0) })
        }
        // A quiet spell after the last change: write it.
        .task(id: pending) {
            guard pending > 0 else { return }
            try? await Task.sleep(for: .milliseconds(280))
            guard !Task.isCancelled else { return }
            flush()
        }
        // Changed elsewhere (the Watch, a Live Activity button) with nothing
        // waiting here: show the new numbers.
        .onChange(of: stored) { _, new in
            if let new, let draft, !dirty(draft) { self.draft = new }
            else if let new { draft?.completed = new.completed; draft?.skipped = new.skipped }
        }
        .onChange(of: scopeRaw) { flush(force: true) }
        .onDisappear { flush() }
    }

    /// Edits still only in the sheet.
    private func dirty(_ d: PerformedSet) -> Bool {
        guard let s = stored else { return false }
        return d.actualReps != s.actualReps || d.actualWeight != s.actualWeight || d.actualDuration != s.actualDuration
            || d.actualDistance != s.actualDistance || d.actualRpe != s.actualRpe
    }

    private func flush(force: Bool = false) {
        guard let draft, force || dirty(draft) else { return }
        model.workout.applyEdit(exercise: exercise, setId: setId, edited: draft, fields: touched,
                                following: following, originals: originals)
    }

    /// "This set" or "This and the 2 after it", when there are sets after it.
    @ViewBuilder
    private var scopePicker: some View {
        if remaining > 0 {
            VStack(alignment: .leading, spacing: 6) {
                Picker("Apply changes to", selection: $scopeRaw) {
                    Text("This set").tag("one")
                    Text(remaining == 1 ? "This + next set" : "This + \(remaining) remaining").tag("rest")
                }
                .pickerStyle(.segmented)
                .sensoryFeedback(.selection, trigger: scopeRaw)
                Text(following
                     ? "Weight and reps you change here also go to the \(remaining == 1 ? "next set" : "\(remaining) sets after this one")."
                     : "Only this set changes. Later sets keep their numbers.")
                    .font(.footnote).foregroundStyle(.secondary)
                    .contentTransition(.opacity)
            }
        }
    }

    @ViewBuilder
    private func liftEditor(_ set: PerformedSet) -> some View {
        let weight = set.actualWeight ?? 0
        let reps = set.actualReps ?? 0
        SetHero(weight: weight, reps: reps, metric: metric, context: heroContext(set)) { w in change(.weight) { $0.actualWeight = w } }
            .padding(.top, 8)
        scopePicker
        Ruler(title: "Reps", value: Double(reps), range: 0...100, spacing: 34,
              unit: { _ in "reps" }, step: { _ in 1 }, scale: { _ in .init(mid: 0, major: 5) }, labelsEveryTick: true) { r in
            change(.reps) { $0.actualReps = Int(r) }
        }
        Ruler(title: "Weight", value: weight, range: 0...(metric ? 500 : 1100), spacing: 16,
              unit: { _ in Format.unit(metric) }, step: { WeightSteps.step(for: $0, metric: metric) },
              scale: { WeightSteps.scale(for: $0, metric: metric) }) { w in
            change(.weight) { $0.actualWeight = w }
        }
        EffortChips(rpe: set.actualRpe) { rpe in change(.rpe) { $0.actualRpe = rpe } }
        if barbell, weight > 0 {
            PlatesView(target: weight, metric: metric, barId: barBinding)
        }
    }

    @ViewBuilder
    private func cardioEditor(_ set: PerformedSet) -> some View {
        scopePicker
        BigStepper(title: "Time", value: Format.clock(seconds: Int(set.actualDuration ?? 0)),
                   decrement: { change(.duration) { $0.actualDuration = max(0, ($0.actualDuration ?? 0) - 30) } },
                   increment: { change(.duration) { $0.actualDuration = ($0.actualDuration ?? 0) + 30 } },
                   wheel: WheelSpec(label: "Time", range: 0...10_800, step: 30, current: set.actualDuration ?? 0,
                                    display: { Format.clock(seconds: Int($0)) },
                                    pick: { v in change(.duration) { $0.actualDuration = v } }))
        BigStepper(title: "Distance", value: Format.distance(meters: set.actualDistance ?? 0, metric: metric),
                   decrement: { change(.distance) { $0.actualDistance = max(0, ($0.actualDistance ?? 0) - distanceStep) } },
                   increment: { change(.distance) { $0.actualDistance = ($0.actualDistance ?? 0) + distanceStep } },
                   wheel: WheelSpec(label: "Distance", range: 0...(distanceStep * 300), step: distanceStep,
                                    current: set.actualDistance ?? 0,
                                    display: { Format.distance(meters: $0, metric: metric) },
                                    pick: { v in change(.distance) { $0.actualDistance = v } }))
        if let last = lastTime, !last.sets.isEmpty {
            Text("Last time: " + last.summary(cardio: true, metric: metric, limit: 5))
                .font(.footnote).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var barbell: Bool { library?.barbell ?? false }

    /// "Last time 135 × 10 · est. 1RM 180 lbs", the 1RM green once it passes last time's best.
    private func heroContext(_ set: PerformedSet) -> SetHero.Context {
        let best = lastTime?.sets.compactMap { s in s.weight.flatMap { w in s.reps.flatMap { OneRepMax.estimate(weight: w, reps: $0) } } }.max()
        let e1rm = set.actualWeight.flatMap { w in set.actualReps.flatMap { OneRepMax.estimate(weight: w, reps: $0) } }
        let last = lastSet.flatMap { s in s.reps.map { Format.set(weight: s.weight, reps: $0, metric: metric) } }
        return SetHero.Context(last: last, e1rm: e1rm, beats: (best ?? 0) > 0 && (e1rm ?? 0) > (best ?? 0) * 1.005)
    }

    private func change(_ field: WorkoutController.SetField, _ f: (inout PerformedSet) -> Void) {
        guard var d = draft ?? stored else { return }
        f(&d)
        draft = d
        touched.insert(field)
        pending += 1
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

/// The set as one line, the way the list writes it: "10 × 135 lbs". Tap the
/// weight to type it; the figure stays the same size while you do, underlined
/// so you can see it's taking keys.
struct SetHero: View {
    struct Context { var last: String?; var e1rm: Double?; var beats: Bool }
    let weight: Double
    let reps: Int
    let metric: Bool
    let context: Context
    let onWeight: (Double) -> Void
    @State private var typing = false
    @State private var text = ""
    @FocusState private var focused: Bool
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 64

    var body: some View {
        VStack(spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(reps)")
                    .font(.figure(size: size))
                    .contentTransition(.numericText(value: Double(reps)))
                    .accessibilityLabel("\(reps) reps")
                Image(systemName: "multiply")
                    .font(.system(size: size * 0.32, weight: .heavy))
                    .foregroundStyle(.tertiary)
                    // Centred on the figures' cap height, not sat on their baseline.
                    .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + size * 0.36 }
                    .accessibilityHidden(true)
                weightView
                Text(Format.unit(metric)).font(.body).foregroundStyle(.secondary)
            }
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            HStack(spacing: 4) {
                if let last = context.last { Text("Last time \(last)") }
                if context.last != nil, context.e1rm != nil { Text("·") }
                if let e = context.e1rm {
                    Text("est. 1RM \(Format.weight(e, metric: metric))")
                        .foregroundStyle(context.beats ? Theme.success : .secondary)
                }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            .monospacedDigit()
        }
        .frame(maxWidth: .infinity)
        // A firm knock the moment the numbers overtake last time — felt without looking down.
        .sensoryFeedback(trigger: context.beats) { old, new in !old && new ? .impact(weight: .heavy) : nil }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { focused = false }
            }
        }
    }

    /// The figure is always a Text, so typing can't change its size; an
    /// invisible field behind it takes the keys.
    private var weightView: some View {
        let shown = typing ? text : Format.number(weight, maxFraction: 2)
        return Text(shown.isEmpty ? "0" : shown)
            .font(.figure(size: size))
            .foregroundStyle(weight == 0 || (typing && text.isEmpty) ? AnyShapeStyle(.tertiary) : AnyShapeStyle(Color(.label)))
            .contentTransition(typing ? .identity : .numericText(value: weight))
            // A caret, like any text field, while it takes keys.
            .overlay(alignment: .trailing) {
                if typing { Caret(height: size * 0.72).offset(x: 6) }
            }
            .background {
                TextField("", text: $text)
                    .keyboardType(.decimalPad)
                    .focused($focused)
                    .opacity(0.011)
                    .frame(width: 1)
                    .accessibilityHidden(true)
            }
            .contentShape(.rect)
            .onTapGesture {
                text = weight == 0 ? "" : Format.number(weight, maxFraction: 2)
                typing = true
                focused = true
            }
            .onChange(of: text) { _, new in
                guard typing else { return }
                onWeight(Double(new.replacingOccurrences(of: ",", with: ".")) ?? 0)
            }
            // The ruler moved it while the keyboard was up: show the new number.
            .onChange(of: weight) { _, new in
                guard typing, Double(text.replacingOccurrences(of: ",", with: ".")) ?? 0 != new else { return }
                text = Format.number(new, maxFraction: 2)
            }
            .onChange(of: focused) { _, on in if !on { typing = false } }
            .accessibilityElement()
            .accessibilityLabel("Weight")
            .accessibilityValue("\(Format.number(weight, maxFraction: 2)) \(Format.unit(metric))")
            .accessibilityHint("Double-tap to type a weight.")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { text = Format.number(weight, maxFraction: 2); typing = true; focused = true }
    }
}

private struct Caret: View {
    let height: CGFloat
    @State private var on = true
    var body: some View {
        Capsule().fill(.tint).frame(width: 3, height: height)
            .opacity(on ? 1 : 0)
            .animation(.easeInOut(duration: 0.5).repeatForever(), value: on)
            .onAppear { on = false }
    }
}

/// A step button you can hold. The whole tile takes the press, and it wins
/// over the ruler's drag, so a thumb that wobbles doesn't cancel the hold.
/// Held: a pause, then repeats that get bigger, from one step to two, five,
/// then ten a tick, about 13 a second.
private struct HoldButton: View {
    let symbol: String
    let label: String
    let action: (Double) -> Void
    @State private var task: Task<Void, Never>?
    /// The newest action. A hold outlives the render it started in, and the
    /// action from that render would keep stepping from the old value.
    @State private var latest = Latest()
    final class Latest { var action: (Double) -> Void = { _ in } }

    var body: some View {
        let _ = (latest.action = action)
        Image(systemName: symbol)
            .font(.headline.weight(.bold))
            .frame(width: 48, height: 48)
            .background(Theme.cardRaised.opacity(task == nil ? 1 : 0.6), in: .rect(cornerRadius: Radius.control, style: .continuous))
            .scaleEffect(task == nil ? 1 : 0.94)
            .contentShape(.rect)
            .highPriorityGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in if task == nil { start() } }
                    .onEnded { _ in task?.cancel(); task = nil }
            )
            .animation(.snappy(duration: 0.12), value: task == nil)
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { action(1) }
    }

    private func start() {
        let latest = latest
        task = Task {
            latest.action(1)
            try? await Task.sleep(for: .milliseconds(380))
            var n = 0
            while !Task.isCancelled {
                n += 1
                latest.action(n > 28 ? 10 : n > 16 ? 5 : n > 6 ? 2 : 1)
                try? await Task.sleep(for: .milliseconds(n > 6 ? 75 : 110))
            }
        }
    }
}

/// How finely weight moves, from the weight itself: half pounds on a 15 lb
/// raise, five on a 225 squat. Each step is roughly 1–3% of the load, the
/// smallest change that means anything at that weight. Typing still takes
/// any number.
enum WeightSteps {
    static func step(for weight: Double, metric: Bool) -> Double {
        WeightStep.step(for: weight, metric: metric)
    }

    /// Where the ruler puts its taller marks and numbers for a given step.
    static func scale(for weight: Double, metric: Bool) -> Ruler.Scale {
        switch step(for: weight, metric: metric) {
        case 0.5: .init(mid: 2.5, major: 5)
        case 1: .init(mid: 0, major: 5)
        case 2.5: .init(mid: 5, major: 10)
        default: .init(mid: 0, major: 25)
        }
    }
}

/// A number on a sliding ruler: drag and the marks pass under the needle,
/// one step per mark, with a click for each. Drag slowly for single steps;
/// flick faster and each mark is worth more (2×, then 5×), the way a
/// trackpad speeds the pointer up. The − and + do the same when held.
struct Ruler: View {
    struct Scale { var mid: Double; var major: Double }
    let title: String
    let value: Double
    let range: ClosedRange<Double>
    let spacing: CGFloat
    let unit: (Double) -> String
    /// The size of one mark at a value; fixed for the length of a drag.
    let step: (Double) -> Double
    let scale: (Double) -> Scale
    var labelsEveryTick = false
    let onChange: (Double) -> Void

    /// While dragging: where the drag began, the step it uses, and how far
    /// it has gone in steps (fractional, so the marks glide).
    @State private var drag: (base: Double, step: Double, steps: Double, x: CGFloat, at: Date)?

    private var currentStep: Double { drag?.step ?? step(value) }
    /// What the ruler draws: the drag's exact position, else the value.
    private var shown: Double {
        guard let drag else { return value }
        return min(range.upperBound, max(range.lowerBound, drag.base + drag.steps * drag.step))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            ZStack {
                ticks
                    .mask(LinearGradient(stops: [.init(color: .clear, location: 0.1), .init(color: .black, location: 0.3),
                                                 .init(color: .black, location: 0.7), .init(color: .clear, location: 0.9)],
                                         startPoint: .leading, endPoint: .trailing))
                // Over the marks only; the value it points at reads above it.
                Capsule().fill(.tint).frame(width: 3, height: 30)
                    .frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 8)
                Text(Format.number(value, maxFraction: 2))
                    .font(.figure(.title3, weight: .heavy))
                    .foregroundStyle(.tint)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: value))
                    .frame(maxHeight: .infinity, alignment: .top).padding(.top, 8)
                HStack {
                    button("minus", "Less", -1)
                    Spacer()
                    button("plus", "More", 1)
                }
                .padding(.horizontal, 8)
            }
            .frame(height: 80)
            .background(Theme.card, in: .rect(cornerRadius: Radius.card, style: .continuous))
            .contentShape(.rect)
            .gesture(dragGesture)
            .sensoryFeedback(.selection, trigger: value)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityValue("\(Format.number(value, maxFraction: 2)) \(unit(value))")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: move(1, multiplier: 1)
                case .decrement: move(-1, multiplier: 1)
                @unknown default: break
                }
            }
        }
    }

    private var ticks: some View {
        let step = currentStep
        let scale = drag.map { _ in self.scale(drag!.base) } ?? self.scale(value)
        let shown = shown
        return Canvas { context, size in
            let mid = size.width / 2
            let half = Double(size.width / 2 / spacing) + 1
            let first = Int(((shown / step) - half).rounded(.down))
            let last = Int(((shown / step) + half).rounded(.up))
            guard first <= last else { return }
            let baseline = size.height - 8
            for k in first...last {
                let v = Double(k) * step
                guard range.contains(v) else { continue }
                let x = mid + CGFloat((v - shown) / step) * spacing
                let major = Self.on(v, scale.major)
                let middle = scale.mid > 0 && Self.on(v, scale.mid)
                let h: CGFloat = major ? 22 : middle ? 15 : 9
                let rect = CGRect(x: x - 1, y: baseline - h, width: 2, height: h)
                context.fill(Path(roundedRect: rect, cornerRadius: 1),
                             with: .color(major ? Color.secondary : Color(.tertiaryLabel)))
                // Numbers sit on their own row above every mark, and give way
                // to the value at the needle.
                if (major || labelsEveryTick) && abs(x - mid) > 30 {
                    let label = Text(Format.number(v, maxFraction: 2))
                        .font(.figure(major ? .callout : .footnote, weight: .semibold))
                        .foregroundStyle(major ? Color.secondary : Color(.tertiaryLabel))
                    context.draw(label, at: CGPoint(x: x, y: 22))
                }
            }
        }
    }

    private static func on(_ v: Double, _ every: Double) -> Bool {
        let r = (v / every).rounded() * every
        return abs(v - r) < 0.001
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { g in
                let now = Date.now
                var d = drag ?? (base: value, step: step(value), steps: 0, x: g.location.x, at: now)
                let dx = g.location.x - d.x
                let dt = max(now.timeIntervalSince(d.at), 1 / 240)
                // Pointer-style acceleration: slow is exact, fast covers ground.
                let speed = abs(Double(dx) / dt)
                let multiplier: Double = speed > 1400 ? 5 : speed > 650 ? 2 : 1
                d.steps -= Double(dx / spacing) * multiplier
                d.x = g.location.x
                d.at = now
                drag = d
                let next = snap(d.base + d.steps * d.step, to: d.step)
                if next != value { onChange(next) }
            }
            .onEnded { _ in
                withAnimation(.snappy(duration: 0.2)) { drag = nil }
            }
    }

    /// The − and +: one step a tap; held, it repeats and speeds up.
    private func button(_ symbol: String, _ label: String, _ direction: Double) -> some View {
        HoldButton(symbol: symbol, label: "\(label) \(title.lowercased())") { multiplier in
            withAnimation(.snappy(duration: 0.12)) { move(direction, multiplier: multiplier) }
        }
    }

    /// To the next mark in that direction, so an odd value lands on the grid first.
    private func move(_ direction: Double, multiplier: Double) {
        let s = step(value) * multiplier
        let onGrid = Self.on(value, s)
        let next = onGrid ? value + direction * s
                          : (direction > 0 ? (value / s).rounded(.up) : (value / s).rounded(.down)) * s
        onChange(min(range.upperBound, max(range.lowerBound, (next * 100).rounded() / 100)))
    }

    private func snap(_ v: Double, to step: Double) -> Double {
        let snapped = ((v / step).rounded() * step * 100).rounded() / 100
        return min(range.upperBound, max(range.lowerBound, snapped))
    }
}

/// Effort as reps in reserve: "how many more could you have done?" Stored as
/// RPE (10 − reps left) so the web and old sets read the same.
struct EffortChips: View {
    let rpe: Double?
    let onChange: (Double?) -> Void

    private static let options: [(label: String, rpe: Double)] = [("0", 10), ("1", 9), ("2", 8), ("3", 7), ("4+", 6)]

    private var help: String {
        switch rpe {
        case nil: "Optional. How many more clean reps could you have done?"
        case let r? where r >= 10: "Nothing left: the next rep would have failed. RPE 10."
        case let r? where r >= 9: "One more rep was there. RPE 9."
        case let r? where r >= 8: "Two more in the tank. RPE 8, a typical working set."
        case let r? where r >= 7: "Three more. RPE 7: solid, still comfortable."
        default: "Four or more left. RPE 6 or below, warm-up territory."
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Reps left in the tank").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            HStack(spacing: 6) {
                ForEach(Self.options, id: \.rpe) { o in
                    let on = rpe.map { Self.bucket($0) == o.rpe } ?? false
                    Chip(selected: on) { onChange(on ? nil : o.rpe) } label: {
                        Text(o.label).font(.body.weight(.semibold))
                    }
                    .accessibilityLabel(o.label == "4+" ? "4 or more reps left" : "\(o.label) reps left")
                }
            }
            .sensoryFeedback(.selection, trigger: rpe)
            Text(help)
                .font(.footnote).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(.opacity)
        }
    }

    /// Older sets may hold half points (8.5); they light the chip below.
    private static func bucket(_ rpe: Double) -> Double { max(6, min(10, rpe.rounded(.down))) }
}

/// A filled number button: accent when chosen, the raised card otherwise.
struct Chip<Label: View>: View {
    @Environment(AppModel.self) private var model
    let selected: Bool
    let action: () -> Void
    @ViewBuilder let label: Label

    var body: some View {
        Button(action: action) {
            label
                .frame(maxWidth: .infinity, minHeight: 48)
                .foregroundStyle(selected ? model.accent.onAccent : Color(.label))
                .background(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(Theme.cardRaised),
                            in: .rect(cornerRadius: Radius.control, style: .continuous))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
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
            .background(Theme.cardRaised, in: .rect(cornerRadius: Radius.card, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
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

/// What to load on each side of the bar, drawn to scale: the sleeve, the
/// collar, then each plate as tall and thick as the real one.
struct PlatesView: View {
    let target: Double
    let metric: Bool
    @Binding var barId: String

    var body: some View {
        let bar = Bar.find(barId)
        let loading = Plates.load(target: target, bar: bar.weight(metric: metric), metric: metric)
        VStack(alignment: .leading, spacing: 14) {
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(Bar.all) { b in
                        let on = b.id == bar.id
                        Button { barId = b.id } label: {
                            Text(b.id == "none" ? "No bar" : "\(b.shortName) \(Format.number(b.weight(metric: metric)))")
                                .font(.footnote.weight(.semibold))
                                .padding(.horizontal, 12)
                                .frame(minHeight: 34)
                                .foregroundStyle(on ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                                .background(on ? AnyShapeStyle(.tint.opacity(0.18)) : AnyShapeStyle(Theme.cardRaised), in: .capsule)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
            .scrollIndicators(.hidden)
            .sensoryFeedback(.selection, trigger: barId)

            HStack(spacing: 16) {
                sleeve(loading)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Each side").font(.caption).foregroundStyle(.secondary)
                    Text(summary(loading))
                        .font(.figure(.title2, weight: .semibold))
                        .monospacedDigit()
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                    if !loading.exact && !loading.belowBar {
                        Text("Closest you can load: \(Format.weight(loading.achieved, metric: metric))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
        }
        .padding(14)
        .background(Theme.card, in: .rect(cornerRadius: Radius.card, style: .continuous))
    }

    private func summary(_ loading: PlateLoading) -> String {
        if loading.belowBar { return "Lighter than the bar" }
        if loading.perSide.isEmpty { return "Empty bar" }
        return loading.perSide.map { ($0.count > 1 ? "\($0.count)×" : "") + Format.number($0.plate) }.joined(separator: " + ")
    }

    private func sleeve(_ loading: PlateLoading) -> some View {
        let heaviest = metric ? 25.0 : 45.0
        let plates = loading.perSide.flatMap { p in Array(repeating: p.plate, count: p.count) }
        return HStack(spacing: 2) {
            RoundedRectangle(cornerRadius: 2).fill(Color(.systemGray)).frame(width: 26, height: 8)
            RoundedRectangle(cornerRadius: 2).fill(Color(.systemGray2)).frame(width: 6, height: 24)
            ForEach(Array(plates.enumerated()), id: \.offset) { _, plate in
                let r = plate / heaviest
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(Color(white: 0.22))
                    .overlay { RoundedRectangle(cornerRadius: 3, style: .continuous).strokeBorder(Color(white: 0.36), lineWidth: 1) }
                    .frame(width: 6 + 10 * r, height: 22 + 58 * r)
            }
            RoundedRectangle(cornerRadius: 2).fill(Color(.systemGray)).frame(width: 18, height: 8)
        }
        .frame(height: 80)
        .accessibilityHidden(true)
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
