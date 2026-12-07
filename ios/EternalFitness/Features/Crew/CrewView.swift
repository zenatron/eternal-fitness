import SwiftUI

/// The crew on one forge. Ranks here are metals, and every metal has a heat
/// that melts it; so instead of a podium the page draws a heat scale, with
/// each person set at the height of their level and a line at each metal's
/// melting point. Close races look close and long leads look long, and the
/// next line above you is the rank you forge into next. A card above says
/// the same thing in words; a ranked list below has the exact numbers.
struct CrewView: View {
    @Environment(AppModel.self) private var model
    @State private var board: Leaderboard?
    @State private var error: Error?
    /// Your row in the list has scrolled up out of sight.
    @State private var pastMe = false

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
            ScrollView {
                if let board, !board.leaderboard.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        let me = board.leaderboard.first(where: \.isCurrentUser)
                        ChaseCard(entries: board.leaderboard, me: me)
                            .padding(.top, 8)
                        HeatScale(entries: board.leaderboard, metric: model.useMetric)
                            .padding(.top, 20)
                        Text("Height is level. Each line is the heat that melts that rank's metal; the next one above you is the rank you forge into.")
                            .font(.footnote).foregroundStyle(.secondary)
                            .padding(.horizontal, 4).padding(.top, 8)
                        Text("Everyone")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                            .padding(.horizontal, 4).padding(.top, 28).padding(.bottom, 8)
                            .accessibilityAddTraits(.isHeader)
                        Card(padding: 0) {
                            VStack(spacing: 0) {
                                let rows = board.leaderboard
                                ForEach(Array(rows.enumerated()), id: \.element.id) { i, entry in
                                    // No rule touches your row: it's its own pill.
                                    if i > 0 && !entry.isCurrentUser && !rows[i - 1].isCurrentUser {
                                        Divider().padding(.leading, 62)
                                    }
                                    CrewRow(entry: entry)
                                        .id(entry.id)
                                        .onGeometryChange(for: Bool.self) { geo in
                                            // Gone above the top bar: under 60 pt from the scroll view's top.
                                            entry.isCurrentUser && geo.frame(in: .scrollView).maxY < 60
                                        } action: { past in
                                            if entry.isCurrentUser { withAnimation(.snappy) { pastMe = past } }
                                        }
                                }
                            }
                        }
                        .clipShape(.rect(cornerRadius: 22, style: .continuous))
                        Text("XP comes from finished workouts, the sets in them, records and achievements.")
                            .font(.footnote).foregroundStyle(.secondary)
                            .padding(.horizontal, 4).padding(.top, 10)
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 32)
                } else if let error {
                    LoadFailed(error: error, retry: load)
                } else if board != nil {
                    ContentUnavailableView("No one on the forge yet", systemImage: "flame",
                                           description: Text("Finish a workout and you'll appear here."))
                } else {
                    ProgressView().padding(.top, 80)
                }
            }
            #if DEBUG
            .defaultScrollAnchor(PreviewHarness.scrollAnchor)
            #endif
            // Once you've scrolled past your row, it waits at the bottom; tap to go back to it.
            .safeAreaInset(edge: .bottom) {
                if pastMe, let me = board?.leaderboard.first(where: \.isCurrentUser) {
                    Button { withAnimation(.snappy) { proxy.scrollTo(me.id, anchor: .center) } } label: {
                        CrewRow(entry: me, pinned: true)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.tint(Color.accentColor.opacity(0.18)).interactive(),
                                 in: .rect(cornerRadius: 22, style: .continuous))
                    .padding(.horizontal)
                    .padding(.bottom, 6)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .accessibilityHint("Scrolls back to your place in the list")
                }
            }
            }
            .background(Theme.background)
            .navigationTitle("Crew")
            .refreshable { await load() }
            .task { await load() }
        }
    }

    private func load() async {
        board = model.api.cached("api/leaderboard") ?? board
        do { board = try await model.api.get("api/leaderboard"); error = nil }
        catch { if board == nil { self.error = error } }
    }
}

