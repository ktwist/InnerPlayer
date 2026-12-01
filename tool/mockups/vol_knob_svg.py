#!/usr/bin/env python3
"""Player-mode volume knob mockups for Affinity.

Source: Sources/InnerPlayer/HiFiKnob.swift, PlayerVolume in DeckViews.swift,
RotaryKnob in DeckViews.swift, Theme.swift (branch deck-layout-improvements, on ada4223).
Each concept is a group `concept-<name>` on a deck-height panel (146 pt, knob 134 pt).
Run: python3 tool/mockups/vol_knob_svg.py  -> tool/mockups/vol_knob.svg
"""
import math
from pathlib import Path

# --- data -------------------------------------------------------------------
VALUE = 0.72          # knob position 0...1
ACCENT = "#0A84FF"    # Theme.current.deckA (Graphite: .blue)
CONCEPTS = ["current", "flat-arc", "ring-readout", "small-knob"]

# --- measured ---------------------------------------------------------------
BG, PANEL, SEC, TEXT = "#1E1E1E", "#262626", "#98989D", "#FFFFFF"
CONTROL = "#5A5A5A"   # controlColor
DECK_H = 146          # DeckView.playerArtSize
KNOB = DECK_H - 12    # PlayerVolume size
TICKS = 41
CELL_W, GAP, TOP = 190, 20, 40
W = len(CONCEPTS) * (CELL_W + GAP) + GAP
H = TOP + DECK_H + 30

out = []


def polar(cx, cy, r, deg):
    a = math.radians(deg)
    return cx + r * math.cos(a), cy + r * math.sin(a)


def arc(cx, cy, r, a0, a1):
    x0, y0 = polar(cx, cy, r, a0)
    x1, y1 = polar(cx, cy, r, a1)
    large = 1 if a1 - a0 > 180 else 0
    return f"M{x0:.2f},{y0:.2f} A{r},{r} 0 {large} 1 {x1:.2f},{y1:.2f}"


def angle(v):  # 7:30 -> 4:30 clockwise, SVG degrees (0 = 3 o'clock)
    return 135 + 270 * v


def ticks(cx, cy, size, gid):
    n_lit = max(1, round((TICKS - 1) * VALUE) + 1)
    tl = size * 0.045
    outer = size / 2
    out.append(f'<g id="{gid}">')
    for i in range(TICKS):
        a = 135 + 270 * i / (TICKS - 1)
        lit = i < n_lit
        length = tl * (1.5 if i == n_lit - 1 else 1)
        x0, y0 = polar(cx, cy, outer - length, a)
        x1, y1 = polar(cx, cy, outer, a)
        col, op = (ACCENT, 1) if lit else (SEC, 0.25)
        out.append(f'<line x1="{x0:.2f}" y1="{y0:.2f}" x2="{x1:.2f}" y2="{y1:.2f}" stroke="{col}" '
                   f'stroke-opacity="{op}" stroke-width="1.2" stroke-linecap="round"/>')
    out.append('</g>')


def pointer(cx, cy, r_in, r_out, width=3, gid="pointer"):
    a = angle(VALUE)
    x0, y0 = polar(cx, cy, r_in, a)
    x1, y1 = polar(cx, cy, r_out, a)
    out.append(f'<line id="{gid}" x1="{x0:.2f}" y1="{y0:.2f}" x2="{x1:.2f}" y2="{y1:.2f}" '
               f'stroke="{ACCENT}" stroke-width="{width}" stroke-linecap="round"/>')


def label(cx, y, text, size=10, col=SEC, gid="label", weight="bold"):
    out.append(f'<text id="{gid}" x="{cx}" y="{y}" fill="{col}" font-family="SF Pro Rounded, -apple-system" '
               f'font-size="{size}" font-weight="{weight}" text-anchor="middle">{text}</text>')


