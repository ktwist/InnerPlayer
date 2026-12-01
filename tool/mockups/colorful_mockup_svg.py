#!/usr/bin/env python3
"""Colour round 2 mockup: built (key pills, meters, art glow) + proposed (Rekordbox colour tags,
beat pulse, BPM tint, themes). Sizes from DeckViews.swift / Views.swift / Colorful.swift on colorful-ui.

Run: python3 tool/mockups/colorful_mockup_svg.py -> tool/mockups/colorful_mockup.svg
"""
import colorsys, math, os, random
from xml.sax.saxutils import escape

# ---- data the user may change -------------------------------------------------
DECK_A = dict(title="Night Drive (Extended Mix)", artist="Lumen Park", bpm=124.00, key="8A", art="#C2410C", beat=0)
DECK_B = dict(title="Glass Hours", artist="Ora Vale", bpm=126.00, key="9A", art="#7C3AED", beat=2)
TRACKS = [  # title, artist, bpm, key, rekordbox colour, deck
    ("Night Drive (Extended Mix)", "Lumen Park", 124, "8A", "orange", "A"),
    ("Glass Hours", "Ora Vale", 126, "9A", "purple", "B"),
    ("Low Tide", "Mareen", 122, "8B", None, None),
    ("Signal Fires", "Kito & Rhea", 128, "7A", "red", None),
    ("Moss", "Fenwick", 118, "3A", "green", None),
    ("Paper Planets", "Ilse Moor", 132, "10B", "aqua", None),
    ("Undertow (Dub)", "Saro", 120, "8A", "blue", None),
    ("Halcyon", "Nadia Brook", 138, "12A", "yellow", None),
    ("Satellites", "Ove", 126, "9B", "pink", None),
]
RB_COLOURS = {"pink": "#FF5BC8", "red": "#FF3B30", "orange": "#FF9500", "yellow": "#FFD60A",
              "green": "#34C759", "aqua": "#30D5E0", "blue": "#0A84FF", "purple": "#AF52DE"}
THEMES = [  # name, window, panel, deck A, deck B, note
    ("Graphite (now)", "#1E1E1E", "#262626", "#0A84FF", "#FF9F0A", "system greys"),
    ("Midnight", "#0F1424", "#161D33", "#22D3EE", "#F472B6", "navy, cyan / pink"),
    ("Aubergine", "#1A1220", "#24182D", "#A78BFA", "#FBBF24", "plum, violet / amber"),
]

# ---- measured / derived -------------------------------------------------------
W, H = 1320, 900
TEXT, SEC = "#FFFFFF", "#98989D"
CONTROL = "#5A5A5A"
FONT = "SF Pro, -apple-system, Helvetica Neue, sans-serif"
ROUND = "SF Pro Rounded, SF Pro, -apple-system, sans-serif"
NEW = "#34C759"

out = []
def a(s): out.append(s)
def text(x, y, s, size=11, weight=400, fill=TEXT, fam=FONT, anchor="start", op=1):
    a(f'<text x="{x}" y="{y}" font-family="{fam}" font-size="{size}" font-weight="{weight}" fill="{fill}" '
      f'fill-opacity="{op}" text-anchor="{anchor}">{escape(str(s))}</text>')
def hsb(h, s, b):
    r, g, bb = colorsys.hsv_to_rgb(h % 1, s, b); return "#%02X%02X%02X" % (int(r*255), int(g*255), int(bb*255))
def camelot_colour(code):
    n, minor = int(code[:-1]), code[-1] == "A"
    return hsb((n - 1) / 12 + 0.42, 0.72 if minor else 0.5, 0.92 if minor else 1)
def bpm_colour(bpm):  # proposed: 110 cool blue -> 140 hot red
    t = max(0, min(1, (bpm - 110) / 30)); return hsb(0.58 - 0.58 * t, 0.6, 1)
