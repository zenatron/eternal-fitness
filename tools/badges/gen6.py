"""Round six: the soft and common set pieces, a square frame, and fitting every badge to one circle."""
import json, math, os, random, re, sys
import gen2, gen4, gen5
from gen import TIERS, ROOT, poly
from gen2 import Board2, head, label
from gen4 import svg, stamp

# Every badge is drawn in the same square: 120 units, centred on (50, 35).
gen2.VIEW = ("-10 -25 120 120", 1.0)
CX, CY, SAFE_R = 50, 35, 52   # the circle every badge's body must sit inside

GA, BI, PB, MG, AL, BZ = 0, 1, 2, 3, 4, 5


def gallium(b, width):
    u = b.uid()
    lvl = TIERS[GA][2]
    drop = "M50,-4 C50,-4 82,30 82,46 C82,63 68,71 50,71 C32,71 18,63 18,46 C18,30 50,-4 50,-4 Z"
    parts = [f'<defs><linearGradient id="{u}g" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#F4F7F9"/><stop offset=".42" stop-color="#C9D1D6"/>'
             f'<stop offset=".5" stop-color="#4C545A"/><stop offset=".62" stop-color="#8C979E"/><stop offset="1" stop-color="#E2E7EA"/></linearGradient>'
             f'<linearGradient id="{u}p" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#9AA3A9"/><stop offset="1" stop-color="#E6EBEE"/></linearGradient></defs>']
    parts.append(f'<ellipse cx="50" cy="71" rx="44" ry="7" fill="url(#{u}p)"/><ellipse cx="50" cy="71" rx="44" ry="7" fill="none" stroke="#5A6268" stroke-opacity=".4" stroke-width=".6"/>')
    parts.append(f'<path d="{drop}" fill="url(#{u}g)"/>'
                 f'<ellipse cx="38" cy="22" rx="5" ry="12" fill="#fff" opacity=".75" transform="rotate(28 38 22)"/>'
                 f'<ellipse cx="66" cy="58" rx="6" ry="3" fill="#fff" opacity=".55"/>'
                 f'<path d="{drop}" fill="none" stroke="#3A4146" stroke-opacity=".45" stroke-width=".8"/>')
    parts.append(stamp(50, 24, 9, "Ga", "#141A1F", "#fff", .9))
    parts.append(stamp(50, 62, 22, lvl, "#141A1F", "#fff", .88))
    return svg(width, f"Level {lvl}, Gallium", "".join(parts))


