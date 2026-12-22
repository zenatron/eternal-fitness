import MapKit
import SwiftUI

struct SessionDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let sessionId: String

    @State private var detail: SessionDetail?
    @State private var error: Error?
    @State private var editing = false
    @State private var confirmDelete = false
    @State private var pickingWatch = false
    /// The linked Health workout, read from Health to compare times.
    @State private var watch: ExternalWorkout?
    /// The route the Watch recorded, from Health on this phone.
    @State private var route: [CLLocationCoordinate2D] = []
    @State private var applyingTime = false
    @State private var keptTime = false

    var body: some View {
        Group {
            if let detail { content(detail) }
            else if let error { LoadFailed(error: error, retry: load) }
            else { ProgressView() }
        }
        .background(Theme.background)
        .navigationTitle(detail?.title ?? "Workout")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(for: ExerciseRoute.self) { ExerciseDetailView(exerciseKey: $0.key) }
        .task { await load() }
        .toolbar {
            if detail != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { editing = true } label: { Label("Edit", systemImage: "pencil") }
                        if HealthSync.shared.isEnabled {
                            Button { pickingWatch = true } label: {
                                Label(detail?.healthWorkoutId == nil ? "Link Watch workout…" : "Change Watch workout…", systemImage: "applewatch")
                            }
                        }
                        if detail?.healthWorkoutId != nil {
                            Button { Task { await unlink() } } label: { Label("Unlink Watch workout", systemImage: "applewatch.slash") }
                        }
                        if let d = detail {
                            ShareLink(item: shareText(d)) { Label("Share", systemImage: "square.and.arrow.up") }
                        }
                        Divider()
                        Button(role: .destructive) { confirmDelete = true } label: { Label("Delete", systemImage: "trash") }
                    } label: { Image(systemName: "ellipsis") }
                    .accessibilityLabel("More")
                }
            }
        }
        .sheet(isPresented: $pickingWatch) {
            if let detail { WatchWorkoutPicker(detail: detail) { await load() } }
        }
        .sheet(isPresented: $editing) {
            if let detail { EditSessionView(detail: detail) { await load() } }
        }
        .confirmationDialog("Delete this workout?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete workout", role: .destructive) { Task { await delete() } }
        } message: {
            Text("Totals, streaks and records are recalculated without it. This can't be undone.")
        }
    }

    private func content(_ d: SessionDetail) -> some View {
        List {
            // A header, not a row: rows are clipped to the card's rounded corner,
            // which shaved the first letter of the date off a clear row.
            Section {
            } header: {
                VStack(alignment: .leading, spacing: Space.m) {
                    Text(d.completedAt?.formatted(.dateTime.weekday(.wide).month(.wide).day().hour().minute()) ?? "")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    HStack {
                        Figure(value: d.duration.map { Format.clock(seconds: Int($0)) } ?? "—", label: "time")
                        Figure(value: "\(d.totalSets)", label: d.totalSets == 1 ? "set" : "sets")
                        if d.totalVolume <= 0, let meters = d.healthMetrics?.distance, meters > 0 {
                            Figure(value: CardioFormat.distance(meters, metric: model.useMetric, swim: d.healthMetrics?.activity == "swimming")
                                        .split(separator: " ").first.map(String.init) ?? "",
                                   label: model.useMetric ? (d.healthMetrics?.activity == "swimming" ? "m" : "km")
                                                          : (d.healthMetrics?.activity == "swimming" ? "yd" : "mi"))
                        } else {
                            Figure(value: Format.volumeFigure(d.totalVolume), label: Format.unit(model.useMetric))
                        }
                    }
                    if d.healthWorkoutId != nil { watchLine(d) }
                    if let line = cardioLine(d) {
                        Text(line).font(.subheadline.weight(.semibold)).monospacedDigit()
                            .accessibilityLabel("Cardio: \(line)")
                    }
                    if let cheers = d.reactions, !cheers.isEmpty {
                        Label("Cheered by \(Reaction.names(cheers))", systemImage: cheers[cheers.count - 1].kind.symbol)
                            .font(.subheadline)
                    }
                    if let notice = timeNotice(d) { notice }
                    if let notes = d.notes, !notes.isEmpty, !notes.hasPrefix("seed:") {
                        Text(notes).font(.body).foregroundStyle(Color(.label))
                    }
                }
                .textCase(nil)
                .foregroundStyle(Color(.label))
                .padding(.bottom, Space.xs)
            }
            if route.count > 1 {
                Section {
                    RouteMap(points: route)
                        .frame(height: 220)
                        .listRowInsets(EdgeInsets())
                } footer: {
                    Text("Route from Apple Health")
                }
            }
            ForEach(d.orderedExercises, id: \.id) { item in
                let cardio = model.exercise(item.performance.exerciseKey)?.isCardio ?? false
                Section {
                    ForEach(Array(item.performance.sets.enumerated()), id: \.offset) { i, set in
                        HStack {
                            Text("\(i + 1)").foregroundStyle(.secondary).frame(width: 24, alignment: .leading)
                            Text(cardio ? cardioText(set) : Format.set(weight: set.actualWeight, reps: set.actualReps, metric: model.useMetric))
                                .monospacedDigit()
                                .strikethrough(!set.isDone)
                                .foregroundStyle(set.isDone ? .primary : .secondary)
                            Spacer()
                            if !cardio, set.isDone, let w = set.actualWeight, let r = set.actualReps, let e = OneRepMax.estimate(weight: w, reps: r), r > 1 {
                                Text("e1RM \(Format.number(e, maxFraction: 0))").font(.caption).foregroundStyle(.secondary).monospacedDigit()
                            }
                        }
                    }
                } header: {
                    NavigationLink(value: ExerciseRoute(key: item.performance.exerciseKey)) {
                        HStack {
                            Text(item.name).listHeader()
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption)
                        }
                    }
                } footer: {
                    if let n = item.performance.exerciseNotes { Text(n) }
                }
                .listRowBackground(Theme.card)
            }
        }
        .scrollContentBackground(.hidden)
    }

    /// Pace or speed, climb, cadence and power, for a linked cardio workout.
    private func cardioLine(_ d: SessionDetail) -> String? {
        guard let m = d.healthMetrics else { return nil }
        let style: WatchActivity.Pace? = switch m.activity {
        case "running", "walking", "hiking": .perDistance
        case "cycling": .speed
        case "swimming": .per100
        case "rowing": .per500
        default: nil
        }
        let metric = model.useMetric
        let parts = [CardioFormat.pace(m.avgSpeed, style: style, metric: metric).map { $0 + " avg" },
                     m.elevationGain.flatMap { $0 >= 1 ? CardioFormat.climb($0, metric: metric) : nil },
                     m.avgCadence.flatMap { $0 > 0 ? "\(Int($0.rounded())) \(style == .speed ? "rpm" : "spm")" : nil },
                     m.avgPower.flatMap { $0 > 0 ? "\(Int($0.rounded())) W" : nil }].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// What the linked Watch workout measured. The heart stands for Health,
    /// where the numbers came from.
    private func watchLine(_ d: SessionDetail) -> some View {
        let parts = [d.activeCalories.map { "\(Int($0.rounded())) kcal" },
                     d.avgHeartRate.map { "\(Int($0.rounded())) bpm avg" },
                     d.maxHeartRate.map { "\(Int($0.rounded())) max" }].compactMap { $0 }
        return HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Image(systemName: "heart.fill").foregroundStyle(.pink).font(.footnote).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(parts.isEmpty ? "Linked to a Health workout" : parts.joined(separator: " · "))
                    .font(.subheadline.weight(.semibold)).monospacedDigit()
                Text("From \(d.healthSource ?? "Apple Health")").font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// Seconds a set had, on the session's own clock. Under twenty means the
    /// time can't be what happened, usually a workout logged afterwards.
    private func secondsPerSet(_ d: SessionDetail) -> Double? {
        guard d.totalSets >= 3, d.totalVolume > 0, let duration = d.duration else { return nil }
        return duration / Double(d.totalSets)
    }

    /// Says when the session's time is implausible or the Watch timed it
    /// differently, and offers the fix: the Watch's time when there is one,
    /// otherwise the edit sheet.
    private func timeNotice(_ d: SessionDetail) -> AnyView? {
        let perSet = secondsPerSet(d)
        let short = perSet.map { $0 < 20 } ?? false
        let differs = watch.map { HealthLinker.timesDiffer(completedAt: d.completedAt, duration: d.duration, watch: $0) } ?? false
        let mismatch = differs && !keptTime && !HealthSync.shared.keptEternalTime(d.id)
        guard short || mismatch else { return nil }
        let mins = { (s: Double) in Format.duration(seconds: s) }
        let ours = "Eternal: finished \(d.completedAt?.formatted(date: .omitted, time: .shortened) ?? "—"), \(mins(d.duration ?? 0))"
            + (short ? ", \(Int(perSet!.rounded())) s a set" : "")
        return AnyView(
            VStack(alignment: .leading, spacing: Space.s) {
                Label(short ? "This time looks too short" : "The Watch timed this differently",
                      systemImage: short ? "exclamationmark.triangle.fill" : "clock.badge.questionmark")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(short ? Theme.award : Color(.label))
                VStack(alignment: .leading, spacing: 2) {
                    Text(ours)
                    if let w = watch {
                        Text("Watch: \(w.start.formatted(date: .omitted, time: .shortened))–\(w.end.formatted(date: .omitted, time: .shortened)), \(mins(w.moving))")
                    } else if short {
                        Text("\(Format.count(d.totalSets, "set")) in that time is under 20 seconds each, so it was likely logged afterwards. Hours and the forge use this time.")
                    }
                }
                .font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                HStack(spacing: Space.m) {
                    if let w = watch {
                        Button(applyingTime ? "Saving…" : "Use the Watch's time") { Task { await useWatchTime(d, w) } }
                            .secondaryAction().fontWeight(.semibold).disabled(applyingTime)
                        if !short {
                            Button("Keep Eternal's") { HealthSync.shared.keepEternalTime(d.id); keptTime = true }
                                .secondaryAction()
                        }
                    } else {
                        Button("Edit time") { editing = true }.secondaryAction()
                    }
                }
                .controlSize(.small)
            }
            .padding(Space.m)
            .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: Radius.control, style: .continuous))
        )
    }

    private func useWatchTime(_ d: SessionDetail, _ w: ExternalWorkout) async {
        applyingTime = true
        defer { applyingTime = false }
        do {
            try await HealthLinker(api: model.api).useWatchTime(sessionId: d.id, watch: w)
            model.historyRevision += 1
            await load()
        } catch { model.notices.problem("The time wasn't changed.", error) }
    }

    private func unlink() async {
        guard let d = detail else { return }
        do {
            try await model.api.sendIgnoringResult("DELETE", "api/session/\(d.id)/health")
            HealthSync.shared.markUnlinked(sessionId: d.id)
            model.historyRevision += 1
            await load()
        } catch { model.notices.problem("The Watch workout is still linked.", error) }
    }

    private func cardioText(_ set: PerformedSet) -> String {
        [set.actualDuration.map { Format.duration(seconds: $0) }, set.actualDistance.flatMap { $0 > 0 ? Format.distance(meters: $0, metric: model.useMetric) : nil }]
            .compactMap { $0 }.joined(separator: " · ")
    }

    private func shareText(_ d: SessionDetail) -> String {
        var lines = ["\(d.title) — \(d.completedAt?.formatted(date: .abbreviated, time: .omitted) ?? "")"]
        for item in d.orderedExercises {
            let sets = item.performance.sets.filter(\.isDone).map { Format.set(weight: $0.actualWeight, reps: $0.actualReps, metric: model.useMetric) }
            if !sets.isEmpty { lines.append("\(item.name): \(sets.joined(separator: ", "))") }
        }
        return lines.joined(separator: "\n")
    }

    private func load() async {
        do {
            let loaded: SessionDetail = try await model.api.get("api/session/\(sessionId)")
            detail = loaded
            error = nil
            watch = if let id = loaded.healthWorkoutId { await HealthSync.shared.workout(id: id) } else { nil }
            if let id = loaded.healthWorkoutId, loaded.healthMetrics?.hasRoute != false, loaded.healthMetrics != nil {
                route = await HealthSync.shared.route(workoutId: id).map(\.coordinate)
            }
        } catch { self.error = error }
    }

    private func delete() async {
        do { try await model.api.sendIgnoringResult("DELETE", "api/session/\(sessionId)") }
        catch {
            model.notices.problem("This workout wasn't deleted.", error)
            return
        }
        model.historyRevision += 1
        await model.loadRecovery()
        dismiss()
    }
}

