"""Round two of variant D: escalating power, tungsten options, close-ups."""
import math, os, random
from gen import (TIERS, BANDS, GLOW, ROOT, VISION, mix, poly, texture,
                 shape_pillow, shape_ingot, shape_bullion, shape_hex, shape_diamond, shape_orb)

# What each band adds on top of the one below: nothing, sheen, a glint,
# glow and heat haze, sparks, rays.
GLOW_STRENGTH = {"titanium": .5, "iridium": .62, "osmium": .75, "tungsten": .9, "carbide": 1, "neutronium": 1}
BREATHE = {"titanium": 3.4, "iridium": 3.0, "osmium": 2.6, "tungsten": 2.2, "carbide": 1.9, "neutronium": 1.6}
SPARKS = {"osmium": 4, "tungsten": 7, "carbide": 10, "neutronium": 14}
RAYS = {"carbide": (8, .22, 40), "neutronium": (12, .34, 22)}
GLINT = {"gold", "inconel", "damascus"}
HAZE = {"titanium", "iridium", "osmium"}
DARK_STAMP = {"lead", "damascus", "titanium", "carbide"}


def hexd(cx, cy, r):
    return [(cx + r * math.cos(math.radians(a)), cy + r * math.sin(math.radians(a))) for a in (180, 240, 300, 0, 60, 120)]


def shape_hex2():
    sh = big_hex()
    sh["num"] = (46, 59, 28)
    sh["sym"] = (46, 31, 9)
    sh["symOnFront"] = True
    return sh


def big_hex():
    cx, cy, r = 46, 42, 34
    pts = hexd(cx, cy, r)
    d = (8, -10)
    (l, ul, ur, rr, lr, ll) = pts
    mv = lambda p: (p[0] + d[0], p[1] + d[1])
    top = f'<polygon points="{poly([ul, mv(ul), mv(ur), ur])}"/>'
    side = f'<polygon points="{poly([ur, mv(ur), mv(rr), rr])}"/>'
    side2 = f'<polygon points="{poly([rr, mv(rr), mv(lr), lr])}"/>'
    return dict(tops=[top, side, side2], front=f'<polygon points="{poly(pts)}"/>')


def shape_octagon():
    pts = [(30, 4), (70, 4), (92, 20), (92, 50), (70, 66), (30, 66), (8, 50), (8, 20)]
    edge = poly([(8, 50), (30, 66), (70, 66), (92, 50), (92, 56), (70, 72), (30, 72), (8, 56)])
    return dict(tops=[], under=[f'<polygon points="{edge}"/>'], front=f'<polygon points="{poly(pts)}"/>',
                num=(50, 44, 26), sym=(50, 20, 9), symOnFront=True, coil=True,
                rim=f'<polygon points="{poly([(33,10),(67,10),(86,23),(86,47),(67,60),(33,60),(14,47),(14,23)])}"/>')


def shape_anvil():
    front = ('<path d="M2,18 L98,18 L98,30 L80,32 L70,42 L70,56 L84,66 L16,66 L30,56 L30,42 '
             'L22,34 C12,32 4,26 2,18 Z"/>')
    top = f'<polygon points="{poly([(8,10),(94,10),(98,18),(2,18)])}"/>'
    return dict(tops=[top], front=front, num=(50, 60, 17), sym=(62, 28, 8), symOnFront=True)


def tungsten_shape(kind):
    return {"crystals": None, "octagon": shape_octagon, "anvil": shape_anvil}[kind]


def family_shape2(i, tung="crystals"):
    if i <= 2: return shape_pillow()
    if i <= 5: return shape_ingot()
    if i <= 8: return shape_bullion()
    if i <= 11: return shape_hex2()
    if i == 12:
        f = tungsten_shape(tung)
        return f() if f else None
    return shape_diamond() if i == 13 else shape_orb()


CRYSTAL_RODS = [(2, 22, 40, 30), (78, 98, 44, 34), (14, 38, 24, 10), (62, 86, 30, 18), (34, 66, 10, -10)]  # back to front: x0, x1, shoulder y, apex y


