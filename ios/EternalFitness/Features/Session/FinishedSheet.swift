import SwiftUI

/// What the workout earned, forged in front of you. A cold billet sits on the
/// anvil and takes one blow for every set you finished, heating from grey
/// steel to yellow-white as it goes; the last blow stamps the XP into it, each
/// new record is punched in as a hallmark, and it cools while the details come
/// up beneath. The strikes are your sets, so a big session is a longer, hotter
/// forging than a short one.
///
/// The scene is always dark: it is a lit forge, the way a photo viewer is
/// always black, and the metal's glow only reads against the dark. Tap it to
/// skip to the end. Reduce Motion and VoiceOver get the finished billet at once.
struct FinishedSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    let result: CompletionResult

    @State private var haptics: ForgeHaptics?
    @State private var heat = 0.0
    @State private var hit = 0.0
    @State private var shake: CGFloat = 0
    @State private var strikes = 0
    @State private var sparksAt: Date?
    @State private var stamped = false
    @State private var flash = 0.0
    @State private var marks = 0
    @State private var settled = false
    @State private var skipped = false
    @State private var shownPoints: Int?
    @State private var leveledUp = false
    @State private var warmth = 0.0
    /// id → definition, so "prs_bronze" reads as its real name and tier.
    @State private var definitions: [String: AchievementsPayload.Achievement] = [:]

    /// The metal never quite goes cold here: it ends still glowing dull orange.
    private static let restingHeat = 0.5

    private var target: Double { result.totalAwarded ?? result.workoutXP ?? 0 }
    private var prs: [CompletionResult.NewPR] { result.newPRs ?? [] }
    private var unlocked: [String] { result.achievements?.newAchievements ?? [] }
    private var duplicate: Bool { result.deduplicated == true && result.workoutXP == nil }
    private var sets: Int { model.lastSessionTotals?.sets ?? 0 }
    /// One blow per set, kept between 3 and 12 so it never drags.
    private var blows: Int { min(12, max(3, sets)) }
    private var pointsAfter: Int? { model.pointsBefore.map { $0 + Int(target) } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if duplicate {
                        Text("This workout was already saved.").font(.title3.weight(.semibold))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 24)
                    } else {
                        forge
                    }
                    if settled || duplicate { details.transition(.opacity.combined(with: .move(edge: .bottom))) }
                }
                .padding(.horizontal)
                .padding(.bottom, 24)
            }
            .background(Theme.background)
            .navigationTitle("Workout saved")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .environment(\.colorScheme, .dark)
        .task {
            if !unlocked.isEmpty,
               let payload: AchievementsPayload = try? await model.api.get("api/user/achievements") {
                definitions = Dictionary(payload.achievements.values.joined().map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            }
        }
        .task {
            if reduceMotion || voiceOver || duplicate {
                finish(animated: false)
                if !duplicate { UINotificationFeedbackGenerator().notificationOccurred(.success) }
                return
            }
            haptics = ForgeHaptics()
            do { try await forgeIt() } catch { /* skipped: finish() has already set the end state */ }
        }
    }

    // MARK: The forge

    private var forge: some View {
        ZStack {
            // The forge's light on the wall behind, as bright as the metal is hot.
            RadialGradient(colors: [Heat.color(heat).opacity(0.5 * heat), .clear],
                           center: UnitPoint(x: 0.5, y: 0.62), startRadius: 8, endRadius: 240)
                // Fades out top and bottom so the light has no edge.
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.3),
                                             .init(color: .black, location: 0.75), .init(color: .clear, location: 1)],
                                     startPoint: .top, endPoint: .bottom))
                .padding(.horizontal, -40)
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                Billet(heat: heat, hit: hit, xp: stamped ? Int(target) : nil,
                       marks: prs.prefix(marks).map { Self.icon($0.type) })
                    .frame(width: 270, height: 108)
                    .overlay { Sparks(start: sparksAt).padding(-160) }
                    .zIndex(1)
                Anvil().frame(width: 330, height: 30)
                tally.padding(.top, 18)
            }
            .padding(.bottom, 8)
            Color.white.opacity(flash).blendMode(.plusLighter).allowsHitTesting(false)
                .padding(.horizontal, -40)
        }
        .frame(height: 330)
        .offset(x: shake)
        .contentShape(.rect)
        .onTapGesture { if !settled { skip() } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
        .accessibilityAddTraits(.isHeader)
    }

    /// A notch for each set, lit as its blow lands.
    private var tally: some View {
        HStack(spacing: 10) {
            HStack(spacing: 4) {
                ForEach(0..<blows, id: \.self) { i in
                    Capsule()
                        .fill(i < strikes ? AnyShapeStyle(Heat.color(0.35 + 0.65 * Double(i + 1) / Double(blows))) : AnyShapeStyle(.white.opacity(0.12)))
                        .frame(width: 4, height: 14)
                }
            }
            Text(sets == 1 ? "1 set" : "\(sets) sets")
                .font(.figure(.subheadline, weight: .bold))
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .opacity(stamped ? 0.8 : 1)
    }

    private var accessibilitySummary: String {
        var parts = ["\(Int(target)) XP earned"]
        if !prs.isEmpty { parts.append(prs.count == 1 ? "1 new record" : "\(prs.count) new records") }
        return parts.joined(separator: ", ")
    }

    // MARK: Details

    @ViewBuilder
    private var details: some View {
        if let before = model.pointsBefore, !duplicate { levelBar(before: before) }
        if let totals = model.lastSessionTotals {
            HStack {
                Figure(value: Format.duration(seconds: totals.seconds), label: "time")
                Figure(value: "\(totals.sets)", label: totals.sets == 1 ? "set" : "sets")
                if totals.volume > 0 {
                    Figure(value: Format.volumeFigure(totals.volume), label: Format.unit(model.useMetric) + " lifted")
                }
            }
            .padding(.horizontal, 4)
        }
        if !prs.isEmpty { records }
        if !unlocked.isEmpty { achievements }
        if !model.lastSessionHeat.isEmpty { heatCard }
    }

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
                        .background(Heat.color(0.85), in: .capsule)
                        .foregroundStyle(.black)
                        .transition(.scale(scale: 0.4).combined(with: .opacity))
                }
                Spacer()
                Text("\(max(0, next - points)) XP to level \(level + 1)")
                    .font(.caption.weight(.medium)).monospacedDigit().foregroundStyle(.secondary)
                    .contentTransition(.numericText(value: Double(points)))
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.1))
                    Capsule()
                        .fill(LinearGradient(colors: [Heat.color(0.6), Heat.color(0.95)], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(10, geo.size.width * Levels.progress(points: points)))
                }
            }
            .frame(height: 10)
        }
        .padding(14)
        .background(Theme.card, in: .rect(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var records: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                Text(prs.count == 1 ? "New record" : "\(prs.count) new records")
                    .font(.headline).foregroundStyle(Theme.award)
                ForEach(prs, id: \.self) { pr in
                    HStack(spacing: 12) {
                        // The same mark that was punched into the billet.
                        Image(systemName: Self.icon(pr.type))
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(Theme.award)
                            .frame(width: 34, height: 34)
                            .overlay(Circle().strokeBorder(Theme.award.opacity(0.6), lineWidth: 1.5))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(pr.exerciseName).font(.body.weight(.medium))
                            Text(Format.prType(pr.type)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(pr.type.contains("olume") ? Format.volume(pr.value, metric: model.useMetric) : Format.weight(pr.value, metric: model.useMetric))
                            .font(.figure(.title3)).monospacedDigit()
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private var achievements: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                Label(unlocked.count == 1 ? "Achievement unlocked" : "\(unlocked.count) achievements unlocked", systemImage: "rosette")
                    .font(.headline).foregroundStyle(Theme.award)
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
            Task {
                if reduceMotion { warmth = 1; return }
                for i in 1...24 {
                    warmth = 1 - pow(1 - Double(i) / 24, 2)
                    try? await Task.sleep(for: .milliseconds(35))
                }
            }
        }
    }

    static func icon(_ type: String) -> String {
        if type.contains("olume") { return "square.stack.3d.up.fill" }
        if type.contains("OneRep") || type.contains("1RM") { return "chart.line.uptrend.xyaxis" }
        if type.contains("Duration") { return "stopwatch.fill" }
        if type.contains("Distance") { return "figure.run" }
        return "scalemass.fill"
    }

    // MARK: The sequence

    /// Throws when the person taps to skip; `finish()` has then set the end state.
    private func pause(_ ms: Int) async throws {
        try await Task.sleep(for: .milliseconds(ms))
        if skipped { throw CancellationError() }
    }

    private func forgeIt() async throws {
        try await pause(380)

        // The blows: quick to start, quicker as the rhythm comes, each one hotter.
        for i in 1...blows {
            let p = Double(i) / Double(blows)
            withAnimation(.easeIn(duration: 0.05)) {
                hit = 1
                shake = (i.isMultiple(of: 2) ? 4 : -4) * (0.5 + 0.5 * p)
            }
            haptics?.strike(p)
            strikes = i
            sparksAt = .now
            withAnimation(.spring(response: 0.4, dampingFraction: 0.6)) { heat = 0.15 + 0.7 * p }
            try await pause(55)
            withAnimation(.spring(response: 0.3, dampingFraction: 0.35)) { hit = 0; shake = 0 }
            try await pause(Int(230 - 100 * p))
        }

        // A beat, then the last blow drives the stamp home.
        try await pause(260)
        withAnimation(.easeIn(duration: 0.06)) { hit = 1.5; shake = 8 }
        haptics?.stampAndQuench()
        sparksAt = .now
        withAnimation(.spring(response: 0.22, dampingFraction: 0.6)) { stamped = true; heat = 1; flash = 0.35 }
        try await pause(70)
        withAnimation(.spring(response: 0.45, dampingFraction: 0.4)) { hit = 0; shake = 0 }
        withAnimation(.easeOut(duration: 0.6)) { flash = 0 }
        // The quench: it cools for a few seconds while everything else carries on.
        withAnimation(.easeOut(duration: 3.2)) { heat = Self.restingHeat }

        // Records punched in, one hallmark each.
        try await pause(450)
        for i in 0..<min(prs.count, 4) {
            haptics?.hallmark()
            withAnimation(.spring(response: 0.22, dampingFraction: 0.55)) { marks = i + 1 }
            try await pause(300)
        }

        withAnimation(.smooth(duration: 0.5)) { settled = true }

        // The level bar fills from where it was, wrapping round on a level up.
        guard let before = model.pointsBefore, let after = pointsAfter else { return }
        let from = Levels.level(for: before), to = Levels.level(for: after)
        try await pause(350)
        if to > from {
            withAnimation(.easeIn(duration: 0.45)) { shownPoints = Levels.xp(forLevel: from + 1) - 1 }
            try await pause(470)
            haptics?.stampAndQuench()
            withAnimation(.spring(response: 0.35, dampingFraction: 0.5)) { shownPoints = Levels.xp(forLevel: from + 1); leveledUp = true }
            try await pause(200)
        }
        withAnimation(.easeOut(duration: 0.6)) { shownPoints = after }
    }

    private func skip() {
        skipped = true
        haptics?.strike(1)
        finish(animated: true)
    }

    private func finish(animated: Bool) {
        let apply = {
            heat = Self.restingHeat; hit = 0; shake = 0; flash = 0
            strikes = blows; stamped = true; marks = min(prs.count, 4); settled = true
            if let before = model.pointsBefore, let after = pointsAfter {
                shownPoints = after
                leveledUp = Levels.level(for: after) > Levels.level(for: before)
            }
        }
        if animated { withAnimation(.smooth(duration: 0.4), apply) } else { apply() }
    }
}

// MARK: - The metal

/// The billet: hot steel whose colour follows the same ramp as the body map,
/// with oxide scale showing through as it cools, and whatever has been
/// stamped or punched into its face.
private struct Billet: View, Animatable {
    var heat: Double
    var hit: Double
    let xp: Int?
    let marks: [String]

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(heat, hit) }
        set { heat = newValue.first; hit = newValue.second }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        let hot = Heat.color(heat)
        shape
            .fill(LinearGradient(colors: [Heat.color(min(1, heat + 0.12)), hot, Heat.color(max(0, heat - 0.2))],
                                 startPoint: .top, endPoint: .bottom))
            .overlay { OxideScale(cool: 1 - heat).clipShape(shape) }
            // The lit top edge.
            .overlay(alignment: .top) {
                Capsule().fill(.white.opacity(0.08 + 0.22 * heat)).frame(height: 2.5)
                    .padding(.horizontal, 16).padding(.top, 4)
            }
            .overlay {
                if let xp {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("+\(xp)").font(.system(size: 58, weight: .black).width(.compressed))
                        Text("XP").font(.system(size: 22, weight: .black).width(.compressed))
                    }
                    .monospacedDigit()
                    .foregroundStyle(.black.opacity(0.68))
                    // Pressed in, not printed on: a lit lower lip on each letter.
                    .shadow(color: .white.opacity(0.28), radius: 0, x: 0, y: 1.2)
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .padding(.horizontal, 16)
                    .offset(y: marks.isEmpty ? 0 : -9)
                    .transition(.scale(scale: 1.7).combined(with: .opacity))
                }
            }
            .overlay(alignment: .bottomTrailing) {
                HStack(spacing: 5) {
                    ForEach(Array(marks.enumerated()), id: \.offset) { _, symbol in
                        Image(systemName: symbol)
                            .font(.system(size: 10, weight: .black))
                            .frame(width: 22, height: 22)
                            .overlay(Circle().strokeBorder(lineWidth: 1.5))
                            .foregroundStyle(.black.opacity(0.6))
                            .shadow(color: .white.opacity(0.25), radius: 0, x: 0, y: 1)
                            .transition(.scale(scale: 2.2).combined(with: .opacity))
                    }
                }
                .padding(9)
            }
            .shadow(color: hot.opacity(0.85 * heat), radius: 4 + 30 * heat)
            .scaleEffect(x: 1 + 0.05 * hit, y: 1 - 0.09 * hit, anchor: .bottom)
    }
}