def bismuth(b, width):
    u = b.uid()
    lvl = TIERS[BI][2]
    colours = [("#F2C25A", "#D98A3A"), ("#E0609E", "#9A3FB0"), ("#5C8CF0", "#3A55C8")]
    parts = [f'<defs>' + "".join(f'<linearGradient id="{u}c{k}" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="{a}"/><stop offset="1" stop-color="{c}"/></linearGradient>'
                                 for k, (a, c) in enumerate(colours)) + '</defs>']
    W, H, top, skirt, step = 48, 24, 16, 24, 6
    left = [(CX - W, top), (CX, top + H), (CX, top + H + skirt), (CX - W, top + skirt)]
    right = [(CX, top + H), (CX + W, top), (CX + W, top + skirt), (CX, top + H + skirt)]
    parts.append(f'<polygon points="{poly(left)}" fill="url(#{u}c0)"/>'
                 f'<polygon points="{poly(right)}" fill="url(#{u}c2)"/><polygon points="{poly(right)}" fill="#000" opacity=".3"/>')
    for k in range(3):
        w = W - k * 16
        y = top + k * step
        d = [(CX, y - w / 2), (CX + w, y), (CX, y + w / 2), (CX - w, y)]
        parts.append(f'<polygon points="{poly(d)}" fill="url(#{u}c{k})"/>')
        if k < 2:
            w2 = W - (k + 1) * 16
            l_rim, t_rim, r_rim = (CX - w2, y), (CX, y - w2 / 2), (CX + w2, y)
            l_flo, t_flo, r_flo = (CX - w2, y + step), (CX, y + step - w2 / 2), (CX + w2, y + step)
            parts.append(f'<polygon points="{poly([l_rim, t_rim, t_flo, l_flo])}" fill="#000" opacity=".3"/>'
                         f'<polygon points="{poly([t_rim, r_rim, r_flo, t_flo])}" fill="#000" opacity=".45"/>'
                         f'<polyline points="{poly([l_rim, t_rim, r_rim])}" fill="none" stroke="#fff" stroke-opacity=".6" stroke-width=".7"/>')
    parts.append(f'<polyline points="{poly([(CX-W,top),(CX,top+H),(CX+W,top)])}" fill="none" stroke="#fff" stroke-opacity=".6" stroke-width=".8"/>'
                 f'<polygon points="{poly([(CX-W,top),(CX,top-H),(CX+W,top),(CX+W,top+skirt),(CX,top+H+skirt),(CX-W,top+skirt)])}" fill="none" stroke="#2A1E3A" stroke-opacity=".5" stroke-width=".8"/>')
    # symbol on the left face, level on the right, each centred on its face (as on osmium)
    k = H / W
    mid = top + H / 2 + skirt / 2          # face middle at x = CX -+ W/2
    xl, xr = CX - W / 2, CX + W / 2
    parts.append(stamp(xl, mid + 13 * .35 - k * xl, 13, "Bi", "#3A2208", "#FFF2C4", .85, transform=f"matrix(1 {k} 0 1 0 0)"))
    parts.append(stamp(xr, mid + 20 * .35 + k * xr, 20, lvl, "#fff", "#1A1A3A", .95, transform=f"matrix(1 {-k} 0 1 0 0)"))
    return svg(width, f"Level {lvl}, Bismuth", "".join(parts))


def lead(b, width):
    u = b.uid()
    lvl = TIERS[PB][2]
    body = "M28,16 C28,9 72,9 72,16 L72,24 C72,42 58,58 50,74 C42,58 28,42 28,24 Z"
    rnd = random.Random(2)
    dents = "".join(f'<ellipse cx="{x:.1f}" cy="{y:.1f}" rx="{r:.1f}" ry="{r*.7:.1f}" fill="#000" opacity=".18"/>'
                    f'<path d="M{x-r:.1f},{y:.1f} A{r:.1f},{r*.7:.1f} 0 0 0 {x+r:.1f},{y:.1f}" fill="none" stroke="#fff" stroke-opacity=".3" stroke-width=".7"/>'
                    for x, y, r in ((rnd.uniform(34, 66), rnd.uniform(18, 46), rnd.uniform(2, 3.6)) for _ in range(6)))
    parts = [f'<defs><linearGradient id="{u}g" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="#4E5359"/><stop offset=".3" stop-color="#A7ADB3"/>'
             f'<stop offset=".55" stop-color="#7A8087"/><stop offset="1" stop-color="#3E4247"/></linearGradient><clipPath id="{u}c"><path d="{body}"/></clipPath></defs>']
    parts.append('<line x1="50" y1="-22" x2="50" y2="4" stroke="#C9B48A" stroke-width="1.4"/>'
                 '<rect x="44" y="2" width="12" height="8" rx="1.5" fill="#8C9298" stroke="#3E4247" stroke-opacity=".5" stroke-width=".6"/>')
    parts.append(f'<path d="{body}" fill="url(#{u}g)"/><g clip-path="url(#{u}c)">{dents}</g>'
                 f'<path d="{body}" fill="none" stroke="#2A2D31" stroke-opacity=".55" stroke-width=".8"/>')
    parts.append(stamp(50, 24, 8, "Pb", "#fff", "#000", .75))
    parts.append(stamp(50, 42, 18, lvl, "#fff", "#000", .92))
    return svg(width, f"Level {lvl}, Lead", "".join(parts))