def rod_poly(x0, x1, ys, apex, bottom=64):
    xm = (x0 + x1) / 2
    return [(x0, bottom), (x0, ys), (xm, apex), (x1, ys), (x1, bottom)]


VIEW = ("-14 -22 128 100", 100 / 128)


class Board2:
    def __init__(self, name):
        self.name, self.n = name, 0

    def uid(self):
        self.n += 1
        return f"{self.name}{self.n}"

    def defs(self):
        n = self.name
        return (f'<svg width="0" height="0" style="position:absolute" aria-hidden="true"><defs>'
                f'<filter id="{n}blur" x="-60%" y="-60%" width="220%" height="220%"><feGaussianBlur stdDeviation="6"/></filter>'
                f'<filter id="{n}blurL" x="-80%" y="-80%" width="260%" height="260%"><feGaussianBlur stdDeviation="12"/></filter>'
                f'<filter id="{n}soft" x="-50%" y="-50%" width="200%" height="200%"><feGaussianBlur stdDeviation="1.6"/></filter>'
                f'<linearGradient id="{n}irid" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#F0A6C8"/><stop offset=".25" stop-color="#F3D27A"/>'
                f'<stop offset=".5" stop-color="#7FD6C9"/><stop offset=".75" stop-color="#8E7CE0"/><stop offset="1" stop-color="#F0A6C8"/></linearGradient>'
                f'<linearGradient id="{n}anod" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="#4E6BD8"/><stop offset=".5" stop-color="#9A6BD8"/><stop offset="1" stop-color="#D8B86B"/></linearGradient>'
                f'<radialGradient id="{n}core" cx=".5" cy=".55" r=".55"><stop offset="0" stop-color="#fff"/><stop offset=".5" stop-color="#C9D3FF"/><stop offset="1" stop-color="#7A86E8"/></radialGradient>'
                f'<radialGradient id="{n}wcore" cx=".5" cy=".6" r=".6"><stop offset="0" stop-color="#FFF8E6" stop-opacity=".95"/><stop offset=".55" stop-color="#FFD98A" stop-opacity=".45"/><stop offset="1" stop-color="#FFB547" stop-opacity="0"/></radialGradient>'
                f'<radialGradient id="{n}halo" cx=".5" cy=".5" r=".5"><stop offset="0" stop-color="#DDE6FF" stop-opacity=".9"/><stop offset=".45" stop-color="#8FA0FF" stop-opacity=".35"/><stop offset="1" stop-color="#8FA0FF" stop-opacity="0"/></radialGradient>'
                + VISION.replace("ID", n) + '</defs></svg>')

    def badge(self, i, width, tung="crystals", show_stamp=True, shape=None):
        key, name, lvl, col, sym, _ = TIERS[i]
        u, n = self.uid(), self.name
        rnd = random.Random(i * 7 + 3)
        large = width >= 60
        glow = GLOW.get(key) if key in GLOW_STRENGTH else None
        sh = shape() if shape else family_shape2(i, tung)
        crystals = sh is None
        parts = []

        def tex(clip_id):
            if sh and sh.get("notex"):
                return ""
            t = texture(key, i, random.Random(i * 7 + 3), sh)
            t = t.replace("url(#ANOD)", f"url(#{n}anod)").replace("url(#IRID)", f"url(#{n}irid)").replace("url(#CORE)", f"url(#{n}core)")
            if key == "bismuth":
                t = f'<rect x="-10" y="-20" width="120" height="100" fill="url(#{n}irid)" opacity=".6" style="mix-blend-mode:overlay"/>' + t
            if key in ("aluminium", "magnesium", "lead", "gallium", "inconel", "bronze"):
                t += '<polygon points="18,-5 34,-5 14,80 -2,80" fill="#fff" opacity=".22"/>'
            if key == "tungsten":
                rd = random.Random(5)
                t = "".join(f'<circle cx="{rd.uniform(0,100):.1f}" cy="{rd.uniform(0,72):.1f}" r=".7" fill="#fff" opacity="{rd.uniform(.1,.35):.2f}"/>' for _ in range(70))
                t += '<polygon points="18,-5 34,-5 14,80 -2,80" fill="#fff" opacity=".14"/>'
            return f'<g clip-path="url(#{clip_id})">{t}</g>'

        silhouette = ("".join(f'<polygon points="{poly(rod_poly(*r))}"/>' for r in CRYSTAL_RODS) +
                      '<polygon points="4,60 96,60 100,70 0,70"/>') if crystals else sh["front"] + "".join(sh.get("tops", []))

        # rays, behind everything
        if large and key in RAYS:
            count, op, dur = RAYS[key]
            rays = []
            for k in range(count):
                a = k / count * 2 * math.pi
                L = 62 if k % 2 == 0 else 48
                w = .05
                p1 = (50 + math.cos(a - w) * 14, 35 + math.sin(a - w) * 14)
                p2 = (50 + math.cos(a) * L, 35 + math.sin(a) * L)
                p3 = (50 + math.cos(a + w) * 14, 35 + math.sin(a + w) * 14)
                rays.append(f'<polygon points="{poly([p1, p2, p3])}"/>')
            parts.append(f'<g class="spin fx" style="animation-duration:{dur}s" fill="#{GLOW[key]}" opacity="{op}">{"".join(rays)}</g>')
        if key == "neutronium":
            parts.append(f'<circle class="fx" cx="50" cy="35" r="{58 if large else 46}" fill="url(#{n}halo)"/>')
        # glow
        if glow:
            s = GLOW_STRENGTH[key]
            layer = f'<g fill="#{glow}" opacity="{s}" filter="url(#{n}blur)">{silhouette}</g>'
            if key in ("tungsten", "carbide", "neutronium"):
                layer = f'<g fill="#{glow}" opacity="{s*.7:.2f}" filter="url(#{n}blurL)">{silhouette}</g>' + layer
            parts.append(f'<g class="br" style="animation-duration:{BREATHE[key]}s">{layer}</g>' if large else layer)

        if crystals:
            parts.append(f'<polygon points="4,60 96,60 100,70 0,70" fill="{mix(col,"000000",.45)}"/>'
                         f'<polygon points="4,60 96,60 100,70 0,70" fill="#{glow}" opacity=".35"/>')
            for k, r in enumerate(CRYSTAL_RODS):
                x0, x1, ys, apex = r
                xm = (x0 + x1) / 2
                rid = f"{u}r{k}"
                pts = poly(rod_poly(*r))
                parts.append(f'<defs><clipPath id="{rid}"><polygon points="{pts}"/></clipPath>'
                             f'<linearGradient id="{rid}g" gradientUnits="userSpaceOnUse" x1="0" y1="{apex}" x2="0" y2="64"><stop offset="0" stop-color="#FFFBEF"/>'
                             f'<stop offset=".2" stop-color="#FFD98A"/><stop offset=".42" stop-color="#C9763A"/><stop offset=".6" stop-color="{mix(col,"FFFFFF",.15)}"/>'
                             f'<stop offset="1" stop-color="{mix(col,"000000",.35)}"/></linearGradient></defs>')
                parts.append(f'<polygon points="{pts}" fill="url(#{rid}g)"/>')
                stri = "".join(f'<line x1="{x:.1f}" y1="{ys}" x2="{x:.1f}" y2="64" stroke="#000" stroke-opacity=".18" stroke-width=".7"/>' for x in (x0 + (x1-x0)*f for f in (.2, .35, .65, .8)))
                parts.append(f'<g clip-path="url(#{rid})">{stri}</g>')
                parts.append(f'<polygon points="{poly([(xm,apex),(x1,ys),(x1,64),(xm,64)])}" fill="#000" opacity=".22"/>'
                             f'<polygon points="{poly([(x0,ys),(xm,apex),(xm,ys)])}" fill="#fff" opacity=".35"/>'
                             f'<polygon points="{poly([(xm,apex),(x1,ys),(xm,ys)])}" fill="#fff" opacity=".12"/>'
                             f'<line x1="{xm}" y1="{apex}" x2="{xm}" y2="64" stroke="#fff" stroke-opacity=".3" stroke-width=".8"/>')
                parts.append(f'<g clip-path="url(#{rid})"><polygon points="{pts}" fill="none" stroke="#{glow}" stroke-width="2.4" stroke-opacity=".9"/></g>')
                parts.append(f'<polygon points="{pts}" fill="none" stroke="#000" stroke-opacity=".3" stroke-width="{max(.6, 90/width):.2f}"/>')
            nx, ny, ns = 50, 56, 20
            sx, sy, ss = 50, 22, 9
        else:
            fid, cid = f"{u}f", f"{u}c"
            parts.append(f'<defs><linearGradient id="{fid}" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{mix(col,"FFFFFF",.12)}"/>'
                         f'<stop offset=".5" stop-color="#{col}"/><stop offset="1" stop-color="{mix(col,"000000",.32)}"/></linearGradient>'
                         f'<clipPath id="{cid}">{sh["front"]}</clipPath></defs>')
            for e in sh.get("under", []):
                parts.append(f'<g fill="{mix(col,"000000",.5)}">{e}</g>')
                if glow:
                    parts.append(f'<g fill="#{glow}" opacity=".45">{e}</g>')
            for k, t in enumerate(sh.get("tops", [])):
                top_fill = "#FFE3A3" if key == "tungsten" and k == 0 else mix(col,"FFFFFF",.3) if k == 0 else mix(col,"000000",.18 + .12*k)
                parts.append(f'<g fill="{top_fill}">{t}</g>')
            parts.append(f'<g fill="url(#{fid})">{sh["front"]}</g>')
            parts.append(tex(cid))
            if sh.get("overlay"):
                parts.append(f'<g clip-path="url(#{cid})">{sh["overlay"]}</g>')
            if sh.get("after"):
                parts.append(sh["after"].replace("GLOWID", n))
            if sh.get("coil"):
                coil = "".join(f'<ellipse cx="{x}" cy="56" rx="2.4" ry="4.2" fill="none" stroke="#FFF3DC" stroke-width="1.1"/>' for x in range(20, 82, 4))
                parts.append(f'<g clip-path="url(#{cid})">{coil}<g filter="url(#{n}soft)" opacity=".8">{coil}</g></g>')
            if sh.get("orb"):
                parts.append('<ellipse cx="50" cy="35" rx="48" ry="9" fill="none" stroke="#E6EEFF" stroke-opacity=".85" stroke-width="2" transform="rotate(-14 50 35)"/>')
            if "rim" in sh:
                parts.append(f'<g fill="none" stroke="#fff" stroke-opacity=".35" stroke-width="1.4">{sh["rim"]}</g>'
                             f'<g fill="none" stroke="#000" stroke-opacity=".25" stroke-width="1.4" transform="translate(.8 1.2)">{sh["rim"]}</g>')
            if glow:
                parts.append(f'<g fill="none" stroke="#{glow}" stroke-width="2.4" stroke-opacity=".9" clip-path="url(#{cid})">{sh["front"]}</g>')
            if key == "carbide":
                cracks = ["M16,34 L26,38 L32,30 L40,32", "M60,56 L66,48 L74,46 L80,40", "M56,12 L60,20 L66,18"]
                inner = "".join(f'<path d="{d}" stroke-width="1.6"/><path d="{d}" stroke="#FF9A3C" stroke-opacity=".7" stroke-width="4" filter="url(#{n}soft)"/>' for d in cracks)
                parts.append(f'<g clip-path="url(#{cid})" fill="none" stroke="#FFF3DC" stroke-linecap="round"{" class=\"fl\"" if large else ""}>{inner}</g>')
            parts.append(f'<g fill="none" stroke="#000" stroke-opacity=".25" stroke-width="{max(.6, 90/width):.2f}">{"".join(sh.get("tops", []))}{sh["front"]}</g>')
            nx, ny, ns = sh["num"]
            sx, sy, ss = sh["sym"]

        # stamps
        light = key in DARK_STAMP or key == "tungsten"
        fill, shadow = ("#fff", "#000") if light else ("#000", "#fff")
        op = .88 if light else .68
        parts.append(f'<text x="{nx}" y="{ny+1.2}" text-anchor="middle" font-size="{ns}" font-family="Barlow Condensed" font-weight="800" fill="{shadow}" fill-opacity=".35">{lvl}</text>'
                     f'<text x="{nx}" y="{ny}" text-anchor="middle" font-size="{ns}" font-family="Barlow Condensed" font-weight="800" fill="{fill}" fill-opacity="{op}">{lvl}</text>')
        if large and show_stamp:
            on_front = crystals or sh.get("symOnFront") or sh.get("orb") or key == "carbide"
            sfill = "#3A2208" if crystals else fill if on_front else "#000"
            sop = .8 if crystals else .7 if on_front else .55
            parts.append(f'<text x="{sx}" y="{sy}" text-anchor="middle" font-size="{ss}" font-family="Barlow Condensed" font-weight="700" '
                         f'letter-spacing=".6" fill="{sfill}" fill-opacity="{sop}">{sym}</text>')

        # glint on precious metals
        if large and key in GLINT:
            gx, gy = {"gold": (88, 22), "inconel": (12, 22), "damascus": (90, 50)}[key]
            star = f"M{gx},{gy-7} Q{gx},{gy} {gx+7},{gy} Q{gx},{gy} {gx},{gy+7} Q{gx},{gy} {gx-7},{gy} Q{gx},{gy} {gx},{gy-7} Z"
            parts.append(f'<path class="tw" style="animation-delay:{-i*.7:.1f}s" d="{star}" fill="#FFF7DF"/>')
        # heat haze over the refractory band
        if large and key in HAZE:
            for k, x in enumerate((32, 50, 68)):
                parts.append(f'<path class="hz" style="animation-delay:{-k*.8:.1f}s" d="M{x},-2 C{x-5},-7 {x+5},-11 {x},-16" fill="none" '
                             f'stroke="#{glow}" stroke-opacity=".7" stroke-width="1.6" stroke-linecap="round"/>')
        # sparks
        if large and key in SPARKS:
            sc = "D6DEFF" if key == "neutronium" else "FFD27A" if key != "carbide" else "FFF3DC"
            for k in range(SPARKS[key]):
                x, y = rnd.uniform(18, 82), rnd.uniform(4, 40)
                a = math.atan2(y - 40, x - 50) + rnd.uniform(-.4, .4)
                d = rnd.uniform(20, 38)
                dx, dy = math.cos(a) * d, math.sin(a) * d - 8
                t = rnd.uniform(1.1, 2.0)
                parts.append(f'<circle class="sp" style="--dx:{dx:.1f}px;--dy:{dy:.1f}px;animation-duration:{t:.2f}s;animation-delay:{-rnd.uniform(0,t):.2f}s" '
                             f'cx="{x:.1f}" cy="{y:.1f}" r="{rnd.uniform(.8,1.7):.1f}" fill="#{sc}"/>')

        h = width * VIEW[1]
        return (f'<svg width="{width}" height="{h:.0f}" viewBox="{VIEW[0]}" style="overflow:visible" role="img" aria-label="Level {lvl}, {name}">'
                f'{"".join(parts)}</svg>')


