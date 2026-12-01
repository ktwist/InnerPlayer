#!/usr/bin/env python3
"""Analog VU meter mockups for the Player row (right end: deck edge | VU | volume knob).

Style from Sources/InnerPlayer/Neumorphic.swift: graphite surfaces, light from the top left at 45°,
small radii, glow only on the needle. Each variant is a group `vu-<name>`. Real VU spacing: needle
deflection ∝ voltage, −20 … +3 VU (0 VU at ~69 %).
Run: python3 tool/mockups/player_vu_svg.py  -> tool/mockups/player_vu.svg
"""
import math
from pathlib import Path

# --- data -------------------------------------------------------------------
LEVEL_DB = -4.0          # needle position for the mockup (VU)
LEVEL_R_DB = -6.5        # right channel in the stereo variant
VARIANTS = ["single", "stereo", "above-knob"]

# --- measured / palette (Graphite dark, as in the app) ------------------------
BG, SURFACE, LIGHT, DARK, WELL = "#2C2C2E", "#3D3D3F", "#58585C", "#141416", "#262628"
TEXT, SEC, TER, RED = "#F2F2F7", "#98989F", "#5C5C61", "#FF453A"
DECK_H, KNOB = 146, 134
ROW, GAP, TOP = 200, 16, 30
W = 760
H = TOP + len(VARIANTS) * ROW
SCALE_MARKS = [-20, -10, -7, -5, -3, -2, -1, 0, 1, 2, 3]
LABELED = {-20: "20", -10: "10", -7: "7", -5: "5", -3: "3", -1: "1", 0: "0", 1: "+1", 2: "+2", 3: "+3"}
SWEEP = 96               # degrees of needle travel

out, defs = [], []
n = [0]


def nid(p):
    n[0] += 1
    return f"{p}{n[0]}"


def blur(std):
    f = nid("b")
    defs.append(f'<filter id="{f}" x="-50%" y="-50%" width="200%" height="200%"><feGaussianBlur stdDeviation="{std}"/></filter>')
    return f


def diag(c0, c1):
    """45° gradient (top left → bottom right)."""
    g = nid("g")
    defs.append(f'<linearGradient id="{g}" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="{c0}"/>'
                f'<stop offset="1" stop-color="{c1}"/></linearGradient>')
    return f"url(#{g})"


def raised(x, y, w, h, r, id_, depth=1.0):
    out.append(f'<g id="{id_}">')
    out.append(f'<rect x="{x + 4 * depth}" y="{y + 4 * depth}" width="{w}" height="{h}" rx="{r}" fill="{DARK}" opacity="0.8" filter="url(#{blur(5 * depth)})"/>')
    out.append(f'<rect x="{x - 3 * depth}" y="{y - 3 * depth}" width="{w}" height="{h}" rx="{r}" fill="{LIGHT}" opacity="0.35" filter="url(#{blur(4 * depth)})"/>')
    out.append(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}" fill="{diag(LIGHT, SURFACE)}"/>')
    out.append(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}" fill="{SURFACE}" opacity="0.75"/>')
    out.append('</g>')


def inset(x, y, w, h, r, id_):
    out.append(f'<g id="{id_}">')
    out.append(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}" fill="{diag(DARK, WELL)}"/>')
    out.append(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}" fill="none" stroke="{diag(DARK, LIGHT)}" stroke-width="1"/>')
    out.append('</g>')


def deflection(db):
    v, v0, v1 = 10 ** (db / 20), 10 ** (-20 / 20), 10 ** (3 / 20)
    return (v - v0) / (v1 - v0)


def angle(db):
    """Degrees from straight up; negative = left."""
    return -SWEEP / 2 + SWEEP * deflection(db)


def pt(cx, cy, r, a):
    t = math.radians(a)
    return cx + r * math.sin(t), cy - r * math.cos(t)


