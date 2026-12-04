import SwiftUI

/// Review and finish.
struct FinishSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let onFinished: () -> Void

    @State private var notes = ""
    @State private var finishing = false
    @State private var queued = false
    @State private var saveAsTemplate = false
    @State private var templateName = ""

    var body: some View {
        let workout = model.workout
        let t = workout.totals
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Figure(value: Format.clock(seconds: Int(workout.elapsed())), label: "time")
                        Figure(value: "\(t.done)", label: t.done == 1 ? "set" : "sets")
                        if t.volume > 0 {
                            Figure(value: Format.volumeFigure(t.volume),
                                   label: Format.unit(model.useMetric))
                        }
                    }
                    .listRowBackground(Color.clear)
                }
                if t.done < t.total {
                    Section {
                        Label("\(t.total - t.done) \(t.total - t.done == 1 ? "set isn't" : "sets aren't") ticked off. Only completed sets count.", systemImage: "info.circle")
                            .font(.subheadline)
                    }
                }
                Section("Notes") {
                    TextField("How did it go?", text: $notes, axis: .vertical).lineLimit(2...6)
                }
                if workout.isAdhoc && !queued {
                    Section {
                        Toggle("Save as a workout", isOn: $saveAsTemplate.animation())
                        if saveAsTemplate {
                            TextField("Workout name", text: $templateName)
                        }
                    } footer: {
                        Text("Keeps these exercises, with the weights and reps you just did, so next time is one tap.")
                    }
                }
                if queued {
                    Section {
                        Label("No signal. It's saved on this phone and will upload when you're back online.", systemImage: "icloud.slash")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .listSectionSpacing(.compact)
            .background(Theme.background)
            .navigationTitle("Finish workout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Keep going") { dismiss() } }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    Task { await finish() }
                } label: {
                    Text(finishing ? "Saving…" : queued ? "Done" : "Finish and save").frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .foregroundStyle(model.accent.onAccent)
                .controlSize(.large)
                .disabled(finishing || (t.done == 0 && !queued))
                .padding()
            }
        }
        .onAppear {
            notes = workout.active?.sessionNotes ?? ""
            templateName = workout.active?.templateName ?? ""
        }
    }

    /// What was done becomes the plan: completed sets with their actual numbers
    /// (every set, if none were ticked), rest from the session.
    private func draftFromSession() -> TemplateDraft.Payload? {
        guard let active = model.workout.active else { return nil }
        // Once anything is ticked, a lift with nothing ticked was added and never done.
        let anyDone = model.workout.totals.done > 0
        let exercises = active.template.exercises.compactMap { ex -> TemplateDraft.DraftExercise? in
            let perf = model.workout.performance(for: ex)
            let done = perf.sets.filter(\.isDone)
            if anyDone && done.isEmpty { return nil }
            let sets = (done.isEmpty ? perf.sets : done).map { s in
                TemplateDraft.DraftSet(reps: s.actualReps ?? 0, weight: s.actualWeight ?? 0,
                                       duration: s.actualDuration ?? 300, distance: s.actualDistance ?? 0)
            }
            let cardio = model.exercise(ex.exerciseKey)?.isCardio ?? false
            return TemplateDraft.DraftExercise(key: ex.exerciseKey, name: ex.name, cardio: cardio,
                                               perSide: ex.perSide ?? false, rest: ex.restBetweenSets ?? 90, sets: sets)
        }
        let name = templateName.trimmingCharacters(in: .whitespaces)
        return TemplateDraft.payload(name: name.isEmpty ? active.templateName : name, description: nil, favorite: false,
                                     workoutType: "strength", difficulty: "intermediate", tags: [], exercises: exercises)
    }

    /// Only this session: ticked sets, weighted by how much each lift works each
    /// region, scaled so the hardest-worked muscle reads as just worked.
    private func sessionHeat() -> [BodyRegion: RegionRecovery] {
        guard let active = model.workout.active else { return [:] }
        return model.sessionHeat(active.template.exercises.map {
            ($0.exerciseKey, model.workout.performance(for: $0).sets.filter(\.isDone).count)
        })
    }

    private func finish() async {
        if queued { dismiss(); onFinished(); return }
        finishing = true
        // Read the session before finishing clears it.
        let template = saveAsTemplate ? draftFromSession() : nil
        model.lastSessionHeat = sessionHeat()
        let t = model.workout.totals
        model.lastSessionTotals = (model.workout.elapsed(), t.done, t.volume)
        model.pointsBefore = model.profile?.points
        let result = await model.workout.finish(notes: notes)
        if let template, !template.exercises.isEmpty {
            try? await model.api.sendIgnoringResult("POST", "api/template/create", body: template)
            await model.loadTemplates()
        }
        finishing = false
        if result == nil {
            queued = true
        } else {
            model.historyRevision += 1
            Task { await model.loadRecovery(); await model.loadProfile() }
            dismiss()
            onFinished()
        }
    }
}

