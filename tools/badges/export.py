"""Export the rank badges for the apps.

iOS: each badge becomes a stack of PNG layers in drawing order (static artwork,
plus one layer per animated part: spin, breathe, flicker, ripple), the data the
app needs to draw the rest itself (sparks, embers, glints, the shine sweep), and
where the symbol and level sit. The app sets the lettering in its own type, so a
level like 47 or 134 always fits.

Web: one animated SVG per badge without its lettering, plus the same lettering
positions, so the page sets the level over the artwork.

    python3 export.py            # writes into the repo next to this tools folder
"""
import copy, json, math, os, re, subprocess, sys
import xml.etree.ElementTree as ET

import gen6
from gen import TIERS
from gen2 import Board2, HELMET
import gen4

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.environ.get("REPO") or os.path.abspath(os.path.join(HERE, "..", ".."))
ASSETS = os.path.join(REPO, "ios", "EternalFitness", "Resources", "Assets.xcassets", "Badges")
SWIFT = os.path.join(REPO, "ios", "EternalFitness", "Design", "BadgeArt.swift")
WEB_SVG = os.path.join(REPO, "public", "badges")
WEB_TS = os.path.join(REPO, "src", "utils", "badgeArt.ts")
RENDER_PX = 288          # 96 pt at 3x, the largest badge in the app
FRAME = (-10, -25, 120)  # the square frame every badge is drawn in

IMAGE_ANIMS = ("spin", "br", "fl", "rip")
DATA_ANIMS = ("sp", "em", "tw", "sw")

# ---------------------------------------------------------------- transforms

I = (1, 0, 0, 1, 0, 0)


def mul(A, B):
    a, b, c, d, e, f = A
    g, h, i, j, k, l = B
    return (a * g + c * h, b * g + d * h, a * i + c * j, b * i + d * j, a * k + c * l + e, b * k + d * l + f)


def parse_tf(t):
    M = I
    for name, args in re.findall(r'(\w+)\(([^)]*)\)', t or ""):
        a = [float(v) for v in re.split(r'[ ,]+', args.strip()) if v]
        if name == "translate":
            m = (1, 0, 0, 1, a[0], a[1] if len(a) > 1 else 0)
        elif name == "scale":
            m = (a[0], 0, 0, a[1] if len(a) > 1 else a[0], 0, 0)
        elif name == "rotate":
            r = math.radians(a[0])
            m = (math.cos(r), math.sin(r), -math.sin(r), math.cos(r), 0, 0)
            if len(a) == 3:
                m = mul(mul((1, 0, 0, 1, a[1], a[2]), m), (1, 0, 0, 1, -a[1], -a[2]))
        elif name == "matrix":
            m = tuple(a)
        else:
            raise ValueError(name)
        M = mul(M, m)
    return M


def apply(M, x, y):
    a, b, c, d, e, f = M
    return a * x + c * y + e, b * x + d * y + f


def linear(M, x, y):
    a, b, c, d, _, _ = M
    return a * x + c * y, b * x + d * y


def unit(x, y):
    """Frame coordinates to 0...1 of the badge's square."""
    return round((x - FRAME[0]) / FRAME[2], 4), round((y - FRAME[1]) / FRAME[2], 4)


def scale_of(M):
    return math.hypot(M[0], M[1])


def style(e, key):
    m = re.search(rf'{re.escape(key)}:\s*([-\d.]+)', e.get("style") or "")
    return float(m.group(1)) if m else None


def classes(e):
    return set((e.get("class") or "").split())


def hexcol(c):
    c = (c or "#fff").lstrip("#")
    if len(c) == 3:
        c = "".join(ch * 2 for ch in c)
    return int(c, 16)


# ---------------------------------------------------------------- per badge

def badge_tree(b, i):
    s = gen6.badge(b, i, 300).replace(' style="overflow:visible"', "")
    root = ET.fromstring(s)
    shared = ET.fromstring(b.defs()).find("defs")
    root.insert(0, shared)
    return root


def walk(root):
    """Elements in drawing order with their parent and the transform above them."""
    out = []

    def rec(e, parent, M):
        out.append((e, parent, M))
        here = mul(M, parse_tf(e.get("transform"))) if e is not root else M
        for ch in list(e):
            rec(ch, e, here)
    rec(root, None, I)
    return out


