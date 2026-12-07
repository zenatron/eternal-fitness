"""Generates the 'Making something' achievement-tier workshop boards.

Every piece is modelled as a small 3D object, projected isometrically and lit
by one light, so all five share a single world. Run: python3 gen.py <outdir>
"""
import math, random, sys, os

OUT = sys.argv[1] if len(sys.argv) > 1 else "."
_n = 0
def uid(p="g"):
    global _n; _n += 1; return f"{p}{_n}"

def rgb(h): h = h.lstrip("#"); return [int(h[i:i+2], 16) for i in (0, 2, 4)]
def hx(c): return "#%02x%02x%02x" % tuple(max(0, min(255, int(round(v)))) for v in c)
def mix(a, b, t): return [a[i] + (b[i] - a[i]) * t for i in range(3)]
def sub(a, b): return [a[i] - b[i] for i in range(3)]
def cross(a, b): return [a[1]*b[2]-a[2]*b[1], a[2]*b[0]-a[0]*b[2], a[0]*b[1]-a[1]*b[0]]
def dot(a, b): return sum(a[i]*b[i] for i in range(3))
def norm(a): l = math.sqrt(dot(a, a)) or 1; return [v / l for v in a]

LIGHT = norm([0.25, 0.62, 0.9])
VIEW = norm([1, 1, 1])
def proj(p): x, y, z = p; return ((x - y) * 0.866, (x + y) * 0.5 - z)

TIERS = ["Ore", "Ingot", "Billet", "Forging", "Masterwork", "Heirloom", "Relic", "Eternal"]
ROMAN = ["I", "II", "III", "IV", "V", "VI", "VII", "VIII"]
WHAT = ["Dug out of the ground: you've started.", "Smelted and poured into a block.",
        "Rolled into a clean bar, ready to work.", "Under the hammer, taking shape.",
        "Finished, polished, signed."]

# ---------------------------------------------------------------- geometry
def prism_faces(bottom, top):
    """Side faces + top of a prism whose bottom/top rings share vertex order."""
    n = len(bottom); faces = []
    for i in range(n):
        j = (i + 1) % n
        faces.append([bottom[i], bottom[j], top[j], top[i]])
    faces.append(list(top))
    faces.append(list(reversed(bottom)))
    return faces

def centroid(pts): return [sum(p[i] for p in pts) / len(pts) for i in range(3)]

def lit_faces(faces, center):
    out = []
    for f in faces:
        n = norm(cross(sub(f[1], f[0]), sub(f[2], f[0])))
        if dot(n, sub(centroid(f), center)) < 0: n = [-v for v in n]
        if dot(n, VIEW) <= 1e-6: continue
        out.append((f, max(0, dot(n, LIGHT)), sum(centroid(f))))
    out.sort(key=lambda t: t[2])
    return out

def box(x0, x1, y0, y1, z0, z1, inset=0.0):
    b = [[x0, y0, z0], [x1, y0, z0], [x1, y1, z0], [x0, y1, z0]]
    t = [[x0+inset, y0+inset, z1], [x1-inset, y0+inset, z1], [x1-inset, y1-inset, z1], [x0+inset, y1-inset, z1]]
    return prism_faces(b, t)


def sweep(path, w, h, normal, closed=False, mat="steel"):
    """A bar of w x h cross-section swept along a 3D path; `normal` is the
    axis the h side lies along. Returns parts (faces, centre, mat)."""
    n = len(path)
    rings = []
    for i, p in enumerate(path):
        a = path[(i - 1) % n] if (closed or i > 0) else p
        b = path[(i + 1) % n] if (closed or i < n - 1) else p
        t = norm(sub(b, a))
        side = norm(cross(t, normal))
        up = norm(cross(side, t))
        rings.append([[p[k] + side[k]*w/2*sx + up[k]*h/2*sy for k in range(3)] for sx, sy in ((-1,-1),(1,-1),(1,1),(-1,1))])
    parts = []
    last = n if closed else n - 1
    for i in range(last):
        r0, r1 = rings[i], rings[(i + 1) % n]
        faces = [[r0[k], r1[k], r1[(k+1)%4], r0[(k+1)%4]] for k in range(4)]
        if not closed and i == 0: faces.append(list(reversed(r0)))
        if not closed and i == last - 1: faces.append(list(r1))
        parts.append((faces, centroid(r0 + r1), mat))
    return parts

FORGING_VARIANT = "horseshoe"
HOLES = []