def pill(x, y, code, size=10):
    w = 8 + len(code) * size * 0.62
    a(f'<rect x="{x}" y="{y}" width="{w:.1f}" height="{size+5}" rx="{(size+5)/2}" fill="{camelot_colour(code)}"/>')
    text(x + w / 2, y + size + 1, code, size, 700, "#000", FONT, "middle", 0.8); return w
def badge(x, y, n, label):  # numbered annotation
    a(f'<g id="note-{n}"><circle cx="{x}" cy="{y}" r="9" fill="{NEW if label else SEC}"/>')
    text(x, y + 4, str(n), 10, 800, "#000", ROUND, "middle"); a('</g>')

def waveform(x, y, w, h, seed, gid, dim_until=None):
    random.seed(seed); mid = y + h / 2
    a(f'<g id="{gid}">')
    for name, sc, c, op in [("bass", 1, "#2E73FF", 1), ("mids", .7, "#FF9E2E", .9), ("highs", .4, "#FFFFFF", .85)]:
        d = []
        for i in range(int(w / 2)):
            v = (0.35 + 0.65 * abs(math.sin(i / 23 + seed))) * random.uniform(.5, 1) * (1 if i % 8 < 2 or name != "bass" else .55)
            half = max(.5, v * (h / 2 - 1) * sc); d.append(f"M{x+i*2},{mid-half:.1f}h1.5v{2*half:.1f}h-1.5z")
        a(f'<path d="{"".join(d)}" fill="{c}" fill-opacity="{op}"/>')
    a('</g>')

