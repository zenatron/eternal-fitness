"""Generates the badge-variant canvas: one artboard per variant, all 15 ranks."""
import json, math, os, random

ROOT = os.path.join(os.path.dirname(__file__), "canvas", "project")
os.makedirs(ROOT, exist_ok=True)

# key, name, minLevel, colour, symbol, celsius
TIERS = [
    ("gallium", "Gallium", 1, "C9D1D6", "Ga", 30),
    ("bismuth", "Bismuth", 3, "B98FC4", "Bi", 271),
    ("lead", "Lead", 5, "6E7378", "Pb", 327),
    ("magnesium", "Magnesium", 10, "DADAD3", "Mg", 650),
    ("aluminium", "Aluminium", 15, "B4B9BE", "Al", 660),
    ("bronze", "Bronze", 20, "B07A3A", "CuSn", 950),
    ("gold", "Gold", 25, "E0B341", "Au", 1064),
    ("inconel", "Inconel", 30, "8C8A80", "Ni", 1330),
    ("damascus", "Damascus", 40, "5F6266", "Fe", 1425),
    ("titanium", "Titanium", 50, "7D86B0", "Ti", 1668),
    ("iridium", "Iridium", 60, "DCD8CB", "Ir", 2446),
    ("osmium", "Osmium", 70, "8FA6BF", "Os", 3033),
    ("tungsten", "Tungsten", 80, "55595E", "W", 3422),
    ("carbide", "Carbide", 90, "34363B", "HfC", 3990),
    ("neutronium", "Neutronium", 100, "E6EEFF", "n", None),
]
BANDS = ["Soft", "Common", "Precious", "Refractory", "Extreme"]
STAMPS_LIGHT = {"lead", "damascus", "titanium", "tungsten", "carbide"}
# Incandescent colour each metal shows near its melting point (roughly blackbody).
GLOW = {"inconel": "C2381C", "damascus": "D9481E", "titanium": "F06A1F", "iridium": "FF8C2E",
        "osmium": "FFB547", "tungsten": "FFE0A0", "carbide": "FFF3DC", "neutronium": "B9CCFF"}


def rgb(h): return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))
def hexs(c): return "#%02X%02X%02X" % tuple(max(0, min(255, round(v))) for v in c)
def mix(h, other, t):
    a, b = rgb(h), rgb(other)
    return hexs(tuple(a[i] + (b[i] - a[i]) * t for i in range(3)))


def poly(pts): return " ".join(f"{x:.1f},{y:.1f}" for x, y in pts)


# ---- silhouettes: (back/top faces, front face, number position, number size, symbol position) ----
def shape_ingot():
    top = f'<polygon points="{poly([(19,0),(81,0),(90,18.4),(10,18.4)])}"/>'
    front = poly([(10, 18.4), (90, 18.4), (100, 68), (0, 68)])
    return dict(tops=[top], front=f'<polygon points="{front}"/>', num=(50, 59, 30), sym=(50, 13.2, 9))


def shape_pillow():
    top = '<path d="M12,22 C26,4 74,4 88,22 Z"/>'
    front = '<path d="M12,22 L88,22 C96,22 98,28 98,36 L98,58 C98,65 94,68 87,68 L13,68 C6,68 2,65 2,58 L2,36 C2,28 4,22 12,22 Z"/>'
    return dict(tops=[top], front=front, num=(50, 58, 30), sym=(50, 18, 8))


def shape_bullion():
    top = f'<polygon points="{poly([(8,0),(92,0),(100,14),(0,14)])}"/>'
    front = f'<polygon points="{poly([(0,14),(100,14),(100,60),(93,68),(7,68),(0,60)])}"/>'
    return dict(tops=[top], front=front, num=(50, 57, 28), sym=(50, 10.2, 8),
                rim=f'<polygon points="{poly([(6,19),(94,19),(94,58),(89,63),(11,63),(6,58)])}"/>')