# --- concepts ----------------------------------------------------------------
def current(cx, cy):
    """What the app draws (HiFiKnob, Affinity edit 2026-12-01): ticks, fading skirt, dished top disc
    with a rim in the accent colour, pointer on the outer part of the disc."""
    s = KNOB
    ticks(cx, cy, s, "ticks")
    cap_r = s / 2 - s * 0.045 - s * 0.07
    out.append(f'<defs><linearGradient id="skirt-fill" x1="0" y1="0" x2="0" y2="1">'
               f'<stop offset="0" stop-color="#4A4A4A"/><stop offset="1" stop-color="#4A4A4A" stop-opacity="0"/></linearGradient>'
               f'<linearGradient id="skirt-rim" x1="0" y1="0" x2="0" y2="1">'
               f'<stop offset="0" stop-color="#000"/><stop offset="1" stop-color="#000" stop-opacity="0"/></linearGradient>'
               f'<linearGradient id="top-fill" x1="0" y1="0" x2="0" y2="1">'
               f'<stop offset="0" stop-color="#2F2F2F"/><stop offset="1" stop-color="{CONTROL}"/></linearGradient></defs>')
    out.append(f'<circle id="skirt" cx="{cx}" cy="{cy}" r="{cap_r:.2f}" fill="url(#skirt-fill)" stroke="url(#skirt-rim)" stroke-width="0.5"/>')
    top = cap_r * 0.9
    out.append(f'<circle id="top" cx="{cx}" cy="{cy}" r="{top:.2f}" fill="url(#top-fill)" stroke="{ACCENT}" stroke-opacity="0.85" stroke-width="0.5"/>')
    pointer(cx, cy, top * (0.655 - 0.185), top * (0.655 + 0.185))
    label(cx, cy + s * 0.44 + 4, "VOL")


def flat_arc(cx, cy):
    """Same language as the mixer's RotaryKnob, just bigger: grey arc track, accent fill, flat cap."""
    s = KNOB * 0.82
    r = s / 2 - 4
    out.append(f'<path id="track" d="{arc(cx, cy, r, 135, 405)}" fill="none" stroke="{SEC}" stroke-opacity="0.25" stroke-width="5" stroke-linecap="round"/>')
    out.append(f'<path id="fill" d="{arc(cx, cy, r, 135, angle(VALUE))}" fill="none" stroke="{ACCENT}" stroke-width="5" stroke-linecap="round"/>')
    cap = r - 10
    out.append(f'<circle id="cap" cx="{cx}" cy="{cy}" r="{cap:.2f}" fill="{CONTROL}"/>')
    pointer(cx, cy, cap * 0.35, cap * 0.85, width=3)
    label(cx, cy + r + 14, "VOL")


def ring_readout(cx, cy):
    """No cap: a thin ring with the value as a number in the middle."""
    s = KNOB * 0.82
    r = s / 2 - 4
    out.append(f'<path id="track" d="{arc(cx, cy, r, 135, 405)}" fill="none" stroke="{SEC}" stroke-opacity="0.25" stroke-width="3" stroke-linecap="round"/>')
    out.append(f'<path id="fill" d="{arc(cx, cy, r, 135, angle(VALUE))}" fill="none" stroke="{ACCENT}" stroke-width="3" stroke-linecap="round"/>')
    x, y = polar(cx, cy, r, angle(VALUE))
    out.append(f'<circle id="handle" cx="{x:.2f}" cy="{y:.2f}" r="5" fill="{TEXT}"/>')
    label(cx, cy + 9, f"{round(VALUE * 100)}", size=28, col=TEXT, gid="readout", weight="600")
    label(cx, cy + 26, "VOL", size=9)


def small_knob(cx, cy):
    """Compact: a mixer-size knob with label, not filling the deck height."""
    s = 64
    r = s / 2 - 3
    out.append(f'<path id="track" d="{arc(cx, cy, r, 135, 405)}" fill="none" stroke="{SEC}" stroke-opacity="0.25" stroke-width="3" stroke-linecap="round"/>')
    out.append(f'<path id="fill" d="{arc(cx, cy, r, 135, angle(VALUE))}" fill="none" stroke="{ACCENT}" stroke-width="3" stroke-linecap="round"/>')
    cap = r - 7
    out.append(f'<circle id="cap" cx="{cx}" cy="{cy}" r="{cap:.2f}" fill="{CONTROL}"/>')
    pointer(cx, cy, cap * 0.3, cap * 0.85, width=2.5)
    label(cx, cy + r + 16, "VOL")


DRAW = {"current": current, "flat-arc": flat_arc, "ring-readout": ring_readout, "small-knob": small_knob}

out.append(f'<rect id="background" width="{W}" height="{H}" fill="{BG}"/>')
for i, name in enumerate(CONCEPTS):
    x = GAP + i * (CELL_W + GAP)
    out.append(f'<g id="concept-{name}">')
    label(x + CELL_W / 2, 24, name, size=12, col=SEC, gid=f"title-{name}", weight="normal")
    out.append(f'<rect id="panel" x="{x}" y="{TOP}" width="{CELL_W}" height="{DECK_H}" rx="10" fill="{PANEL}"/>')
    DRAW[name](x + CELL_W / 2, TOP + DECK_H / 2)
    out.append('</g>')

svg = (f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}">\n'
       + "\n".join(out) + "\n</svg>\n")
path = Path(__file__).with_name("vol_knob.svg")
path.write_text(svg)
print(path)
