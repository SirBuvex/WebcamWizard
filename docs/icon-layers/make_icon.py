#!/usr/bin/env python3
"""Generates the WebcamWizard icon layers (1024x1024 SVGs) and the Icon Composer document.

Usage: make_icon.py <docs/icon-layers dir> <Icon/Base.lproj/WebcamWizard.icon dir>
"""
import json
import math
import os
import sys

layers_dir, icon_dir = sys.argv[1], sys.argv[2]
os.makedirs(layers_dir, exist_ok=True)
os.makedirs(os.path.join(icon_dir, "Assets"), exist_ok=True)

HEAD = ('<?xml version="1.0" encoding="UTF-8"?>\n'
        '<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">\n')
TAIL = '</svg>\n'

# ---- geometry -----------------------------------------------------------------
BODY = (150, 410, 874, 830)           # camera body x0, y0, x1, y1
FLASH = (650, 452)                    # flash window centre = centre of the web burst
LENS = (500, 628)                     # lens centre
WAND_FROM, WAND_TO = (118, 912), (612, 470)   # handle end -> tip
TIP = WAND_TO


def f(x):
    return f"{x:.1f}".rstrip("0").rstrip(".")


def background():
    return HEAD + '  <rect x="0" y="0" width="1024" height="1024" fill="#35297A"/>\n' + TAIL


def camera():
    x0, y0, x1, y1 = BODY
    cx, cy = LENS
    s = HEAD
    # Viewfinder hump (behind the body's top edge) and shutter button.
    s += f'  <rect x="250" y="338" width="210" height="110" rx="34" fill="#2B2E35"/>\n'
    s += f'  <rect x="196" y="374" width="70" height="44" rx="14" fill="#2B2E35"/>\n'
    # Body.
    s += f'  <rect x="{x0}" y="{y0}" width="{x1 - x0}" height="{y1 - y0}" rx="78" fill="#2B2E35"/>\n'
    # Lighter top plate.
    s += (f'  <path d="M{x0 + 78},{y0} H{x1 - 78} A78,78 0 0 1 {x1},{y0 + 78} V{y0 + 96} H{x0} V{y0 + 78} '
          f'A78,78 0 0 1 {x0 + 78},{y0} Z" fill="#454A55"/>\n')
    # Flash window (where the web burst starts).
    fx, fy = FLASH
    s += f'  <rect x="{fx - 62}" y="{fy - 26}" width="124" height="52" rx="14" fill="#FFF3C4"/>\n'
    # Lens: ring, barrel, glass, highlight.
    s += f'  <circle cx="{cx}" cy="{cy}" r="178" fill="#C9CED8"/>\n'
    s += f'  <circle cx="{cx}" cy="{cy}" r="150" fill="#1A1C22"/>\n'
    s += f'  <circle cx="{cx}" cy="{cy}" r="104" fill="#2F56C9"/>\n'
    s += f'  <circle cx="{cx}" cy="{cy}" r="58" fill="#17306F"/>\n'
    s += f'  <circle cx="{cx - 44}" cy="{cy - 44}" r="24" fill="#FFFFFF"/>\n'
    return s + TAIL


def web():
    """Flash burst drawn as a spider web: spokes fanning upward from the flash window, with
    sagging threads between neighbouring spokes (like a real orb web)."""
    cx, cy = FLASH
    angles = [-180 + 22.5 * i for i in range(9)]  # -180 … 0 degrees: upper half
    radius = 290
    s = HEAD
    s += ' <g fill="none" stroke="#FFD43B" stroke-linecap="round" stroke-linejoin="round">\n'
    for a in angles:
        r = math.radians(a)
        s += (f'  <line x1="{f(cx)}" y1="{f(cy)}" x2="{f(cx + radius * math.cos(r))}" '
              f'y2="{f(cy + radius * math.sin(r))}" stroke-width="22"/>\n')
    for ring in (110, 185, 260):
        d = ""
        for i, a in enumerate(angles):
            r = math.radians(a)
            p = (cx + ring * math.cos(r), cy + ring * math.sin(r))
            if i == 0:
                d += f"M{f(p[0])},{f(p[1])}"
            else:
                mid = math.radians(a - 11.25)
                sag = ring * 0.80  # control point pulled towards the centre: sagging thread
                q = (cx + sag * math.cos(mid), cy + sag * math.sin(mid))
                d += f" Q{f(q[0])},{f(q[1])} {f(p[0])},{f(p[1])}"
        s += f'  <path d="{d}" stroke-width="{18 if ring < 260 else 20}"/>\n'
    s += ' </g>\n'
    return s + TAIL


