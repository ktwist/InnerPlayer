#!/usr/bin/env python3
"""Player-mode deck mockups for Affinity: the current deck and two neumorphic variants.

Source: DeckView / DeckButton / PlayerVolume in Sources/InnerPlayer/DeckViews.swift, HiFiKnob.swift,
Theme.swift (Midnight) on commit a318ef2. Deck row 146 pt tall; each variant is a group `deck-<name>`.
Run: python3 tool/mockups/player_deck_svg.py  -> tool/mockups/player_deck.svg
"""
import math
from pathlib import Path

# --- data -------------------------------------------------------------------
TITLE, ARTIST = "Blue Shadow (Juan Sapia Edit)", "Chaim"
BPM, KEY, KEY_COLOR = "124.00", "8A", "#4ADE80"
ELAPSED, REMAINING, PROGRESS = "2:41", "-4:12", 0.39
VOLUME = 0.72
VARIANTS = ["current", "neumo-theme", "neumo-mono"]

# --- measured / palettes ----------------------------------------------------
W, ROW, DECK_H, GAP, TOP = 1480, 210, 146, 20, 34
DECK_W = 1290
PALETTES = {
    # window, deck surface, light edge, dark edge, well, text, secondary, accent, wave low/mid/high
    "current":     dict(bg="#0F1424", surface="#161D33", light="#2A3456", dark="#05070D", well="#0B0F1C",
                        text="#FFFFFF", sec="#8B93A7", accent="#22D3EE", wave=("#2E73FF", "#FF9E2E", "#FFFFFF")),
    "neumo-theme": dict(bg="#121931", surface="#161E38", light="#26305A", dark="#070A16", well="#0C1124",
                        text="#EEF2FF", sec="#7E88A6", accent="#22D3EE", wave=("#2E73FF", "#FF9E2E", "#FFFFFF")),
    "neumo-mono":  dict(bg="#222326", surface="#26272B", light="#3A3B40", dark="#0E0E10", well="#18191B",
                        text="#F4F4F5", sec="#8A8B90", accent="#FFFFFF", wave=("#D4D4D8", "#8A8B90", "#FFFFFF")),
}
H = TOP + len(VARIANTS) * ROW

out, defs = [], []
uid = [0]


def nid(prefix):
    uid[0] += 1
    return f"{prefix}{uid[0]}"


def blur(std):
    fid = nid("blur")
    defs.append(f'<filter id="{fid}" x="-50%" y="-50%" width="200%" height="200%">'
                f'<feGaussianBlur stdDeviation="{std}"/></filter>')
    return fid


def lin(c0, c1, vertical=True, o0=1, o1=1):
    gid = nid("g")
    x2, y2 = ("0", "1") if vertical else ("1", "1")
    defs.append(f'<linearGradient id="{gid}" x1="0" y1="0" x2="{x2}" y2="{y2}"><stop offset="0" stop-color="{c0}" stop-opacity="{o0}"/>'
                f'<stop offset="1" stop-color="{c1}" stop-opacity="{o1}"/></linearGradient>')
    return f"url(#{gid})"


def rect(x, y, w, h, r, fill, extra="", id_=None):
    i = f' id="{id_}"' if id_ else ""
    out.append(f'<rect{i} x="{x:.1f}" y="{y:.1f}" width="{w:.1f}" height="{h:.1f}" rx="{r}" fill="{fill}" {extra}/>')


def text(x, y, s, size, fill, weight="normal", anchor="start", family="-apple-system, SF Pro", extra="", id_=None):
    i = f' id="{id_}"' if id_ else ""
    out.append(f'<text{i} x="{x:.1f}" y="{y:.1f}" fill="{fill}" font-family="{family}" font-size="{size}" '
               f'font-weight="{weight}" text-anchor="{anchor}" {extra}>{s}</text>')


def raised(p, x, y, w, h, r, id_, strength=1.0):
    """Neumorphic raised shape: dark shadow down-right, light shadow up-left, gradient face."""
    out.append(f'<g id="{id_}">')
    rect(x + 4, y + 5, w, h, r, p["dark"], f'opacity="{0.9 * strength:.2f}" filter="url(#{blur(5)})"')
    rect(x - 3, y - 3, w, h, r, p["light"], f'opacity="{0.55 * strength:.2f}" filter="url(#{blur(4)})"')
    rect(x, y, w, h, r, lin(p["light"], p["surface"], vertical=False))
    rect(x, y, w, h, r, "none", f'stroke="{p["light"]}" stroke-opacity="0.6" stroke-width="1"')
    out.append('</g>')


