"""Struck tokens, round 2: colour per stage of making, plus live effects."""
import math, random, os, sys
sys.path.insert(0, os.path.dirname(__file__))
import gen
from gen import uid, rgb, hx, mix, poly, piece_body, svg, TIERS, ROMAN, temper

OUT = sys.argv[1] if len(sys.argv) > 1 else "out"

# Each tier's colour comes from what that stage looks like in a real forge.
PROCESS = [  # face highlight, face mid, face deep, glow
    ("#f2a072", "#a8502a", "#2e140a", "#d2571f"),   # Ore: rust and earth
    ("#ffe6a6", "#e9a032", "#5c2f08", "#ff9d2e"),   # Ingot: molten amber, just poured
    ("#b8ecff", "#3f86c4", "#0c2238", "#3aa8ff"),   # Billet: quench blue
    ("#ffb59a", "#d83a1f", "#3e0b05", "#ff4a22"),   # Forging: cherry heat under the hammer
    ("#fbf8ff", "#a798e6", "#241d4d", "#9c7cff"),   # Masterwork: tempered, iridescent
    ("#c8f7e6", "#2fa384", "#072a22", "#2ee0b0"),   # Heirloom: verdigris, the patina of years
    ("#fffaf0", "#cdb98f", "#3e2f17", "#f3d58a"),   # Relic: old bone and gold leaf
    ("#4a3486", "#160f2e", "#040209", "#ffb15c"),   # Eternal: a flame in the dark
]
HEAT = [  # the alternative: one heat ladder, dull red to white heat
    ("#e2765a", "#7c2112", "#220704", "#a02a12"),
    ("#ff9a72", "#c2311b", "#3a0a05", "#e23b1c"),
    ("#ffd08a", "#ed7b16", "#5a2304", "#ff8a1e"),
    ("#fff1b8", "#f6bf3c", "#6b4106", "#ffc845"),
    ("#ffffff", "#fff0cf", "#a87a34", "#fff2c8"),
]

CSS = """
.tk .sweep{animation:tkSweep 6s ease-in-out infinite}
@keyframes tkSweep{0%,62%{transform:translateX(-150px)}86%,100%{transform:translateX(150px)}}
.tk .spin{transform-origin:50px 50px;animation:tkSpin 9s linear infinite}
@keyframes tkSpin{to{transform:rotate(360deg)}}
.tk .twinkle{animation:tkTw 2.6s ease-in-out infinite;transform-box:fill-box;transform-origin:center}
@keyframes tkTw{0%,100%{opacity:0;transform:scale(.3)}45%{opacity:1;transform:scale(1)}70%{opacity:0;transform:scale(.4)}}
.tk .breathe{animation:tkBr 3.2s ease-in-out infinite}
@keyframes tkBr{0%,100%{opacity:.35}50%{opacity:1}}
.tk .halo{animation:tkHalo 4s ease-in-out infinite;transform-origin:50px 50px}
@keyframes tkHalo{0%,100%{opacity:.75;transform:scale(1)}50%{opacity:1;transform:scale(1.06)}}
.tk .spark{animation:tkSpark 1.9s ease-out infinite}
@keyframes tkSpark{0%{opacity:0;transform:translate(0,0)}12%{opacity:1}100%{opacity:0;transform:translate(var(--dx),-34px)}}
.tk .drip{animation:tkDrip 3.4s ease-in infinite}
@keyframes tkDrip{0%,55%{opacity:0;transform:translateY(0)}65%{opacity:1}100%{opacity:0;transform:translateY(10px)}}
.tk .flick{animation:tkFlick 1.4s ease-in-out infinite;transform-origin:50px 76px}
@keyframes tkFlick{0%,100%{transform:scale(1,1)}25%{transform:scale(.96,1.05)}50%{transform:scale(1.03,.97)}75%{transform:scale(.98,1.04)}}
.tk .orbit{transform-origin:50px 50px;animation:tkSpin 6s linear infinite}
.tk .orbit2{transform-origin:50px 50px;animation:tkSpin 9s linear infinite reverse}
.tk .mote{animation:tkMote 5s linear infinite}
@keyframes tkMote{0%{opacity:0;transform:translate(0,0)}15%{opacity:.9}100%{opacity:0;transform:translate(var(--dx),-22px)}}
.tk .sheen{animation:tkSheen 4.5s ease-in-out infinite}
@keyframes tkSheen{0%,100%{transform:rotate(-30deg) translateY(-60px)}50%{transform:rotate(-30deg) translateY(60px)}}
@media (prefers-reduced-motion:reduce){.tk *{animation:none!important}}
"""

