"""Round four: titanium, iridium and osmium as set pieces."""
import math, os, random
import gen2
from gen import TIERS, ROOT, poly
from gen2 import Board2, head, label, caption

gen2.HELMET = gen2.HELMET.replace(
    "@media (prefers-reduced-motion:reduce){.br,.sp,.spin,.hz,.tw,.fl{animation:none}.sp,.tw{opacity:0}}",
    "@keyframes sw{0%{transform:translateX(-90px)}55%,100%{transform:translateX(120px)}}.sw{animation:sw 3.4s ease-in-out infinite}\n"
    "@keyframes rip{0%{transform:scale(.15);opacity:.9}100%{transform:scale(1);opacity:0}}.rip{transform-box:fill-box;transform-origin:center;animation:rip 2.8s ease-out infinite}\n"
    "@keyframes em{0%{transform:translate(0,0);opacity:0}10%{opacity:1}100%{transform:translate(var(--dx),var(--dy));opacity:0}}.em{animation:em 1.4s linear infinite}\n"
    "@media (prefers-reduced-motion:reduce){.br,.sp,.spin,.hz,.tw,.fl,.sw,.rip,.em{animation:none}.sp,.tw,.em,.sw,.rip{opacity:0}}")

TI, IR, OS = 9, 10, 11


def svg(width, label_, body):
    view, ratio = gen2.VIEW
    return (f'<svg width="{width}" height="{width*ratio:.0f}" viewBox="{view}" style="overflow:visible" role="img" aria-label="{label_}">{body}</svg>')


def stamp(x, y, size, text, fill, shadow, op=.9, transform=""):
    t = f' transform="{transform}"' if transform else ""
    return (f'<text x="{x}" y="{y+1.1:.1f}" text-anchor="middle" font-size="{size}" font-family="Barlow Condensed" font-weight="800" fill="{shadow}" fill-opacity=".4"{t}>{text}</text>'
            f'<text x="{x}" y="{y}" text-anchor="middle" font-size="{size}" font-family="Barlow Condensed" font-weight="800" fill="{fill}" fill-opacity="{op}"{t}>{text}</text>')


ROYAL = dict(facets=["#1E3A9E", "#33289A", "#6A3FC4", "#5FB4F7", "#8FDCFF", "#2F6BE8"],
             table=("#9EDCFF", "#3A78EE", "#1A2C8C"), glow="5B8CFF", side="#141E4A")
HEAT = dict(facets=["#2D5BD8", "#6E3FC0", "#B0527E", "#E0B45A", "#F0D488", "#3F8EE8"],
            table=("#F0CF78", "#9A4FC2", "#2E5BD8"), glow="8C7CFF", side="#2A1E4A")