def wand():
    (ax, ay), (bx, by) = WAND_FROM, WAND_TO
    length = math.hypot(bx - ax, by - ay)
    angle = math.degrees(math.atan2(by - ay, bx - ax))
    w = 50
    tip = length * 0.24
    s = HEAD
    s += f' <g transform="translate({f(ax)},{f(ay)}) rotate({f(angle)})">\n'
    s += f'  <rect x="0" y="{-w / 2}" width="{f(length)}" height="{w}" rx="{w / 2}" fill="#15151A"/>\n'
    s += (f'  <path d="M{f(length - tip)},{-w / 2} H{f(length - w / 2)} A{w / 2},{w / 2} 0 0 1 {f(length - w / 2)},{w / 2} '
          f'H{f(length - tip)} Z" fill="#F4F4F6"/>\n')
    s += ' </g>\n'
    return s + TAIL


def star(x, y, r, inner=0.26):
    pts = []
    for i in range(8):
        a = math.radians(-90 + 45 * i)
        rr = r if i % 2 == 0 else r * inner
        pts.append(f"{f(x + rr * math.cos(a))},{f(y + rr * math.sin(a))}")
    return "M" + " L".join(pts) + " Z"


def sparkles():
    tx, ty = TIP
    s = HEAD
    for (x, y, r) in [(tx + 46, ty - 50, 74), (tx - 52, ty - 104, 36), (tx + 108, ty + 36, 30)]:
        s += f'  <path d="{star(x, y, r)}" fill="#FFF6C9"/>\n'
    return s + TAIL


files = {
    "01-hintergrund.svg": background(),
    "02-kamera.svg": camera(),
    "03-spinnennetz-blitz.svg": web(),
    "04-zauberstab.svg": wand(),
    "05-funkeln.svg": sparkles(),
}
for name, text in files.items():
    for d in (layers_dir, os.path.join(icon_dir, "Assets")):
        with open(os.path.join(d, name), "w") as fh:
            fh.write(text)


def layer(name):
    return {"image-name": name, "name": name[3:-4],
            "position": {"scale": 1, "translation-in-points": [0, 0]}}


def group(names, shadow="neutral", shadow_opacity=0.5, translucency=0.0, specular=True):
    return {
        "blur-material": None,
        "layers": [layer(n) for n in names],
        "lighting": "individual",
        "position": {"scale": 1, "translation-in-points": [0, 0]},
        "shadow": {"kind": shadow, "opacity": shadow_opacity},
        "specular": specular,
        "translucency": {"enabled": translucency > 0, "value": translucency},
    }


# Icon Composer lists groups top to bottom (first = front), layers likewise.
doc = {
    "fill": {"automatic-gradient": "extended-gray:0.22000,1.00000"},
    "groups": [
        group(["05-funkeln.svg", "04-zauberstab.svg"], shadow="neutral", shadow_opacity=0.55),
        group(["02-kamera.svg"], shadow="neutral", shadow_opacity=0.5),
        group(["03-spinnennetz-blitz.svg"], shadow="layer-color", shadow_opacity=0.45, translucency=0.15),
        group(["01-hintergrund.svg"], shadow="neutral", shadow_opacity=0, specular=False),
    ],
    "supported-platforms": {"circles": ["watchOS"], "squares": "shared"},
}
with open(os.path.join(icon_dir, "icon.json"), "w") as fh:
    json.dump(doc, fh, indent=2)
print("ok")