def magnesium(b, width):
    u = b.uid()
    lvl = TIERS[MG][2]
    cx, cy, R, hub = 50, 35, 44, 19
    parts = [f'<defs><radialGradient id="{u}g" cx=".4" cy=".35" r=".7"><stop offset="0" stop-color="#F4F4EE"/><stop offset="1" stop-color="#A9A99E"/></radialGradient>'
             f'<clipPath id="{u}c"><circle cx="{cx}" cy="{cy}" r="{R}"/></clipPath></defs>']
    parts.append(f'<circle cx="{cx}" cy="{cy}" r="{R+1.5}" fill="#6E6E66"/><circle cx="{cx}" cy="{cy}" r="{R}" fill="url(#{u}g)"/>')
    for r in range(hub + 2, R, 2):
        parts.append(f'<circle cx="{cx}" cy="{cy}" r="{r}" fill="none" stroke="#7E7E74" stroke-opacity=".4" stroke-width=".6"/>')
    parts.append(f'<g clip-path="url(#{u}c)"><polygon points="14,-12 30,-12 36,82 20,82" fill="#fff" opacity=".28"/></g>')
    parts.append(f'<circle cx="{cx}" cy="{cy}" r="{hub}" fill="#3A3A35"/><circle cx="{cx}" cy="{cy}" r="{hub}" fill="none" stroke="#DADAD3" stroke-width="1.2"/>')
    parts.append(stamp(cx, cy - 6, 9, "Mg", "#E8E8E0", "#000", .85))
    parts.append(stamp(cx, cy + 11, 19, lvl, "#fff", "#000", .95))
    return svg(width, f"Level {lvl}, Magnesium", "".join(parts))


def aluminium(b, width):
    u = b.uid()
    lvl = TIERS[AL][2]
    parts = [f'<defs><linearGradient id="{u}g" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="#7E8286"/><stop offset=".22" stop-color="#E8ECEF"/>'
             f'<stop offset=".34" stop-color="#FFFFFF"/><stop offset=".6" stop-color="#B4B9BE"/><stop offset=".86" stop-color="#6C7075"/><stop offset="1" stop-color="#9AA0A5"/></linearGradient>'
             f'<linearGradient id="{u}l" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#F2F4F6"/><stop offset="1" stop-color="#9AA0A5"/></linearGradient></defs>']
    parts.append(f'<path d="M22,14 L78,14 L78,66 C78,72 66,75 50,75 C34,75 22,72 22,66 Z" fill="url(#{u}g)"/>'
                 f'<path d="M22,14 C22,8 30,2 30,2 L70,2 C70,2 78,8 78,14 Z" fill="url(#{u}g)"/>'
                 f'<ellipse cx="50" cy="2" rx="20" ry="5" fill="url(#{u}l)" stroke="#6C7075" stroke-opacity=".6" stroke-width=".7"/>'
                 f'<ellipse cx="50" cy="2" rx="16" ry="3.6" fill="none" stroke="#6C7075" stroke-opacity=".5" stroke-width=".6"/>'
                 f'<path d="M46,0 L58,0 C61,0 61,4 58,4 L46,4 C43,4 43,0 46,0 Z" fill="#C9CED2" stroke="#6C7075" stroke-opacity=".6" stroke-width=".5"/>')
    for y in (18, 21, 64, 67):
        parts.append(f'<path d="M22,{y} C34,{y+3} 66,{y+3} 78,{y}" fill="none" stroke="#5A5E62" stroke-opacity=".35" stroke-width=".7"/>')
    parts.append(f'<path d="M22,14 L78,14 L78,66 C78,72 66,75 50,75 C34,75 22,72 22,66 Z" fill="none" stroke="#4A4E52" stroke-opacity=".45" stroke-width=".8"/>')
    parts.append(stamp(50, 34, 9, "Al", "#2A2E32", "#fff", .7))
    parts.append(stamp(50, 56, 24, lvl, "#2A2E32", "#fff", .82))
    return svg(width, f"Level {lvl}, Aluminium", "".join(parts))


