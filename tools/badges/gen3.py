"""Round three: a unique shape for each refractory metal."""
import math, os
from gen import TIERS, ROOT, poly
from gen2 import Board2, page, head, label, caption, shape_hex2

TI, IR, OS = 9, 10, 11


# Titanium: an anodising step wedge, each step oxidised to a different colour.
def shape_stepwedge():
    steps = [(2, 50), (26, 38), (50, 26), (74, 14)]
    front = [(2, 68), (2, 50), (26, 50), (26, 38), (50, 38), (50, 26), (74, 26), (74, 14), (98, 14), (98, 68)]
    d = (6, -6)
    tops = []
    for k, (x0, y) in enumerate(steps):
        x1 = x0 + 24
        tops.append(f'<polygon points="{poly([(x0,y),(x0+d[0],y+d[1]),(x1+d[0],y+d[1]),(x1,y)])}"/>')
    tops.append(f'<polygon points="{poly([(98,14),(104,8),(104,62),(98,68)])}"/>')
    colours = ["#B98A45", "#7C4DB8", "#3D6FD6", "#D9B45A"]
    overlay = "".join(f'<rect x="{x0}" y="{y}" width="24" height="60" fill="{c}" opacity=".6" style="mix-blend-mode:color"/>'
                      for (x0, y), c in zip(steps, colours))
    overlay += "".join(f'<line x1="{x0+24}" y1="{y}" x2="{x0+24}" y2="70" stroke="#000" stroke-opacity=".3" stroke-width="1"/>' for x0, y in steps[:3])
    return dict(tops=tops, front=f'<polygon points="{poly(front)}"/>', overlay=overlay,
                num=(70, 58, 26), sym=(14, 63, 9), symOnFront=True)


# Iridium: a crucible, the vessel iridium is actually made into, full of molten metal.
def shape_crucible():
    front = '<path d="M6,16 L94,16 L86,58 C84,66 78,68 70,68 L30,68 C22,68 16,66 14,58 Z"/>'
    rim = '<ellipse cx="50" cy="16" rx="44" ry="9"/>'
    after = ('<ellipse cx="50" cy="16" rx="37" ry="6" fill="#E8641C"/>'
             '<ellipse cx="50" cy="16" rx="28" ry="4.4" fill="#FFA53A"/>'
             '<ellipse cx="50" cy="16" rx="16" ry="2.6" fill="#FFE6A8"/>'
             '<ellipse cx="47" cy="15.6" rx="6" ry="1.1" fill="#fff"/>'
             '<path d="M8,16 C18,-12 82,-12 92,16" fill="#FF9A2E" opacity=".55" filter="url(#GLOWIDblur)"/>')
    overlay = ('<rect x="0" y="0" width="100" height="80" fill="#2A2E35" opacity=".18"/>'
               + "".join(f'<rect x="{x}" y="0" width="{w}" height="80" fill="#fff" opacity="{o}"/>'
                         for x, w, o in ((16, 7, .6), (26, 3, .4), (68, 12, .2), (84, 3, .3)))
               + '<rect x="0" y="16" width="100" height="10" fill="#FF9A2E" opacity=".18"/>')
    return dict(tops=[rim], front=front, overlay=overlay, after=after, notex=True, num=(50, 54, 26), sym=(50, 34, 9), symOnFront=True)


# Iridium, alternative: a polished cylinder, after the platinum-iridium kilogram.
def shape_cylinder():
    front = '<path d="M18,12 L82,12 L82,60 C82,66 68,70 50,70 C32,70 18,66 18,60 Z"/>'
    top = '<ellipse cx="50" cy="12" rx="32" ry="7"/>'
    overlay = "".join(f'<rect x="{x}" y="0" width="{w}" height="80" fill="{c}" opacity="{o}"/>'
                      for x, w, c, o in ((22, 5, "#fff", .7), (30, 2, "#fff", .45), (58, 6, "#20262E", .25), (72, 4, "#fff", .3)))
    return dict(tops=[top], front=front, overlay=overlay, num=(50, 52, 26), sym=(50, 30, 9), symOnFront=True)


# Osmium: an arc-melted bead, the domed button osmium is usually sold as.
def shape_bead():
    front = '<path d="M4,62 C4,18 24,4 50,4 C76,4 96,18 96,62 C96,67 80,70 50,70 C20,70 4,67 4,62 Z"/>'
    after = ('<ellipse cx="34" cy="20" rx="14" ry="7" fill="#fff" opacity=".55" transform="rotate(-24 34 20)"/>'
             '<ellipse cx="30" cy="18" rx="5" ry="2.4" fill="#fff" opacity=".9" transform="rotate(-24 30 18)"/>')
    return dict(tops=[], front=front, after=after, num=(50, 56, 26), sym=(50, 34, 9), symOnFront=True)


