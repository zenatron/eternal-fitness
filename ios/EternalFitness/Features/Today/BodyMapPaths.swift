import SwiftUI

// The anatomy behind the heat map.
//
// Each view (front, back) is drawn in a 200 x 400 design space. Only the
// left half of the figure is described; the right half is the same path
// mirrored about x = 100, so the body is symmetric by construction.
//
// The body is cut into plates the way a muscle-map diagram is. Neighbouring
// plates are built from the *same* edges (`Spline.edge` hands out slices of one
// curve), then every plate is pulled in by half the gap width at draw time, so
// the seams are even all the way round instead of depending on hand-matched
// coordinates.

nonisolated enum BodyView: Hashable { case front, back }

// MARK: - Curve building blocks

/// Narrows the shoulders and arms a touch so the figure reads athletic rather
/// than broad. Applied to every point at construction, so seams stay shared.
private nonisolated func warp(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
    let t = min(1, max(0, (y - 120) / 75))
    let k = 0.9 + 0.1 * t * t * (3 - 2 * t)
    let d = x - 100, a = abs(d)
    let w = a <= 12 ? a : 12 + (a - 12) * k
    return CGPoint(x: 100 + (d < 0 ? -w : w), y: y)
}

nonisolated struct CubicSegment {
    var c1: CGPoint
    var c2: CGPoint
    var to: CGPoint
}

/// A run of cubic segments from `start`. Plates are closed loops of edges.
nonisolated struct Edge {
    var start: CGPoint
    var segments: [CubicSegment]

    var end: CGPoint { segments.last?.to ?? start }

    var reversed: Edge {
        let starts = [start] + segments.dropLast().map(\.to)
        var out: [CubicSegment] = []
        for (i, s) in segments.enumerated().reversed() {
            out.append(CubicSegment(c1: s.c2, c2: s.c1, to: starts[i]))
        }
        return Edge(start: end, segments: out)
    }

    func mapped(_ f: (CGPoint) -> CGPoint) -> Edge {
        Edge(start: f(start), segments: segments.map { CubicSegment(c1: f($0.c1), c2: f($0.c2), to: f($0.to)) })
    }

    var mirrored: Edge { mapped { CGPoint(x: 200 - $0.x, y: $0.y) } }

    static func line(_ a: (CGFloat, CGFloat), _ b: (CGFloat, CGFloat)) -> Edge {
        let p = warp(a.0, a.1), q = warp(b.0, b.1)
        let d = CGPoint(x: (q.x - p.x) / 3, y: (q.y - p.y) / 3)
        return Edge(start: p, segments: [CubicSegment(c1: CGPoint(x: p.x + d.x, y: p.y + d.y),
                                                      c2: CGPoint(x: p.x + 2 * d.x, y: p.y + 2 * d.y), to: q)])
    }
}

/// A Catmull-Rom curve through its nodes. Plates take slices of it by node
/// index, so two plates that meet along a seam use identical geometry.
nonisolated struct Spline {
    let pts: [CGPoint]
    private let pre: CGPoint
    private let post: CGPoint

    /// `pre` / `post` are phantom neighbours that set the tangent at either end.
    init(_ raw: [(CGFloat, CGFloat)], pre: (CGFloat, CGFloat)? = nil, post: (CGFloat, CGFloat)? = nil) {
        pts = raw.map { warp($0.0, $0.1) }
        self.pre = pre.map { warp($0.0, $0.1) } ?? pts[0]
        self.post = post.map { warp($0.0, $0.1) } ?? pts[pts.count - 1]
    }

    /// A curve that starts and/or ends on the centre line leaves it horizontally,
    /// so mirrored halves meet without a point.
    static func centred(_ raw: [(CGFloat, CGFloat)], start: Bool = true, end: Bool = true) -> Spline {
        let first = raw[1], last = raw[raw.count - 2]
        return Spline(raw,
                      pre: start ? (200 - first.0, first.1) : nil,
                      post: end ? (200 - last.0, last.1) : nil)
    }

    func edge(_ i: Int, _ j: Int) -> Edge {
        if i > j { return edge(j, i).reversed }
        var segs: [CubicSegment] = []
        for k in i..<j {
            let p0 = k > 0 ? pts[k - 1] : pre
            let p1 = pts[k], p2 = pts[k + 1]
            let p3 = k + 2 < pts.count ? pts[k + 2] : post
            segs.append(CubicSegment(
                c1: CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6),
                c2: CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6),
                to: p2))
        }
        return Edge(start: pts[i], segments: segs)
    }

    var all: Edge { edge(0, pts.count - 1) }
}