/// Edit a logged workout: when, how long, notes, and each set.
struct EditSessionView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let detail: SessionDetail
    let onSaved: () async -> Void

    @State private var date = Date.now
    @State private var minutes = 60
    /// The minutes as loaded: unless the stepper moves, the exact seconds go back untouched.
    @State private var loadedMinutes = 60
    @State private var notes = ""
    @State private var performance: [String: ExercisePerformance] = [:]
    @State private var saving = false
    @State private var error: String?
    @FocusState private var setFocus: Bool

    var body: some View {
        NavigationStack {
            CardForm {
                Section {
                    DatePicker("Finished", selection: $date, in: ...Date.now)
                    Stepper(value: $minutes, in: 1...600, step: 5) { LabeledContent("Duration", value: "\(minutes) min") }
                    TextField("Notes", text: $notes, axis: .vertical).lineLimit(1...5)
                }
                PerformanceEditor(exercises: detail.orderedExercises.map { ($0.id, $0.name) }, performance: $performance, focus: $setFocus)
                if let error { Section { Text(error).foregroundStyle(Theme.danger) } }
            }
            .navigationTitle("Edit workout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { setFocus = false }
                }
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "Saving…" : "Save") { Task { await save() } }.disabled(saving)
                }
            }
        }
        .onAppear {
            date = detail.completedAt ?? .now
            minutes = max(1, Int(((detail.duration ?? 3600) / 60).rounded()))
            loadedMinutes = minutes
            notes = detail.notes ?? ""
            performance = detail.performanceData?.performance ?? [:]
        }
    }

    private func save() async {
        saving = true
        defer { saving = false }
        struct Payload: Encodable { let duration: Int; let notes: String; let completedAt: Date; let performance: [String: ExercisePerformance] }
        do {
            try await model.api.sendIgnoringResult("PUT", "api/session/\(detail.id)",
                body: Payload(duration: minutes == loadedMinutes ? Int(detail.duration ?? Double(minutes * 60)) : minutes * 60,
                              notes: notes, completedAt: date, performance: performance))
            // A corrected time may now line up with a Watch workout. Checked
            // here because the app-wide check only looks back ten days.
            if detail.healthWorkoutId == nil {
                let trained = Double(minutes == loadedMinutes ? Int(detail.duration ?? Double(minutes * 60)) : minutes * 60)
                await HealthLinker(api: model.api).linkIfRecorded(
                    sessionId: detail.id, start: date.addingTimeInterval(-max(trained, 300)), end: date)
            }
            model.historyRevision += 1
            await onSaved()
            await model.loadRecovery()
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}

/// Compact per-set editing, shared by Edit and Log.
struct PerformanceEditor: View {
    @Environment(AppModel.self) private var model
    let exercises: [(id: String, name: String)]
    @Binding var performance: [String: ExercisePerformance]
    /// Owned by the form, which carries the keyboard's Done button: a toolbar
    /// here would be applied once per exercise and stack up copies.
    var focus: FocusState<Bool>.Binding

    var body: some View {
        ForEach(exercises, id: \.id) { ex in
            if let perf = performance[ex.id] {
                let cardio = model.exercise(perf.exerciseKey)?.isCardio ?? false
                Section {
                    ForEach(perf.sets.indices, id: \.self) { i in
                        CompactSetEditor(set: binding(ex.id, i), index: i, cardio: cardio, metric: model.useMetric, focus: focus)
                            // The fields are boxes already; a hairline under half of each row only adds noise.
                            .listRowSeparator(.hidden)
                    }
                } header: {
                    // The fields carry no unit, so the header does.
                    HStack(alignment: .firstTextBaseline) {
                        Text(ex.name)
                        Spacer()
                        Text(cardio ? "minutes" : "reps × \(Format.unit(model.useMetric))").font(.caption)
                    }
                }
            }
        }
    }

    private func binding(_ id: String, _ i: Int) -> Binding<PerformedSet> {
        Binding {
            performance[id]!.sets[i]
        } set: {
            performance[id]!.sets[i] = $0
        }
    }
}

/// One logged set: done or not, then the same −/+ cells as the workout
/// editor, so a number can be nudged, typed or spun on a wheel.
struct CompactSetEditor: View {
    @Binding var set: PerformedSet
    let index: Int
    let cardio: Bool
    let metric: Bool
    var focus: FocusState<Bool>.Binding

    var body: some View {
        HStack(spacing: Space.s) {
            Button { set.completed.toggle(); set.skipped = false } label: {
                Image(systemName: set.completed ? "checkmark.circle.fill" : "circle").font(.title2)
                    .foregroundStyle(set.completed ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                    .frame(minWidth: 28, minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(set.completed ? "Set \(index + 1) done" : "Set \(index + 1) not done")
            if cardio {
                NumberCell(value: Binding(get: { (set.actualDuration ?? 0) / 60 }, set: { set.actualDuration = max(0, $0) * 60 }),
                           placeholder: "0", decimals: false, label: "Minutes, set \(index + 1)",
                           step: 1, fine: 1, range: 0...300, focus: focus)
            } else {
                NumberCell(value: Binding(get: { Double(set.actualReps ?? 0) }, set: { set.actualReps = max(0, Int($0)) }),
                           placeholder: "0", decimals: false, label: "Reps, set \(index + 1)",
                           step: 1, fine: 1, range: 0...100, focus: focus)
                NumberCell(value: Binding(get: { set.actualWeight ?? 0 }, set: { set.actualWeight = max(0, $0) }),
                           placeholder: "—", decimals: true, label: "Weight, set \(index + 1)",
                           step: metric ? 2.5 : 5, fine: metric ? 1.25 : 2.5, range: 0...(metric ? 500 : 1100), focus: focus)
            }
        }
    }
}

/// Log a workout after the fact, from one of your templates.
struct LogWorkoutView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var templateId: String?
    @State private var date = Date.now.addingTimeInterval(-3600)
    @State private var minutes = 60
    @State private var notes = ""
    @State private var performance: [String: ExercisePerformance] = [:]
    @State private var saving = false
    @State private var error: String?
    @FocusState private var setFocus: Bool

    /// A day picked on the History calendar: the workout starts dated that
    /// evening instead of an hour ago.
    init(day: Date? = nil) {
        if let day, !Calendar.current.isDateInToday(day),
           let evening = Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: day) {
            _date = State(initialValue: min(evening, .now))
        }
    }

    private var template: WorkoutTemplate? { model.templates.first { $0.id == templateId } }

    var body: some View {
        NavigationStack {
            CardForm {
                Section {
                    Picker("Workout", selection: $templateId) {
                        Text("Choose…").tag(String?.none)
                        ForEach(model.templates) { Text($0.name).tag(String?.some($0.id)) }
                    }
                    DatePicker("Finished", selection: $date, in: ...Date.now)
                    Stepper(value: $minutes, in: 1...600, step: 5) { LabeledContent("Duration", value: "\(minutes) min") }
                    TextField("Notes", text: $notes, axis: .vertical).lineLimit(1...5)
                } footer: {
                    if template != nil { Text("Sets start at the workout's targets and ticked off. Change what was different.") }
                }
                if let template {
                    PerformanceEditor(exercises: template.exercises.map { ($0.id, $0.name) }, performance: $performance, focus: $setFocus)
                }
                if let error { Section { Text(error).foregroundStyle(Theme.danger) } }
            }
            .navigationTitle("Log a workout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { setFocus = false }
                }
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "Saving…" : "Save") { Task { await save() } }.disabled(template == nil || saving)
                }
            }
            .onChange(of: templateId) { _, _ in
                guard let template else { performance = [:]; return }
                minutes = max(10, Int(template.estimatedDuration))
                performance = Dictionary(uniqueKeysWithValues: template.exercises.map { ex in
                    var p = WorkoutController.seed(ex)
                    for i in p.sets.indices { p.sets[i].completed = true }
                    return (ex.id, p)
                })
            }
        }
    }

    private func save() async {
        guard let template else { return }
        saving = true
        defer { saving = false }
        struct Payload: Encodable {
            let templateId: String; let completedAt: Date; let duration: Int; let notes: String?
            let performance: [String: ExercisePerformance]
        }
        var perf = performance
        for ex in template.exercises { if let p = perf[ex.id] { perf[ex.id]?.totalVolume = Volume.sets(p.sets, perSide: ex.perSide) } }
        do {
            // The server awards XP and checks records for a logged workout just
            // as for a live one. This used to discard its answer, so neither
            // was ever shown and it looked as if nothing had been earned.
            let result: CompletionResult = try await model.api.send("POST", "api/session/log",
                body: Payload(templateId: template.id, completedAt: date, duration: minutes * 60, notes: notes.isEmpty ? nil : notes, performance: perf),
                headers: ["Idempotency-Key": "log:\(template.id):\(Int(date.timeIntervalSince1970))"])
            let done = template.exercises.map { ($0.exerciseKey, perf[$0.id]?.sets.filter(\.isDone).count ?? 0) }
            model.lastSessionHeat = model.sessionHeat(done)
            model.pointsBefore = model.profile?.points
            model.lastSessionRecap = nil
            model.lastSessionTotals = (Double(minutes * 60), done.reduce(0) { $0 + $1.1 },
                                       template.exercises.reduce(0) { $0 + (perf[$1.id]?.totalVolume ?? 0) })
            // A past workout logged after the fact: the Watch's copy of it is
            // likely already in Health.
            if let id = result.session?.id {
                await HealthLinker(api: model.api).linkIfRecorded(
                    sessionId: id, start: date.addingTimeInterval(-Double(max(minutes * 60, 300))), end: date)
            }
            model.historyRevision += 1
            dismiss()
            await model.loadRecovery()
            await model.loadProfile()
            // After this sheet has gone: the results sheet hangs off the root view.
            try? await Task.sleep(for: .milliseconds(450))
            model.workout.lastResult = result
        } catch { self.error = error.localizedDescription }
    }
}