def model(tier):
    """Returns (list of (faces, center, material, extra)) parts for a tier."""
    rnd = random.Random(7)
    if tier == 0:  # Ore: a faceted chunk of rock with metal in it
        ring_b, ring_m = [], []
        for i in range(7):
            a = i / 7 * math.tau + 0.3
            r = 30 + rnd.uniform(-5, 5)
            ring_b.append([math.cos(a) * r, math.sin(a) * r * 0.85, 0])
            r2 = r * rnd.uniform(0.7, 0.82)
            ring_m.append([math.cos(a + 0.18) * r2, math.sin(a + 0.18) * r2 * 0.85, 16 + rnd.uniform(-3, 6)])
        peak = [4, -2, 34]
        faces = prism_faces(ring_b, ring_m)[:-2]
        for i in range(7):
            faces.append([ring_m[i], ring_m[(i+1) % 7], peak])
        return [(faces, [0, 0, 14], "ore")]
    if tier == 1:  # Ingot: cast block, tapered sides
        return [(box(0, 64, 0, 30, 0, 20, inset=7), [32, 15, 10], "ingot")]
    if tier == 2:  # Billet: long square bar with chamfered ends
        b = [[0, 0, 0], [62, 0, 0], [62, 18, 0], [0, 18, 0]]
        t = [[1.5, 1, 18], [60.5, 1, 18], [60.5, 17, 18], [1.5, 17, 18]]
        return [(prism_faces(b, t), [31, 9, 9], "billet")]
    if tier == 3 and FORGING_VARIANT == "horseshoe":  # Forging: a horseshoe, standing, facing you
        global HOLES
        H = norm([1, -1, 0]); D = norm([1, 1, 0])   # screen-across and toward the viewer
        def at(u, v, d=0): return [H[k]*u + D[k]*d + (v if k == 2 else 0) for k in range(3)]
        local = []
        for i in range(25):   # the arch, over the top
            a = math.pi * (-0.16) + i / 24 * math.pi * 1.32
            local.append((math.cos(a) * 22, math.sin(a) * 25))
        local = [(local[0][0] + 1.5, local[0][1] - 9)] + local + [(local[-1][0] - 1.5, local[-1][1] - 9)]
        path = [at(u, v) for u, v in reversed(local)]
        HOLES = []
        for t in (0.2, 0.33, 0.46, 0.54, 0.67, 0.8):
            a = math.pi * (-0.16) + t * math.pi * 1.32
            HOLES.append(at(math.cos(a) * 22, math.sin(a) * 25, 3.2))
        return sweep(path, 10, 6, D)
    if tier == 3 and FORGING_VARIANT == "links":  # Forging: two forged chain links
        def link(cx, cy, cz, plane):
            out = []
            for i in range(24):
                a = i / 24 * math.tau
                x, y = math.cos(a) * 20, math.sin(a) * 11
                out.append([cx + x, cy + y, cz] if plane == "flat" else [cx + x, cy, cz + y])
            return out
        return sweep(link(20, 15, 8, "flat"), 5.5, 5.5, [0, 0, 1], closed=True) + \
               sweep(link(46, 15, 8, "stand"), 5.5, 5.5, [0, -1, 0], closed=True)
    if tier == 3 and FORGING_VARIANT == "bent":  # Forging: a bar bent to a right angle
        pts = [[0, 0, 0], [30, 0, 0]]
        for i in range(1, 8):
            a = i / 8 * math.pi / 2
            pts.append([30 + math.sin(a) * 9, 9 - math.cos(a) * 9, 0])
        pts += [[39, 9, 0], [39, 50, 0]]
        return sweep(pts, 11, 11, [0, 0, 1])
    if tier == 3:  # Forging: a bar drawn out to a curling point, hammer-faceted
        parts = []
        segs = 11
        prev = None
        for s in range(segs + 1):
            u = s / segs
            x = u * 70
            taper = 1 - max(0, (u - 0.45) / 0.55) ** 1.3 * 0.86
            w = 19 * taper * (1 + rnd.uniform(-0.06, 0.06))
            h = 18 * taper * (1 + rnd.uniform(-0.08, 0.06))
            lift = max(0, (u - 0.6) / 0.4) ** 2 * 20
            ring = [[x, 9 - w/2, lift], [x, 9 + w/2, lift], [x, 9 + w/2, lift + h], [x, 9 - w/2, lift + h]]
            if prev is not None:
                faces = []
                for i in range(4):
                    j = (i + 1) % 4
                    faces.append([prev[i], ring[i], ring[j], prev[j]])
                if s == segs: faces.append(list(ring))
                c = centroid(prev + ring)
                parts.append((faces, c, ("forging", u)))
            prev = ring
        return parts
    if tier == 5:  # Heirloom: a smith's hammer, handed down
        head = box(0, 40, 0, 16, 18, 34)
        # a crowned striking face and a tapered peen
        peen_b = [[40, 2, 20], [52, 5, 23], [52, 11, 23], [40, 14, 20]]
        handle = []
        segs = 6
        prev = None
        for s_ in range(segs + 1):
            u = s_ / segs
            y = 16 + u * 52
            w = 7 - u * 1.5
            ring = [[20 - w/2, y, 22 - u * 6], [20 + w/2, y, 22 - u * 6], [20 + w/2, y, 30 - u * 7], [20 - w/2, y, 30 - u * 7]]
            if prev is not None:
                faces = []
                for i in range(4):
                    j = (i + 1) % 4
                    faces.append([prev[i], ring[i], ring[j], prev[j]])
                if s_ == segs: faces.append(list(ring))
                handle.append((faces, centroid(prev + ring), "handle"))
            prev = ring
        peen = []
        tip = [[54, 7.5, 26], [54, 8.5, 26], [54, 8.5, 31], [54, 7.5, 31]]
        top = [[40, 2, 34], [40, 14, 34]]
        pf = [[[40, 2, 18], [54, 7.5, 26], [54, 8.5, 26], [40, 14, 18]],
              [[40, 14, 18], [54, 8.5, 26], [54, 8.5, 31], [40, 14, 34]],
              [[40, 2, 34], [40, 14, 34], [54, 8.5, 31], [54, 7.5, 31]],
              [[40, 2, 18], [40, 2, 34], [54, 7.5, 31], [54, 7.5, 26]],
              [[54, 7.5, 26], [54, 8.5, 26], [54, 8.5, 31], [54, 7.5, 31]]]
        return handle + [(head, [20, 8, 26], "head"), (pf, [46, 8, 27], "head")]
    if tier == 6:  # Relic: an old anvil
        parts = []
        parts.append((box(6, 54, 0, 30, 0, 7), [30, 15, 3], "anvil"))          # feet
        parts.append((box(16, 44, 7, 23, 7, 19, inset=0), [30, 15, 13], "anvil"))   # waist
        parts.append((box(0, 58, 3, 27, 19, 31), [29, 15, 25], "anvil"))     # body and face
        # the horn: tapering cone off the front
        prev = None; segs = 6
        for s_ in range(segs + 1):
            u = s_ / segs
            x = 58 + u * 26
            w = 24 * (1 - u) ** 1.2 + 1
            zb = 19 + u * 8; zt = 31
            ring = [[x, 15 - w/2, zb], [x, 15 + w/2, zb], [x, 15 + w/2, zt], [x, 15 - w/2, zt]]
            if prev is not None:
                faces = []
                for i in range(4):
                    j = (i + 1) % 4
                    faces.append([prev[i], ring[i], ring[j], prev[j]])
                if s_ == segs: faces.append(list(ring))
                parts.append((faces, centroid(prev + ring), "anvil"))
            prev = ring
        return parts
    return None  # Masterwork (kettlebell) and Eternal (flame) are drawn, not prisms

# ---------------------------------------------------------------- materials
MAT = {"ore": "#5c4c41", "ingot": "#827c76", "billet": "#4a5866", "forging": "#9a9ea4"}
HOT = [(0, rgb("#5a1206")), (0.35, rgb("#a8300d")), (0.65, rgb("#ed7b16")), (0.85, rgb("#ffc45e")), (1, rgb("#fff3cf"))]
def hot(t):
    for (a, ca), (b, cb) in zip(HOT, HOT[1:]):
        if t <= b: return mix(ca, cb, (t - a) / (b - a))
    return HOT[-1][1]

