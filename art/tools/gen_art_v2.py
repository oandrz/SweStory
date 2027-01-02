#!/usr/bin/env python3
"""SWEStory art style v2 generator (original pixel art, pure stdlib).

Revision driven by the taste-panel UAT (OIN-8 style-uat-report).
Everything is drawn from code here; no external images are read or traced.
Outputs PNGs into art/review_v2/.
"""
import os, struct, zlib, random

OUT = os.path.join(os.path.dirname(__file__), "..", "art", "review_v2")

# ---------------------------------------------------------------- palette "Cozy 32 v2"
PALETTE = [
    ("K", "2b2135", "outline / deepest shadow (plum, never pure black)"),
    ("k", "4a3a52", "dark UI panel, chairs, server, monitor backs"),
    ("g", "7a6e7f", "metal, mid grey"),
    ("G", "b8adb3", "light grey, laptop lids, kitchen tile"),
    ("W", "f4ece1", "cream white (paper, highlights)"),
    ("w", "c98f5a", "wood light (floor, desk top)"),
    ("v", "a26a43", "wood mid (desk front)"),
    ("H", "5a3b2e", "wood dark / brown hair / deep-skin shade (merged)"),
    ("L", "e8d6b8", "wall cream, UI panel"),
    ("l", "cdb593", "wall shade, UI panel shade"),
    ("T", "5e9c8f", "teal (player hoodie, rugs)"),
    ("t", "3f7471", "teal dark"),
    ("P", "8cc084", "leaf light, success / done"),
    ("p", "4c7d4a", "leaf dark"),
    ("E", "c6e07a", "NEW lime: fresh leaves, 'hire' highlight"),
    ("R", "d9614c", "tomato red (alerts, hoodie)"),
    ("x", "a63d40", "red dark, auburn hair"),
    ("O", "f2a541", "amber (money, player marker)"),
    ("o", "c4762c", "amber dark, terracotta, floor seams"),
    ("Y", "f7d774", "butter yellow (energy, selected button)"),
    ("Z", "ffcf8a", "NEW lamp glow (evening light pools)"),
    ("B", "5b8fd6", "blue (screens, work)"),
    ("b", "3a5a9e", "blue dark (screen bg, jeans)"),
    ("C", "a8e0ec", "screen glow cyan, glass"),
    ("U", "4b4a85", "NEW night violet (evening, blue-black hair)"),
    ("M", "c77dab", "mauve (sofa, accent)"),
    ("m", "8e5486", "mauve dark"),
    ("S", "f5cfae", "skin light"),
    ("s", "dba684", "skin light shade"),
    ("N", "c48a62", "skin medium"),
    ("D", "8a5a3c", "skin deep / skin medium shade (merged)"),
    ("r", "ee9b8f", "blush"),
]
assert len(PALETTE) == 32
COL = {k: tuple(int(h[i:i + 2], 16) for i in (0, 2, 4)) + (255,) for k, h, _ in PALETTE}


def rgba(k, a):
    return COL[k][:3] + (a,)


# ---------------------------------------------------------------- canvas
class Canvas:
    def __init__(self, w, h, fill=None):
        self.w, self.h = w, h
        if isinstance(fill, str):
            fill = COL[fill]
        self.px = [[fill] * w for _ in range(h)]

    def get(self, x, y):
        if 0 <= x < self.w and 0 <= y < self.h:
            return self.px[y][x]
        return None

    def set(self, x, y, c):
        if 0 <= x < self.w and 0 <= y < self.h and c is not None:
            if isinstance(c, str):
                c = COL[c]
            if c[3] < 255:
                base = self.px[y][x]
                if base is None:
                    self.px[y][x] = c
                    return
                a = c[3] / 255
                self.px[y][x] = tuple(int(base[i] * (1 - a) + c[i] * a) for i in range(3)) + (255,)
            else:
                self.px[y][x] = c

    def rect(self, x0, y0, x1, y1, c):
        for y in range(y0, y1 + 1):
            for x in range(x0, x1 + 1):
                self.set(x, y, c)

    def blit(self, src, ox, oy, flip=False):
        for y in range(src.h):
            for x in range(src.w):
                c = src.px[y][src.w - 1 - x if flip else x]
                if c is not None:
                    self.set(ox + x, oy + y, c)

    def grid(self, rows, ox=0, oy=0):
        for y, row in enumerate(rows):
            for x, ch in enumerate(row):
                if ch != ".":
                    self.set(ox + x, oy + y, ch)
        return self

    def outline(self, c="K"):
        add = []
        for y in range(self.h):
            for x in range(self.w):
                if self.px[y][x] is None:
                    for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                        n = self.get(x + dx, y + dy)
                        if n is not None and n != COL[c]:
                            add.append((x, y)); break
        for x, y in add:
            self.set(x, y, c)
        return self

    def save(self, name, scale=1):
        path = os.path.join(OUT, name)
        raw = bytearray()
        for y in range(self.h):
            line = bytearray([0])
            for x in range(self.w):
                line += bytes(self.px[y][x] or (0, 0, 0, 0)) * scale
            for _ in range(scale):
                raw += line
        def chunk(t, d):
            return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)
        png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", self.w * scale, self.h * scale, 8, 6, 0, 0, 0))
        png += chunk(b"IDAT", zlib.compress(bytes(raw), 9)) + chunk(b"IEND", b"")
        with open(path, "wb") as f:
            f.write(png)


def circle(cv, cx, cy, r, col):
    for y in range(int(cy - r) - 1, int(cy + r) + 2):
        for x in range(int(cx - r) - 1, int(cx + r) + 2):
            if (x - cx) ** 2 + (y - cy) ** 2 <= r * r:
                cv.set(x, y, col)