/// Dark flecks of scale that show more as the metal cools.
private struct OxideScale: View {
    let cool: Double

    var body: some View {
        Canvas { ctx, size in
            for i in 0..<34 {
                let x = r(i, 1) * size.width, y = r(i, 2) * size.height
                let w = 2.5 + r(i, 3) * 9, h = 2 + r(i, 4) * 4
                ctx.opacity = cool * (0.18 + 0.3 * r(i, 5))
                ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: w, height: h)), with: .color(.black))
            }
        }
        .allowsHitTesting(false)
    }

    private func r(_ i: Int, _ k: Int) -> Double {
        let x = sin(Double(i) * 12.9898 + Double(k) * 78.233) * 43758.5453
        return x - x.rounded(.down)
    }
}

/// The anvil's face: worn steel, lit from the billet above.
private struct Anvil: View {
    var body: some View {
        UnevenRoundedRectangle(topLeadingRadius: 3, bottomLeadingRadius: 10, bottomTrailingRadius: 10, topTrailingRadius: 3, style: .continuous)
            .fill(LinearGradient(colors: [Color(white: 0.27), Color(white: 0.13)], startPoint: .top, endPoint: .bottom))
            .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.16)).frame(height: 1) }
            .accessibilityHidden(true)
    }
}

/// Sparks thrown off the billet on each blow: a short burst that arcs up,
/// falls under gravity and cools through the heat ramp as it goes.
private struct Sparks: View {
    let start: Date?