def ctm(entries, el):
    for e, _, M in entries:
        if e is el:
            return mul(M, parse_tf(e.get("transform")))


def is_def(e):
    return e.tag in ("defs", "clipPath", "linearGradient", "radialGradient", "filter", "mask", "pattern", "stop")


def units(root):
    """The drawing units in order: animated parts whole, everything else leaf by leaf."""
    seq = []

    def rec(e):
        if is_def(e):
            return
        cl = classes(e)
        if e.tag == "text":
            seq.append((e, "text"))
            return
        hit = [a for a in IMAGE_ANIMS + DATA_ANIMS if a in cl]
        if hit:
            seq.append((e, hit[0]))
            return
        kids = [k for k in e if not is_def(k)]
        if e.tag in ("g", "svg") and kids:
            for k in kids:
                rec(k)
        elif e.tag not in ("g", "svg"):
            seq.append((e, "static"))
    for k in root:
        rec(k)
    return seq


def keep_only(root, keep):
    """A copy of the badge with only the given units drawn (defs always kept)."""
    for n, (e, _) in enumerate(units(root)):
        e.set("data-u", str(n))
    r2 = copy.deepcopy(root)
    for e, _ in units(root):
        del e.attrib["data-u"]
    parents = {c: p for p in r2.iter() for c in p}
    for e in list(r2.iter()):
        u = e.get("data-u")
        if u is not None:
            if int(u) not in keep:
                parents[e].remove(e)
            else:
                del e.attrib["data-u"]
    # drop groups left empty
    changed = True
    while changed:
        changed = False
        parents = {c: p for p in r2.iter() for c in p}
        for e in list(r2.iter()):
            if e.tag == "g" and len([k for k in e if not is_def(k)]) == 0 and e in parents:
                parents[e].remove(e)
                changed = True
    return r2


def svg_text(root, xmlns=True):
    s = ET.tostring(root, encoding="unicode")
    if xmlns and "xmlns=" not in s[:200]:
        s = s.replace("<svg ", '<svg xmlns="http://www.w3.org/2000/svg" ', 1)
    return s


def stamp_info(entries, texts, lvl):
    """Where the symbol and the level sit, in the 0...1 square, and how they are inked."""
    out = {}
    for kind in ("number", "symbol"):
        group = [t for t in texts if (t.text == lvl) == (kind == "number")]
        main, shadow = group[-1], (group[0] if len(group) > 1 else None)
        x, y, fs = float(main.get("x")), float(main.get("y")), float(main.get("font-size"))
        own = parse_tf(main.get("transform"))
        k = own[1]
        cx, cy = apply(own, x, y - .35 * fs)
        M_parent = next(Mp for e, _, Mp in entries if e is main)
        X, Y = apply(M_parent, cx, cy)
        s = scale_of(M_parent)
        u = unit(X, Y)
        info = dict(x=u[0], y=u[1], size=round(fs * s / FRAME[2], 4), fill=hexcol(main.get("fill")),
                    opacity=float(main.get("fill-opacity") or 1), skew=round(k, 4),
                    text=main.text)
        if shadow is not None:
            info.update(shadow=hexcol(shadow.get("fill")), shadowOpacity=float(shadow.get("fill-opacity") or 1),
                        shadowOffset=round((float(shadow.get("y")) - y) * s / FRAME[2], 4))
        else:
            info.update(shadow=0, shadowOpacity=0, shadowOffset=0)
        out[kind] = info
    return out


def clip_mask(root, clip_group):
    """The region a clipped group draws into, filled white: the mask for its shine sweep."""
    clip_group.set("data-mask", "1")
    r2 = copy.deepcopy(root)
    del clip_group.attrib["data-mask"]
    parents = {c: p for p in r2.iter() for c in p}
    target = next(el for el in r2.iter() if el.get("data-mask"))
    del target.attrib["data-mask"]
    for ch in list(target):
        if not is_def(ch):
            target.remove(ch)
    ET.SubElement(target, "rect", x="-200", y="-200", width="500", height="500", fill="#fff")
    path, node = [], target
    while node is not None:
        path.append(node)
        node = parents.get(node)
    for node in path[1:]:
        for ch in list(node):
            if ch not in path and not is_def(ch):
                node.remove(ch)
    return svg_text(r2)


