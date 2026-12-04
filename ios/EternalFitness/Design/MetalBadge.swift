import SwiftUI

extension MetalTier {
    /// The metal's own colour.
    var color: Color {
        let hex: UInt32 = [
            0xC9D1D6, 0xB98FC4, 0x6E7378, 0xDADAD3, 0xB4B9BE, 0xB07A3A, 0xE0B341, 0x8C8A80,
            0x5F6266, 0x7D86B0, 0xDCD8CB, 0x8FA6BF, 0x55595E, 0x34363B, 0xE6EEFF,
        ][rawValue]
        return Color(uiColor: UIColor(hex: hex))
    }

    /// The metal's colour as a bar, label or capsule fill, tuned to the card
    /// behind it: the silvery metals darken on a pale card so they don't
    /// vanish, and the dark ones lighten on a dark card for the same reason.
    var accent: Color {
        let (light, dark): (UInt32, UInt32) = switch self {
        case .gallium: (0x8D9396, 0xC9D1D6)
        case .lead: (0x6E7378, 0x9AA0A6)
        case .magnesium: (0x99998F, 0xDADAD3)
        case .aluminium: (0x7E8286, 0xB4B9BE)
        case .damascus: (0x5F6266, 0x9A9EA3)
        case .iridium: (0x9A978E, 0xDCD8CB)
        case .tungsten: (0x55595E, 0x8C9096)
        case .carbide: (0x4A4D55, 0x8A8F99)
        case .neutronium: (0x6C7CFF, 0xAFC0FF)
        case .bismuth: (0xA477B0, 0xC9A2D4)
        case .bronze: (0xA06C2F, 0xC48A45)
        case .gold: (0xC99A25, 0xE0B341)
        case .inconel: (0x7A786E, 0xA8A699)
        case .titanium: (0x6B74A3, 0x98A1CC)
        case .osmium: (0x6F88A6, 0x9DB3CC)
        }
        return Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }

    /// Text on an accent-filled capsule: white on the darker accents, black on the rest.
    var onAccent: Color {
        Color(uiColor: UIColor { traits in
            let darkMode = traits.userInterfaceStyle == .dark
            let lightText: [MetalTier] = darkMode ? [.titanium] : [.lead, .damascus, .titanium, .tungsten, .carbide, .neutronium, .aluminium, .gallium]
            return lightText.contains(self) ? .white : .black
        })
    }

    /// Stamped figures and capsule text read pale on dark metal, dark on bright.
    var stampsLight: Bool { [.lead, .damascus, .titanium, .tungsten, .carbide].contains(self) }
}

/// A rank's badge: a small cast ingot of that rank's metal with the level
/// stamped into its face. Each metal has its own finish, so the ranks read
/// apart at a glance even where the colours are close: bismuth's rainbow
/// oxide, Damascus's water pattern, titanium's anodised blue, carbide's
/// facets. Neutronium glows and spits sparks.
struct MetalBadge: View {
    let level: Int
    var size: CGFloat = 44
    /// Stamp the level number into the face.
    var numbered = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var tier: MetalTier { .of(level) }
    private var height: CGFloat { size * 0.68 }

    var body: some View {
        let c = tier.color
        ZStack {
            IngotFront()
                .fill(LinearGradient(colors: [c.mix(with: .white, by: 0.12), c, c.mix(with: .black, by: 0.32)],
                                     startPoint: .top, endPoint: .bottom))
            IngotFinish(tier: tier).clipShape(IngotFront())
            IngotTop()
                .fill(c.mix(with: .white, by: tier == .neutronium ? 0.6 : 0.3))
            IngotFinish(tier: tier, top: true).clipShape(IngotTop())
            // A hairline so pale ingots still have an edge on a pale card.
            IngotOutline()
                .stroke(.black.opacity(0.22), lineWidth: max(0.5, size / 90))
            if numbered {
                Text("\(level)")
                    .font(.system(size: height * 0.5, weight: .black).width(.compressed))
                    .monospacedDigit()
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .foregroundStyle(tier.stampsLight ? Color.white.opacity(0.85) : Color.black.opacity(0.66))
                    .shadow(color: tier.stampsLight ? .black.opacity(0.45) : .white.opacity(0.35), radius: 0, x: 0, y: size / 70)
                    .frame(width: size * 0.72)
                    .offset(y: height * 0.13)
            }
        }
        .frame(width: size, height: height)
        .shadow(color: tier == .neutronium ? Color(uiColor: UIColor(hex: 0x8FA0FF)).opacity(0.9) : .clear,
                radius: size * 0.22)
        .overlay {
            if tier == .neutronium && numbered && !reduceMotion { StarSparks().padding(-size * 0.35) }
        }
        .accessibilityElement()
        .accessibilityLabel("Level \(level), \(tier.name)")
    }
}

/// The surface of each metal, drawn over its base colour.
private struct IngotFinish: View {
    let tier: MetalTier
    var top = false