/// What the workout earned, played as a strike at the forge: the XP is
/// hammered up notch by notch and lands with sparks, the level bar takes the
/// heat, and each record is pressed into the card with its own knock. It is
/// the one celebratory moment in the app, so it is the one place that moves
/// this much. With Reduce Motion everything is simply there, with one buzz.
struct FinishedSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let result: CompletionResult

    @ScaledMetric(relativeTo: .largeTitle) private var heroSize = 84

    @State private var shownXP = 0.0
    @State private var struck: Date?
    @State private var landed = false
    @State private var shownPoints: Int?
    @State private var leveledUp = false
    @State private var stage = 0
    @State private var shownPRs = 0
    @State private var warmth = 0.0
    /// id → definition, so "prs_bronze" reads as its real name and tier.
    @State private var definitions: [String: AchievementsPayload.Achievement] = [:]

    private var target: Double { result.totalAwarded ?? result.workoutXP ?? 0 }
    private var prs: [CompletionResult.NewPR] { result.newPRs ?? [] }
    private var unlocked: [String] { result.achievements?.newAchievements ?? [] }
    private var duplicate: Bool { result.deduplicated == true && result.workoutXP == nil }
    private var accent: Color { model.accent.color }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    if duplicate {
                        Text("This workout was already saved.").font(.title3.weight(.semibold))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        hero
                        if let before = model.pointsBefore { levelBar(before: before) }
                    }
                    if stage >= 2 { recap.transition(.move(edge: .bottom).combined(with: .opacity)) }
                    if !prs.isEmpty && stage >= 3 { records }
                    if !unlocked.isEmpty && stage >= 4 { achievements.transition(.scale(scale: 0.92).combined(with: .opacity)) }
                    if !model.lastSessionHeat.isEmpty && stage >= 2 { heatCard }
                }
                .padding()
            }
            .background(Theme.background)
            .navigationTitle("Workout saved")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .task {
            if !unlocked.isEmpty,
               let payload: AchievementsPayload = try? await model.api.get("api/user/achievements") {
                definitions = Dictionary(payload.achievements.values.joined().map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            }
        }
        .task { await play() }
    }

    // MARK: Hero

    private var hero: some View {
        VStack(spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("+\(Int(shownXP))")
                    .font(.system(size: heroSize, weight: .black).width(.compressed))
                    .contentTransition(.numericText(value: shownXP))
                    .monospacedDigit()
                Text("XP")
                    .font(.figure(.title))
                    .opacity(0.7)
            }
            .foregroundStyle(accent)
            .scaleEffect(landed ? 1 : 0.94)
            .shadow(color: accent.opacity(landed ? 0.45 : 0), radius: landed ? 22 : 0)
            .overlay { Sparks(start: struck).padding(-90) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(Int(target)) XP earned")
            Text(stage >= 1 ? "Hammered into your history." : " ")
                .font(.subheadline).foregroundStyle(.secondary)
                .contentTransition(.opacity)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
        .background {
            RadialGradient(colors: [accent.opacity(landed ? 0.13 : 0), .clear], center: .center, startRadius: 0, endRadius: 170)
                .padding(-60)
                .allowsHitTesting(false)
        }
    }

    // MARK: Level

    private func levelBar(before: Int) -> some View {
        let points = shownPoints ?? before
        let level = Levels.level(for: points)
        let next = Levels.xp(forLevel: level + 1)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("Level \(level)").font(.figure(.title3))
                    .contentTransition(.numericText(value: Double(level)))
                Text(Levels.title(for: level)).font(.caption).foregroundStyle(.secondary)
                if leveledUp {
                    Text("LEVEL UP")
                        .font(.caption2.weight(.heavy)).tracking(1)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(accent, in: .capsule)
                        .foregroundStyle(model.accent.onAccent)
                        .transition(.scale(scale: 0.4).combined(with: .opacity))
                }
                Spacer()
                Text("\(max(0, next - points)) XP to level \(level + 1)")
                    .font(.caption.weight(.medium)).monospacedDigit().foregroundStyle(.secondary)
                    .contentTransition(.numericText(value: Double(points)))
            }
            GeometryReader { geo in
                let p = Levels.progress(points: points)
                ZStack(alignment: .leading) {
                    Capsule().fill(.secondary.opacity(0.18))
                    Capsule()
                        .fill(LinearGradient(colors: [accent, Heat.color(0.95)], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(10, geo.size.width * p))
                        .shadow(color: accent.opacity(0.5), radius: landed ? 6 : 0)
                }
            }
            .frame(height: 10)
        }
        .padding(14)
        .background(Theme.card, in: .rect(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    // MARK: Recap, records, achievements

    @ViewBuilder
    private var recap: some View {
        if let totals = model.lastSessionTotals {
            HStack {
                Figure(value: Format.duration(seconds: totals.seconds), label: "time")
                Figure(value: "\(totals.sets)", label: totals.sets == 1 ? "set" : "sets")
                if totals.volume > 0 {
                    Figure(value: Format.volumeFigure(totals.volume), label: Format.unit(model.useMetric) + " lifted")
                }
            }
        }
    }

    private var records: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                Label(prs.count == 1 ? "New record" : "\(prs.count) new records", systemImage: "trophy.fill")
                    .font(.headline).foregroundStyle(Theme.award)
                    .symbolEffect(.bounce, value: shownPRs)
                ForEach(Array(prs.enumerated()), id: \.element) { i, pr in
                    // Laid out from the start and pressed in place, so nothing below jumps.
                    let shown = i < shownPRs
                    HStack(spacing: 12) {
                        Image(systemName: icon(pr.type))
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(Theme.award)
                            .frame(width: 34, height: 34)
                            .background(Theme.award.opacity(0.14), in: .circle)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(pr.exerciseName).font(.body.weight(.medium))
                            Text(Format.prType(pr.type)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(pr.type.contains("olume") ? Format.volume(pr.value, metric: model.useMetric) : Format.weight(pr.value, metric: model.useMetric))
                            .font(.figure(.title3)).monospacedDigit()
                    }
                    .scaleEffect(shown ? 1 : 1.3, anchor: .leading)
                    .opacity(shown ? 1 : 0)
                }
            }
        }
    }

    private func icon(_ type: String) -> String {
        if type.contains("olume") { return "square.stack.3d.up.fill" }
        if type.contains("OneRep") || type.contains("1RM") { return "chart.line.uptrend.xyaxis" }
        if type.contains("Duration") { return "stopwatch.fill" }
        if type.contains("Distance") { return "figure.run" }
        return "scalemass.fill"
    }

    private var achievements: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                Label(unlocked.count == 1 ? "Achievement unlocked" : "\(unlocked.count) achievements unlocked", systemImage: "rosette")
                    .font(.headline).foregroundStyle(Theme.award)
                    .symbolEffect(.bounce, value: stage)
                ForEach(unlocked, id: \.self) { id in
                    if let a = definitions[id] {
                        HStack(spacing: 10) {
                            Text(a.icon ?? "🏅").font(.title2).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(a.name) · \(a.tier.capitalized)").font(.body.weight(.semibold))
                                Text(model.useMetric ? a.description : (a.imperialDescription ?? a.description))
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    } else {
                        Text(id.replacingOccurrences(of: "_", with: " ").capitalized)
                    }
                }
            }
        }
    }

    /// The muscles worked, heating up from cold steel once the card is on screen.
    private var heatCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                Text("What you just heated up").font(.headline)
                BodyHeatMap(recovery: model.lastSessionHeat.mapValues {
                    RegionRecovery(region: $0.region, freshness: 1 - (1 - $0.freshness) * warmth, hoursSinceTrained: $0.hoursSinceTrained)
                })
                .frame(maxHeight: 220)
            }
        }
        .onScrollVisibilityChange(threshold: 0.4) { visible in
            guard visible, warmth == 0 else { return }
            Task { await warm() }
        }
    }

    // MARK: The sequence

    private func play() async {
        let before = model.pointsBefore
        if reduceMotion || duplicate {
            shownXP = target; landed = true; stage = 4; shownPRs = prs.count; warmth = 1
            if let before { shownPoints = before + Int(target); leveledUp = Levels.level(for: before + Int(target)) > Levels.level(for: before) }
            if !duplicate { Haptics.records(prs.count) }
            return
        }
        Haptics.Forge.prepare()
        try? await Task.sleep(for: .milliseconds(300))
        withAnimation(.easeOut(duration: 0.25)) { stage = 1 }

        // The count: an ease-out ratchet, each notch a light tap that firms up.
        let notches = 22
        for i in 1...notches {
            let p = Double(i) / Double(notches)
            let eased = 1 - pow(1 - p, 3)
            withAnimation(.snappy(duration: 0.12)) { shownXP = (target * eased).rounded() }
            if i % 2 == 0 || i > notches - 4 { Haptics.Forge.notch(p) }
            try? await Task.sleep(for: .milliseconds(28 + Int(40 * p)))
        }

        // The strike.
        shownXP = target
        Haptics.Forge.strike()
        struck = .now
        withAnimation(.spring(response: 0.28, dampingFraction: 0.45)) { landed = true }

        // The level bar takes the heat, wrapping round on a level up.
        if let before {
            let after = before + Int(target)
            let from = Levels.level(for: before), to = Levels.level(for: after)
            try? await Task.sleep(for: .milliseconds(250))
            if to > from {
                withAnimation(.easeIn(duration: 0.45)) { shownPoints = Levels.xp(forLevel: from + 1) - 1 }
                try? await Task.sleep(for: .milliseconds(470))
                Haptics.Forge.levelUp()
                struck = .now
                withAnimation(.spring(response: 0.35, dampingFraction: 0.5)) { shownPoints = Levels.xp(forLevel: from + 1); leveledUp = true }
                try? await Task.sleep(for: .milliseconds(200))
            }
            withAnimation(.easeOut(duration: 0.6)) { shownPoints = after }
            try? await Task.sleep(for: .milliseconds(450))
        }

        withAnimation(.smooth(duration: 0.4)) { stage = 2 }
        try? await Task.sleep(for: .milliseconds(320))

        // Each record pressed in with its own knock.
        if !prs.isEmpty {
            withAnimation(.smooth(duration: 0.3)) { stage = 3 }
            for i in prs.indices {
                try? await Task.sleep(for: .milliseconds(i == 0 ? 220 : 380))
                Haptics.Forge.press()
                withAnimation(.spring(response: 0.32, dampingFraction: 0.62)) { shownPRs = i + 1 }
            }
            try? await Task.sleep(for: .milliseconds(300))
        }
        if !unlocked.isEmpty {
            Haptics.Forge.press()
            withAnimation(.spring(response: 0.4, dampingFraction: 0.6)) { stage = 4 }
        } else {
            stage = 4
        }
    }

    private func warm() async {
        if reduceMotion { warmth = 1; return }
        for i in 1...24 {
            warmth = 1 - pow(1 - Double(i) / 24, 2)
            try? await Task.sleep(for: .milliseconds(35))
        }
    }
}