/// Your race in a sentence: who's ahead, by how much, how many workouts that
/// is at your pace, and who's closing on you.
private struct ChaseCard: View {
    let entries: [Leaderboard.Entry]
    let me: Leaderboard.Entry?

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 4) {
                if let me {
                    let ahead = entries.first { $0.rank == me.rank - 1 }
                    let behind = entries.first { $0.rank == me.rank + 1 }
                    Text("\(ordinal(me.rank)) in the crew · \(MetalTier.of(me.level).name)")
                        .font(.subheadline).foregroundStyle(.secondary)
                    if let ahead {
                        Text("\((ahead.points - me.points).formatted()) XP to pass \(firstName(ahead))")
                            .font(.title3.weight(.semibold))
                    } else if entries.count > 1 {
                        Text("You lead the crew").font(.title3.weight(.semibold))
                    } else {
                        Text("Just you so far").font(.title3.weight(.semibold))
                    }
                    if ahead != nil || behind != nil {
                        RaceBar(behind: behind, me: me, ahead: ahead, name: firstName)
                            .padding(.vertical, 10)
                    }
                    let detail = [ahead.flatMap { pace(gap: $0.points - me.points) },
                                  behind.map { "\(firstName($0)) is \((me.points - $0.points).formatted()) XP behind you." }]
                        .compactMap { $0 }.joined(separator: " ")
                    if !detail.isEmpty {
                        Text(detail).font(.subheadline).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    Text("Finish a workout to join the crew.").font(.headline)
                }
            }
        }
        // Forge light along the card's lower edge.
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(LinearGradient(colors: [.clear, Heat.color(0.55).opacity(0.5), Heat.color(0.85).opacity(0.9)],
                                             startPoint: .top, endPoint: .bottom), lineWidth: 1)
        }
        .background {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Heat.color(0.7).opacity(0.25)).blur(radius: 18).offset(y: 10)
        }
        .accessibilityElement(children: .combine)
    }

    /// Your own average XP per workout, once there are enough to average.
    private func pace(gap: Int) -> String? {
        guard let me, me.totalWorkouts >= 3, me.points > 0 else { return nil }
        let n = Int(ceil(Double(gap) / (Double(me.points) / Double(me.totalWorkouts))))
        return "About \(n) \(n == 1 ? "workout" : "workouts") at your pace."
    }

    private func firstName(_ e: Leaderboard.Entry) -> String {
        e.name?.split(separator: " ").first.map(String.init) ?? "the next spot"
    }

    private func ordinal(_ n: Int) -> String {
        let f = NumberFormatter(); f.numberStyle = .ordinal
        return f.string(from: n as NSNumber) ?? "#\(n)"
    }
}

/// You on a short track between whoever is just behind and just ahead, at
/// their real distances in XP. The stretch you've covered glows.
private struct RaceBar: View {
    let behind: Leaderboard.Entry?
    let me: Leaderboard.Entry
    let ahead: Leaderboard.Entry?
    let name: (Leaderboard.Entry) -> String

    var body: some View {
        let lo = Double(behind?.points ?? me.points - max(1, (ahead?.points ?? me.points + 100) - me.points))
        let hi = Double(ahead?.points ?? me.points + max(1, me.points - (behind?.points ?? me.points - 100)))
        let f = CGFloat((Double(me.points) - lo) / max(1, hi - lo))
        VStack(spacing: 6) {
            GeometryReader { geo in
                let w = geo.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(.quaternaryLabel)).frame(height: 4)
                    Capsule().fill(LinearGradient(colors: [Heat.color(0.35), Heat.color(0.75), Heat.color(0.95)],
                                                  startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(4, w * f), height: 4)
                        .shadow(color: Heat.color(0.8).opacity(0.7), radius: 5)
                    if let behind { dot(MetalTier.of(behind.level).accent, size: 14).position(x: 7, y: 12) }
                    if let ahead { dot(MetalTier.of(ahead.level).accent, size: 14).position(x: w - 7, y: 12) }
                    dot(Color.accentColor, size: 22)
                        .shadow(color: Heat.color(0.8), radius: 8)
                        .position(x: min(w - 11, max(11, w * f)), y: 12)
                }
            }
            .frame(height: 24)
            HStack {
                Text(behind.map { "\(name($0)) · \(Format.compact(Double($0.points)))" } ?? "")
                Spacer()
                Text(ahead.map { "\(name($0)) · \(Format.compact(Double($0.points)))" } ?? "")
            }
            .font(.caption2.weight(.medium))
            .foregroundStyle(.secondary)
            .monospacedDigit()
        }
        .accessibilityHidden(true)
    }

    private func dot(_ color: Color, size: CGFloat) -> some View {
        Circle().fill(color).overlay { Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1) }
            .frame(width: size, height: size)
    }
}