def export_badge(b, i):
    key, name, lvl = TIERS[i][0], TIERS[i][1], str(TIERS[i][2])
    root = badge_tree(b, i)
    entries = walk(root)
    seq = units(root)

    # segments of the image stack, in drawing order
    segs, cur = [], None
    for n, (e, kind) in enumerate(seq):
        if kind == "static":
            if cur is None or cur["kind"] != "static":
                cur = dict(kind="static", units=[])
                segs.append(cur)
            cur["units"].append(n)
        elif kind in IMAGE_ANIMS:
            cur = dict(kind=kind, units=[n], el=e)
            segs.append(cur)
        else:
            cur = cur  # data parts and text are drawn by the app, so they don't split the stack

    layers, renders = [], []
    for j, sg in enumerate(segs):
        img = f"badge-{key}-{j}"
        renders.append((img, svg_text(keep_only(root, set(sg["units"])))))
        motion = dict(kind="none")
        if sg["kind"] == "spin":
            e = sg["el"]
            m = re.search(r'transform-origin:\s*([-\d.]+)px\s+([-\d.]+)px', e.get("style") or "")
            ox, oy = (float(m.group(1)), float(m.group(2))) if m else (50.0, 35.0)
            for el, _, Mp in entries:
                if el is e:
                    c = unit(*apply(mul(Mp, parse_tf(e.get("transform"))), ox, oy))
            motion = dict(kind="spin", x=c[0], y=c[1], period=style(e, "animation-duration") or 30)
        elif sg["kind"] == "br":
            motion = dict(kind="breathe", period=style(sg["el"], "animation-duration") or 3)
        elif sg["kind"] == "fl":
            motion = dict(kind="flicker", period=style(sg["el"], "animation-duration") or 1.4)
        elif sg["kind"] == "rip":
            e = sg["el"]
            M = ctm(entries, e)
            c = unit(*apply(M, float(e.get("cx")), float(e.get("cy"))))
            motion = dict(kind="ripple", x=c[0], y=c[1], period=style(e, "animation-duration") or 2.8,
                          delay=style(e, "animation-delay") or 0)
        layers.append(dict(image=img, motion=motion))

    sparks, glints, sweep = [], [], None
    for e, kind in seq:
        if kind in ("sp", "em"):
            M = ctm(entries, e)
            p = unit(*apply(M, float(e.get("cx")), float(e.get("cy"))))
            dx, dy = linear(M, style(e, "--dx") or 0, style(e, "--dy") or 0)
            sparks.append(dict(x=p[0], y=p[1], r=round(float(e.get("r")) * scale_of(M) / FRAME[2], 4),
                               dx=round(dx / FRAME[2], 4), dy=round(dy / FRAME[2], 4),
                               period=style(e, "animation-duration") or (1.6 if kind == "sp" else 1.4),
                               delay=style(e, "animation-delay") or 0, color=hexcol(e.get("fill")), ember=kind == "em"))
        elif kind == "tw":
            M = ctm(entries, e)
            m = re.match(r'M([-\d.]+),([-\d.]+) Q([-\d.]+),([-\d.]+) ([-\d.]+),', e.get("d"))
            x, y, s = float(m.group(3)), float(m.group(4)), float(m.group(5)) - float(m.group(3))
            p = unit(*apply(M, x, y))
            glints.append(dict(x=p[0], y=p[1], size=round(s * scale_of(M) / FRAME[2], 4),
                               delay=style(e, "animation-delay") or 0, color=hexcol(e.get("fill"))))
        elif kind == "sw":
            M = ctm(entries, e)
            pts = [tuple(map(float, p.split(","))) for p in e.get("points").split()]
            parent = next(p for el, p, _ in entries if el is e)
            mask_svg = clip_mask(root, parent)
            mask = f"badge-{key}-sweepmask"
            renders.append((mask, mask_svg))
            f0 = linear(M, -90, 0)
            f1 = linear(M, 120, 0)
            sweep = dict(mask=mask, points=[unit(*apply(M, x, y)) for x, y in pts],
                         fromX=round(f0[0] / FRAME[2], 4), fromY=round(f0[1] / FRAME[2], 4),
                         toX=round(f1[0] / FRAME[2], 4), toY=round(f1[1] / FRAME[2], 4),
                         opacity=float(e.get("opacity") or 1), color=hexcol(e.get("fill")))

    texts = [e for e, k in seq if k == "text"]
    stamps = stamp_info(entries, texts, lvl)

    # the web: the whole animated badge, lettering left to the page
    web = copy.deepcopy(root)
    parents = {c: p for p in web.iter() for c in p}
    for el in list(web.iter()):
        if el.tag == "text":
            parents[el].remove(el)
    style_el = ET.Element("style")
    css = re.search(r"<style>(.*?)</style>", HELMET, re.S).group(1)
    css = "\n".join(l for l in css.splitlines() if l.startswith("@keyframes") or l.startswith("@media"))
    style_el.text = css
    web.insert(0, style_el)
    web.set("width", "120")
    web.set("height", "120")
    web.attrib.pop("role", None)
    web.attrib.pop("aria-label", None)
    web_svg = svg_text(web)

    return dict(key=key, name=name, layers=layers, sparks=sparks, glints=glints, sweep=sweep,
                stamps=stamps), renders, web_svg