def shape_hex():
    cx, cy, r = 45, 42, 31
    pts = [(cx + r * math.cos(math.radians(a)), cy + r * math.sin(math.radians(a))) for a in (180, 240, 300, 0, 60, 120)]
    d = (9, -11)
    (l, ul, ur, rr, lr, ll) = pts
    top = f'<polygon points="{poly([ul, (ul[0]+d[0], ul[1]+d[1]), (ur[0]+d[0], ur[1]+d[1]), ur])}"/>'
    side = f'<polygon points="{poly([ur, (ur[0]+d[0], ur[1]+d[1]), (rr[0]+d[0], rr[1]+d[1]), rr])}"/>'
    side2 = f'<polygon points="{poly([rr, (rr[0]+d[0], rr[1]+d[1]), (lr[0]+d[0], lr[1]+d[1]), lr])}"/>'
    front = f'<polygon points="{poly(pts)}"/>'
    return dict(tops=[top, side, side2], front=front, num=(45, 52, 29), sym=(57, 4.4, 7))


def shape_tri():
    front = f'<polygon points="{poly([(50,2),(97,64),(3,64)])}"/>'
    edge = f'<polygon points="{poly([(3,64),(97,64),(95,70),(5,70)])}"/>'
    return dict(tops=[], under=[edge], front=front, num=(50, 58, 25), sym=(50, 32, 8),
                rim=f'<polygon points="{poly([(50,13),(87,59),(13,59)])}"/>')


def shape_diamond():
    front = f'<polygon points="{poly([(50,0),(96,34),(50,68),(4,34)])}"/>'
    edge = f'<polygon points="{poly([(4,34),(50,68),(96,34),(96,40),(50,74),(4,40)])}"/>'
    return dict(tops=[], under=[edge], front=front, num=(50, 44, 25), sym=(50, 21, 7),
                rim=f'<polygon points="{poly([(50,9),(84,34),(50,59),(16,34)])}"/>')


def shape_orb():
    front = '<circle cx="50" cy="35" r="31"/>'
    return dict(tops=[], front=front, num=(50, 46, 28), sym=(50, 20, 7), orb=True)


def family_shape(i):
    if i <= 2: return shape_pillow()
    if i <= 5: return shape_ingot()
    if i <= 8: return shape_bullion()
    if i <= 11: return shape_hex()
    return [shape_tri, shape_diamond, shape_orb][i - 12]()