HELMET = '''<helmet>
<link rel="preconnect" href="https://fonts.googleapis.com">
<link href="https://fonts.googleapis.com/css2?family=Barlow+Condensed:wght@600;700;800&amp;family=Barlow:wght@400;500;600;700&amp;display=swap" rel="stylesheet">
<style>
body{margin:0}
a{color:#F5A623}a:hover{color:#FFC35C}
@keyframes br{0%,100%{opacity:1}50%{opacity:.5}}.br{animation:br 3s ease-in-out infinite}
@keyframes sp{0%{transform:translate(0,0);opacity:0}12%{opacity:1}100%{transform:translate(var(--dx),var(--dy));opacity:0}}.sp{animation:sp 1.6s ease-out infinite}
@keyframes spin{to{transform:rotate(360deg)}}.spin{transform-box:view-box;transform-origin:50px 35px;animation:spin 30s linear infinite}
@keyframes hz{0%{transform:translateY(5px);opacity:0}40%{opacity:.8}100%{transform:translateY(-9px);opacity:0}}.hz{animation:hz 2.4s ease-in-out infinite}
@keyframes tw{0%,72%,100%{opacity:0;transform:scale(.2) rotate(0)}84%{opacity:1;transform:scale(1) rotate(45deg)}}.tw{transform-box:fill-box;transform-origin:center;animation:tw 3.6s ease-in-out infinite}
@keyframes fl{0%,100%{opacity:1}30%{opacity:.55}60%{opacity:.9}}.fl{animation:fl 1.4s ease-in-out infinite}
@media (prefers-reduced-motion:reduce){.br,.sp,.spin,.hz,.tw,.fl{animation:none}.sp,.tw{opacity:0}}
</style>
</helmet>'''


