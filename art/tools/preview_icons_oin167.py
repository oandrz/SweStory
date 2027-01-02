#!/usr/bin/env python3
"""OIN-167 review sheet: the three new icons beside the icons they replace.

Each icon is shown at 16x16 and at 11x11 (the size UIKit.rich uses for inline icons), on the
dark stat strip (panel_dark fill) and on a cream panel (panel_light fill), enlarged 6x.
The 11x11 copy is shrunk the way Godot's nearest filter does it, so it shows what players see.

Writes docs/art_reference/icons_oin167_compare.png. Pure Python 3 stdlib.
"""
import os, sys
sys.path.insert(0, os.path.dirname(__file__))
import gen_art_v2 as g

g.OUT = os.path.join(os.path.dirname(__file__), "..", "..", "docs", "art_reference")
SCALE = 6
DARK, CREAM = "k", "L"  # panel_dark_12 and panel_light_12 fills
PAIRS = [("Reputation", "heart", "rep"), ("Stress", "heart", "stress"), ("On call", "energy", "pager")]


def shrink(src, n=11):
    """Nearest-neighbour shrink, sampling pixel centres like Godot's nearest filter."""
    out = g.Canvas(n, n)
    for y in range(n):
        for x in range(n):
            out.px[y][x] = src.px[int((y + .5) * src.h / n)][int((x + .5) * src.w / n)]
    return out


def enlarge(src, s):
    out = g.Canvas(src.w * s, src.h * s)
    for y in range(src.h * s):
        for x in range(src.w * s):
            out.px[y][x] = src.px[y // s][x // s]
    return out


def swatch(ic, bg):
    """One cell: the 16px icon, then the 11px icon with a text sample after it."""
    c = g.Canvas(CELL_W, ROW_H, bg)
    c.blit(ic, 6, 3)
    c.blit(shrink(ic), 30, 6)
    g.text(c, "+2", 43, 6, "W" if bg == DARK else "K")
    return c


cols = [("Today", DARK), ("Today", CREAM), ("New", DARK), ("New", CREAM)]
HEAD, ROW_H, FOOT = 16, 22, 30
LABEL_W = max(g.text_width(n) for n, _, _ in PAIRS) + 6
CELL_W = max(60, max(g.text_width(t + " on cream") for t, _ in cols) + 4)
NOTE = ["Each cell: 16x16 icon, then 11x11 icon, the size icons get in text lines.",
        "The 11x11 copy is shrunk like Godot does it. Enlarged 6x."]
W = LABEL_W + len(cols) * (CELL_W + 2) + 2
H = HEAD + len(PAIRS) * (ROW_H + 2) + FOOT
sheet = g.Canvas(W, H, "W")
for i, (title, bg) in enumerate(cols):
    x = LABEL_W + i * (CELL_W + 2)
    g.text(sheet, title + (" on dark" if bg == DARK else " on cream"), x + 1, 3, "K")
for r, (name, old, new) in enumerate(PAIRS):
    y = HEAD + r * (ROW_H + 2)
    g.text(sheet, name, 2, y + 7, "K")
    for i, (title, bg) in enumerate(cols):
        x = LABEL_W + i * (CELL_W + 2)
        sheet.rect(x - 1, y - 1, x + CELL_W, y + ROW_H, "K")
        sheet.blit(swatch(g.icon(old if title == "Today" else new), bg), x, y)

for i, line in enumerate(NOTE):
    g.text(sheet, line, 2, H - FOOT + 3 + i * 13, "g")
os.makedirs(g.OUT, exist_ok=True)
enlarge(sheet, SCALE).save("icons_oin167_compare.png")
print("wrote docs/art_reference/icons_oin167_compare.png", W * SCALE, "x", H * SCALE)
