# SWEStory

A cozy pixel-art management sim about a software engineer's career, built in **Godot 4** (GDScript) for iOS and Android, portrait and touch-first.

> Status: **playable career-path prototype (v0.1.0)**, built from the approved game design document (GDD v2, approved 2026-12-30). The business path, final art and the full soundtrack are out of scope for this milestone.

## What's in the prototype
- **Time loop** (GDD 1): days of 3 blocks plus an Evening, 5-day weeks with a 2-block Weekend, 10-day sprints and 30-day quarters, all following the end-of-period pipeline in GDD 1.3.
- **Stats** (GDD 2): energy, stress, money, reputation, clout and team debt, plus five skills that level up on the 50·n² XP curve.
- **Work loop** (GDD 3.2): Sprint Planning (plan 50-150% of what the team expects), tasks, bugs and hotfixes, tech debt, Sprint Reviews and pay.
- **Career** (GDD 3.4-3.7): quarterly performance reviews, promotions from L1 Junior to L4 Staff (with the Staff Project), on-call weeks, and job switching between Pebblebyte, Harborline and Omnistack (job board, interviews, offers, counter-offers).
- **Failure states** (GDD 3.9): burnout and extended leave, performance plan (after two low reviews in a row), Let go, layoff, unemployment, overdraft, and Fresh Start leading to New Game+.
- **96 events:** the 41 in the GDD catalogue and 55 story cards, loaded from JSON, with skill checks, chained events and the CI validator.
- **Desk Shop**, books, courses and treats (GDD 5.2).
- **Save/load**: a single JSON slot including the RNG state. Autosaves every day and after reviews. Writes are atomic, and the previous save is kept as `save.json.bak` for recovery.
- **Office Hub UI** (GDD 6): office scene built from the starter art pack, stat strip, task card, contextual action tray with Auto and More, event cards and review screens.
- **Sound:** three music pieces that take turns with 4 s of silence between them, from the title screen on, dipping for bad-news cards, and 9 kinds of effect including the promotion, with Music and Effects volume in *Menu → Settings*.
- **Debug menu** for dev builds (GDD 7.1): triple-tap the calendar. Its *Performance* section has the FPS overlay (see [Measuring frame rate](#measuring-frame-rate-on-a-device)).

Conventions for gameplay code (folder layout, autoloads, signals, content and save formats, style) are in [ARCHITECTURE.md](ARCHITECTURE.md).

## Requirements
- Godot **4.7.x** (`godot` on PATH, or `/Applications/Godot.app/Contents/MacOS/Godot`)
- For builds: Godot 4.7.2 export templates (*Editor → Manage Export Templates*). Android builds also need the Android SDK and JDK 17.

## Run
```sh
godot --path .            # play
godot --path . -e         # open in the editor
```
The window opens at 540×960. The game renders at 270×480 at 2x (see [Screen fit](#pixel-art-settings-set-in-projectgodot)).

## Tests and tools (headless)
```sh
godot --headless --script res://tools/validate_events.gd                # event, text and tutorial validator (GDD 3.10)
godot --headless --script res://tools/run_tests.gd                      # save round-trip, all 96 events x every choice, failure states, formulas
godot --headless --path . res://tools/tests/save_safety_test.tscn       # atomic save, .bak fallback, failed Continue never overwrites
godot --headless --path . res://tools/tests/debug_menu_touch_test.tscn  # debug menu fits a 270 px phone and scrolls by dragging on buttons
godot --headless --path . res://tools/tests/sheet_touch_test.tscn       # swipes on sheet and modal buttons reach the scroll container
godot --headless --path . res://tools/tests/text_fit_test.tscn          # no text is cut off or spills out at 270x480, in the longest cases
godot --headless --path . res://tools/tests/next_step_test.tscn         # the next-step strip: taps, long press, the Profile row it lights up, its toast
godot --headless --path . res://tools/tests/tutorial_test.tscn          # first-day tips with real taps: order, Skip, closing the app at each tip, Replay, Auto, layout at every size
godot --headless --path . res://tools/tests/resize_layout_test.tscn     # screen fit at phone/fold/tablet sizes: picture covers, column >= 90% on phones, taps land, safe-area maths
godot --path . res://tools/tests/sharp_present_test.tscn                # sharp scaling on 720/1008 px phones, read back from the GPU: needs a window, not --headless
godot --headless --path . res://tools/tests/sound_test.tscn             # taps real buttons: one sound each, priorities, Auto, music never restarts, a piece change and its silence, volume, files exist
godot --headless --script res://tools/run_bot.gd -- --seeds 10 --days 120 --roundtrip   # bot years (balanced|grinder|lazy|random|steady via --style)
godot --headless --script res://tools/dev/balance_diag.gd -- --seeds 100 --days 360 --style balanced   # balance diag: promotion reach, ratings
godot --headless --script res://tools/run_bot.gd -- --seeds 100 --days 360 --treats   # bots also buy treats on stressed weekends
godot --path . -- --autoplay --days 120                                 # one in-game year through the real UI at 10x (debug builds only, never saves)
godot --path . --resolution 270x480 -- --shots /tmp/shots               # screenshots of key screens
```
`sound_test` checks which sounds start, not that they can be heard. To check the real output, record the game's audio (needs a window and `ffmpeg`):
```sh
godot --path . --resolution 270x480 --fixed-fps 30 --write-movie build/sound.avi res://tools/dev/sound_capture.tscn > build/sound.log
ffmpeg -y -loglevel error -i build/sound.avi build/sound.wav && python3 tools/dev/sound_capture_check.py build/sound.wav build/sound.log
```
After adding new `class_name` scripts, run `godot --headless --editor --quit` once to refresh the class cache.

CI (`.github/workflows/ci.yml`) runs the validator, the test suite and a 10-seed bot year on every push. It runs the sharp-present test in a virtual X display (`xvfb-run`) with Mesa's software OpenGL, because a headless run draws nothing.

`sharp_present_test.tscn` covers the root with a random pattern and checks the sharp presenter's output pixel by pixel against the shader's maths. To see it catch a broken shader, add `-- --broken=syntax`, `--broken=nearest` or `--broken=dim`; each must fail. For before/after comparisons of a rendering change, `tools/dev/sharp_capture.gd` saves what the presenter draws for the title screen and the hub (windowed, game time frozen), and `pixel_diff.gd` compares two captures.

## Project layout
| Path | What |
|---|---|
| `data/` | **All designer-tunable content.** `balance.json` (every constant from GDD 1-5), `events/*.json` (96 events), `employers.json`, `shop.json`, `tasks.json` (task titles), `audio.json` (which sound plays when), `strings/en.json` (UI text), `cosmetics.json` (empty schema, GDD 8.4). |
| `scripts/core/` | `sim.gd`: the rules engine (pure logic, no nodes, no file IO): state, calendar, day pipeline and public API, with the rules split into `week_cycle.gd`, `work_week.gd`, `time_off.gd`, `path_model.gd` and `career_path.gd` (what the current way of playing does, §11), `sprint_model.gd`, `career_model.gd`, `next_step.gd`, `job_market.gd` and `action_tray.gd` (ARCHITECTURE.md §10). `event_engine.gd`: conditions, selection and effects. `data.gd` (autoload `Data`) and `game.gd` (autoload `Game`: save file and settings). |
| `scripts/ui/` | Office Hub, office scene, modal layer, debug menu, title and avatar creator. The UI is built in code with the art pack theme. |
| `scripts/bot/` | Auto-play bot used by tests, balance runs and the debug menu. |
| `tools/` | Headless validator, tests, bot runner and the art resource builders. |
| `audio/` | Music and sound effects from the Music Director. |
| `art/` | Starter art pack v1 from the Pixel Art Director (see `art/manifest.md`). `art/resources/` and `ui/theme/` are generated; don't hand-edit them. |
| `scenes/main.tscn` | Main scene. `scenes/smoke/mock_office.tscn` is the art-import smoke test. |

### Tuning content without code
- **Balance:** edit `data/balance.json`. Keys follow the GDD sections and each block has a `_doc` note.
- **First-day tips:** edit `data/tutorial/first_day.json` and the texts under `tutorial` in `data/strings/en.json`. [docs/TUTORIAL.md](docs/TUTORIAL.md) explains every key.
- **Events:** add or edit entries in `data/events/<category>.json` using the schema in GDD 3.10, then run the validator. [docs/EVENTS.md](docs/EVENTS.md) is the authoring guide. It rejects:
  - unknown keys
  - chances that don't sum to 1.0
  - text over its cap (body 140, choice 28, outcome 100, task title 30)
  - emoji or glyphs the Desk 9 font doesn't have
  - unknown portraits or chain targets

  The font has only `A-Z a-z 0-9 $ : . , ! ? / + - % '` and space. Inline icons use `[i:name]` tags.
- **Sounds:** `data/audio.json` maps each action and moment to a sound, with its priority and limits, lists the cards that lower the music, and gives the promotion card its own sound (`card_sounds`). `music.pieces` is the list of pieces in playing order, with `silence_seconds` between them, `fade_in_seconds` for the first one and `fade_out_seconds` at the end of each. Cards are named by their title, so renaming one in `career_model.gd` needs the same change here (`sound_test` checks it). Several files under one sound play in turn. Add the WAV under `audio/`, then run `sound_test`.
- **Currency symbol:** `currency_symbol` in `balance.json`. The GDD still has `$` as an open question for the user.

## Art pipeline
The smoke scene `scenes/smoke/mock_office.tscn` checks the art import:
```sh
godot --path . res://scenes/smoke/mock_office.tscn
```

### Rebuilding generated resources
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

### Pixel-art settings (set in `project.godot`)
- **`Screen` overrides the stretch settings at run time.** `project.godot` still says aspect `expand` and scale mode `integer`, but those only apply before the first frame. `Screen` sets aspect `keep` and an integer or fractional scale per window size. Don't "fix" one to match the other: change `ScreenFit.compute()` instead.
- Base viewport 270×480, stretch mode `viewport`, portrait. At run time the `Screen` autoload (`scripts/ui/screen_fit.gd`, OIN-88) picks the viewport size and scale for each window size, and does it again on every resize:
  - **Whole-number scale** wherever it fills the screen: phones where the 266 px play column then takes at least 90% of the width (1080, 1344, 1440 px wide), plus tablets, foldables, landscape and desktop windows. The viewport is at least 268×480 and grows to fill the rest, so the INK backdrop reaches the edges. Pixels are exactly square, as before. Any leftover is under one art pixel (a few device pixels).
  - **Fractional scale** on phones where a whole number would leave the column under 90% of the width (for example 1008 and 720 px wide). The viewport is 270 px wide. The root viewport is detached from the screen, and a separate window-sized viewport copies it to the screen with a sharp-bilinear shader instead of Godot's nearest-neighbour blit: every art pixel is an equal block, and only the one device pixel on a block edge that straddles two art pixels is blended. This costs more than Godot's single blit: the presenter's own render target is cleared and drawn, then copied to the screen. The presenter draws with blending off and has no full-window rectangle under the picture (OIN-103). Drawing straight to the screen would save the copy, but on Android's GLES3 it turns the picture upside down, so it isn't used. The cost on a low-end phone hasn't been measured yet.
  - `Screen.fitted` is emitted after every re-fit. Explicitly placed UI listens to it as well as to `size_changed`, because two window sizes can share a viewport size but not a scale (1080×2400 and 720×1600 are both 270×600), and then only the insets change.
  - Godot's own stretch transform still maps input in both cases, so touches land on what is drawn. `ScreenFit.compute()` is pure. `tools/tests/resize_layout_test.tscn` checks cover, column share, taps and centring at every size.
- Safe area: `UIKit.safe_margins()` returns the cutout and system-bar insets in viewport pixels, counting only the part that overlaps the picture (`ScreenFit.safe_insets()`), so nothing is inset twice.
- Tablets and foldables: the hub stays a centred 266 px column and the extra space shows the INK backdrop. On Android 12L+ large screens (tablets, foldable inner displays), the system letterboxes the portrait-locked app into a portrait window. Rotation, folding/unfolding and split-screen resize the window **while the game runs**, so anything placed with explicit coordinates must re-place itself on `get_viewport().size_changed` (see `Hub._on_viewport_resized`, `ModalLayer._on_viewport_resized`). Prefer anchors for new UI.
- Default canvas texture filter **Nearest**; `snap_2d_transforms_to_pixel` and `snap_2d_vertices_to_pixel` on.
- Texture import defaults: Lossless, no mipmaps.

### Art usage cheatsheet
- **Characters**: `AnimatedSprite2D` with `art/resources/sprite_frames/char_*.tres`, `centered=false`, `offset=(-8,-24)` (node position = feet). Animations: `idle_down`, `idle_up`, `idle_side`, `walk_down`, `walk_up`, `walk_side` (faces right; `flip_h` for left), `type` (seated, facing camera).
- **Props**: `Sprite2D`, `centered=false`, `offset = -(floor(w/2), h)` (bottom-centre, see `pivot.godot_offset` in the manifest). Put them under a `y_sort_enabled` parent.
- **Seated desk stations**: one `Node2D` at the desk's bottom-centre, **not** y-sorted, with children in this order: chair back → worker → desk → desk props → chips. The station y-sorts as a unit. See `_station()` in `tools/build_mock_office.gd`.
- **Strips**: build light → `Sprite2D` `hframes=2` (frame 0 passing, 1 failing). Emotes → `hframes=3` (happy, stressed, sleepy). Server rack and code-glyph FX → `sprite_frames/prop_server_rack.tres`, `fx_code_glyphs.tres`.
- **TileSet**: atlas source 0, columns in manifest order (`floor_wood_a`, `floor_wood_b`, `floor_wood_wall_shadow`, `rug_teal`, `floor_kitchen`, `floor_concrete`, `floor_concrete_tape`, `wall_upper`, `wall_lower`). Walls have collision on physics layer 0, and every tile has a `tile_name` custom data string.
- **Theme variations**: `LabelBold` (money/level values), `LabelChip` (bold text inside a `PanelChip`), `LabelLight` (on dark), `PanelDark`, `PanelSelected`, `PanelChip`, `ButtonTab` (icon-over-text tab button), `BarEnergy`, `BarProgress`, `BarSkill`, `BarSocial` (40×7 / 30×7 HUD bars), `BarTask` (20×5 worker task bar over a head). The HUD energy bar adds `art/ui/bars/bar_ticks_energy_seg10_40x7.png` as a child `TextureRect` over the fill, at native size (10 pips).
- **Font**: Desk 9 BMFont at size **13 only** (the theme default). Glyphs are white and tinted via `font_color`.

## Audio pipeline
All music and sound effects are generated from code (Python 3 standard library only). To rebuild and check them:
```sh
python3 audio/tools/gen_music.py      # audio/music/*.wav, 10 to 20 s each; add a name to build one
python3 audio/tools/gen_sfx.py        # audio/sfx/*.wav
python3 audio/tools/check_audio.py    # format, loop join, peaks, overlap clipping, loudness
godot --headless --import
godot --headless --script res://tools/tests/audio_import_test.gd   # QOA compression, exact loop, size budget
```
- **Format:** 16-bit 32 kHz WAV, music in stereo and effects in mono, imported with QOA compression.
- **Loop points:** a new music track needs `edit/loop_mode=2` and `edit/loop_end=<frame count>` in its `.import` file. "Detect from WAV" drops the last sample.
- **Endings:** `mus_coffee_corner` and `mus_quiet_desks` end on a chord that rings out, so they can loop or play once. `mus_office_day` has no ending and needs a fade if it stops.
- **Levels:** music is -20 LUFS with peaks at -8 dB or lower, and effects peak at -10.5 dB or lower. That way the music and any two effects can't clip together at full volume, so don't boost them above 0 dB in playback.
- The checks can't tell whether anything sounds good. That takes a person listening, ideally on a phone speaker.

## Builds
Export presets are in `export_presets.cfg`. Output goes to `build/`, which is git-ignored. **No keystores, passwords or team IDs are committed.**

### Desktop (quick testing)
```sh
godot --headless --export-release "macOS" build/macos/SWEStory.zip
godot --headless --export-release "Windows Desktop" build/windows/SWEStory.exe
godot --headless --export-release "Linux" build/linux/SWEStory.x86_64
```
The macOS build is ad-hoc signed and not notarized. On first launch, right-click the app and choose *Open*.

### Android (APK)
1. In *Editor Settings → Export → Android*, set the **Android SDK path** and the **Java SDK path** (JDK 17). Set a **debug keystore** too. You can make one with:
   ```sh
   keytool -genkeypair -keystore debug.keystore -storepass android -alias androiddebugkey -keypass android \
     -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=Android Debug,O=Android,C=US"
   ```
2. Export a debug-signed APK (installable for testing):
   ```sh
   tools/dev/android.sh template    # always, right before every export
   godot --headless --export-debug "Android" build/android/SWEStory-debug.apk
   python3 tools/dev/android_manifest.py check build/android/SWEStory-debug.apk
   adb install -r build/android/SWEStory-debug.apk
   ```
   `template` copies Godot's Android template and adds the setting changes it leaves out of the manifest. Without that, Android closes the game when the player changes the font size, bold text or wallpaper (OIN-123). The export fails if the patched template is missing. Always run it right before you export, not only after a Godot upgrade: Godot may not notice that the custom template it finds was made from an older version, and would export the old engine. The `check` step fails unless the finished APK has the fix, so don't install an APK that fails it. `tools/dev/android.sh build` runs all three steps for you.

   Release assets are named with the version. From 0.2.0 there are two, built from the same commit. For 0.2.1 they are `SWEStory-0.2.1.apk` for testers (`--export-release`, no debug menu) and `SWEStory-0.2.1-qa-debug.apk` for QA only (`--export-debug`). Sign both with the key used since v0.1.6, passed in through the `GODOT_ANDROID_KEYSTORE_RELEASE_*` and `_DEBUG_*` environment variables. With any other key the file won't install over the last one, and testers lose their saves. `tools/dev/android.sh build` makes a throwaway key, so never publish its output. If `godot --headless` reports *A valid Java SDK path is required*, the Java SDK path in Editor Settings is empty. Set it to a JDK 17 home:
   ```sh
   /usr/libexec/java_home -v 17
   ```
3. For a store release, create a private release keystore and enter it only in your local export settings, or set it through the `GODOT_ANDROID_KEYSTORE_RELEASE_PATH`, `_USER` and `_PASSWORD` environment variables. Never commit it.

The package is `com.swestory.prototype`, min SDK 24, arm64-v8a + armeabi-v7a, portrait.

To run a build on an emulator and capture a screenshot for a PR, see [docs/ANDROID_EMULATOR.md](docs/ANDROID_EMULATOR.md).

### iOS (needs the project owner's Apple developer account)
iOS builds have to be signed with an Apple Developer Program membership, which only the account owner has. Steps:
1. On a Mac with **Xcode** installed, open Xcode once and sign in with the Apple ID: *Xcode → Settings → Accounts*.
2. Find the **Team ID** at https://developer.apple.com/account under *Membership details*.
3. In Godot (*Project → Export → iOS*), set:
   - `App Store Team ID` = your Team ID
   - `Bundle Identifier` = `com.swestory.prototype`, or your own reverse-DNS ID
   - export method: *Development* for testing on your own devices, or *App Store* for TestFlight

   Keep these local and don't commit the team ID.
4. Export: `godot --headless --export-debug "iOS" build/ios/SWEStory.xcodeproj`. This writes an Xcode project.
5. Open `build/ios/SWEStory.xcodeproj` in Xcode. Choose your team under *Signing & Capabilities* (Xcode manages the provisioning profile) and plug in an iPhone.
6. Press *Run* to install on the device. For TestFlight, use *Product → Archive* and then *Distribute App → App Store Connect*.

Portrait orientation is set in both the preset and the project settings.

### Measuring frame rate on a device
GDD 7.3 item 7 asks for 60 fps on a real Android phone. Debug builds have an on-device overlay:
triple-tap the calendar → *Performance* → **FPS overlay: off/ON**, then *Close*. The overlay stays up while you play and goes away when the app restarts. It is never saved, and release exports have no debug menu, so they can't show it.

| Line | Meaning |
|---|---|
| `FPS 60   low 58 (5s)` | Godot's current frames per second, and the lowest frame count in any whole second of the last 5 s |
| `worst 18.2 ms (5s)` | the longest single frame in the last 5 s (16.7 ms = 60 fps, 8.3 ms = 120 fps) |
| `>20 ms: 3 of 1234 frames` | frames slower than 20 ms (below 50 fps) out of all frames since the overlay was turned on or *Reset FPS stats* was pressed |
| `display 120 Hz  vsync on  max_fps 0 (no cap)` | the refresh rate Android is currently giving the app, the V-Sync mode, and `Engine.max_fps` (0 = no cap) |

Frame times are measured with the wall clock between frames, not Godot's smoothed `_process` delta, so hitches aren't hidden.

**What the build targets:** the project leaves the rendering defaults alone. V-Sync is on, `max_fps` is 0 (uncapped) and no preferred frame rate is requested from Android. Godot presents one frame per display refresh at whatever rate Android picks for the app. On a 120 Hz phone like the Pixel 9 Pro XL, that's 60 or 120 Hz depending on the system's *Smooth Display* setting and its own frame-rate policy. The overlay's `display` line shows which one you got, and `FPS` should match it. On the emulator's 160 Hz-capable Fold cover screen, Android gave the app 53 Hz (160/3), and the build held 53 fps.

## Known gaps (tracked for follow-up)
- **Art still pending from the art list (GDD 7.1):**
  - 48×48 portraits: event cards show a 3× head crop from the character sheets, tinted per NPC.
  - Null the cat: a code-drawn 12×9 placeholder.
  - The layered avatar: the avatar creator stores skin, hair and shirt choices but only previews a tint.
  - The employer palette-swap shader: approximated with a floor tint.
  - A dedicated Home tileset: the Home scene reuses office tiles.
- **Font:** Desk 9 has no `( ) & " # < > =` or brackets, so text avoids them. For example "Lunch & Learn" is written "Lunch and Learn".
- **Sound:** three music pieces and a first set of effects. It hasn't been tried on a real phone, and nobody has judged by ear how the pieces sound one after another in the game. On iPhone, Godot's default audio session should follow the silent switch and mix with other apps; that is also untested.
- **Not in the prototype by design:** the business path, the manager track, the Style Shop and ads (GDD 7.2).
- **Interpretation to confirm with the Game Designer:** while unemployed, only events tagged `home` roll (currently the recruiter), because the rest happen at the office.
- **Balance (OIN-32 patch, v0.1.4):** 100 balanced bot years (360 days) reach L2 / L3 / L4 in 100 / 96 / 64 runs, at a median of Q2 / Q6.3 / Q10.3, with 0 burnouts. The random tapper reaches L4 in 9 runs. The burnout-warning threshold is `stress.warning_at` in `balance.json`. The validator fails if `EV_WB_BURNOUT_WARNING.conditions.stress_gte` doesn't match it, so change both together.

## Licenses
See [LICENSES.md](LICENSES.md).