# ---------------------------------------------------------------- "Desk 9" font: original, cap 9 px, lowercase
F = {
 "A": ".###. #...# #...# #...# ##### #...# #...# #...# #...#",
 "B": "####. #...# #...# #...# ####. #...# #...# #...# ####.",
 "C": ".###. #...# #.... #.... #.... #.... #.... #...# .###.",
 "D": "####. #...# #...# #...# #...# #...# #...# #...# ####.",
 "E": "##### #.... #.... #.... ####. #.... #.... #.... #####",
 "F": "##### #.... #.... #.... ####. #.... #.... #.... #....",
 "G": ".###. #...# #.... #.... #.### #...# #...# #...# .####",
 "H": "#...# #...# #...# #...# ##### #...# #...# #...# #...#",
 "I": "### .#. .#. .#. .#. .#. .#. .#. ###",
 "J": "..### ...#. ...#. ...#. ...#. ...#. #..#. #..#. .##..",
 "K": "#...# #..#. #.#.. ##... ##... #.#.. #..#. #...# #...#",
 "L": "#.... #.... #.... #.... #.... #.... #.... #.... #####",
 "M": "#...# ##.## #.#.# #.#.# #...# #...# #...# #...# #...#",
 "N": "#...# ##..# ##..# #.#.# #.#.# #..## #..## #...# #...#",
 "O": ".###. #...# #...# #...# #...# #...# #...# #...# .###.",
 "P": "####. #...# #...# #...# ####. #.... #.... #.... #....",
 "Q": ".###. #...# #...# #...# #...# #...# #.#.# #..#. .##.#",
 "R": "####. #...# #...# #...# ####. #.#.. #..#. #...# #...#",
 "S": ".###. #...# #.... #.... .###. ....# ....# #...# .###.",
 "T": "##### ..#.. ..#.. ..#.. ..#.. ..#.. ..#.. ..#.. ..#..",
 "U": "#...# #...# #...# #...# #...# #...# #...# #...# .###.",
 "V": "#...# #...# #...# #...# #...# #...# .#.#. .#.#. ..#..",
 "W": "#...# #...# #...# #...# #.#.# #.#.# #.#.# ##.## #...#",
 "X": "#...# #...# .#.#. .#.#. ..#.. .#.#. .#.#. #...# #...#",
 "Y": "#...# #...# .#.#. .#.#. ..#.. ..#.. ..#.. ..#.. ..#..",
 "Z": "##### ....# ...#. ...#. ..#.. .#... .#... #.... #####",
 "0": ".###. #...# #..## #..## #.#.# ##..# ##..# #...# .###.",
 "1": "..#.. .##.. #.#.. ..#.. ..#.. ..#.. ..#.. ..#.. #####",
 "2": ".###. #...# ....# ....# ...#. ..#.. .#... #.... #####",
 "3": ".###. #...# ....# ....# ..##. ....# ....# #...# .###.",
 "4": "...#. ..##. .#.#. #..#. #..#. ##### ...#. ...#. ...#.",
 "5": "##### #.... #.... ####. ....# ....# ....# #...# .###.",
 "6": "..##. .#... #.... #.... ####. #...# #...# #...# .###.",
 "7": "##### ....# ....# ...#. ...#. ..#.. ..#.. ..#.. ..#..",
 "8": ".###. #...# #...# #...# .###. #...# #...# #...# .###.",
 "9": ".###. #...# #...# #...# .#### ....# ....# ...#. .##..",
 "a": "..... ..... ..... .###. ....# .#### #...# #...# .####",
 "b": "#.... #.... #.... ####. #...# #...# #...# #...# ####.",
 "c": "..... ..... ..... .###. #...# #.... #.... #...# .###.",
 "d": "....# ....# ....# .#### #...# #...# #...# #...# .####",
 "e": "..... ..... ..... .###. #...# ##### #.... #...# .###.",
 "f": "..##. .#... .#... ####. .#... .#... .#... .#... .#...",
 "g": "..... ..... ..... .#### #...# #...# #...# #...# .#### ....# .###.",
 "h": "#.... #.... #.... ####. #...# #...# #...# #...# #...#",
 "i": "... .#. ... ##. .#. .#. .#. .#. ###",
 "j": "... ..# ... .## ..# ..# ..# ..# ..# #.# .#.",
 "k": "#.... #.... #.... #..#. #.#.. ##... #.#.. #..#. #...#",
 "l": "##. .#. .#. .#. .#. .#. .#. .#. ###",
 "m": "..... ..... ..... ##.#. #.#.# #.#.# #.#.# #.#.# #.#.#",
 "n": "..... ..... ..... ####. #...# #...# #...# #...# #...#",
 "o": "..... ..... ..... .###. #...# #...# #...# #...# .###.",
 "p": "..... ..... ..... ####. #...# #...# #...# #...# ####. #.... #....",
 "q": "..... ..... ..... .#### #...# #...# #...# #...# .#### ....# ....#",
 "r": "..... ..... ..... #.##. ##..# #.... #.... #.... #....",
 "s": "..... ..... ..... .#### #.... .###. ....# ....# ####.",
 "t": ".#... .#... .#... ####. .#... .#... .#... .#..# ..##.",
 "u": "..... ..... ..... #...# #...# #...# #...# #...# .####",
 "v": "..... ..... ..... #...# #...# #...# .#.#. .#.#. ..#..",
 "w": "..... ..... ..... #...# #...# #.#.# #.#.# #.#.# .#.#.",
 "x": "..... ..... ..... #...# .#.#. ..#.. ..#.. .#.#. #...#",
 "y": "..... ..... ..... #...# #...# #...# #...# #...# .#### ....# .###.",
 "z": "..... ..... ..... ##### ...#. ..#.. .#... #.... #####",
 "$": "..#.. .###. #.#.# #.#.. .###. ..#.# #.#.# .###. ..#..",
 ":": ".. .. .. ## ## .. .. ## ##",
 ".": ".. .. .. .. .. .. .. ## ##",
 ",": ".. .. .. .. .. .. .. ## ## .# #.",
 "!": "## ## ## ## ## ## .. ## ##",
 "?": ".###. #...# ....# ...#. ..#.. ..#.. ..... ..#.. ..#..",
 "/": "....# ....# ...#. ...#. ..#.. .#... .#... #.... #....",
 "+": "..... ..... ..#.. ..#.. ##### ..#.. ..#.. ..... .....",
 "-": ".... .... .... .... #### .... .... .... ....",
 "%": "##..# ##..# ...#. ...#. ..#.. .#... .#... #..## #..##",
 "'": "## ## #. .. .. .. .. .. ..",
}
CAP, LINE = 9, 13


def glyph(ch):
    return F[ch].split()


def text_width(s, bold=False):
    """Inked width in px: excludes the trailing 1 px advance after the last glyph.
    Godot measures the full advance, so Label/Font.get_string_size() = text_width(s) + 1."""
    w = 0
    for ch in s:
        w += 3 if ch == " " else len(glyph(ch)[0]) + (1 if bold else 0)
        w += 1
    return w - 1


def text(cv, s, x, y, c="K", outline=None, bold=False):
    if outline:
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                if dx or dy:
                    text(cv, s, x + dx, y + dy, outline, bold=bold)
    for ch in s:
        if ch == " ":
            x += 4; continue
        g = glyph(ch)
        for gy, row in enumerate(g):
            for gx, p in enumerate(row):
                if p == "#":
                    cv.set(x + gx, y + gy, c)
                    if bold:
                        cv.set(x + gx + 1, y + gy, c)
        x += len(g[0]) + 1 + (1 if bold else 0)


# ---------------------------------------------------------------- characters (16x24)
CAST = {
    # skin, skin shade, hair style, hair, hair hl, shirt, shirt shade, pants
    "player":     ("S", "s", "short", "H", "v", "T", "t", "b"),
    "coworker_a": ("D", "H", "long", "U", "B", "M", "m", "k"),
    "coworker_b": ("N", "D", "curly", "O", "Y", "R", "x", "H"),
    "coworker_c": ("S", "s", "bun", "x", "R", "B", "b", "t"),
}


