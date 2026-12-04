"""Round five: gold, Inconel and Damascus as set pieces."""
import math, os, random
import gen2, gen4
from gen import TIERS, ROOT, poly
from gen2 import Board2, head, label
from gen4 import svg, stamp

GOLD, INC, DAM = 6, 7, 8


def glint(x, y, s, delay, colour="#FFF7DF"):
    return (f'<path class="tw" style="animation-delay:{delay}s" d="M{x},{y-s} Q{x},{y} {x+s},{y} Q{x},{y} {x},{y+s} '
            f'Q{x},{y} {x-s},{y} Q{x},{y} {x},{y-s} Z" fill="{colour}"/>')


def bar(x0, x1, y_top, y_bot, depth, inset, grad_front, grad_top):
    """A bullion bar seen from the front and a little above."""
    front = [(x0, y_bot), (x1, y_bot), (x1 - inset, y_top), (x0 + inset, y_top)]
    top = [(x0 + inset, y_top), (x1 - inset, y_top), (x1 - inset * 2, y_top - depth), (x0 + inset * 2, y_top - depth)]
    return (f'<polygon points="{poly(top)}" fill="url(#{grad_top})"/>'
            f'<polygon points="{poly(front)}" fill="url(#{grad_front})"/>'
            f'<polygon points="{poly(front)}" fill="none" stroke="#5A3A08" stroke-opacity=".45" stroke-width=".7"/>'
            f'<polygon points="{poly(top)}" fill="none" stroke="#FFF2C4" stroke-opacity=".6" stroke-width=".6"/>')


def gold(b, width):
    u, n, large = b.uid(), b.name, width >= 60
    lvl = TIERS[GOLD][2]
    parts = [f'<defs><linearGradient id="{u}f" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#FFE9A0"/><stop offset=".45" stop-color="#E7B53C"/><stop offset="1" stop-color="#9A6A12"/></linearGradient>'
             f'<linearGradient id="{u}t" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="#FFF4C8"/><stop offset=".5" stop-color="#F6D266"/><stop offset="1" stop-color="#E2AE38"/></linearGradient>'
             f'<linearGradient id="{u}b" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#E9C45C"/><stop offset="1" stop-color="#8A5E10"/></linearGradient>'
             f'<clipPath id="{u}c"><polygon points="{poly([(2,68),(98,68),(90,30),(10,30)])}"/></clipPath></defs>']
    parts.append(f'<ellipse cx="50" cy="66" rx="46" ry="6" fill="#000" opacity=".35" filter="url(#{n}soft)"/>')
    # two bars behind, stacked back and up
    parts.append(bar(6, 52, 18, 30, 7, 4, f"{u}b", f"{u}t"))
    parts.append(bar(48, 94, 18, 30, 7, 4, f"{u}b", f"{u}t"))
    parts.append(bar(2, 98, 30, 68, 10, 8, f"{u}f", f"{u}t"))
    panel = [(20, 36), (80, 36), (82, 62), (18, 62)]
    parts.append(f'<polygon points="{poly(panel)}" fill="none" stroke="#7A5208" stroke-opacity=".5" stroke-width="1"/>'
                 f'<polygon points="{poly([(x+.7, y+.9) for x, y in panel])}" fill="none" stroke="#FFF2C4" stroke-opacity=".5" stroke-width=".8"/>')
    parts.append(f'<g clip-path="url(#{u}c)"><polygon points="8,20 22,20 6,80 -8,80" fill="#fff" opacity=".35"/>'
                 + (f'<polygon class="sw" points="20,-20 32,-20 6,90 -6,90" fill="#fff" opacity=".6"/>' if large else '') + '</g>')
    parts.append(stamp(50, 46, 8, "Au", "#5A3A08", "#FFF2C4", .7))
    parts.append(stamp(50, 60, 17, lvl, "#4A2E04", "#FFF2C4", .8))
    if large:
        parts.append(glint(92, 30, 7, -0.4) + glint(10, 18, 5, -2.1))
    return svg(width, f"Level {lvl}, Gold", "".join(parts))