/// Every Health workout from the session's day, to link one by hand. For a
/// session logged with a rough time, where no overlap could find it.
struct WatchWorkoutPicker: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let detail: SessionDetail
    let onLinked: () async -> Void

    @State private var workouts: [ExternalWorkout]?
    @State private var linking: UUID?
    @State private var error: String?
    /// Linked, and its times disagree with the session's: which to keep.
    @State private var askTime: ExternalWorkout?

    private var finished: Date { detail.completedAt ?? .now }

    var body: some View {
        NavigationStack {
            CardList {
                if let w = askTime {
                    Section {
                        Button {
                            Task { await chooseWatchTime(w) }
                        } label: {
                            choice("The Watch's", "\(w.start.formatted(date: .omitted, time: .shortened))–\(w.end.formatted(date: .omitted, time: .shortened)), \(Format.duration(seconds: w.moving))")
                        }
                        Button { finish(keep: true) } label: {
                            choice("Eternal's", "Finished \(finished.formatted(date: .omitted, time: .shortened)), \(Format.duration(seconds: detail.duration ?? 0))")
                        }
                    } header: {
                        Text("Linked. Which time should this session keep?")
                    } footer: {
                        Text("They differ. Hours, the forge and the session's place in History use the time it keeps.")
                    }
                } else if let workouts {
                    if workouts.isEmpty {
                        ContentUnavailableView("No workouts in Health that day", systemImage: "applewatch",
                                               description: Text("Workouts from the Watch or other apps on \(finished.formatted(.dateTime.weekday(.wide).month().day())) show here."))
                    } else {
                        Section {
                            ForEach(workouts) { w in row(w) }
                        } footer: {
                            Text("This session finished at \(finished.formatted(date: .omitted, time: .shortened)). Pick the workout that recorded the same training; its calories and heart rate move to this session.")
                        }
                    }
                } else {
                    HStack { Spacer(); ProgressView(); Spacer() }
                }
                if let error { Section { Text(error).foregroundStyle(Theme.danger) } }
            }
            .navigationTitle("Link Watch workout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .task { await load() }
        }
        .presentationDetents([.medium, .large])
    }

    private func row(_ w: ExternalWorkout) -> some View {
        let current = detail.healthWorkoutId == w.id.uuidString
        let elsewhere = !current && HealthSync.shared.isLinked(workout: w.id)
        return Button {
            Task { await link(w) }
        } label: {
            HStack(spacing: Space.m) {
                Image(systemName: w.activity.symbol).frame(width: 24).foregroundStyle(.secondary).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(w.title).font(.body.weight(.semibold)).foregroundStyle(.primary)
                    Text("\(w.start.formatted(date: .omitted, time: .shortened))–\(w.end.formatted(date: .omitted, time: .shortened)) · \(w.source)")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    if current { Text("Linked to this session").font(.caption).foregroundStyle(Theme.success) }
                    else if elsewhere { Text("Linked to another session").font(.caption).foregroundStyle(.secondary) }
                }
                Spacer(minLength: 8)
                if linking == w.id { ProgressView() }
                else if let kcal = w.activeCalories {
                    Text("\(Int(kcal.rounded())) kcal").font(.subheadline.weight(.semibold)).monospacedDigit()
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(current || elsewhere || linking != nil)
    }

    private func load() async {
        let cal = Calendar.current
        let day = cal.startOfDay(for: finished)
        // The whole day, with a margin for a late-night session either side of midnight.
        let found = await HealthSync.shared.externalWorkouts(from: day.addingTimeInterval(-3 * 3600),
                                                              to: day.addingTimeInterval(27 * 3600))
        // Nearest the session's finish first.
        workouts = found.sorted { abs($0.end.timeIntervalSince(finished)) < abs($1.end.timeIntervalSince(finished)) }
    }

    private func choice(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.body.weight(.semibold)).foregroundStyle(.primary)
            Text(detail).font(.caption).foregroundStyle(.secondary).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
    }

    private func chooseWatchTime(_ w: ExternalWorkout) async {
        do {
            try await HealthLinker(api: model.api).useWatchTime(sessionId: detail.id, watch: w)
            model.historyRevision += 1
            finish(keep: false)
        } catch { self.error = error.localizedDescription }
    }

    private func finish(keep: Bool) {
        guard askTime != nil else { return }
        if keep { HealthSync.shared.keepEternalTime(detail.id) }
        askTime = nil
        Task { await onLinked(); dismiss() }
    }

    private func link(_ w: ExternalWorkout) async {
        linking = w.id
        defer { linking = nil }
        do {
            let outcome = try await HealthLinker(api: model.api).link([(detail.id, w)])
            if outcome.linked == 0 { error = "That workout is already linked to another session."; return }
            model.historyRevision += 1
            if HealthLinker.timesDiffer(completedAt: detail.completedAt, duration: detail.duration, watch: w) {
                askTime = w
                return
            }
            await onLinked()
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// A recorded route: the line in the app's colour, a dot where it began and
/// a flag where it ended.
struct RouteMap: View {
    let points: [CLLocationCoordinate2D]

    var body: some View {
        Map(initialPosition: .automatic, interactionModes: [.pan, .zoom]) {
            MapPolyline(coordinates: points)
                .stroke(.tint, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            if let first = points.first {
                Annotation("Start", coordinate: first) {
                    Circle().fill(.green).stroke(.white, lineWidth: 2).frame(width: 12, height: 12)
                }
                .annotationTitles(.hidden)
            }
            if let last = points.last {
                Annotation("Finish", coordinate: last) {
                    Image(systemName: "flag.checkered").font(.caption.bold()).padding(Space.xs)
                        .background(.background, in: .circle)
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll))
        .accessibilityLabel("Map of the route")
    }
}