# ---- surface textures, drawn clipped to the front face ----
def texture(key, i, rnd, shape):
    out = []
    if key == "gallium":
        out.append('<ellipse cx="34" cy="38" rx="22" ry="6" fill="#fff" opacity=".45"/>')
        out.append('<ellipse cx="70" cy="48" rx="9" ry="3" fill="#fff" opacity=".3"/>')
    elif key == "bismuth":
        for k, inset in enumerate((6, 14, 22)):
            out.append(f'<rect x="{12+inset}" y="{22+inset*0.55:.1f}" width="{76-inset*2}" height="{44-inset*1.1:.1f}" '
                       f'fill="none" stroke="{"#fff" if k % 2 == 0 else "#000"}" stroke-opacity=".28" stroke-width="2.2"/>')
    elif key == "lead":
        for _ in range(7):
            x, y, r = rnd.uniform(10, 90), rnd.uniform(24, 64), rnd.uniform(3, 6)
            out.append(f'<ellipse cx="{x:.1f}" cy="{y:.1f}" rx="{r:.1f}" ry="{r*0.7:.1f}" fill="#000" opacity=".22"/>'
                       f'<path d="M{x-r:.1f},{y:.1f} A{r:.1f},{r*0.7:.1f} 0 0 0 {x+r:.1f},{y:.1f}" fill="none" stroke="#fff" stroke-opacity=".35" stroke-width=".9"/>')
    elif key == "magnesium":
        y = 16.0
        while y < 70:
            out.append(f'<line x1="0" x2="100" y1="{y:.1f}" y2="{y:.1f}" stroke="#fff" stroke-opacity="{rnd.uniform(.08,.3):.2f}" stroke-width="{rnd.uniform(.4,1):.1f}"/>')
            y += rnd.uniform(1.4, 3.2)
    elif key == "aluminium":
        for x in range(8, 100, 9):
            out.append(f'<line x1="{x}" x2="{x}" y1="0" y2="70" stroke="#000" stroke-opacity=".22" stroke-width="2"/>'
                       f'<line x1="{x+1.6}" x2="{x+1.6}" y1="0" y2="70" stroke="#fff" stroke-opacity=".4" stroke-width="1"/>')
    elif key == "bronze":
        for _ in range(26):
            x, y = rnd.uniform(0, 100), 68 - abs(rnd.gauss(0, 14))
            out.append(f'<circle cx="{x:.1f}" cy="{y:.1f}" r="{rnd.uniform(1,3.2):.1f}" fill="#4FB3A0" opacity="{rnd.uniform(.45,.85):.2f}"/>')
    elif key == "gold":
        out.append('<polygon points="20,0 44,0 18,80 -6,80" fill="#fff" opacity=".45"/>'
                   '<polygon points="50,0 58,0 32,80 24,80" fill="#fff" opacity=".3"/>')
    elif key == "inconel":
        for k in range(-80, 110, 6):
            out.append(f'<line x1="{k}" y1="0" x2="{k+70}" y2="80" stroke="#000" stroke-opacity=".2" stroke-width="1"/>'
                       f'<line x1="{k+70}" y1="0" x2="{k}" y2="80" stroke="#fff" stroke-opacity=".16" stroke-width="1"/>')
    elif key == "damascus":
        for b in range(9):
            y0 = 14 + b * 6.6
            d = "M0," + f"{y0:.1f}" + "".join(
                f" L{x:.1f},{y0 + math.sin(x / 100 * math.pi * 3 + b * 1.3) * 4.5:.1f}" for x in range(0, 101, 4))
            out.append(f'<path d="{d}" fill="none" stroke="{"#fff" if b % 2 == 0 else "#000"}" stroke-opacity=".45" stroke-width="2.4"/>')
    elif key == "titanium":
        out.append('<rect x="-10" y="-20" width="120" height="100" fill="url(#ANOD)" opacity=".75" style="mix-blend-mode:overlay"/>')
        for k in range(-60, 110, 3):
            out.append(f'<line x1="{k}" y1="80" x2="{k+40}" y2="0" stroke="#fff" stroke-opacity=".1" stroke-width=".6"/>')
    elif key == "iridium":
        out.append('<rect x="-10" y="-20" width="120" height="58" fill="#fff" opacity=".55"/>'
                   '<rect x="-10" y="38" width="120" height="3" fill="#3B4450" opacity=".6"/>'
                   '<rect x="-10" y="41" width="120" height="40" fill="#20262E" opacity=".35"/>')
    elif key == "osmium":
        s = 7
        for row in range(0, 14):
            for col in range(0, 12):
                cx = col * s * 1.5 - 4
                cy = row * s * 0.87 + (s * 0.43 if col % 2 else 0) - 4
                pts = [(cx + s * 0.55 * math.cos(math.radians(a)), cy + s * 0.55 * math.sin(math.radians(a))) for a in range(0, 360, 60)]
                o = rnd.uniform(.08, .35)
                out.append(f'<polygon points="{poly(pts)}" fill="#E8F1FF" fill-opacity="{o:.2f}" stroke="#1E2A3A" stroke-opacity=".35" stroke-width=".6"/>')
    elif key == "tungsten":
        for y in (24, 34):
            for x in range(4, 100, 5):
                out.append(f'<ellipse cx="{x}" cy="{y}" rx="2.6" ry="4" fill="none" stroke="#fff" stroke-opacity=".32" stroke-width=".8"/>')
        for _ in range(60):
            out.append(f'<circle cx="{rnd.uniform(0,100):.1f}" cy="{rnd.uniform(40,72):.1f}" r=".7" fill="#fff" opacity="{rnd.uniform(.1,.35):.2f}"/>')
    elif key == "carbide":
        out.append('<polygon points="-5,-5 45,-5 25,80 -5,80" fill="#fff" opacity=".16"/>'
                   '<polygon points="45,-5 70,80 25,80" fill="#fff" opacity=".05"/>'
                   '<polygon points="45,-5 105,-5 105,80 70,80" fill="#fff" opacity=".24"/>')
        for _ in range(45):
            out.append(f'<circle cx="{rnd.uniform(0,100):.1f}" cy="{rnd.uniform(0,75):.1f}" r="{rnd.uniform(.4,1.1):.1f}" fill="#fff" opacity="{rnd.uniform(.2,.7):.2f}"/>')
    elif key == "neutronium":
        out.append('<rect x="-10" y="-20" width="120" height="100" fill="url(#CORE)"/>')
    return "".join(out)


