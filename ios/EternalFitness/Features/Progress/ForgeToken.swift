import SwiftUI

// MARK: - Tiers

/// Achievement tiers are the life of something made: ore dug out of the
/// ground, smelted into an ingot, rolled into a billet, hammered into a
/// forging (a horseshoe), finished as a masterwork, then handed down
/// (heirloom), surviving the ages (relic), lasting forever (eternal). Ranks
/// are already metals; tiers are what becomes of the metal, so the two never
/// share a name. A tier is difficulty: it pays the same XP in every category.
///
/// Raw values are the server's tier keys, kept so stored achievements match.
enum Tier: String, CaseIterable {
    case ore = "bronze", ingot = "silver", billet = "gold", forging = "platinum", masterwork = "diamond"
    case heirloom = "legendary", relic = "mythic", eternal = "eternal"

    var name: String {
        switch self {
        case .ore: "Ore"; case .ingot: "Ingot"; case .billet: "Billet"
        case .forging: "Forging"; case .masterwork: "Masterwork"
        case .heirloom: "Heirloom"; case .relic: "Relic"; case .eternal: "Eternal"
        }
    }

    var index: Int { Tier.allCases.firstIndex(of: self) ?? 0 }

    /// Each colour is what that stage looks like: rust and earth, molten
    /// amber, quench blue, cherry heat, temper colours, verdigris patina,
    /// old bone and gold leaf, a flame in the dark.
    var palette: (hl: RGB, mid: RGB, deep: RGB, glow: RGB) {
        switch self {
        case .ore: (RGB(0xf2a072), RGB(0xa8502a), RGB(0x2e140a), RGB(0xd2571f))
        case .ingot: (RGB(0xffe6a6), RGB(0xe9a032), RGB(0x5c2f08), RGB(0xff9d2e))
        case .billet: (RGB(0xb8ecff), RGB(0x3f86c4), RGB(0x0c2238), RGB(0x3aa8ff))
        case .forging: (RGB(0xffb59a), RGB(0xd83a1f), RGB(0x3e0b05), RGB(0xff4a22))
        case .masterwork: (RGB(0xfbf8ff), RGB(0xa798e6), RGB(0x241d4d), RGB(0x9c7cff))
        case .heirloom: (RGB(0xc8f7e6), RGB(0x2fa384), RGB(0x072a22), RGB(0x2ee0b0))
        case .relic: (RGB(0xfffaf0), RGB(0xcdb98f), RGB(0x3e2f17), RGB(0xf3d58a))
        case .eternal: (RGB(0x4a3486), RGB(0x160f2e), RGB(0x040209), RGB(0xffb15c))
        }
    }

    /// Toward the highlight, or white where the face is dark (Eternal).
    private var light: RGB { palette.hl.luminance > 0.5 ? palette.hl : .white }

    var color: Color { palette.glow.mix(light, 0.15).color }

    /// For text: pulled toward the label colour so it clears 4.5:1 on a card.
    var ink: Color { palette.glow.mix(light, 0.45).color }
}

/// A colour that can be mixed while drawing.
struct RGB: Sendable {
    var r, g, b: Double
    init(_ hex: Int) { r = Double((hex >> 16) & 0xff) / 255; g = Double((hex >> 8) & 0xff) / 255; b = Double(hex & 0xff) / 255 }
    init(r: Double, g: Double, b: Double) { self.r = r; self.g = g; self.b = b }
    func mix(_ o: RGB, _ t: Double) -> RGB { RGB(r: r + (o.r - r) * t, g: g + (o.g - g) * t, b: b + (o.b - b) * t) }
    var color: Color { Color(red: r, green: g, blue: b) }
    func color(_ opacity: Double) -> Color { Color(red: r, green: g, blue: b, opacity: opacity) }
    var luminance: Double { 0.3 * r + 0.59 * g + 0.11 * b }
    static let white = RGB(r: 1, g: 1, b: 1), black = RGB(r: 0, g: 0, b: 0)
}

// MARK: - The token

/// A struck token: the tier's piece raised on a coloured face, the edge
/// showing how it was made (rough cast, plain bevel, reeded, hammered, a
/// temper rim). Unearned it's a dark blank with the piece cold inside; the
/// one you're working toward carries a ring in its colour.
///
/// Earned tokens are alive: a light sweeps each in turn, ore glints, the
/// ingot's seam still glows from the pour and drips, the billet frosts, the
/// forging throws sparks, the masterwork's temper rim turns. Reduce Motion
/// keeps the finish and stops the movement; tokens off screen don't tick.
struct ForgeToken: View {
    enum State: Equatable { case struck, next(Double), blank }
    let tier: Tier
    let state: State
    var size: CGFloat = 32
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @SwiftUI.State private var onScreen = true

