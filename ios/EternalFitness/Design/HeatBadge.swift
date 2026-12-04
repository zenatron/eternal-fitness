import SwiftUI

extension HeatTier {
    /// The colour of steel at this heat.
    var color: Color {
        switch self {
        case .black: Color(uiColor: UIColor(hex: 0x5A524D))
        case .dullRed: Color(uiColor: UIColor(hex: 0x8E2A1B))
        case .cherry: Color(uiColor: UIColor(hex: 0xC8321F))
        case .orange: Color(uiColor: UIColor(hex: 0xEC6A1C))
        case .yellow: Color(uiColor: UIColor(hex: 0xF7B32B))
        case .white: Color(uiColor: UIColor(hex: 0xFFF0C4))
        case .welding: .white
        }
    }

    /// How much light the metal throws: none when black, blazing at welding heat.
    var glow: Double {
        switch self {
        case .black: 0; case .dullRed: 0.25; case .cherry: 0.4; case .orange: 0.55
        case .yellow: 0.7; case .white: 0.85; case .welding: 1
        }
    }

    /// A progress fill in this tier's colour that still shows on a pale card:
    /// the coldest tier borrows dull red, the palest ones a deeper gold.
    var barColor: Color {
        switch self {
        case .black: HeatTier.dullRed.color
        case .white, .welding: Color(uiColor: UIColor(hex: 0xF2A93B))
        default: color
        }
    }

    /// Stamped figures read dark on bright metal and pale on dark metal.
    var stampsLight: Bool { self <= .dullRed }
}

/// A rank's badge: a small cast ingot at that rank's heat, with the level
/// stamped into its face. Not a medal or a shield: the thing a smith pours
/// and works, so the badge is the same material as everything else on the
/// reward screen. The hotter the rank, the more it glows; at welding heat it
/// throws sparks of its own.
struct HeatBadge: View {
    let level: Int
    var size: CGFloat = 44
    /// Stamp the level number into the face.
    var numbered = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var tier: HeatTier { .of(level) }
    private var height: CGFloat { size * 0.68 }

    var body: some View {
        let c = tier.color
        ZStack {
            IngotFront()
                .fill(LinearGradient(colors: [c, c.mix(with: .black, by: 0.3)], startPoint: .top, endPoint: .bottom))
            IngotTop()
                .fill(c.mix(with: .white, by: tier == .welding ? 0 : 0.32))
            // A hairline so pale ingots still have an edge on a pale card.
            IngotOutline()
                .stroke(.black.opacity(0.22), lineWidth: max(0.5, size / 90))
            if numbered {
                Text("\(level)")
                    .font(.system(size: height * 0.5, weight: .black).width(.compressed))
                    .monospacedDigit()
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .foregroundStyle(tier.stampsLight ? Color.white.opacity(0.82) : Color.black.opacity(0.66))
                    .shadow(color: tier.stampsLight ? .black.opacity(0.45) : .white.opacity(0.35), radius: 0, x: 0, y: size / 70)
                    .frame(width: size * 0.72)
                    .offset(y: height * 0.13)
            }
        }
        .frame(width: size, height: height)
        .shadow(color: c.opacity(0.9 * tier.glow), radius: size * 0.22 * tier.glow)
        .overlay {
            if tier == .welding && numbered && !reduceMotion { WeldingSparks().padding(-size * 0.35) }
        }
        .accessibilityElement()
        .accessibilityLabel("Level \(level), \(tier.name)")
    }
}

// A cast ingot seen from a little above: a narrow top face and a front face
// that widens to its base, as ingots are poured to release from the mould.
nonisolated private struct IngotTop: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: r.width * 0.19, y: 0))
            p.addLine(to: CGPoint(x: r.width * 0.81, y: 0))
            p.addLine(to: CGPoint(x: r.width * 0.9, y: r.height * 0.27))
            p.addLine(to: CGPoint(x: r.width * 0.1, y: r.height * 0.27))
            p.closeSubpath()
        }
    }
}

nonisolated private struct IngotFront: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: r.width * 0.1, y: r.height * 0.27))
            p.addLine(to: CGPoint(x: r.width * 0.9, y: r.height * 0.27))
            p.addLine(to: CGPoint(x: r.width, y: r.height))
            p.addLine(to: CGPoint(x: 0, y: r.height))
            p.closeSubpath()
        }
    }
}

nonisolated private struct IngotOutline: Shape {
    func path(in r: CGRect) -> Path {
        var p = IngotTop().path(in: r)
        p.addPath(IngotFront().path(in: r))
        return p
    }
}

/// A few sparks spitting off a welding-heat ingot, forever.
private struct WeldingSparks: View {
    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { ctx, size in
                let t = timeline.date.timeIntervalSinceReferenceDate
                ctx.blendMode = .plusLighter
                for i in 0..<7 {
                    let period = 0.7 + Double(i % 3) * 0.25
                    let phase = (t / period + Double(i) * 0.37).truncatingRemainder(dividingBy: 1)
                    let angle = -Double.pi / 2 + (Double(i) / 6 - 0.5) * 2.2
                    let d = phase * size.width * 0.45
                    let x = size.width / 2 + cos(angle) * d
                    let y = size.height * 0.45 + sin(angle) * d + phase * phase * size.height * 0.3
                    ctx.opacity = 1 - phase
                    ctx.fill(Path(ellipseIn: CGRect(x: x - 1, y: y - 1, width: 2, height: 2)), with: .color(Heat.color(1 - phase * 0.6)))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Every rank, coldest at the bottom like a heat chart, with where you are
/// on it and what earns XP.
struct RanksView: View {
    @Environment(AppModel.self) private var model
    let points: Int

    var body: some View {
        let level = Levels.level(for: points)
        let current = HeatTier.of(level)
        List {
            Section {
                ForEach(HeatTier.allCases.reversed()) { tier in
                    let reached = tier <= current
                    HStack(spacing: 14) {
                        HeatBadge(level: tier == current ? level : tier.minLevel, size: 52, numbered: reached)
                            .opacity(reached ? 1 : 0.42)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(tier.name).font(.body.weight(.semibold))
                                if tier == current {
                                    Text("YOU").font(.caption2.weight(.heavy)).tracking(0.8)
                                        .padding(.horizontal, 6).padding(.vertical, 2)
                                        .background(tier.color.opacity(0.22), in: .capsule)
                                }
                            }
                            Text(range(tier) + " · " + tier.temperature(metric: model.useMetric))
                                .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                        }
                        Spacer()
                        if !reached {
                            Text("\(Levels.xp(forLevel: tier.minLevel) - points) XP")
                                .font(.caption.weight(.medium)).foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                    .padding(.vertical, 4)
                    .accessibilityElement(children: .combine)
                    .listRowBackground(Theme.card)
                }
            } footer: {
                Text("Smiths judged heat by colour long before thermometers. Each rank is a colour steel reaches as it gets hotter, and each takes longer than the last.")
            }
            Section("Earning XP") {
                LabeledContent("Finish a workout", value: "100")
                LabeledContent("Each completed set, up to 25", value: "10")
                LabeledContent("Each new record, up to 5", value: "50")
                LabeledContent("Achievements", value: "50 – 1,000")
            }
            .listRowBackground(Theme.card)
            .monospacedDigit()
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Ranks")
    }

    private func range(_ tier: HeatTier) -> String {
        if let next = tier.nextLevel { return "Levels \(tier.minLevel)–\(next - 1)" }
        return "Level \(tier.minLevel)+"
    }
}
