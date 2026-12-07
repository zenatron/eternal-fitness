"""Proposal board: eight tiers and the reworked catalogue."""
import os, sys
sys.path.insert(0, os.path.dirname(__file__))
import gen, gen2
from catalogue import CATALOGUE, WAS, TIER_NAMES, TIER_POINTS, RENAMED, OLD_NAMES

OUT = sys.argv[1] if len(sys.argv) > 1 else "out"
tok = gen2.token
PAL = gen2.PROCESS

def fmt(n):
    if n >= 1_000_000: return f"{n/1_000_000:g}M"
    if n >= 10_000: return f"{n/1000:g}k"
    return f"{n:,}"

html = gen.HEAD.format(title="Achievements: eight tiers and the catalogue").replace("</style>", gen2.CSS + """
.lad{display:flex;justify-content:space-between;margin:10px 0 6px}
.lad>div{display:flex;flex-direction:column;align-items:center;gap:6px;width:12.5%}
.xp{font-family:Oswald,sans-serif;font-size:14px;font-weight:600;color:#A39E97}
.cat{display:grid;grid-template-columns:150px repeat(8,1fr);gap:0;border-top:1px solid #2A2725;padding:12px 0}
.cell{display:flex;gap:8px;align-items:flex-start;padding-right:8px}
.cn{font-size:13px;font-weight:600;line-height:1.25}
.cv{font-family:Oswald,sans-serif;font-size:15px;font-weight:600}
.tag{font-size:10px;font-weight:700;letter-spacing:.06em;text-transform:uppercase;padding:1px 5px;border-radius:5px;margin-left:4px}
</style>""")
html += '<div class="b" style="width:1640px;height:1880px;padding:44px 48px">'
html += ('<div class="eb">Achievements · proposal</div><div class="h">Eight tiers, and every ladder rebuilt</div>'
         '<div class="p" style="max-width:1100px">After Masterwork the piece has a life of its own: handed down (<b style="color:#F2EFEA">Heirloom</b>, '
         'a smith’s hammer in verdigris patina with an engraved band), surviving the ages (<b style="color:#F2EFEA">Relic</b>, an old anvil '
         'in bone and gold leaf, dust drifting in the light), and lasting forever (<b style="color:#F2EFEA">Eternal</b>, a flame in the dark, '
         'embers circling, a ring of every heat colour). Tiers mean difficulty, not position: a tier pays the same XP in every category, '
         'so each ladder goes as high as its effort honestly reaches. <b style="color:#F2EFEA">This board is animated.</b></div>')
html += '<div class="sec">The ladder</div><div class="lad">' + "".join(
    f'<div>{tok(t, "earned", 104)}<div class="nm">{TIER_NAMES[t]}</div><div class="xp">{TIER_POINTS[t]:,} XP</div></div>' for t in range(8)) + '</div>'
html += ('<div class="sec">The new three: locked, on the way, earned</div><div style="display:flex;gap:70px">' + "".join(
    '<div style="display:flex;gap:16px;align-items:center">' + "".join(tok(t, s, 64) for s in ("locked", 0.6, "earned")) + f'<span class="nm" style="margin-left:6px">{TIER_NAMES[t]}</span></div>' for t in (5, 6, 7)) + '</div>')
html += ('<div class="sec" style="margin-top:34px">The catalogue · 97 achievements in 14 categories (was 57 in 13)</div>'
         '<div class="p" style="max-width:1300px;margin-bottom:10px">Metric numbers first, imperial after the slash where they differ: '
         'volume and distance were the same number in both units, which made them over twice as hard in kilograms. '
         '<span class="tag" style="background:#2fa38433;color:#6fe0bf">new</span> marks a tier that didn’t exist before; '
         '<span class="tag" style="background:#ed7b1633;color:#f0a35c">renamed</span> a name changed for a reason in your notes.</div>')
html += '<div class="cat" style="border-top:none;padding:4px 0;color:#77726c;font-size:11px;font-weight:700;letter-spacing:.06em;text-transform:uppercase"><div></div>' + "".join(f'<div>{n}</div>' for n in TIER_NAMES) + '</div>'
for key, (name, prefix, unit, ladder) in CATALOGUE.items():
    was = WAS[key]
    row = f'<div class="cat"><div><div class="nm">{name}</div><div class="m" style="font-size:12px;margin-top:2px">{unit}</div>'
    row += f'<div class="m" style="font-size:11px;margin-top:6px">was: {", ".join(fmt(w) for w in was) if was else "none, new category"}</div></div>'
    for t in range(8):
        if t < len(ladder):
            metric, imperial, label = ladder[t]
            num = fmt(metric) + (f" / {fmt(imperial)}" if imperial else "")
            tag = ""
            if label not in OLD_NAMES and t >= len(was): tag = '<span class="tag" style="background:#2fa38433;color:#6fe0bf">new</span>'
            if label in RENAMED.values() and label in ("Forge Fire", "Long Haul", "After Hours"): tag = '<span class="tag" style="background:#ed7b1633;color:#f0a35c">renamed</span>'
            row += f'<div class="cell">{tok(t, "earned", 26, fx=False)}<div><div class="cv">{num}</div><div class="cn">{label}{tag}</div></div></div>'
        else:
            row += '<div></div>'
    html += row + '</div>'
html += ('<div class="sec" style="margin-top:28px">What happens to people who already have some</div>'
         '<div class="p" style="max-width:1300px">Unlocks are stored by id and never taken back, and XP already paid stays paid. '
         'Where a threshold drops (Streak IV was a year, now 60 days), people who already qualify unlock it on their next workout and see the strike. '
         'Where one rises (Volume I was 10k), those who already have it keep it. New tiers unlock the same way as everything else, on the next finished workout.</div>')
html += "</div>" + gen.TAIL
open(os.path.join(OUT, "TierLadder8.dc.html"), "w").write(html)
print("ok")