def bronze(b, width):
    u = b.uid()
    lvl = TIERS[BZ][2]
    bell = "M32,8 C32,-2 68,-2 68,8 C70,30 74,46 88,58 L92,66 L8,66 L12,58 C26,46 30,30 32,8 Z"
    rnd = random.Random(8)
    pat = "".join(f'<circle cx="{rnd.uniform(6,94):.1f}" cy="{66-abs(rnd.gauss(0,8)):.1f}" r="{rnd.uniform(.8,2.4):.1f}" fill="#4FB3A0" opacity="{rnd.uniform(.4,.85):.2f}"/>' for _ in range(30))
    parts = [f'<defs><linearGradient id="{u}g" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="#5A3A18"/><stop offset=".28" stop-color="#E0A65A"/>'
             f'<stop offset=".5" stop-color="#B07A3A"/><stop offset="1" stop-color="#4A2E12"/></linearGradient><clipPath id="{u}c"><path d="{bell}"/></clipPath></defs>']
    parts.append('<path d="M44,0 C44,-12 56,-12 56,0" fill="none" stroke="#8A5A26" stroke-width="4"/>')
    parts.append(f'<circle cx="50" cy="70" r="5" fill="#6E4A22"/>')
    parts.append(f'<path d="{bell}" fill="url(#{u}g)"/><g clip-path="url(#{u}c)">{pat}'
                 f'<rect x="0" y="56" width="100" height="3" fill="#3A2410" opacity=".35"/><rect x="0" y="22" width="100" height="1.6" fill="#3A2410" opacity=".3"/></g>'
                 f'<ellipse cx="50" cy="66" rx="42" ry="3.5" fill="#3A2410"/>'
                 f'<path d="{bell}" fill="none" stroke="#3A2410" stroke-opacity=".5" stroke-width=".8"/>')
    parts.append(stamp(50, 18, 7, "CuSn", "#3A2410", "#F2C98A", .75))
    parts.append(stamp(50, 46, 20, lvl, "#2E1C0A", "#F2C98A", .82))
    return svg(width, f"Level {lvl}, Bronze", "".join(parts))


SET = {GA: gallium, BI: bismuth, PB: lead, MG: magnesium, AL: aluminium, BZ: bronze, **gen5.SET}
FIT_PATH = os.path.join(os.path.dirname(__file__), "fit.json")
FIT = json.load(open(FIT_PATH)) if os.path.exists(FIT_PATH) else {}


def raw_badge(b, i, width):
    return SET[i](b, width) if i in SET else b.badge(i, width)


NUM_SIZE, SYM_SIZE = 20, 10   # every badge's level and symbol, in frame units after fitting


def even_type(body, i, scale):
    """Set every badge's number and symbol to one size on screen, whatever its fit scale.
    Baselines move with the size so each stamp keeps its visual centre."""
    lvl = str(TIERS[i][2])

    def fix(m):
        tag, text = m.group(1), m.group(2)
        old = float(re.search(r'font-size="([\d.]+)"', tag).group(1))
        new = (NUM_SIZE if text == lvl else SYM_SIZE) / scale
        tag = re.sub(r'font-size="[\d.]+"', f'font-size="{new:.2f}"', tag)
        tag = re.sub(r' y="([-\d.]+)"', lambda y: f' y="{float(y.group(1)) + .35 * (new - old):.2f}"', tag, count=1)
        return f'{tag}{text}</text>'
    body = re.sub(r'(<text[^>]*>)([^<]*)</text>', fix, body)
    return space_stack(body, lvl, scale)