# ---------------------------------------------------------------- writers

def render_pngs(renders, outdir):
    os.makedirs(outdir, exist_ok=True)
    job = os.path.join(HERE, "_render.json")
    json.dump(dict(px=RENDER_PX, out=outdir, items=[dict(name=n, svg=s) for n, s in renders]), open(job, "w"))
    subprocess.run(["bun", os.path.join(HERE, "render.mjs"), job], check=True, cwd=REPO)
    os.remove(job)


def write_imagesets(renders, tmp):
    os.makedirs(ASSETS, exist_ok=True)
    json.dump({"info": {"author": "xcode", "version": 1}, "properties": {"provides-namespace": False}},
              open(os.path.join(ASSETS, "Contents.json"), "w"), indent=2)
    for old in os.listdir(ASSETS):
        if old.endswith(".imageset"):
            for f in os.listdir(os.path.join(ASSETS, old)):
                os.remove(os.path.join(ASSETS, old, f))
            os.rmdir(os.path.join(ASSETS, old))
    for name, _ in renders:
        d = os.path.join(ASSETS, name + ".imageset")
        os.makedirs(d)
        os.replace(os.path.join(tmp, name + ".png"), os.path.join(d, name + ".png"))
        json.dump({"images": [{"filename": name + ".png", "idiom": "universal"}],
                   "info": {"author": "xcode", "version": 1}},
                  open(os.path.join(d, "Contents.json"), "w"), indent=2)


def f(v):
    return f"{v:g}"


def swift_stamp(s):
    return (f".init(x: {f(s['x'])}, y: {f(s['y'])}, size: {f(s['size'])}, fill: 0x{s['fill']:06X}, opacity: {f(s['opacity'])}, "
            f"shadow: 0x{s['shadow']:06X}, shadowOpacity: {f(s['shadowOpacity'])}, shadowOffset: {f(s['shadowOffset'])}, skew: {f(s['skew'])})")


def swift_motion(m):
    k = m["kind"]
    if k == "spin":
        return f".spin(x: {f(m['x'])}, y: {f(m['y'])}, period: {f(m['period'])})"
    if k == "breathe":
        return f".breathe(period: {f(m['period'])})"
    if k == "flicker":
        return f".flicker(period: {f(m['period'])})"
    if k == "ripple":
        return f".ripple(x: {f(m['x'])}, y: {f(m['y'])}, period: {f(m['period'])}, delay: {f(m['delay'])})"
    return ".still"


