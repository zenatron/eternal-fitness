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
}

/// A rank's badge. Each metal is drawn as what it really is or is made into:
/// a bead of gallium, a bismuth hopper crystal, a plumb bob, a magnesium
/// spool, a can, a bell, bullion, a turbine, a Damascus blade, an anodised
/// titanium jewel, an iridium meteorite, an osmium cube bending the grid under
/// it, white-hot tungsten crystals, cracked carbide and a neutron star. They
/// grow livelier up the ladder: the low ranks sit still, gold catches the
/// light, the turbine spins, and the top ranks burn and throw sparks.
///
/// The artwork comes from tools/badges (see BadgeArt.swift); the symbol and
/// level are set here, at the same size on every badge.
struct MetalBadge: View {
    let level: Int
    var size: CGFloat = 44
    /// Stamp the level number into the badge.
    var numbered = true
    /// Let the badge move: spin, glow, spark. Small badges and Reduce Motion stay still.
    var animated = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var tier: MetalTier { .of(level) }

    var body: some View {
        let art = tier.art
        Group {
            if animated && !reduceMotion && size >= 44 && art.moves {
                TimelineView(.animation) { timeline in
                    BadgeFace(art: art, level: level, size: size, numbered: numbered,
                              time: timeline.date.timeIntervalSinceReferenceDate)
                }
            } else {
                BadgeFace(art: art, level: level, size: size, numbered: numbered, time: nil)
            }
        }
        .frame(width: size, height: size)
        .accessibilityElement()
        .accessibilityLabel("Level \(level), \(tier.name)")
    }
}

/// A badge's artwork as tools/badges/export.py writes it: image layers in
/// drawing order, then the parts the app draws itself. Positions and sizes
/// are fractions of the badge's square.
nonisolated struct BadgeArt: Sendable {
    nonisolated struct Layer: Sendable {
        let image: String
        let motion: Motion
    }

    nonisolated enum Motion: Sendable {
        case still
        case spin(x: Double, y: Double, period: Double)
        case breathe(period: Double)
        case flicker(period: Double)
        case ripple(x: Double, y: Double, period: Double, delay: Double)
    }

    /// Where a line of lettering sits: its centre, cap size, ink and the shear
    /// for lettering on a face seen at an angle.
    nonisolated struct Stamp: Sendable {
        let x, y, size: Double
        let fill: UInt32
        let opacity: Double
        let shadow: UInt32
        let shadowOpacity, shadowOffset, skew: Double
    }

    nonisolated struct Glint: Sendable {
        let x, y, size, delay: Double
        let color: UInt32
    }

    nonisolated struct Spark: Sendable {
        let x, y, r, dx, dy, period, delay: Double
        let color: UInt32
        let ember: Bool
    }

    /// A band of light that runs across the metal, inside the mask image.
    nonisolated struct Sweep: Sendable {
        let mask: String
        let points: [CGPoint]
        let from, to: CGVector
        let opacity: Double
        let color: UInt32
    }

    let layers: [Layer]
    let symbol: String
    let symbolStamp: Stamp
    let numberStamp: Stamp
    let glints: [Glint]
    let sparks: [Spark]
    let sweep: Sweep?

    var moves: Bool {
        sweep != nil || !glints.isEmpty || !sparks.isEmpty
            || layers.contains { if case .still = $0.motion { false } else { true } }
    }
}

/// One frame of a badge: still when `time` is nil.
private struct BadgeFace: View {
    let art: BadgeArt
    let level: Int
    let size: CGFloat
    let numbered: Bool
    let time: Double?

    var body: some View {
        ZStack {
            ForEach(art.layers.indices, id: \.self) { i in
                layer(art.layers[i])
            }
            if let time {
                if let sweep = art.sweep {
                    Canvas { ctx, sz in drawSweep(sweep, in: &ctx, size: sz, time: time) }
                        .mask(Image(sweep.mask).resizable().interpolation(.high))
                }
                if !art.sparks.isEmpty || !art.glints.isEmpty {
                    Canvas { ctx, sz in
                        for s in art.sparks { drawSpark(s, in: &ctx, size: sz, time: time) }
                        for g in art.glints { drawGlint(g, in: &ctx, size: sz, time: time) }
                    }
                }
            }
            stamp(art.symbol, art.symbolStamp)
            if numbered { stamp("\(level)", art.numberStamp) }
        }
        .frame(width: size, height: size)
        .allowsHitTesting(false)
    }

    @ViewBuilder private func layer(_ l: BadgeArt.Layer) -> some View {
        let image = Image(l.image).resizable().interpolation(.high).frame(width: size, height: size)
        switch l.motion {
        case .still:
            image
        case let .spin(x, y, period):
            image.rotationEffect(.degrees(frac((time ?? 0) / period) * 360), anchor: UnitPoint(x: x, y: y))
        case let .breathe(period):
            image.opacity(time.map { 0.75 + 0.25 * cos(2 * .pi * $0 / period) } ?? 1)
        case let .flicker(period):
            image.opacity(time.map { flicker(frac($0 / period)) } ?? 1)
        case let .ripple(x, y, period, delay):
            // Ripples only exist in motion; a still badge leaves the grid calm.
            if let time {
                let e = easeOut(frac((time - delay) / period))
                image.scaleEffect(0.15 + 0.85 * e, anchor: UnitPoint(x: x, y: y)).opacity(0.9 * (1 - e))
            }
        }
    }