    var body: some View {
        switch tier {
        case .bismuth:
            // The oxide skin on bismuth crystals: pink, gold, teal, violet.
            LinearGradient(colors: [hex(0xF0A6C8), hex(0xF3D27A), hex(0x7FD6C9), hex(0x8E7CE0), hex(0xF0A6C8)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .opacity(top ? 0.75 : 0.6)
                .blendMode(.overlay)
        case .titanium:
            // Anodised: the oxide layer turns it blue to violet to straw.
            LinearGradient(colors: [hex(0x4E6BD8), hex(0x9A6BD8), hex(0xD8B86B)], startPoint: .leading, endPoint: .trailing)
                .opacity(0.45)
                .blendMode(.overlay)
        case .damascus:
            WaterPattern().opacity(top ? 0.35 : 0.5)
        case .carbide:
            Facets().opacity(top ? 0.5 : 0.9)
        case .neutronium:
            RadialGradient(colors: [.white, hex(0xC9D3FF), hex(0x7A86E8)], center: .center, startRadius: 0, endRadius: 40)
                .opacity(0.9)
        case .gold, .bronze:
            Sheen(strength: 0.45)
        default:
            Sheen(strength: 0.3)
        }
    }

    private func hex(_ v: UInt32) -> Color { Color(uiColor: UIColor(hex: v)) }
}

/// A diagonal band of reflected light, so the ingot reads as polished metal.
private struct Sheen: View {
    let strength: Double

    var body: some View {
        LinearGradient(stops: [.init(color: .clear, location: 0.25), .init(color: .white.opacity(strength), location: 0.42),
                               .init(color: .clear, location: 0.6)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
            .blendMode(.screen)
    }
}

/// Damascus steel's banding: wavy light and dark layers folded together.
private struct WaterPattern: View {
    var body: some View {
        Canvas { ctx, size in
            let bands = 7
            for i in 0..<bands {
                var p = Path()
                let y0 = size.height * (Double(i) + 0.5) / Double(bands)
                p.move(to: CGPoint(x: 0, y: y0))
                for step in 1...24 {
                    let x = size.width * Double(step) / 24
                    let y = y0 + sin(x / size.width * .pi * 3 + Double(i) * 1.3) * size.height * 0.06
                    p.addLine(to: CGPoint(x: x, y: y))
                }
                ctx.stroke(p, with: .color(i.isMultiple(of: 2) ? .white : .black), lineWidth: max(0.6, size.height / 22))
            }
        }
    }
}

/// Carbide's crystalline facets: flat planes catching light at different angles.
private struct Facets: View {
    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            let planes: [([CGPoint], Double)] = [
                ([CGPoint(x: 0, y: 0), CGPoint(x: w * 0.45, y: 0), CGPoint(x: w * 0.25, y: h)], 0.16),
                ([CGPoint(x: w * 0.45, y: 0), CGPoint(x: w * 0.7, y: h), CGPoint(x: w * 0.25, y: h)], 0.05),
                ([CGPoint(x: w * 0.45, y: 0), CGPoint(x: w, y: 0), CGPoint(x: w * 0.7, y: h)], 0.24),
            ]
            for (points, light) in planes {
                var p = Path()
                p.addLines(points)
                p.closeSubpath()
                ctx.fill(p, with: .color(.white.opacity(light)))
            }
        }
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

/// Blue-white sparks spitting off a neutronium ingot, forever.
private struct StarSparks: View {
    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { ctx, size in
                let t = timeline.date.timeIntervalSinceReferenceDate
                ctx.blendMode = .plusLighter
                for i in 0..<8 {
                    let period = 0.7 + Double(i % 3) * 0.25
                    let phase = (t / period + Double(i) * 0.37).truncatingRemainder(dividingBy: 1)
                    let angle = Double(i) / 8 * 2 * .pi + t * 0.3
                    let d = (0.25 + phase * 0.25) * size.width
                    let x = size.width / 2 + cos(angle) * d
                    let y = size.height / 2 + sin(angle) * d * 0.7
                    ctx.opacity = 1 - phase
                    ctx.fill(Path(ellipseIn: CGRect(x: x - 1, y: y - 1, width: 2, height: 2)),
                             with: .color(Color(uiColor: UIColor(hex: 0xD6DEFF))))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Every rank, hardest to melt at the top, with where you are on it and what
/// earns XP.
struct RanksView: View {
    @Environment(AppModel.self) private var model
    let points: Int

    var body: some View {
        let level = Levels.level(for: points)
        let current = MetalTier.of(level)
        List {
            Section {
                ForEach(MetalTier.allCases.reversed()) { tier in
                    let reached = tier <= current
                    HStack(spacing: 14) {
                        MetalBadge(level: tier == current ? level : tier.minLevel, size: 52, numbered: reached)
                            .opacity(reached ? 1 : 0.42)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(tier.name).font(.body.weight(.semibold))
                                if tier == current {
                                    Text("YOU").font(.caption2.weight(.heavy)).tracking(0.8)
                                        .padding(.horizontal, 6).padding(.vertical, 2)
                                        .background(tier.accent.opacity(0.22), in: .capsule)
                                }
                            }
                            Text(range(tier) + " · " + tier.meltingPoint(metric: model.useMetric))
                                .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                        }
                        Spacer()
                        if !reached {
                            Text("\((Levels.xp(forLevel: tier.minLevel) - points).formatted()) XP")
                                .font(.caption.weight(.medium)).foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                    .padding(.vertical, 4)
                    .accessibilityElement(children: .combine)
                    .listRowBackground(Theme.card)
                }
            } footer: {
                Text(model.useMetric
                     ? "Each rank is a metal, in order of the heat it takes to melt it. Gallium melts in your hand; carbide holds out to nearly 4,000°C. Each rank takes at least as long as the one before."
                     : "Each rank is a metal, in order of the heat it takes to melt it. Gallium melts in your hand; carbide holds out to over 7,000°F. Each rank takes at least as long as the one before.")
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

    private func range(_ tier: MetalTier) -> String {
        guard let next = tier.nextLevel else { return "Level \(tier.minLevel)+" }
        return next - 1 == tier.minLevel ? "Level \(tier.minLevel)" : "Levels \(tier.minLevel)–\(next - 1)"
    }
}
