#!/usr/bin/env python3
"""Dark VU meter variants for the Player, same geometry as VUMeterView (Sources/InnerPlayer/VUMeter.swift):
panel 196 x 146, face inset 10, pivot 6 below the face, radius 0.72 x face height, 92° sweep, deflection
proportional to voltage. Colours inverted to the Player's graphite palette. Groups `vu-<variant>`.
Run: python3 tool/mockups/player_vu_dark_svg.py  -> tool/mockups/player_vu_dark.svg
"""
import math
from pathlib import Path

# --- data -------------------------------------------------------------------
NEEDLE_VU = -2.0
VARIANTS = ["dark-inset", "dark-flush", "dark-glow"]

# --- measured (points) / palette -------------------------------------------
PANEL_W, PANEL_H, PAD = 196, 146, 10
BG, SURFACE, LIGHT, DARK, WELL = "#2C2C2E", "#3D3D3F", "#58585C", "#141416", "#202022"
INK, INK_DIM, RED = "#ECECF0", "#9A9AA2", "#FF5A45"
GAP, TOP = 36, 40
SCALE = 2                                   # drawn at 2x for comfortable editing
W = (len(VARIANTS) * (PANEL_W + GAP) + GAP) * SCALE
H = (PANEL_H + TOP + 30) * SCALE

MARKS = [-20, -10, -7, -5, -3, -2, -1, 0, 1, 2, 3]
LABELS = {-20: "-20", -10: "10", -7: "7", -5: "5", -3: "3", -1: "1", 0: "0", 1: "1", 2: "2", 3: "+3"}
SWEEP = 92

out, defs = [], []
uid = [0]


def nid(p):
    uid[0] += 1
    return f"{p}{uid[0]}"


def blur(std):
    f = nid("b")
    defs.append(f'<filter id="{f}" x="-50%" y="-50%" width="200%" height="200%"><feGaussianBlur stdDeviation="{std * SCALE}"/></filter>')
    return f


def diag(c0, c1, o0=1, o1=1):
    g = nid("g")
    defs.append(f'<linearGradient id="{g}" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="{c0}" stop-opacity="{o0}"/>'
                f'<stop offset="1" stop-color="{c1}" stop-opacity="{o1}"/></linearGradient>')
    return f"url(#{g})"


def S(v):
    return f"{v * SCALE:.2f}"


def rect(x, y, w, h, r, fill, extra=""):
    out.append(f'<rect x="{S(x)}" y="{S(y)}" width="{S(w)}" height="{S(h)}" rx="{S(r)}" fill="{fill}" {extra}/>')


def deflection(vu):
    return min(1.04, 10 ** (vu / 20) / 10 ** (3 / 20))


def deflection_pct(p):
    return p / 100 / 10 ** (3 / 20)


def raised_panel(x, y):
    out.append('<g id="panel">')
    rect(x + 3, y + 3, PANEL_W, PANEL_H, 8, DARK, f'opacity="0.8" filter="url(#{blur(5)})"')
    rect(x - 2.4, y - 2.4, PANEL_W, PANEL_H, 8, LIGHT, f'opacity="0.3" filter="url(#{blur(4)})"')
    rect(x, y, PANEL_W, PANEL_H, 8, SURFACE)
    rect(x, y, PANEL_W, PANEL_H, 8, diag("#FFFFFF", "#000000", 0.05, 0.08))
    rect(x, y, PANEL_W, PANEL_H, 8, "none", f'stroke="{diag("#FFFFFF", "#000000", 0.14, 0.35)}" stroke-width="{SCALE}"')
    out.append('</g>')


def face(x, y, w, h, kind):
    out.append('<g id="face">')
    if kind in ("dark-inset", "dark-glow"):
        rect(x, y, w, h, 4, diag(DARK, WELL))
        rect(x, y, w, h, 4, "none", f'stroke="{diag("#000000", "#FFFFFF", 0.5, 0.12)}" stroke-width="{SCALE}"')
    if kind == "dark-glow":
        g = nid("glow")
        defs.append(f'<radialGradient id="{g}" cx="0.5" cy="0.95" r="0.75"><stop offset="0" stop-color="#FFFFFF" stop-opacity="0.13"/>'
                    f'<stop offset="1" stop-color="#FFFFFF" stop-opacity="0"/></radialGradient>')
        rect(x, y, w, h, 4, f"url(#{g})")
    out.append('</g>')