def deck(x, y, w, d, colour, name, active, panel, pulse_on):
    h = 150
    a(f'<g id="deck-{name}">')
    a(f'<defs><linearGradient id="glow-{name}" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="{d["art"]}" '
      f'stop-opacity="{0.32 if active else 0.2}"/><stop offset="1" stop-color="{d["art"]}" stop-opacity="0.02"/></linearGradient></defs>')
    a(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="10" fill="{panel}"/>')
    a(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="10" fill="{colour}" fill-opacity="{0.07 if active else 0.03}"/>')
    a(f'<rect id="art-glow-{name}" x="{x}" y="{y}" width="{w}" height="{h}" rx="10" fill="url(#glow-{name})"/>')
    a(f'<rect x="{x+.5}" y="{y+.5}" width="{w-1}" height="{h-1}" rx="10" fill="none" stroke="{colour}" '
      f'stroke-opacity="{0.45 if active else 0.12}"/>')
    # beat pulse: deck letter with glow ring on the downbeat
    bx, by = x + 10, y + 10
    if pulse_on:
        a(f'<rect id="pulse-{name}" x="{bx-4}" y="{by-4}" width="30" height="30" rx="8" fill="none" stroke="{colour}" stroke-width="2" stroke-opacity="0.55"/>')
    a(f'<rect x="{bx}" y="{by}" width="22" height="22" rx="5" fill="{colour}"/>')
    text(bx + 11, by + 16, name, 13, 800, "#FFF", ROUND, "middle")
    # beat dots (4 per bar), current lit
    for i in range(4):
        on = i == d["beat"]
        a(f'<circle cx="{bx+4+i*5}" cy="{by+30}" r="1.6" fill="{colour if on else SEC}" fill-opacity="{1 if on else .35}"/>')
    a(f'<rect x="{x+42}" y="{y+10}" width="40" height="40" rx="4" fill="{d["art"]}"/>'
      f'<circle cx="{x+62}" cy="{y+30}" r="11" fill="#000" fill-opacity="0.25"/>')
    text(x + 92, y + 26, d["title"], 13, 600); text(x + 92, y + 42, d["artist"], 10, 400, SEC)
    # BPM tinted + key pill
    text(x + w - 54, y + 30, f'{d["bpm"]:.2f}', 20, 600, bpm_colour(d["bpm"]), ROUND, "end")
    pill(x + w - 82, y + 38, d["key"])
    # pitch fader stub
    a(f'<rect x="{x+w-30}" y="{y+22}" width="4" height="90" rx="2" fill="{SEC}" fill-opacity="0.2"/>'
      f'<rect x="{x+w-40}" y="{y+62}" width="24" height="10" rx="3" fill="{CONTROL}"/><rect x="{x+w-40}" y="{y+66}" width="24" height="2" fill="{colour}"/>')
    waveform(x + 10, y + 62, w - 62, 46, 3 if name == "A" else 7, f"overview-{name}")
    a(f'<rect x="{x+10}" y="{y+62}" width="{(w-62)*0.38}" height="46" fill="#000" fill-opacity="0.3"/>')
    # buttons
    bx2 = x + 10
    for lbl, c, lit in [("CUE", "#FF9F0A", False), ("▶", "#30D158", True), ("SYNC", colour, name == "B")]:
        bw = 42
        if lit: a(f'<rect x="{bx2}" y="{y+118}" width="{bw}" height="24" rx="6" fill="{c}"/>')
        else: a(f'<rect x="{bx2+.5}" y="{y+118.5}" width="{bw-1}" height="23" rx="6" fill="{c}" fill-opacity="0.12" stroke="{c}" stroke-opacity="0.5"/>')
        text(bx2 + bw / 2, y + 134, lbl, 10, 700, "#FFF" if lit else c, ROUND, "middle"); bx2 += bw + 8
    a('</g>')

def meter(x, y, h, level, peak):
    n, gap = 16, 1; sh = (h - gap * (n - 1)) / n
    for i in range(n):
        db = -48 * (1 - (i + 1) / n)
        c = "#FF453A" if db > -3 else "#FFD133" if db > -12 else "#33D966"
        on = i < round(level * n) or i == round(peak * n) - 1
        a(f'<rect x="{x}" y="{y + h - (i+1)*sh - i*gap:.1f}" width="4" height="{sh:.1f}" rx="1" fill="{c}" fill-opacity="{1 if on else .13}"/>')

def knob(cx, cy, v, colour, s=30):
    r = s / 2
    def arc(t0, t1, stroke, op):
        if t1 - t0 < 1e-3: return
        a0, a1 = math.radians(135 + 360 * t0), math.radians(135 + 360 * t1)
        a(f'<path d="M{cx+r*math.cos(a0):.1f},{cy+r*math.sin(a0):.1f} A{r},{r} 0 {1 if (t1-t0)*360 > 180 else 0} 1 '
          f'{cx+r*math.cos(a1):.1f},{cy+r*math.sin(a1):.1f}" fill="none" stroke="{stroke}" stroke-opacity="{op}" stroke-width="3" stroke-linecap="round"/>')
    arc(0, .75, SEC, .25); arc(min(.375, .75*v), max(.375, .75*v), colour, 1)
    a(f'<circle cx="{cx}" cy="{cy}" r="{r-6}" fill="{CONTROL}"/>')
    ang = math.radians(-135 + 270 * v)
    a(f'<line x1="{cx}" y1="{cy}" x2="{cx+0.28*s*math.sin(ang):.1f}" y2="{cy-0.28*s*math.cos(ang):.1f}" stroke="#FFF" stroke-width="2.5" stroke-linecap="round"/>')

def mixer(x, y, ca, cb, panel):
    w, h = 230, 150
    a(f'<g id="mixer"><rect x="{x}" y="{y}" width="{w}" height="{h}" rx="10" fill="{panel}"/>'
      f'<rect x="{x+.5}" y="{y+.5}" width="{w-1}" height="{h-1}" rx="10" fill="none" stroke="#FFF" stroke-opacity="0.08"/>')
    for i, v in enumerate([.6, .5, .3]):
        knob(x + 24, y + 30 + i * 44, v, ca); knob(x + w - 24, y + 30 + i * 44, [.5, .7, .5][i], cb)
    for fx, c, v, lv, pk, side in [(x + 62, ca, .85, .78, .86, 1), (x + w - 88, cb, .6, .62, .7, -1)]:
        a(f'<rect x="{fx+11}" y="{y+20}" width="4" height="80" rx="2" fill="{SEC}" fill-opacity="0.2"/>'
          f'<rect x="{fx+11}" y="{y+20+80*(1-v)}" width="4" height="{80*v}" rx="2" fill="{c}" fill-opacity="0.8"/>'
          f'<rect x="{fx+2}" y="{y+15+80*(1-v)}" width="22" height="10" rx="3" fill="{CONTROL}"/>'
          f'<rect x="{fx+2}" y="{y+19+80*(1-v)}" width="22" height="2" fill="{c}"/>')
        meter(fx + (29 if side == 1 else -7), y + 20, 80, lv, pk)
    knob(x + w / 2, y + 58, .9, "#0A84FF", 32)
    a(f'<rect x="{x+60}" y="{y+124}" width="{w-120}" height="4" rx="2" fill="{SEC}" fill-opacity="0.3"/>'
      f'<rect x="{x+w/2-6-14}" y="{y+115}" width="12" height="22" rx="3" fill="{CONTROL}"/></g>')

def track_list(x, y, w, ca, cb, panel):
    a(f'<g id="track-list"><rect x="{x}" y="{y}" width="{w}" height="{36 + 26*len(TRACKS)}" rx="8" fill="{panel}"/>')
    cols = [("", 30), ("", 26), ("", 26), ("Title", 300), ("Artist", 200), ("BPM", 70), ("Key", 60), ("Time", 60)]
    cx = x + 12
    for name, cw in cols:
        text(cx, y + 22, name, 11, 600, SEC); cx += cw
    for i, (title, artist, bpm, key, rb, deckname) in enumerate(TRACKS):
        ry = y + 36 + i * 26
        if i % 2: a(f'<rect x="{x}" y="{ry}" width="{w}" height="26" fill="#FFF" fill-opacity="0.03"/>')
        if rb: a(f'<rect id="rb-stripe-{i}" x="{x}" y="{ry+3}" width="3" height="20" rx="1.5" fill="{RB_COLOURS[rb]}"/>')
        cx = x + 12
        random.seed(i); a(f'<rect x="{cx}" y="{ry+3}" width="20" height="20" rx="3" fill="{hsb(random.random(), .55, .7)}"/>'); cx += 30
        for dn, dc in [("A", ca), ("B", cb)]:
            loaded = deckname == dn
            a(f'<rect x="{cx}" y="{ry+4}" width="18" height="18" rx="4" fill="{dc if loaded else SEC}" fill-opacity="{1 if loaded else .07}"/>')
            text(cx + 9, ry + 17, dn, 10, 800, "#FFF" if loaded else SEC, ROUND, "middle", 1 if loaded else .35); cx += 26
        text(cx, ry + 17, title, 12); cx += 300
        text(cx, ry + 17, artist, 12, 400, SEC); cx += 200
        text(cx, ry + 17, f"{bpm:.2f}", 12, 600, bpm_colour(bpm), FONT); cx += 70
        pill(cx, ry + 5, key); cx += 60
        text(cx, ry + 17, f"{5 + i % 3}:{(17*i) % 60:02d}", 12, 400, SEC)
    a('</g>')

# ---- page
a(f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}">')
a(f'<rect id="background" width="{W}" height="{H}" fill="#141414"/>')
text(40, 50, "InnerPlayer · colour round 2", 26, 700, fam=ROUND)
text(40, 74, "Grey numbers: built on colorful-ui.  Green numbers: proposed.", 12, 400, SEC)

T = THEMES[0]
a(f'<rect id="window" x="30" y="96" width="{W-60}" height="466" rx="12" fill="{T[1]}" stroke="#FFF" stroke-opacity="0.08"/>')
deck(46, 112, 500, DECK_A, T[3], "A", True, T[2], True)
mixer(556, 112, T[3], T[4], T[2])
deck(796, 112, 478, DECK_B, T[4], "B", False, T[2], False)
track_list(46, 276, W - 92, T[3], T[4], T[2])

# annotations
for n, x, y, built in [(1, 497, 158, True), (2, 600, 270, True), (3, 534, 250, True),
                       (4, 76, 120, False), (5, 455, 120, False), (6, 54, 318, False), (7, 676, 290, False)]:
    badge(x, y, n, not built)
notes = [
    (1, True, "Key pill: Camelot code, coloured round the wheel (deck + Key column)"),
    (2, True, "Level meters beside the channel faders, after EQ, 1 s peak hold"),
    (3, True, "Deck glows in the cover's main colour"),
    (4, False, "Beat pulse: ring flashes on the downbeat, 4 dots show the beat in the bar"),
    (5, False, "BPM tint: cool blue (110) → hot red (140), on the deck and in a new BPM column"),
    (6, False, "Rekordbox colour tag as a stripe at the row's left edge"),
    (7, False, "New BPM column (sortable, with Key → harmonic + tempo matching)"),
]
for i, (n, built, s) in enumerate(notes):
    x, y = 46 + (i % 2) * 640, 592 + (i // 2) * 24
    badge(x + 9, y - 4, n, not built); text(x + 26, y, s, 12, 400, TEXT if not built else SEC)

# themes
text(40, 700, "THEMES (proposed, switchable in Settings)", 11, 700, SEC)
for i, (name, win, panel, ca, cb, note) in enumerate(THEMES):
    x, y, w = 40 + i * 420, 714, 400
    a(f'<g id="theme-{name.split()[0].lower()}"><rect x="{x}" y="{y}" width="{w}" height="170" rx="10" fill="{win}" stroke="#FFF" stroke-opacity="0.1"/>')
    for j, (dn, c) in enumerate([("A", ca), ("B", cb)]):
        dx = x + 12 + j * 192
        a(f'<rect x="{dx}" y="{y+12}" width="184" height="96" rx="8" fill="{panel}"/>'
          f'<rect x="{dx+.5}" y="{y+12.5}" width="183" height="95" rx="8" fill="{c}" fill-opacity="0.06" stroke="{c}" stroke-opacity="0.4"/>'
          f'<rect x="{dx+10}" y="{y+22}" width="20" height="20" rx="5" fill="{c}"/>')
        text(dx + 20, y + 36, dn, 12, 800, "#FFF", ROUND, "middle")
        waveform(dx + 10, y + 52, 164, 30, 11 + j, f"theme-{i}-wave-{dn}")
        for k, (lbl, lit) in enumerate([("SYNC", j == 1), ("CUE", False)]):
            bx = dx + 10 + k * 50
            if lit: a(f'<rect x="{bx}" y="{y+86}" width="44" height="16" rx="5" fill="{c}"/>')
            else: a(f'<rect x="{bx}" y="{y+86}" width="44" height="16" rx="5" fill="{c}" fill-opacity="0.12" stroke="{c}" stroke-opacity="0.5"/>')
            text(bx + 22, y + 98, lbl, 9, 700, "#FFF" if lit else c, ROUND, "middle")
    for k, sw in enumerate([win, panel, ca, cb]):
        a(f'<rect id="swatch-{i}-{k}" x="{x+12+k*30}" y="{y+120}" width="24" height="24" rx="5" fill="{sw}" stroke="#FFF" stroke-opacity="0.2"/>')
    text(x + 140, y + 132, name, 14, 700); text(x + 140, y + 150, note, 11, 400, SEC)
    a('</g>')
a('</svg>')

path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "colorful_mockup.svg")
open(path, "w").write("\n".join(out)); print(path)