def wedges(r_out, r_in, fn, n=48, cls=""):
    out = []
    for i in range(n):
        a0, a1 = i / n * math.tau, (i + 1.05) / n * math.tau
        pts = [(50 + math.cos(a0) * r_out, 50 + math.sin(a0) * r_out), (50 + math.cos(a1) * r_out, 50 + math.sin(a1) * r_out),
               (50 + math.cos(a1) * r_in, 50 + math.sin(a1) * r_in), (50 + math.cos(a0) * r_in, 50 + math.sin(a0) * r_in)]
        out.append(f'<polygon points="{poly(pts)}" fill="{fn(i / n)}"/>')
    return f'<g class="{cls}">' + "".join(out) + "</g>"

def star(x, y, r, color="#fff", cls="twinkle", delay=0):
    d = (f"M{x},{y-r} C{x+r*.12},{y-r*.12} {x+r*.12},{y-r*.12} {x+r},{y} C{x+r*.12},{y+r*.12} {x+r*.12},{y+r*.12} {x},{y+r} "
         f"C{x-r*.12},{y+r*.12} {x-r*.12},{y+r*.12} {x-r},{y} C{x-r*.12},{y-r*.12} {x-r*.12},{y-r*.12} {x},{y-r}Z")
    return f'<path class="{cls}" style="animation-delay:{delay}s" d="{d}" fill="{color}"/>'