def page(title, w, h, inner, name):
    return f'''<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>{title}</title>
<script src="./support.js"></script>
</head>
<body>
<x-dc>
{HELMET}
<div style="width: {w}px; height: {h}px; box-sizing: border-box; padding: 40px 48px; background: #0C0B0A; color: #F3EDE4; font-family: Barlow, system-ui, sans-serif; display: flex; flex-direction: column; gap: 22px; filter: {{{{visionFilter}}}}">
{inner}
</div>
</x-dc>
<script type="text/x-dc" data-dc-script data-props='{{"vision":{{"editor":"enum","options":["Normal colour vision","Protanopia","Deuteranopia","Tritanopia","Greyscale"],"default":"Normal colour vision"}},"$preview":{{"width":{w},"height":{h}}}}}'>
class Component extends DCLogic {{
renderVals() {{
const ids = {{ "Protanopia": "prot", "Deuteranopia": "deut", "Tritanopia": "trit", "Greyscale": "gray" }};
const v = ids[this.props.vision];
return {{ visionFilter: v ? "url(#{name}" + v + ")" : "none" }};
}}
}}
</script>
</body>
</html>
'''


def head(title, idea):
    return (f'<div style="display: flex; flex-direction: column; gap: 6px">'
            f'<h1 style="margin: 0; font-family: \'Barlow Condensed\', sans-serif; font-weight: 800; font-size: 44px; letter-spacing: .3px; color: #F5A623">{title}</h1>'
            f'<p style="margin: 0; font-size: 16px; line-height: 1.45; color: #CFC6BA; max-width: 1000px">{idea}</p></div>')