    var body: some View {
        Group {
            if state == .struck {
                TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion || !onScreen)) { t in
                    art(time: reduceMotion ? nil : t.date.timeIntervalSinceReferenceDate)
                }
            } else {
                art(time: nil)
            }
        }
        .frame(width: size, height: size)
        .onScrollVisibilityChange(threshold: 0.01) { onScreen = $0 }
        .accessibilityHidden(true)
    }

    /// The canvas overhangs the coin so the halo and sparks aren't clipped.
    private func art(time: Double?) -> some View {
        let pad = size * 0.32
        return Canvas { ctx, _ in
            ctx.translateBy(x: pad, y: pad)
            ctx.scaleBy(x: size / 100, y: size / 100)
            TokenArt(tier: tier, scale: size / 100, time: time).draw(state, in: &ctx)
        }
        .frame(width: size + pad * 2, height: size + pad * 2)
    }
}

/// Draws a token in a 100-point coin. Everything here mirrors the workshop
/// mockups (tools/forge-tiers/gen2.py) so the app matches what was signed off.
private struct TokenArt {
    let tier: Tier
    let scale: CGFloat
    let time: Double?
    private let c = CGPoint(x: 50, y: 50)

    private var p: (hl: RGB, mid: RGB, deep: RGB, glow: RGB) { tier.palette }
    private func circle(_ r: CGFloat, _ center: CGPoint = CGPoint(x: 50, y: 50)) -> Path {
        Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
    }
    /// 0...1 through a repeating cycle.
    private func phase(_ period: Double, delay: Double = 0) -> Double? {
        time.map { (($0 + delay) / period).truncatingRemainder(dividingBy: 1) }
    }

    func draw(_ state: ForgeToken.State, in ctx: inout GraphicsContext) {
        switch state {
        case .struck: struck(&ctx)
        case .blank: blank(&ctx)
        case .next(let progress): blank(&ctx); ring(progress, &ctx)
        }
    }

    // MARK: Unearned

    private func blank(_ ctx: inout GraphicsContext) {
        ctx.fill(circle(46), with: .color(Color(red: 0.06, green: 0.055, blue: 0.05)))
        ctx.stroke(circle(46), with: .color(.white.opacity(0.06)), lineWidth: 1)
        var cold = ctx
        cold.opacity = 0.75
        // The piece, unlit, a little smaller than when struck.
        cold.translateBy(x: 50, y: 50); cold.scaleBy(x: 0.86, y: 0.86); cold.translateBy(x: -50, y: -50)
        piece(&cold, cold: true)
    }