TEMPER = [(0, rgb("#d9b46a")), (0.35, rgb("#a5633a")), (0.65, rgb("#6a4fa0")), (1, rgb("#3f6fb5"))]
def temper(t):
    for (a, ca), (b, cb) in zip(TEMPER, TEMPER[1:]):
        if t <= b: return mix(ca, cb, (t - a) / (b - a))
    return TEMPER[-1][1]

def shade(base, k):
    c = mix([8, 7, 6], base, 0.32 + 0.78 * k)
    if k > 0.72: c = mix(c, [255, 255, 255], (k - 0.72) * 0.9)
    return c

def face_color(mat, k, mode):
    if mode == "cold": return [34, 32, 30]
    if mode == "hot": return hot(0.35 + 0.6 * k)
    if isinstance(mat, tuple):
        _, u = mat
        base = rgb(MAT["forging"])
        t = max(0, (u - 0.5) / 0.5)
        c = shade(base, k)
        if mode != "earned" or t == 0: return c
        return mix(c, shade(temper(t), k), min(1, t * 1.6) * 0.85)
    return shade(rgb(MAT[mat]), k)

# ---------------------------------------------------------------- rendering
def fit(points, box=(10, 10, 90, 90)):
    xs = [p[0] for p in points]; ys = [p[1] for p in points]
    w = max(xs) - min(xs); h = max(ys) - min(ys)
    s = min((box[2] - box[0]) / w, (box[3] - box[1]) / h)
    ox = (box[0] + box[2]) / 2 - (min(xs) + max(xs)) / 2 * s
    oy = (box[1] + box[3]) / 2 - (min(ys) + max(ys)) / 2 * s
    return lambda p: (ox + p[0] * s, oy + p[1] * s), s

def poly(pts): return " ".join(f"{x:.2f},{y:.2f}" for x, y in pts)

def piece_body(tier, mode, fitbox=(4, 12, 96, 88)):
    """SVG elements (no wrapper) for a piece in a 0..100 box. mode: earned|cold|hot|relief:<hex>"""
    defs, els = [], []
    if tier == 4:
        return kettlebell(mode, fitbox)
    if tier == 7:
        return flame(mode, fitbox)
    parts = model(tier)
    allpts = [proj(p) for faces, _, _ in parts for f in faces for p in f]
    tf, s = fit(allpts, fitbox)
    rnd = random.Random(tier * 31 + 5)
    relief = mode.startswith("relief")
    ordered = sorted(((f, k, d, mat) for faces, c, mat in parts for f, k, d in lit_faces(faces, c)), key=lambda t: t[2]) if tier >= 3 else \
              [(f, k, d, mat) for faces, c, mat in parts for f, k, d in lit_faces(faces, c)]
    for f, k, _, mat in ordered:
        if True:
            pts = [tf(proj(p)) for p in f]
            if relief:
                base = rgb(mode.split(":")[1])
                col = mix([6, 6, 6], base, 0.25 + 0.7 * k)
                if k > 0.6: col = mix(col, [255, 255, 255], (k - 0.6) * 1.3)
            else:
                col = face_color(mat, k, mode)
            if mode == "cold":
                els.append(f'<polygon points="{poly(pts)}" fill="#211f1d" stroke="#3b3733" stroke-width="0.9" stroke-linejoin="round"/>')
                continue
            gid = uid("f")
            ys = [p[1] for p in pts]
            defs.append(f'<linearGradient id="{gid}" x1="0" y1="{min(ys):.1f}" x2="0" y2="{max(ys):.1f}" gradientUnits="userSpaceOnUse">'
                        f'<stop offset="0" stop-color="{hx(mix(col,[255,255,255],0.10))}"/><stop offset="1" stop-color="{hx(mix(col,[0,0,0],0.16))}"/></linearGradient>')
            els.append(f'<polygon points="{poly(pts)}" fill="url(#{gid})" stroke="url(#{gid})" stroke-width="0.5" stroke-linejoin="round"/>')
            # light catching the upper edge of each face
            if k > 0.5 and mode != "hot":
                top2 = sorted(pts, key=lambda p: p[1])[:2]
                els.append(f'<line x1="{top2[0][0]:.2f}" y1="{top2[0][1]:.2f}" x2="{top2[1][0]:.2f}" y2="{top2[1][1]:.2f}" stroke="#fff" stroke-opacity="{0.10 + 0.25*k:.2f}" stroke-width="0.7" stroke-linecap="round"/>')
            # ore: metal glints and rust in the rock
            if tier == 0 and mode == "earned" and len(f) >= 3:
                for _ in range(2):
                    a, b2 = rnd.random(), rnd.random()
                    if a + b2 > 1: a, b2 = 1 - a, 1 - b2
                    p0, p1, p2 = pts[0], pts[1], pts[2]
                    x = p0[0] + a * (p1[0] - p0[0]) + b2 * (p2[0] - p0[0])
                    y = p0[1] + a * (p1[1] - p0[1]) + b2 * (p2[1] - p0[1])
                    if rnd.random() < 0.35:
                        r = rnd.uniform(0.5, 1.0)
                        els.append(f'<polygon points="{x:.1f},{y-r:.1f} {x+r*0.8:.1f},{y:.1f} {x:.1f},{y+r:.1f} {x-r*0.8:.1f},{y:.1f}" fill="#e6dccb" opacity="{0.3+0.4*k:.2f}"/>')
                    else:
                        els.append(f'<ellipse cx="{x:.1f}" cy="{y:.1f}" rx="{rnd.uniform(2,4):.1f}" ry="{rnd.uniform(1,2):.1f}" fill="#a5521f" opacity="0.45"/>')
            # ingot: the smelter's stamp on the top face
            if tier == 1 and len(f) == 4 and mode == "earned" and all(abs(p[2] - 20) < 1e-6 for p in f):
                cx = sum(p[0] for p in pts) / 4; cy = sum(p[1] for p in pts) / 4
                els.append(f'<ellipse cx="{cx:.1f}" cy="{cy:.1f}" rx="6" ry="3.4" fill="none" stroke="#3a3632" stroke-width="1.1" opacity="0.8"/>'
                           f'<ellipse cx="{cx:.1f}" cy="{cy+0.7:.1f}" rx="6" ry="3.4" fill="none" stroke="#fff" stroke-width="0.6" opacity="0.25"/>')
    if tier == 3 and FORGING_VARIANT == "horseshoe" and HOLES:   # nail holes along the face
        hole = "#3b3733" if mode == "cold" else "#000000"
        for p3 in HOLES:
            x, y = tf(proj(p3))
            els.append(f'<rect x="{x-1.1*s:.2f}" y="{y-2.0*s:.2f}" width="{2.2*s:.2f}" height="{4.0*s:.2f}" rx="{1.0*s:.2f}" fill="{hole}" opacity=".7"/>')
    return defs, els