/// The scale: a heat stem up the left, glowing hotter with height; a dashed
/// line where each metal melts; everyone set at their level, with a short
/// leader to their name when names would otherwise collide.
private struct HeatScale: View {
    let entries: [Leaderboard.Entry]
    let metric: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppModel.self) private var model
    @State private var risen = false

    private let rowGap: CGFloat = 40
    private let inset: CGFloat = 18
    private let stemX: CGFloat = 14

    /// Level plus progress through it, so two people on one level still part.
    private func height(_ e: Leaderboard.Entry) -> Double {
        Double(e.level) + Levels.progress(points: e.points)
    }

    private var bounds: ClosedRange<Double> {
        let hs = entries.map(height)
        let top = hs.max() ?? 2, bottom = hs.min() ?? 1
        // Reach up to the next rank above the leader, and down to the lowest person's own rank.
        let next = Double(MetalTier.of(Int(top)).nextLevel ?? Int(top) + 2)
        let floor = Double(MetalTier.of(Int(bottom)).minLevel)
        return (floor - 0.6)...max(next + 0.6, top + 1)
    }

    private var tiers: [MetalTier] {
        MetalTier.allCases.filter { bounds.contains(Double($0.minLevel)) }
    }

    /// Who gets a name: the top three, you, and whoever is just either side
    /// of you. Everyone else is a dot at their true height, so a big crew
    /// doesn't bury the scale in labels pushed far from where they belong.
    private var named: [Leaderboard.Entry] {
        let myRank = entries.first(where: \.isCurrentUser)?.rank
        return entries.filter { e in
            e.rank <= 3 || e.isCurrentUser || myRank.map { abs(e.rank - $0) == 1 } == true
        }
    }

    var body: some View {
        let named = named
        let total = max(320, CGFloat(named.count) * rowGap + 80)
        GeometryReader { geo in
            let width = geo.size.width
            let y: (Double) -> CGFloat = { h in
                inset + (total - 2 * inset) * CGFloat(1 - (h - bounds.lowerBound) / (bounds.upperBound - bounds.lowerBound))
            }
            let labels = layout(named.map { y(height($0)) }, total: total)
            ZStack(alignment: .topLeading) {
                // Each rank's band, washed in its metal from the stem outward.
                ForEach(tiers) { tier in
                    let lower = y(Double(tier.minLevel))
                    let upper = tier.nextLevel.map { y(Double($0)) } ?? inset
                    LinearGradient(colors: [tier.accent.opacity(0.16), tier.accent.opacity(0.02)],
                                   startPoint: .leading, endPoint: .trailing)
                        .frame(width: width - stemX, height: max(0, lower - max(inset, upper)))
                        .offset(x: stemX, y: max(inset, upper))
                }
                Embers(height: total, inset: inset, stemX: stemX)
                stem(total: total, y: y)
                let shown = labelled(tiers.map { ($0, y(Double($0.minLevel))) })
                ForEach(tiers) { tier in
                    meltLine(tier, y: y(Double(tier.minLevel)), width: width, label: shown.contains(tier))
                }
                // The unnamed: small dots on the stem, at their real heights.
                ForEach(entries.filter { e in !named.contains(e) }) { e in
                    Circle().fill(MetalTier.of(e.level).accent.opacity(0.85))
                        .overlay { Circle().strokeBorder(Theme.background, lineWidth: 1.5) }
                        .frame(width: 8, height: 8)
                        .position(x: stemX, y: risen ? y(height(e)) : total - inset)
                }
                ForEach(Array(named.enumerated()), id: \.element.id) { i, e in
                    let trueY = y(height(e))
                    let labelY = labels[i]
                    // Leader from the stem to the name.
                    Path { p in
                        p.move(to: CGPoint(x: stemX + 6, y: trueY))
                        p.addLine(to: CGPoint(x: 40, y: labelY))
                    }
                    .stroke(Color(.tertiaryLabel), lineWidth: 1)
                    .opacity(risen ? 1 : 0)
                    Circle().fill(MetalTier.of(e.level).accent)
                        .overlay { Circle().strokeBorder(Theme.background, lineWidth: 2) }
                        .frame(width: 12, height: 12)
                        .position(x: stemX, y: risen ? trueY : total - inset)
                    marker(e)
                        .frame(width: 230, alignment: .leading)
                        .position(x: 42 + 115, y: risen ? labelY : total - inset)
                        .opacity(risen ? 1 : 0)
                }
            }
        }
        .frame(height: total)
        .onAppear {
            guard !risen else { return }
            if reduceMotion { risen = true } else {
                withAnimation(.spring(duration: 0.9, bounce: 0.15).delay(0.15)) { risen = true }
            }
        }
        .overlay(alignment: .bottomTrailing) {
            let hidden = entries.count - named.count
            if hidden > 0 {
                Text("+\(hidden) more as dots · all in the list below")
                    .font(.caption2).foregroundStyle(.secondary)
                    .offset(y: 18)
            }
        }
        .padding(.bottom, entries.count > named.count ? 14 : 0)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Crew heat scale")
        .accessibilityValue(summary)
    }

    /// The stem's colour climbs the forge ramp with the metals' own heats.
    private func stem(total: CGFloat, y: (Double) -> CGFloat) -> some View {
        // Dull at the bottom, white-hot at the top: hotter metals sit higher.
        let low = MetalTier.of(Int(bounds.lowerBound)).heat, high = MetalTier.of(Int(bounds.upperBound)).heat
        var stops: [Gradient.Stop] = []
        for step in 0...10 {
            let f = Double(step) / 10
            let heat: Double = 0.1 + 0.9 * (low + (high - low) * f) / max(high, 0.01)
            stops.append(Gradient.Stop(color: Forge.ramp(heat), location: CGFloat(1 - f)))
        }
        stops.reverse()
        return Capsule()
            .fill(LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom))
            .frame(width: 4, height: total - 2 * inset + 12)
            .shadow(color: Heat.color(0.8).opacity(0.35), radius: 6)
            .position(x: stemX, y: total / 2)
    }

    /// Which lines get their name: top down, any label that would land on
    /// the one above it gives way. Your next rank always keeps its label.
    private func labelled(_ lines: [(MetalTier, CGFloat)]) -> Set<MetalTier> {
        var kept: [CGFloat] = []
        var out = Set<MetalTier>()
        if let mine = myNextTier, let line = lines.first(where: { $0.0 == mine }) { out.insert(mine); kept.append(line.1) }
        for (tier, y) in lines.sorted(by: { $0.1 < $1.1 }) where tier != myNextTier {
            if kept.allSatisfy({ abs($0 - y) >= 16 }) { out.insert(tier); kept.append(y) }
        }
        return out
    }

    private func meltLine(_ tier: MetalTier, y: CGFloat, width: CGFloat, label: Bool) -> some View {
        let isMyNext = myNextTier == tier
        return ZStack(alignment: .topTrailing) {
            Path { p in
                p.move(to: CGPoint(x: stemX + 10, y: 0))
                p.addLine(to: CGPoint(x: width, y: 0))
            }
            .stroke(isMyNext ? AnyShapeStyle(.tint) : AnyShapeStyle(tier.accent.opacity(0.7)),
                    style: StrokeStyle(lineWidth: isMyNext ? 1.5 : 1, dash: [4, 4]))
            .shadow(color: isMyNext ? Heat.color(0.7).opacity(0.8) : .clear, radius: 4)
            Text(lineLabel(tier, mine: isMyNext))
                .opacity(label ? 1 : 0)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(isMyNext ? AnyShapeStyle(.tint) : AnyShapeStyle(tier.accent))
                .monospacedDigit()
                .offset(y: -15)
        }
        .frame(width: width, height: 1, alignment: .topLeading)
        .offset(y: y)
    }

    private func marker(_ e: Leaderboard.Entry) -> some View {
        HStack(spacing: 8) {
            MetalInitials(name: e.name ?? "?", tier: MetalTier.of(e.level), size: 30, me: e.isCurrentUser)
            Text(e.isCurrentUser ? "You" : firstName(e))
                .font(.subheadline.weight(e.isCurrentUser ? .bold : .medium))
                .foregroundStyle(e.isCurrentUser ? AnyShapeStyle(.tint) : AnyShapeStyle(Color(.label)))
                .lineLimit(1)
            Text(Format.compact(Double(e.points)))
                .font(.figure(.subheadline, weight: .semibold))
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }

    private var myNextTier: MetalTier? {
        guard let me = entries.first(where: \.isCurrentUser) else { return nil }
        return MetalTier(rawValue: MetalTier.of(me.level).rawValue + 1)
    }

    private func lineLabel(_ tier: MetalTier, mine: Bool) -> String {
        let heat = tier.celsius.map { c in metric ? "\(c.formatted()) °C" : "\(Int((Double(c) * 9 / 5 + 32).rounded()).formatted()) °F" }
        let base = [tier.name, heat].compactMap { $0 }.joined(separator: " · ")
        return mine ? "Next for you: \(base)" : base
    }

    /// Names keep at least one row apart, pushed down from the top, then
    /// back up if the last would fall off the bottom.
    private func layout(_ desired: [CGFloat], total: CGFloat) -> [CGFloat] {
        let order = desired.indices.sorted { desired[$0] < desired[$1] }
        var placed = desired
        var last = -CGFloat.infinity
        for i in order { placed[i] = max(desired[i], last + 34); last = placed[i] }
        var limit = total - inset
        for i in order.reversed() { placed[i] = min(placed[i], limit); limit = placed[i] - 34 }
        return placed
    }

    private func firstName(_ e: Leaderboard.Entry) -> String {
        e.name?.split(separator: " ").first.map(String.init) ?? "Someone"
    }

    private var summary: String {
        named.map { e in
            "\(e.isCurrentUser ? "You" : firstName(e)), level \(e.level), \(MetalTier.of(e.level).name)"
        }.joined(separator: "; ")
    }
}

