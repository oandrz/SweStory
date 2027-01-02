# Licenses and asset provenance

## Art: `art/` and `docs/art_reference/`
**SWEStory starter art pack v1** (`swestory_art` 1.0.0-starter, art style guide v2), made for this project by the SWEStory Pixel Art Director (task OIN-2).

- All sprites, tiles, UI, and the **Desk 9** bitmap fonts are **original**. They are drawn from code by `art/tools/gen_art_v2.py` and `art/tools/export_pack.py` (pure Python 3 stdlib). No third-party images, fonts or traced references are used.
- Ownership: project-owned original work, for use in SWEStory.

Later additions, same source, licence and ownership:

| File | Source |
|---|---|
| `art/ui/icons/icon_rep_16.png` | `art/tools/gen_art_v2.py`, `ICONS["rep"]` (Reputation, thumbs-up; OIN-167, pack 1.2.0) |
| `art/ui/icons/icon_stress_16.png` | `art/tools/gen_art_v2.py`, `ICONS["stress"]` (Stress, storm cloud; OIN-167, pack 1.2.0) |
| `art/ui/icons/icon_pager_16.png` | `art/tools/gen_art_v2.py`, `ICONS["pager"]` (on call, pager; OIN-167, pack 1.2.0) |
| `docs/art_reference/icons_oin167_compare.png` | `art/tools/preview_icons_oin167.py` (review sheet, not used in game) |

## Placeholder art in code
- `scripts/ui/cat_sprite.gd`: a 12×9 pixel pattern for Null the cat, drawn in code by the Game Engineer using the art pack palette. It's original and temporary until the cat sprite from the art list arrives.
- Event-card portraits are crops of the art pack character sheets (see above). Nothing new is added.

## Audio: `audio/`
Made for this project by the SWEStory Music Director (tasks OIN-110 and OIN-158). Everything is **original**: composed for SWEStory and synthesized from code by the scripts in `audio/tools/` (pure Python 3 stdlib). No samples, recordings, loops, sound libraries, soundfonts or AI music services are used, and nothing imitates an existing game or song.

| File | Source |
|---|---|
| `audio/music/mus_office_day.wav` | `audio/tools/gen_music.py`, `office_day()`, original composition "Office Day" |
| `audio/music/mus_coffee_corner.wav` | `audio/tools/gen_music.py`, `coffee_corner()`, original composition "Coffee Corner" |
| `audio/music/mus_quiet_desks.wav` | `audio/tools/gen_music.py`, `quiet_desks()`, original composition "Quiet Desks" |
| `audio/sfx/sfx_ui_tap.wav` | `audio/tools/gen_sfx.py`, `ui_tap()` |
| `audio/sfx/sfx_card_open.wav` | `audio/tools/gen_sfx.py`, `card_open()` |
| `audio/sfx/sfx_work_1.wav`, `sfx_work_2.wav`, `sfx_work_3.wav` | `audio/tools/gen_sfx.py`, `work()` |
| `audio/sfx/sfx_people.wav` | `audio/tools/gen_sfx.py`, `people()` |
| `audio/sfx/sfx_break.wav` | `audio/tools/gen_sfx.py`, `take_break()` |
| `audio/sfx/sfx_go_home.wav` | `audio/tools/gen_sfx.py`, `go_home()` |
| `audio/sfx/sfx_task_done.wav` | `audio/tools/gen_sfx.py`, `task_done()` |
| `audio/sfx/sfx_payday.wav` | `audio/tools/gen_sfx.py`, `payday()` |
| `audio/sfx/sfx_promotion.wav` | `audio/tools/gen_sfx.py`, `promotion()` |

- Ownership: project-owned original work, for use in SWEStory.

## Game content: `data/`
Events, characters, company names, task titles and UI text are original, written for SWEStory from the approved game design document (GDD v2). Project-owned.

## Code
Project code: © SWEStory project. All rights reserved unless a license file says otherwise. No third-party code or plugins are included.

## Engine
Godot Engine, MIT license, © Juan Linietsky, Ariel Manzur and contributors. https://godotengine.org/license
Exported builds include the Godot export templates (MIT) and their bundled third-party libraries. See https://godotengine.org/license for the full list.