def meter(cx, cy, r, db, id_, red=True, label="VU", size=1.0):
    """Scale arc, ticks, numbers, red zone, needle with glow, pivot cap. (cx, cy) = needle pivot."""
    out.append(f'<g id="{id_}">')
    # Scale arc
    a0, a1, a00 = pt(cx, cy, r, angle(-20)), pt(cx, cy, r, angle(3)), pt(cx, cy, r, angle(0))
    out.append(f'<path id="scale-arc" d="M{a0[0]:.1f},{a0[1]:.1f} A{r},{r} 0 0 1 {a00[0]:.1f},{a00[1]:.1f}" fill="none" stroke="{SEC}" stroke-width="{1 * size}"/>')
    zone = RED if red else TEXT
    out.append(f'<path id="red-zone" d="M{a00[0]:.1f},{a00[1]:.1f} A{r},{r} 0 0 1 {a1[0]:.1f},{a1[1]:.1f}" fill="none" stroke="{zone}" '
               f'stroke-opacity="{0.85 if red else 0.7}" stroke-width="{3.5 * size}"/>')
    for m in SCALE_MARKS:
        a = angle(m)
        major = m in LABELED
        p0, p1 = pt(cx, cy, r, a), pt(cx, cy, r + (7 if major else 4) * size, a)
        col = (RED if red else TEXT) if m > 0 else SEC
        out.append(f'<line x1="{p0[0]:.1f}" y1="{p0[1]:.1f}" x2="{p1[0]:.1f}" y2="{p1[1]:.1f}" stroke="{col}" stroke-width="{1.2 * size}"/>')
        if major:
            q = pt(cx, cy, r + 15 * size, a)
            out.append(f'<text x="{q[0]:.1f}" y="{q[1] + 3 * size:.1f}" fill="{col}" font-family="SF Pro" font-size="{8 * size:.1f}" '
                       f'font-weight="600" text-anchor="middle">{LABELED[m]}</text>')
    # Label at the bottom right, clear of the needle's sweep.
    out.append(f'<text x="{cx + r * 0.72:.1f}" y="{cy + 3 * size:.1f}" fill="{SEC}" font-family="SF Pro" font-size="{11 * size:.1f}" '
               f'font-weight="700" letter-spacing="{2 * size}" text-anchor="middle">{label}</text>')
    # Needle with glow
    tip = pt(cx, cy, r + 4 * size, angle(db))
    base = pt(cx, cy, 6 * size, angle(db))
    out.append(f'<line x1="{base[0]:.1f}" y1="{base[1]:.1f}" x2="{tip[0]:.1f}" y2="{tip[1]:.1f}" stroke="{TEXT}" stroke-width="{2.4 * size}" '
               f'stroke-linecap="round" opacity="0.6" filter="url(#{blur(2.2 * size)})"/>')
    out.append(f'<line id="needle" x1="{base[0]:.1f}" y1="{base[1]:.1f}" x2="{tip[0]:.1f}" y2="{tip[1]:.1f}" stroke="{TEXT}" '
               f'stroke-width="{1.3 * size}" stroke-linecap="round"/>')
    # Pivot cap (raised)
    out.append(f'<circle cx="{cx + 1.5 * size}" cy="{cy + 1.5 * size}" r="{7 * size}" fill="{DARK}" opacity="0.8" filter="url(#{blur(2)})"/>')
    out.append(f'<circle id="pivot" cx="{cx}" cy="{cy}" r="{7 * size}" fill="{diag(LIGHT, SURFACE)}"/>')
    out.append('</g>')