def titanium(b, width, pal=HEAT):
    u, n, large = b.uid(), b.name, width >= 60
    lvl = TIERS[TI][2]
    cx, cy = 50, 35

    def hexp(r):
        return [(cx + r * math.cos(math.radians(a)), cy + r * math.sin(math.radians(a)) * .92) for a in range(0, 360, 60)]
    outer, inner = hexp(37), hexp(21)
    parts = [f'<defs><clipPath id="{u}o"><polygon points="{poly(outer)}"/></clipPath>'
             f'<linearGradient id="{u}t" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="{pal["table"][0]}"/>'
             f'<stop offset=".5" stop-color="{pal["table"][1]}"/><stop offset="1" stop-color="{pal["table"][2]}"/></linearGradient></defs>']
    glow = f'<g fill="#{pal["glow"]}" opacity=".55" filter="url(#{n}blur)"><polygon points="{poly(outer)}"/></g>'
    parts.append(f'<g class="br" style="animation-duration:3.4s">{glow}</g>' if large else glow)
    parts.append(f'<polygon points="{poly([(x+4, y+6) for x, y in outer])}" fill="{pal["side"]}"/>')
    for k in range(6):
        a, c = outer[k], outer[(k + 1) % 6]
        d, e = inner[(k + 1) % 6], inner[k]
        m = 30 + 60 * k
        light = math.cos(math.radians(m + 135))
        shade = (f'<polygon points="{poly([a,c,d,e])}" fill="#fff" opacity="{max(0, light)*.45:.2f}"/>' if light > 0 else
                 f'<polygon points="{poly([a,c,d,e])}" fill="#000" opacity="{-light*.3:.2f}"/>')
        parts.append(f'<polygon points="{poly([a,c,d,e])}" fill="{pal["facets"][k]}"/>{shade}')
        parts.append(f'<line x1="{a[0]:.1f}" y1="{a[1]:.1f}" x2="{e[0]:.1f}" y2="{e[1]:.1f}" stroke="#fff" stroke-opacity=".35" stroke-width=".6"/>')
    parts.append(f'<polygon points="{poly(inner)}" fill="url(#{u}t)"/>')
    brush = "".join(f'<line x1="{x}" y1="-5" x2="{x+40}" y2="75" stroke="#fff" stroke-opacity=".07" stroke-width=".6"/>' for x in range(-40, 100, 2))
    parts.append(f'<g clip-path="url(#{u}o)">{brush}'
                 f'<polygon points="-10,-10 20,-10 -10,40" fill="#fff" opacity=".28"/>'
                 + (f'<polygon class="sw" points="20,-20 34,-20 6,90 -8,90" fill="#fff" opacity=".55"/>' if large else '') + '</g>')
    parts.append(f'<polygon points="{poly(inner)}" fill="none" stroke="#fff" stroke-opacity=".55" stroke-width=".8"/>'
                 f'<polygon points="{poly(outer)}" fill="none" stroke="#0B1238" stroke-opacity=".6" stroke-width="{max(.6, 90/width):.2f}"/>')
    parts.append(stamp(50, 47, 22, lvl, "#fff", "#0B1238", .95))
    if large:
        parts.append(stamp(50, 27.5, 8, "Ti", "#fff", "#0B1238", .85))
        ox, oy = outer[4]
        parts.append(f'<path class="tw" d="M{ox},{oy-8} Q{ox},{oy} {ox+8},{oy} Q{ox},{oy} {ox},{oy+8} Q{ox},{oy} {ox-8},{oy} Q{ox},{oy} {ox},{oy-8} Z" fill="#E6F4FF"/>')
    return svg(width, f"Level {lvl}, Titanium", "".join(parts))