def space_stack(body, lvl, scale):
    """Where the symbol sits straight above the number, keep a clear gap between them."""
    texts = [(m, m.group(2) == lvl) for m in re.finditer(r'(<text[^>]*>)([^<]*)</text>', body)
             if 'transform=' not in m.group(1)]
    get = lambda m, a: float(re.search(rf' {a}="([-\d.]+)"', m.group(1)).group(1))
    nums, syms = [m for m, n in texts if n], [m for m, n in texts if not n]
    if not nums or not syms:
        return body
    n, sy = nums[-1], syms[-1]
    if abs(get(n, "x") - get(sy, "x")) > 6:
        return body
    ns, ss = get(n, "font-size"), get(sy, "font-size")
    cn, cs = get(n, "y") - .35 * ns, get(sy, "y") - .35 * ss
    if cs > cn:
        return body
    need = .36 * (ns + ss) + 2.2 / scale
    push = max(0, need - (cn - cs)) / 2
    if not push:
        return body

    def shift(m):
        d = push if m.group(2) == lvl else -push
        return re.sub(r' y="([-\d.]+)"', lambda y: f' y="{float(y.group(1)) + d:.2f}"', m.group(1), count=1) + m.group(2) + '</text>'
    return re.sub(r'(<text(?![^>]*transform=)[^>]*>)([^<]*)</text>', shift, body)


def badge(b, i, width):
    """A badge wrapped so its body sits centred in the shared circle (from fit.json)."""
    s = raw_badge(b, i, width)
    m = re.match(r'(<svg[^>]*>)(.*)</svg>$', s, re.S)
    t = FIT.get(TIERS[i][0])
    tr = f' transform="translate({t["tx"]:.2f} {t["ty"]:.2f}) scale({t["s"]:.3f})"' if t else ""
    return f'{m.group(1)}<g class="badge"{tr}>{even_type(m.group(2), i, t["s"] if t else 1)}</g></svg>'


def measure_page():
    b = Board2("meas")
    cells = "".join(f'<div data-key="{TIERS[i][0]}" style="display:inline-block">{badge(b, i, 120)}</div>' for i in range(15))
    return b.defs() + cells


def guides(size):
    """Square and safe-circle guides drawn over a badge tile."""
    return (f'<svg width="{size}" height="{size}" viewBox="-10 -25 120 120" style="position: absolute; inset: 0" aria-hidden="true">'
            f'<rect x="-10" y="-25" width="120" height="120" fill="none" stroke="#F5A623" stroke-opacity=".5" stroke-dasharray="3 3" stroke-width=".6"/>'
            f'<circle cx="{CX}" cy="{CY}" r="{SAFE_R}" fill="none" stroke="#5FB4F7" stroke-opacity=".7" stroke-dasharray="3 3" stroke-width=".6"/>'
            f'<circle cx="{CX}" cy="{CY}" r="60" fill="none" stroke="#F5A623" stroke-opacity=".3" stroke-width=".5"/></svg>')


def soft_common_board():
    b = Board2("low")
    notes = {
        GA: ("Droplet", "Gallium melts in your hand. A bead of liquid metal, chrome-bright, sitting in its own puddle."),
        BI: ("Hopper crystal", "Bismuth grows in stepped, square spirals, its oxide skin running gold to pink to blue."),
        PB: ("Plumb bob", "Plumbing, plumb lines and Pb all come from plumbum, Latin for lead. A heavy, dull, honest bob."),
        MG: ("Ribbon spool", "Magnesium is sold as ribbon, wound on a spool, for the white-hot flame it burns with."),
        AL: ("Can", "Most aluminium you have held was a can. Plain, brushed, ring-pull on top."),
        BZ: ("Bell", "Bronze rings, so it became bells. Verdigris creeping up from the lip."),
    }
    cards = ""
    for row, idx in (("Soft · plain, still", (GA, BI, PB)), ("Common · a sheen, still", (MG, AL, BZ))):
        cells = "".join(
            f'<div style="display: flex; flex-direction: column; align-items: center; gap: 8px; padding: 18px 14px; background: #1A1918; border-radius: 18px">'
            f'{label(TIERS[i][1] + " · level " + str(TIERS[i][2]))}'
            f'<div style="font-family: \'Barlow Condensed\', sans-serif; font-weight: 800; font-size: 26px">{notes[i][0]}</div>'
            f'{badge(b, i, 190)}'
            f'<p style="margin: 0; font-size: 14px; line-height: 1.45; color: #CFC6BA; text-align: center">{notes[i][1]}</p>'
            f'<div style="display: flex; gap: 10px"><div style="display: flex; padding: 6px; background: #24221F; border-radius: 10px">{badge(b, i, 44)}</div>'
            f'<div style="display: flex; padding: 6px; background: #FFFFFF; border-radius: 10px">{badge(b, i, 44)}</div></div></div>' for i in idx)
        cards += f'{label(row)}<div style="display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 14px">{cells}</div>'
    inner = (b.defs() + head("Soft and common set pieces",
             "The bottom of the ladder gets objects too, kept quiet so the climb still means something: the soft metals sit still, the common ones catch a static sheen. Nothing moves until gold.")
             + cards)
    return gen2.page("Soft and common set pieces", 1240, 1090, inner, b.name)