def token(tier, state, size, pal=PROCESS, fx=True):
    hl, mid, deep, glow = (rgb(c) for c in pal[tier])
    defs, els = [], []
    rnd = random.Random(tier * 13 + 1)
    if state != "earned":
        els.append('<circle cx="50" cy="50" r="46" fill="#0f0e0d"/><circle cx="50" cy="50" r="46" fill="none" stroke="#fff" stroke-opacity=".06"/>')
        d, e = piece_body(tier, "cold", fitbox=(26, 28, 74, 72)); defs += d
        els.append(f'<g opacity=".75">{"".join(e)}</g>')
        if state != "locked":
            p = float(state); c = 2 * math.pi * 42; rg = uid("rg")
            defs.append(f'<linearGradient id="{rg}" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="{hx(hl)}"/><stop offset="1" stop-color="{hx(glow)}"/></linearGradient>')
            els.append('<circle cx="50" cy="50" r="42" fill="none" stroke="#fff" stroke-opacity=".10" stroke-width="6"/>')
            els.append(f'<circle cx="50" cy="50" r="42" fill="none" stroke="{hx(glow)}" stroke-opacity=".45" stroke-width="10" stroke-linecap="round" stroke-dasharray="{c*p:.1f} {c:.1f}" transform="rotate(-90 50 50)" style="filter:blur(3px)"/>')
            els.append(f'<circle cx="50" cy="50" r="42" fill="none" stroke="url(#{rg})" stroke-width="6" stroke-linecap="round" stroke-dasharray="{c*p:.1f} {c:.1f}" transform="rotate(-90 50 50)"/>')
            a = -math.pi / 2 + p * math.tau; x, y = 50 + math.cos(a) * 42, 50 + math.sin(a) * 42
            els.append(f'<circle cx="{x:.2f}" cy="{y:.2f}" r="7" fill="{hx(glow)}" opacity=".5" style="filter:blur(2.5px)"/><circle cx="{x:.2f}" cy="{y:.2f}" r="3.6" fill="#fff"/>')
        return svg(size, f'<g class="tk">{"".join(els)}</g>', "".join(defs))

    # halo
    ha = uid("ha")
    defs.append(f'<radialGradient id="{ha}"><stop offset=".55" stop-color="{hx(glow)}" stop-opacity=".55"/><stop offset="1" stop-color="{hx(glow)}" stop-opacity="0"/></radialGradient>')
    els.append(f'<circle class="{"halo" if fx else ""}" cx="50" cy="50" r="{56 if size < 48 else 64}" fill="url(#{ha})"/>')

    # rim: how it was made
    rimdark, rimlit = mix(deep, [0]*3, .25), mix(mid, hl, .35)
    if tier == 0:  # rough cast rock edge, rust-flecked
        pts = []
        for i in range(30):
            a = i / 30 * math.tau; r = 47.5 + rnd.uniform(-2.6, 1.0)
            pts.append((50 + math.cos(a) * r, 50 + math.sin(a) * r))
        rg = uid("rr")
        defs.append(f'<linearGradient id="{rg}" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="{hx(mix(mid,hl,.2))}"/><stop offset="1" stop-color="{hx(rimdark)}"/></linearGradient>')
        els.append(f'<polygon points="{poly(pts)}" fill="url(#{rg})"/>')
        for i in range(10):
            a = rnd.uniform(0, math.tau); r = rnd.uniform(42.5, 46)
            els.append(f'<circle cx="{50+math.cos(a)*r:.1f}" cy="{50+math.sin(a)*r:.1f}" r="{rnd.uniform(.5,1.3):.1f}" fill="#1a0c06" opacity=".6"/>')
    elif tier == 1:  # smooth bevel with a seam still glowing from the pour
        rg = uid("rr")
        defs.append(f'<linearGradient id="{rg}" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{hx(rimlit)}"/><stop offset="1" stop-color="{hx(rimdark)}"/></linearGradient>')
        els.append(f'<circle cx="50" cy="50" r="47" fill="url(#{rg})"/>')
        els.append(f'<circle class="{"breathe" if fx else ""}" cx="50" cy="50" r="42.3" fill="none" stroke="#ffcf6a" stroke-width="1.6" style="filter:drop-shadow(0 0 2px #ff9d2e)"/>')
    elif tier == 2:  # reeded, cold blue steel
        els.append(f'<circle cx="50" cy="50" r="47" fill="{hx(rimdark)}"/>')
        for i in range(64):
            a = i / 64 * math.tau; k = max(0, -math.sin(a + 0.7))
            els.append(f'<line x1="{50+math.cos(a)*42.6:.2f}" y1="{50+math.sin(a)*42.6:.2f}" x2="{50+math.cos(a)*46.6:.2f}" y2="{50+math.sin(a)*46.6:.2f}" stroke="{hx(mix(mid,hl,k))}" stroke-opacity="{.35+.6*k:.2f}" stroke-width="1"/>')
    elif tier == 3:  # hammered facets, still hot at the edge
        for i in range(14):
            a0, a1 = i / 14 * math.tau, (i + 1) / 14 * math.tau
            k = 0.5 + 0.5 * math.cos((a0 + a1) / 2 + 2.3)
            col = mix(mix(deep, mid, .6), hl, k * .55)
            els.append(f'<polygon points="50,50 {50+math.cos(a0)*47.5:.2f},{50+math.sin(a0)*47.5:.2f} {50+math.cos(a1)*47.5:.2f},{50+math.sin(a1)*47.5:.2f}" fill="{hx(col)}" stroke="{hx(deep)}" stroke-width=".5"/>')
    elif tier == 4:  # temper colours, slowly turning
        els.append(wedges(47.5, 40, lambda t: hx(temper(abs(math.sin(t * math.pi * 2)) )), cls="spin" if fx else ""))
        els.append('<circle cx="50" cy="50" r="47.5" fill="none" stroke="#fff" stroke-opacity=".35" stroke-width=".8"/>')
    elif tier == 5:  # an engraved band of leaves, worn bright where hands held it
        els.append(f'<circle cx="50" cy="50" r="47.5" fill="{hx(mix(deep, mid, .45))}"/>')
        for i in range(24):
            a = i / 24 * math.tau; k = 0.5 + 0.5 * math.cos(a + 2.3)
            x, y = 50 + math.cos(a) * 44.3, 50 + math.sin(a) * 44.3
            els.append(f'<ellipse cx="{x:.2f}" cy="{y:.2f}" rx="2.6" ry="1.1" transform="rotate({math.degrees(a)+90+35:.1f} {x:.2f} {y:.2f})" fill="{hx(mix(mid, hl, k*.8))}" opacity="{.5+.5*k:.2f}"/>')
        els.append(f'<circle class="{"breathe" if fx else ""}" cx="50" cy="50" r="41.8" fill="none" stroke="{hx(hl)}" stroke-width=".8" opacity=".7"/>')
    elif tier == 6:  # a worn, notched old edge, gold leaf in the cuts
        pts = []
        for i in range(40):
            a = i / 40 * math.tau; r = 47.5 if i % 2 == 0 else 44.6
            pts.append((50 + math.cos(a) * r, 50 + math.sin(a) * r)); pts.append((50 + math.cos(a + math.tau/40) * r, 50 + math.sin(a + math.tau/40) * r))
        rg = uid("rr")
        defs.append(f'<linearGradient id="{rg}" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#f6dc8e"/><stop offset=".5" stop-color="#b8913f"/><stop offset="1" stop-color="#4a3518"/></linearGradient>')
        els.append(f'<polygon points="{poly(pts)}" fill="url(#{rg})"/>')
        els.append('<circle cx="50" cy="50" r="42.2" fill="none" stroke="#f6dc8e" stroke-width=".9"/>')
    else:  # Eternal: a ring of every heat colour, always turning
        def spectrum(t):
            stops = [rgb("#ff3d6e"), rgb("#ff8a3d"), rgb("#ffd36b"), rgb("#7cf0ff"), rgb("#8a6bff"), rgb("#ff3d6e")]
            x = t * (len(stops) - 1); i = min(int(x), len(stops) - 2)
            return hx(mix(stops[i], stops[i + 1], x - i))
        els.append(wedges(47.5, 40.5, spectrum, n=60, cls="spin" if fx else ""))
        els.append('<circle cx="50" cy="50" r="47.5" fill="none" stroke="#fff" stroke-opacity=".5" stroke-width=".8"/>')

    # face
    fc, cl = uid("fc"), uid("cl")
    defs.append(f'<radialGradient id="{fc}" cx=".36" cy=".3" r=".85"><stop offset="0" stop-color="{hx(hl)}"/><stop offset=".45" stop-color="{hx(mid)}"/><stop offset="1" stop-color="{hx(deep)}"/></radialGradient>')
    defs.append(f'<clipPath id="{cl}"><circle cx="50" cy="50" r="41"/></clipPath>')
    els.append(f'<circle cx="50" cy="50" r="41" fill="url(#{fc})"/>')
    face_fx = []
    if tier == 4:  # iridescent film over the polished face
        ir = uid("ir")
        defs.append(f'<linearGradient id="{ir}" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#d9b46a" stop-opacity=".0"/><stop offset=".3" stop-color="#d9b46a" stop-opacity=".35"/><stop offset=".5" stop-color="#6a4fa0" stop-opacity=".35"/><stop offset=".7" stop-color="#3f9fd5" stop-opacity=".35"/><stop offset="1" stop-color="#3f9fd5" stop-opacity="0"/></linearGradient>')
        face_fx.append(f'<rect class="{"sheen" if fx else ""}" x="-30" y="0" width="160" height="100" fill="url(#{ir})" style="transform-origin:50px 50px"/>')
    els.append(f'<circle cx="50" cy="50" r="41" fill="none" stroke="#000" stroke-opacity=".45" stroke-width="1.4"/>')
    els.append(f'<circle cx="50" cy="51" r="40" fill="none" stroke="#fff" stroke-opacity=".18" stroke-width=".7"/>')

    # the piece, struck in relief
    lum = (0.3 * mid[0] + 0.59 * mid[1] + 0.11 * mid[2]) / 255
    relief = mix(mid, deep, .45) if lum > 0.5 else mix(mid, hl, .2)
    if tier == 3: relief = mix(mid, hl, .3)
    if tier == 6: relief = mix(mid, deep, .5)
    if tier == 7:
        d, e = piece_body(7, "earned", fitbox=(24, 22, 76, 78)); defs += d
        fg = uid("fg")
        defs.append(f'<filter id="{fg}" x="-50%" y="-50%" width="200%" height="200%"><feGaussianBlur stdDeviation="4"/></filter>')
        e = [f'<g class="{"flick" if fx else ""}"><g filter="url(#{fg})" opacity=".9">{"".join(e)}</g>{"".join(e)}</g>']
    else:
        d, e = piece_body(tier, "relief:" + hx(relief), fitbox=(22, 24, 78, 76)); defs += d
    sd = uid("sd")
    defs.append(f'<filter id="{sd}" x="-30%" y="-30%" width="160%" height="160%"><feDropShadow dx="0" dy="1.8" stdDeviation="1.3" flood-color="{hx(deep)}" flood-opacity=".9"/></filter>')
    face_fx.append(f'<g filter="url(#{sd})">{"".join(e)}</g>')

    # per-tier life
    if fx:
        if tier == 0:  # metal glints in the rock
            for i, (x, y) in enumerate([(36, 40), (62, 58), (47, 66), (58, 36)]):
                face_fx.append(star(x, y, 3.2, "#fff4e0", delay=i * 0.65))
        if tier == 1:  # a bead of molten metal on the lip
            face_fx.append('<ellipse class="drip" cx="62" cy="70" rx="1.6" ry="2.2" fill="#ffe08a" style="filter:drop-shadow(0 0 2px #ff9d2e)"/>')
        if tier == 2:  # frost-blue glints from the quench
            face_fx.append(star(66, 38, 3.4, "#e8f8ff", delay=0.2)); face_fx.append(star(34, 62, 2.4, "#e8f8ff", delay=1.4))
        if tier == 4:
            face_fx.append(star(64, 36, 4.2, "#fff", delay=0)); face_fx.append(star(37, 63, 2.6, "#fff", delay=1.2))
        if tier == 5:  # glints in the patina
            for i, (x, y) in enumerate([(33, 38), (66, 62), (60, 33)]):
                face_fx.append(star(x, y, 2.8, "#e9fff7", delay=i * 0.9))
        if tier == 6:  # dust in the light
            for i in range(7):
                x, y = rnd.uniform(28, 72), rnd.uniform(52, 76)
                face_fx.append(f'<circle class="mote" style="--dx:{rnd.uniform(-6,6):.0f}px;animation-delay:{rnd.uniform(0,5):.2f}s" cx="{x:.1f}" cy="{y:.1f}" r="{rnd.uniform(.5,1):.1f}" fill="#fff6dc"/>')
            face_fx.append(star(64, 34, 3.4, "#fff3c4", delay=0.4))
        sw = uid("sw")
        defs.append(f'<linearGradient id="{sw}" x1="0" y1="0" x2="1" y2="0"><stop offset=".35" stop-color="#fff" stop-opacity="0"/><stop offset=".5" stop-color="#fff" stop-opacity=".5"/><stop offset=".65" stop-color="#fff" stop-opacity="0"/></linearGradient>')
        face_fx.append(f'<rect class="sweep" style="animation-delay:{tier*0.35}s" x="0" y="-20" width="100" height="140" fill="url(#{sw})" transform="skewX(-20)"/>')
    els.append(f'<g clip-path="url(#{cl})">{"".join(face_fx)}</g>')

    if fx and tier == 7:  # embers circling the flame, two directions
        for cls, n, r in (("orbit", 3, 36), ("orbit2", 2, 30)):
            dots = "".join(f'<circle cx="{50+math.cos(i/n*math.tau)*r:.1f}" cy="{50+math.sin(i/n*math.tau)*r:.1f}" r="1.2" fill="#ffd27a" style="filter:drop-shadow(0 0 2px #ff8a3d)"/>' for i in range(n))
            els.append(f'<g class="{cls}">{dots}</g>')
    if fx and tier == 3:  # sparks off the hot rim
        for i in range(9):
            a = rnd.uniform(-2.6, -0.5); x, y = 50 + math.cos(a) * 46, 50 + math.sin(a) * 46
            els.append(f'<circle class="spark" style="--dx:{rnd.uniform(-10,10):.0f}px;animation-delay:{rnd.uniform(0,1.9):.2f}s" cx="{x:.1f}" cy="{y:.1f}" r="{rnd.uniform(.7,1.4):.1f}" fill="{rnd.choice(["#ffd27a","#fff3cf","#ff9a4a"])}"/>')
    return svg(size, f'<g class="tk">{"".join(els)}</g>', "".join(defs))

