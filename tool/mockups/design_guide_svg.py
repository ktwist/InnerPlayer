#!/usr/bin/env python3
"""InnerPlayer design guide (dark appearance) as an editable SVG for Affinity.

Measured from Sources/InnerPlayer/DeckViews.swift, Views.swift at commit 3111935.
Next time: git diff 3111935 -- Sources/InnerPlayer/DeckViews.swift Sources/InnerPlayer/Views.swift
System colours are macOS dark-mode approximations (SwiftUI resolves them at runtime).

Run: python3 tool/mockups/design_guide_svg.py  -> tool/mockups/design_guide.svg
"""
import math, os, random

# ---- data the user may change -------------------------------------------------
PALETTE = [  # (role, hex, note)
    ("deck-a", "#0A84FF", "Deck A  .blue"),
    ("deck-b", "#FF9F0A", "Deck B  .orange / CUE / Q"),
    ("wave-low", "#2E73FF", "WaveColors.low"),
    ("wave-mid", "#FF9E2E", "WaveColors.mid"),
    ("wave-high", "#FFFFFF", "WaveColors.high"),
    ("downbeat", "#FF453A", "downbeat tick  systemRed"),
    ("window", "#1E1E1E", "windowBackground"),
    ("control", "#5A5A5A", "controlColor (caps, knob body)"),
    ("label", "#FFFFFF", "primary label"),
    ("secondary", "#98989D", "secondary (tracks @20%)"),
]
TYPE = [  # (sample, family, size, weight, use)
    ("12:34.5", "SF Pro Rounded", 20, 600, "deck time, monospaced digits"),
    ("A", "SF Pro Rounded", 13, 800, "deck letter"),
    ("CUE  SYNC", "SF Pro Rounded", 10, 700, "deck buttons"),
    ("H  M  L  VOL", "SF Pro Rounded", 9, 700, "knob captions"),
    ("Track Title", "SF Pro", 16, 600, "inspector title (.title3)"),
    ("Artist – Remix", "SF Pro", 13, 400, ".callout"),
    ("FOLDERS", "SF Pro", 10, 600, "pane header (.caption semibold)"),
    ("128.00 BPM  +2.4%", "SF Pro", 10, 500, "waveform overlay, monospaced"),
]
KNOB_VALUES = [("VOL", 0.9, False, "#0A84FF", 34), ("EQ H", 0.5, True, "#0A84FF", 36),
               ("EQ M", 0.72, True, "#0A84FF", 36), ("EQ L", 0.2, True, "#FF9F0A", 36)]
FADER_A, FADER_B, PITCH, XFADE = 0.8, 0.55, 0.35, -0.3

# ---- measured constants -------------------------------------------------------
W, H = 1200, 940
BG, PANEL, TEXT, SEC = "#1E1E1E", "#262626", "#FFFFFF", "#98989D"
CONTROL = "#5A5A5A"
FONT = "SF Pro, -apple-system, Helvetica Neue, sans-serif"
ROUND = "SF Pro Rounded, SF Pro, -apple-system, sans-serif"
col = {r: h for r, h, _ in PALETTE}

out = []
def a(s): out.append(s)
def text(x, y, s, size=11, weight=400, fill=TEXT, fam=FONT, anchor="start", op=1, id_=None):
    i = f' id="{id_}"' if id_ else ""
    a(f'<text{i} x="{x}" y="{y}" font-family="{fam}" font-size="{size}" font-weight="{weight}" '
      f'fill="{fill}" fill-opacity="{op}" text-anchor="{anchor}">{s}</text>')
def section(x, y, title):
    text(x, y, title.upper(), 11, 700, SEC, id_=None)
    a(f'<rect x="{x}" y="{y+8}" width="{W-2*x}" height="1" fill="{SEC}" fill-opacity="0.25"/>')