def write_swift(arts):
    L = ["// Generated by tools/badges/export.py from the badge designs. Don't edit by hand:",
         "// change the generator and run it again.",
         "",
         "import CoreGraphics",
         "",
         "extension MetalTier {",
         "    /// This rank's badge artwork, in a square where 0...1 spans the badge.",
         "    var art: BadgeArt {",
         "        switch self {"]
    for a in arts:
        L.append(f"        case .{a['key']}: BadgeArt(")
        L.append("            layers: [" + ", ".join(f'.init(image: "{l["image"]}", motion: {swift_motion(l["motion"])})' for l in a["layers"]) + "],")
        L.append(f'            symbol: "{a["stamps"]["symbol"]["text"]}",')
        L.append(f"            symbolStamp: {swift_stamp(a['stamps']['symbol'])},")
        L.append(f"            numberStamp: {swift_stamp(a['stamps']['number'])},")
        L.append("            glints: [" + ", ".join(f".init(x: {f(g['x'])}, y: {f(g['y'])}, size: {f(g['size'])}, delay: {f(g['delay'])}, color: 0x{g['color']:06X})" for g in a["glints"]) + "],")
        L.append("            sparks: [" + ", ".join(
            f".init(x: {f(s['x'])}, y: {f(s['y'])}, r: {f(s['r'])}, dx: {f(s['dx'])}, dy: {f(s['dy'])}, period: {f(s['period'])}, delay: {f(s['delay'])}, color: 0x{s['color']:06X}, ember: {'true' if s['ember'] else 'false'})"
            for s in a["sparks"]) + "],")
        sw = a["sweep"]
        if sw:
            pts = ", ".join(f"CGPoint(x: {f(x)}, y: {f(y)})" for x, y in sw["points"])
            L.append(f'            sweep: .init(mask: "{sw["mask"]}", points: [{pts}], from: CGVector(dx: {f(sw["fromX"])}, dy: {f(sw["fromY"])}), '
                     f'to: CGVector(dx: {f(sw["toX"])}, dy: {f(sw["toY"])}), opacity: {f(sw["opacity"])}, color: 0x{sw["color"]:06X})')
        else:
            L.append("            sweep: nil")
        L.append("        )")
    L += ["        }", "    }", "}", ""]
    open(SWIFT, "w").write("\n".join(L))


def write_web(arts, webs):
    os.makedirs(WEB_SVG, exist_ok=True)
    for a, w in zip(arts, webs):
        open(os.path.join(WEB_SVG, a["key"] + ".svg"), "w").write(w)
    rows = []
    for a in arts:
        st = a["stamps"]

        def js(s):
            return (f"{{ x: {f(s['x'])}, y: {f(s['y'])}, size: {f(s['size'])}, fill: '#{s['fill']:06X}', opacity: {f(s['opacity'])}, "
                    f"shadow: '#{s['shadow']:06X}', shadowOpacity: {f(s['shadowOpacity'])}, shadowOffset: {f(s['shadowOffset'])}, skew: {f(s['skew'])} }}")
        rows.append(f"  {a['key']}: {{\n    symbol: '{st['symbol']['text']}',\n    symbolStamp: {js(st['symbol'])},\n    numberStamp: {js(st['number'])},\n  }},")
    ts = ["// Generated by tools/badges/export.py from the badge designs. Don't edit by hand:",
          "// change the generator and run it again.",
          "",
          "/** Where a badge's symbol and level sit, in a square where 0–1 spans the badge. */",
          "export interface BadgeStamp {",
          "  x: number;", "  y: number;", "  /** Cap-to-baseline size as a fraction of the badge's width. */", "  size: number;",
          "  fill: string;", "  opacity: number;", "  shadow: string;", "  shadowOpacity: number;", "  shadowOffset: number;",
          "  /** Vertical shear for lettering on a face seen at an angle. */", "  skew: number;", "}",
          "",
          "export interface BadgeArt {", "  symbol: string;", "  symbolStamp: BadgeStamp;", "  numberStamp: BadgeStamp;", "}",
          "",
          "export const BADGE_ART: Record<string, BadgeArt> = {"] + rows + ["};", ""]
    open(WEB_TS, "w").write("\n".join(ts))


def main():
    b = Board2("bd")
    arts, renders, webs = [], [], []
    for i in range(15):
        a, r, w = export_badge(b, i)
        arts.append(a)
        renders += r
        webs.append(w)
    tmp = os.path.join(HERE, "_png")
    render_pngs(renders, tmp)
    write_imagesets(renders, tmp)
    os.rmdir(tmp)
    write_swift(arts)
    write_web(arts, webs)
    print(f"{len(renders)} images, {len(arts)} badges")


if __name__ == "__main__":
    main()