def make_char(name, facing, pose):
    sk, sks, style, hr, hrh, sh, shs, pa = CAST[name]
    player = name == "player"
    cv = Canvas(16, 24)
    f = int(pose[-1]) if pose[-1].isdigit() else 0
    walk = pose.startswith("walk")
    seated = pose.startswith("type")
    by = -1 if walk and f in (1, 3) else 0          # walk bob
    hy = by + (1 if pose == "idle1" or (seated and f == 2) else 0)
    shoe = "k" if pa != "k" else "K"

    def body_rect(x0, y0, x1, y1, c):
        cv.rect(x0, y0 + by, x1, y1 + by, c)

    # --- player hood (behind head, signature silhouette)
    if player:
        if facing == "down":
            body_rect(3, 10, 12, 12, sh); body_rect(4, 11, 11, 11, shs)
        elif facing == "up":
            body_rect(4, 10, 11, 14, shs); body_rect(5, 10, 10, 10, sh)
        else:
            body_rect(3, 11, 4, 13, shs)

    # --- body
    if facing in ("down", "up"):
        body_rect(4, 12, 11, 18, sh)
        body_rect(4, 18, 11, 18, shs); body_rect(11, 13, 11, 17, shs)
        if facing == "down":
            if player:
                body_rect(6, 13, 6, 14, "O"); body_rect(9, 13, 9, 14, "O")   # drawstrings
            else:
                body_rect(7, 12, 8, 12, "W")
        if player and facing == "up":
            body_rect(5, 12, 10, 14, shs)  # hood on back
        if seated:
            la, ra = (13, 15), (13, 15)
            if f == 1: la = (12, 14)
            if f == 3: ra = (12, 14)
            cv.rect(3, la[0], 3, la[1], shs); cv.set(3, la[1] + 1, sk)
            cv.rect(12, ra[0], 12, ra[1], shs); cv.set(12, ra[1] + 1, sk)
        else:
            lo = hi = 0
            if walk and f == 1: lo, hi = -2, 1
            if walk and f == 3: lo, hi = 1, -2
            cv.rect(3, 13 + by, 3, 16 + lo + by, shs); cv.set(3, 17 + lo + by, sk)
            cv.rect(12, 13 + by, 12, 16 + hi + by, shs); cv.set(12, 17 + hi + by, sk)
            cv.rect(5, 18, 10, 19, pa)
            ll = 22 - (1 if walk and f == 1 else 0)
            rl = 22 - (1 if walk and f == 3 else 0)
            cv.rect(5, 20, 6, ll, pa); cv.rect(5, ll, 6, ll, shoe)
            cv.rect(9, 20, 10, rl, pa); cv.rect(9, rl, 10, rl, shoe)
    else:
        body_rect(5, 12, 10, 18, sh); body_rect(5, 18, 10, 18, shs)
        ax = {0: 7, 1: 9, 2: 7, 3: 5}[f] if walk else 7
        cv.rect(ax, 13 + by, ax + 1, 16 + by, shs); cv.rect(ax, 17 + by, ax + 1, 17 + by, sk)
        cv.set(ax - 1 if ax > 5 else ax + 2, 14 + by, shs)
        cv.rect(6, 18, 9, 19, pa)
        if walk and f in (1, 3):
            cv.rect(5, 20, 6, 22, pa); cv.rect(5, 22, 6, 22, shoe)
            cv.rect(9, 20, 10, 22, pa); cv.rect(9, 22, 11, 22, shoe)
        else:
            cv.rect(6, 20, 9, 22, pa); cv.rect(6, 22, 10, 22, shoe)

    # --- head
    for y in range(3, 12):
        for x in range(4, 12):
            if (x, y) in ((4, 3), (11, 3), (4, 11), (11, 11)):
                continue
            cv.set(x, y + hy, sk)
    cv.rect(5, 11 + hy, 10, 11 + hy, sks)

    def H(x, y, c=None):
        cv.set(x, y + hy, c or hr)

    if facing == "down":
        for x in range(5, 11): H(x, 3)
        for y in (4, 5):
            for x in range(4, 12): H(x, y)
        for x in (4, 5, 10, 11): H(x, 6)
        H(6, 4, hrh); H(7, 4, hrh); H(8, 4, hrh)
        if style == "short":
            H(6, 6); H(7, 6)
        if style == "long":
            for y in range(4, 14): H(3, y); H(12, y)
            for y in range(6, 11): H(4, y); H(11, y)
            H(3, 5, hrh); H(3, 6, hrh)
        if style == "bun":
            for x in range(6, 10): H(x, 1); H(x, 2)
            H(7, 1, hrh)
        if style == "curly":
            for x in (4, 5, 7, 8, 10, 11): H(x, 2)
            for y in range(3, 7): H(3, y); H(12, y)
            H(3, 7); H(12, 7); H(8, 6); H(9, 3, hrh)
        # eyes: looking down at keyboard when typing
        for x in (6, 9):
            if seated:
                cv.set(x, 9 + hy, "K")
            else:
                cv.set(x, 8 + hy, "K"); cv.set(x, 9 + hy, "K")
        cv.set(5, 10 + hy, "r"); cv.set(10, 10 + hy, "r")
    elif facing == "up":
        for y in range(3, 11):
            for x in range(4, 12):
                if (x, y) not in ((4, 3), (11, 3)):
                    H(x, y)
        H(6, 4, hrh); H(7, 4, hrh); H(8, 5, hrh)
        cv.rect(5, 11 + hy, 10, 11 + hy, sks)
        if style == "long":
            for y in range(11, 15):
                for x in range(4, 12): H(x, y)
            H(6, 8, hrh); H(9, 10, hrh)
        if style == "bun":
            for x in range(6, 10): H(x, 1); H(x, 2)
            H(7, 1, hrh)
        if style == "curly":
            for x in (4, 5, 7, 8, 10, 11): H(x, 2)
            for y in range(3, 9): H(3, y); H(12, y)
    else:
        for x in range(5, 11): H(x, 3)
        for y in (4, 5):
            for x in range(4, 12): H(x, y)
        for y in range(6, 11):
            for x in range(4, 7): H(x, y)
        H(11, 6); H(7, 4, hrh); H(8, 4, hrh)
        cv.set(12, 8 + hy, sk)
        cv.set(9, 8 + hy, "K"); cv.set(9, 9 + hy, "K"); cv.set(8, 10 + hy, "r")
        if style == "long":
            for y in range(6, 15): H(3, y); H(4, y)
            for y in range(11, 15): H(5, y)
            H(4, 7, hrh)
        if style == "bun":
            for x in range(3, 6): H(x, 2); H(x, 3)
            H(2, 3); H(4, 2, hrh)
        if style == "curly":
            for x in (4, 6, 8, 10): H(x, 2)
            for y in range(3, 10): H(3, y)
            H(12, 5)
    if player:  # signature cowlick
        H(8, 2); H(9, 1); H(9, 2, hrh) if facing != "side" else H(7, 2)
    return cv.outline()


SHEET_LAYOUT = [
    [("down", "idle0"), ("down", "idle1"), ("up", "idle0"), ("side", "idle0")],
    [("down", "walk0"), ("down", "walk1"), ("down", "walk2"), ("down", "walk3")],
    [("up", "walk0"), ("up", "walk1"), ("up", "walk2"), ("up", "walk3")],
    [("side", "walk0"), ("side", "walk1"), ("side", "walk2"), ("side", "walk3")],
    [("down", "type0"), ("down", "type1"), ("down", "type2"), ("down", "type3")],
]


def char_sheet(name):
    sh = Canvas(64, 120)
    for r, row in enumerate(SHEET_LAYOUT):
        for c, cell in enumerate(row):
            sh.blit(make_char(name, *cell), c * 16, r * 24)
    return sh


# ---------------------------------------------------------------- tiles
def tile_floor(variant=0, shadow=False):
    # wide vertical floorboards (8 px), one seam colour, sparse grain, rare end-joints
    t = Canvas(16, 16, "w")
    t.rect(7, 0, 7, 15, "o"); t.rect(15, 0, 15, 15, "o")
    grain = [(2, 3), (4, 10), (11, 6), (13, 13)] if variant == 0 else [(3, 6), (10, 2), (12, 11)]
    for gx, gy in grain:
        t.set(gx, gy, "v"); t.set(gx, gy + 1, "v")
    if variant == 1:
        t.rect(0, 9, 6, 9, "o")
    if shadow:
        for y in range(4):
            for x in range(16):
                t.set(x, y, rgba("K", 80 - y * 18))
    return t