private nonisolated func loop(_ edges: [Edge]) -> Path {
    var path = Path()
    guard let first = edges.first else { return path }
    path.move(to: first.start)
    var current = first.start
    for e in edges {
        if hypot(e.start.x - current.x, e.start.y - current.y) > 0.01 { path.addLine(to: e.start) }
        for s in e.segments { path.addCurve(to: s.to, control1: s.c1, control2: s.c2) }
        current = e.end
    }
    path.closeSubpath()
    return path
}

/// A shape that straddles the centre line: the left chain (top to bottom, both
/// ends on x = 100) plus its mirror.
private nonisolated func symmetric(_ chain: [Edge]) -> Path {
    loop(chain + chain.reversed().map { $0.reversed.mirrored })
}

// MARK: - The atlas

nonisolated struct BodyPart {
    /// nil for structure (head, neck, hands, knees, feet).
    let region: BodyRegion?
    /// Design space, left half unless `whole`.
    let path: Path
    /// Add the mirrored copy. False for shapes already built across the centre line.
    let mirror: Bool
}

nonisolated enum BodyAtlas {
    // MARK: Shared curves

    // About 8.2 heads tall and three head-widths across the shoulders: a
    // touch heroic, as athletic figures are drawn. At 9 heads it read small
    // against the shoulders.
    static let head = Spline.centred([(100, 0.5), (90.5, 2.2), (83.2, 12.8), (82.6, 24), (86, 34.7), (92.2, 42.5), (100, 48.7)])
    static let neckSide = Spline([(92.2, 42.5), (92.3, 50), (91.8, 57.5)])

    /// Front clavicle line: centre (0), neck root (1), (2), shoulder front (3).
    static let chestTop = Spline.centred([(100, 68.5), (88.5, 66.8), (78.5, 68.8), (69, 73.5)], end: false)

    static let trapTop = Spline([(91.8, 57.5), (82, 59.5), (71, 63.5), (60, 69)])
    static let shoulderFront = Spline([(60, 69), (64.2, 70.5), (69, 73.5)])
    static let shoulderBack = Spline([(60, 69), (61.5, 80), (63, 91), (64, 100)])

    /// Outer edge of the shoulder and arm: acromion (0) to elbow (6); O1 = 4.
    static let armOuter = Spline([(60, 69), (51, 72), (45.5, 80), (43.3, 91), (43.2, 102), (41.8, 125), (39.5, 147.5)])
    static let deltoidBottom = Spline([(43.2, 102), (50.5, 108), (57, 106.5), (64, 100)])
    static let armInner = Spline([(64, 100), (61.5, 112), (58.5, 128), (55.8, 147)])
    static let elbow = Spline([(55.8, 147), (48.5, 149.5), (39.5, 147.5)])
    static let tricepsSeam = Spline([(50.5, 108), (50.2, 125), (49.5, 140), (48.5, 149.5)])

    static let forearmOuter = Spline([(39.5, 147.5), (36.5, 162), (33.8, 182), (31.2, 206)])
    static let forearmInner = Spline([(55.8, 147), (55, 158), (50.5, 176), (45, 192), (41.5, 206)])
    static let wrist = Edge.line((31.2, 206), (41.5, 206))
    static let handOutline = Spline([(41.5, 206), (43.8, 213), (43.8, 222), (41.8, 231), (37.5, 236.5), (32.5, 234), (29.8, 225), (29.6, 214), (31.2, 206)])

    /// Torso side: armpit (0), waist (3), iliac crest (4), hip (6).
    static let torso = Spline([(64, 100), (66, 115), (69, 132), (72.5, 150), (70.8, 162), (67.8, 176), (65.8, 189.5)])

    static let pecSeam = Spline([(69, 73.5), (66.5, 86), (64.8, 94), (64, 100)])
    /// Lower edge of the pec: armpit (0), outer/inner split (3), centre (5).
    static let pecBottom = Spline.centred([(64, 100), (69.5, 106.5), (79, 110.8), (88.5, 110), (95, 108), (100, 105)], start: false)

    /// Outer edge of the abs: top (0), then one node per row seam, lower corner (4).
    static let absOuter = Spline([(88.5, 110), (87.3, 125), (86.9, 141), (87.8, 155.5), (89.5, 168)])
    static let absBottom = Spline.centred([(89.5, 168), (95, 176), (100, 184)], start: false)
    static let obliqueBottom = Spline([(70.8, 162), (80, 165.5), (89.5, 168)])

    /// Inguinal crease from the crotch (0) out to the hip (3).
    static let crease = Spline.centred([(100, 200), (92.5, 198), (81, 194.5), (65.8, 189.5)], start: true, end: false)

    static let legOuter = Spline([(65.8, 189.5), (64.5, 204), (64.8, 225), (66.6, 247), (70.2, 265), (74.2, 277)])
    static let legInner = Spline([(100, 200), (100, 206), (98.6, 226), (96.8, 250), (94.6, 268), (93.8, 277)])
    static let kneeTop = Spline([(74.2, 277), (80.5, 278.5), (84.5, 279), (88.5, 279), (93.8, 277)])
    static let kneeOuter = Spline([(74.2, 277), (74.8, 287), (76, 297)])
    static let kneeInner = Spline([(93.8, 277), (93.3, 287), (92, 297)])
    static let kneeBottom = Spline([(76, 297), (84, 299.5), (92, 297)])

    static let quadSeamOuter = Spline([(81, 194.5), (79, 215), (79, 245), (80.5, 266), (80.5, 278.5)])
    static let quadSeamInner = Spline([(92.5, 198), (91, 220), (89.5, 247), (88, 265), (88.5, 279)])
    static let hamstringSeam = Spline([(87, 213.5), (85, 232), (84.5, 255), (84.5, 270), (84.5, 279)])

    static let calfOuter = Spline([(76, 297), (73.6, 312), (74.2, 328), (77.4, 344), (80.5, 358)])
    static let calfInner = Spline([(92, 297), (94.6, 312), (93.8, 330), (91.5, 347), (90.2, 358)])
    static let calfSeam = Spline([(84, 299.5), (82.8, 318), (83.6, 338), (85.2, 359)])
    static let calfBottom = Spline([(80.5, 358), (85.2, 359), (90.2, 358)])

    static let footFront = Spline([(90.2, 358), (91.5, 367), (94.5, 374), (96, 383), (95, 390), (90, 394.5), (81, 394.5), (76, 390), (75, 382), (76.5, 374), (79.2, 367), (80.5, 358)])
    static let footBack = Spline([(90.2, 358), (91, 368), (91.8, 378), (91.2, 388), (87.5, 394), (83.5, 394), (79.5, 388), (79, 378), (79.6, 368), (80.5, 358)])

    // Back only
    static let neckBackBottom = Spline([(91.8, 57.5), (96, 60.8), (100, 62.5)], post: (104, 60.8))
    /// Trapezius lower edge: acromion (0), scapula corner (4), spine tip (6).
    static let kiteLow = Spline([(60, 69), (70, 71.5), (79, 79.5), (85.5, 92), (89.5, 104), (94.5, 114.5), (100, 124)])
    static let latTop = Spline([(64, 100), (76, 100.5), (89.5, 104)])
    static let erectorOuter = Spline([(100, 124), (93.5, 134), (91, 150), (90.5, 170)])
    static let waistBack = Spline([(70.8, 162), (81, 165.5), (90.5, 170)])
    static let erectorBottom = Spline.centred([(90.5, 170), (95.5, 173), (100, 175)], start: false)
    static let gluteFold = Spline([(64.5, 204), (74, 211), (87, 213.5), (95, 210.5), (100, 206)], post: (105, 210.5))

    // MARK: Plates

    private static func part(_ region: BodyRegion?, _ edges: [Edge], mirror: Bool = true) -> BodyPart {
        BodyPart(region: region, path: loop(edges), mirror: mirror)
    }

    private static let seamRows: [Edge] = (1...3).map { i in
        .line((absOuter.pts[i].x, absOuter.pts[i].y), (100, absOuter.pts[i].y))
    }

    static func parts(_ view: BodyView) -> [BodyPart] {
        var out: [BodyPart] = []

        // Structure shared by both views.
        out.append(BodyPart(region: nil, path: symmetric([head.all]), mirror: false))
        out.append(part(nil, [handOutline.all, wrist]))
        out.append(part(nil, [kneeTop.all, kneeInner.all, kneeBottom.all.reversed, kneeOuter.all.reversed]))

        // Arms: deltoid, upper arm, forearm.
        out.append(part(.forearms, [elbow.all, forearmOuter.all, wrist, forearmInner.all.reversed]))

        // Calves.
        out.append(part(.calves, [kneeBottom.edge(0, 1), calfSeam.all, calfBottom.edge(1, 0), calfOuter.all.reversed]))
        out.append(part(.calves, [calfSeam.all.reversed, kneeBottom.edge(1, 2), calfInner.all, calfBottom.edge(1, 2).reversed]))
        // Both lower-leg parts above meet at the seam; the second is traced seam-first.

        switch view {
        case .front: out += front()
        case .back: out += back()
        }
        return out
    }

    private static func front() -> [BodyPart] {
        var out: [BodyPart] = []

        // Neck.
        let neckChain: [Edge] = [head.edge(6, 5), neckSide.all, .line((91.8, 57.5), (88.5, 66.8)), chestTop.edge(1, 0)]
        out.append(BodyPart(region: nil, path: symmetric(neckChain), mirror: false))
        // Upper trapezius, the slope from neck to shoulder.
        out.append(part(.upperBack, [trapTop.all, shoulderFront.all, chestTop.edge(3, 1), .line((88.5, 66.8), (91.8, 57.5))]))

        // Shoulder, chest.
        out.append(part(.shoulders, [armOuter.edge(0, 4), deltoidBottom.all, pecSeam.all.reversed, shoulderFront.all.reversed]))
        out.append(part(.chest, [chestTop.edge(0, 3), pecSeam.all, pecBottom.all, .line((100, 105), (100, 68.5))]))
        // Biceps.
        out.append(part(.biceps, [deltoidBottom.all, armInner.all, elbow.all, armOuter.edge(6, 4)]))

        // Core.
        let pecInner = pecBottom.edge(3, 5)
        out.append(part(.abs, [absOuter.edge(0, 1), seamRows[0], .line((100, 125), (100, 105)), pecInner.reversed]))
        out.append(part(.abs, [absOuter.edge(1, 2), seamRows[1], .line((100, 141), (100, 125)), seamRows[0].reversed]))
        out.append(part(.abs, [absOuter.edge(2, 3), seamRows[2], .line((100, 155.5), (100, 141)), seamRows[1].reversed]))
        out.append(part(.abs, [absOuter.edge(3, 4), absBottom.all, .line((100, 184), (100, 155.5)), seamRows[2].reversed]))

        // Obliques and hip.
        out.append(part(.hips, [pecBottom.edge(0, 3), absOuter.edge(0, 4), obliqueBottom.all.reversed, torso.edge(4, 0)]))
        out.append(part(.hips, [obliqueBottom.all, absBottom.all, .line((100, 184), (100, 200)), crease.all, torso.edge(6, 4)]))

        // Quads.
        out.append(part(.quads, [legOuter.all, kneeTop.edge(0, 1), quadSeamOuter.all.reversed, crease.edge(2, 3)]))
        out.append(part(.quads, [quadSeamOuter.all, kneeTop.edge(1, 3), quadSeamInner.all.reversed, crease.edge(1, 2)]))
        out.append(part(.quads, [quadSeamInner.all, kneeTop.edge(3, 4), legInner.edge(5, 0), crease.edge(0, 1)]))

        // Neck-side & feet.
        out.append(part(nil, [calfBottom.all, footFront.all]))
        return out
    }

    private static func back() -> [BodyPart] {
        var out: [BodyPart] = []

        let neckChain: [Edge] = [head.edge(6, 5), neckSide.all, neckBackBottom.all]
        out.append(BodyPart(region: nil, path: symmetric(neckChain), mirror: false))

        // Rear deltoid and triceps.
        out.append(part(.shoulders, [armOuter.edge(0, 4), deltoidBottom.all, shoulderBack.all.reversed]))
        out.append(part(.triceps, [deltoidBottom.edge(0, 1), tricepsSeam.all, elbow.edge(1, 2), armOuter.edge(6, 4)]))
        out.append(part(.triceps, [deltoidBottom.edge(1, 3), armInner.all, elbow.edge(0, 1), tricepsSeam.all.reversed]))

        // Trapezius kite and the scapular plate beside it.
        out.append(part(.upperBack, [trapTop.all, kiteLow.all, .line((100, 124), (100, 62.5)), neckBackBottom.all.reversed]))
        out.append(part(.upperBack, [kiteLow.edge(0, 4), latTop.all.reversed, shoulderBack.all.reversed]))

        // Lats, erectors.
        out.append(part(.lats, [latTop.all, kiteLow.edge(4, 6), erectorOuter.all, waistBack.all.reversed, torso.edge(4, 0)]))
        out.append(part(.lowerBack, [erectorOuter.all, erectorBottom.all, .line((100, 175), (100, 124))]))

        // Glutes.
        out.append(part(.glutes, [torso.edge(4, 6), legOuter.edge(0, 1), gluteFold.all, .line((100, 206), (100, 175)),
                                  erectorBottom.all.reversed, waistBack.all.reversed]))

        // Hamstrings.
        out.append(part(.hamstrings, [gluteFold.edge(0, 2), hamstringSeam.all, kneeTop.edge(2, 0), legOuter.edge(5, 1)]))
        out.append(part(.hamstrings, [gluteFold.edge(2, 4), legInner.edge(1, 5), kneeTop.edge(4, 2), hamstringSeam.all.reversed]))

        out.append(part(nil, [calfBottom.all, footBack.all]))
        return out
    }

    // MARK: Which regions live where

    static func regions(in view: BodyView) -> [BodyRegion] {
        var seen = Set<BodyRegion>()
        return parts(view).compactMap(\.region).filter { seen.insert($0).inserted }
    }
}