/// Sparks thrown off the XP figure when it lands: a short burst that arcs up,
/// falls under gravity and cools through the heat ramp as it goes.
private struct Sparks: View {
    let start: Date?

    private static let count = 30
    private static let life = 1.3

    var body: some View {
        TimelineView(.animation(paused: start == nil)) { timeline in
            Canvas { ctx, size in
                guard let start else { return }
                let t = timeline.date.timeIntervalSince(start)
                guard t >= 0, t < Self.life else { return }
                let origin = CGPoint(x: size.width / 2, y: size.height * 0.5)
                for i in 0..<Self.count {
                    let angle = -Double.pi / 2 + (rand(i, 1) - 0.5) * 2.6
                    let speed = 140 + rand(i, 2) * 220
                    let lifespan = 0.55 + rand(i, 3) * 0.7
                    let age = t / lifespan
                    guard age < 1 else { continue }
                    let x = origin.x + cos(angle) * speed * t
                    let y = origin.y + sin(angle) * speed * t + 420 * t * t
                    let r = (1.2 + rand(i, 4) * 1.8) * (1 - age * 0.6)
                    let tail = CGPoint(x: x - cos(angle) * speed * 0.025, y: y - (sin(angle) * speed + 840 * t) * 0.025)
                    var path = Path()
                    path.move(to: tail)
                    path.addLine(to: CGPoint(x: x, y: y))
                    ctx.opacity = 1 - age
                    ctx.stroke(path, with: .color(Heat.color(1 - age * 0.8)), style: StrokeStyle(lineWidth: r, lineCap: .round))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Fixed per-spark randomness, so a burst is the same however often it redraws.
    private func rand(_ i: Int, _ k: Int) -> Double {
        let x = sin(Double(i) * 12.9898 + Double(k) * 78.233) * 43758.5453
        return x - x.rounded(.down)
    }
}
