#!/usr/bin/env python3
"""App icon concepts for Affinity, on Apple's macOS icon grid (1024 canvas, 824 rounded square at 100).

Colours from Sources/InnerPlayer/Theme.swift (Midnight) and the waveform colours (WaveColors).
Each concept is a group `icon-<name>`; edit in Affinity, export SVG, then the chosen one becomes
Resources/AppIcon.icns.
Run: python3 tool/mockups/app_icon_svg.py  -> tool/mockups/app_icon.svg
"""
import math
from pathlib import Path

# --- data -------------------------------------------------------------------
CONCEPTS = ["knob", "wave-disc", "two-decks", "play-wave"]
CHOSEN = "knob"   # also written alone to Resources/AppIcon.svg (tool/make_icon.sh -> AppIcon.icns)

# --- measured ---------------------------------------------------------------
NAVY, NAVY_2, NAVY_3 = "#0F1424", "#161D33", "#222B4A"     # window, bar, lighter
CYAN, PINK = "#22D3EE", "#F472B6"                          # Midnight deck A / B
BLUE, ORANGE = "#2E73FF", "#FF9E2E"                        # waveform low / mid
CONTROL = "#5A5A5A"
S, GRID, INSET, RADIUS = 1024, 824, 100, 185               # icon grid
GAP, TOP = 60, 90
W = len(CONCEPTS) * (S + GAP) + GAP
H = S + TOP + GAP

out = []
defs = []


def pol(cx, cy, r, deg):
    a = math.radians(deg)
    return cx + r * math.cos(a), cy + r * math.sin(a)


def arc(cx, cy, r, a0, a1):
    x0, y0 = pol(cx, cy, r, a0)
    x1, y1 = pol(cx, cy, r, a1)
    return f"M{x0:.1f},{y0:.1f} A{r},{r} 0 {1 if a1 - a0 > 180 else 0} 1 {x1:.1f},{y1:.1f}"


def plate(x, y, name, top=NAVY_3, bottom=NAVY):
    """The rounded-square background with a soft top-to-bottom gradient and a hairline rim."""
    gid = f"plate-{name}"
    defs.append(f'<linearGradient id="{gid}" x1="0" y1="0" x2="0" y2="1">'
                f'<stop offset="0" stop-color="{top}"/><stop offset="1" stop-color="{bottom}"/></linearGradient>')
    out.append(f'<rect id="plate" x="{x + INSET}" y="{y + INSET}" width="{GRID}" height="{GRID}" rx="{RADIUS}" '
               f'fill="url(#{gid})" stroke="#FFFFFF" stroke-opacity="0.08" stroke-width="2"/>')


def knob(x, y):
    """The Player-mode volume knob: one scale arc with 7 key marks, lit in deck colour; raised bezel, dot pointer."""
    cx, cy, v = x + S / 2, y + S / 2 + 10, 0.72
    plate(x, y, "knob")
    # Scale: one continuous arc (lit to the knob's position, dim after) and only the 7 key marks.
    r_arc, lit_end = 300, 135 + 270 * v
    out.append('<g id="scale">')
    out.append(f'<path id="arc-dim" d="{arc(cx, cy, r_arc, lit_end, 405)}" fill="none" stroke="#98989D" '
               f'stroke-opacity="0.3" stroke-width="12" stroke-linecap="round"/>')
    out.append(f'<path id="arc-lit" d="{arc(cx, cy, r_arc, 135, lit_end)}" fill="none" stroke="{CYAN}" '
               f'stroke-width="12" stroke-linecap="round"/>')
    for i in range(7):
        a = 135 + 270 * i / 6
        lit = i / 6 <= v
        x0, y0 = pol(cx, cy, r_arc, a)
        x1, y1 = pol(cx, cy, r_arc + 48, a)
        out.append(f'<line x1="{x0:.1f}" y1="{y0:.1f}" x2="{x1:.1f}" y2="{y1:.1f}" '
                   f'stroke="{CYAN if lit else "#98989D"}" stroke-opacity="{1 if lit else 0.3}" '
                   f'stroke-width="16" stroke-linecap="round"/>')
    out.append('</g>')
    defs.append('<linearGradient id="g-bezel" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#6E7486"/>'
                '<stop offset="1" stop-color="#1C2133"/></linearGradient>')
    defs.append(f'<linearGradient id="g-disc" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#232A40"/>'
                f'<stop offset="1" stop-color="#3D4458"/></linearGradient>')
    out.append(f'<circle id="shadow" cx="{cx + 14}" cy="{cy + 24}" r="225" fill="#000" fill-opacity="0.45"/>')
    out.append(f'<circle id="bezel" cx="{cx}" cy="{cy}" r="225" fill="url(#g-bezel)"/>')
    out.append(f'<circle id="groove" cx="{cx}" cy="{cy}" r="186" fill="#05070D"/>')
    out.append(f'<circle id="disc" cx="{cx}" cy="{cy}" r="178" fill="url(#g-disc)" stroke="{CYAN}" stroke-opacity="0.7" stroke-width="4"/>')
    px, py = pol(cx, cy, 128, 135 + 270 * v)
    out.append(f'<circle id="pointer" cx="{px:.1f}" cy="{py:.1f}" r="20" fill="{CYAN}"/>')


