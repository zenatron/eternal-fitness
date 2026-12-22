import SwiftUI

/// What the workout earned, forged in front of you. A cold billet sits on the
/// anvil and takes one blow for every set you finished, heating from grey
/// steel to yellow-white as it goes. Each blow beats more XP into it, as much
/// as that stretch of sets earned; the last blow stamps the total home, each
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
    /// The figure on the metal, climbing blow by blow to the total.
    @State private var shownXP = 0
    @State private var sparksAt: Date?
    @State private var stamped = false
    @State private var flash = 0.0
    @State private var marks = 0
    @State private var settled = false
    @State private var skipped = false
    @State private var shownPoints: Int?
    @State private var leveledUp = false
    @State private var warmth = 0.0
    @State private var rankedUp = false
    /// id → definition, so "prs_bronze" reads as its real name and tier.
    @State private var definitions: [String: AchievementsPayload.Achievement] = [:]

    /// The metal cools to the heat of your rank: a new lifter's billet ends a
    /// dull glow, a veteran's stays bright. Never fully black, so the stamp
    /// still has light to read by.
    private var restingHeat: Double {
        guard let after = pointsAfter else { return 0.5 }
        return max(0.28, MetalTier.of(Levels.level(for: after)).heat)
    }
    private var tierBefore: MetalTier? { model.pointsBefore.map { MetalTier.of(Levels.level(for: $0)) } }
    private var tierAfter: MetalTier? { pointsAfter.map { MetalTier.of(Levels.level(for: $0)) } }

    private var target: Double { result.totalAwarded ?? result.workoutXP ?? 0 }
    /// Records that beat a best you already had. A first-ever lift only sets
    /// the mark, so it isn't celebrated as a record or paid for one.
    private var prs: [CompletionResult.NewPR] { (result.newPRs ?? []).filter { $0.baseline != true } }
    private var unlocked: [String] { result.achievements?.newAchievements ?? [] }
    private var duplicate: Bool { result.deduplicated == true && result.workoutXP == nil }
    private var sets: Int { model.lastSessionTotals?.sets ?? 0 }
    /// One blow per set, kept between 3 and 12 so it never drags.
    private var blows: Int { min(12, max(3, sets)) }
    private var pointsAfter: Int? { model.pointsBefore.map { $0 + Int(target) } }

    /// The XP showing after each blow. The workout's own XP is shared out by
    /// the volume of the sets each blow stands for, so heavy sets hit harder;
    /// whatever records and badges add comes on the final stamp.
    private var climb: [Int] {
        let base = Double(min(Int(target), Int(result.workoutXP ?? target)))
        let volumes = model.lastSessionRecap?.marks.map(\.volume) ?? []
        var weights = Array(repeating: 1.0, count: blows)
        if volumes.count >= blows, volumes.reduce(0, +) > 0 {
            weights = (0..<blows).map { j in
                volumes[(j * volumes.count / blows)..<((j + 1) * volumes.count / blows)].reduce(0, +)
            }
        }
        let total = weights.reduce(0, +)
        var running = 0.0
        return weights.map { w in running += w; return Int((base * running / max(total, 1)).rounded()) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Space.l) {
                    if duplicate {
                        Text("This workout was already saved.").font(.title3.weight(.semibold))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, Space.xl)
                    } else {
                        forge
                    }
                    if settled || duplicate { details.transition(.opacity.combined(with: .move(edge: .bottom))) }
                }
                .padding(.horizontal)
                .padding(.bottom, Space.xl)
            }
            #if DEBUG
            .defaultScrollAnchor(PreviewHarness.scrollAnchor)
            #endif
            .background(Theme.background)
            .navigationTitle("Workout saved")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .environment(\.colorScheme, .dark)
        .task {
            guard !unlocked.isEmpty else { return }
            let cached: AchievementsPayload? = model.api.cached("api/user/achievements")
            if let payload = cached {
                definitions = Dictionary(payload.achievements.values.joined().map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            }
            if let payload: AchievementsPayload = try? await model.api.get("api/user/achievements") {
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
                Billet(heat: heat, hit: hit, xp: strikes > 0 ? shownXP : nil, stamped: stamped,
                       marks: prs.prefix(marks).map { Self.icon($0.type) })
                    .frame(width: 270, height: 108)
                    .overlay { Sparks(start: sparksAt).padding(-160) }
                    .zIndex(1)
                Anvil().frame(width: 330, height: 30)
                tally.padding(.top, Space.l)
            }
            .padding(.bottom, Space.s)
            // The flash comes off the metal, so it is brightest there and has no edge.
            RadialGradient(colors: [.white.opacity(flash), .white.opacity(flash * 0.35), .clear],
                           center: UnitPoint(x: 0.5, y: 0.55), startRadius: 0, endRadius: 200)
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.3),
                                             .init(color: .black, location: 0.75), .init(color: .clear, location: 1)],
                                     startPoint: .top, endPoint: .bottom))
                .blendMode(.plusLighter).allowsHitTesting(false)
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
        HStack(spacing: Space.m) {
            HStack(spacing: Space.xs) {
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
        if rankedUp, let tier = tierAfter, !duplicate {
            RankUpCard(tier: tier, level: Levels.level(for: pointsAfter ?? 0), metric: model.useMetric, animate: !reduceMotion && !voiceOver)
                .transition(.scale(scale: 0.6, anchor: .top).combined(with: .opacity))
        }
        if let totals = model.lastSessionTotals {
            HStack {
                Figure(value: Format.duration(seconds: totals.seconds), label: "time")
                Figure(value: "\(totals.sets)", label: totals.sets == 1 ? "set" : "sets")
                if totals.volume > 0 {
                    Figure(value: Format.volumeFigure(totals.volume), label: Format.unit(model.useMetric) + " lifted")
                }
            }
            .padding(.horizontal, Space.xs)
        }
        if let watch = model.workout.lastWatchWorkout, watch.activeCalories != nil || watch.avgHeartRate != nil {
            HStack {
                if let kcal = watch.activeCalories { Figure(value: "\(Int(kcal.rounded()))", label: "kcal") }
                if let avg = watch.avgHeartRate { Figure(value: "\(Int(avg.rounded()))", label: "avg bpm") }
                if let max = watch.maxHeartRate { Figure(value: "\(Int(max.rounded()))", label: "max bpm") }
            }
            .padding(.horizontal, Space.xs)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("From Apple Watch")
        }
        if let watch = model.workout.lastWatchWorkout, let activity = watch.activity, activity.isCardio,
           watch.distance != nil || watch.elevationGain != nil {
            let metric = model.useMetric
            HStack {
                if let meters = watch.distance {
                    let text = CardioFormat.distance(meters, metric: metric, swim: activity == .poolSwim).split(separator: " ")
                    Figure(value: String(text.first ?? ""), label: String(text.last ?? ""))
                }
                if let meters = watch.distance, watch.activeSeconds > 0,
                   let pace = CardioFormat.pace(meters / watch.activeSeconds, style: activity.pace, metric: metric) {
                    let text = pace.split(separator: " ")
                    Figure(value: String(text.first ?? ""), label: String(text.dropFirst().joined(separator: " ")))
                }
                if let gain = watch.elevationGain {
                    Figure(value: CardioFormat.climb(gain, metric: metric), label: "climb")
                }
            }
            .padding(.horizontal, Space.xs)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("From Apple Watch: cardio")
        }
        if !prs.isEmpty { records }
        if let recap = model.lastSessionRecap, !duplicate {
            RecapSections(recap: recap, records: Set(prs.map(\.exerciseName)), sessionId: result.session?.id)
        }
        if !unlocked.isEmpty { achievements }
        if !model.lastSessionHeat.isEmpty { heatCard }
    }

    private func levelBar(before: Int) -> some View {
        let points = shownPoints ?? before
        let level = Levels.level(for: points)
        let tier = MetalTier.of(level)
        let next = Levels.xp(forLevel: level + 1)
        return VStack(alignment: .leading, spacing: Space.m) {
            HStack(spacing: Space.m) {
                MetalBadge(level: level, size: 48)
                    .id(level)
                    .transition(.scale(scale: 1.8).combined(with: .opacity))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: Space.s) {
                        Text("Level \(level)").font(.figure(.title3))
                            .contentTransition(.numericText(value: Double(level)))
                        if leveledUp {
                            Text("LEVEL UP")
                                .font(.caption2.weight(.heavy)).tracking(1)
                                .padding(.horizontal, Space.s).padding(.vertical, 3)
                                .background(tier.accent, in: .capsule)
                                .foregroundStyle(tier.onAccent)
                                .transition(.scale(scale: 0.4).combined(with: .opacity))
                        }
                    }
                    Text(tier.name + " · " + tier.meltingPoint(metric: model.useMetric))
                        .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
                Spacer(minLength: 0)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.1))
                    Capsule()
                        .fill(LinearGradient(colors: [tier.accent.mix(with: .black, by: 0.25), tier.accent], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(10, geo.size.width * Levels.progress(points: points)))
                        .shadow(color: tier.accent.opacity(0.5), radius: 5)
                }
            }
            .frame(height: 10)
            HStack {
                Text("\(points.formatted()) XP").monospacedDigit()
                Spacer()
                Text("\(max(0, next - points)) to level \(level + 1)")
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(points)))
            }
            .font(.caption.weight(.medium)).foregroundStyle(.secondary)
        }
        .padding(Space.l)
        .background(Theme.card, in: .rect(cornerRadius: Radius.card, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var records: some View {
        Card {
            VStack(alignment: .leading, spacing: Space.m) {
                Text(prs.count == 1 ? "New record" : "\(prs.count) new records")
                    .font(.headline).foregroundStyle(Theme.award)
                ForEach(prs, id: \.self) { pr in
                    HStack(spacing: Space.m) {
                        // The same mark that was punched into the billet.
                        Image(systemName: Self.icon(pr.type))
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(Theme.award)
                            .frame(width: 34, height: 34)
                            .overlay(Circle().strokeBorder(Theme.award.opacity(0.6), lineWidth: 1.5))
                        VStack(alignment: .leading, spacing: 2) {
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
            VStack(alignment: .leading, spacing: Space.l) {
                Label(unlocked.count == 1 ? "Achievement unlocked" : "\(unlocked.count) achievements unlocked", systemImage: "rosette")
                    .font(.headline).foregroundStyle(Theme.award)
                ForEach(unlocked, id: \.self) { id in
                    if let a = definitions[id] {
                        HStack(spacing: Space.l) {
                            StrikeToken(tier: a.tierValue, size: 48, delay: Double(unlocked.firstIndex(of: id) ?? 0) * 0.45)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(a.name) · \(a.tierValue.name)").font(.body.weight(.semibold))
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
            VStack(alignment: .leading, spacing: Space.m) {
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
            withAnimation(.snappy(duration: 0.16)) {
                strikes = i
                shownXP = climb[i - 1]
            }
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
        withAnimation(.spring(response: 0.22, dampingFraction: 0.6)) { stamped = true; shownXP = Int(target); heat = 1; flash = 0.35 }
        try await pause(70)
        withAnimation(.spring(response: 0.45, dampingFraction: 0.4)) { hit = 0; shake = 0 }
        withAnimation(.easeOut(duration: 0.6)) { flash = 0 }
        // The quench: it cools for a few seconds while everything else carries on.
        withAnimation(.easeOut(duration: 3.2)) { heat = restingHeat }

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

        // A new heat: the billet flares to it and the new rank is cast.
        if let a = tierBefore, let b = tierAfter, b > a {
            try await pause(650)
            haptics?.stampAndQuench()
            sparksAt = .now
            withAnimation(.easeOut(duration: 0.12)) { flash = 0.45; heat = 1 }
            withAnimation(.spring(response: 0.5, dampingFraction: 0.62)) { rankedUp = true }
            try await pause(120)
            withAnimation(.easeOut(duration: 0.8)) { flash = 0 }
            withAnimation(.easeOut(duration: 2.4)) { heat = restingHeat }
        }
    }

    private func skip() {
        skipped = true
        haptics?.strike(1)
        finish(animated: true)
    }

    private func finish(animated: Bool) {
        let apply = {
            heat = restingHeat; hit = 0; shake = 0; flash = 0
            strikes = blows; shownXP = Int(target); stamped = true; marks = min(prs.count, 4); settled = true
            if let before = model.pointsBefore, let after = pointsAfter {
                shownPoints = after
                leveledUp = Levels.level(for: after) > Levels.level(for: before)
                rankedUp = MetalTier.of(Levels.level(for: after)) > MetalTier.of(Levels.level(for: before))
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
    /// Struck but not yet stamped, the figure is still soft: shallower, and
    /// it swells on each blow as the number climbs.
    let stamped: Bool
    let marks: [String]

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(heat, hit) }
        set { heat = newValue.first; hit = newValue.second }
    }

    /// How far the metal has cooled past where dark stamped figures still read.
    private var pale: Double { min(1, max(0, (0.42 - heat) / 0.14)) }
    /// Dark on glowing metal; on dull metal the stamp catches light instead.
    private var stampInk: Color { Color.black.opacity(0.68).mix(with: .white.opacity(0.7), by: pale) }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
        let hot = Heat.color(heat)
        shape
            .fill(LinearGradient(colors: [Heat.color(min(1, heat + 0.12)), hot, Heat.color(max(0, heat - 0.2))],
                                 startPoint: .top, endPoint: .bottom))
            .overlay { OxideScale(cool: 1 - heat).clipShape(shape) }
            // The lit top edge.
            .overlay(alignment: .top) {
                Capsule().fill(.white.opacity(0.08 + 0.22 * heat)).frame(height: 2.5)
                    .padding(.horizontal, Space.l).padding(.top, Space.xs)
            }
            .overlay {
                if let xp {
                    HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                        Text("+\(xp)").font(.system(size: 58, weight: .black).width(.compressed))
                            .contentTransition(.numericText(value: Double(xp)))
                        Text("XP").font(.system(size: 22, weight: .black).width(.compressed))
                    }
                    .monospacedDigit()
                    .foregroundStyle(stampInk.opacity(stamped ? 1 : 0.62))
                    .scaleEffect(stamped ? 1 : 1 + 0.06 * hit)
                    // Pressed in, not printed on: a lit lower lip on each letter.
                    .shadow(color: .white.opacity(0.28 * (1 - pale)), radius: 0, x: 0, y: 1.2)
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .padding(.horizontal, Space.l)
                    .offset(y: marks.isEmpty ? 0 : -9)
                    .transition(.scale(scale: 1.7).combined(with: .opacity))
                }
            }
            .overlay(alignment: .bottomTrailing) {
                HStack(spacing: Space.xs) {
                    ForEach(Array(marks.enumerated()), id: \.offset) { _, symbol in
                        Image(systemName: symbol)
                            .font(.system(size: 10, weight: .black))
                            .frame(width: 22, height: 22)
                            .overlay(Circle().strokeBorder(lineWidth: 1.5))
                            .foregroundStyle(stampInk)
                            .shadow(color: .white.opacity(0.25 * (1 - pale)), radius: 0, x: 0, y: 1)
                            .transition(.scale(scale: 2.2).combined(with: .opacity))
                    }
                }
                .padding(Space.s)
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

// MARK: - A new rank

/// Shown when a workout carries you into a hotter rank: the new badge, large,
/// cast in with a flash, and what the rank is called.
private struct RankUpCard: View {
    let tier: MetalTier
    let level: Int
    let metric: Bool
    let animate: Bool
    @State private var cast = false

    var body: some View {
        HStack(spacing: Space.l) {
            MetalBadge(level: level, size: 92)
                .scaleEffect(cast ? 1 : 1.6)
                .brightness(cast ? 0 : 0.6)
                .padding(.vertical, Space.s)
            VStack(alignment: .leading, spacing: 3) {
                Text("NEW RANK").font(.caption2.weight(.heavy)).tracking(1.4).foregroundStyle(tier.accent)
                Text(tier.name).font(.figure(.largeTitle)).lineLimit(1).minimumScaleFactor(0.6)
                Text(Self.line(tier, metric: metric))
                    .font(.footnote).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(Space.l)
        .background {
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .fill(Theme.card)
                .overlay(alignment: .leading) {
                    RadialGradient(colors: [tier.accent.opacity(0.35), .clear],
                                   center: UnitPoint(x: 0.18, y: 0.5), startRadius: 4, endRadius: 190)
                }
                .clipShape(.rect(cornerRadius: Radius.card, style: .continuous))
        }
        .overlay {
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .strokeBorder(tier.accent.opacity(0.45), lineWidth: 1)
        }
        .onAppear {
            if animate { withAnimation(.spring(response: 0.45, dampingFraction: 0.55).delay(0.05)) { cast = true } } else { cast = true }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("New rank: \(tier.name), level \(level)")
    }

    static func line(_ tier: MetalTier, metric: Bool) -> String {
        let melts = tier.meltingPoint(metric: metric)
        if let next = tier.nextLevel {
            return "\(tier.name) \(melts). \(MetalTier.of(next).name) is next, at level \(next)."
        }
        return "Neutron-star matter: no forge on Earth can melt it. The top of the scale."
    }
}