KB = (17, 16, 83, 92)  # natural bounds of the drawing below
def kb_fit(fitbox):
    s = min((fitbox[2]-fitbox[0]) / (KB[2]-KB[0]), (fitbox[3]-fitbox[1]) / (KB[3]-KB[1]))
    ox = (fitbox[0]+fitbox[2]) / 2 - (KB[0]+KB[2]) / 2 * s
    oy = (fitbox[1]+fitbox[3]) / 2 - (KB[1]+KB[3]) / 2 * s
    return lambda x, y: (ox + x * s, oy + y * s)

def kettlebell(mode, fitbox):
    """A kettlebell: the finished piece is gear you train with."""
    defs, els = [], []
    o = kb_fit(fitbox); s = o(1, 0)[0] - o(0, 0)[0]
    tr = f'transform="translate({o(0,0)[0]:.2f},{o(0,0)[1]:.2f}) scale({s:.4f})"'
    handle = "M27,56 C22,34 26,25 39,24 L61,24 C74,25 78,34 73,56"
    foot = "M36,88 L64,88"
    g = []
    if mode == "cold":
        g.append(f'<path d="{handle}" fill="none" stroke="#3b3733" stroke-width="11.5" stroke-linecap="round"/>')
        g.append(f'<path d="{handle}" fill="none" stroke="#211f1d" stroke-width="9.5" stroke-linecap="round"/>')
        g.append(f'<path d="{foot}" stroke="#3b3733" stroke-width="5" stroke-linecap="round"/>')
        g.append('<ellipse cx="50" cy="63" rx="28" ry="26" fill="#211f1d" stroke="#3b3733" stroke-width="1"/>')
        return defs, [f'<g {tr}>{"".join(g)}</g>']
    b, h = uid("kb"), uid("kh")
    if mode == "hot":
        stops = [("0", "#fff3cf"), (".3", "#ffc45e"), (".65", "#ed7b16"), ("1", "#7a1a08")]
        hstops = [("0", "#c4440f"), (".5", "#ffb347"), ("1", "#c4440f")]
    elif mode.startswith("relief"):
        base = rgb(mode.split(":")[1])
        stops = [("0", hx(mix(base, [255]*3, .7))), (".35", hx(mix(base, [255]*3, .15))), ("1", hx(mix(base, [0]*3, .65)))]
        hstops = [("0", hx(mix(base, [0]*3, .4))), (".5", hx(mix(base, [255]*3, .4))), ("1", hx(mix(base, [0]*3, .4)))]
    else:
        stops = [("0", "#ffffff"), (".16", "#e2e7ec"), (".48", "#8b949e"), (".8", "#353b42"), ("1", "#1c1f23")]
        hstops = [("0", "#3f6fb5"), (".2", "#6a4fa0"), (".4", "#a5633a"), (".5", "#d9b46a"), (".6", "#a5633a"), (".8", "#6a4fa0"), ("1", "#3f6fb5")]
    defs.append(f'<radialGradient id="{b}" cx="0.36" cy="0.3" r="0.78">' + "".join(f'<stop offset="{a}" stop-color="{c}"/>' for a, c in stops) + "</radialGradient>")
    defs.append(f'<linearGradient id="{h}" x1="0" y1="0" x2="1" y2="0">' + "".join(f'<stop offset="{a}" stop-color="{c}"/>' for a, c in hstops) + "</linearGradient>")
    g.append(f'<path d="{handle}" fill="none" stroke="#0b0a09" stroke-width="12" stroke-linecap="round" opacity=".75"/>')
    g.append(f'<path d="{handle}" fill="none" stroke="url(#{h})" stroke-width="9.5" stroke-linecap="round"/>')
    if mode != "hot":
        g.append(f'<path d="M26.5,44 C24,32 28,22.5 39,21.6 L61,21.6 C72,22.5 76,32 73.5,44" fill="none" stroke="#fff" stroke-opacity=".45" stroke-width="1.3" stroke-linecap="round"/>')
    g.append(f'<path d="{foot}" stroke="#0b0a09" stroke-width="5" stroke-linecap="round"/>')
    g.append(f'<ellipse cx="50" cy="63" rx="28" ry="26" fill="url(#{b})"/>')
    if mode == "earned":
        tb = uid("tb")  # temper colour bloom where the handle meets the bell
        defs.append(f'<radialGradient id="{tb}" cx=".5" cy="0" r=".7"><stop offset="0" stop-color="#6a4fa0" stop-opacity=".55"/><stop offset=".5" stop-color="#d9b46a" stop-opacity=".2"/><stop offset="1" stop-color="#d9b46a" stop-opacity="0"/></radialGradient>')
        g.append(f'<ellipse cx="50" cy="63" rx="28" ry="26" fill="url(#{tb})"/>')
    return defs, [f'<g {tr}>{"".join(g)}</g>']

FLAME = "M50,8 C58,22 74,30 74,52 C74,70 63,86 50,86 C37,86 26,70 26,54 C26,42 33,36 36,28 C38,38 42,42 46,44 C44,32 44,20 50,8Z"
FLAME_IN = "M50,42 C55,50 62,55 62,65 C62,75 56,80 50,80 C44,80 38,75 38,66 C38,59 42,56 44,51 C46,56 48,58 50,58 C49,52 48,47 50,42Z"
def flame(mode, fitbox):
    """Eternal: a flame that never goes out."""
    defs, els = [], []
    s = min((fitbox[2]-fitbox[0]) / 52, (fitbox[3]-fitbox[1]) / 80)
    tr = f'transform="translate({(fitbox[0]+fitbox[2])/2 - 50*s:.2f},{(fitbox[1]+fitbox[3])/2 - 47*s:.2f}) scale({s:.4f})"'
    if mode == "cold":
        return defs, [f'<g {tr}><path d="{FLAME}" fill="#211f1d" stroke="#3b3733" stroke-width="1.2"/><path d="{FLAME_IN}" fill="none" stroke="#3b3733" stroke-width="1"/></g>']
    g1, g2 = uid("fl"), uid("fi")
    if mode.startswith("relief"):
        base = rgb(mode.split(":")[1])
        defs.append(f'<linearGradient id="{g1}" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{hx(mix(base,[255]*3,.75))}"/><stop offset="1" stop-color="{hx(mix(base,[255]*3,.15))}"/></linearGradient>')
        defs.append(f'<linearGradient id="{g2}" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#ffffff"/><stop offset="1" stop-color="{hx(mix(base,[255]*3,.6))}"/></linearGradient>')
    else:
        defs.append(f'<linearGradient id="{g1}" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#ffe08a"/><stop offset=".6" stop-color="#ff7a2e"/><stop offset="1" stop-color="#c2185b"/></linearGradient>')
        defs.append(f'<linearGradient id="{g2}" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#ffffff"/><stop offset="1" stop-color="#ffe7a8"/></linearGradient>')
    return defs, [f'<g {tr}><path d="{FLAME}" fill="url(#{g1})"/><path d="{FLAME_IN}" fill="url(#{g2})"/></g>']