def tile_kitchen():
    t = Canvas(16, 16)
    for y in range(16):
        for x in range(16):
            t.set(x, y, "W" if ((x // 8) + (y // 8)) % 2 == 0 else "C")
    return t


def tile_concrete():
    t = Canvas(16, 16, "G")
    rnd = random.Random(3)
    for _ in range(10):
        t.set(rnd.randrange(16), rnd.randrange(16), "g")
    return t


def tile_wall_upper():
    t = Canvas(16, 16, "L")
    t.rect(0, 0, 15, 0, "H"); t.rect(0, 1, 15, 2, "v"); t.rect(0, 3, 15, 3, "l")
    return t


def tile_wall_lower():
    t = Canvas(16, 16, "L")
    t.rect(0, 10, 15, 10, "l"); t.rect(0, 11, 15, 14, "v"); t.rect(0, 11, 15, 11, "w"); t.rect(0, 15, 15, 15, "H")
    return t


def tile_rug():
    t = Canvas(16, 16, "T")
    for y in range(0, 16, 4):
        for x in range(0, 16, 4):
            t.set(x + (2 if (y // 4) % 2 else 0), y + 1, "t")
    return t


# ---------------------------------------------------------------- props
def prop_desk(tall=False):
    h = 28 if tall else 21
    d = Canvas(34, h)
    d.rect(1, 1, 32, 9, "w")
    d.rect(1, 10, 32, 15, "v"); d.rect(1, 15, 32, 15, "H")
    d.rect(23, 11, 30, 14, "w"); d.rect(26, 12, 27, 12, "H")
    d.rect(2, 16, 3, h - 2, "H"); d.rect(30, 16, 31, h - 2, "H")
    if tall:
        d.rect(2, 21, 31, 21, "g")
    return d.outline()


def prop_laptop_back(seed=0):
    l = Canvas(15, 10)
    l.rect(1, 1, 13, 7, "G"); l.rect(1, 1, 13, 1, "W")
    rnd = random.Random(seed)
    for _ in range(3):
        x, y = rnd.randrange(2, 11), rnd.randrange(3, 6)
        c = rnd.choice("RPBYMO")
        l.rect(x, y, x + 1, y + 1, c)
    l.rect(0, 8, 14, 8, "g")
    return l.outline()


def prop_monitor_back(note=True):
    m = Canvas(14, 15)
    m.rect(1, 1, 12, 8, "k"); m.rect(2, 2, 11, 2, "g")
    m.rect(6, 9, 7, 11, "g"); m.rect(4, 12, 9, 12, "g")
    if note:
        m.rect(9, 5, 11, 7, "Y")
    return m.outline()


def prop_keyboard():
    k = Canvas(14, 6)
    k.rect(1, 1, 12, 4, "k")
    for x in range(2, 12, 2):
        k.set(x, 2, "W"); k.set(x + 1, 3, "G")
    k.set(2, 3, "R"); k.set(11, 2, "O")
    return k.outline()


def prop_headphones():
    return Canvas(9, 8).grid([
        ".........", "..kkkkk..", ".k.....k.", ".k.....k.", "RR.....RR", "RR.....RR", ".........", "........."]).outline()


def prop_duck():
    return Canvas(8, 8).grid([
        "........", "...YY...", "..YKYOO.", "..YYY...", ".YYYYYY.", ".YYYYYO.", "..OOOO..", "........"]).outline()


def prop_can(c="B"):
    k = Canvas(5, 7); k.rect(1, 1, 3, 5, c); k.rect(1, 3, 3, 3, "W"); k.rect(1, 1, 3, 1, "G")
    return k.outline()


def prop_succulent():
    s = Canvas(8, 9)
    s.rect(2, 5, 5, 7, "o"); s.rect(2, 5, 5, 5, "O")
    s.set(3, 2, "E"); s.set(4, 2, "P"); s.rect(2, 3, 5, 4, "P"); s.set(1, 3, "E"); s.set(6, 3, "p")
    return s.outline()


def prop_mug(c="B"):
    m = Canvas(7, 7); m.rect(1, 2, 3, 5, "W"); m.rect(1, 3, 3, 3, c); m.set(4, 3, "W"); m.set(4, 4, "W")
    return m.outline()


def prop_photo():
    p = Canvas(7, 8); p.rect(1, 1, 5, 6, "H"); p.rect(2, 2, 4, 4, "C"); p.rect(2, 5, 4, 5, "P")
    return p.outline()


def prop_desk_lamp():
    return Canvas(9, 12).grid([
        ".........", "...OOOO..", "..OYYYYO.", "...g.....", "...g.....", "....g....", "....g....",
        ".....g...", ".....g...", "...kkkk..", "...kkkk..", "........."]).outline()


def prop_chair_back():
    c = Canvas(16, 12)
    c.rect(3, 1, 12, 9, "k"); c.rect(4, 2, 11, 2, "g")
    return c.outline()


def prop_chair_tucked():
    c = Canvas(16, 8)
    c.rect(4, 1, 11, 4, "k"); c.rect(5, 1, 10, 1, "g"); c.rect(7, 5, 8, 6, "g")
    return c.outline()


def prop_server(frame=0):
    s = Canvas(18, 34)
    s.rect(1, 1, 16, 30, "k"); s.rect(2, 2, 15, 2, "g")
    rnd = random.Random(11 + frame)
    for i, y in enumerate(range(4, 29, 4)):
        s.rect(3, y, 14, y + 2, "K")
        s.rect(5, y + 1, 9, y + 1, "g")
        for j, x in enumerate((11, 13)):
            on = rnd.random() < 0.6
            s.set(x, y + 1, rnd.choice("PPB") if on else "k")
        if i == 2:
            s.set(13, y + 1, "R" if frame else "O")
    s.rect(2, 31, 3, 32, "K"); s.rect(14, 31, 15, 32, "K")
    return s.outline()


def prop_build_light(passing=True):
    b = Canvas(9, 16)
    b.rect(1, 1, 7, 13, "k")
    circle(b, 4, 4, 2.2, "P" if passing else "p")
    circle(b, 4, 10, 2.2, "x" if passing else "R")
    b.set(3, 3, "W") if passing else b.set(3, 9, "W")
    b.rect(4, 14, 4, 14, "g")
    return b.outline()


def prop_metrics_tv():
    t = Canvas(34, 21)
    t.rect(1, 1, 32, 18, "k"); t.rect(2, 2, 31, 17, "b")
    pts = [(4, 14), (8, 12), (12, 13), (16, 9), (20, 10), (24, 6), (29, 4)]
    for (x0, y0), (x1, y1) in zip(pts, pts[1:]):
        for i in range(x1 - x0 + 1):
            t.set(x0 + i, y0 + (y1 - y0) * i // max(1, x1 - x0), "P")
    for i, h in enumerate((2, 3, 5, 4)):
        t.rect(4 + i * 3, 16 - h, 5 + i * 3, 16, "O")
    t.rect(22, 13, 30, 13, "C"); t.rect(22, 15, 27, 15, "C")
    t.rect(16, 19, 17, 19, "g")
    return t.outline()


def prop_whiteboard():
    w = Canvas(46, 26)
    w.rect(1, 1, 44, 21, "G"); w.rect(2, 2, 43, 20, "W")
    for x in (16, 30):
        w.rect(x, 4, x, 18, "G")
    for x, y, c in [(4, 4, "Y"), (9, 4, "M"), (4, 10, "Y"), (19, 4, "C"), (24, 9, "Y"), (33, 4, "P"), (38, 4, "P"), (33, 10, "E")]:
        w.rect(x, y, x + 3, y + 3, c); w.rect(x, y + 3, x + 3, y + 3, {"Y": "O", "M": "m", "C": "B", "P": "p", "E": "P"}[c])
    w.rect(4, 17, 12, 17, "B"); w.rect(19, 15, 27, 15, "R"); w.rect(19, 17, 24, 17, "R")
    w.rect(3, 22, 42, 22, "g"); w.rect(36, 21, 40, 21, "R")
    return w.outline()


def prop_window(night=False):
    w = Canvas(34, 24)
    w.rect(1, 1, 32, 21, "W")
    sky, lo = ("U", "K") if night else ("C", "B")
    w.rect(3, 3, 30, 19, sky)
    for x, h in ((4, 4), (8, 6), (12, 3), (19, 7), (24, 4), (27, 5)):
        w.rect(x, 19 - h, x + 3, 19, "b" if not night else "k")
        if night:
            w.set(x + 1, 19 - h + 1, "Z"); w.set(x + 2, 19 - h + 3, "Y")
    if night:
        w.rect(7, 5, 8, 6, "W")
    else:
        w.rect(6, 5, 11, 6, "W"); w.rect(8, 4, 10, 4, "W"); w.rect(21, 7, 25, 7, "W")
    w.rect(16, 3, 17, 19, "W"); w.rect(1, 21, 32, 22, "l")
    return w.outline()


def prop_plant(big=True):
    p = Canvas(16, 26)
    for cx, cy, r in ((8, 9, 4.6), (5, 13, 3.6), (11, 13, 3.6), (8, 5, 3.2)):
        circle(p, cx, cy, r, "p")
    for cx, cy, r in ((7, 8, 2.6), (4.5, 12, 1.8), (10.5, 12, 1.8), (8, 4, 1.6)):
        circle(p, cx, cy, r, "P")
    p.set(7, 3, "E"); p.set(6, 7, "E"); p.set(4, 11, "E")
    p.rect(4, 17, 11, 17, "O"); p.rect(4, 18, 11, 18, "o")
    p.rect(5, 19, 10, 23, "o"); p.rect(9, 19, 10, 23, "x")
    return p.outline()


def prop_bookshelf():
    b = Canvas(34, 34)
    b.rect(1, 1, 32, 32, "H")
    rnd = random.Random(7)
    for sy in (3, 13, 23):
        b.rect(3, sy, 30, sy + 7, "K")
        x = 3
        while x < 30:
            w = rnd.choice((2, 2, 3)); h = rnd.choice((5, 6, 7, 8))
            b.rect(x, sy + 8 - h, min(30, x + w - 1), sy + 7, rnd.choice("RBPOMTCx"))
            x += w + (1 if rnd.random() < 0.25 else 0)
        b.rect(2, sy + 8, 31, sy + 8, "v")
    return b.outline()


def prop_sofa():
    s = Canvas(42, 22)
    s.rect(1, 1, 40, 9, "m"); s.rect(2, 2, 39, 3, "M")
    s.rect(1, 8, 40, 16, "M"); s.rect(1, 16, 40, 16, "m")
    s.rect(1, 4, 5, 17, "m"); s.rect(36, 4, 40, 17, "m")
    s.rect(20, 9, 21, 15, "m"); s.rect(3, 18, 4, 19, "H"); s.rect(37, 18, 38, 19, "H")
    s.rect(8, 5, 13, 9, "Y"); s.rect(9, 6, 12, 6, "W"); s.rect(28, 5, 33, 9, "T")
    return s.outline()


def prop_round_table():
    t = Canvas(30, 20)
    for y in range(1, 12):
        for x in range(1, 29):
            if ((x - 14.5) / 13.5) ** 2 + ((y - 6) / 5.5) ** 2 <= 1:
                t.set(x, y, "w")
    t.rect(4, 9, 25, 10, "v")
    t.rect(13, 12, 16, 16, "H"); t.rect(10, 17, 19, 17, "H")
    t.rect(8, 4, 11, 6, "W"); t.rect(19, 3, 21, 6, "B")  # papers + tablet
    return t.outline()


def prop_stool():
    s = Canvas(12, 10)
    s.rect(1, 1, 10, 4, "T"); s.rect(1, 1, 10, 1, "E"); s.rect(1, 4, 10, 4, "t"); s.rect(5, 5, 6, 7, "g")
    return s.outline()


def prop_beanbag():
    b = Canvas(16, 12)
    circle(b, 7.5, 6.5, 5.5, "O"); circle(b, 6, 5, 2.5, "Y"); b.rect(3, 9, 12, 10, "o")
    return b.outline()


def prop_counter():
    c = Canvas(50, 24)
    c.rect(1, 1, 48, 6, "G"); c.rect(1, 1, 48, 1, "W")
    c.rect(1, 7, 48, 20, "L"); c.rect(1, 20, 48, 20, "l")
    for x0 in (2, 18, 34):
        c.rect(x0, 9, x0 + 13, 19, "W"); c.rect(x0 + 13, 9, x0 + 13, 19, "l"); c.rect(x0 + 5, 11, x0 + 8, 11, "g")
    return c.outline()


def prop_coffee():
    c = Canvas(14, 18)
    c.rect(1, 1, 12, 15, "k"); c.rect(2, 2, 11, 5, "g"); c.rect(3, 3, 4, 3, "R"); c.rect(6, 3, 7, 3, "P")
    c.rect(3, 7, 10, 13, "K"); c.rect(5, 7, 8, 8, "g"); c.rect(5, 10, 8, 13, "W"); c.rect(9, 11, 9, 12, "W")
    c.rect(6, 10, 7, 10, "H"); c.rect(1, 15, 12, 15, "g")
    return c.outline()


def prop_fridge():
    f = Canvas(18, 32)
    f.rect(1, 1, 16, 29, "W"); f.rect(15, 1, 16, 29, "G"); f.rect(1, 11, 16, 11, "G")
    f.rect(3, 5, 3, 8, "g"); f.rect(3, 14, 3, 19, "g")
    f.rect(8, 3, 10, 5, "Y"); f.rect(11, 6, 13, 8, "M"); f.rect(6, 14, 9, 16, "P")  # magnets/notes
    f.rect(2, 30, 3, 30, "K"); f.rect(14, 30, 15, 30, "K")
    return f.outline()


def prop_cooler():
    c = Canvas(14, 30)
    c.rect(3, 1, 10, 9, "C"); c.rect(4, 2, 5, 7, "W"); c.rect(3, 9, 10, 9, "B")
    c.rect(2, 10, 11, 27, "W"); c.rect(11, 10, 11, 27, "G"); c.rect(2, 10, 11, 11, "G")
    c.set(4, 14, "B"); c.set(8, 14, "R"); c.rect(3, 16, 10, 16, "g"); c.rect(2, 27, 11, 27, "g")
    return c.outline()


def prop_clock():
    c = Canvas(14, 14); circle(c, 6.5, 6.5, 5.5, "W")
    c.rect(6, 3, 6, 6, "K"); c.rect(7, 6, 9, 6, "K"); c.set(6, 1, "R")
    return c.outline()


def prop_shadow(w=10):
    s = Canvas(w + 2, 4)
    for y in range(4):
        for x in range(w + 2):
            if ((x - (w + 1) / 2) / ((w + 2) / 2)) ** 2 + ((y - 1.5) / 2) ** 2 <= 1:
                s.set(x, y, rgba("K", 80))
    return s


# ---------------------------------------------------------------- status chips, emotes, fx
def chip(kind):
    fill = {"done": "P", "stuck": "R", "idle": "G", "hire": "P", "progress": "B"}[kind]
    c = Canvas(11, 9)
    c.rect(1, 0, 9, 8, "K"); c.rect(0, 1, 10, 7, "K"); c.rect(1, 1, 9, 7, fill)
    c.rect(2, 1, 8, 1, "W" if kind != "stuck" else "r")
    ic = "W" if kind != "idle" else "K"
    if kind == "done":
        for x, y in ((3, 4), (4, 5), (5, 6), (6, 5), (7, 4), (8, 3)): c.set(x, y, ic)
    if kind == "stuck":
        c.rect(5, 2, 5, 4, ic); c.set(5, 6, ic)
    if kind == "idle":
        for x in (3, 5, 7): c.set(x, 5, ic)
    if kind == "hire":
        c.rect(5, 2, 5, 6, ic); c.rect(3, 4, 7, 4, ic)
    return c


def progress_bar(frac=0.6):
    b = Canvas(20, 5)
    b.rect(0, 0, 19, 4, "K"); b.rect(1, 1, 18, 3, "k")
    n = int(18 * frac); b.rect(1, 1, n, 3, "P"); b.rect(1, 1, n, 1, "E")
    return b


def you_marker():
    w = text_width("You") + 6
    m = Canvas(w, 16)
    m.rect(1, 0, w - 2, 12, "K"); m.rect(0, 1, w - 1, 11, "K"); m.rect(1, 1, w - 2, 11, "O")
    m.rect(2, 1, w - 3, 1, "Y")
    text(m, "You", 3, 2, "K")
    cx = w // 2
    m.rect(cx - 2, 12, cx + 2, 12, "K"); m.rect(cx - 1, 12, cx + 1, 12, "O")
    m.rect(cx - 1, 13, cx + 1, 13, "K"); m.set(cx, 13, "O"); m.set(cx, 14, "K")
    return m


EMOTE_BUBBLE = [
    "..KKKKKKKK..", ".KWWWWWWWWK.", "KWWWWWWWWWWK", "KWWWWWWWWWWK", "KWWWWWWWWWWK", "KWWWWWWWWWWK",
    "KWWWWWWWWWWK", ".KWWWWWWWWK.", "..KKKWKKKKK.", "....KWK.....", ".....K......"]


def emote(kind):
    e = Canvas(12, 11).grid(EMOTE_BUBBLE)
    if kind == "happy":
        e.grid([".R.R.", "RRRRR", ".RRR.", "..R.."], 4, 2)
    if kind == "stressed":
        e.grid(["R..R", "R..R", "R..R", "....", "R..R"], 4, 2)
    if kind == "sleepy":
        e.grid(["BBB.", "..B.", ".B..", "BBB."], 3, 3)
        e.grid(["bb", ".b", "bb"], 8, 2)
    return e


def fx_code(frame=0):
    f = Canvas(9, 7 + 3)
    oy = 3 - frame
    a = 255 if frame < 3 else 140
    col = COL["C"][:3] + (a,)
    for x, y in ((1, 2), (0, 3), (1, 4), (7, 2), (8, 3), (7, 4), (5, 1), (4, 3), (3, 5)):
        f.set(x, y + oy, col)
    return f


# ---------------------------------------------------------------- icons
ICONS = {
    "energy": ["................", "................", "........OYY.....", ".......OYY......", "......OYYY......", ".....OYYY.......",
               "....OYYYYYYY....", "....OOOOYYYO....", ".......OYYO.....", "......OYYO......", ".....OYYO.......", ".....OYO........",
               ".....OO.........", "................", "................", "................"],
    "heart": ["................", "................", "................", "...RRR....RRR...", "..RWRRR..RRRRR..", "..RWRRRRRRRRRR..",
              "..RRRRRRRRRRRx..", "..RRRRRRRRRRRx..", "...RRRRRRRRxx...", "....RRRRRRxx....", ".....RRRRxx.....", "......RRxx......",
              ".......xx.......", "................", "................", "................"],
    "star": ["................", "................", ".......YY.......", ".......YY.......", "......YYYY......", "..YYYYYWYYYYYY..",
             "...YYYYWYYYYO...", "....YYYYYYYO....", ".....YYYYYO.....", ".....YYYYYO.....", "....YYYOOYYO....", "....YYO...YO....",
             "................", "................", "................", "................"],
    "social": ["................", "................", "...WWWWWWWWWW...", "..WWWWWWWWWWWW..", "..WWWWWWWWWWWW..", "..WWWgWWgWWgWW..",
               "..WWWWWWWWWWWG..", "...WWWWWWWWGG...", "....WWW.........", "...WW...........", "................", "................",
               "................", "................", "................", "................"],
    "code": ["................", "................", "..gggggggggggg..", "..gRgYgPgggggg..", "..bbbbbbbbbbbb..", "..bPbbbbbbbbbb..",
             "..bbPbbbbbbbbb..", "..bbbPbbbbbbbb..", "..bbPbbbbbbbbb..", "..bPbbbPPPPbbb..", "..bbbbbbbbbbbb..", "..bbbbbbbbbbbb..",
             "................", "................", "................", "................"],
    "calendar": ["................", ".....g....g.....", "..RRRgRRRRgRRR..", "..RRRRRRRRRRRR..", "..RRRRRRRRRRRR..", "..WWWWWWWWWWWW..",
                 "..WGWGWGWGWGWW..", "..WWWWWWWWWWWW..", "..WGWGWBBWGWGW..", "..WWWWWBBWWWWW..", "..WGWGWGWGWGWW..", "..WWWWWWWWWWWW..",
                 "..GGGGGGGGGGGG..", "................", "................", "................"],
    # OIN-167. Each one must still read at 11x11: Godot's nearest filter keeps source rows/cols
    # 0,2,3,5,6,8,9,10,12,13,15 and drops 1,4,7,11,14, so the key details sit on kept lines.
    # rep = thumbs-up ("how the team sees you"). Not a heart or star (those mean mood and
    # promotion), and not a speech bubble (that is already Social). Skin medium (N/D), so it
    # does not look like the default player's hand (OIN-173).
    "rep": ["................", "................", "........NN......", ".......NND......", ".......NND......", "......NNND......",
            "..TT.NNNNNNNNN..", "..TTNNNNNNNNND..", "..TTNNNNNDDDDD..", "..TTNNNNNNNNND..", "..TTNNNNNDDDDD..", "..TTNNNNNNNNND..",
            "..TTNNNNNNNND...", "..tt.DDDDDDDD...", "................", "................"],
    # stress = storm cloud (two uneven lumps, flat base) with a red bolt that starts inside the
    # cloud, off centre. Red, not the butter-yellow Energy bolt. (OIN-173: the old grey cap on a
    # red stem read as a mushroom.)
    "stress": ["................", "...GGG..........", "..GWWGG.GGG.....", "..GWGGGGGGGG....", ".GGGGGGGGGGGGG..", ".GWGGGGGGRRGGGG.",
               ".GGGGGGGRRRGGGG.", ".GGGGGGRRRGGGGG.", ".GGGGGRRRRRGGGg.", "..ggggggRRRgggg.", "........RR......", ".......RRR......",
               ".......RR.......", ".......x........", "................", "................"],
    # pager = on call this week: wide teal pager, one line of text on a lime screen, red light on top.
    "pager": ["................", "................", "................", "..........RR....", "..........RR....", "..TTTTTTTTTTTT..",
              "..TtttttttttTT..", "..TtEEEEEEEtTT..", "..TtEKKEKKKtTT..", "..TtEEEEEEEtTT..", "..TttttttttTTT..", "..TTWWTWWTTTTT..",
              "..tttttttttttt..", "................", "................", "................"],
}


def icon(name):
    if name == "money":
        c = Canvas(16, 16); circle(c, 7.5, 7.5, 5.6, "O")
        for y in range(16):
            for x in range(16):
                if c.get(x, y):
                    s = (x - 7.5) + (y - 7.5)
                    if s < -4.5: c.set(x, y, "Y")
                    elif s > 4.5: c.set(x, y, "o")
        c.rect(7, 4, 8, 11, "o"); c.rect(6, 5, 9, 5, "o"); c.rect(6, 10, 9, 10, "o")
        return c.outline()
    return Canvas(16, 16).grid(ICONS[name]).outline()


# New icons go on the end so existing atlas cells keep their positions.
ICON_ORDER = ["money", "energy", "calendar", "code", "social", "heart", "star", "rep", "stress", "pager"]


def icon_small(name):
    """10x10 crop-ish variant for the stats strip: the 16px icon is used directly; helper kept for docs."""
    return icon(name)


# ---------------------------------------------------------------- UI helpers (lighter bevel)
def panel(cv, x0, y0, x1, y1, fill="L", hl="W", sh="l"):
    cv.rect(x0 + 1, y0, x1 - 1, y1, "K"); cv.rect(x0, y0 + 1, x1, y1 - 1, "K")
    cv.rect(x0 + 1, y0 + 1, x1 - 1, y1 - 1, fill)
    cv.rect(x0 + 2, y0 + 1, x1 - 2, y0 + 1, hl)
    cv.rect(x0 + 1, y1 - 1, x1 - 1, y1 - 1, sh)


def bar(cv, x, y, w, frac, col="Y", segs=10, h=7):
    cv.rect(x, y, x + w - 1, y + h - 1, "K"); cv.rect(x + 1, y + 1, x + w - 2, y + h - 2, "k")
    inner = w - 2; n = int(inner * frac)
    cv.rect(x + 1, y + 1, x + n, y + h - 2, col); cv.rect(x + 1, y + 1, x + n, y + 1, "W")
    if segs:
        for i in range(1, segs):
            xx = x + 1 + i * inner // segs
            cv.rect(xx, y + 1, xx, y + h - 2, "K")


# ---------------------------------------------------------------- mock office 270x480
W_, H_ = 270, 480
OX, OY = 7, 38
ROWS = 22  # world rows -> y 38..390


def build_world(night=False):
    cv = Canvas(W_, H_, "K")
    fl = [tile_floor(0), tile_floor(1)]
    tiles = {"wall_u": tile_wall_upper(), "wall_l": tile_wall_lower(), "sh": tile_floor(0, True),
             "kitchen": tile_kitchen(), "rug": tile_rug(), "concrete": tile_concrete()}
    for r in range(ROWS):
        for c in range(16):
            if r == 0: t = tiles["wall_u"]
            elif r == 1: t = tiles["wall_l"]
            elif r == 2: t = tiles["sh"]
            elif r >= 19: t = tiles["concrete"]
            elif 13 <= r <= 18 and c >= 10: t = tiles["kitchen"]
            elif 14 <= r <= 17 and 1 <= c <= 6: t = tiles["rug"]
            elif 6 <= r <= 8 and 9 <= c <= 12: t = tiles["rug"]
            else: t = fl[(r * 7 + c * 3) % 5 == 0]
            cv.blit(t, OX + c * 16, OY + r * 16)
    # rug border
    x0, y0, x1, y1 = OX + 16, OY + 14 * 16, OX + 7 * 16 - 1, OY + 18 * 16 - 1
    for x in range(x0, x1 + 1):
        cv.set(x, y0, "t"); cv.set(x, y1, "t")
    for y in range(y0, y1 + 1):
        cv.set(x0, y, "t"); cv.set(x1, y, "t")
    # expansion area: caution tape + padlock chip
    ty = OY + 19 * 16
    for x in range(OX, OX + 256):
        cv.set(x, ty, "K"); cv.set(x, ty + 4, "K")
        for yy in (1, 2, 3):
            # phase from world x (x - OX), so the mock matches the 16 px floor_concrete_tape tile (pack v1.1)
            cv.set(x, ty + yy, "Y" if ((x - OX + yy) // 4) % 2 == 0 else "K")

    def at(spr, x, y, flip=False):
        cv.blit(spr, OX + x, OY + y, flip)

    # --- wall decor (y in px relative to world)
    at(prop_window(night), 4, 3)
    at(prop_whiteboard(), 44, 2)
    at(prop_build_light(True), 96, 6)
    at(prop_metrics_tv(), 112, 4)
    at(prop_clock(), 152, 8)
    at(prop_window(night), 172, 3)
    at(prop_plant(), 208, 16)

    # server corner
    at(prop_server(0), 234, 22)
    at(prop_can("P"), 228, 50)

    shadow = prop_shadow()

    def desk_station(dx, dy, who, props, chips=(), tall=False, typing_frame=0, empty=None, seat=9):
        """Desk with top-left at world (dx,dy). Worker sits behind (above) facing camera."""
        if who and not tall:
            at(prop_chair_back(), dx + seat, dy - 9)
        if who:
            ch = make_char(who, "down", f"type{typing_frame}") if not tall else make_char(who, "down", "idle0")
            at(ch, dx + seat, dy - 14 if not tall else dy - 18)
        at(prop_desk(tall), dx, dy)
        for spr, px, py in props:
            at(spr, dx + px, dy + py)
        if empty == "hire":
            at(prop_chair_tucked(), dx + 9, dy - 6)
            at(chip("hire"), dx + 12, dy - 16)
        for spr, px, py in chips:
            at(spr, dx + px, dy + py)

    # Pod A: player + coworker A (adjacent desks)
    desk_station(16, 64, "player",
                 [(prop_laptop_back(1), 10, -3), (prop_duck(), 1, -1), (prop_mug("R"), 26, 0), (prop_succulent(), 1, 5)],
                 chips=[(you_marker(), 7, -45), (progress_bar(0.6), 7, -27), (fx_code(1), 22, -26)], typing_frame=1)
    desk_station(48, 64, "coworker_a",
                 [(prop_monitor_back(), 0, -9), (prop_keyboard(), 16, 2), (prop_headphones(), 2, 5), (prop_photo(), 26, -2)],
                 chips=[(chip("done"), 18, -28)], typing_frame=3, seat=16)
    # standing desk: coworker C
    desk_station(104, 64, "coworker_c",
                 [(prop_laptop_back(5), 10, -3), (prop_can("B"), 27, -1), (prop_desk_lamp(), 1, -6)],
                 chips=[(emote("happy"), 18, -36)], tall=True)
    # Pod B: coworker B's desk (he's away) + hire-here desk
    desk_station(16, 150, None,
                 [(prop_monitor_back(False), 1, -9), (prop_laptop_back(9), 14, -3), (prop_can("P"), 28, -2), (prop_can("B"), 25, 0),
                  (prop_headphones(), 2, 4)])
    at(prop_chair_back(), 16 + 13, 150 + 18)  # chair pulled out
    desk_station(48, 150, None, [], empty="hire")
    # big plant between pods
    at(prop_plant(), 84, 120)
    # meeting nook
    at(prop_stool(), 152, 92); at(prop_stool(), 186, 92)
    at(prop_round_table(), 156, 98)
    at(prop_stool(), 150, 116); at(prop_stool(), 188, 116)
    at(prop_beanbag(), 222, 108)
    at(prop_plant(), 232, 124)
    # coworker B walking toward kitchen, sleepy
    at(shadow, 128, 194); at(make_char("coworker_b", "down", "walk1"), 127, 174)
    at(emote("sleepy"), 140, 162)
    # lounge
    at(prop_bookshelf(), 0, 182)
    at(prop_sofa(), 40, 222)
    at(prop_beanbag(), 86, 240)
    at(prop_plant(), 92, 200)
    at(prop_beanbag(), 124, 248); at(prop_plant(), 136, 226)
    # kitchen
    at(prop_counter(), 162, 204); at(prop_coffee(), 168, 194)
    at(prop_mug("P"), 186, 199)
    at(prop_fridge(), 214, 190); at(prop_cooler(), 236, 200)
    # expansion: padlock chip "Expand"
    lab = "Expand +"
    w = text_width(lab) + 10
    ex, ey = OX + (256 - w) // 2, ty + 14
    panel(cv, ex, ey, ex + w, ey + 16, fill="L")
    text(cv, lab, ex + 6, ey + 4, "K")
    return cv


def add_ui(cv, clock="Mon 9:40"):
    # --- top HUD
    panel(cv, 2, 2, W_ - 3, 33)
    cv.blit(icon("money"), 6, 10); text(cv, "$1,250", 24, 13, "K", bold=True)
    cv.blit(icon("energy"), 86, 10); bar(cv, 103, 14, 40, 0.7, segs=10); text(cv, "7/10", 147, 13, "K")
    cv.blit(icon("calendar"), 178, 10); text(cv, clock, 196, 13, "K")
    # --- bottom bar
    y0 = 392
    cv.rect(0, y0, W_ - 1, H_ - 1, "k"); cv.rect(0, y0, W_ - 1, y0, "K"); cv.rect(0, y0 + 1, W_ - 1, y0 + 1, "g")
    labels = [("Work", "code"), ("Learn", "star"), ("Chat", "social"), ("Rest", "heart")]
    bw, gap = 60, 6
    for i, (lab, ic) in enumerate(labels):
        x0 = gap + i * (bw + gap); by = y0 + 8
        active = i == 0
        panel(cv, x0, by, x0 + bw - 1, by + 44, fill="Y" if active else "L", sh="O" if active else "l")
        cv.blit(icon(ic), x0 + bw // 2 - 8, by + 5)
        text(cv, lab, x0 + (bw - text_width(lab)) // 2, by + 25)
    # stats strip: icon + bar + value
    sy = y0 + 60
    items = [("code", 0.6, "12", "B"), ("social", 0.25, "5", "M"), ("heart", 0.8, "", "P")]
    x = 6
    for ic, frac, val, colr in items:
        cv.blit(icon(ic), x, sy - 2)
        bar(cv, x + 17, sy + 3, 30, frac, colr, segs=0)
        if val:
            text(cv, val, x + 51, sy + 1, "W")
        x += 51 + (text_width(val) + 8 if val else 4)
    # level chip
    lab = "Lv 2"
    w = text_width(lab, bold=True) + 8
    panel(cv, W_ - w - 6, sy - 1, W_ - 6, sy + 13, fill="Y", sh="O")
    text(cv, lab, W_ - w - 2, sy + 2, "K", bold=True)
    return cv


def evening(cv):
    out = Canvas(cv.w, cv.h)
    out.px = [row[:] for row in cv.px]
    for y in range(OY, OY + ROWS * 16):
        for x in range(OX, OX + 256):
            out.set(x, y, rgba("U", 135))
    # warm light pools (lamps, monitors, kitchen)
    for cx, cy, r, a in ((OX + 108, OY + 58, 26, 110), (OX + 34, OY + 52, 20, 80), (OX + 72, OY + 52, 20, 80),
                         (OX + 186, OY + 196, 30, 90), (OX + 60, OY + 230, 30, 70), (OX + 170, OY + 102, 28, 70)):
        for y in range(cy - r, cy + r + 1):
            for x in range(cx - r, cx + r + 1):
                d = ((x - cx) ** 2 + (y - cy) ** 2) ** 0.5
                if d <= r and OY <= y < OY + ROWS * 16 and OX <= x < OX + 256:
                    out.set(x, y, rgba("Z", int(a * (1 - d / r))))
    return out


# ---------------------------------------------------------------- sheets
def palette_sheet():
    cv = Canvas(8 * 30 + 2, 4 * 40 + 2, "W")
    for i, (k, h, _) in enumerate(PALETTE):
        x, y = 2 + (i % 8) * 30, 2 + (i // 8) * 40
        cv.rect(x, y, x + 27, y + 25, "K"); cv.rect(x + 1, y + 1, x + 26, y + 24, k)
        text(cv, str(i), x + (28 - text_width(str(i))) // 2, y + 28, "K")
    return cv


def font_specimen():
    lines = ["SWEStory  Desk 9 font", "The quick brown fox", "jumps over the lazy dog.",
             "ABCDEFGHIJKLMNOPQRSTUVWXYZ", "abcdefghijklmnopqrstuvwxyz", "0123456789 $1,250 Mon 9:40",
             "+3 XP  7/10  Lv 2  100%  Ship it!"]
    w = max(text_width(s) for s in lines) + 12
    cv = Canvas(w, len(lines) * LINE + 30, "L")
    for i, s in enumerate(lines):
        text(cv, s, 6, 6 + i * LINE, "K")
    yy = 6 + len(lines) * LINE + 2
    text(cv, "+3 XP", 6, yy, "Y", outline="K"); text(cv, "$1,250", 50, yy, "K", bold=True)
    return cv


def chips_sheet():
    cv = Canvas(200, 64, "w")
    x = 4
    for k in ("progress",):
        pass
    cv.blit(progress_bar(0.6), 4, 6)
    x = 30
    for k in ("done", "stuck", "idle", "hire"):
        cv.blit(chip(k), x, 4); x += 14
    cv.blit(you_marker(), 90, 2)
    x = 4
    for k in ("happy", "stressed", "sleepy"):
        cv.blit(emote(k), x, 26); x += 16
    for i in range(4):
        cv.blit(fx_code(i), 56 + i * 12, 28)
    cv.blit(prop_build_light(True), 110, 26); cv.blit(prop_build_light(False), 122, 26)
    cv.blit(prop_server(0), 136, 24); cv.blit(prop_server(1), 156, 24)
    return cv


def props_sheet():
    cv = Canvas(260, 150, "L")
    x = 4
    for t in (tile_floor(0), tile_floor(1), tile_rug(), tile_kitchen(), tile_concrete(), tile_wall_upper(), tile_wall_lower()):
        cv.blit(t, x, 4); x += 20
    x = 150
    for nm in ICON_ORDER[:5]:
        cv.blit(icon(nm), x, 4); x += 18
    cv.blit(icon("heart"), 150, 22); cv.blit(icon("star"), 168, 22)
    # desk dressing
    items = [prop_laptop_back(1), prop_laptop_back(5), prop_monitor_back(), prop_keyboard(), prop_headphones(), prop_duck(),
             prop_can("B"), prop_can("P"), prop_succulent(), prop_mug("R"), prop_photo(), prop_desk_lamp()]
    x = 4
    for it in items:
        cv.blit(it, x, 28); x += it.w + 3
    cv.blit(prop_desk(), 4, 48); cv.blit(prop_desk(True), 42, 44); cv.blit(prop_chair_back(), 80, 50); cv.blit(prop_chair_tucked(), 98, 52)
    cv.blit(prop_server(0), 118, 40); cv.blit(prop_metrics_tv(), 140, 44); cv.blit(prop_whiteboard(), 178, 42)
    cv.blit(prop_round_table(), 4, 84); cv.blit(prop_stool(), 36, 88); cv.blit(prop_beanbag(), 50, 88)
    cv.blit(prop_sofa(), 70, 84); cv.blit(prop_bookshelf(), 116, 76); cv.blit(prop_fridge(), 154, 76)
    cv.blit(prop_cooler(), 174, 78); cv.blit(prop_coffee(), 190, 90); cv.blit(prop_plant(), 206, 80)
    cv.blit(prop_window(False), 4, 112); cv.blit(prop_window(True), 40, 112); cv.blit(prop_clock(), 78, 116)
    cv.blit(prop_counter(), 96, 116)
    return cv


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    day = add_ui(build_world(False))
    day.save("mock_office_v2_270x480.png", 1); day.save("mock_office_v2_preview_3x.png", 3)
    eve = add_ui(evening(build_world(True)), "Mon 19:40")
    eve.save("mock_office_v2_evening_preview_3x.png", 3)
    palette_sheet().save("palette_cozy32_v2_preview_3x.png", 3)
    lineup = Canvas(4 * 68 + 4, 124, "L")
    for i, n in enumerate(CAST):
        lineup.blit(char_sheet(n), 4 + i * 68, 2)
    lineup.save("characters_v2_lineup_preview_4x.png", 4)
    props_sheet().save("props_tiles_icons_v2_preview_3x.png", 3)
    chips_sheet().save("status_chips_emotes_v2_preview_4x.png", 4)
    font_specimen().save("font_desk9_specimen_3x.png", 3)
    strip = Canvas(32, 1)
    for i, (k, _, _) in enumerate(PALETTE):
        strip.set(i, 0, k)
    strip.save("palette_cozy32_v2_strip_32x1.png", 1)
    print("ok")