def strike_frames(tier, size=84):
    """The moment of earning: ring closes, flash, the token lands."""
    hl, mid, deep, glow = PROCESS[tier]
    f1 = token(tier, 0.92, size)
    f2 = token(tier, 0.999, size)
    flash = svg(size, f'<circle cx="50" cy="50" r="56" fill="{hl}" opacity=".55" style="filter:blur(8px)"/>'
                      f'<circle cx="50" cy="50" r="40" fill="#fff" opacity=".95" style="filter:blur(3px)"/>'
                      + "".join(f'<line x1="{50+math.cos(a)*44:.1f}" y1="{50+math.sin(a)*44:.1f}" x2="{50+math.cos(a)*60:.1f}" y2="{50+math.sin(a)*60:.1f}" stroke="{hl}" stroke-width="2" stroke-linecap="round"/>'
                                for a in [i / 12 * math.tau for i in range(12)]))
    f4 = token(tier, "earned", size)
    cells = [(f1, "92%"), (f2, "Ring closes"), (flash, "Strike + haptic"), (f4, "Struck, it settles")]
    return '<div style="display:flex;gap:26px;align-items:flex-end">' + "".join(
        f'<div style="display:flex;flex-direction:column;align-items:center;gap:8px">{c}<div class="m" style="font-size:12px">{l}</div></div>' for c, l in cells) + "</div>"