def bbox_of(tier, fitbox=(4, 12, 96, 88)):
    if tier == 4:
        f = kb_fit(fitbox)
        return f(0, KB[1])[1], f(0, KB[3])[1]
    parts = model(tier)
    pts = [proj(p) for faces, _, _ in parts for f in faces for p in f]
    tf, _ = fit(pts, fitbox)
    ys = [tf(p)[1] for p in pts]
    return min(ys), max(ys)

def svg(size, inner, defs="", extra_style=""):
    return (f'<svg width="{size}" height="{size}" viewBox="0 0 100 100" style="display:block;overflow:visible;{extra_style}" xmlns="http://www.w3.org/2000/svg">'
            f'<defs>{defs}</defs>{inner}</svg>')

# ---------------------------------------------------------------- variant A: the piece, heating up
def piece(tier, state, size, glow=True, shadow=True):
    """state: 'earned' | 'locked' | float progress (0..1, heating from the bottom)."""
    defs, els = [], []
    if shadow:
        sh = uid("sh")
        defs.append(f'<radialGradient id="{sh}"><stop offset="0" stop-color="#000" stop-opacity=".55"/><stop offset="1" stop-color="#000" stop-opacity="0"/></radialGradient>')
        els.append(f'<ellipse cx="50" cy="90" rx="36" ry="5" fill="url(#{sh})"/>')
    if state == "earned":
        d, e = piece_body(tier, "earned"); defs += d; els += e
        if tier == 4 and glow:
            gg = uid("gl")
            defs.append(f'<radialGradient id="{gg}"><stop offset="0" stop-color="#9fb8ff" stop-opacity=".22"/><stop offset="1" stop-color="#9fb8ff" stop-opacity="0"/></radialGradient>')
            els.insert(0, f'<circle cx="50" cy="52" r="48" fill="url(#{gg})"/>')
    elif state == "locked":
        d, e = piece_body(tier, "cold"); defs += d; els += e
    else:
        p = float(state)
        d, e = piece_body(tier, "cold"); defs += d; els += e
        y0, y1 = bbox_of(tier)
        cut = y1 - (y1 - y0) * p
        clip, band, blur = uid("c"), uid("b"), uid("bl")
        defs.append(f'<clipPath id="{clip}"><rect x="-10" y="{cut:.2f}" width="120" height="120"/></clipPath>')
        defs.append(f'<clipPath id="{band}"><rect x="-10" y="{cut-0.6:.2f}" width="120" height="2.2"/></clipPath>')
        defs.append(f'<filter id="{blur}" x="-50%" y="-50%" width="200%" height="200%"><feGaussianBlur stdDeviation="5"/></filter>')
        d2, e2 = piece_body(tier, "hot"); defs += d2
        hotg = "".join(e2)
        if glow:
            els.append(f'<g clip-path="url(#{clip})" filter="url(#{blur})" opacity=".85">{hotg}</g>')
        els.append(f'<g clip-path="url(#{clip})">{hotg}</g>')
        # the heat front: a thin white-hot line where the glow has reached
        front = "".join(e).replace('fill="#211f1d"', 'fill="#fff3cf"').replace('stroke="#3b3733"', 'stroke="#fff3cf"')
        if p < 0.999:
            els.append(f'<g clip-path="url(#{band})" opacity=".95">{front}</g>')
    return svg(size, "".join(els), "".join(defs))