    private func stamp(_ text: String, _ s: BadgeArt.Stamp) -> some View {
        let width = size * 0.7
        let font = Font.system(size: size * s.size, weight: .heavy).width(.compressed)
        return ZStack {
            if s.shadowOpacity > 0 {
                Text(text).foregroundStyle(hex(s.shadow).opacity(s.shadowOpacity)).offset(y: size * s.shadowOffset)
            }
            Text(text).foregroundStyle(hex(s.fill).opacity(s.opacity))
        }
        .font(font)
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .frame(width: width)
        // Shear about the centre, as the lettering on a face seen at an angle.
        .transformEffect(CGAffineTransform(a: 1, b: s.skew, c: 0, d: 1, tx: 0, ty: -s.skew * width / 2))
        .position(x: size * s.x, y: size * s.y)
    }

    private func drawSweep(_ s: BadgeArt.Sweep, in ctx: inout GraphicsContext, size sz: CGSize, time: Double) {
        let p = frac(time / 3.4)
        guard p < 0.55 else { return }
        let e = easeInOut(p / 0.55)
        let dx = (s.from.dx + (s.to.dx - s.from.dx) * e) * sz.width
        let dy = (s.from.dy + (s.to.dy - s.from.dy) * e) * sz.height
        var path = Path()
        path.addLines(s.points.map { CGPoint(x: $0.x * sz.width + dx, y: $0.y * sz.height + dy) })
        path.closeSubpath()
        ctx.fill(path, with: .color(hex(s.color).opacity(s.opacity)))
    }

    private func drawSpark(_ s: BadgeArt.Spark, in ctx: inout GraphicsContext, size sz: CGSize, time: Double) {
        let p = frac((time - s.delay) / s.period)
        let rise = s.ember ? 0.1 : 0.12
        let travel = s.ember ? p : easeOut(p)
        let alpha = p < rise ? p / rise : 1 - (p - rise) / (1 - rise)
        let x = (s.x + s.dx * travel) * sz.width, y = (s.y + s.dy * travel) * sz.height
        let r = s.r * sz.width
        ctx.opacity = alpha
        ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(hex(s.color)))
        ctx.opacity = 1
    }

    /// A four-point star that flares, turns and fades: the light catching an edge.
    private func drawGlint(_ g: BadgeArt.Glint, in ctx: inout GraphicsContext, size sz: CGSize, time: Double) {
        let p = frac((time - g.delay) / 3.6)
        guard p > 0.72 else { return }
        let q = p < 0.84 ? easeInOut((p - 0.72) / 0.12) : 1 - easeInOut((p - 0.84) / 0.16)
        let c = CGPoint(x: g.x * sz.width, y: g.y * sz.height)
        let s = g.size * sz.width
        var star = Path()
        star.move(to: CGPoint(x: 0, y: -s))
        star.addQuadCurve(to: CGPoint(x: s, y: 0), control: .zero)
        star.addQuadCurve(to: CGPoint(x: 0, y: s), control: .zero)
        star.addQuadCurve(to: CGPoint(x: -s, y: 0), control: .zero)
        star.addQuadCurve(to: CGPoint(x: 0, y: -s), control: .zero)
        let k = 0.2 + 0.8 * q
        let t = CGAffineTransform(translationX: c.x, y: c.y).rotated(by: .pi / 4 * q).scaledBy(x: k, y: k)
        ctx.opacity = q
        ctx.fill(star.applying(t), with: .color(hex(g.color)))
        ctx.opacity = 1
    }

    private func hex(_ v: UInt32) -> Color { Color(uiColor: UIColor(hex: v)) }
}

private func frac(_ v: Double) -> Double { v - v.rounded(.down) }
private func easeOut(_ t: Double) -> Double { 1 - pow(1 - t, 2.2) }
private func easeInOut(_ t: Double) -> Double { t < 0.5 ? 2 * t * t : 1 - pow(-2 * t + 2, 2) / 2 }

/// Iridium's trail: bright, dips, comes back.
private func flicker(_ p: Double) -> Double {
    let keys: [(Double, Double)] = [(0, 1), (0.3, 0.55), (0.6, 0.9), (1, 1)]
    for i in 1..<keys.count where p <= keys[i].0 {
        let (p0, v0) = keys[i - 1], (p1, v1) = keys[i]
        return v0 + (v1 - v0) * easeInOut((p - p0) / (p1 - p0))
    }
    return 1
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
                        MetalBadge(level: tier == current ? level : tier.minLevel, size: 52, numbered: reached, animated: reached)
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
                            VStack(alignment: .trailing, spacing: 0) {
                                Text("\((Levels.xp(forLevel: tier.minLevel) - points).formatted()) XP")
                                    .font(.caption.weight(.medium)).monospacedDigit()
                                Text("to go").font(.caption2)
                            }
                            .foregroundStyle(.secondary)
                            .fixedSize()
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
                LabeledContent("Each exercise that beats its best, up to 4", value: "25")
                LabeledContent("Achievements", value: "50 – 10,000")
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