def finish_current(key):
    """The badge as shipped today."""
    if key == "bismuth":
        return '<rect x="-10" y="-20" width="120" height="100" fill="url(#IRID)" opacity=".6" style="mix-blend-mode:overlay"/>'
    if key == "titanium":
        return '<rect x="-10" y="-20" width="120" height="100" fill="url(#ANOD)" opacity=".45" style="mix-blend-mode:overlay"/>'
    if key == "damascus":
        return texture("damascus", 0, None, None)
    if key == "carbide":
        return ('<polygon points="0,0 45,0 25,80" fill="#fff" opacity=".16"/><polygon points="45,0 70,80 25,80" fill="#fff" opacity=".05"/>'
                '<polygon points="45,0 100,0 70,80" fill="#fff" opacity=".24"/>')
    if key == "neutronium":
        return '<rect x="-10" y="-20" width="120" height="100" fill="url(#CORE)"/>'
    s = .45 if key in ("gold", "bronze") else .3
    return f'<polygon points="18,-5 38,-5 18,80 -2,80" fill="#fff" opacity="{s}"/>'


class Board:
    def __init__(self, name):
        self.name, self.n = name, 0

    def uid(self):
        self.n += 1
        return f"{self.name}{self.n}"

    def badge(self, i, width, variant):
        key, name, lvl, col, sym, _ = TIERS[i]
        u = self.uid()
        rnd = random.Random(i * 7 + 3)
        shapes = variant in ("shapes", "combo")
        sh = family_shape(i) if shapes else shape_ingot()
        hallmark = variant in ("hallmarks", "combo")
        textured = variant in ("hallmarks", "shapes", "combo")
        heat = variant in ("heat", "combo")
        glow = GLOW.get(key) if heat else None
        if variant == "combo" and key in ("inconel", "damascus"):
            glow = None  # combo keeps the heat for the refractory ranks

        c = "#" + col
        base = col
        if heat and key in ("tungsten", "carbide") and variant == "heat":
            base = col
        defs = [
            f'<linearGradient id="{u}f" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{mix(base,"FFFFFF",.12)}"/>'
            f'<stop offset=".5" stop-color="{c}"/><stop offset="1" stop-color="{mix(base,"000000",.32)}"/></linearGradient>',
            f'<clipPath id="{u}c">{sh["front"]}</clipPath>',
        ]
        fin = texture(key, i, rnd, sh) if textured else finish_current(key)
        fin = fin.replace("url(#ANOD)", f"url(#{self.name}anod)").replace("url(#IRID)", f"url(#{self.name}irid)").replace("url(#CORE)", f"url(#{self.name}core)")
        if textured and key == "bismuth":
            fin = f'<rect x="-10" y="-20" width="120" height="100" fill="url(#{self.name}irid)" opacity=".6" style="mix-blend-mode:overlay"/>' + fin
        if textured and key in ("gold", "bronze", "aluminium", "magnesium", "lead", "gallium", "inconel") and key != "gold":
            fin += f'<polygon points="18,-5 34,-5 14,80 -2,80" fill="#fff" opacity=".22"/>'

        parts = []
        # glow behind
        if glow:
            strength = {"inconel": .35, "damascus": .45, "titanium": .55, "iridium": .65, "osmium": .75,
                        "tungsten": .9, "carbide": 1, "neutronium": 1}[key]
            if variant == "combo":
                strength *= .8
            parts.append(f'<g fill="#{glow}" opacity="{strength}" filter="url(#{self.name}blur)">{sh["front"]}{"".join(sh["tops"])}</g>')
        elif key == "neutronium":
            parts.append(f'<g fill="#8FA0FF" opacity=".9" filter="url(#{self.name}blur)">{sh["front"]}{"".join(sh["tops"])}</g>')

        for e in sh.get("under", []):
            parts.append(f'<g fill="{mix(base,"000000",.5)}">{e}</g>')
        for k, t in enumerate(sh["tops"]):
            parts.append(f'<g fill="{mix(base,"FFFFFF",.3 if k == 0 else 0) if k == 0 else mix(base,"000000",.18 + .12*k)}">{t}</g>')
        parts.append(f'<g fill="url(#{u}f)">{sh["front"]}</g>')
        if sh.get("orb"):
            parts.append(f'<g clip-path="url(#{u}c)">{fin}</g>')
            parts.append('<ellipse cx="50" cy="35" rx="47" ry="9" fill="none" stroke="#E6EEFF" stroke-opacity=".8" stroke-width="2" transform="rotate(-14 50 35)"/>')
        else:
            parts.append(f'<g clip-path="url(#{u}c)">{fin}</g>')
        if "rim" in sh:
            parts.append(f'<g fill="none" stroke="#fff" stroke-opacity=".35" stroke-width="1.4">{sh["rim"]}</g>'
                         f'<g fill="none" stroke="#000" stroke-opacity=".25" stroke-width="1.4" transform="translate(.8 1.2)">{sh["rim"]}</g>')
        # heat: incandescent rim, haze, cracks
        if glow:
            parts.append(f'<g fill="none" stroke="#{glow}" stroke-width="2.2" stroke-opacity=".85" clip-path="url(#{u}c)">{sh["front"]}</g>')
            if key == "tungsten":
                parts.append(f'<g clip-path="url(#{u}c)"><rect x="-10" y="-10" width="120" height="100" fill="url(#{self.name}wcore)"/></g>')
            if key == "carbide":
                cracks = ["M4,64 L14,54 L22,57 L30,46", "M70,68 L76,56 L88,52 L94,42", "M58,20 L64,27 L70,24"]
                parts.append(f'<g clip-path="url(#{u}c)" fill="none" stroke="#FFF3DC" stroke-linecap="round">'
                             + "".join(f'<path d="{d}" stroke-width="1.6"/><path d="{d}" stroke="#FF9A3C" stroke-opacity=".7" stroke-width="4" filter="url(#{self.name}soft)"/>' for d in cracks)
                             + '</g>')
            if variant == "heat" and key in ("osmium", "tungsten", "carbide", "titanium", "iridium"):
                for k, x in enumerate((30, 50, 70)):
                    parts.append(f'<path d="M{x},-4 C{x-5},-9 {x+5},-13 {x},-18" fill="none" stroke="#{glow}" stroke-opacity=".5" stroke-width="1.4" stroke-linecap="round"/>')
        parts.append(f'<g fill="none" stroke="#000" stroke-opacity=".25" stroke-width="{max(.6, 90/width):.2f}">{"".join(sh["tops"])}{sh["front"]}</g>')

        nx, ny, ns = sh["num"]
        light = key in STAMPS_LIGHT and not (glow and key == "tungsten")
        fill, shadow = ("#fff", "#000") if light else ("#000", "#fff")
        op = .88 if light else .66
        if width >= 60:
            parts.append(f'<text x="{nx}" y="{ny+1.2}" text-anchor="middle" font-size="{ns}" font-family="Barlow Condensed" font-weight="800" fill="{shadow}" fill-opacity=".35">{lvl}</text>'
                         f'<text x="{nx}" y="{ny}" text-anchor="middle" font-size="{ns}" font-family="Barlow Condensed" font-weight="800" fill="{fill}" fill-opacity="{op}">{lvl}</text>')
        else:
            parts.append(f'<text x="{nx}" y="{ny}" text-anchor="middle" font-size="{ns}" font-family="Barlow Condensed" font-weight="800" fill="{fill}" fill-opacity="{op}">{lvl}</text>')
        if hallmark and width >= 60:
            sx, sy, ss = sh["sym"]
            parts.append(f'<text x="{sx}" y="{sy}" text-anchor="middle" font-size="{ss}" font-family="Barlow Condensed" font-weight="700" '
                         f'letter-spacing=".5" fill="#000" fill-opacity=".55">{sym}</text>')
        if key == "neutronium" and width >= 60:
            for k in range(8):
                a = k / 8 * 2 * math.pi + .4
                d = 46 + (k % 3) * 6
                parts.append(f'<circle cx="{50+math.cos(a)*d:.1f}" cy="{35+math.sin(a)*d*.72:.1f}" r="{1.2 if k%2 else .8}" fill="#D6DEFF" opacity="{.5 + (k%3)*.2:.1f}"/>')

        h = width * 100 / 128
        return (f'<svg width="{width}" height="{h:.0f}" viewBox="-14 -22 128 100" role="img" aria-label="Level {lvl}, {name}">'
                f'<defs>{"".join(defs)}</defs>{"".join(parts)}</svg>')

    def defs(self):
        n = self.name
        return (f'<svg width="0" height="0" style="position:absolute" aria-hidden="true"><defs>'
                f'<filter id="{n}blur" x="-50%" y="-50%" width="200%" height="200%"><feGaussianBlur stdDeviation="6"/></filter>'
                f'<filter id="{n}soft" x="-50%" y="-50%" width="200%" height="200%"><feGaussianBlur stdDeviation="1.6"/></filter>'
                f'<linearGradient id="{n}irid" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#F0A6C8"/><stop offset=".25" stop-color="#F3D27A"/>'
                f'<stop offset=".5" stop-color="#7FD6C9"/><stop offset=".75" stop-color="#8E7CE0"/><stop offset="1" stop-color="#F0A6C8"/></linearGradient>'
                f'<linearGradient id="{n}anod" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="#4E6BD8"/><stop offset=".5" stop-color="#9A6BD8"/><stop offset="1" stop-color="#D8B86B"/></linearGradient>'
                f'<radialGradient id="{n}core" cx=".5" cy=".55" r=".55"><stop offset="0" stop-color="#fff"/><stop offset=".5" stop-color="#C9D3FF"/><stop offset="1" stop-color="#7A86E8"/></radialGradient>'
                f'<radialGradient id="{n}wcore" cx=".5" cy=".65" r=".6"><stop offset="0" stop-color="#FFF6DE" stop-opacity=".9"/><stop offset=".6" stop-color="#FFD98A" stop-opacity=".35"/><stop offset="1" stop-color="#FFD98A" stop-opacity="0"/></radialGradient>'
                + VISION.replace("ID", n) +
                '</defs></svg>')