    private func ring(_ progress: Double, _ ctx: inout GraphicsContext) {
        let r: CGFloat = 42
        ctx.stroke(circle(r), with: .color(.white.opacity(0.10)), lineWidth: 6)
        guard progress > 0.005 else { return }
        var arc = Path()
        arc.addArc(center: c, radius: r, startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * progress), clockwise: false)
        var glow = ctx
        glow.addFilter(.blur(radius: 3 * scale))
        glow.stroke(arc, with: .color(p.glow.color(0.45)), style: StrokeStyle(lineWidth: 10, lineCap: .round))
        ctx.stroke(arc, with: .linearGradient(Gradient(colors: [p.hl.color, p.glow.color]), startPoint: .zero, endPoint: CGPoint(x: 100, y: 100)),
                   style: StrokeStyle(lineWidth: 6, lineCap: .round))
        // The ember at the tip, on the ring's own circle.
        let a = (-90 + 360 * progress) * .pi / 180
        let tip = CGPoint(x: 50 + cos(a) * r, y: 50 + sin(a) * r)
        var halo = ctx
        halo.addFilter(.blur(radius: 2.5 * scale))
        halo.fill(circle(7, tip), with: .color(p.glow.color(0.55)))
        ctx.fill(circle(3.6, tip), with: .color(.white))
    }

    // MARK: Earned

    private func struck(_ ctx: inout GraphicsContext) {
        halo(&ctx)
        rim(&ctx)
        // Face.
        ctx.fill(circle(41), with: .radialGradient(Gradient(stops: [.init(color: p.hl.color, location: 0), .init(color: p.mid.color, location: 0.45),
                                                                    .init(color: p.deep.color, location: 1)]),
                                                   center: CGPoint(x: 38.5, y: 33.6), startRadius: 0, endRadius: 70))
        var face = ctx
        face.clip(to: circle(41))
        if tier == .masterwork { sheen(&face) }
        var relief = face
        relief.addFilter(.shadow(color: p.deep.color(0.9), radius: 1.3 * scale, x: 0, y: 1.8 * scale))
        piece(&relief, cold: false)
        life(&face)
        sweep(&face)
        ctx.stroke(circle(41), with: .color(.black.opacity(0.45)), lineWidth: 1.4)
        ctx.stroke(circle(40, CGPoint(x: 50, y: 51)), with: .color(.white.opacity(0.18)), lineWidth: 0.7)
        if tier == .forging { sparks(&ctx) }
        if tier == .eternal { embers(&ctx) }
    }

    private func halo(_ ctx: inout GraphicsContext) {
        let breath = phase(4).map { 0.5 + 0.5 * sin($0 * 2 * .pi) } ?? 0.5
        let r: CGFloat = (scale < 0.48 ? 56 : 64) * (1 + 0.06 * breath)
        var h = ctx
        h.opacity = 0.75 + 0.25 * breath
        h.fill(circle(r), with: .radialGradient(Gradient(stops: [.init(color: p.glow.color(0.55), location: 0.55), .init(color: p.glow.color(0), location: 1)]),
                                                center: c, startRadius: 0, endRadius: r))
    }

    private func rim(_ ctx: inout GraphicsContext) {
        let dark = p.deep.mix(.black, 0.25), lit = p.mid.mix(p.hl, 0.35)
        switch tier {
        case .ore:  // rough cast, rock-edged, rust-flecked
            var rough = Path()
            for (i, r) in Self.oreEdge.enumerated() {
                let a = Double(i) / Double(Self.oreEdge.count) * 2 * .pi
                let pt = CGPoint(x: 50 + cos(a) * r, y: 50 + sin(a) * r)
                i == 0 ? rough.move(to: pt) : rough.addLine(to: pt)
            }
            rough.closeSubpath()
            ctx.fill(rough, with: .linearGradient(Gradient(colors: [p.mid.mix(p.hl, 0.2).color, dark.color]), startPoint: .zero, endPoint: CGPoint(x: 100, y: 100)))
            for f in Self.oreFlecks {
                ctx.fill(circle(f.r, CGPoint(x: 50 + cos(f.a) * f.d, y: 50 + sin(f.a) * f.d)), with: .color(Color(red: 0.1, green: 0.05, blue: 0.02).opacity(0.6)))
            }
        case .ingot:  // smooth bevel, the pour seam still glowing
            ctx.fill(circle(47), with: .linearGradient(Gradient(colors: [lit.color, dark.color]), startPoint: CGPoint(x: 50, y: 3), endPoint: CGPoint(x: 50, y: 97)))
            let breath = phase(3.2).map { 0.35 + 0.65 * (0.5 - 0.5 * cos($0 * 2 * .pi)) } ?? 0.8
            var glow = ctx
            glow.opacity = breath
            glow.addFilter(.blur(radius: 1.5 * scale))
            glow.stroke(circle(42.3), with: .color(RGB(0xff9d2e).color), lineWidth: 2.4)
            var seam = ctx
            seam.opacity = breath
            seam.stroke(circle(42.3), with: .color(RGB(0xffcf6a).color), lineWidth: 1.6)
        case .billet:  // reeded, cold blue steel
            ctx.fill(circle(47), with: .color(dark.color))
            for i in 0..<64 {
                let a = Double(i) / 64 * 2 * .pi
                let k = max(0, -sin(a + 0.7))
                var tick = Path()
                tick.move(to: CGPoint(x: 50 + cos(a) * 42.6, y: 50 + sin(a) * 42.6))
                tick.addLine(to: CGPoint(x: 50 + cos(a) * 46.6, y: 50 + sin(a) * 46.6))
                ctx.stroke(tick, with: .color(p.mid.mix(p.hl, k).color(0.35 + 0.6 * k)), lineWidth: 1)
            }
        case .forging:  // hammered facets, hot at the edge
            for i in 0..<14 {
                let a0 = Double(i) / 14 * 2 * .pi, a1 = Double(i + 1) / 14 * 2 * .pi
                let k = 0.5 + 0.5 * cos((a0 + a1) / 2 + 2.3)
                var w = Path()
                w.move(to: c)
                w.addLine(to: CGPoint(x: 50 + cos(a0) * 47.5, y: 50 + sin(a0) * 47.5))
                w.addLine(to: CGPoint(x: 50 + cos(a1) * 47.5, y: 50 + sin(a1) * 47.5))
                w.closeSubpath()
                ctx.fill(w, with: .color(p.deep.mix(p.mid, 0.6).mix(p.hl, k * 0.55).color))
                ctx.stroke(w, with: .color(p.deep.color), lineWidth: 0.5)
            }
        case .heirloom:  // an engraved band of leaves, worn bright where hands held it
            ctx.fill(circle(47.5), with: .color(p.deep.mix(p.mid, 0.45).color))
            for i in 0..<24 {
                let a = Double(i) / 24 * 2 * .pi, k = 0.5 + 0.5 * cos(a + 2.3)
                var leaf = ctx
                leaf.translateBy(x: 50 + cos(a) * 44.3, y: 50 + sin(a) * 44.3)
                leaf.rotate(by: .radians(a + .pi / 2 + 0.61))
                leaf.fill(Path(ellipseIn: CGRect(x: -2.6, y: -1.1, width: 5.2, height: 2.2)), with: .color(p.mid.mix(p.hl, k * 0.8).color(0.5 + 0.5 * k)))
            }
            let breath = phase(3.2).map { 0.35 + 0.65 * (0.5 - 0.5 * cos($0 * 2 * .pi)) } ?? 0.7
            ctx.stroke(circle(41.8), with: .color(p.hl.color(0.7 * breath)), lineWidth: 0.8)
        case .relic:  // a worn, notched old edge, gold leaf in the cuts
            var edge = Path()
            for i in 0..<40 {
                let a0 = Double(i) / 40 * 2 * .pi, a1 = Double(i + 1) / 40 * 2 * .pi, r: CGFloat = i % 2 == 0 ? 47.5 : 44.6
                let p0 = CGPoint(x: 50 + cos(a0) * r, y: 50 + sin(a0) * r), p1 = CGPoint(x: 50 + cos(a1) * r, y: 50 + sin(a1) * r)
                i == 0 ? edge.move(to: p0) : edge.addLine(to: p0)
                edge.addLine(to: p1)
            }
            edge.closeSubpath()
            ctx.fill(edge, with: .linearGradient(Gradient(colors: [RGB(0xf6dc8e).color, RGB(0xb8913f).color, RGB(0x4a3518).color]),
                                                 startPoint: .zero, endPoint: CGPoint(x: 100, y: 100)))
            ctx.stroke(circle(42.2), with: .color(RGB(0xf6dc8e).color), lineWidth: 0.9)
        case .eternal:  // a ring of every heat colour, always turning
            var ring = ctx
            ring.translateBy(x: 50, y: 50); ring.rotate(by: .degrees((time ?? 0) * 40)); ring.translateBy(x: -50, y: -50)
            let stops = [RGB(0xff3d6e), RGB(0xff8a3d), RGB(0xffd36b), RGB(0x7cf0ff), RGB(0x8a6bff), RGB(0xff3d6e)]
            let n = 96
            for i in 0..<n {
                let a0 = Double(i) / Double(n) * 2 * .pi, a1 = (Double(i) + 1.06) / Double(n) * 2 * .pi
                let x = Double(i) / Double(n) * Double(stops.count - 1), j = min(Int(x), stops.count - 2)
                var w = Path()
                w.addArc(center: c, radius: 47.5, startAngle: .radians(a0), endAngle: .radians(a1), clockwise: false)
                w.addArc(center: c, radius: 40.5, startAngle: .radians(a1), endAngle: .radians(a0), clockwise: true)
                w.closeSubpath()
                ring.fill(w, with: .color(stops[j].mix(stops[j + 1], x - Double(j)).color))
            }
            ctx.stroke(circle(47.5), with: .color(.white.opacity(0.5)), lineWidth: 0.8)
        case .masterwork:  // temper colours, slowly turning
            var ring = ctx
            ring.translateBy(x: 50, y: 50); ring.rotate(by: .degrees((time ?? 0) * 40)); ring.translateBy(x: -50, y: -50)
            let n = 96
            for i in 0..<n {
                let a0 = Double(i) / Double(n) * 2 * .pi, a1 = (Double(i) + 1.06) / Double(n) * 2 * .pi
                var w = Path()
                w.addArc(center: c, radius: 47.5, startAngle: .radians(a0), endAngle: .radians(a1), clockwise: false)
                w.addArc(center: c, radius: 40, startAngle: .radians(a1), endAngle: .radians(a0), clockwise: true)
                w.closeSubpath()
                ring.fill(w, with: .color(Self.temper(abs(sin(Double(i) / Double(n) * 2 * .pi))).color))
            }
            ctx.stroke(circle(47.5), with: .color(.white.opacity(0.35)), lineWidth: 0.8)
        }
    }

    /// The iridescent film on a masterwork, drifting across the face.
    private func sheen(_ ctx: inout GraphicsContext) {
        let y = phase(4.5).map { -60 * cos($0 * 2 * .pi) } ?? -20
        var s = ctx
        s.translateBy(x: 50, y: 50); s.rotate(by: .degrees(-30)); s.translateBy(x: -50, y: -50 + y)
        let film = Gradient(stops: [.init(color: RGB(0xd9b46a).color(0), location: 0), .init(color: RGB(0xd9b46a).color(0.35), location: 0.3),
                                    .init(color: RGB(0x6a4fa0).color(0.35), location: 0.5), .init(color: RGB(0x3f9fd5).color(0.35), location: 0.7),
                                    .init(color: RGB(0x3f9fd5).color(0), location: 1)])
        s.fill(Path(CGRect(x: -80, y: -90, width: 260, height: 280)), with: .linearGradient(film, startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: 100)))
    }

    /// The light that passes over each token in turn, so a row ripples.
    private func sweep(_ ctx: inout GraphicsContext) {
        guard let t = phase(6, delay: -Double(tier.index) * 0.35), t > 0.62, t < 0.86 else { return }
        let u = (t - 0.62) / 0.24
        let x = -150 + 300 * (u * u * (3 - 2 * u))
        var s = ctx
        s.translateBy(x: x, y: 0)
        s.concatenate(CGAffineTransform(a: 1, b: 0, c: -0.36, d: 1, tx: 0, ty: 0))
        let band = Gradient(stops: [.init(color: .white.opacity(0), location: 0.35), .init(color: .white.opacity(0.5), location: 0.5),
                                    .init(color: .white.opacity(0), location: 0.65)])
        s.fill(Path(CGRect(x: 0, y: -20, width: 100, height: 140)), with: .linearGradient(band, startPoint: .zero, endPoint: CGPoint(x: 100, y: 0)))
    }

    /// Each tier's own small motion.
    private func life(_ ctx: inout GraphicsContext) {
        guard time != nil else { return }
        switch tier {
        case .ore:
            for (i, pt) in [CGPoint(x: 36, y: 40), CGPoint(x: 62, y: 58), CGPoint(x: 47, y: 66), CGPoint(x: 58, y: 36)].enumerated() {
                twinkle(pt, r: 3.2, color: RGB(0xfff4e0), delay: Double(i) * 0.65, &ctx)
            }
        case .ingot:
            guard let t = phase(3.4), t > 0.55 else { return }
            let opacity = t < 0.65 ? (t - 0.55) / 0.1 : 1 - (t - 0.65) / 0.35
            let fall = pow((t - 0.55) / 0.45, 2) * 10
            var d = ctx
            d.opacity = opacity
            var glow = d
            glow.addFilter(.blur(radius: 1.5 * scale))
            let bead = Path(ellipseIn: CGRect(x: 60.4, y: 67.8 + fall, width: 3.2, height: 4.4))
            glow.fill(bead, with: .color(RGB(0xff9d2e).color))
            d.fill(bead, with: .color(RGB(0xffe08a).color))
        case .billet:
            twinkle(CGPoint(x: 66, y: 38), r: 3.4, color: RGB(0xe8f8ff), delay: 0.2, &ctx)
            twinkle(CGPoint(x: 34, y: 62), r: 2.4, color: RGB(0xe8f8ff), delay: 1.4, &ctx)
        case .forging, .eternal: break
        case .heirloom:  // glints in the patina
            for (i, pt) in [CGPoint(x: 33, y: 38), CGPoint(x: 66, y: 62), CGPoint(x: 60, y: 33)].enumerated() {
                twinkle(pt, r: 2.8, color: RGB(0xe9fff7), delay: Double(i) * 0.9, &ctx)
            }
        case .relic:  // dust drifting in the light, and a glint of gold
            for m in Self.motes {
                guard let t = phase(5, delay: m.delay) else { continue }
                let o = t < 0.15 ? t / 0.15 * 0.9 : 0.9 * (1 - (t - 0.15) / 0.85)
                ctx.fill(circle(m.r, CGPoint(x: m.x + m.dx * t, y: m.y - 22 * t)), with: .color(RGB(0xfff6dc).color(o)))
            }
            twinkle(CGPoint(x: 64, y: 34), r: 3.4, color: RGB(0xfff3c4), delay: 0.4, &ctx)
        case .masterwork:
            twinkle(CGPoint(x: 64, y: 36), r: 4.2, color: .white, delay: 0, &ctx)
            twinkle(CGPoint(x: 37, y: 63), r: 2.6, color: .white, delay: 1.2, &ctx)
        }
    }

    private func twinkle(_ at: CGPoint, r: CGFloat, color: RGB, delay: Double, _ ctx: inout GraphicsContext) {
        guard let t = phase(2.6, delay: delay) else { return }
        // 0 → on at 45% → gone by 70%.
        let (o, s): (Double, Double) = t < 0.45 ? (t / 0.45, 0.3 + 0.7 * t / 0.45)
            : t < 0.7 ? (1 - (t - 0.45) / 0.25, 1 - 0.6 * (t - 0.45) / 0.25) : (0, 0.3)
        guard o > 0.01 else { return }
        let q = r * s, k = q * 0.12
        var star = Path()
        star.move(to: CGPoint(x: at.x, y: at.y - q))
        star.addCurve(to: CGPoint(x: at.x + q, y: at.y), control1: CGPoint(x: at.x + k, y: at.y - k), control2: CGPoint(x: at.x + k, y: at.y - k))
        star.addCurve(to: CGPoint(x: at.x, y: at.y + q), control1: CGPoint(x: at.x + k, y: at.y + k), control2: CGPoint(x: at.x + k, y: at.y + k))
        star.addCurve(to: CGPoint(x: at.x - q, y: at.y), control1: CGPoint(x: at.x - k, y: at.y + k), control2: CGPoint(x: at.x - k, y: at.y + k))
        star.addCurve(to: CGPoint(x: at.x, y: at.y - q), control1: CGPoint(x: at.x - k, y: at.y - k), control2: CGPoint(x: at.x - k, y: at.y - k))
        ctx.fill(star, with: .color(color.color(o)))
    }

    /// Embers circling the eternal flame, two rings turning opposite ways.
    private func embers(_ ctx: inout GraphicsContext) {
        let t = time ?? 0
        for (count, r, period, dir) in [(3, 36.0, 6.0, 1.0), (2, 30.0, 9.0, -1.0)] {
            for i in 0..<count {
                let a = Double(i) / Double(count) * 2 * .pi + dir * t / period * 2 * .pi
                let at = CGPoint(x: 50 + cos(a) * r, y: 50 + sin(a) * r)
                var glow = ctx
                glow.addFilter(.blur(radius: 1.5 * scale))
                glow.fill(circle(2.2, at), with: .color(RGB(0xff8a3d).color(0.8)))
                ctx.fill(circle(1.2, at), with: .color(RGB(0xffd27a).color))
            }
        }
    }

    private func sparks(_ ctx: inout GraphicsContext) {
        guard time != nil else { return }
        for s in Self.sparkSeeds {
            guard let t = phase(1.9, delay: s.delay) else { continue }
            let o = t < 0.12 ? t / 0.12 : 1 - (t - 0.12) / 0.88
            let e = 1 - pow(1 - t, 2)
            let at = CGPoint(x: 50 + cos(s.a) * 46 + s.dx * e, y: 50 + sin(s.a) * 46 - 34 * e)
            ctx.fill(circle(s.r, at), with: .color(s.color.color(o)))
        }
    }

    // MARK: The piece

    private func piece(_ ctx: inout GraphicsContext, cold: Bool) {
        if tier == .masterwork { kettlebell(&ctx, cold: cold); return }
        if tier == .eternal { flame(&ctx, cold: cold); return }
        // Relief tone: darker than a bright face, lighter than a dark one.
        let base = tier == .forging ? p.mid.mix(p.hl, 0.3) : tier == .relic ? p.mid.mix(p.deep, 0.5)
            : p.mid.luminance > 0.5 ? p.mid.mix(p.deep, 0.45) : p.mid.mix(p.hl, 0.2)
        for face in TierPieces.faces[tier.index] {
            var path = Path()
            path.addLines(face.points); path.closeSubpath()
            if cold {
                ctx.fill(path, with: .color(Color(red: 0.13, green: 0.12, blue: 0.11)))
                ctx.stroke(path, with: .color(Color(red: 0.23, green: 0.215, blue: 0.2)), style: StrokeStyle(lineWidth: 0.9, lineJoin: .round))
                continue
            }
            let k = face.light
            var col = RGB(r: 0.024, g: 0.024, b: 0.024).mix(base, 0.25 + 0.7 * k)
            if k > 0.6 { col = col.mix(.white, (k - 0.6) * 1.3) }
            let ys = face.points.map(\.y)
            let shade = GraphicsContext.Shading.linearGradient(Gradient(colors: [col.mix(.white, 0.1).color, col.mix(.black, 0.16).color]),
                                                               startPoint: CGPoint(x: 0, y: ys.min() ?? 0), endPoint: CGPoint(x: 0, y: ys.max() ?? 100))
            ctx.fill(path, with: shade)
            ctx.stroke(path, with: shade, style: StrokeStyle(lineWidth: 0.5, lineJoin: .round))
            if k > 0.5 {  // light catching the upper edge
                let top = face.points.sorted { $0.y < $1.y }.prefix(2)
                var edge = Path(); edge.addLines(Array(top))
                ctx.stroke(edge, with: .color(.white.opacity(0.10 + 0.25 * k)), style: StrokeStyle(lineWidth: 0.7, lineCap: .round))
            }
        }
        if tier == .forging {  // the horseshoe's nail holes
            for hole in TierPieces.forgingHoles {
                let r = TierPieces.forgingHoleRadius
                ctx.fill(Path(roundedRect: hole, cornerSize: CGSize(width: r, height: r)),
                         with: .color(cold ? Color(red: 0.23, green: 0.215, blue: 0.2).opacity(0.7) : .black.opacity(0.7)))
            }
        }
    }

    /// Eternal: a flame that never goes out, flickering, lit from inside.
    private func flame(_ ctx: inout GraphicsContext, cold: Bool) {
        let s: CGFloat = min(52.0 / 52, 56.0 / 80)
        var f = ctx
        f.translateBy(x: 50 - 50 * s, y: 50 - 47 * s)
        f.scaleBy(x: s, y: s)
        if let t = phase(1.4), !cold {  // flicker: a slow breathing of height and width
            let w = sin(t * 2 * .pi), h = sin(t * 4 * .pi + 0.6)
            f.translateBy(x: 50, y: 86); f.scaleBy(x: 1 + 0.025 * w, y: 1 + 0.04 * h); f.translateBy(x: -50, y: -86)
        }
        let outer = Self.flameOuter, inner = Self.flameInner
        if cold {
            let line = Color(red: 0.23, green: 0.215, blue: 0.2)
            f.fill(outer, with: .color(Color(red: 0.13, green: 0.12, blue: 0.11))); f.stroke(outer, with: .color(line), lineWidth: 1.2)
            f.stroke(inner, with: .color(line), lineWidth: 1)
            return
        }
        let body = GraphicsContext.Shading.linearGradient(Gradient(stops: [.init(color: RGB(0xffe08a).color, location: 0), .init(color: RGB(0xff7a2e).color, location: 0.6),
                                                                           .init(color: RGB(0xc2185b).color, location: 1)]),
                                                         startPoint: CGPoint(x: 50, y: 8), endPoint: CGPoint(x: 50, y: 86))
        var glow = f
        glow.addFilter(.blur(radius: 4 * scale))
        glow.opacity = 0.9
        glow.fill(outer, with: body)
        f.fill(outer, with: body)
        f.fill(inner, with: .linearGradient(Gradient(colors: [.white, RGB(0xffe7a8).color]), startPoint: CGPoint(x: 50, y: 42), endPoint: CGPoint(x: 50, y: 80)))
    }

    private static let flameOuter: Path = {
        var p = Path()
        p.move(to: CGPoint(x: 50, y: 8))
        p.addCurve(to: CGPoint(x: 74, y: 52), control1: CGPoint(x: 58, y: 22), control2: CGPoint(x: 74, y: 30))
        p.addCurve(to: CGPoint(x: 50, y: 86), control1: CGPoint(x: 74, y: 70), control2: CGPoint(x: 63, y: 86))
        p.addCurve(to: CGPoint(x: 26, y: 54), control1: CGPoint(x: 37, y: 86), control2: CGPoint(x: 26, y: 70))
        p.addCurve(to: CGPoint(x: 36, y: 28), control1: CGPoint(x: 26, y: 42), control2: CGPoint(x: 33, y: 36))
        p.addCurve(to: CGPoint(x: 46, y: 44), control1: CGPoint(x: 38, y: 38), control2: CGPoint(x: 42, y: 42))
        p.addCurve(to: CGPoint(x: 50, y: 8), control1: CGPoint(x: 44, y: 32), control2: CGPoint(x: 44, y: 20))
        p.closeSubpath()
        return p
    }()
    private static let flameInner: Path = {
        var p = Path()
        p.move(to: CGPoint(x: 50, y: 42))
        p.addCurve(to: CGPoint(x: 62, y: 65), control1: CGPoint(x: 55, y: 50), control2: CGPoint(x: 62, y: 55))
        p.addCurve(to: CGPoint(x: 50, y: 80), control1: CGPoint(x: 62, y: 75), control2: CGPoint(x: 56, y: 80))
        p.addCurve(to: CGPoint(x: 38, y: 66), control1: CGPoint(x: 44, y: 80), control2: CGPoint(x: 38, y: 75))
        p.addCurve(to: CGPoint(x: 44, y: 51), control1: CGPoint(x: 38, y: 59), control2: CGPoint(x: 42, y: 56))
        p.addCurve(to: CGPoint(x: 50, y: 58), control1: CGPoint(x: 46, y: 56), control2: CGPoint(x: 48, y: 58))
        p.addCurve(to: CGPoint(x: 50, y: 42), control1: CGPoint(x: 49, y: 52), control2: CGPoint(x: 48, y: 47))
        p.closeSubpath()
        return p
    }()

    /// The masterwork: a kettlebell, the thing you've been making all along.
    private func kettlebell(_ ctx: inout GraphicsContext, cold: Bool) {
        // Natural bounds 17...83 × 16...92, fitted into the relief area.
        let s = min(56.0 / 66, 52.0 / 76)
        var k = ctx
        k.translateBy(x: 50 - 50 * s, y: 50 - 54 * s)
        k.scaleBy(x: s, y: s)
        var handle = Path()
        handle.move(to: CGPoint(x: 27, y: 56))
        handle.addCurve(to: CGPoint(x: 39, y: 24), control1: CGPoint(x: 22, y: 34), control2: CGPoint(x: 26, y: 25))
        handle.addLine(to: CGPoint(x: 61, y: 24))
        handle.addCurve(to: CGPoint(x: 73, y: 56), control1: CGPoint(x: 74, y: 25), control2: CGPoint(x: 78, y: 34))
        var foot = Path(); foot.move(to: CGPoint(x: 36, y: 88)); foot.addLine(to: CGPoint(x: 64, y: 88))
        let bell = Path(ellipseIn: CGRect(x: 22, y: 37, width: 56, height: 52))
        if cold {
            let line = Color(red: 0.23, green: 0.215, blue: 0.2), fill = Color(red: 0.13, green: 0.12, blue: 0.11)
            k.stroke(handle, with: .color(line), style: StrokeStyle(lineWidth: 11.5, lineCap: .round))
            k.stroke(handle, with: .color(fill), style: StrokeStyle(lineWidth: 9.5, lineCap: .round))
            k.stroke(foot, with: .color(line), style: StrokeStyle(lineWidth: 5, lineCap: .round))
            k.fill(bell, with: .color(fill)); k.stroke(bell, with: .color(line), lineWidth: 1)
            return
        }
        let base = p.mid.mix(p.hl, 0.2)
        k.stroke(handle, with: .color(Color(red: 0.04, green: 0.04, blue: 0.035).opacity(0.75)), style: StrokeStyle(lineWidth: 12, lineCap: .round))
        k.stroke(handle, with: .linearGradient(Gradient(colors: [base.mix(.black, 0.4).color, base.mix(.white, 0.4).color, base.mix(.black, 0.4).color]),
                                               startPoint: CGPoint(x: 22, y: 0), endPoint: CGPoint(x: 78, y: 0)),
                 style: StrokeStyle(lineWidth: 9.5, lineCap: .round))
        var lip = Path()
        lip.move(to: CGPoint(x: 26.5, y: 44))
        lip.addCurve(to: CGPoint(x: 39, y: 21.6), control1: CGPoint(x: 24, y: 32), control2: CGPoint(x: 28, y: 22.5))
        lip.addLine(to: CGPoint(x: 61, y: 21.6))
        lip.addCurve(to: CGPoint(x: 73.5, y: 44), control1: CGPoint(x: 72, y: 22.5), control2: CGPoint(x: 76, y: 32))
        k.stroke(lip, with: .color(.white.opacity(0.45)), style: StrokeStyle(lineWidth: 1.3, lineCap: .round))
        k.stroke(foot, with: .color(Color(red: 0.04, green: 0.04, blue: 0.035)), style: StrokeStyle(lineWidth: 5, lineCap: .round))
        k.fill(bell, with: .radialGradient(Gradient(stops: [.init(color: base.mix(.white, 0.7).color, location: 0), .init(color: base.mix(.white, 0.15).color, location: 0.35),
                                                            .init(color: base.mix(.black, 0.65).color, location: 1)]),
                                           center: CGPoint(x: 42, y: 52.6), startRadius: 0, endRadius: 44))
    }

    /// Temper colours, the oxide film tempered steel wears: straw to blue.
    static func temper(_ t: Double) -> RGB {
        let stops: [(Double, RGB)] = [(0, RGB(0xd9b46a)), (0.35, RGB(0xa5633a)), (0.65, RGB(0x6a4fa0)), (1, RGB(0x3f6fb5))]
        for (a, b) in zip(stops, stops.dropFirst()) where t <= b.0 { return a.1.mix(b.1, (t - a.0) / (b.0 - a.0)) }
        return stops.last!.1
    }

    // Fixed randomness, so every render of a tier is the same token.
    private static let oreEdge: [CGFloat] = {
        var g = Seeded(3); return (0..<30).map { _ in 47.5 + g.next(-2.6, 1.0) }
    }()
    private static let oreFlecks: [(a: Double, d: CGFloat, r: CGFloat)] = {
        var g = Seeded(5); return (0..<10).map { _ in (g.next(0, 2 * .pi), g.next(42.5, 46), g.next(0.5, 1.3)) }
    }()
    private static let motes: [(x: CGFloat, y: CGFloat, r: CGFloat, dx: CGFloat, delay: Double)] = {
        var g = Seeded(61); return (0..<7).map { _ in (g.next(28, 72), g.next(52, 76), g.next(0.5, 1.0), g.next(-6, 6), g.next(0, 5)) }
    }()
    private static let sparkSeeds: [(a: Double, r: CGFloat, dx: CGFloat, delay: Double, color: RGB)] = {
        var g = Seeded(40)
        let colors = [RGB(0xffd27a), RGB(0xfff3cf), RGB(0xff9a4a)]
        return (0..<9).map { i in (g.next(-2.6, -0.5), g.next(0.7, 1.4), g.next(-10, 10), g.next(0, 1.9), colors[i % 3]) }
    }()
}