def iridium(b, width):
    u, n, large = b.uid(), b.name, width >= 60
    lvl = TIERS[IR][2]
    rnd = random.Random(11)
    cx, cy = 36, 46
    ang = math.radians(-35)
    tip = (cx + math.cos(ang) * 92, cy + math.sin(ang) * 92)
    perp = ang + math.pi / 2
    p1 = (cx + math.cos(perp) * 22, cy + math.sin(perp) * 22)
    p2 = (cx - math.cos(perp) * 22, cy - math.sin(perp) * 22)
    q1 = (cx + math.cos(ang) * 40 + math.cos(perp) * 12, cy + math.sin(ang) * 40 + math.sin(perp) * 12)
    q2 = (cx + math.cos(ang) * 40 - math.cos(perp) * 12, cy + math.sin(ang) * 40 - math.sin(perp) * 12)
    trail = f"M{p1[0]:.1f},{p1[1]:.1f} Q{q1[0]:.1f},{q1[1]:.1f} {tip[0]:.1f},{tip[1]:.1f} Q{q2[0]:.1f},{q2[1]:.1f} {p2[0]:.1f},{p2[1]:.1f} Z"
    core_tip = (cx + math.cos(ang) * 60, cy + math.sin(ang) * 60)
    c1 = (cx + math.cos(perp) * 11, cy + math.sin(perp) * 11)
    c2 = (cx - math.cos(perp) * 11, cy - math.sin(perp) * 11)
    core = f"M{c1[0]:.1f},{c1[1]:.1f} Q{cx+math.cos(ang)*26+math.cos(perp)*5:.1f},{cy+math.sin(ang)*26+math.sin(perp)*5:.1f} {core_tip[0]:.1f},{core_tip[1]:.1f} Q{cx+math.cos(ang)*26-math.cos(perp)*5:.1f},{cy+math.sin(ang)*26-math.sin(perp)*5:.1f} {c2[0]:.1f},{c2[1]:.1f} Z"
    rock = []
    for k in range(11):
        a = k / 11 * 2 * math.pi
        r = rnd.uniform(21, 27)
        rock.append((cx + math.cos(a) * r, cy + math.sin(a) * r * .88))
    parts = [f'<defs><linearGradient id="{u}g" gradientUnits="userSpaceOnUse" x1="{cx}" y1="{cy}" x2="{tip[0]:.1f}" y2="{tip[1]:.1f}">'
             f'<stop offset="0" stop-color="#FFF6DA"/><stop offset=".15" stop-color="#FFC24A"/><stop offset=".42" stop-color="#FF6A1F" stop-opacity=".8"/>'
             f'<stop offset=".75" stop-color="#B0281A" stop-opacity=".35"/><stop offset="1" stop-color="#B0281A" stop-opacity="0"/></linearGradient>'
             f'<linearGradient id="{u}r" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#F4F1E8"/><stop offset=".55" stop-color="#B7B3A6"/><stop offset="1" stop-color="#6E6A60"/></linearGradient>'
             f'<radialGradient id="{u}h" gradientUnits="userSpaceOnUse" cx="{cx-16}" cy="{cy+14}" r="30"><stop offset="0" stop-color="#FFE7A8" stop-opacity=".95"/><stop offset=".5" stop-color="#FF8A2E" stop-opacity=".55"/><stop offset="1" stop-color="#FF8A2E" stop-opacity="0"/></radialGradient>'
             f'<clipPath id="{u}c"><polygon points="{poly(rock)}"/></clipPath></defs>']
    trail_glow = f'<path d="{trail}" fill="#FF7A2A" opacity=".75" filter="url(#{n}blurL)"/>'
    parts.append(f'<g class="fl">{trail_glow}</g>' if large else trail_glow)
    parts.append(f'<path d="{trail}" fill="url(#{u}g)"/><path d="{core}" fill="#FFF4D6" opacity=".85"/>')
    parts.append(f'<polygon points="{poly(rock)}" fill="#FF9A3C" opacity=".8" filter="url(#{n}blur)"/>')
    parts.append(f'<polygon points="{poly(rock)}" fill="url(#{u}r)"/>')
    hub = (cx - 4, cy - 5)
    facets = ""
    for k in range(11):
        o = [.3, .05, .18, .0, .24, .1, .02, .2, .08, .28, .12][k]
        col = "#fff" if k % 3 else "#000"
        facets += f'<polygon points="{poly([hub, rock[k], rock[(k+1)%11]])}" fill="{col}" opacity="{o if col == "#fff" else o*.6:.2f}"/>'
    parts.append(f'<g clip-path="url(#{u}c)">{facets}<rect x="-20" y="-20" width="140" height="120" fill="url(#{u}h)"/></g>')
    parts.append(f'<polygon points="{poly(rock)}" fill="none" stroke="#3A2A1A" stroke-opacity=".5" stroke-width="{max(.6, 90/width):.2f}"/>')
    if large:
        for k in range(9):
            t = rnd.uniform(.9, 1.6)
            d = rnd.uniform(26, 54)
            sx, sy = cx + rnd.uniform(10, 22), cy + rnd.uniform(-20, -8)
            parts.append(f'<circle class="em" style="--dx:{math.cos(ang)*d:.1f}px;--dy:{math.sin(ang)*d:.1f}px;animation-duration:{t:.2f}s;animation-delay:{-rnd.uniform(0,t):.2f}s" '
                         f'cx="{sx:.1f}" cy="{sy:.1f}" r="{rnd.uniform(.8,1.8):.1f}" fill="#FFD27A"/>')
    parts.append(stamp(cx, cy + 10, 22, lvl, "#1C1A16", "#fff", .85))
    parts.append(stamp(cx, cy - 10, 9, "Ir", "#1C1A16", "#fff", .9))
    return svg(width, f"Level {lvl}, Iridium", "".join(parts))