def wave_disc(x, y):
    """A record seen from above with the app's frequency-coloured waveform running across it."""
    cx, cy = x + S / 2, y + S / 2
    plate(x, y, "wave-disc")
    out.append(f'<circle id="record" cx="{cx}" cy="{cy}" r="320" fill="#05070D"/>')
    out.append('<g id="grooves">')
    for r in range(130, 316, 26):
        out.append(f'<circle cx="{cx}" cy="{cy}" r="{r}" fill="none" stroke="#FFFFFF" stroke-opacity="0.06" stroke-width="3"/>')
    out.append('</g>')
    out.append(f'<circle id="label" cx="{cx}" cy="{cy}" r="96" fill="{CYAN}"/>')
    out.append(f'<circle id="spindle" cx="{cx}" cy="{cy}" r="14" fill="{NAVY}"/>')
    out.append('<g id="waveform">')
    n = 34
    for i in range(n):
        t = i / (n - 1)
        bx = x + INSET + 90 + t * (GRID - 180)
        h = 40 + 150 * abs(math.sin(t * 7.3) * math.cos(t * 2.1)) + (60 if i % 8 == 0 else 0)
        col = BLUE if h > 140 else (ORANGE if h > 90 else "#FFFFFF")
        out.append(f'<rect x="{bx - 7:.1f}" y="{cy - h / 2:.1f}" width="14" height="{h:.1f}" rx="7" fill="{col}" fill-opacity="0.95"/>')
    out.append('</g>')


def two_decks(x, y):
    """Deck A and deck B as two overlapping circles, the overlap is the mix."""
    cx, cy = x + S / 2, y + S / 2
    plate(x, y, "two-decks")
    for name, dx, col in [("deck-a", -120, CYAN), ("deck-b", 120, PINK)]:
        out.append(f'<circle id="{name}" cx="{cx + dx}" cy="{cy}" r="230" fill="{col}" fill-opacity="0.85" '
                   f'style="mix-blend-mode:screen"/>')
    out.append(f'<path id="play" d="M{cx - 60},{cy - 95} L{cx + 95},{cy} L{cx - 60},{cy + 95} Z" fill="#FFFFFF" '
               f'stroke="#FFFFFF" stroke-width="30" stroke-linejoin="round"/>')


def play_wave(x, y):
    """A play triangle cut from waveform bars, deck A colour fading to deck B."""
    cx, cy = x + S / 2, y + S / 2
    plate(x, y, "play-wave")
    left, right, half = cx - 230, cx + 280, 300
    defs.append(f'<linearGradient id="pw" gradientUnits="userSpaceOnUse" x1="{left}" y1="0" x2="{right}" y2="0">'
                f'<stop offset="0" stop-color="{CYAN}"/><stop offset="1" stop-color="{PINK}"/></linearGradient>')
    out.append('<g id="bars">')
    n = 17
    for i in range(n):
        t = (i + 0.5) / n
        bx = left + t * (right - left)
        hmax = half * (1 - t) * 2
        h = hmax * (0.65 + 0.35 * abs(math.sin(i * 1.7)))
        out.append(f'<rect x="{bx - 11:.1f}" y="{cy - h / 2:.1f}" width="22" height="{max(h, 22):.1f}" rx="11" fill="url(#pw)"/>')
    out.append('</g>')


DRAW = {"knob": knob, "wave-disc": wave_disc, "two-decks": two_decks, "play-wave": play_wave}

out.append(f'<rect id="background" width="{W}" height="{H}" fill="#2A2A2E"/>')
for i, name in enumerate(CONCEPTS):
    x, y = GAP + i * (S + GAP), TOP
    out.append(f'<g id="icon-{name}">')
    out.append(f'<text id="title-{name}" x="{x + S / 2}" y="60" fill="#98989D" font-family="-apple-system" '
               f'font-size="40" text-anchor="middle">{name}</text>')
    DRAW[name](x, y)
    out.append('</g>')

svg = (f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}">\n'
       f'<defs>{"".join(defs)}</defs>\n' + "\n".join(out) + "\n</svg>\n")
path = Path(__file__).with_name("app_icon.svg")
path.write_text(svg)
print(path)

# The chosen concept alone, 1024 x 1024, for the app bundle.
out.clear()
defs.clear()
DRAW[CHOSEN](0, 0)
icon = (f'<svg xmlns="http://www.w3.org/2000/svg" width="{S}" height="{S}" viewBox="0 0 {S} {S}">\n'
        f'<defs>{"".join(defs)}</defs>\n' + "\n".join(out) + "\n</svg>\n")
icon_path = Path(__file__).resolve().parents[2] / "Resources" / "AppIcon.svg"
icon_path.parent.mkdir(exist_ok=True)
icon_path.write_text(icon)
print(icon_path)