if __name__ == "__main__":
    fn = lambda t, s, z: token(t, s, z)
    heat = lambda t, s, z: token(t, s, z, pal=HEAT)
    html = gen.HEAD.format(title="Tiers B, struck tokens, round 2").replace("</style>", CSS + "</style>")
    html += '<div class="b" style="width:820px;height:1560px;padding:40px 44px">'
    html += ('<div class="eb">Variant B · round 2</div><div class="h">Struck tokens, in colour</div>'
             '<div class="p">Each token takes its colour from what that stage looks like in a real forge: rust and earth for Ore, '
             'molten amber for a fresh Ingot, quench blue for the Billet, cherry heat for the Forging, and the full run of temper '
             'colours for the Masterwork. Each has its own small life: glints in the ore, a seam still glowing from the pour, '
             'frost on the billet, sparks off the forging, a temper rim that slowly turns. All motion stops under Reduce Motion. '
             '<b style="color:#F2EFEA">This board is animated.</b></div>')
    html += f'<div class="sec">The five, earned</div><div style="padding:12px 0 4px">{gen.five_row(fn, 112)}</div>'
    html += (f'<div class="sec">Alternative palette: one heat ladder, dull red to white heat</div>'
             f'<div style="display:flex;gap:46px;align-items:center">{"".join(heat(t,"earned",64) for t in range(5))}'
             f'<div class="m" style="font-size:13px;line-height:1.4;max-width:250px">Ordered at a glance, but three of five sit next to the app\'s orange, and they blur together at 32 pt.</div></div>')
    html += f'<div class="sec">States</div>{gen.states_row(fn, tiers=(2, 3), size=72)}'
    html += f'<div class="sec">Earning one</div>{strike_frames(2)}'
    html += f'<div class="sec" style="margin-top:34px">In the Achievements page, at real size</div>'
    right = (gen.hero_block(token(3, "earned", 230), "Category hero: Forging. Sparks off the hammered rim.")
             + '<div style="height:26px"></div>'
             + gen.hero_block(token(4, "earned", 230), "Masterwork: the temper rim turns, light runs across the film."))
    html += f'<div style="display:flex;gap:44px;align-items:flex-start">{gen.app_snippet(fn)}<div style="flex:1">{right}</div></div>'
    html += "</div>" + gen.TAIL
    open(os.path.join(OUT, "TierTokenPop.dc.html"), "w").write(html)
    print("ok")