def knob(cx, cy, size=KNOB, value=0.72):
    out.append('<g id="volume-knob">')
    for i in range(41):
        a = math.radians(135 + 270 * i / 40)
        major, on = i % 5 == 0, i / 40 <= value
        r1 = size / 2
        r0 = r1 - (10 if major else 6)
        out.append(f'<line x1="{cx + r0 * math.cos(a):.1f}" y1="{cy + r0 * math.sin(a):.1f}" x2="{cx + r1 * math.cos(a):.1f}" '
                   f'y2="{cy + r1 * math.sin(a):.1f}" stroke="{TEXT if on else SEC}" stroke-opacity="{1 if on else 0.3}" '
                   f'stroke-width="{1.8 if major else 1}" stroke-linecap="round"/>')
    r = size / 2 - 22
    out.append(f'<circle cx="{cx + 4}" cy="{cy + 4}" r="{r}" fill="{DARK}" opacity="0.8" filter="url(#{blur(6)})"/>')
    out.append(f'<circle cx="{cx}" cy="{cy}" r="{r}" fill="{diag(LIGHT, DARK)}"/>')
    out.append(f'<circle cx="{cx}" cy="{cy}" r="{r * .84}" fill="{DARK}"/>')
    out.append(f'<circle cx="{cx}" cy="{cy}" r="{r * .8}" fill="{diag(WELL, SURFACE)}" stroke="{TEXT}" stroke-opacity="0.5" stroke-width="0.75"/>')
    a = math.radians(135 + 270 * value)
    out.append(f'<circle cx="{cx + r * .58 * math.cos(a):.1f}" cy="{cy + r * .58 * math.sin(a):.1f}" r="2.6" fill="{TEXT}"/>')
    out.append('</g>')


def deck_end(y):
    """The deck's right end, for context."""
    raised(-20, y, 140, DECK_H, 8, "deck-end", depth=0.8)
    out.append(f'<text x="106" y="{y + 34}" fill="{TEXT}" font-family="SF Pro" font-size="26" font-weight="300" text-anchor="end">121.00</text>')
    inset(-20, y + 46, 126, 46, 6, "waveform-well")
    out.append(f'<text x="106" y="{y + 124}" fill="{SEC}" font-family="SF Mono" font-size="15" font-weight="500" text-anchor="end">8:19</text>')


# --- variants ----------------------------------------------------------------
def single(y):
    deck_end(y)
    x, w = 140, 240
    raised(x, y, w, DECK_H, 8, "vu-panel", depth=0.8)
    inset(x + 10, y + 10, w - 20, DECK_H - 20, 6, "vu-window")
    meter(x + w / 2, y + DECK_H - 22, 92, LEVEL_DB, "meter")
    knob(x + w + 20 + KNOB / 2, y + DECK_H / 2)


def stereo(y):
    deck_end(y)
    x, w = 140, 300
    raised(x, y, w, DECK_H, 8, "vu-panel", depth=0.8)
    for i, (ch, db) in enumerate([("L", LEVEL_DB), ("R", LEVEL_R_DB)]):
        wx = x + 10 + i * (w - 10) / 2
        ww = (w - 30) / 2
        inset(wx, y + 10, ww, DECK_H - 20, 6, f"vu-window-{ch}")
        meter(wx + ww / 2, y + DECK_H - 24, 64, db, f"meter-{ch}", red=False, label=ch, size=0.8)
    knob(x + w + 20 + KNOB / 2, y + DECK_H / 2)


def above_knob(y):
    deck_end(y)
    # The knob column, with a slim meter window over a smaller knob.
    x, w = 140, 170
    raised(x, y, w, DECK_H, 8, "knob-column", depth=0.8)
    inset(x + 10, y + 10, w - 20, 76, 6, "vu-window")
    meter(x + w / 2, y + 78, 46, LEVEL_DB, "meter", size=0.65)
    knob(x + w / 2, y + 116, size=56)


DRAW = {"single": single, "stereo": stereo, "above-knob": above_knob}
for i, name in enumerate(VARIANTS):
    y0 = TOP + i * ROW
    out.append(f'<g id="vu-{name}">')
    out.append(f'<text x="160" y="{y0 + 16}" fill="{SEC}" font-family="SF Pro" font-size="12">{name}</text>')
    DRAW[name](y0 + 28)
    out.append('</g>')

svg = (f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}">\n'
       f'<defs>{"".join(defs)}</defs>\n<rect id="background" width="{W}" height="{H}" fill="{BG}"/>\n'
       + "\n".join(out) + "\n</svg>\n")
path = Path(__file__).with_name("player_vu.svg")
path.write_text(svg)
print(path)