VISION = (
    '<filter id="IDprot"><feColorMatrix type="matrix" values="0.567 0.433 0 0 0  0.558 0.442 0 0 0  0 0.242 0.758 0 0  0 0 0 1 0"/></filter>'
    '<filter id="IDdeut"><feColorMatrix type="matrix" values="0.625 0.375 0 0 0  0.7 0.3 0 0 0  0 0.3 0.7 0 0  0 0 0 1 0"/></filter>'
    '<filter id="IDtrit"><feColorMatrix type="matrix" values="0.95 0.05 0 0 0  0 0.433 0.567 0 0  0 0.475 0.525 0 0  0 0 0 1 0"/></filter>'
    '<filter id="IDgray"><feColorMatrix type="saturate" values="0"/></filter>'
)

VARIANTS = [
    ("Main", "current", "As shipped",
     "Today’s ingots: one silhouette, colour plus a few finishes. The top ranks go dull: tungsten and carbide are dark grey on a dark sheet."),
    ("Hallmarks", "hallmarks", "A · Hallmarks and surfaces",
     "Same ingot. Every metal gets its own surface (liquid gallium, hopper-crystal bismuth, dented lead, extruded aluminium, verdigris bronze, knurled Inconel, mirror iridium, crystalline osmium, coiled tungsten, sintered carbide) and its element is stamped on the top face."),
    ("Shapes", "shapes", "B · A shape for each family",
     "The silhouette changes every three ranks: soft poured slab, cast ingot, bullion bar, hex billet, then tooling shapes. Tungsten and carbide become cutting inserts; neutronium is a star core."),
    ("Heat", "heat", "C · Hot work",
     "The higher the melting point, the hotter the ingot glows. From Inconel up each badge burns at its working heat, so brightness climbs with rank: dull red, cherry, orange, yellow, white-hot carbide with cracks, then blue-white neutronium."),
    ("Combo", "combo", "D · Shapes, surfaces and heat",
     "B’s silhouettes, A’s surfaces and hallmarks, and C’s glow kept for the refractory ranks only (titanium up), so the top of the ladder is the brightest thing on screen."),
]