def inconel(b, width):
    u, n, large = b.uid(), b.name, width >= 60
    lvl = TIERS[INC][2]
    cx, cy, R, r = 50, 35, 35, 17
    blades = []
    count = 20
    for k in range(count):
        a0 = k / count * 2 * math.pi
        a1 = a0 + 2 * math.pi / count * .62
        sweep = .32
        pts = [(cx + math.cos(a0) * r, cy + math.sin(a0) * r),
               (cx + math.cos(a0 + sweep) * R, cy + math.sin(a0 + sweep) * R),
               (cx + math.cos(a1 + sweep) * R, cy + math.sin(a1 + sweep) * R),
               (cx + math.cos(a1) * r, cy + math.sin(a1) * r)]
        light = math.cos(a0 + 2.4)
        blades.append(f'<polygon points="{poly(pts)}" fill="url(#{u}bl)"/>'
                      f'<polygon points="{poly(pts)}" fill="{"#fff" if light > 0 else "#000"}" opacity="{abs(light)*.25:.2f}"/>'
                      f'<line x1="{pts[0][0]:.1f}" y1="{pts[0][1]:.1f}" x2="{pts[1][0]:.1f}" y2="{pts[1][1]:.1f}" stroke="#fff" stroke-opacity=".55" stroke-width=".6"/>')
    parts = [f'<defs><radialGradient id="{u}bl" gradientUnits="userSpaceOnUse" cx="{cx}" cy="{cy}" r="{R}">'
             f'<stop offset=".45" stop-color="#C9C7BC"/><stop offset=".7" stop-color="#D9B86A"/><stop offset=".84" stop-color="#9A5A8C"/><stop offset="1" stop-color="#4A6AC8"/></radialGradient>'
             f'<radialGradient id="{u}hub" cx=".4" cy=".35" r=".7"><stop offset="0" stop-color="#8C8A80"/><stop offset="1" stop-color="#2E2D29"/></radialGradient></defs>']
    parts.append(f'<circle cx="{cx}" cy="{cy}" r="{R+3}" fill="#1E1D1A"/>')
    spin = f'<g class="spin" style="transform-origin:{cx}px {cy}px;animation-duration:7s">{"".join(blades)}</g>' if large else "".join(blades)
    parts.append(spin)
    parts.append(f'<circle cx="{cx}" cy="{cy}" r="{R+3}" fill="none" stroke="#A8A699" stroke-width="3"/>'
                 f'<circle cx="{cx}" cy="{cy}" r="{R+3}" fill="none" stroke="#fff" stroke-opacity=".35" stroke-width=".8" stroke-dasharray="40 200" transform="rotate(200 {cx} {cy})"/>'
                 f'<circle cx="{cx}" cy="{cy}" r="{r+1}" fill="url(#{u}hub)" stroke="#C9C7BC" stroke-width="1.4"/>')
    for k in range(8):
        a = k / 8 * 2 * math.pi
        parts.append(f'<circle cx="{cx+math.cos(a)*(r-3):.1f}" cy="{cy+math.sin(a)*(r-3):.1f}" r=".9" fill="#C9C7BC" opacity=".7"/>')
    parts.append(stamp(cx, cy - 5, 7, "Ni", "#fff", "#000", .95))
    parts.append(stamp(cx, cy + 9, 15, lvl, "#fff", "#000", .95))
    if large:
        parts.append(glint(cx + 26, cy - 26, 6, -1.3))
    return svg(width, f"Level {lvl}, Inconel", "".join(parts))


def damascus(b, width):
    """A Damascus blade, level and on its own: the water pattern runs the full length,
    a bright bevel along the edge, Fe and the level etched upright over the broad heel."""
    u, n, large = b.uid(), b.name, width >= 60
    lvl = TIERS[DAM][2]
    blade = "M16,12 L82,12 C96,12 106,17 113,25 C100,46 72,60 34,62 L20,62 Q16,62 16,58 Z"
    edge = "M113,25 C100,46 72,60 34,62 L20,62 Q16,62 16,58 L16,56 L34,56 C68,54 95,42 108.5,27 Z"
    bands = ""
    for k in range(17):
        y0 = 6 + k * 3.4
        d = "M8," + f"{y0:.1f}" + "".join(f" L{x:.1f},{y0 + math.sin(x / 112 * math.pi * 3.2 + k * .6) * 4.2 + math.sin(x / 112 * math.pi * 8 + k * 1.7) * 1.0:.1f}" for x in range(8, 120, 3))
        light = k % 2 == 0
        bands += f'<path d="{d}" fill="none" stroke="{"#E4E8EC" if light else "#0F1114"}" stroke-opacity="{.5 if light else .6}" stroke-width="1.7"/>'
    parts = [f'<defs><clipPath id="{u}c"><path d="{blade}"/></clipPath>'
             f'<linearGradient id="{u}f" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#8A9097"/><stop offset=".7" stop-color="#4A4F56"/><stop offset="1" stop-color="#34383E"/></linearGradient>'
             f'<radialGradient id="{u}e" cx=".5" cy=".5" r=".5"><stop offset="0" stop-color="#0C0E11" stop-opacity=".7"/><stop offset=".6" stop-color="#0C0E11" stop-opacity=".42"/><stop offset="1" stop-color="#0C0E11" stop-opacity="0"/></radialGradient></defs>']
    parts.append(f'<path d="{blade}" fill="url(#{u}f)"/>')
    parts.append(f'<g clip-path="url(#{u}c)">{bands}'
                 f'<path d="{edge}" fill="#EEF1F4" opacity=".8"/>'
                 f'<path d="M16,56 L34,56 C68,54 95,42 108.5,27" fill="none" stroke="#2A2E34" stroke-opacity=".5" stroke-width=".8"/>'
                 + (f'<polygon class="sw" points="24,-10 34,-10 18,80 8,80" fill="#fff" opacity=".5"/>' if large else '') + '</g>')
    parts.append(f'<path d="{blade}" fill="none" stroke="#0E1013" stroke-opacity=".75" stroke-width="{max(.7, 100/width):.2f}"/>'
                 f'<path d="M17,12.8 L82,12.8 C96,12.8 105,17.5 111.5,24.5" fill="none" stroke="#fff" stroke-opacity=".7" stroke-width=".9"/>')
    # the etch, centred on the broad part of the blade, then the lettering upright
    ex, ey = 62, 31
    parts.append(f'<ellipse cx="{ex}" cy="{ey}" rx="24" ry="19" fill="url(#{u}e)"/>')
    parts.append(stamp(ex, 25, 9, "Fe", "#fff", "#000", .9))
    parts.append(stamp(ex, 47, 20, lvl, "#fff", "#000", .95))
    if large:
        parts.append(glint(110, 25, 6, -2.6))
    return svg(width, f"Level {lvl}, Damascus", "".join(parts))