def label(text):
    return f'<div style="font-size: 12px; letter-spacing: 1.6px; text-transform: uppercase; color: #A39A8E; font-weight: 600">{text}</div>'


def caption(i):
    key, name, lvl, col, sym, cel = TIERS[i]
    melt = "never melts" if cel is None else f"{cel:,}°C"
    return (f'<div style="font-size: 17px; font-weight: 700; color: #F3EDE4">{name}</div>'
            f'<div style="font-size: 13px; color: #A39A8E">Level {lvl} · {sym} · {melt}</div>')


ADDS = ["Plain metal", "Sheen", "Glint", "Glow and heat haze", "Sparks and rays"]


def ladder():
    b = Board2("ladder")
    cols = []
    for c in range(5):
        items = "".join(f'<div style="display: flex; flex-direction: column; align-items: center; gap: 6px">{b.badge(c*3+r, 136)}{caption(c*3+r)}</div>' for r in range(3))
        cols.append(f'<div style="display: flex; flex-direction: column; gap: 22px; padding: 18px 8px; background: #1A1918; border-radius: 18px">'
                    f'<div style="display: flex; flex-direction: column; align-items: center; gap: 2px">{label(BANDS[c])}'
                    f'<div style="font-size: 13px; color: #F5A623; font-weight: 600">+ {ADDS[c]}</div></div>{items}</div>')
    strip = lambda bg: (f'<div style="display: flex; justify-content: space-between; align-items: center; padding: 10px 14px; background: {bg}; border-radius: 14px">'
                        + "".join(b.badge(i, 44) for i in range(15)) + '</div>')
    inner = (b.defs() + head("D · Power ladder",
             "Each band keeps everything below it and adds one effect, so the badge gets louder as you climb. Soft metals are plain; common metals catch a sheen; "
             "precious ones twinkle; refractory ones glow, breathe and give off heat haze; the extreme band throws sparks and rays. Tungsten is now a cluster of "
             "crystal bars. Every badge carries its element.")
             + f'<div style="display: grid; grid-template-columns: repeat(5, minmax(0, 1fr)); gap: 14px">{"".join(cols)}</div>'
             + f'<div style="display: flex; flex-direction: column; gap: 8px">{label("At Crew-list size, dark and light: glow stays, motion and sparks drop out")}{strip("#1A1918")}{strip("#FFFFFF")}</div>')
    return page("D · Power ladder", 1240, 1010, inner, b.name)