    var body: some View {
        TimelineView(.animation(paused: start == nil)) { timeline in
            Canvas { ctx, size in
                guard let start else { return }
                let t = timeline.date.timeIntervalSince(start)
                guard t >= 0, t < 1.3 else { return }
                let seed = Int(start.timeIntervalSinceReferenceDate * 10) % 97
                let origin = CGPoint(x: size.width / 2, y: size.height * 0.42)
                ctx.blendMode = .plusLighter
                for i in 0..<26 {
                    let angle = -Double.pi / 2 + (rand(i + seed, 1) - 0.5) * 2.8
                    let speed = 150 + rand(i + seed, 2) * 260
                    let lifespan = 0.45 + rand(i + seed, 3) * 0.7
                    let age = t / lifespan
                    guard age < 1 else { continue }
                    let x = origin.x + (rand(i + seed, 6) - 0.5) * 200 + cos(angle) * speed * t
                    let y = origin.y + sin(angle) * speed * t + 520 * t * t
                    let vy = sin(angle) * speed + 1040 * t
                    let tail = CGPoint(x: x - cos(angle) * speed * 0.03, y: y - vy * 0.03)
                    var path = Path()
                    path.move(to: tail)
                    path.addLine(to: CGPoint(x: x, y: y))
                    ctx.opacity = 1 - age
                    ctx.stroke(path, with: .color(Heat.color(1 - age * 0.7)),
                               style: StrokeStyle(lineWidth: (1 + rand(i + seed, 4) * 1.6) * (1 - age * 0.5), lineCap: .round))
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