/// A small fixed-seed generator for the tokens' irregular details.
private struct Seeded {
    var state: UInt64
    init(_ seed: UInt64) { state = seed &* 0x9E3779B97F4A7C15 | 1 }
    mutating func next(_ lo: Double, _ hi: Double) -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return lo + (hi - lo) * Double(state >> 11) / Double(1 << 53)
    }
    mutating func next(_ lo: CGFloat, _ hi: CGFloat) -> CGFloat { CGFloat(next(Double(lo), Double(hi))) }
}

// MARK: - Earning one

/// The moment a token is earned: the ring closes, a flash and a hard tap,
/// and the token lands. Plays once, when it first comes on screen.
struct StrikeToken: View {
    let tier: Tier
    var size: CGFloat = 52
    var delay: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var progress = 0.62
    @State private var struck = false
    @State private var flash = false
    @State private var started = false

    var body: some View {
        ZStack {
            if struck {
                ForgeToken(tier: tier, state: .struck, size: size)
                    .transition(.scale(scale: 0.55).combined(with: .opacity))
            } else {
                ForgeToken(tier: tier, state: .next(progress), size: size)
            }
            ZStack {
                Circle().fill(tier.palette.hl.color).blur(radius: size * 0.16).scaleEffect(1.3)
                Circle().fill(.white).blur(radius: size * 0.05).scaleEffect(0.85)
                ForEach(0..<12, id: \.self) { i in
                    Capsule().fill(tier.palette.hl.color)
                        .frame(width: max(1.5, size * 0.035), height: size * 0.16)
                        .offset(y: -size * 0.62)
                        .rotationEffect(.degrees(Double(i) * 30))
                }
            }
            .opacity(flash ? 1 : 0)
            .scaleEffect(flash ? 1 : 0.5)
            .allowsHitTesting(false)
        }
        .frame(width: size, height: size)
        .sensoryFeedback(.impact(weight: .heavy), trigger: struck) { _, on in on }
        .onScrollVisibilityChange(threshold: 0.6) { visible in
            guard visible, !started else { return }
            started = true
            Task { await play() }
        }
    }

    private func play() async {
        if reduceMotion { struck = true; return }
        try? await Task.sleep(for: .seconds(0.25 + delay))
        let start = progress
        for i in 1...18 {
            progress = start + (1 - start) * Double(i) / 18
            try? await Task.sleep(for: .milliseconds(28))
        }
        withAnimation(.easeOut(duration: 0.12)) { flash = true }
        try? await Task.sleep(for: .milliseconds(110))
        withAnimation(.spring(duration: 0.55, bounce: 0.45)) { struck = true }
        withAnimation(.easeOut(duration: 0.6)) { flash = false }
    }
}