def tungsten_options():
    b = Board2("tung")
    opts = [("crystals", "Crystal bars", "Tungsten grown as crystal bars, white-hot at the tips. Reads as a step up from the hex billet: same prism, now three and pointed."),
            ("octagon", "Filament billet", "A heavy octagonal billet with a glowing coil set into it, after the lamp filament tungsten is known for."),
            ("anvil", "Anvil", "The heaviest workshop object. Strongest silhouette at small size, but it leaves the metal-sample idea behind.")]
    cols = []
    for kind, title, note in opts:
        seq = "".join(f'<div style="display: flex; flex-direction: column; align-items: center; gap: 4px">{b.badge(i, 92, tung=kind)}'
                      f'<div style="font-size: 12px; color: #A39A8E">{TIERS[i][1]}</div></div>' for i in (11, 12, 13))
        cols.append(f'<div style="display: flex; flex-direction: column; align-items: center; gap: 14px; padding: 24px 18px; background: #1A1918; border-radius: 18px">'
                    f'<div style="font-family: \'Barlow Condensed\', sans-serif; font-weight: 800; font-size: 26px">{title}</div>'
                    f'{b.badge(12, 220, tung=kind)}'
                    f'<p style="margin: 0; font-size: 14px; line-height: 1.45; color: #CFC6BA; text-align: center">{note}</p>'
                    f'{label("In sequence")}<div style="display: flex; gap: 6px; align-items: flex-end">{seq}</div>'
                    f'<div style="display: flex; gap: 14px; align-items: center; padding: 8px 12px; background: #FFFFFF; border-radius: 12px">'
                    f'{b.badge(11, 44, tung=kind)}{b.badge(12, 44, tung=kind)}{b.badge(13, 44, tung=kind)}</div></div>')
    inner = (b.defs() + head("Tungsten options", "The triangle insert is gone. Three replacements, each shown large, between osmium and carbide, and at list size.")
             + f'<div style="display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 16px">{"".join(cols)}</div>')
    return page("Tungsten options", 1240, 800, inner, b.name)


def closeups():
    b = Board2("close")
    cells = "".join(f'<div style="display: flex; flex-direction: column; align-items: center; gap: 8px; padding: 30px 10px 22px; background: #1A1918; border-radius: 18px">'
                    f'{b.badge(i, 300)}{caption(i)}</div>' for i in range(9, 15))
    inner = (b.defs() + head("Top six, close up", "Titanium to neutronium at reward-sheet size, to judge the textures and the glow. Glow breathes faster the higher you go.")
             + f'<div style="display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 16px">{cells}</div>')
    return page("Top six, close up", 1240, 870, inner, b.name)


if __name__ == "__main__":
    for name, html in (("Ladder", ladder()), ("Tungsten", tungsten_options()), ("Closeups", closeups())):
        p = os.path.join(ROOT, f"{name}.dc.html")
        open(p, "w").write(html)
        print(name, os.path.getsize(p))