def ladder_board():
    b = Board2("full")
    rows = ""
    for r in range(3):
        rows += "".join(f'<div style="display: flex; flex-direction: column; align-items: center; gap: 6px; padding: 14px 6px; background: #1A1918; border-radius: 16px">'
                        f'{badge(b, r*5+c, 150)}<div style="font-size: 15px; font-weight: 700">{TIERS[r*5+c][1]}</div>'
                        f'<div style="font-size: 12px; color: #A39A8E">Level {TIERS[r*5+c][2]}</div></div>' for c in range(5))
    strip = lambda bg: (f'<div style="display: flex; justify-content: space-between; align-items: center; padding: 10px 14px; background: {bg}; border-radius: 14px">'
                        + "".join(badge(b, i, 52) for i in range(15)) + '</div>')
    inner = (b.defs() + head("The full ladder",
             "All fifteen as set pieces, in the square frame, each fitted to the same circle. Read it left to right, top to bottom: still, then sheen, then moving light, then fire, then the star.")
             + f'<div style="display: grid; grid-template-columns: repeat(5, minmax(0, 1fr)); gap: 12px">{rows}</div>'
             + label("At Ranks-list size, dark and light") + strip("#1A1918") + strip("#FFFFFF"))
    return gen2.page("The full ladder", 1240, 1120, inner, b.name)


def fit_board():
    b = Board2("fit")
    tiles = "".join(f'<div style="display: flex; flex-direction: column; align-items: center; gap: 4px">'
                    f'<div style="position: relative; width: 150px; height: 150px; background: #1A1918; border-radius: 12px">{badge(b, i, 150)}{guides(150)}</div>'
                    f'<div style="font-size: 13px; color: #CFC6BA">{TIERS[i][1]}</div></div>' for i in range(15))
    circles = "".join(f'<div style="display: flex; width: 64px; height: 64px; border-radius: 50%; background: #24221F; overflow: hidden; align-items: center; justify-content: center">{badge(b, i, 64)}</div>' for i in range(15))
    squares = "".join(f'<div style="display: flex; width: 64px; height: 64px; border-radius: 14px; background: #FFFFFF; overflow: hidden; align-items: center; justify-content: center">{badge(b, i, 64)}</div>' for i in range(15))
    inner = (b.defs() + head("Fit check",
             "Every badge in its 120-unit square (orange dashes) with the body scaled and centred to sit inside one shared circle (blue dashes). Glow, sparks and rays may reach the outer circle; nothing reaches the square's edge. Below, each badge clipped hard to a circle and to a rounded square, as an app icon or avatar would be.")
             + f'<div style="display: grid; grid-template-columns: repeat(5, minmax(0, 1fr)); gap: 14px; justify-items: center">{tiles}</div>'
             + label("Clipped to a circle") + f'<div style="display: flex; justify-content: space-between">{circles}</div>'
             + label("Clipped to a rounded square") + f'<div style="display: flex; justify-content: space-between">{squares}</div>')
    return gen2.page("Fit check", 1240, 1000, inner, b.name)


if __name__ == "__main__":
    if sys.argv[1:] == ["measure"]:
        print(measure_page())
    else:
        for name, html in (("SoftCommon", soft_common_board()), ("FullLadder", ladder_board()), ("FitCheck", fit_board())):
            p = os.path.join(ROOT, f"{name}.dc.html")
            open(p, "w").write(html)
            print(name, os.path.getsize(p))
