#!/usr/bin/env python3
"""Right end of the Player deck, for aligning the BPM and the time with the waveform well in Affinity.

Source: playerDeck / playerHeader / playerControls in Sources/InnerPlayer/DeckViews.swift (Graphite, dark).
Drawn at SCALE units per point. Move the groups `bpm-block` and `time-block`, export SVG as
player_align-edited.svg; the horizontal offset / SCALE is the change in points for each block's
trailing padding in the code.
Run: python3 tool/mockups/player_align_svg.py  -> tool/mockups/player_align.svg
"""
from pathlib import Path
import math

# --- data -------------------------------------------------------------------
KEY, BPM = "2A", "121.00"
CURRENT, TOTAL = "0:09", "8:19"
# Current optical offsets in the code (points past the well's right edge).
BPM_OFFSET, TIME_OFFSET = -3.75, -4.75   # aligned by eye in Affinity, 2026-12-01

# --- measured (points) -------------------------------------------------------
SCALE = 4
DECK_W, DECK_H, RADIUS = 440, 146, 8          # right part of the deck only
TRAIL = 14                                     # content's trailing padding
HEADER_Y, HEADER_H = 10, 28
WELL_Y, WELL_H, WELL_R = 46, 46, 6
CONTROLS_Y, CONTROLS_H = 100, 36
SURFACE, WELL, WELL_RIM, TEXT, SEC, TER = "#3D3D3F", "#2A2A2C", "#4A4A4D", "#F2F2F7", "#98989F", "#5C5C61"

edge = DECK_W - TRAIL                           # the well's right edge = content's trailing edge
out = []


def s(v):
    return f"{v * SCALE:.1f}"


def text(x, y, string, size, fill, weight, anchor="end", family="SF Pro", spacing=0, id_=None):
    i = f' id="{id_}"' if id_ else ""
    ls = f' letter-spacing="{s(spacing)}"' if spacing else ""
    out.append(f'<text{i} x="{s(x)}" y="{s(y)}" fill="{fill}" font-family="{family}" font-size="{s(size)}" '
               f'font-weight="{weight}" text-anchor="{anchor}"{ls}>{string}</text>')


out.append(f'<rect id="deck" x="{s(-RADIUS)}" y="0" width="{s(DECK_W + RADIUS)}" height="{s(DECK_H)}" rx="{s(RADIUS)}" fill="{SURFACE}"/>')

# Waveform well: dark inside, 1 pt light rim on the bottom-right.
out.append('<g id="well">')
out.append(f'<rect x="{s(-RADIUS)}" y="{s(WELL_Y)}" width="{s(edge + RADIUS)}" height="{s(WELL_H)}" rx="{s(WELL_R)}" fill="{WELL_RIM}"/>')
out.append(f'<rect x="{s(-RADIUS)}" y="{s(WELL_Y)}" width="{s(edge + RADIUS - 1)}" height="{s(WELL_H - 1)}" rx="{s(WELL_R)}" fill="{WELL}"/>')
for i in range(int((edge - 6) / 2)):
    x = i * 2
    if x > edge - 60:
        h = 1
    else:
        h = 6 + 28 * abs(math.sin(i * 0.37) * math.cos(i * 0.11))
    out.append(f'<rect x="{s(x)}" y="{s(WELL_Y + WELL_H / 2 - h / 2)}" width="{s(1.5)}" height="{s(h)}" fill="{SEC if x > 120 else TEXT}"/>')
out.append('</g>')

# Header: key pill, BPM number + label (one movable group).
label_end = edge + BPM_OFFSET
hy = HEADER_Y + HEADER_H / 2
out.append(f'<g id="key-pill"><rect x="{s(label_end - 132)}" y="{s(hy - 10)}" width="{s(34)}" height="{s(20)}" rx="{s(4)}" fill="#46464A"/>')
text(label_end - 115, hy + 4, KEY, 11, TEXT, "bold", "middle", "SF Pro Rounded")
out.append('</g>')
out.append('<g id="bpm-block">')
text(label_end, hy + 9, "BPM", 9, SEC, "bold", spacing=1, id_="bpm-label")
text(label_end - 25, hy + 9, BPM, 26, TEXT, "300", id_="bpm-number")
out.append('</g>')

# Controls: transport bar on the left, time readout (one movable group) on the right.
cy = CONTROLS_Y + CONTROLS_H / 2
out.append(f'<rect id="transport" x="0" y="{s(CONTROLS_Y)}" width="{s(170)}" height="{s(CONTROLS_H)}" rx="{s(7)}" fill="#46464A"/>')
out.append('<g id="time-block">')
time_end = edge + TIME_OFFSET
text(time_end, cy + 5, TOTAL, 15, SEC, "500", family="SF Mono", id_="time-total")
text(time_end - 42, cy + 5, "/", 15, TER, "500", family="SF Mono", id_="time-slash")
text(time_end - 57, cy + 5, CURRENT, 15, TEXT, "500", family="SF Mono", id_="time-current")
out.append('</g>')

# Guide: the well's right edge.
out.append(f'<line id="guide-well-edge" x1="{s(edge)}" y1="0" x2="{s(edge)}" y2="{s(DECK_H)}" stroke="#FF3B30" '
           f'stroke-width="1" stroke-opacity="0.6"/>')

W, H = DECK_W + 20, DECK_H
svg = (f'<svg xmlns="http://www.w3.org/2000/svg" width="{s(W)}" height="{s(H)}" viewBox="0 0 {s(W)} {s(H)}">\n'
       f'<rect width="{s(W)}" height="{s(H)}" fill="#2C2C2E"/>\n' + "\n".join(out) + "\n</svg>\n")
path = Path(__file__).with_name("player_align.svg")
path.write_text(svg)
print(path)