// MARK: - Laid out for a given size

nonisolated struct BodyPlate: Identifiable {
    let id: Int
    let region: BodyRegion?
    /// What gets drawn: pulled in for the seam, corners softened.
    let shape: Path
    /// Pulled in a little further, for the molten core.
    let core: Path
    /// The full footprint, seams included, so a tap in a gap lands on a plate.
    let hit: Path
}

nonisolated struct BodyLayout {
    let view: BodyView
    /// Points per design unit.
    let scale: CGFloat
    let structure: Path
    let structureShape: Path
    let plates: [BodyPlate]
    let regions: [BodyRegion]

    static let designSize = CGSize(width: 200, height: 400)

    /// - gap: the clear seam between neighbouring plates, in points.
    /// - corner: radius that softens plate corners, in points.
    init(_ view: BodyView, scale: CGFloat, gap: CGFloat, corner: CGFloat, coreInset: CGFloat) {
        self.view = view
        self.scale = scale
        let transform = CGAffineTransform(scaleX: scale, y: scale)
        let flip = CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: 200, ty: 0)

        var structure = Path()
        var structureShape = Path()
        var plates: [BodyPlate] = []
        var regionOrder: [BodyRegion] = []
        var byRegion: [BodyRegion: (shape: Path, core: Path, hit: Path)] = [:]

        for part in BodyAtlas.parts(view) {
            var variants = [part.path]
            if part.mirror { variants.append(part.path.applying(flip)) }
            for v in variants {
                let p = v.applying(transform)
                let shape = Self.inset(p, by: gap / 2, corner: corner)
                if let region = part.region {
                    let core = Self.inset(p, by: gap / 2 + coreInset, corner: corner)
                    var entry = byRegion[region] ?? (Path(), Path(), Path())
                    entry.shape.addPath(shape)
                    entry.core.addPath(core)
                    entry.hit.addPath(p)
                    byRegion[region] = entry
                    if !regionOrder.contains(region) { regionOrder.append(region) }
                } else {
                    structure.addPath(p)
                    structureShape.addPath(shape)
                }
            }
        }
        for (i, region) in regionOrder.enumerated() {
            let e = byRegion[region]!
            plates.append(BodyPlate(id: i, region: region, shape: e.shape, core: e.core, hit: e.hit))
        }
        self.structure = structure
        self.structureShape = structureShape
        self.plates = plates
        self.regions = regionOrder
    }

    /// Morphological erode by `d`, then round the convex corners with radius `corner`.
    private static func inset(_ path: Path, by d: CGFloat, corner: CGFloat) -> Path {
        let total = d + corner
        let band = path.strokedPath(StrokeStyle(lineWidth: total * 2, lineJoin: .round))
        let core = path.subtracting(band)
        guard corner > 0.01 else { return core }
        return core.union(core.strokedPath(StrokeStyle(lineWidth: corner * 2, lineCap: .round, lineJoin: .round)))
    }
}