def osmium(b, width):
    u, n, large = b.uid(), b.name, width >= 60
    lvl = TIERS[OS][2]
    cx = 50
    rings = []
    for j in range(7):
        rx = 10 + j * 6
        ry = rx * .3
        cy = 66 - j * 1.8
        rings.append((rx, ry, cy))
    grid = ""
    for j, (rx, ry, cy) in enumerate(rings):
        grid += f'<ellipse cx="{cx}" cy="{cy:.1f}" rx="{rx}" ry="{ry:.1f}" fill="none" stroke="#A8C4FF" stroke-opacity="{.75 - j*.09:.2f}" stroke-width=".9"/>'
    for k in range(16):
        a = k / 16 * 2 * math.pi
        pts = [(cx + math.cos(a) * rx, cy + math.sin(a) * ry) for rx, ry, cy in rings]
        grid += f'<polyline points="{poly(pts)}" fill="none" stroke="#A8C4FF" stroke-opacity=".35" stroke-width=".7"/>'
    top = [(50, -4), (77, 10), (50, 24), (23, 10)]
    left = [(23, 10), (50, 24), (50, 58), (23, 44)]
    right = [(50, 24), (77, 10), (77, 44), (50, 58)]
    parts = [f'<defs><linearGradient id="{u}l" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#B4C8DE"/><stop offset="1" stop-color="#6A84A3"/></linearGradient>'
             f'<linearGradient id="{u}r" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#5E7898"/><stop offset="1" stop-color="#34465F"/></linearGradient>'
             f'<linearGradient id="{u}t" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#F4F9FF"/><stop offset="1" stop-color="#B9CCE2"/></linearGradient>'
             f'<clipPath id="{u}c"><polygon points="{poly(top + [(77,44),(50,58),(23,44)])}"/></clipPath></defs>']
    parts.append(f'<ellipse class="fx" cx="50" cy="62" rx="34" ry="10" fill="#7FA6FF" opacity=".55" filter="url(#{n}blur)"/>')
    parts.append(f'<g class="fx">{grid}</g>')
    if large:
        parts.append(f'<ellipse class="rip" cx="50" cy="58" rx="46" ry="14" fill="none" stroke="#CFE0FF" stroke-width="1.4"/>')
        parts.append(f'<ellipse class="rip" style="animation-delay:-1.4s" cx="50" cy="58" rx="46" ry="14" fill="none" stroke="#CFE0FF" stroke-width="1.4"/>')
    glow = f'<g fill="#9DB8FF" opacity=".6" filter="url(#{n}blur)"><polygon points="{poly(top + [(77,44),(50,58),(23,44)])}"/></g>'
    parts.append(f'<g class="br" style="animation-duration:2.6s">{glow}</g>' if large else glow)
    parts.append(f'<polygon points="{poly(left)}" fill="url(#{u}l)"/><polygon points="{poly(right)}" fill="url(#{u}r)"/><polygon points="{poly(top)}" fill="url(#{u}t)"/>')
    rnd = random.Random(4)
    grain = "".join(f'<polygon points="{poly([(x,y),(x+3,y+1.6),(x,y+3.2),(x-3,y+1.6)])}" fill="#fff" opacity="{rnd.uniform(.05,.3):.2f}"/>'
                    for x, y in ((rnd.uniform(24, 76), rnd.uniform(-2, 56)) for _ in range(40)))
    parts.append(f'<g clip-path="url(#{u}c)">{grain}<polygon points="23,30 34,14 40,17 23,40" fill="#fff" opacity=".3"/></g>')
    parts.append(f'<polyline points="{poly([(23,10),(50,-4),(77,10)])}" fill="none" stroke="#fff" stroke-opacity=".9" stroke-width="1"/>'
                 f'<polyline points="{poly([(23,10),(50,24),(77,10)])}" fill="none" stroke="#fff" stroke-opacity=".7" stroke-width=".9"/>'
                 f'<line x1="50" y1="24" x2="50" y2="58" stroke="#fff" stroke-opacity=".5" stroke-width=".8"/>'
                 f'<polygon points="{poly([(50,-4),(77,10),(77,44),(50,58),(23,44),(23,10)])}" fill="none" stroke="#1A2638" stroke-opacity=".55" stroke-width="{max(.6, 90/width):.2f}"/>')
    # Faces run from y 17 to 51 at their middles, so both centre on y 34: the symbol on the
    # left face (read first), the level on the right.
    k = 14 / 27
    parts.append(stamp(36.5, 34 + 12 * .35 - k * 36.5, 12, "Os", "#16202E", "#E8F0FA", .8, transform=f"matrix(1 {k:.3f} 0 1 0 0)"))
    parts.append(stamp(63.5, 34 + 20 * .35 + k * 63.5, 20, lvl, "#fff", "#1A2638", .92, transform=f"matrix(1 {-k:.3f} 0 1 0 0)"))
    if large:
        rs = random.Random(9)
        for i in range(5):
            t = rs.uniform(1.2, 2)
            parts.append(f'<circle class="sp" style="--dx:{rs.uniform(-30,30):.1f}px;--dy:{rs.uniform(-30,-12):.1f}px;animation-duration:{t:.2f}s;animation-delay:{-rs.uniform(0,t):.2f}s" '
                         f'cx="{rs.uniform(30,70):.1f}" cy="{rs.uniform(0,20):.1f}" r="1.2" fill="#D6E4FF"/>')
    return svg(width, f"Level {lvl}, Osmium", "".join(parts))


