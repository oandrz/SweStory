#!/usr/bin/env python3
"""Export the SWEStory starter asset pack (approved art style v2) for Godot 4.

Writes art/pack/swestory_art/... plus manifest.json and manifest.md.
"""
import json, os, sys
sys.path.insert(0, os.path.dirname(__file__))
import gen_art_v2 as g

ROOT = os.path.join(os.path.dirname(__file__), "..", "art", "pack", "swestory_art")
g.OUT = ROOT
MANIFEST = []


def save(cv, rel, kind, notes="", frames=None, pivot=None):
    os.makedirs(os.path.join(ROOT, os.path.dirname(rel)), exist_ok=True)
    cv.save(rel, 1)
    e = {"path": rel, "kind": kind, "width": cv.w, "height": cv.h}
    if frames: e["frames"] = frames
    if pivot: e["pivot"] = pivot
    if notes: e["notes"] = notes
    MANIFEST.append(e)


def strip(sprites):
    w = max(s.w for s in sprites); h = max(s.h for s in sprites)
    cv = g.Canvas(w * len(sprites), h)
    for i, s in enumerate(sprites):
        cv.blit(s, i * w, h - s.h)
    return cv, w, h


def bottom_center(cv):
    return {"x": cv.w // 2, "y": cv.h, "godot_offset": [-(cv.w // 2), -cv.h], "note": "feet/footprint at bottom-centre"}


# ---------------- tiles
def tile_tape():
    t = g.tile_concrete()
    for x in range(16):
        t.set(x, 0, "K"); t.set(x, 4, "K")
        for yy in (1, 2, 3):
            t.set(x, yy, "Y" if ((x + yy) // 4) % 2 == 0 else "K")
    return t

TILES = [("floor_wood_a", g.tile_floor(0)), ("floor_wood_b", g.tile_floor(1)), ("floor_wood_wall_shadow", g.tile_floor(0, True)),
         ("rug_teal", g.tile_rug()), ("floor_kitchen", g.tile_kitchen()), ("floor_concrete", g.tile_concrete()),
         ("floor_concrete_tape", tile_tape()), ("wall_upper", g.tile_wall_upper()), ("wall_lower", g.tile_wall_lower())]
atlas = g.Canvas(16 * len(TILES), 16)
for i, (_, t) in enumerate(TILES):
    atlas.blit(t, i * 16, 0)
save(atlas, "tiles/tiles_office_atlas_16.png", "tileset_atlas",
     notes="TileSet atlas, 16x16 tiles, no margins/separation. Collision: wall_upper, wall_lower. Mix floor_wood_a/b (~80/20) to hide repeat.",
     frames={"tile_size": [16, 16], "columns": len(TILES), "names": [n for n, _ in TILES]})

# ---------------- characters
ANIMS = {"idle_down": {"row": 0, "frames": [0, 1], "fps": 2}, "idle_up": {"row": 0, "frames": [2], "fps": 1},
         "idle_side": {"row": 0, "frames": [3], "fps": 1}, "walk_down": {"row": 1, "frames": [0, 1, 2, 3], "fps": 8},
         "walk_up": {"row": 2, "frames": [0, 1, 2, 3], "fps": 8}, "walk_side": {"row": 3, "frames": [0, 1, 2, 3], "fps": 8},
         "type": {"row": 4, "frames": [0, 1, 2, 3], "fps": 6}}
for name in g.CAST:
    save(g.char_sheet(name), f"characters/char_{name}_64x120.png", "character_sheet",
         notes="side = facing right; flip_h for left. 'type' is seated facing camera: place behind desk so desk covers below the chest."
               + (" Player: pair with ui/chips/marker_you." if name == "player" else ""),
         frames={"cell": [16, 24], "hframes": 4, "vframes": 5, "animations": ANIMS},
         pivot={"x": 8, "y": 24, "godot_offset": [-8, -24], "note": "feet at bottom-centre of each 16x24 cell"})
save(g.prop_shadow(), "characters/char_shadow_12x4.png", "sprite", notes="Draw under standing/walking characters, centred at feet. Semi-transparent.")

# ---------------- props
PROPS = [
    ("desk", g.prop_desk(), "Worker sits behind (above) it facing camera; draw desk after the worker."),
    ("desk_standing", g.prop_desk(True), "Taller desk; standing worker drawn behind it."),
    ("chair_back", g.prop_chair_back(), "Office chair seen from the front, drawn BEHIND a seated worker."),
    ("chair_tucked", g.prop_chair_tucked(), "Chair pushed under an empty desk (use with chip_hire)."),
    ("laptop_back_a", g.prop_laptop_back(1), "Laptop lid back with stickers; sits on desk top in front of worker."),
    ("laptop_back_b", g.prop_laptop_back(5), ""), ("laptop_back_c", g.prop_laptop_back(9), ""),
    ("monitor_back", g.prop_monitor_back(), "Place at a desk side so it never covers a face."),
    ("monitor_back_plain", g.prop_monitor_back(False), ""),
    ("keyboard_mech", g.prop_keyboard(), ""), ("headphones", g.prop_headphones(), ""), ("rubber_duck", g.prop_duck(), ""),
    ("can_blue", g.prop_can("B"), ""), ("can_green", g.prop_can("P"), ""), ("succulent", g.prop_succulent(), ""),
    ("mug_red", g.prop_mug("R"), ""), ("mug_green", g.prop_mug("P"), ""), ("photo_frame", g.prop_photo(), ""),
    ("desk_lamp", g.prop_desk_lamp(), "Evening: add a PointLight2D (lamp glow #ffcf8a)."),
    ("metrics_tv", g.prop_metrics_tv(), "Wall-mounted (place on wall rows)."),
    ("whiteboard_kanban", g.prop_whiteboard(), "Wall-mounted."), ("wall_clock", g.prop_clock(), "Wall-mounted."),
    ("window_day", g.prop_window(False), "Wall-mounted; swap with window_night in the evening."),
    ("window_night", g.prop_window(True), "Wall-mounted."),
    ("plant_large", g.prop_plant(), ""), ("bookshelf", g.prop_bookshelf(), ""), ("sofa", g.prop_sofa(), ""),
    ("round_table", g.prop_round_table(), ""), ("stool", g.prop_stool(), ""), ("beanbag", g.prop_beanbag(), ""),
    ("kitchen_counter", g.prop_counter(), ""), ("coffee_machine", g.prop_coffee(), "Sits on kitchen_counter."),
    ("fridge", g.prop_fridge(), ""), ("water_cooler", g.prop_cooler(), ""),
]
for n, spr, note in PROPS:
    save(spr, f"props/prop_{n}_{spr.w}x{spr.h}.png", "sprite", notes=note, pivot=bottom_center(spr))
cv, w, h = strip([g.prop_server(0), g.prop_server(1)])
save(cv, f"props/prop_server_rack_{w}x{h}_f2.png", "sprite_strip", notes="Blinking LEDs loop.",
     frames={"cell": [w, h], "hframes": 2, "fps": 2}, pivot={"x": w // 2, "y": h, "godot_offset": [-(w // 2), -h]})
cv, w, h = strip([g.prop_build_light(True), g.prop_build_light(False)])
save(cv, f"props/prop_build_light_{w}x{h}_f2.png", "sprite_strip", notes="Wall-mounted. Frame 0 = build passing (green), frame 1 = failing (red). Not an animation: set frame from game state.",
     frames={"cell": [w, h], "hframes": 2, "names": ["passing", "failing"]})

# ---------------- UI icons
ICON_NOTES = {
    "rep": "OIN-167. Reputation (how the team sees you): thumbs-up. Reads at 11x11 on dark and cream.",
    "stress": "OIN-167. Stress: storm cloud with a red zigzag. Reads at 11x11 on dark and cream.",
    "pager": "OIN-167. On call this week: pager with a red light. Reads at 11x11 on dark and cream.",
}
icons = g.Canvas(16 * len(g.ICON_ORDER), 16)
for i, n in enumerate(g.ICON_ORDER):
    ic = g.icon(n)
    save(ic, f"ui/icons/icon_{n}_16.png", "ui_icon", notes=ICON_NOTES.get(n, ""))
    icons.blit(ic, i * 16, 0)
save(icons, "ui/icons/icons_atlas_16.png", "ui_icon_atlas", frames={"cell": [16, 16], "hframes": len(g.ICON_ORDER), "names": g.ICON_ORDER},
     notes="money=coin, energy=bolt, calendar, code=work/coding skill, social, heart=mood, star=XP/learning, rep=reputation, stress, pager=on call.")

# ---------------- UI chips, marker, bars, panels
for k in ("done", "stuck", "idle", "hire"):
    save(g.chip(k), f"ui/chips/chip_{k}_11x9.png", "ui_chip", notes="Float over worker head (or empty desk for hire) only when relevant.")
yo = g.you_marker()
save(yo, f"ui/chips/marker_you_{yo.w}x{yo.h}.png", "ui_marker", notes="Persistent over the player; tail points down at the head.", pivot=bottom_center(yo))

def nine(fill, sh, hl="W", size=12):
    c = g.Canvas(size, size)
    g.panel(c, 0, 0, size - 1, size - 1, fill=fill, hl=hl, sh=sh)
    return c
save(nine("L", "l"), "ui/panels/panel_light_12.png", "ui_9slice", notes="NinePatchRect / StyleBoxTexture, margins 3 px all sides.")
save(nine("Y", "O"), "ui/panels/panel_selected_12.png", "ui_9slice", notes="Selected button state. Margins 3 px.")
save(nine("k", "K", hl="g"), "ui/panels/panel_dark_12.png", "ui_9slice", notes="Dark bars/overlays. Margins 3 px.")
bf = g.Canvas(8, 7); bf.rect(0, 0, 7, 6, "K"); bf.rect(1, 1, 6, 5, "k")
save(bf, "ui/bars/bar_frame_8x7.png", "ui_9slice", notes="TextureProgressBar under texture, 9-slice margins 2 px. Energy bar: add bar_ticks_energy_seg10_40x7 as the over texture.")
# v1.1: segmented energy overlay (10 pips), matches the mock's top-bar energy bar at 40x7
tk = g.Canvas(40, 7)
for i in range(1, 10):
    xx = 1 + i * 38 // 10
    tk.rect(xx, 1, xx, 5, "K")
save(tk, "ui/bars/bar_ticks_energy_seg10_40x7.png", "ui_overlay",
     notes="v1.1. TextureProgressBar over texture (or TextureRect on top) for the 40x7 HUD energy bar: 9 tick lines (1 px #2b2135) splitting the inner 38 px into 10 pips. Do not stretch; use at exactly 40x7.")
# v1.1: worker task bar (20x5 over a worker's head)
sf = g.Canvas(8, 5); sf.rect(0, 0, 7, 4, "K"); sf.rect(1, 1, 6, 3, "k")
save(sf, "ui/bars/bar_frame_small_8x5.png", "ui_9slice",
     notes="v1.1. Under texture for the 20x5 worker task bar; 9-slice margins 1 px (left/right 2 px also fine).")
tf = g.Canvas(6, 3, "P"); tf.rect(0, 0, 5, 0, "E")
save(tf, "ui/bars/bar_fill_task_6x3.png", "ui_9slice",
     notes="v1.1. Progress texture for the worker task bar, inset 1 px inside bar_frame_small (inner 18x3). Stretch horizontally only; the lime top row is the highlight.")
for col, nm in (("Y", "energy"), ("P", "progress"), ("B", "skill"), ("M", "social")):
    bfl = g.Canvas(6, 5, col); bfl.rect(0, 0, 5, 0, "W" if col != "P" else "E")
    save(bfl, f"ui/bars/bar_fill_{nm}_6x5.png", "ui_9slice", notes="TextureProgressBar progress texture (stretch), inset 1 px inside bar_frame.")

# ---------------- emotes / fx
cv, w, h = strip([g.emote(k) for k in ("happy", "stressed", "sleepy")])
save(cv, "ui/emotes/emotes_12x11_f3.png", "sprite_strip", frames={"cell": [w, h], "hframes": 3, "names": ["happy", "stressed", "sleepy"]},
     notes="Pop above head for ~1.5 s; tail bottom-centre.")
cv, w, h = strip([g.fx_code(i) for i in range(4)])
save(cv, "fx/fx_code_glyphs_9x10_f4.png", "sprite_strip", frames={"cell": [w, h], "hframes": 4, "fps": 6},
     notes="Rising '</>' while a worker types; loop or play once per task tick.")

# ---------------- palette
st = g.Canvas(32, 1)
for i, (k, _, _) in enumerate(g.PALETTE):
    st.set(i, 0, k)
save(st, "palette/palette_cozy32_v2_32x1.png", "palette", notes="All art uses only these 32 colours.")


# ---------------- font: Desk 9 as BMFont (.fnt text) + page PNG, regular and bold
def build_font(bold):
    chars = [c for c in g.F]
    cell_w, cell_h = 8, g.LINE
    cols = 16
    rows = (len(chars) + cols - 1) // cols
    page = g.Canvas(cols * cell_w, rows * cell_h)
    entries = []
    for i, ch in enumerate(chars):
        gl = g.glyph(ch)
        w = len(gl[0]) + (1 if bold else 0)
        x0, y0 = (i % cols) * cell_w, (i // cols) * cell_h
        for gy, row in enumerate(gl):
            for gx, p in enumerate(row):
                if p == "#":
                    page.set(x0 + gx, y0 + gy, "W")
                    if bold: page.set(x0 + gx + 1, y0 + gy, "W")
        entries.append((ord(ch), x0, y0, w, cell_h, w + 1))
    entries.append((32, 0, 0, 0, 0, 4))
    name = "desk9_bold" if bold else "desk9"
    os.makedirs(os.path.join(ROOT, "fonts"), exist_ok=True)
    page.save(f"fonts/{name}_0.png", 1)
    lines = [f'info face="{name}" size={g.LINE} bold={int(bold)} italic=0 charset="" unicode=1 stretchH=100 smooth=0 aa=0 padding=0,0,0,0 spacing=0,0',
             f"common lineHeight={g.LINE} base={g.CAP} scaleW={page.w} scaleH={page.h} pages=1 packed=0",
             f'page id=0 file="{name}_0.png"', f"chars count={len(entries)}"]
    for cid, x, y, w, h, adv in entries:
        lines.append(f"char id={cid} x={x} y={y} width={w} height={h} xoffset=0 yoffset=0 xadvance={adv} page=0 chnl=15")
    with open(os.path.join(ROOT, "fonts", f"{name}.fnt"), "w") as f:
        f.write("\n".join(lines) + "\n")
    MANIFEST.append({"path": f"fonts/{name}.fnt", "kind": "bitmap_font", "page": f"fonts/{name}_0.png",
                     "notes": f"BMFont text format; Godot 4 imports .fnt directly as FontFile. Glyphs are white: tint with font_color. Cap height {g.CAP} px, line {g.LINE} px, base {g.CAP}. Use at size {g.LINE} only (never fractional scale). "
                              + ("Bold: money and level values." if bold else "Regular: all labels, sentence case.")})
    MANIFEST.append({"path": f"fonts/{name}_0.png", "kind": "font_page", "width": page.w, "height": page.h})
build_font(False); build_font(True)


# ---------------- manifest
with open(os.path.join(ROOT, "manifest.json"), "w") as f:
    json.dump({"pack": "swestory_art", "version": "1.2.0", "style": "art-style-guide v2 (approved)",
               "base_viewport": [270, 480], "tile_size": 16, "palette": "palette/palette_cozy32_v2_32x1.png",
               "import": {"filter": "nearest", "mipmaps": False, "compress": "lossless"}, "assets": MANIFEST}, f, indent=1)

md = ["# SWEStory starter art pack — manifest", "",
      "Approved style: `art-style-guide` v2. All art is original and code-drawn (prototype quality; see the style guide's human-artist notes).", "",
      "## Godot 4 import settings",
      "- Project: viewport 270×480, stretch mode `viewport`, aspect `expand`, scale mode `integer`, `rendering/textures/canvas_textures/default_texture_filter = Nearest`, `rendering/2d/snap/snap_2d_transforms_to_pixel = true`.",
      "- Every PNG: Texture2D, filter Nearest, mipmaps off, compress Lossless. (Project-wide Nearest makes per-file filter unnecessary.)",
      "- Characters: `AnimatedSprite2D` with SpriteFrames built from the 16×24 grid (or `Sprite2D` hframes=4, vframes=5 + AnimationPlayer). `centered=false`, `offset=(-8,-24)` so the node position is the feet. Turn on y-sort.",
      "- Props: `centered=false`, offset = −(w/2, h) (bottom-centre); listed per file in manifest.json as `pivot.godot_offset`.",
      "- Fonts: drop `desk9.fnt`/`desk9_bold.fnt` (+ page PNG) into the project; use as Label `theme_override_fonts/font` with `font_size = 13`. Glyphs are white; set `font_color`.",
      "- Panels/bars: `StyleBoxTexture` or `NinePatchRect` with the margins noted below.", "",
      "## Font metrics (desk9 / desk9_bold)",
      "- Line box 13 px (`lineHeight=13`). The cap top is the **first row** of the line box. Caps and digits are 9 px tall, and the baseline is row 9 (`base=9`). Descenders (g, j, p, q, y, comma) use rows 9–10. Rows 11–12 are empty leading.",
      "- So the ink sits in the top 9 rows of a 13 px line, and centring a Label vertically puts caps **2 px high**. For single-line text in a chip or button, either place the Label with top alignment at the mock's cap-top offset, or give the stylebox `content_margin_top` 2 px more than `content_margin_bottom`.",
      "- Mock cap-top offsets: level chip (15 px tall) +3; Expand button (17 px) +4; bottom buttons +25 below the button top.",
      "- Width: Godot's string width = `text_width()` in gen_art_v2.py + 1 (Godot counts the trailing 1 px advance). Mocks use the inked width.", "",
      "## Changes in 1.2.0",
      "- New icons (OIN-167): `icon_rep_16` (Reputation, thumbs-up), `icon_stress_16` (Stress, storm cloud), `icon_pager_16` (on call, pager). Until now Reputation and Stress reused the heart and on call reused the Energy bolt. They are also appended to `icons_atlas_16` (cells 7-9); earlier cells keep their positions.",
      "- All three are drawn so they still read when rich text shrinks them to 11x11.", "",
      "## Changes in 1.1.0",
      "- `floor_concrete_tape`: unchanged. The reference mock now phases its stripes from world x, so it matches the tiled engine result.",
      "- New: `bar_frame_small_8x5` + `bar_fill_task_6x3` (20x5 worker task bar), `bar_ticks_energy_seg10_40x7` (segmented 10-pip energy bar).",
      "- Docs: font baseline/line-box notes above.", "",
      "## Files", "", "| File | Size | Frames / layout | Notes |", "|---|---|---|---|"]
for e in MANIFEST:
    size = f"{e.get('width', '')}×{e.get('height', '')}" if "width" in e else "—"
    fr = e.get("frames")
    if fr:
        if "animations" in fr:
            fdesc = f"cell {fr['cell'][0]}×{fr['cell'][1]}, {fr['hframes']}×{fr['vframes']}: " + "; ".join(
                f"{k} r{v['row']} f{','.join(map(str, v['frames']))} @{v['fps']}fps" for k, v in fr["animations"].items())
        elif "tile_size" in fr:
            fdesc = "16×16 tiles: " + ", ".join(fr["names"])
        else:
            fdesc = f"cell {fr['cell'][0]}×{fr['cell'][1]} ×{fr.get('hframes', 1)}" + (f" @{fr['fps']}fps" if "fps" in fr else "") + (
                f" ({', '.join(fr['names'])})" if "names" in fr else "")
    else:
        fdesc = ""
    md.append(f"| `{e['path']}` | {size} | {fdesc} | {e.get('notes', '')} |")
md += ["", "## MVP coverage (career prototype brief)",
       "- Office tiles ✔ (floor ×2, wall shadow, rug, kitchen, concrete, tape, wall upper/lower)",
       "- Desk / computer / furniture ✔ (desk, standing desk, chairs, laptops ×3, monitors ×2, keyboard, 30+ props)",
       "- Player with idle / walk (4 dirs via flip) / typing ✔; 3 coworkers ✔ (same layout)",
       "- Core UI icons ✔ money, energy, calendar, code skill, social, mood, XP, reputation, stress, on call; plus panels, bars, chips, 'You' marker, emotes, code fx, font",
       "",
       "**Pending the game design document:** screen-specific UI (job board, shop, calendar view, menus), extra stats icons, and office-upgrade tiers. These will be added as a follow-up once the design doc is approved.",
       "", "Regenerate everything with `python3 tools/export_pack.py` (pure Python 3, no dependencies)."]
with open(os.path.join(ROOT, "manifest.md"), "w") as f:
    f.write("\n".join(md) + "\n")
print(len(MANIFEST), "manifest entries")