def well(p, x, y, w, h, r, id_):
    """Neumorphic inset: darker inside, shadow along the top, highlight along the bottom."""
    out.append(f'<g id="{id_}">')
    rect(x, y, w, h, r, lin(p["dark"], p["well"]))
    rect(x, y + h - 1, w, 1.2, 0.6, p["light"], 'opacity="0.7"')
    rect(x, y, w, h, r, "none", f'stroke="{p["dark"]}" stroke-width="1"')
    out.append('</g>')


def waveform(p, x, y, w, h, id_="waveform", bar=3, gap=1):
    out.append(f'<g id="{id_}">')
    n = int(w / (bar + gap))
    play_x = x + w * PROGRESS
    cy = y + h / 2
    for i in range(n):
        t = i / n
        a = 0.25 + 0.75 * abs(math.sin(t * 41) * math.cos(t * 9.3)) * (0.35 if 0.42 < t < 0.47 else 1)
        bh = max(2, a * (h - 6))
        bx = x + i * (bar + gap)
        col = p["wave"][0] if a > 0.6 else (p["wave"][1] if a > 0.35 else p["wave"][2])
        op = 1 if bx < play_x else 0.45
        rect(bx, cy - bh / 2, bar, bh, 1, col, f'opacity="{op}"')
    out.append('</g>')
    out.append(f'<g id="playhead"><rect x="{play_x - 1:.1f}" y="{y + 2}" width="2" height="{h - 4}" fill="{p["accent"]}" '
               f'filter="url(#{blur(2)})"/><rect x="{play_x - 0.75:.1f}" y="{y + 2}" width="1.5" height="{h - 4}" fill="{p["text"]}"/></g>')


def icon(kind, cx, cy, s, fill, id_):
    if kind == "play":
        d = f"M{cx - s * .35},{cy - s * .5} L{cx + s * .5},{cy} L{cx - s * .35},{cy + s * .5} Z"
    elif kind == "pause":
        out.append(f'<g id="{id_}"><rect x="{cx - s * .4}" y="{cy - s * .5}" width="{s * .28}" height="{s}" rx="1.5" fill="{fill}"/>'
                   f'<rect x="{cx + s * .12}" y="{cy - s * .5}" width="{s * .28}" height="{s}" rx="1.5" fill="{fill}"/></g>')
        return
    elif kind == "prev":
        d = (f"M{cx + s * .45},{cy - s * .45} L{cx - s * .2},{cy} L{cx + s * .45},{cy + s * .45} Z "
             f"M{cx - s * .45},{cy - s * .45} h{s * .18} v{s * .9} h-{s * .18} Z")
    else:  # next
        d = (f"M{cx - s * .45},{cy - s * .45} L{cx + s * .2},{cy} L{cx - s * .45},{cy + s * .45} Z "
             f"M{cx + s * .27},{cy - s * .45} h{s * .18} v{s * .9} h-{s * .18} Z")
    out.append(f'<path id="{id_}" d="{d}" fill="{fill}" stroke="{fill}" stroke-width="1.5" stroke-linejoin="round"/>')