# Osmium, alternative: a crystal rosette, sharp facets around a centre.
def shape_rosette():
    pts = []
    for k in range(14):
        a = k / 14 * 2 * math.pi - math.pi / 2
        r = 36 if k % 2 == 0 else 24
        pts.append((50 + math.cos(a) * r * 1.25, 36 + math.sin(a) * r))
    facets = ""
    for k in range(14):
        p, q = pts[k], pts[(k + 1) % 14]
        o = [.28, .08, .18, .02, .24, .1][k % 6]
        facets += f'<polygon points="{poly([(50,36), p, q])}" fill="#fff" opacity="{o}"/>'
    return dict(tops=[], front=f'<polygon points="{poly(pts)}"/>', overlay=facets, num=(50, 46, 24), sym=(50, 22, 8), symOnFront=True)


OPTIONS = [
    (TI, [("Hex billet", shape_hex2, "Machined bar stock. Clean and industrial; the anodised colour does the work."),
          ("Anodising wedge", shape_stepwedge, "A step wedge anodised bronze, purple, blue and gold: what titanium does that nothing else on the ladder does.")]),
    (IR, [("Crucible", shape_crucible, "Iridium is what crucibles for growing crystals are made of. Brimming with molten metal: the first badge that holds fire."),
          ("Polished cylinder", shape_cylinder, "After the kilogram that was kept in Paris for 130 years, cast in platinum-iridium. Mirror-bright.")]),
    (OS, [("Arc-melted bead", shape_bead, "The domed button osmium is sold as, bluish and mirror-hard, with its crystal grain showing."),
          ("Crystal rosette", shape_rosette, "Osmium's sharp crystal growth. Striking, but close in spirit to tungsten's crystal bars.")]),
]

PROPOSED = {TI: shape_hex2, IR: shape_crucible, OS: shape_bead}


def refractory():
    b = Board2("refr")
    cols = []
    for i, opts in OPTIONS:
        cards = "".join(
            f'<div style="display: flex; flex-direction: column; align-items: center; gap: 8px; padding: 18px 14px; background: #24221F; border-radius: 14px">'
            f'<div style="font-family: \'Barlow Condensed\', sans-serif; font-weight: 800; font-size: 22px">{t}</div>'
            f'{b.badge(i, 180, shape=f)}'
            f'<p style="margin: 0; font-size: 14px; line-height: 1.45; color: #CFC6BA; text-align: center">{note}</p>'
            f'<div style="display: flex; gap: 12px; align-items: center; padding: 6px 10px; background: #FFFFFF; border-radius: 10px">{b.badge(i, 44, shape=f)}</div></div>'
            for t, f, note in opts)
        cols.append(f'<div style="display: flex; flex-direction: column; gap: 12px; padding: 18px 12px; background: #1A1918; border-radius: 18px">'
                    f'<div style="text-align: center">{label(TIERS[i][1] + " · level " + str(TIERS[i][2]))}</div>{cards}</div>')
    seq = "".join(f'<div style="display: flex; flex-direction: column; align-items: center; gap: 6px">{b.badge(i, 128, shape=PROPOSED.get(i))}'
                  f'<div style="font-size: 14px; font-weight: 700">{TIERS[i][1]}</div></div>' for i in range(8, 15))
    small = "".join(b.badge(i, 44, shape=PROPOSED.get(i)) for i in range(8, 15))
    inner = (b.defs() + head("Refractory options",
             "Titanium, iridium and osmium each get a shape of their own, drawn from what the metal is really made into. Two options each; the hex billet stays in as one of titanium's.")
             + f'<div style="display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 14px">{"".join(cols)}</div>'
             + f'<div style="display: flex; flex-direction: column; gap: 10px; padding: 18px 20px; background: #1A1918; border-radius: 18px">'
             + label("Proposed: hex billet, crucible, bead, then crystal bars")
             + f'<div style="display: flex; justify-content: space-between; align-items: flex-end">{seq}</div>'
             + f'<div style="display: flex; justify-content: space-around; align-items: center; padding: 8px 14px; background: #FFFFFF; border-radius: 12px">{small}</div></div>')
    return page("Refractory options", 1240, 1180, inner, b.name)


if __name__ == "__main__":
    p = os.path.join(ROOT, "Refractory.dc.html")
    open(p, "w").write(refractory())
    print(os.path.getsize(p))
