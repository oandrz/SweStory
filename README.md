# SWEStory

A cozy pixel-art management sim about a software engineer's career, built in **Godot 4** (GDScript) for iOS and Android, portrait and touch-first.

> Status: art pipeline only. The starter art pack v1 is imported and wired up (TileSet, SpriteFrames, theme, fonts). Gameplay code waits until the game design document is approved.

## Requirements
- Godot **4.7.x** (`godot` on PATH, or `/Applications/Godot.app/Contents/MacOS/Godot`)

## Run
```sh
godot --path .            # runs the smoke scene (res://scenes/smoke/mock_office.tscn)
godot --path . -e         # open in the editor
```

## Project layout
Conventions for gameplay code (folder layout, autoloads, signals, content and save formats, style) are in [ARCHITECTURE.md](ARCHITECTURE.md).

| Path | What |
|---|---|
| `art/` | Starter art pack v1 from the Pixel Art Director (see `art/manifest.md` / `manifest.json`). Source PNGs + fonts. |
| `art/resources/` | **Generated** Godot resources: `tileset_office.tres`, `sprite_frames/*.tres`. |
| `art/tools/` | The art director's Python generators (ignored by Godot via `.gdignore`). |
| `ui/theme/swestory_theme.tres` | **Generated** project theme (Desk 9 font, panels, buttons, bars). Set as the project's custom theme. |
| `scenes/smoke/mock_office.tscn` | **Generated** in-engine rebuild of the reference mock. It's a smoke test for the art import, not gameplay. |
| `tools/` | Godot scripts that build the generated resources from `art/manifest.json`. |
| `docs/art_reference/` | Reference mock PNGs (target look). |

## Rebuilding generated resources
After updating anything in `art/` (e.g. a new art pack drop), run:
```sh
godot --headless --import                                   # import new/changed PNGs and fonts
godot --headless --script res://tools/build_art_resources.gd  # TileSet, SpriteFrames, theme
godot --headless --script res://tools/build_mock_office.gd    # smoke scene
godot --headless --import                                   # pick up the regenerated resources
```
Generated files are overwritten. Don't hand-edit them. Change the build scripts or the manifest instead. Both build scripts are deterministic: with no input changes, the sequence above leaves `git status` clean.

**Fresh clone: the first `--import` prints about 20 `Failed loading resource` errors.** This is expected. The project theme (`gui/theme/custom`) loads at startup, before its textures and fonts have been imported. The import still completes, and a second `godot --headless --import` (or opening the editor) runs clean. Commit any `.import` / `.uid` files Godot creates: Godot 4.4+ expects them in version control.

Screenshot the smoke scene at native resolution (handy for comparing with `docs/art_reference/mock_office_v2_270x480.png`):
```sh
godot --path . --resolution 270x480 --script res://tools/dev/screenshot.gd -- res://scenes/smoke/mock_office.tscn /tmp/shot.png
godot --headless --script res://tools/dev/pixel_diff.gd -- /tmp/shot.png docs/art_reference/mock_office_v2_270x480.png /tmp/diff.png --tol=8
```
`pixel_diff.gd` prints how many pixels differ, overall and per HUD region (the world animates, so use the HUD numbers). `--tol=8` ignores small colour shifts, so you see layout mismatches only.

## Pixel-art settings (set in `project.godot`)
- Viewport 270×480, stretch mode `viewport`, aspect `expand`, scale mode `integer`, portrait.
- Default canvas texture filter **Nearest**; `snap_2d_transforms_to_pixel` and `snap_2d_vertices_to_pixel` on.
- Texture import defaults: Lossless, no mipmaps.

## Art usage cheatsheet
- **Characters**: `AnimatedSprite2D` with `art/resources/sprite_frames/char_*.tres`, `centered=false`, `offset=(-8,-24)` (node position = feet). Animations: `idle_down`, `idle_up`, `idle_side`, `walk_down`, `walk_up`, `walk_side` (faces right; `flip_h` for left), `type` (seated, facing camera).
- **Props**: `Sprite2D`, `centered=false`, `offset = -(floor(w/2), h)` (bottom-centre, see `pivot.godot_offset` in the manifest). Put them under a `y_sort_enabled` parent.
- **Seated desk stations**: one `Node2D` at the desk's bottom-centre, **not** y-sorted, with children in this order: chair back → worker → desk → desk props → chips. The station y-sorts as a unit. See `_station()` in `tools/build_mock_office.gd`.
- **Strips**: build light → `Sprite2D` `hframes=2` (frame 0 passing, 1 failing). Emotes → `hframes=3` (happy, stressed, sleepy). Server rack and code-glyph FX → `sprite_frames/prop_server_rack.tres`, `fx_code_glyphs.tres`.
- **TileSet**: atlas source 0, columns in manifest order (`floor_wood_a`, `floor_wood_b`, `floor_wood_wall_shadow`, `rug_teal`, `floor_kitchen`, `floor_concrete`, `floor_concrete_tape`, `wall_upper`, `wall_lower`). Walls have collision on physics layer 0, and every tile has a `tile_name` custom data string.
- **Theme variations**: `LabelBold` (money/level values), `LabelChip` (bold text inside a `PanelChip`), `LabelLight` (on dark), `PanelDark`, `PanelSelected`, `PanelChip`, `ButtonTab` (icon-over-text tab button), `BarEnergy`, `BarProgress`, `BarSkill`, `BarSocial` (40×7 / 30×7 HUD bars), `BarTask` (20×5 worker task bar over a head). The HUD energy bar adds `art/ui/bars/bar_ticks_energy_seg10_40x7.png` as a child `TextureRect` over the fill, at native size (10 pips).
- **Font**: Desk 9 BMFont at size **13 only** (the theme default). Glyphs are white and tinted via `font_color`.

## Builds
Desktop and Android export presets come with the first gameplay milestone. iOS export needs the project owner's Apple developer account; steps will be documented here.

## Licenses
See [LICENSES.md](LICENSES.md).