def knob(p, cx, cy, size, neumo):
    """The Player-mode volume knob (HiFiKnob), simplified."""
    out.append('<g id="volume-knob">')
    lit = round(40 * VOLUME) + 1
    for i in range(41):
        a = math.radians(135 + 270 * i / 40)
        major = i % 5 == 0
        r1 = size / 2
        r0 = r1 - (10 if major else 6)
        on = i < lit
        out.append(f'<line x1="{cx + r0 * math.cos(a):.1f}" y1="{cy + r0 * math.sin(a):.1f}" x2="{cx + r1 * math.cos(a):.1f}" '
                   f'y2="{cy + r1 * math.sin(a):.1f}" stroke="{p["accent"] if on else p["sec"]}" stroke-opacity="{1 if on else 0.3}" '
                   f'stroke-width="{1.8 if major else 1}" stroke-linecap="round"/>')
    r = size / 2 - 22
    if neumo:
        out.append(f'<circle cx="{cx + 4}" cy="{cy + 6}" r="{r}" fill="{p["dark"]}" filter="url(#{blur(6)})"/>')
        out.append(f'<circle cx="{cx - 3}" cy="{cy - 3}" r="{r}" fill="{p["light"]}" opacity="0.6" filter="url(#{blur(4)})"/>')
    out.append(f'<circle id="bezel" cx="{cx}" cy="{cy}" r="{r}" fill="{lin(p["light"], p["dark"], vertical=False)}"/>')
    out.append(f'<circle id="groove" cx="{cx}" cy="{cy}" r="{r * .84}" fill="{p["dark"]}"/>')
    out.append(f'<circle id="disc" cx="{cx}" cy="{cy}" r="{r * .8}" fill="{lin(p["well"], p["surface"])}" '
               f'stroke="{p["accent"]}" stroke-opacity="0.6" stroke-width="0.75"/>')
    a = math.radians(135 + 270 * VOLUME)
    px, py = cx + r * .58 * math.cos(a), cy + r * .58 * math.sin(a)
    out.append(f'<circle cx="{px:.1f}" cy="{py:.1f}" r="4" fill="{p["accent"]}" filter="url(#{blur(2.5)})"/>')
    out.append(f'<circle id="pointer" cx="{px:.1f}" cy="{py:.1f}" r="2.6" fill="{p["accent"]}"/>')
    text(cx - size * .3, cy + size * .5 + 2, "MIN", 9, p["sec"], "bold", "middle")
    text(cx + size * .3, cy + size * .5 + 2, "MAX", 9, p["sec"], "bold", "middle")
    out.append('</g>')


def cover(x, y, s, r, id_="cover"):
    gid = nid("art")
    defs.append(f'<linearGradient id="{gid}" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#3B82F6"/>'
                f'<stop offset="0.55" stop-color="#7C3AED"/><stop offset="1" stop-color="#DB2777"/></linearGradient>')
    rect(x, y, s, s, r, f"url(#{gid})", id_=id_)
    out.append(f'<circle cx="{x + s * .62}" cy="{y + s * .4}" r="{s * .22}" fill="#FFFFFF" opacity="0.18"/>')


# --- variants ----------------------------------------------------------------
def current(p, x, y):
    rect(x, y, DECK_W, DECK_H, 10, p["surface"], id_="deck")
    rect(x, y, DECK_W, DECK_H, 10, "none", f'stroke="{p["accent"]}" stroke-opacity="0.45"')
    cover(x, y, DECK_H, 10)
    cx = x + DECK_H + 14
    text(cx, y + 30, f'<tspan font-weight="600">{TITLE}</tspan><tspan fill="{p["sec"]}">  —  {ARTIST}</tspan>', 17, p["text"], id_="title")
    rect(x + DECK_W - 130, y + 14, 30, 20, 6, KEY_COLOR, id_="key")
    text(x + DECK_W - 115, y + 28, KEY, 11, "#0B0F1C", "bold", "middle")
    text(x + DECK_W - 12, y + 32, BPM, 20, p["text"], "600", "end", id_="bpm")
    rect(cx, y + 46, DECK_W - DECK_H - 24, 58, 4, p["well"], id_="wave-bg")
    waveform(p, cx + 2, y + 46, DECK_W - DECK_H - 28, 58)
    bx = cx
    for label, w in [("CUE", 42), ("play", 42), ("prev", 42), ("next", 42)]:
        rect(bx, y + 112, w, 24, 6, p["sec"], 'fill-opacity="0.12" stroke="#8B93A7" stroke-opacity="0.5"', id_=f"btn-{label}")
        if label == "CUE":
            text(bx + w / 2, y + 128, "CUE", 10, "#FF9F0A", "bold", "middle")
        else:
            icon(label, bx + w / 2, y + 124, 10, p["sec"] if label != "play" else "#30D158", f"icon-{label}")
        bx += w + 8
    knob(p, x + DECK_W + 85, y + DECK_H / 2, 134, neumo=False)