# ---------------------------------------------------------------- variant B: struck tokens
FINISH = ["#54473e", "#7e7973", "#46525f", "#a3a5a9", "#cfd5dc"]
def token(tier, state, size):
    defs, els = [], []
    face, rim = uid("tf"), uid("tr")
    if state == "earned":
        base = rgb(FINISH[tier])
        defs.append(f'<radialGradient id="{face}" cx=".38" cy=".32" r=".8"><stop offset="0" stop-color="{hx(mix(base,[255]*3,.35))}"/><stop offset=".55" stop-color="{hx(base)}"/><stop offset="1" stop-color="{hx(mix(base,[0]*3,.5))}"/></radialGradient>')
        # rims, each tier's edge tells how it was made
        if tier == 0:   # rough cast edge
            rnd = random.Random(3); pts = []
            for i in range(28):
                a = i / 28 * math.tau; r = 47 + rnd.uniform(-2.2, 1.2)
                pts.append((50 + math.cos(a) * r, 50 + math.sin(a) * r))
            els.append(f'<polygon points="{poly(pts)}" fill="{hx(mix(base,[0]*3,.35))}"/>')
        elif tier == 1:  # plain bevelled
            els.append(f'<circle cx="50" cy="50" r="47" fill="{hx(mix(base,[0]*3,.3))}"/><circle cx="50" cy="50" r="47" fill="none" stroke="#fff" stroke-opacity=".25" stroke-width="1.2"/>')
        elif tier == 2:  # reeded edge
            els.append(f'<circle cx="50" cy="50" r="47" fill="{hx(mix(base,[0]*3,.35))}"/>')
            for i in range(60):
                a = i / 60 * math.tau
                els.append(f'<line x1="{50+math.cos(a)*42.5:.2f}" y1="{50+math.sin(a)*42.5:.2f}" x2="{50+math.cos(a)*46.5:.2f}" y2="{50+math.sin(a)*46.5:.2f}" stroke="#fff" stroke-opacity="{.12+.2*max(0,-math.sin(a+0.6)):.2f}" stroke-width=".9"/>')
        elif tier == 3:  # hammered facets
            for i in range(14):
                a0, a1 = i / 14 * math.tau, (i + 1) / 14 * math.tau
                k = 0.5 + 0.5 * math.cos((a0 + a1) / 2 + 2.3)
                els.append(f'<polygon points="50,50 {50+math.cos(a0)*47:.2f},{50+math.sin(a0)*47:.2f} {50+math.cos(a1)*47:.2f},{50+math.sin(a1)*47:.2f}" fill="{hx(mix(mix(base,[0]*3,.45),[255]*3,k*.35))}"/>')
        else:            # temper-coloured rim
            defs.append(f'<linearGradient id="{rim}" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#d9b46a"/><stop offset=".35" stop-color="#a5633a"/><stop offset=".6" stop-color="#6a4fa0"/><stop offset="1" stop-color="#3f6fb5"/></linearGradient>')
            els.append(f'<circle cx="50" cy="50" r="47" fill="url(#{rim})"/>')
        els.append(f'<circle cx="50" cy="50" r="41" fill="url(#{face})"/>')
        els.append(f'<circle cx="50" cy="50" r="41" fill="none" stroke="#000" stroke-opacity=".35" stroke-width="1.2"/>')
        if tier == 4:
            els.append('<circle cx="50" cy="50" r="37" fill="none" stroke="#2a2f35" stroke-opacity=".5" stroke-width=".6" stroke-dasharray="1 1.4"/>')
        d, e = piece_body(tier, "relief:" + hx(base), fitbox=(22, 24, 78, 76))
        sd = uid("sd")
        defs += d
        defs.append(f'<filter id="{sd}" x="-30%" y="-30%" width="160%" height="160%"><feDropShadow dx="0" dy="1.6" stdDeviation="1.2" flood-color="#000" flood-opacity=".6"/></filter>')
        els.append(f'<g filter="url(#{sd})">{"".join(e)}</g>')
        # light sweep on the face
        sw = uid("sw")
        defs.append(f'<linearGradient id="{sw}" x1="0" y1="0" x2="1" y2="1"><stop offset=".3" stop-color="#fff" stop-opacity="0"/><stop offset=".42" stop-color="#fff" stop-opacity=".22"/><stop offset=".5" stop-color="#fff" stop-opacity="0"/></linearGradient>')
        els.append(f'<circle cx="50" cy="50" r="41" fill="url(#{sw})"/>')
    else:
        els.append('<circle cx="50" cy="50" r="46" fill="#0f0e0d"/><circle cx="50" cy="50" r="46" fill="none" stroke="#fff" stroke-opacity=".06" stroke-width="1"/>')
        d, e = piece_body(tier, "cold", fitbox=(26, 28, 74, 72))
        defs += d; els.append(f'<g opacity=".7">{"".join(e)}</g>')
        if state != "locked":
            p = float(state); base = rgb(FINISH[tier]); ring = uid("rg")
            c = 2 * math.pi * 42
            col = hx(mix(base, [255]*3, .35)) if tier != 4 else "#d9b46a"
            els.append(f'<circle cx="50" cy="50" r="42" fill="none" stroke="#ffffff" stroke-opacity=".12" stroke-width="6"/>')
            els.append(f'<circle cx="50" cy="50" r="42" fill="none" stroke="{col}" stroke-width="6" stroke-linecap="round" stroke-dasharray="{c*p:.1f} {c:.1f}" transform="rotate(-90 50 50)"/>')
            a = -math.pi / 2 + p * math.tau
            els.append(f'<circle cx="{50+math.cos(a)*42:.2f}" cy="{50+math.sin(a)*42:.2f}" r="4" fill="#fff" style="filter:drop-shadow(0 0 3px {col})"/>')
    return svg(size, "".join(els), "".join(defs))

# ---------------------------------------------------------------- variant D: touchmarks
GLYPH = [
    '<path d="M20,64 L27,50 L39,47 L45,58 L38,69 L25,70Z M47,44 L56,33 L69,35 L73,48 L63,56 L51,54Z M54,66 L62,59 L74,61 L78,71 L68,78 L57,76Z"/>',
    '<path d="M16,68 L84,68 L73,36 L27,36Z"/>',
    '<path d="M10,56 L80,56 L90,46 L90,40 L20,40 L10,50Z"/>',
    '<path d="M24,22 L70,22 L76,28 L76,38 L70,44 L56,44 L56,84 Q50,88 44,84 L44,44 L24,44 Q19,33 24,22Z"/>',
    '<path d="M21,60 C16,32 21,14 38,13 L62,13 C79,14 84,32 79,60 L70,60 C73,36 69,25 60,25 L40,25 C31,25 27,36 30,60Z M78,67 A28,23 0 1 1 22,67 A28,23 0 1 1 78,67Z M35,86 L65,86 L65,92 L35,92Z"/>',
]
def touch(tier, state, size):
    defs, els = [], []
    plate, ember, brush = uid("pl"), uid("em"), uid("br")
    defs.append(f'<linearGradient id="{plate}" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#34383d"/><stop offset="1" stop-color="#1b1d20"/></linearGradient>')
    els.append(f'<rect x="3" y="3" width="94" height="94" rx="22" fill="url(#{plate})"/>')
    rnd = random.Random(tier + 11)
    for i in range(18):  # brushed grain
        y = 8 + i * 4.8 + rnd.uniform(-1, 1)
        els.append(f'<line x1="{8+rnd.uniform(0,10):.1f}" y1="{y:.1f}" x2="{92-rnd.uniform(0,10):.1f}" y2="{y+rnd.uniform(-.4,.4):.1f}" stroke="#fff" stroke-opacity="{rnd.uniform(.02,.06):.3f}" stroke-width=".6"/>')
    els.append('<rect x="3" y="3" width="94" height="94" rx="22" fill="none" stroke="#fff" stroke-opacity=".10" stroke-width="1"/>')
    g = GLYPH[tier]
    if state == "locked":
        els.append(f'<g fill="none" stroke="#5b6168" stroke-opacity=".5" stroke-width="1.4" stroke-dasharray="2.5 2.5">{g.replace("<path ","<path fill=\"none\" ")}</g>')
        return svg(size, "".join(els), "".join(defs))
    els.append(f'<g fill="#6b7178" transform="translate(1.1,1.4)">{g}</g>')  # lit lower wall of the cut
    els.append(f'<g fill="#0a0a0a">{g}</g>')
    defs.append(f'<linearGradient id="{ember}" x1="0" y1="1" x2="0" y2="0"><stop offset="0" stop-color="#a8300d"/><stop offset=".5" stop-color="#ed7b16"/><stop offset="1" stop-color="#ffd27a"/></linearGradient>')
    if state == "earned":
        bl = uid("bl")
        defs.append(f'<filter id="{bl}" x="-40%" y="-40%" width="180%" height="180%"><feGaussianBlur stdDeviation="3.5"/></filter>')
        els.append(f'<g fill="#ed7b16" opacity=".55" filter="url(#{bl})">{g}</g>')
        els.append(f'<g fill="url(#{ember})" transform="translate(50 52) scale(.9) translate(-50 -52)">{g}</g>')
    else:
        p = float(state); cl = uid("c")
        defs.append(f'<clipPath id="{cl}"><rect x="0" y="{88 - 76*p:.1f}" width="100" height="100"/></clipPath>')
        els.append(f'<g fill="url(#{ember})" clip-path="url(#{cl})" transform="translate(50 52) scale(.9) translate(-50 -52)">{g}</g>')
    return svg(size, "".join(els), "".join(defs))