W, H = 1240, 960


def board_html(file, variant, title, idea):
    b = Board(file.lower())
    cells = []
    for col in range(5):
        items = []
        for row in range(3):
            i = col * 3 + row
            key, name, lvl, colr, sym, cel = TIERS[i]
            melt = "never melts" if cel is None else f"{cel:,}°C"
            items.append(
                f'<div style="display: flex; flex-direction: column; align-items: center; gap: 6px">'
                f'{b.badge(i, 136, variant)}'
                f'<div style="font-size: 17px; font-weight: 700; color: #F3EDE4">{name}</div>'
                f'<div style="font-size: 13px; color: #A39A8E">Level {lvl} · {sym} · {melt}</div></div>')
        cells.append(
            f'<div style="display: flex; flex-direction: column; gap: 22px; padding: 20px 8px; background: #1A1918; border-radius: 18px">'
            f'<div style="text-align: center; font-size: 12px; letter-spacing: 1.6px; text-transform: uppercase; color: #A39A8E; font-weight: 600">{BANDS[col]}</div>'
            + "".join(items) + '</div>')
    strip_dark = "".join(b.badge(i, 44, variant) for i in range(15))
    strip_light = "".join(b.badge(i, 44, variant) for i in range(15))
    return f'''<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>{title}</title>
<script src="./support.js"></script>
</head>
<body>
<x-dc>
<helmet>
<link rel="preconnect" href="https://fonts.googleapis.com">
<link href="https://fonts.googleapis.com/css2?family=Barlow+Condensed:wght@600;700;800&amp;family=Barlow:wght@400;500;600;700&amp;display=swap" rel="stylesheet">
<style>
body{{margin:0}}
a{{color:#F5A623}}a:hover{{color:#FFC35C}}
</style>
</helmet>
<div style="width: {W}px; height: {H}px; box-sizing: border-box; padding: 40px 48px; background: #0C0B0A; color: #F3EDE4; font-family: Barlow, system-ui, sans-serif; display: flex; flex-direction: column; gap: 22px; filter: {{{{visionFilter}}}}">
{b.defs()}
<div style="display: flex; flex-direction: column; gap: 6px">
<h1 style="margin: 0; font-family: 'Barlow Condensed', sans-serif; font-weight: 800; font-size: 44px; letter-spacing: .3px; color: #F5A623">{title}</h1>
<p style="margin: 0; font-size: 16px; line-height: 1.45; color: #CFC6BA; max-width: 960px">{idea}</p>
</div>
<div style="display: grid; grid-template-columns: repeat(5, minmax(0, 1fr)); gap: 14px">
{"".join(cells)}
</div>
<div style="display: flex; flex-direction: column; gap: 8px">
<div style="font-size: 12px; letter-spacing: 1.6px; text-transform: uppercase; color: #A39A8E; font-weight: 600">At Crew-list size, dark and light</div>
<div style="display: flex; justify-content: space-between; align-items: center; padding: 8px 14px; background: #1A1918; border-radius: 14px">{strip_dark}</div>
<div style="display: flex; justify-content: space-between; align-items: center; padding: 8px 14px; background: #FFFFFF; border-radius: 14px">{strip_light}</div>
</div>
</div>
</x-dc>
<script type="text/x-dc" data-dc-script data-props='{{"vision":{{"editor":"enum","options":["Normal colour vision","Protanopia","Deuteranopia","Tritanopia","Greyscale"],"default":"Normal colour vision"}},"$preview":{{"width":{W},"height":{H}}}}}'>
class Component extends DCLogic {{
renderVals() {{
const ids = {{ "Protanopia": "prot", "Deuteranopia": "deut", "Tritanopia": "trit", "Greyscale": "gray" }};
const v = ids[this.props.vision];
return {{ visionFilter: v ? "url(#{b.name}" + v + ")" : "none" }};
}}
}}
</script>
</body>
</html>
'''


def main():
  boards, order = {}, []
  for k, (file, variant, title, idea) in enumerate(VARIANTS):
      path = f"{file}.dc.html"
      with open(os.path.join(ROOT, path), "w") as f:
          f.write(board_html(file, variant, title, idea))
      x = (k % 2) * (W + 80) if k else 0
      y = 0 if k == 0 else ((k + 1) // 2) * (H + 120)
      if k == 0:
          x = (W + 80) // 2
      boards[path] = {"x": x, "y": y, "w": W, "h": H, "title": title}
      order.append(path)

  canvas = {"v": 3, "createdOnFiles": {"v": 1, "at": "2026-12-04T12:00:00Z"}, "title": "Metal rank badge variants",
            "launch": {"view": "canvas"}, "pages": [], "boards": boards, "order": order, "notes": {}, "designSystems": []}
  with open(os.path.join(ROOT, "canvas.json"), "w") as f:
      json.dump(canvas, f, indent=1)
  for p in order:
      print(p, os.path.getsize(os.path.join(ROOT, p)))


if __name__ == '__main__':
    main()