def meter(x, y, w, h):
    """Scale, labels, needle and cap, positioned exactly as VUMeterView draws them in the face rect."""
    px, py = x + w / 2, y + h + 6
    r = h * 0.72

    def pt(rad, d):
        a = math.radians((d - 0.5) * SWEEP)
        return px + rad * math.sin(a), py - rad * math.cos(a)

    def arc(d0, d1, rad):
        pts = [pt(rad, d0 + (d1 - d0) * i / 48) for i in range(49)]
        return "M" + " L".join(f"{S(a)},{S(b)}" for a, b in pts)

    zero = deflection(0)
    out.append('<g id="scale">')
    out.append(f'<path d="{arc(0, 1, r)}" fill="none" stroke="{INK}" stroke-width="{S(1)}"/>')
    out.append(f'<path d="{arc(0, zero, r - 4)}" fill="none" stroke="{INK}" stroke-width="{S(4)}"/>')
    out.append(f'<path d="{arc(zero, 1, r - 4)}" fill="none" stroke="{RED}" stroke-width="{S(4)}"/>')
    for m in MARKS:
        d = deflection(m)
        col = RED if m > 0 else INK
        major = m in LABELS
        a, b = pt(r, d), pt(r + (9 if major else 6), d)
        out.append(f'<line x1="{S(a[0])}" y1="{S(a[1])}" x2="{S(b[0])}" y2="{S(b[1])}" stroke="{col}" stroke-width="{S(1.6 if major else 1.2)}"/>')
        if major:
            q = pt(r + 17, d)
            out.append(f'<text x="{S(q[0])}" y="{S(q[1] + 4)}" fill="{col}" font-family="SF Pro" font-size="{S(11)}" '
                       f'font-weight="500" text-anchor="middle">{LABELS[m]}</text>')
    for p in range(0, 101, 10):
        d = deflection_pct(p)
        major = p in (0, 50, 100)
        a, b = pt(r - 6, d), pt(r - (11 if major else 9), d)
        out.append(f'<line x1="{S(a[0])}" y1="{S(a[1])}" x2="{S(b[0])}" y2="{S(b[1])}" stroke="{INK_DIM}" stroke-width="{S(1)}"/>')
        if major:
            q = pt(r - 19, d)
            out.append(f'<text x="{S(q[0])}" y="{S(q[1] + 3)}" fill="{INK_DIM}" font-family="SF Pro" font-size="{S(8)}" '
                       f'font-weight="500" text-anchor="middle">{"100%" if p == 100 else p}</text>')
    out.append(f'<text id="vu-label" x="{S(px)}" y="{S(py - r * 0.45 + 8)}" fill="{INK}" font-family="SF Pro" font-size="{S(22)}" '
               f'font-weight="500" text-anchor="middle">VU</text>')
    out.append('</g>')
    # Needle: light, with a soft glow (the Player's "active" colour).
    d = deflection(NEEDLE_VU)
    a, b = pt(10, d), pt(r + 12, d)
    out.append(f'<g id="needle"><line x1="{S(a[0])}" y1="{S(a[1])}" x2="{S(b[0])}" y2="{S(b[1])}" stroke="{INK}" stroke-width="{S(3)}" '
               f'stroke-linecap="round" opacity="0.5" filter="url(#{blur(2.5)})"/>'
               f'<line x1="{S(a[0])}" y1="{S(a[1])}" x2="{S(b[0])}" y2="{S(b[1])}" stroke="{INK}" stroke-width="{S(1.3)}" stroke-linecap="round"/></g>')
    # Cap: raised half-disc in the panel colour, lit at 45°.
    out.append(f'<g id="cap"><clipPath id="{(c := nid("clip"))}"><rect x="{S(x)}" y="{S(y)}" width="{S(w)}" height="{S(h)}"/></clipPath>'
               f'<g clip-path="url(#{c})"><circle cx="{S(px)}" cy="{S(y + h + 4)}" r="{S(16)}" fill="{diag(LIGHT, SURFACE)}"/>'
               f'<circle cx="{S(px)}" cy="{S(y + h + 4)}" r="{S(16)}" fill="none" stroke="{diag("#FFFFFF", "#000000", 0.18, 0.4)}" stroke-width="{SCALE}"/></g></g>')


for i, kind in enumerate(VARIANTS):
    x = GAP + i * (PANEL_W + GAP)
    out.append(f'<g id="vu-{kind}">')
    out.append(f'<text x="{S(x)}" y="{S(24)}" fill="{INK_DIM}" font-family="SF Pro" font-size="{S(12)}">{kind}</text>')
    raised_panel(x, TOP)
    fx, fy, fw, fh = x + PAD, TOP + PAD, PANEL_W - 2 * PAD, PANEL_H - 2 * PAD
    face(fx, fy, fw, fh, kind)
    meter(fx, fy, fw, fh)
    out.append('</g>')

svg = (f'<svg xmlns="http://www.w3.org/2000/svg" width="{W:.0f}" height="{H:.0f}" viewBox="0 0 {W:.0f} {H:.0f}">\n'
       f'<defs>{"".join(defs)}</defs>\n<rect id="background" width="{W:.0f}" height="{H:.0f}" fill="{BG}"/>\n'
       + "\n".join(out) + "\n</svg>\n")
path = Path(__file__).with_name("player_vu_dark.svg")
path.write_text(svg)
print(path)