# ---------------------------------------------------------------- variant C: on the anvil (hero art)
def anvil_hero(tier, progress, size):
    defs, els = [], []
    bg, an, sp = uid("hb"), uid("an"), uid("sp")
    defs.append(f'<radialGradient id="{bg}" cx=".5" cy=".55" r=".5"><stop offset="0" stop-color="#ed7b16" stop-opacity=".35"/><stop offset=".6" stop-color="#ed7b16" stop-opacity=".06"/><stop offset="1" stop-color="#ed7b16" stop-opacity="0"/></radialGradient>')
    defs.append(f'<linearGradient id="{an}" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#5a6068"/><stop offset=".12" stop-color="#2c3035"/><stop offset="1" stop-color="#141517"/></linearGradient>')
    els.append(f'<circle cx="50" cy="52" r="50" fill="url(#{bg})"/>')
    # anvil: horn left, heel right, waist, feet
    els.append(f'<path d="M8,64 C14,63 20,62 26,62 L80,62 L84,64 L84,70 L68,70 C64,72 62,76 62,80 L72,86 L72,90 L28,90 L28,86 L38,80 C38,76 36,72 32,70 L26,70 C18,70 12,67 8,64Z" fill="url(#{an})"/>')
    els.append('<path d="M10,63.6 C16,62.6 21,62 26,62 L80,62" stroke="#c9d0d8" stroke-opacity=".55" stroke-width=".8" fill="none"/>')
    inner = piece(tier, progress, 100, glow=True, shadow=False)
    inner = inner.replace('<svg width="100" height="100" viewBox="0 0 100 100"', '<svg x="22" y="20" width="56" height="44" viewBox="0 6 100 84" preserveAspectRatio="xMidYMax meet"')
    els.append(inner)
    rnd = random.Random(9)
    if progress not in ("earned", "locked"):
        for i in range(16):  # sparks
            a = rnd.uniform(-2.9, -0.25); L = rnd.uniform(6, 18); r0 = rnd.uniform(6, 12)
            x0, y0 = 50 + math.cos(a) * r0, 58 + math.sin(a) * r0
            els.append(f'<line x1="{x0:.1f}" y1="{y0:.1f}" x2="{x0+math.cos(a)*L:.1f}" y2="{y0+math.sin(a)*L:.1f}" stroke="{rnd.choice(["#ffd27a","#ffb347","#fff3cf"])}" stroke-width="{rnd.uniform(.5,1.1):.2f}" stroke-linecap="round" opacity="{rnd.uniform(.5,1):.2f}"/>')
    return svg(size, "".join(els), "".join(defs))

# ---------------------------------------------------------------- HTML boards
HEAD = """<!doctype html><html lang="en"><head><meta charset="utf-8"><title>{title}</title><script src="./support.js"></script></head><body><x-dc><helmet>
<link href="https://fonts.googleapis.com/css2?family=Oswald:wght@500;600;700&display=swap" rel="stylesheet">
<style>
body{{margin:0;background:#0C0B0A}}
.b{{box-sizing:border-box;background:#0C0B0A;color:#F2EFEA;font-family:-apple-system,system-ui,sans-serif;overflow:hidden}}
.fig{{font-family:Oswald,sans-serif}}
.eb{{font-size:12px;font-weight:700;letter-spacing:.08em;text-transform:uppercase;color:#ED7B16}}
.h{{font-size:28px;font-weight:700;letter-spacing:-.01em;margin:6px 0 8px}}
.p{{font-size:14px;line-height:1.45;color:#A39E97;max-width:560px}}
.sec{{font-size:13px;font-weight:600;color:#A39E97;margin:26px 0 10px}}
.card{{border-radius:22px;background:#1A1918}}
.row{{display:flex;align-items:center;gap:12px;padding:12px 16px;border-top:1px solid #2A2725}}
.row:first-child{{border-top:none}}
.m{{color:#A39E97}}
.five{{display:flex;justify-content:space-between}}
.five>div{{display:flex;flex-direction:column;align-items:center;gap:6px;width:20%}}
.nm{{font-size:15px;font-weight:600}} .rn{{font-size:11px;color:#77726c;letter-spacing:.06em}}
</style></helmet>
"""
TAIL = "</x-dc></body></html>"

def five_row(fn, size=96):
    cells = "".join(f'<div>{fn(t,"earned",size)}<div class="nm">{TIERS[t]}</div><div class="rn">{ROMAN[t]}</div></div>' for t in range(5))
    return f'<div class="five">{cells}</div>'

def states_row(fn, tiers=(2, 4), size=68):
    out = []
    for t in tiers:
        cells = "".join(f'<div style="display:flex;flex-direction:column;align-items:center;gap:6px">{fn(t,s,size)}<div style="font-size:12px" class="m">{lbl}</div></div>'
                        for s, lbl in (("locked", "Locked"), (0.3, "30%"), (0.75, "75%"), ("earned", "Earned")))
        out.append(f'<div style="display:flex;gap:18px;align-items:flex-end"><div style="width:84px;font-size:13px;font-weight:600">{TIERS[t]}</div>{cells}</div>')
    return '<div style="display:flex;flex-direction:column;gap:14px">' + "".join(out) + "</div>"

