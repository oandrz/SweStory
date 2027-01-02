# SWEStory starter art pack — manifest

Approved style: `art-style-guide` v2. All art is original and code-drawn (prototype quality; see the style guide's human-artist notes).

## Godot 4 import settings
- Project: viewport 270×480, stretch mode `viewport`, aspect `expand`, scale mode `integer`, `rendering/textures/canvas_textures/default_texture_filter = Nearest`, `rendering/2d/snap/snap_2d_transforms_to_pixel = true`.
- Every PNG: Texture2D, filter Nearest, mipmaps off, compress Lossless. (Project-wide Nearest makes per-file filter unnecessary.)
- Characters: `AnimatedSprite2D` with SpriteFrames built from the 16×24 grid (or `Sprite2D` hframes=4, vframes=5 + AnimationPlayer). `centered=false`, `offset=(-8,-24)` so the node position is the feet. Turn on y-sort.
- Props: `centered=false`, offset = −(w/2, h) (bottom-centre); listed per file in manifest.json as `pivot.godot_offset`.
- Fonts: drop `desk9.fnt`/`desk9_bold.fnt` (+ page PNG) into the project; use as Label `theme_override_fonts/font` with `font_size = 13`. Glyphs are white; set `font_color`.
- Panels/bars: `StyleBoxTexture` or `NinePatchRect` with the margins noted below.

## Font metrics (desk9 / desk9_bold)
- Line box 13 px (`lineHeight=13`). The cap top is the **first row** of the line box. Caps and digits are 9 px tall, and the baseline is row 9 (`base=9`). Descenders (g, j, p, q, y, comma) use rows 9–10. Rows 11–12 are empty leading.
- So the ink sits in the top 9 rows of a 13 px line, and centring a Label vertically puts caps **2 px high**. For single-line text in a chip or button, either place the Label with top alignment at the mock's cap-top offset, or give the stylebox `content_margin_top` 2 px more than `content_margin_bottom`.
- Mock cap-top offsets: level chip (15 px tall) +3; Expand button (17 px) +4; bottom buttons +25 below the button top.
- Width: Godot's string width = `text_width()` in gen_art_v2.py + 1 (Godot counts the trailing 1 px advance). Mocks use the inked width.

## Changes in 1.2.0
- New icons (OIN-167): `icon_rep_16` (Reputation, thumbs-up), `icon_stress_16` (Stress, storm cloud), `icon_pager_16` (on call, pager). Until now Reputation and Stress reused the heart and on call reused the Energy bolt. They are also appended to `icons_atlas_16` (cells 7-9); earlier cells keep their positions.
- All three are drawn so they still read when rich text shrinks them to 11x11.

## Changes in 1.1.0
- `floor_concrete_tape`: unchanged. The reference mock now phases its stripes from world x, so it matches the tiled engine result.
- New: `bar_frame_small_8x5` + `bar_fill_task_6x3` (20x5 worker task bar), `bar_ticks_energy_seg10_40x7` (segmented 10-pip energy bar).
- Docs: font baseline/line-box notes above.

## Files

| File | Size | Frames / layout | Notes |
|---|---|---|---|
| `tiles/tiles_office_atlas_16.png` | 144×16 | 16×16 tiles: floor_wood_a, floor_wood_b, floor_wood_wall_shadow, rug_teal, floor_kitchen, floor_concrete, floor_concrete_tape, wall_upper, wall_lower | TileSet atlas, 16x16 tiles, no margins/separation. Collision: wall_upper, wall_lower. Mix floor_wood_a/b (~80/20) to hide repeat. |
| `characters/char_player_64x120.png` | 64×120 | cell 16×24, 4×5: idle_down r0 f0,1 @2fps; idle_up r0 f2 @1fps; idle_side r0 f3 @1fps; walk_down r1 f0,1,2,3 @8fps; walk_up r2 f0,1,2,3 @8fps; walk_side r3 f0,1,2,3 @8fps; type r4 f0,1,2,3 @6fps | side = facing right; flip_h for left. 'type' is seated facing camera: place behind desk so desk covers below the chest. Player: pair with ui/chips/marker_you. |
| `characters/char_coworker_a_64x120.png` | 64×120 | cell 16×24, 4×5: idle_down r0 f0,1 @2fps; idle_up r0 f2 @1fps; idle_side r0 f3 @1fps; walk_down r1 f0,1,2,3 @8fps; walk_up r2 f0,1,2,3 @8fps; walk_side r3 f0,1,2,3 @8fps; type r4 f0,1,2,3 @6fps | side = facing right; flip_h for left. 'type' is seated facing camera: place behind desk so desk covers below the chest. |
| `characters/char_coworker_b_64x120.png` | 64×120 | cell 16×24, 4×5: idle_down r0 f0,1 @2fps; idle_up r0 f2 @1fps; idle_side r0 f3 @1fps; walk_down r1 f0,1,2,3 @8fps; walk_up r2 f0,1,2,3 @8fps; walk_side r3 f0,1,2,3 @8fps; type r4 f0,1,2,3 @6fps | side = facing right; flip_h for left. 'type' is seated facing camera: place behind desk so desk covers below the chest. |
| `characters/char_coworker_c_64x120.png` | 64×120 | cell 16×24, 4×5: idle_down r0 f0,1 @2fps; idle_up r0 f2 @1fps; idle_side r0 f3 @1fps; walk_down r1 f0,1,2,3 @8fps; walk_up r2 f0,1,2,3 @8fps; walk_side r3 f0,1,2,3 @8fps; type r4 f0,1,2,3 @6fps | side = facing right; flip_h for left. 'type' is seated facing camera: place behind desk so desk covers below the chest. |
| `characters/char_shadow_12x4.png` | 12×4 |  | Draw under standing/walking characters, centred at feet. Semi-transparent. |
| `props/prop_desk_34x21.png` | 34×21 |  | Worker sits behind (above) it facing camera; draw desk after the worker. |
| `props/prop_desk_standing_34x28.png` | 34×28 |  | Taller desk; standing worker drawn behind it. |
| `props/prop_chair_back_16x12.png` | 16×12 |  | Office chair seen from the front, drawn BEHIND a seated worker. |
| `props/prop_chair_tucked_16x8.png` | 16×8 |  | Chair pushed under an empty desk (use with chip_hire). |
| `props/prop_laptop_back_a_15x10.png` | 15×10 |  | Laptop lid back with stickers; sits on desk top in front of worker. |
| `props/prop_laptop_back_b_15x10.png` | 15×10 |  |  |
| `props/prop_laptop_back_c_15x10.png` | 15×10 |  |  |
| `props/prop_monitor_back_14x15.png` | 14×15 |  | Place at a desk side so it never covers a face. |
| `props/prop_monitor_back_plain_14x15.png` | 14×15 |  |  |
| `props/prop_keyboard_mech_14x6.png` | 14×6 |  |  |
| `props/prop_headphones_9x8.png` | 9×8 |  |  |
| `props/prop_rubber_duck_8x8.png` | 8×8 |  |  |
| `props/prop_can_blue_5x7.png` | 5×7 |  |  |
| `props/prop_can_green_5x7.png` | 5×7 |  |  |
| `props/prop_succulent_8x9.png` | 8×9 |  |  |
| `props/prop_mug_red_7x7.png` | 7×7 |  |  |
| `props/prop_mug_green_7x7.png` | 7×7 |  |  |
| `props/prop_photo_frame_7x8.png` | 7×8 |  |  |
| `props/prop_desk_lamp_9x12.png` | 9×12 |  | Evening: add a PointLight2D (lamp glow #ffcf8a). |
| `props/prop_metrics_tv_34x21.png` | 34×21 |  | Wall-mounted (place on wall rows). |
| `props/prop_whiteboard_kanban_46x26.png` | 46×26 |  | Wall-mounted. |
| `props/prop_wall_clock_14x14.png` | 14×14 |  | Wall-mounted. |
| `props/prop_window_day_34x24.png` | 34×24 |  | Wall-mounted; swap with window_night in the evening. |
| `props/prop_window_night_34x24.png` | 34×24 |  | Wall-mounted. |
| `props/prop_plant_large_16x26.png` | 16×26 |  |  |
| `props/prop_bookshelf_34x34.png` | 34×34 |  |  |
| `props/prop_sofa_42x22.png` | 42×22 |  |  |
| `props/prop_round_table_30x20.png` | 30×20 |  |  |
| `props/prop_stool_12x10.png` | 12×10 |  |  |
| `props/prop_beanbag_16x12.png` | 16×12 |  |  |
| `props/prop_kitchen_counter_50x24.png` | 50×24 |  |  |
| `props/prop_coffee_machine_14x18.png` | 14×18 |  | Sits on kitchen_counter. |
| `props/prop_fridge_18x32.png` | 18×32 |  |  |
| `props/prop_water_cooler_14x30.png` | 14×30 |  |  |
| `props/prop_server_rack_18x34_f2.png` | 36×34 | cell 18×34 ×2 @2fps | Blinking LEDs loop. |
| `props/prop_build_light_9x16_f2.png` | 18×16 | cell 9×16 ×2 (passing, failing) | Wall-mounted. Frame 0 = build passing (green), frame 1 = failing (red). Not an animation: set frame from game state. |
| `ui/icons/icon_money_16.png` | 16×16 |  |  |
| `ui/icons/icon_energy_16.png` | 16×16 |  |  |
| `ui/icons/icon_calendar_16.png` | 16×16 |  |  |
| `ui/icons/icon_code_16.png` | 16×16 |  |  |
| `ui/icons/icon_social_16.png` | 16×16 |  |  |
| `ui/icons/icon_heart_16.png` | 16×16 |  |  |
| `ui/icons/icon_star_16.png` | 16×16 |  |  |
| `ui/icons/icon_rep_16.png` | 16×16 |  | OIN-167. Reputation (how the team sees you): thumbs-up. Reads at 11x11 on dark and cream. |
| `ui/icons/icon_stress_16.png` | 16×16 |  | OIN-167. Stress: storm cloud with a red zigzag. Reads at 11x11 on dark and cream. |
| `ui/icons/icon_pager_16.png` | 16×16 |  | OIN-167. On call this week: pager with a red light. Reads at 11x11 on dark and cream. |
| `ui/icons/icons_atlas_16.png` | 160×16 | cell 16×16 ×10 (money, energy, calendar, code, social, heart, star, rep, stress, pager) | money=coin, energy=bolt, calendar, code=work/coding skill, social, heart=mood, star=XP/learning, rep=reputation, stress, pager=on call. |
| `ui/chips/chip_done_11x9.png` | 11×9 |  | Float over worker head (or empty desk for hire) only when relevant. |
| `ui/chips/chip_stuck_11x9.png` | 11×9 |  | Float over worker head (or empty desk for hire) only when relevant. |
| `ui/chips/chip_idle_11x9.png` | 11×9 |  | Float over worker head (or empty desk for hire) only when relevant. |
| `ui/chips/chip_hire_11x9.png` | 11×9 |  | Float over worker head (or empty desk for hire) only when relevant. |
| `ui/chips/marker_you_23x16.png` | 23×16 |  | Persistent over the player; tail points down at the head. |
| `ui/panels/panel_light_12.png` | 12×12 |  | NinePatchRect / StyleBoxTexture, margins 3 px all sides. |
| `ui/panels/panel_selected_12.png` | 12×12 |  | Selected button state. Margins 3 px. |
| `ui/panels/panel_dark_12.png` | 12×12 |  | Dark bars/overlays. Margins 3 px. |
| `ui/bars/bar_frame_8x7.png` | 8×7 |  | TextureProgressBar under texture, 9-slice margins 2 px. Energy bar: add bar_ticks_energy_seg10_40x7 as the over texture. |
| `ui/bars/bar_ticks_energy_seg10_40x7.png` | 40×7 |  | v1.1. TextureProgressBar over texture (or TextureRect on top) for the 40x7 HUD energy bar: 9 tick lines (1 px #2b2135) splitting the inner 38 px into 10 pips. Do not stretch; use at exactly 40x7. |
| `ui/bars/bar_frame_small_8x5.png` | 8×5 |  | v1.1. Under texture for the 20x5 worker task bar; 9-slice margins 1 px (left/right 2 px also fine). |
| `ui/bars/bar_fill_task_6x3.png` | 6×3 |  | v1.1. Progress texture for the worker task bar, inset 1 px inside bar_frame_small (inner 18x3). Stretch horizontally only; the lime top row is the highlight. |
| `ui/bars/bar_fill_energy_6x5.png` | 6×5 |  | TextureProgressBar progress texture (stretch), inset 1 px inside bar_frame. |
| `ui/bars/bar_fill_progress_6x5.png` | 6×5 |  | TextureProgressBar progress texture (stretch), inset 1 px inside bar_frame. |
| `ui/bars/bar_fill_skill_6x5.png` | 6×5 |  | TextureProgressBar progress texture (stretch), inset 1 px inside bar_frame. |
| `ui/bars/bar_fill_social_6x5.png` | 6×5 |  | TextureProgressBar progress texture (stretch), inset 1 px inside bar_frame. |
| `ui/emotes/emotes_12x11_f3.png` | 36×11 | cell 12×11 ×3 (happy, stressed, sleepy) | Pop above head for ~1.5 s; tail bottom-centre. |
| `fx/fx_code_glyphs_9x10_f4.png` | 36×10 | cell 9×10 ×4 @6fps | Rising '</>' while a worker types; loop or play once per task tick. |
| `palette/palette_cozy32_v2_32x1.png` | 32×1 |  | All art uses only these 32 colours. |
| `fonts/desk9.fnt` | — |  | BMFont text format; Godot 4 imports .fnt directly as FontFile. Glyphs are white: tint with font_color. Cap height 9 px, line 13 px, base 9. Use at size 13 only (never fractional scale). Regular: all labels, sentence case. |
| `fonts/desk9_0.png` | 128×65 |  |  |
| `fonts/desk9_bold.fnt` | — |  | BMFont text format; Godot 4 imports .fnt directly as FontFile. Glyphs are white: tint with font_color. Cap height 9 px, line 13 px, base 9. Use at size 13 only (never fractional scale). Bold: money and level values. |
| `fonts/desk9_bold_0.png` | 128×65 |  |  |

## MVP coverage (career prototype brief)
- Office tiles ✔ (floor ×2, wall shadow, rug, kitchen, concrete, tape, wall upper/lower)
- Desk / computer / furniture ✔ (desk, standing desk, chairs, laptops ×3, monitors ×2, keyboard, 30+ props)
- Player with idle / walk (4 dirs via flip) / typing ✔; 3 coworkers ✔ (same layout)
- Core UI icons ✔ money, energy, calendar, code skill, social, mood, XP, reputation, stress, on call; plus panels, bars, chips, 'You' marker, emotes, code fx, font

**Pending the game design document:** screen-specific UI (job board, shop, calendar view, menus), extra stats icons, and office-upgrade tiers. These will be added as a follow-up once the design doc is approved.

Regenerate everything with `python3 tools/export_pack.py` (pure Python 3, no dependencies).