private struct CrewRow: View {
    let entry: Leaderboard.Entry
    /// Floating at the bottom: its own glass carries the highlight.
    var pinned = false
    /// Gold, silver, bronze for the top three.
    private var medal: Color? {
        switch entry.rank {
        case 1: Color(red: 0.85, green: 0.65, blue: 0.10)
        case 2: Color(red: 0.64, green: 0.66, blue: 0.70)
        case 3: Color(red: 0.80, green: 0.50, blue: 0.20)
        default: nil
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            Text("\(entry.rank)")
                .font(.figure(.title2, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(medal.map { c in AnyShapeStyle(LinearGradient(colors: [c.mix(with: .white, by: 0.55), c],
                                                                              startPoint: .top, endPoint: .bottom)) }
                                 ?? AnyShapeStyle(Color(.secondaryLabel)))
                .shadow(color: (medal ?? .clear).opacity(0.5), radius: 4)
                .frame(width: 26)
            MetalBadge(level: entry.level, size: 32, animated: false)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.isCurrentUser ? "You" : (entry.name ?? "Someone"))
                    .font(.body.weight(.semibold))
                    .foregroundStyle(entry.isCurrentUser ? AnyShapeStyle(.tint) : AnyShapeStyle(Color(.label)))
                Text("\(MetalTier.of(entry.level).name) · level \(entry.level) · \(Format.count(entry.totalWorkouts, "workout"))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Text(entry.points.formatted())
                .font(.figure(.headline, weight: .semibold))
                .monospacedDigit()
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background {
            // Inset from the card by 6 pt, its corners concentric with the
            // card's (22 − 6 = 16), so it sits inside rather than fighting it.
            if entry.isCurrentUser && !pinned {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(.tint.opacity(0.14))
                    .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.tint.opacity(0.55), lineWidth: 1) }
                    .padding(6)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Initials cast in the person's metal: a gradient disc of their rank's
/// colour, and for you a pulsing ring of forge light.
private struct MetalInitials: View {
    let name: String
    let tier: MetalTier
    let size: CGFloat
    let me: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let letters = name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined()
        Text(letters.isEmpty ? "?" : letters.uppercased())
            .font(.system(size: size * 0.38, weight: .heavy))
            .foregroundStyle(tier.onAccent)
            .frame(width: size, height: size)
            .background {
                Circle().fill(RadialGradient(colors: [tier.accent.mix(with: .white, by: 0.45), tier.accent, tier.accent.mix(with: .black, by: 0.35)],
                                             center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: size * 0.75))
            }
            .overlay { Circle().strokeBorder(.white.opacity(0.25), lineWidth: 0.5) }
            .background {
                if me {
                    // The repeat lives on the ring alone. Started with
                    // withAnimation, it caught the name rising into place
                    // too and set the whole marker bobbing for ever.
                    Circle().stroke(Color.accentColor, lineWidth: 2)
                        .phaseAnimator(reduceMotion ? [false] : [false, true]) { ring, out in
                            ring.scaleEffect(out ? 1.65 : 1.1).opacity(out ? 0 : 0.9)
                        } animation: { out in out ? .easeOut(duration: 1.6) : .linear(duration: 0) }
                    Circle().stroke(Color.accentColor, lineWidth: 2).scaleEffect(1.12)
                }
            }
            .shadow(color: me ? Heat.color(0.75).opacity(0.7) : tier.accent.opacity(0.35), radius: me ? 8 : 4)
            .accessibilityHidden(true)
    }
}

/// Sparks rising off the forge along the stem: born at the bottom, drifting
/// up and a little out, cooling from yellow-white to dull red as they go.
private struct Embers: View {
    let height: CGFloat
    let inset: CGFloat
    let stemX: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if !reduceMotion {
            TimelineView(.animation(minimumInterval: 1 / 30)) { t in
                Canvas { context, size in
                    let now = t.date.timeIntervalSinceReferenceDate
                    for i in 0..<36 {
                        let seed = Double(i) * 12.9898
                        let r = { (k: Double) in (sin(seed * k) * 43758.5453).truncatingRemainder(dividingBy: 1).magnitude }
                        let period = 3.5 + r(1.3) * 3
                        let p = ((now / period) + r(2.1)).truncatingRemainder(dividingBy: 1)
                        let y = height - inset - p * (height - 2 * inset)
                        let x = stemX + CGFloat(sin(now * (0.6 + r(3.7)) + seed) * 6) + CGFloat(r(5.3) * 46 * p)
                        let heat = 1 - p * 0.8
                        let d = CGFloat(2 + r(7.1) * 2.6) * CGFloat(1 - p * 0.5)
                        let rect = CGRect(x: x - d / 2, y: y - d / 2, width: d, height: d)
                        context.opacity = (1 - p) * 0.9
                        context.addFilter(.blur(radius: 0.4))
                        context.fill(Path(ellipseIn: rect), with: .color(Heat.color(heat)))
                    }
                }
            }
            .frame(height: height)
            .blendMode(.plusLighter)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

struct Initials: View {
    let name: String
    var size: CGFloat = 36

    var body: some View {
        let letters = name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined()
        Text(letters.isEmpty ? "?" : letters.uppercased())
            .font(.system(size: size * 0.4, weight: .bold))
            .frame(width: size, height: size)
            .background(Theme.cardRaised, in: .circle)
            .accessibilityHidden(true)
    }
}