SET = {GOLD: gold, INC: inconel, DAM: damascus, **gen4.SET}
NOTES = {
    GOLD: ("Bullion stack", "Three bars of investment gold stamped Au. The first rank with a shine that moves: a highlight runs across the bars and glints flash at the corners."),
    INC: ("Turbine", "Inconel is the superalloy inside jet engines and rocket nozzles. A turbine disc that slowly spins, its blade tips heat-tinted straw, violet and blue from running hot."),
    DAM: ("Damascus blade", "Folded steel is famous for its blades, so here is one: a blade on its own, the water pattern running its full length, Fe and the level etched into the steel."),
}


def any_badge(b, i, width):
    return SET[i](b, width) if i in SET else b.badge(i, width)


def board():
    b = Board2("prec")
    cards = []
    for i in (GOLD, INC, DAM):
        title, note = NOTES[i]
        cards.append(
            f'<div style="display: flex; flex-direction: column; align-items: center; gap: 10px; padding: 22px 16px; background: #1A1918; border-radius: 18px">'
            f'{label(TIERS[i][1] + " · level " + str(TIERS[i][2]))}'
            f'<div style="font-family: \'Barlow Condensed\', sans-serif; font-weight: 800; font-size: 28px">{title}</div>'
            f'{SET[i](b, 250)}'
            f'<p style="margin: 0; font-size: 14px; line-height: 1.45; color: #CFC6BA; text-align: center">{note}</p>'
            f'<div style="display: flex; gap: 10px; align-items: center"><div style="display: flex; padding: 6px 10px; background: #24221F; border-radius: 10px">{SET[i](b, 44)}</div>'
            f'<div style="display: flex; padding: 6px 10px; background: #FFFFFF; border-radius: 10px">{SET[i](b, 44)}</div></div></div>')
    seq = "".join(f'<div style="display: flex; flex-direction: column; align-items: center; gap: 6px">{any_badge(b, i, 104)}'
                  f'<div style="font-size: 13px; font-weight: 700">{TIERS[i][1]}</div></div>' for i in range(5, 15))
    small = "".join(any_badge(b, i, 44) for i in range(5, 15))
    inner = (b.defs() + head("Precious set pieces",
             "Working back down the ladder. Gold, Inconel and Damascus become objects too: quieter than the refractory three, louder than the plain ingots below them.")
             + f'<div style="display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 14px">{"".join(cards)}</div>'
             + f'<div style="display: flex; flex-direction: column; gap: 10px; padding: 18px 20px; background: #1A1918; border-radius: 18px">'
             + label("Bronze to neutronium")
             + f'<div style="display: flex; justify-content: space-between; align-items: flex-end">{seq}</div>'
             + f'<div style="display: flex; justify-content: space-around; align-items: center; padding: 8px 14px; background: #FFFFFF; border-radius: 12px">{small}</div></div>')
    return gen2.page("Precious set pieces", 1240, 960, inner, b.name)


if __name__ == "__main__":
    for name, html in (("SetPieces", gen4.board()), ("Precious", board())):
        p = os.path.join(ROOT, f"{name}.dc.html")
        open(p, "w").write(html)
        print(name, os.path.getsize(p))