def cap(x, y, w, h, stripe, vertical_stripe=False, gid="cap"):
    a(f'<g id="{gid}"><rect x="{x}" y="{y+1}" width="{w}" height="{h}" rx="3" fill="#000" fill-opacity="0.3"/>'
      f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="3" fill="{CONTROL}"/>')
    if vertical_stripe:
        a(f'<rect x="{x+w/2-1}" y="{y}" width="2" height="{h}" fill="{stripe}" fill-opacity="0.6"/></g>')
    else:
        a(f'<rect x="{x}" y="{y+h/2-1}" width="{w}" height="2" fill="{stripe}"/></g>')

a(f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}">')
a(f'<defs><linearGradient id="xf" x1="0" x2="1"><stop offset="0" stop-color="{col["deck-a"]}" stop-opacity="0.6"/>'
  f'<stop offset="0.5" stop-color="{SEC}" stop-opacity="0.2"/><stop offset="1" stop-color="{col["deck-b"]}" stop-opacity="0.6"/></linearGradient></defs>')
a(f'<rect id="background" width="{W}" height="{H}" fill="{BG}"/>')
text(40, 56, "InnerPlayer", 28, 700, fam=ROUND, id_="title")
text(40, 80, "Design guide · dark appearance · measured from DeckViews.swift / Views.swift @ 3111935", 12, 400, SEC)

# ---- colours
section(40, 120, "Colour")
a('<g id="swatches">')
for i, (role, hx, note) in enumerate(PALETTE):
    x, y = 40 + (i % 5) * 224, 146 + (i // 5) * 74
    a(f'<g id="swatch-{role}"><rect id="colour" x="{x}" y="{y}" width="48" height="48" rx="8" fill="{hx}" '
      f'stroke="#FFFFFF" stroke-opacity="0.15"/>')
    text(x + 60, y + 18, role, 12, 600); text(x + 60, y + 34, hx, 11, 400, SEC); text(x + 60, y + 48, note, 9, 400, SEC)
    a('</g>')
a('</g>')

# ---- typography
section(40, 316, "Typography")
a('<g id="type">')
for i, (s, fam, size, wt, use) in enumerate(TYPE):
    x, y = 40 + (i % 2) * 560, 352 + (i // 2) * 36
    f = ROUND if "Rounded" in fam else FONT
    text(x, y, s, size, wt, fam=f, id_=f"type-{i}")
    text(x + 200, y, f"{fam} {size}/{wt} — {use}", 10, 400, SEC)
a('</g>')

# ---- controls
section(40, 512, "Controls")
def deck_button(x, y, label, color, lit, minw=34, icon=None, gid="btn"):
    w = max(minw, 8 * len(label or "") * 0.75 + 12) + 8
    a(f'<g id="{gid}">')
    if lit:
        a(f'<rect x="{x}" y="{y}" width="{w}" height="24" rx="6" fill="{color}"/>')
    else:
        a(f'<rect x="{x+.5}" y="{y+.5}" width="{w-1}" height="23" rx="6" fill="{color}" fill-opacity="0.12" '
          f'stroke="{color}" stroke-opacity="0.5"/>')
    fg = "#FFFFFF" if lit else color
    if icon == "play":
        cx, cy = x + w / 2, y + 12
        a(f'<path d="M{cx-4},{cy-6} L{cx+6},{cy} L{cx-4},{cy+6} Z" fill="{fg}"/>')
    else:
        text(x + w / 2, y + 16, label, 10, 700, fg, ROUND, "middle")
    a('</g>'); return w
x = 40; y = 540
for lbl, c, lit, ic in [("CUE", col["deck-b"], False, None), ("", col["deck-a"], False, "play"),
                        ("", col["deck-a"], True, "play"), ("SYNC", col["deck-a"], False, None),
                        ("SYNC", col["deck-a"], True, None), ("Q", col["deck-b"], False, None)]:
    x += deck_button(x, y, lbl, c, lit, 18 if lbl == "Q" else 34, ic, f"btn-{lbl or 'play'}-{'on' if lit else 'off'}") + 8
text(40, y + 42, "DeckButton  h24 · r6 · unlit: 12% fill + 50% stroke · lit: solid, white glyph", 10, 400, SEC)
# column badges
bx = 520
for name, c, state in [("A", col["deck-a"], "idle"), ("A", col["deck-a"], "loaded"), ("A", col["deck-a"], "playing"),
                       ("B", col["deck-b"], "loaded"), ("B", col["deck-b"], "playing")]:
    fill, fop, fg, gop = (SEC, 0.07, SEC, 0.35) if state == "idle" else ((c, 0.18, c, 1) if state == "loaded" else (c, 1, "#FFFFFF", 1))
    a(f'<g id="badge-{name}-{state}"><rect x="{bx}" y="{y+3}" width="18" height="18" rx="4" fill="{fill}" fill-opacity="{fop}"/>')
    text(bx + 9, y + 16, name, 10, 800, fg, ROUND, "middle", gop); a('</g>'); bx += 26
text(520, y + 42, "DeckColumnBadge  18×18 · r4 · idle / loaded / playing", 10, 400, SEC)

# knobs
def knob(cx, cy, v, bipolar, color, s, label, gid):
    lw = 2.5 if s < 30 else 3; r = s / 2
    def arc(t0, t1, stroke, op):
        if t1 - t0 < 1e-3: return
        a0, a1 = math.radians(135 + 360 * t0), math.radians(135 + 360 * t1)
        large = 1 if (t1 - t0) * 360 > 180 else 0
        a(f'<path d="M{cx+r*math.cos(a0):.2f},{cy+r*math.sin(a0):.2f} A{r},{r} 0 {large} 1 '
          f'{cx+r*math.cos(a1):.2f},{cy+r*math.sin(a1):.2f}" fill="none" stroke="{stroke}" stroke-opacity="{op}" '
          f'stroke-width="{lw}" stroke-linecap="round"/>')
    a(f'<g id="{gid}">')
    arc(0, 0.75, SEC, 0.25)
    t0, t1 = (min(.375, .75 * v), max(.375, .75 * v)) if bipolar else (0, .75 * v)
    arc(t0, t1, color, 1)
    br = r - 6
    a(f'<circle cx="{cx}" cy="{cy+1}" r="{br}" fill="#000" fill-opacity="0.35"/>'
      f'<circle cx="{cx}" cy="{cy}" r="{br}" fill="{CONTROL}" stroke="#000" stroke-opacity="0.25" stroke-width="0.5"/>')
    ang = math.radians(-135 + 270 * v)
    p0, p1 = 0.06 * s, 0.28 * s
    a(f'<line x1="{cx+p0*math.sin(ang):.2f}" y1="{cy-p0*math.cos(ang):.2f}" x2="{cx+p1*math.sin(ang):.2f}" '
      f'y2="{cy-p1*math.cos(ang):.2f}" stroke="{TEXT}" stroke-opacity="0.85" stroke-width="2.5" stroke-linecap="round"/>')
    text(cx, cy + r + 13, label, 9, 700, SEC, ROUND, "middle"); a('</g>')
kx = 60
for lbl, v, bip, c, s in KNOB_VALUES:
    knob(kx, 640, v, bip, c, s, lbl, f"knob-{lbl.replace(' ', '-').lower()}"); kx += 64
text(40, 690, "RotaryKnob  270° arc (7:30→4:30) · EQ bipolar from 12 o'clock · size 34 / 36", 10, 400, SEC)

# faders
def vfader(x, y, h, v, color, gid, capw=22):
    travel = h - 10; cy = y + 5 + travel * (1 - v)
    a(f'<g id="{gid}"><rect x="{x+11}" y="{y+5}" width="4" height="{h-10}" rx="2" fill="{SEC}" fill-opacity="0.2"/>'
      f'<rect x="{x+11}" y="{cy}" width="4" height="{y+h-5-cy}" rx="2" fill="{color}" fill-opacity="0.8"/>')
    cap(x + 13 - capw / 2, cy - 5, capw, 10, color, gid=f"{gid}-cap"); a('</g>')
vfader(380, 595, 90, FADER_A, col["deck-a"], "fader-a")
vfader(420, 595, 90, FADER_B, col["deck-b"], "fader-b")
# pitch fader
px, py, ph = 480, 595, 90; mid = py + ph / 2; travel = ph - 10; cy = py + 5 + travel * (1 - PITCH) / 2
a(f'<g id="pitch-fader"><rect x="{px+11}" y="{py+5}" width="4" height="{ph-10}" rx="2" fill="{SEC}" fill-opacity="0.2"/>'
  f'<rect x="{px+6}" y="{mid}" width="14" height="1" fill="{SEC}" fill-opacity="0.6"/>'
  f'<rect x="{px+11}" y="{min(cy, mid)}" width="4" height="{abs(cy-mid)}" rx="2" fill="{col["deck-a"]}" fill-opacity="0.8"/>')
text(px - 4, py + 8, "+", 8, 700, SEC); text(px - 4, py + ph - 2, "−", 8, 700, SEC)
cap(px + 1, cy - 5, 24, 10, col["deck-a"], gid="pitch-cap"); a('</g>')
text(380, 705, "VerticalFader 26×90 · cap 22×10   PitchFader cap 24×10, fill from 0%", 10, 400, SEC)
# crossfader
cx0, cw, cyc = 640, 240, 640; xx = cx0 + cw * (XFADE + 1) / 2
a(f'<g id="crossfader"><rect x="{cx0}" y="{cyc-2}" width="{cw}" height="4" rx="2" fill="url(#xf)"/>'
  f'<rect x="{cx0+cw/2}" y="{cyc-5}" width="1" height="10" fill="{SEC}" fill-opacity="0.5"/>')
cap(xx - 6, cyc - 11, 12, 22, TEXT, True, "crossfader-cap"); a('</g>')
text(640, 690, "Crossfader h24 · A→B gradient · cap 12×22", 10, 400, SEC)
# nudge
for i, (pressed, d) in enumerate([(False, "M3,-5 L-2,0 L3,5"), (True, "M-3,-5 L2,0 L-3,5")]):
    nx = 940 + i * 30
    a(f'<g id="nudge-{"on" if pressed else "off"}"><rect x="{nx}" y="628" width="22" height="24" rx="6" '
      f'fill="{col["deck-a"] if pressed else SEC}" fill-opacity="{1 if pressed else 0.12}"/>'
      f'<path transform="translate({nx+11},640)" d="{d}" fill="none" stroke="{"#FFF" if pressed else SEC}" '
      f'stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/></g>')
text(940, 690, "NudgeButton 22×24", 10, 400, SEC)

# ---- waveforms
section(40, 740, "Waveforms")
random.seed(4)
def bands(n):
    L, M, Hh = [], [], []
    for i in range(n):
        beat = 1 if i % 16 < 3 else 0.35
        env = 0.4 + 0.6 * abs(math.sin(i / 60))
        L.append(min(1, env * beat * random.uniform(.7, 1))); M.append(env * random.uniform(.3, .8)); Hh.append(env * random.uniform(.2, .6))
    return L, M, Hh
def draw_bands(x, y, w, h, gid, n):
    L, M, Hh = bands(n); mid = y + h / 2; cols = int(w / 2)
    a(f'<g id="{gid}"><rect x="{x}" y="{y}" width="{w}" height="{h}" rx="6" fill="#000" fill-opacity="0.35"/>')
    for name, data, sc, c, op in [("bass", L, 1, col["wave-low"], 1), ("mids", M, .7, col["wave-mid"], .9),
                                  ("highs", Hh, .4, col["wave-high"], .85)]:
        d = []
        for c_ in range(cols):
            v = data[int(c_ * n / cols)]; half = max(.5, v * (h / 2 - 1) * sc)
            d.append(f"M{x+c_*2},{mid-half:.1f}h1.5v{2*half:.1f}h-1.5z")
        a(f'<path id="{gid}-{name}" d="{"".join(d)}" fill="{c}" fill-opacity="{op}"/>')
    a('</g>')
# beat strip
sx, sy, sw, sh = 40, 768, 1120, 60
draw_bands(sx, sy, sw, sh, "beat-strip", 560)
a(f'<rect id="played-shade" x="{sx}" y="{sy}" width="{sw/2}" height="{sh}" rx="6" fill="#000" fill-opacity="0.3"/>')
beat = sw / 8 / 2.1333  # 128 BPM over 8 s span
lines, downs, ticks = [], [], []
k = 0; bx = sx + 18
while bx < sx + sw:
    (downs if k % 4 == 0 else lines).append(f"M{bx:.1f},{sy}v{sh}")
    if k % 4 == 0: ticks.append(f"M{bx-4:.1f},{sy}h8l-4,6z")
    bx += beat; k += 1
a(f'<path id="beat-lines" d="{"".join(lines)}" stroke="#FFF" stroke-opacity="0.22" stroke-width="1"/>')
a(f'<path id="downbeat-lines" d="{"".join(downs)}" stroke="#FFF" stroke-opacity="0.75" stroke-width="1.5"/>')
a(f'<path id="downbeat-ticks" d="{"".join(ticks)}" fill="{col["downbeat"]}"/>')
a(f'<path id="cue-marker" d="M{sx+300},{sy+sh}l-5,-7h10z" fill="{col["deck-b"]}"/>')
a(f'<rect id="playhead" x="{sx+sw/2-1}" y="{sy}" width="2" height="{sh}" fill="#FFF"/>')
text(sx + 8, sy + 14, "A", 10, 800, col["deck-a"], ROUND)
# overview
draw_bands(40, 846, 1120, 46, "overview", 1400)
text(40, 912, "Beat strip: 8 s span, centre playhead, beat 22% / downbeat 75% white, red downbeat ticks, played 30% shade.   "
     "Overview: Canvas, 2 pt columns, bass ×1.0 · mids ×0.7 · highs ×0.4.", 10, 400, SEC)
a('</svg>')

path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "design_guide.svg")
open(path, "w").write("\n".join(out))
print(path)
