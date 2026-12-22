import HealthKit
import SwiftUI

private let forge = Color(red: 0xED / 255, green: 0x7B / 255, blue: 0x16 / 255)

/// Waiting to start, the running workout, or what was saved.
struct WorkoutScreen: View {
    @State private var manager = WorkoutManager.shared

    var body: some View {
        Group {
            switch manager.phase {
            case .idle: StartList()
            case .starting: ProgressView("Starting…")
            case .running, .paused: RunningPages()
            case .saving: ProgressView("Saving…")
            case .saved: SavedSummary()
            case .failed(let message): FailedView(message: message)
            }
        }
        .tint(forge)
    }
}

// MARK: Start

/// Start a workout from the wrist: one of the phone's templates, or empty.
private struct StartList: View {
    @State private var manager = WorkoutManager.shared
    @State private var link = PhoneLink.shared

    var body: some View {
        NavigationStack {
            List {
                Button { start(nil) } label: {
                    Label("Empty workout", systemImage: "plus")
                }
                .listItemTint(forge)
                Section("Cardio") {
                    ForEach(WatchActivity.cardio, id: \.self) { a in
                        Button { start(nil, activity: a) } label: {
                            Label(a.title, systemImage: a.symbol)
                        }
                    }
                }
                if !link.templates.isEmpty {
                    Section("Templates") {
                        ForEach(link.templates) { t in
                            Button { start(t) } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(t.name).lineLimit(2)
                                    Text(t.exercises == 1 ? "1 exercise" : "\(t.exercises) exercises")
                                        .font(.footnote).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                Section {
                } footer: {
                    Text("Or start one in Eternal on your iPhone. It starts here too.")
                }
            }
            .navigationTitle("Eternal")
        }
    }

    private func start(_ template: WatchTemplate?, activity: WatchActivity = .strength) {
        Task { await manager.startHere(template: template, activity: activity) }
    }
}

// MARK: Running

/// Swipe between the controls, the set in hand, and the figures, as in the
/// Workout app. Opens on the set.
private struct RunningPages: View {
    private enum Page { case controls, set, metrics }
    @State private var page = Page.set

    var body: some View {
        TabView(selection: $page) {
            ControlsPage().tag(Page.controls)
            SetPage().tag(Page.set)
            MetricsPage().tag(Page.metrics)
        }
        .tabViewStyle(.page)
    }
}

private struct ControlsPage: View {
    @State private var manager = WorkoutManager.shared
    @State private var confirmingEnd = false

    var body: some View {
        let paused = manager.phase == .paused
        VStack(spacing: 10) {
            Button { paused ? manager.resumeHere() : manager.pauseHere() } label: {
                Label(paused ? "Resume" : "Pause", systemImage: paused ? "play.fill" : "pause.fill")
                    .frame(maxWidth: .infinity)
            }
            .tint(paused ? forge : .yellow)
            Button(role: .destructive) { confirmingEnd = true } label: {
                Label("End", systemImage: "xmark").frame(maxWidth: .infinity)
            }
            .tint(.red)
        }
        .buttonStyle(.bordered)
        .padding(.horizontal)
        .confirmationDialog("End the workout?", isPresented: $confirmingEnd) {
            Button("End and save") { Task { await manager.finish() } }
        } message: {
            Text(manager.phoneConnected
                 ? "This saves the Watch's workout. Finish it in Eternal on your iPhone too; it gets this workout's heart rate, calories\(manager.activity.isCardio ? " and distance" : "")."
                 : "This saves the workout to Health.")
        }
    }
}

/// What to do now: the next set and a big Done, or the rest countdown.
private struct SetPage: View {
    @State private var manager = WorkoutManager.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                if let notice = manager.notice {
                    Text(notice).font(.footnote).foregroundStyle(.yellow)
                }
                if let p = manager.progress {
                    if p.isCardioSet, !(p.restEndsAt.map { $0 > .now } ?? false) {
                        CardioSet(progress: p)
                    } else {
                        content(p)
                    }
                } else if manager.activity.isCardio {
                    // Recording without the phone: the workout's own figures.
                    Text(manager.name).font(.headline).lineLimit(2)
                    WorkoutCardioFigures()
                } else {
                    Text(manager.name).font(.headline).lineLimit(2)
                    Text(manager.notice != nil ? "Heart rate and calories still count." : manager.phoneConnected ? "Waiting for your iPhone…" : "Sets are logged in Eternal on your iPhone.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func heading(_ p: WatchProgress, resting: Bool) -> String {
        guard p.exercise != nil else { return "All sets done" }
        let lead = resting ? "Resting · up next" : "Up next"
        guard let n = p.setNumber, let of = p.setCount, of > 1 else { return lead }
        return "\(lead) · set \(n) of \(of)"
    }

    @ViewBuilder
    private func content(_ p: WatchProgress) -> some View {
        let resting = p.restEndsAt.map { $0 > .now } ?? false
        let editable = !resting && p.exercise != nil && p.setId != nil && !p.isCardioSet
        Text(heading(p, resting: resting))
            .font(.footnote.weight(.semibold)).foregroundStyle(forge)
        Text(p.exercise ?? "Finish on your iPhone when you're ready")
            .font(.headline).lineLimit(2)
        if editable {
            SetEditor(progress: p)
        } else if let detail = p.detail {
            Text(detail).font(.system(.title3, design: .rounded).weight(.bold)).monospacedDigit()
        }

        if resting, let end = p.restEndsAt {
            Text(timerInterval: Date.now...end, countsDown: true)
                .font(.system(.title, design: .rounded).weight(.semibold)).monospacedDigit()
                .foregroundStyle(forge)
            HStack {
                Button("+\(Int(RestStep.seconds))s") { manager.addRest() }
                Button("Skip") { manager.skipRest() }.tint(forge)
            }
            .buttonStyle(.bordered)
        } else if p.exercise != nil {
            Button { manager.completeSet() } label: {
                Label("Done", systemImage: "checkmark").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .foregroundStyle(.black)
            .disabled(manager.awaitingSet || p.paused)
            .accessibilityLabel(p.detail.map { "Done, \(p.exercise ?? "") \($0)" } ?? "Done set")
        }

        Gauge(value: Double(p.done), in: 0...Double(max(p.total, 1))) {
            EmptyView()
        } currentValueLabel: {
            Text("\(p.done) of \(p.total)")
        }
        .gaugeStyle(.linearCapacity)
        .tint(forge)
        .font(.footnote)
        .accessibilityLabel("\(p.done) of \(p.total) sets done")
    }
}

/// A cardio set in progress: its own time and distance (the phone keeps the
/// clock, the Watch measures the distance), pace, the goal, and Done.
private struct CardioSet: View {
    let progress: WatchProgress
    @State private var manager = WorkoutManager.shared

    var body: some View {
        let p = progress
        let metric = manager.metric
        let measured = manager.activity.distanceType != nil
        let distance = measured ? (manager.cardio.distance ?? 0) - (p.cardioDistanceBase ?? 0) : nil
        let heading = [p.paused ? "Paused" : "Now",
                       p.setCount.flatMap { $0 > 1 ? "set \(p.setNumber ?? 1) of \($0)" : nil }]
            .compactMap { $0 }.joined(separator: " · ")
        Text(heading).font(.footnote.weight(.semibold)).foregroundStyle(forge)
        Text(p.exercise ?? manager.name).font(.headline).lineLimit(2)
        TimelineView(.periodic(from: .now, by: 1)) { context in
            Text(CardioFormat.elapsed(p.cardioElapsed(at: context.date)))
                .font(.system(size: 34, weight: .semibold, design: .rounded)).monospacedDigit()
                .foregroundStyle(p.paused ? .secondary : forge)
        }
        if let distance {
            HStack(alignment: .firstTextBaseline) {
                Text(CardioFormat.distance(max(0, distance), metric: metric, swim: manager.activity == .poolSwim))
                    .font(.system(.title3, design: .rounded).weight(.semibold)).monospacedDigit()
                Spacer()
                if let pace = CardioFormat.pace(manager.cardio.speed, style: manager.activity.pace, metric: metric) {
                    Text(pace).font(.footnote).monospacedDigit().foregroundStyle(.secondary)
                }
            }
        }
        if let goal = goalText(p, metric: metric) {
            Text(goal).font(.footnote).foregroundStyle(.secondary)
        }
        Button { manager.completeCardio() } label: {
            Label("Done", systemImage: "checkmark").frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .foregroundStyle(.black)
        .disabled(manager.awaitingSet)
        .accessibilityLabel("Done, \(p.exercise ?? "cardio")")
    }

    private func goalText(_ p: WatchProgress, metric: Bool) -> String? {
        let parts = [p.cardioGoalSeconds.flatMap { $0 > 0 ? CardioFormat.elapsed($0) : nil },
                     p.cardioGoalDistance.flatMap { $0 > 0 ? CardioFormat.distance($0, metric: metric) : nil }]
            .compactMap { $0 }
        return parts.isEmpty ? nil : "Goal " + parts.joined(separator: " · ")
    }
}

/// The whole workout's distance, pace and climb, for a cardio workout.
private struct WorkoutCardioFigures: View {
    @State private var manager = WorkoutManager.shared

    var body: some View {
        let metric = manager.metric
        VStack(alignment: .leading, spacing: 2) {
            if manager.activity.distanceType != nil {
                Text(CardioFormat.distance(manager.cardio.distance ?? 0, metric: metric, swim: manager.activity == .poolSwim))
                    .font(.system(.title2, design: .rounded).weight(.semibold)).monospacedDigit()
                    .foregroundStyle(forge)
            }
            if let pace = CardioFormat.pace(manager.cardio.speed, style: manager.activity.pace, metric: metric) {
                Text(pace).monospacedDigit()
            }
            if let gain = manager.cardio.elevationGain, gain >= 1 {
                Label(CardioFormat.climb(gain, metric: metric), systemImage: "mountain.2.fill").monospacedDigit()
            }
            if let cadence = manager.cardio.cadence, cadence > 0 {
                Text("\(Int(cadence.rounded())) \(manager.activity.cadenceType == nil ? "" : manager.activity.pace == .speed ? "rpm" : "spm")")
                    .monospacedDigit().foregroundStyle(.secondary)
            }
            if let power = manager.cardio.power, power > 0 {
                Text("\(Int(power.rounded())) W").monospacedDigit().foregroundStyle(.secondary)
            }
        }
        .font(.system(.body, design: .rounded))
    }
}

/// The next set's weight and reps: tap one, turn the Crown to change it.
/// Done logs what's shown.
private struct SetEditor: View {
    enum Field { case weight, reps }
    let progress: WatchProgress
    @State private var manager = WorkoutManager.shared
    @State private var field: Field = .weight
    @State private var crown = 0.0
    @State private var applied = 0
    @FocusState private var focused: Bool

    private var metric: Bool { progress.metric ?? false }
    private var reps: Int { manager.draftReps ?? progress.reps ?? 0 }
    private var weight: Double? { progress.weight.map { manager.draftWeight ?? $0 } }
    private var selected: Field { weight == nil ? .reps : field }

    var body: some View {
        HStack(spacing: 6) {
            if let weight {
                tile(.weight, value: number(weight), unit: metric ? "kg" : "lbs",
                     changed: manager.draftWeight.map { $0 != progress.weight } ?? false)
            }
            tile(.reps, value: "\(reps)", unit: reps == 1 ? "rep" : "reps",
                 changed: manager.draftReps.map { $0 != progress.reps } ?? false)
        }
        .focusable()
        .focused($focused)
        .digitalCrownRotation($crown, from: -10_000, through: 10_000, by: 1,
                              sensitivity: .low, isContinuous: false, isHapticFeedbackEnabled: true)
        .onChange(of: crown) { _, value in
            let steps = Int(value.rounded()) - applied
            guard steps != 0 else { return }
            applied += steps
            nudge(steps)
        }
        .onAppear { focused = true }
    }

    private func tile(_ f: Field, value: String, unit: String, changed: Bool) -> some View {
        let on = selected == f
        return Button {
            field = f
            focused = true
        } label: {
            VStack(spacing: 0) {
                Text(value)
                    .font(.system(.title3, design: .rounded).weight(.bold)).monospacedDigit()
                    .foregroundStyle(changed ? forge : .primary)
                    .minimumScaleFactor(0.6).lineLimit(1)
                Text(unit).font(.caption2).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 10).fill(.white.opacity(on ? 0.14 : 0.06)))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(on ? forge : .clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(f == .weight ? "Weight" : "Reps")
        .accessibilityValue("\(value) \(unit)")
        .accessibilityHint("Turn the Digital Crown to change")
        .accessibilityAdjustableAction { direction in
            field = f
            nudge(direction == .increment ? 1 : -1)
        }
    }

    private func nudge(_ steps: Int) {
        switch selected {
        case .reps:
            manager.draftReps = min(max(reps + steps, 0), 200)
        case .weight:
            guard var w = weight else { return }
            for _ in 0..<abs(steps) {
                // Going down, use the step below the boundary: 80 → 79, not 77.5.
                let step = WeightStep.step(for: steps > 0 ? w : max(w - 0.01, 0), metric: metric)
                w = max(0, w + (steps > 0 ? step : -step))
            }
            manager.draftWeight = (w * 100).rounded() / 100
        }
    }

    private func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)))
    }
}

/// Time, heart rate and calories, large.
private struct MetricsPage: View {
    @State private var manager = WorkoutManager.shared
    @Environment(\.isLuminanceReduced) private var dimmed

    var body: some View {
        let paused = manager.phase == .paused
        ScrollView {
        VStack(alignment: .leading, spacing: 4) {
            TimelineView(.periodic(from: .now, by: dimmed ? 60 : 1)) { context in
                Text(Duration.seconds(manager.builder?.elapsedTime(at: context.date) ?? 0),
                     format: .time(pattern: dimmed ? .hourMinute : .hourMinuteSecond))
                    .font(.system(.title, design: .rounded).monospacedDigit().weight(.semibold))
                    .foregroundStyle(paused ? .secondary : forge)
            }
            if paused { Text("Paused").font(.footnote.weight(.semibold)).foregroundStyle(.secondary) }
            Label(manager.heartRate.map { "\(Int($0.rounded())) bpm" } ?? "-- bpm", systemImage: "heart.fill")
                .foregroundStyle(.red)
            Label("\(Int(manager.activeCalories.rounded())) kcal", systemImage: "flame.fill")
                .foregroundStyle(forge)
            if manager.activity.isCardio, !dimmed {
                WorkoutCardioFigures().font(.footnote)
            }
            Text(manager.name).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
        }
        .font(.system(.title3, design: .rounded).monospacedDigit())
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
        }
    }
}

// MARK: After

private struct SavedSummary: View {
    @State private var manager = WorkoutManager.shared

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(forge)
                Text("Saved to Health").font(.headline)
                if let r = manager.lastResult {
                    Text(summary(r)).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                Button("Done") { manager.dismiss() }
            }
            .padding()
        }
    }

    private func summary(_ r: WatchWorkoutResult) -> String {
        let units: Set<Duration.UnitsFormatStyle.Unit> = r.activeSeconds < 60 ? [.seconds] : [.hours, .minutes]
        var parts = [Duration.seconds(r.activeSeconds).formatted(.units(allowed: units, width: .abbreviated))]
        if let d = r.distance {
            parts.append(CardioFormat.distance(d, metric: manager.metric, swim: r.activity == .poolSwim))
        }
        if let climb = r.elevationGain { parts.append("\(CardioFormat.climb(climb, metric: manager.metric)) climb") }
        if let kcal = r.activeCalories { parts.append("\(Int(kcal.rounded())) kcal") }
        if let avg = r.avgHeartRate { parts.append("avg \(Int(avg.rounded())) bpm") }
        return parts.joined(separator: " · ")
    }
}

private struct FailedView: View {
    @State private var manager = WorkoutManager.shared
    let message: String

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
                Text(message).font(.footnote).multilineTextAlignment(.center)
                Button("OK") { manager.dismiss() }
            }
            .padding()
        }
    }
}