def neumo(p, x, y, mono):
    # The deck is the same colour as the window, shaped only by light and shadow.
    raised(p, x, y, DECK_W, DECK_H, 18, "deck", strength=0.8)
    # Cover in its own recess, raised art inside.
    well(p, x + 10, y + 10, DECK_H - 20, DECK_H - 20, 14, "cover-well")
    out.append(f'<rect x="{x + 18}" y="{y + 22}" width="{DECK_H - 36}" height="{DECK_H - 36}" rx="10" fill="#000" opacity="0.6" filter="url(#{blur(5)})"/>')
    cover(x + 16, y + 16, DECK_H - 32, 10)
    cx = x + DECK_H + 8
    cw = DECK_W - DECK_H - 20
    # Header: title, key, large light BPM readout.
    text(cx, y + 32, f'<tspan font-weight="600">{TITLE}</tspan><tspan fill="{p["sec"]}">  —  {ARTIST}</tspan>', 17, p["text"], id_="title")
    kx = x + DECK_W - 168
    raised(p, kx, y + 16, 34, 22, 11, "key", strength=0.6)
    text(kx + 17, y + 31, KEY, 11, KEY_COLOR if not mono else p["text"], "bold", "middle")
    text(x + DECK_W - 46, y + 38, BPM, 30, p["text"], "300", "end", family="-apple-system, SF Pro Display", id_="bpm")
    text(x + DECK_W - 16, y + 38, "BPM", 9, p["sec"], "bold", "end", extra='letter-spacing="1"')
    # Waveform in a recessed well.
    well(p, cx, y + 48, cw, 54, 12, "wave-well")
    waveform(p, cx + 8, y + 52, cw - 16, 46)
    # Transport: raised pill + round buttons; play glows while playing.
    by = y + 110
    raised(p, cx, by, 56, 28, 14, "btn-cue", strength=0.7)
    text(cx + 28, by + 18, "CUE", 10, "#FF9F0A" if not mono else p["sec"], "bold", "middle", extra='letter-spacing="1.5"')
    bx = cx + 76
    for kind in ["prev", "play", "next"]:
        r = 17 if kind == "play" else 14
        ccx, ccy = bx + r, by + 14
        out.append(f'<g id="btn-{kind}">')
        out.append(f'<circle cx="{ccx + 3}" cy="{ccy + 4}" r="{r}" fill="{p["dark"]}" opacity="0.8" filter="url(#{blur(4)})"/>')
        out.append(f'<circle cx="{ccx - 2}" cy="{ccy - 2}" r="{r}" fill="{p["light"]}" opacity="0.5" filter="url(#{blur(3)})"/>')
        out.append(f'<circle cx="{ccx}" cy="{ccy}" r="{r}" fill="{lin(p["light"], p["surface"], vertical=False)}"/>')
        if kind == "play":
            out.append(f'<circle cx="{ccx}" cy="{ccy}" r="{r + 3}" fill="none" stroke="{p["accent"]}" stroke-width="2" '
                       f'opacity="0.9" filter="url(#{blur(2)})"/>')
            out.append(f'<circle cx="{ccx}" cy="{ccy}" r="{r + 3}" fill="none" stroke="{p["accent"]}" stroke-width="1.2"/>')
        out.append('</g>')
        icon("pause" if kind == "play" else kind, ccx, ccy, 11 if kind == "play" else 9,
             p["accent"] if kind == "play" else p["sec"], f"icon-{kind}")
        bx += 2 * r + 16
    # Nudge as a small recessed rocker.
    well(p, bx + 6, by + 3, 52, 22, 11, "nudge")
    text(bx + 22, by + 18, "‹", 15, p["sec"], "bold", "middle")
    text(bx + 46, by + 18, "›", 15, p["sec"], "bold", "middle")
    # Time readout at the right, monospaced.
    text(x + DECK_W - 16, by + 20, f'<tspan fill="{p["text"]}">{ELAPSED}</tspan><tspan fill="{p["sec"]}">   {REMAINING}</tspan>', 15,
         p["text"], "500", "end", family="SF Mono, Menlo", id_="time")
    knob(p, x + DECK_W + 85, y + DECK_H / 2, 134, neumo=True)


for i, name in enumerate(VARIANTS):
    p = PALETTES[name]
    y0 = TOP + i * ROW
    out.append(f'<g id="deck-{name}">')
    rect(0, y0, W, ROW, 0, p["bg"], id_=f"window-{name}")
    text(14, y0 + 22, name, 13, p["sec"], id_=f"label-{name}")
    if name == "current":
        current(p, 10, y0 + 40)
    else:
        neumo(p, 14, y0 + 40, mono=name == "neumo-mono")
    out.append('</g>')

svg = (f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}">\n'
       f'<defs>{"".join(defs)}</defs>\n<rect width="{W}" height="{TOP}" fill="#111"/>\n' + "\n".join(out) + "\n</svg>\n")
path = Path(__file__).with_name("player_deck.svg")
path.write_text(svg)
print(path)