def app_snippet(fn, tally_counts=(10, 6, 2, 1, 1)):
    tally = "".join(f'<div style="display:flex;flex-direction:column;align-items:center;gap:4px;width:20%">{fn(t,"earned" if tally_counts[t] else "locked",40)}'
                    f'<div class="fig" style="font-size:20px;font-weight:600;line-height:1">{tally_counts[t]}</div><div style="font-size:11px" class="m">{TIERS[t]}</div></div>' for t in range(5))
    def track(name, states, nxt, pct):
        coins = "".join(fn(t, s, 32) for t, s in enumerate(states))
        pc = f'<div class="fig" style="margin-left:auto;font-size:20px;font-weight:700;color:#E8A55C">{pct}</div>' if pct else ""
        foot = f'<span class="m">Next:</span> {nxt}' if nxt else '<span style="color:#d9b46a">✓ All earned</span>'
        return (f'<div style="padding:13px 16px;border-top:1px solid #2A2725"><div style="display:flex;justify-content:space-between"><span style="font-size:17px;font-weight:600">{name}</span>'
                f'<span class="m" style="font-size:15px">{sum(1 for s in states if s=="earned")} of 5 ›</span></div>'
                f'<div style="display:flex;gap:8px;align-items:center;margin:9px 0 7px">{coins}{pc}</div><div style="font-size:13px">{foot}</div></div>')
    rows = (track("Workouts", ["earned"]*5, None, None)
            + track("Volume", ["earned", "earned", 0.41, "locked", "locked"], "Billet · Lift 1,000,000 lbs total", "41%")
            + track("Streak", ["earned", 0.7, "locked", "locked", "locked"], "Ingot · Keep the forge lit for 30 days", "70%"))
    closest = (f'<div class="row">{fn(2,0.84,44)}<div style="flex:1"><div style="font-size:17px;font-weight:600">PR Machine</div>'
               f'<div class="m" style="font-size:14px">Billet · Set 100 personal records</div></div><div class="fig" style="font-size:24px;font-weight:700;color:#E8A55C">84%</div></div>')
    return (f'<div style="width:358px"><div style="font-size:15px;font-weight:600;margin-bottom:6px">20 of 57 earned <span class="m" style="font-weight:400">· 3,100 XP</span></div>'
            f'<div style="display:flex;margin:12px 0 4px">{tally}</div>'
            f'<div class="sec">Closest to earning</div><div class="card">{closest}</div>'
            f'<div class="sec">All categories</div><div class="card" style="overflow:hidden">{rows.replace("border-top:1px solid #2A2725","",1)}</div></div>')

def board(name, title, eyebrow, head, para, fn, extra_right="", extra_bottom="", h=1300):
    html = HEAD.format(title=title) + f'<div class="b" style="width:820px;height:{h}px;padding:40px 44px">'
    html += f'<div class="eb">{eyebrow}</div><div class="h">{head}</div><div class="p">{para}</div>'
    html += f'<div class="sec">The five, earned</div>{five_row(fn)}'
    html += f'<div class="sec">States: locked, on the way, earned</div>{states_row(fn)}'
    html += f'<div class="sec" style="margin-top:34px">In the Achievements page, at real size</div>'
    html += f'<div style="display:flex;gap:44px;align-items:flex-start">{app_snippet(fn)}<div style="flex:1">{extra_right}</div></div>{extra_bottom}'
    html += "</div>" + TAIL
    open(os.path.join(OUT, name), "w").write(html)

def hero_block(art, caption):
    return f'<div style="display:flex;flex-direction:column;align-items:center;gap:10px">{art}<div class="m" style="font-size:12px;text-align:center;max-width:300px;line-height:1.4">{caption}</div></div>'

if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    board("TierPiece.dc.html", "Tiers A, the piece itself", "Variant A · recommended",
          "The piece itself, heating up",
          "Each tier is the object at that stage, lit by one light so all five feel like the same world. "
          "Progress is heat: an unearned piece sits cold and dark, and fills with forge-glow from the bottom as you close in. "
          "Shape, not colour, tells the tiers apart, so it reads in grey scale and for colour-blind eyes. "
          "The masterwork is a kettlebell: the thing you've been making all along is your own gear.",
          piece,
          extra_right=hero_block(piece(3, 0.62, 260), "Category page hero: the Forging you're working on, 62% hot.")
                      + '<div style="height:22px"></div>'
                      + hero_block(piece(4, "earned", 200), "When the category is done, the finished masterwork, temper colours on the handle."))
    board("TierToken.dc.html", "Tiers B, struck tokens", "Variant B",
          "Struck tokens",
          "Keeps today's round coins and progress rings, so the layout doesn't move. Each token carries its piece in relief, "
          "and its edge tells how it was made: a rough cast edge for ore, plain for the ingot, reeded for the billet, "
          "hammered facets for the forging, a temper-coloured rim for the masterwork. The finish brightens from raw iron to polished steel.",
          token,
          extra_right=hero_block(token(3, "earned", 220), "Hero: the forging token, hammered rim.")
                      + '<div style="height:22px"></div>' + hero_block(token(4, "earned", 200), "Masterwork, temper rim."))
    board("TierAnvil.dc.html", "Tiers C, on the anvil", "Variant C",
          "On the anvil",
          "The same art as A, but the category page stages the piece you're working on as a scene: on the anvil, glowing, throwing sparks. "
          "The list stays calm (A's pieces at small size); the drama lives on one screen. "
          "When you earn it, the sparks stop and the cooled piece sits finished on the anvil.",
          piece,
          extra_right=hero_block(anvil_hero(2, 0.84, 300), "Records · working on the Billet, 84% hot.")
                      + '<div style="height:18px"></div>' + hero_block(anvil_hero(4, "earned", 220), "Every tier earned: the masterwork, cooled."))
    board("TierTouch.dc.html", "Tiers D, maker's marks", "Variant D",
          "Maker's marks",
          "Smiths punched a touchmark into their work. Here each tier is a mark cut into a steel plate, and an earned mark is filled "
          "with glowing ember; a mark you're working toward fills from the bottom. The quietest option: flat, graphic, "
          "very legible at 32 pt, and closest to an SF Symbol in weight.",
          touch,
          extra_right=hero_block(touch(3, "earned", 220), "Hero: the Forging mark, ember-filled.")
                      + '<div style="height:22px"></div>' + hero_block(touch(4, 0.55, 200), "Masterwork, 55% of the way."))
    print("ok")