SET = {TI: titanium, IR: iridium, OS: osmium}
NOTES = {
    TI: ("Anodised jewel", "Cut like a gem: six bevelled facets around a brushed table, heat-tinted gold, rose and violet running into blue, with a highlight that sweeps across every few seconds."),
    IR: ("Meteorite", "Iridium is rare in Earth's crust but common in asteroids: a thin layer of it in the rocks is how the impact that ended the dinosaurs was found. A chunk of it burning in, trailing fire."),
    OS: ("The densest cube", "Osmium is the densest metal there is. A small cube so heavy it sinks into the grid beneath it, sending out ripples. Neutronium takes the idea all the way."),
}


def any_badge(b, i, width):
    return SET[i](b, width) if i in SET else b.badge(i, width)


def board():
    b = Board2("set")
    cards = []
    for i in (TI, IR, OS):
        title, note = NOTES[i]
        extra = ""
        if i == TI:
            extra = (f'<div style="display: flex; align-items: center; gap: 12px">{titanium(b, 96, ROYAL)}'
                     f'<div style="font-size: 13px; color: #A39A8E; max-width: 150px">The royal-blue colourway, set aside.</div></div>')
        cards.append(
            f'<div style="display: flex; flex-direction: column; align-items: center; gap: 10px; padding: 22px 16px; background: #1A1918; border-radius: 18px">'
            f'{label(TIERS[i][1] + " · level " + str(TIERS[i][2]))}'
            f'<div style="font-family: \'Barlow Condensed\', sans-serif; font-weight: 800; font-size: 28px">{title}</div>'
            f'{SET[i](b, 250)}'
            f'<p style="margin: 0; font-size: 14px; line-height: 1.45; color: #CFC6BA; text-align: center">{note}</p>{extra}'
            f'<div style="display: flex; gap: 10px; align-items: center"><div style="display: flex; padding: 6px 10px; background: #24221F; border-radius: 10px">{SET[i](b, 44)}</div>'
            f'<div style="display: flex; padding: 6px 10px; background: #FFFFFF; border-radius: 10px">{SET[i](b, 44)}</div></div></div>')
    seq = "".join(f'<div style="display: flex; flex-direction: column; align-items: center; gap: 6px">{any_badge(b, i, 128)}'
                  f'<div style="font-size: 14px; font-weight: 700">{TIERS[i][1]}</div></div>' for i in range(8, 15))
    small = "".join(any_badge(b, i, 44) for i in range(8, 15))
    inner = (b.defs() + head("Refractory set pieces",
             "Plainer shapes made these three feel like stock. Each one now shows off the thing its metal is famous for, and each is louder than the one before.")
             + f'<div style="display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 14px">{"".join(cards)}</div>'
             + f'<div style="display: flex; flex-direction: column; gap: 10px; padding: 18px 20px; background: #1A1918; border-radius: 18px">'
             + label("Damascus to neutronium")
             + f'<div style="display: flex; justify-content: space-between; align-items: flex-end">{seq}</div>'
             + f'<div style="display: flex; justify-content: space-around; align-items: center; padding: 8px 14px; background: #FFFFFF; border-radius: 12px">{small}</div></div>')
    return gen2.page("Refractory set pieces", 1240, 960, inner, b.name)


if __name__ == "__main__":
    p = os.path.join(ROOT, "SetPieces.dc.html")
    open(p, "w").write(board())
    print(os.path.getsize(p))
