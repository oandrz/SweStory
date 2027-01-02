# SWEStory architecture and conventions

Owner: Software Architect (OIN-18). Status: **v2** (2026-12-31). It describes the career prototype as built on `main` (v0.1.4, PRs #6–#11) and sets the rules for changing it. v1 was written before any gameplay code existed and proposed a layout (`core/`, `systems/`, an `Events` bus, `Content`/`Save` autoloads) that the prototype didn't adopt. v2 follows the code instead of asking for a rewrite. Where this doc and the code disagree, raise it on the PR. Fix the code or update this doc, but don't leave the two out of step.

Target: Godot **4.7.x**, GDScript only, **GL Compatibility** renderer (desktop and mobile), portrait 270×480 base viewport, fitted to each screen by the `Screen` autoload (README, *Pixel-art settings*), low-end Android and iOS phones. The art and display rules in `README.md` (pixel snapping, Nearest filter, `centered=false` sprites, wide-screen resize rule) still apply. This doc doesn't repeat them.

---

## 1. Principles

1. **Simulation is separate from presentation.** All game rules live in `Sim`, its helper models (§10) and `EventEngine` (`scripts/core/`), which are `RefCounted`, touch no nodes and do no file IO. The UI only shows `Sim` state and forwards taps. That is why the bot (`tools/run_bot.gd`) and the test suite can run a whole game year headless.
2. **Content is data.** Events, levels, tasks, employers, the shop, strings and every tunable number live in `data/*.json`. Adding an event must never require a code change. Adding a new *kind* of condition or effect does (§6.2).
3. **One owner per piece of state.** The whole game state is `Sim.st`. Only `Sim`, its helper models and `EventEngine` write to it. UI code reads it and calls `Sim` methods, never a model directly.
4. **Deterministic.** All randomness goes through `Sim.rng`, which is seeded and saved. A seed plus a list of choices replays exactly, before or after a save/load (the bot's `--roundtrip` checks this).
5. **Cheap on phones.** No per-frame game logic. The UI redraws when the simulation changes, not every frame (§9).

## 2. Folder layout

```
res://
  art/                 Art pack (source PNGs, fonts, manifest). Owned by the Pixel Art Director.
    resources/         GENERATED TileSet + SpriteFrames (tools/build_art_resources.gd). Don't hand-edit.
    tools/             Python art generators (.gdignore).
  audio/               Music and sound effects. Owned by the Music Director.
    music/, sfx/       GENERATED WAVs (audio/tools/*.py). Don't hand-edit. Loop points live in the .import files.
    tools/             Python audio generators and checks (.gdignore).
  ui/theme/            GENERATED swestory_theme.tres. Don't hand-edit.
  scenes/
    main.tscn          The game's root scene: one Control with scripts/ui/main.gd.
    smoke/             GENERATED art smoke scene. Not gameplay.
  scripts/
    core/              Autoloads (data.gd, game.gd) and the pure simulation (sim.gd, its models §10, event_engine.gd)
    ui/                Everything on screen, built in code (main, hub, modal_layer, office_view, ui_kit, debug/dev)
    bot/               Auto-play bot used by tools/run_bot.gd and --autoplay
  data/                Content JSON (§6). Hand-edited by designers and engineers.
    events/            One file per event family (bugs.json, meetings.json, …)
    strings/en.json    Player-facing UI strings
    tutorial/          The first-day tips (docs/TUTORIAL.md)
  tools/               Headless entry points: run_tests.gd, validate_events.gd, run_bot.gd, art build scripts
    tests/             Scene-based tests that need the real autoloads (save safety, touch, resize)
    dev/               Dev-only helpers (screenshot.gd, pixel_diff.gd, sharp_capture.gd, make_icon.gd)
  docs/                Reference images and screenshots (.gdignore). Not exported.
```

New top-level folders need a line here. Scratch output such as balance patches and bot dumps doesn't belong in `docs/`. Attach it to the task instead.

## 3. Scene and script structure

- **UI is built in code.** `scenes/main.tscn` is the only gameplay scene. `main.gd` builds the title, the avatar creator and the `Hub`. `Hub` builds the top bar, the stat strip, the `OfficeView`, the task card and the action tray, and owns a `ModalLayer`. Building UI in code is the project's convention: it diffs cleanly and has no editor-only wiring. Keep each screen or sheet in its own `class_name` script under `scripts/ui/`, and use `UIKit` helpers for labels, buttons and panels.
- **How the UI drives the simulation.** There are two entry points:
  - `sim.current_modal()` / `sim.resolve_modal(answer)`: one modal at a time (event cards, planning, reviews, the job board).
  - `sim.available_actions()` / `sim.act(id, params)`: the action tray.

  After either call, `Sim` runs `advance()` until it needs player input again, then emits `changed`. The UI never sets fields in `sim.st`.
- **Calls down, signals up.** A parent may call methods on its children. A child never reaches up through `get_parent()`. Explicit back-references passed at construction (`ModalLayer.hub`) are allowed. Keep them to one level.
- **The core never knows about the UI.** Files in `scripts/core/` (other than the two autoloads) must not `extends Node`, use `get_tree()`, `load()` a scene, or reference anything in `scripts/ui/`.
- **Generated files** (`art/resources/`, `ui/theme/`, `scenes/smoke/`) are changed only through their build scripts.
- Anything placed with explicit coordinates re-places itself on `get_viewport().size_changed` (rotation, fold and unfold, OIN-37). Prefer anchors and containers for new UI.

## 4. Autoloads

| Autoload | Script | Responsibility |
|---|---|---|
| `Data` | `scripts/core/data.gd` | Loads every file under `res://data/` at startup. `Data.b("dotted.path")` reads balance, `Data.s("dotted.path")` reads strings, `Data.money()` formats money. Read-only after load. `load_errors` collects problems. |
| `Game` | `scripts/core/game.gd` | Owns the running `Sim`, the save file (§7) and the player settings (`user://settings.json`). Re-emits `Sim` signals for the UI. Saves on `NOTIFICATION_APPLICATION_PAUSED`, `WM_CLOSE_REQUEST` and `EXIT_TREE` (engine shutdown: Android can skip the pause event, OIN-123). A test or tool that quits with a game running must set `saving_enabled = false`. Also owns the `PlayLog` for feedback reports (OIN-164): when the game was opened, in `user://play_log.json`, and this run's errors and warnings, caught with `OS.add_logger()`. Opens are recorded only when the main scene runs, not in test scenes. |
| `Screen` | `scripts/ui/screen_fit.gd` | Fits the root window to the screen (OIN-88): viewport size and whole-number or sharp fractional scale per window size, re-fitted on every resize. An autoload because it owns the root window's stretch, must be in place before the first frame of any scene (title, hub, tests and tools that load `main.tscn` directly), and has to survive `Main` rebuilding its children. Its `_process` only compares the window size, plus one rendering-server call per frame while a fractional fit is on. No game logic. |
| `Sound` | `scripts/ui/sound.gd` | Plays the music and the sound effects (OIN-115) from the mapping in `data/audio.json`, on two buses, `Music` and `SFX`, at the volumes in `Game.settings`. An autoload because `Main` frees its children between the title and the office, so nothing owned by `Main` or `Hub` could keep the music going, buttons on every screen need it, and it pauses the music while the app is in the background. The music is a list of pieces (OIN-179): each plays once, fades out over its last seconds, then a silence, then the next one. The pieces are imported as loops, so a `Timer` (paused with the app) ends each at its length. No game logic, nothing in `_process`, and `scripts/core/` never refers to it. UI code asks for effects through `UIKit.sound()` and `UIKit.action_sound()`, and `ModalLayer` tells it which card is open. At most two effects play at once and nothing is boosted above 0 dB, because that is what the mix has room for. |

Rules:
- Don't add an autoload without a note on the PR saying why a node owned by `Hub` or `Main` won't do.
- `Sim` takes `Data` as a constructor argument (`Sim.new(Data)`) rather than reading the global. Tools pass their own `data.gd` instance. Keep it that way, so the simulation stays testable without the scene tree.

## 5. Signals

The simulation is turn-based, so the prototype uses **one coarse change signal plus a full refresh**, not a bus of fine-grained signals.

| Emitter | Signal | Meaning |
|---|---|---|
| `Sim` | `changed` | State changed. The UI should redraw from `sim.st`. |
| `Sim` | `toast(text)` | Show a short toast. |
| `Sim` | `autosave_requested` | A pipeline autosave point (step 9, after reviews). `Game` writes the file. |
| `Sim` | `task_completed` | A task was finished. Emitted by `SprintModel` in the middle of an action, before `changed`, so listeners must not read or change `sim.st`. |
| `Game` | `sim_changed`, `toast(text)`, `game_started`, `task_completed` | Re-emitted for the UI, so screens don't hold on to a `Sim` that a load can replace. |
| `Hub` | `quit_to_title` | Back to the title screen. |
| `Hub` | `next_step_tapped` | The next-step strip opened something. For the tutorial. |
| `ModalLayer` | `sheet_changed` | A sheet opened or closed, which `Sim.changed` doesn't tell. For the tutorial. |
| `Sound` | `played(sound, file)` | A sound effect started. For tests, which can't listen. |
| `Sound` | `piece_started(file)` | A music piece started from its beginning. For tests and the recording tool. |

Rules:
- **Names are past tense or a noun phrase for a request** (`changed`, `game_started`, `autosave_requested`). No `on_` prefix.
- **Handlers are `_on_<emitter>_<signal>`** for new code.
- **Connect in code with callables.** No editor connections (there are no gameplay `.tscn` files to hold them anyway).
- A finer-grained signal (for example `level_promoted`, so a celebration plays) is fine when a redraw can't express it. Emit it from `Sim`, re-emit it from `Game`, and add it to this table. Don't add a global signal bus for the prototype.
- `Hub.refresh()` rebuilds the banners and the tray on every `sim_changed`. That's acceptable at turn-based rates. Don't connect anything to `sim_changed` that does expensive work, such as loading textures or rebuilding the office.
- `refresh()` also calls `Hub._layout_office()`, which passes the office band's height to `OfficeView.set_area()`. That call returns at once unless the floor row count, the lounge or the home shift changed (a resize). Only then does it refill the floor tiles and move the lounge props, which are built once in `_ready()` and shown or hidden (OIN-108).

## 6. Content data format

All content is **JSON** (UTF-8). It must be listed in every export preset's `include_filter` (`data/*` today), because exports leave out non-resource files by default. Files with a top-level `"_doc"` key use it for designer notes, and `Data` strips it on load.

| File | Holds | Read through |
|---|---|---|
| `data/balance.json` | Every tunable number, grouped by system (`time`, `stress`, `actions`, `levels`, `promotion`, `jobs`, `events`, …). Job levels are `balance.levels[]`. | `Data.b("stress.warning_at")` |
| `data/events/*.json` | `{"events": [...]}` (§6.1) | `Data.events[id]`, `Data.event_order` |
| `data/tasks.json` | Task title pools per type (`feature`, `bug`, `debt`, `design`, `chore`) | `Data.tasks` |
| `data/employers.json` | Employers by id: tier, tag weights, modifiers | `Data.employers` |
| `data/shop.json` | Desk items (with `effect`), books, the course, treats | `Data.shop` |
| `data/audio.json` | Which sound plays for each action and moment, priorities, limits, the music pieces, the silence between them and their fades, and the cards with a sound of their own | `Data.audio`, only by `Sound` |
| `data/cosmetics.json`, `data/strings/en.json` | Avatar options; UI strings | `Data.cosmetics`, `Data.s()` |
| `data/tutorial/first_day.json` | The first-day tips: when each shows, what it points at, what ends it. Guide: [docs/TUTORIAL.md](docs/TUTORIAL.md). `tools/tutorial_validator.gd` checks it in CI | `Data.tutorial`, by `TutorialProgress` and `Tutorial` |
| `data/feedback.json` | Send feedback: the form link (empty hides the button) and the report's size limits | `Data.feedback` |

**No magic numbers in `scripts/core/`.** If a designer would tune it, it goes in `balance.json`. Structural constants (skill IDs, block names, rating order) stay as `const`s in `Sim`.

### 6.1 Events
The designer guide to every key, condition and effect is [docs/EVENTS.md](docs/EVENTS.md).

The schema is defined by the key lists at the top of `scripts/core/event_engine.gd` (`EVENT_KEYS`, `CHOICE_KEYS`, `OUTCOME_KEYS`, `CONDITION_KEYS`, `EFFECT_KEYS`). `tools/validate_events.gd` enforces them in CI. The shape:
```json
{ "id": "EV_BUG_FRIDAY", "category": "bug", "tags": ["chaos"], "title": "…", "text": "…", "portrait": "marisol",
  "weight": 10, "weight_formula": null, "cooldown_days": 10, "limit": null, "scheduled": false,
  "conditions": { "weekday": 5, "block": "afternoon" },
  "choices": [
    { "text": "Fix it now", "uses_block": true, "check": { "skill": "dbg", "difficulty": 3 },
      "result": { "success": [ { "text": "…", "effects": { "rep": 5, "xp": { "dbg": 25 } } } ],
                  "fail":    [ { "text": "…", "effects": { "rep": 2 } } ] } },
    { "text": "Quietly log off", "uses_block": false,
      "outcomes": [ { "chance": 0.4, "text": "…", "effects": { "rep": -6 } },
                    { "chance": 0.6, "text": "…", "effects": { "stress": -3 } } ] } ] }
```
- Event IDs are `EV_<FAMILY>_<NAME>`, and **never renamed once shipped**, because saves store them (cooldowns, limits, `seen_events`, chains, queued modals).
- `weekday` is **1-based** (1 = Mon … 5 = Fri). Internally `Sim.weekday()` is 0-based. `block` is a name from `Sim.BLOCK_NAMES`.
- Unknown keys are validation errors. Outcome `chance`s in a branch must sum to 1.0. Text has length caps (`balance.text_caps`) and may only use glyphs Desk 9 has.
- Chains use the `chain` effect and are queued in `event_state.chains`. Use flags (`set_flags` / `flags_all` / `flags_none`) for longer story state.

### 6.2 Adding a new condition or effect key
1. Add it to the key list in `event_engine.gd`.
2. Implement it in `_cond()` or `apply_effects()`.
3. Teach the validator (`tools/event_validator.gd`) its value type. A key without one fails validation. Give every number in an effect a limit in `balance.json` `events.effect_limits`. A number without one fails too.
4. Add a `run_tests.gd` case, and a broken event in `tools/tests/fixtures/broken_events.json`.
5. Mention it in the PR.

An event that uses an unimplemented key fails validation. It never silently does nothing.

### 6.3 Duplicated values
If a number has to appear both in `balance.json` and in an event condition (today: `stress.warning_at` and `EV_WB_BURNOUT_WARNING.conditions.stress_gte`, `oncall.unlock_level` and `EV_ONCALL_SWAP.conditions.level_min`), the validator must check that the two agree. Prefer adding a way for a condition to reference a balance key, so the value is stored once (tech-debt list).

## 7. Save data

**Files:** `user://save.json`, with the previous save kept as `save.json.bak`. `Game.continue_game()` tries the main file, then the `.bak`. A failed load never installs an empty `Sim`, so a later autosave can't overwrite the player's file. Settings live separately in `user://settings.json`. **JSON only: never `ResourceSaver`/`ResourceLoader` or `str_to_var` on `user://`.** A `.tres` loaded from a writable location can run embedded scripts.

**How `Game.save_game()` writes (OIN-162).** It assumes any write can stop partway, because a full phone does exactly that:
1. If the new text is byte-identical to `save.json`, it writes nothing. Pause followed by shutdown used to save the same content twice and turn `.bak` into a copy of `save.json` (OIN-133). The check compares against the file, not a cached copy, so a deleted or replaced `save.json`, Continue and import still write.
2. It writes `save.json.tmp`, checks the result of `store_string()`, then reads the file back and compares bytes. If that fails, it deletes the tmp file and stops. Neither existing copy has been touched.
3. If `save.json` loads, it is renamed to `.bak`. A `save.json` that doesn't load (cut off by an older build, say) is never renamed: it gets replaced and the good `.bak` stays.
4. The tmp file is renamed to `save.json`. Each rename replaces its target in one step (POSIX `rename`), so a crash at any point leaves a good `save.json` or a good `.bak`. `Game._rename()` deletes the target first only on a platform that won't replace it.
5. If saving fails, the game keeps running and shows `strings.system.save_failed` once, until a save works again. It also waits until something is listening, so a save that fails before the hub exists is reported at the next try. Each later save retries, so saving resumes once space is free.

`save_settings()` uses the same checked write through `settings.json.tmp` (`Game.write_file()`). Godot has no `fsync`, so a power cut straight after a save can still lose data the OS hadn't flushed yet. An app crash can't. Tests: `tools/tests/save_safety_test.gd` (cases 6 to 8b use `Game.simulate_full_disk_at` to cut writes short). `tools/dev/full_disk_repro.sh` runs the same steps on a really full 2 MB disk image on a Mac.

**`user://tutorial.json` (OIN-180)** says which first-day tips the player has seen: `{"version", "status": "active|done|skipped", "done": {step id: day}, "window_day", "replay", "worked"}`. It is apart from the save because it must outlive it: a new career after finishing or skipping shows no tips. `Tutorial` writes it through `Game.write_file()`, the same checked write as the settings, when a career starts, when a tip ends, and on Skip and Replay. A missing, damaged or newer file means no tips and never an error, so an old career sees none. With `Game.saving_enabled` off (`--autoplay`, `--shots`, tests), nothing reads or writes it unless a test sets its own `Game.tutorial_path`.

**Android backup.** `user_data_backup/allow=true` in the Android preset sets `android:allowBackup="true"`, so Android Auto Backup copies the app's `files/` folder (`user://`): `save.json`, `save.json.bak`, `settings.json`, `tutorial.json`, `play_log.json` (when the game was opened, OIN-164) and Godot's `shader_cache/` (about 1.5 MB). The non-Gradle export can't add backup-rules XML to exclude the cache. Godot checks restored cache entries and recompiles any that don't match the device ("Failed to load cached shader, recompiling" in logcat), so restoring it is harmless. A restored save from a newer game version is refused by `load_save()` like any other newer save. When both files are newer, the title shows "Save could not be loaded" and neither file is touched. When only `save.json` is newer and the `.bak` loads, Continue loads the `.bak` and the next save replaces the newer `save.json` (follow-up: a version check in `continue_game()`). Test on the emulator with `bmgr` and the local transport, with no account (OIN-162 PR). The app must not be force-stopped before `bmgr backupnow`, or Android answers "Backup is not allowed".

**Shape:** the save *is* `Sim.st`, written verbatim by `Sim.to_save()`:
```json
{ "version": 2, "seed": "123", "rng_state": "9876543210123", "day": 42, "block": 1, "stage": "block_action",
  "modals": [ … ], "next_id": 57, "player": {…}, "stats": {…}, "skills": {…}, "inventory": {…},
  "employment": {…}, "job": {…}, "career": {…}, "sprint": {…}, "quarter_counters": {…}, "day_state": {…},
  "weekend": {…}, "flags": {…}, "modifiers": [], "meeting_mods": [], "event_state": {…},
  "job_market": {…}, "forced_blocks": [], "forced_rewards": [], "flaky_retry": {…} }
```
- **Numbers:** Godot's `JSON.parse` returns every number as a `float`. `Sim.normalize()` turns whole-number floats back into `int`s and snaps float noise, so save → load → save is byte-identical. `seed` and `rng_state` are 64-bit, so they're stored as **decimal strings**. Read any number from `st` through `int()`/`float()`, never as-is.
- **Versioning (rule for every save-shape change):** `Sim.SAVE_VERSION` is `5`. `load_save()` accepts any version from `1` to `SAVE_VERSION` and runs `Sim.migrate()`, which applies the steps `static func _migrate_<n>_to_<n+1>(d: Dictionary) -> Dictionary` in order. The result then goes through `normalize()`, so save → load → save stays byte-identical. It refuses versions newer than the game, and saves with no version or a garbage version, without touching any state. **Any change to the shape of `st`** (a new key that old code wouldn't write, a renamed key, a new modal type or modal field, a changed meaning) **bumps `SAVE_VERSION`**, adds the next step to `migrate()`, and gets a test in `run_tests.gd` built from a **real saved file of the old version**. Write that file with `tools/dev/make_save_fixture.gd` from a checkout of the old release (the script's header has the commands) and commit it under `tools/tests/fixtures/save_v<n>.json`. Don't use ad-hoc `st.x.get("new_key", default)` compatibility reads in game logic. They pile up and hide the real schema. Write the key in the migration and read it directly.
- **v1 → v2 (OIN-46):** OIN-27 (PR #7, v0.1.2) changed the shape without a bump, so v1 files exist in two shapes. `_migrate_1_to_2` fills in `weekend.settled`, `day_state.burnout_warned` and `day_state.snapshot.levelups`, plus the new fields on queued `standup`, `end_of_day` and `perf_review` modals. Fixtures: `save_v1.json` (v0.1.4) and `save_v1_pre_oin27.json` (v0.1.1, mid-weekend, before the week was settled). The `weekend_intro` modal type is kept only so a migrated pre-OIN-27 save can show its queued card.
- **v2 → v3 (OIN-178):** days away lower the sprint and quarter targets. `_migrate_2_to_3` adds these at zero, because leave taken before the update counts as zero:
  - `sprint.away_days`, `quarter_counters.away_days` and `day_state.away_counted`.
  - `quarter_counters.leave_days` (leave and sick days, for the check-in) and `quarter_counters.burnout_days` (first-burnout days, for the quarter target). These follow OIN-203: burnout isn't leave.
  - `away_days` on queued `sprint_review` cards, and `away_days` and `share` (1.0) in queued `perf_review` breakdowns.
  - `sprint.away_precut`: the days left of a burnout that an old save already took off this sprint's planned points all at once (the old rule). It is set only if that burnout began in the current sprint, minus today's day if the save was made with the away card open. `committed_target()` subtracts it from `away_days`, so the plan isn't cut twice. `sprint_target()` uses every day away.

  - Burnout (OIN-178 PR 2): `quarter_counters.extended_leave` is removed (the cap at Meets after extended leave is gone). `career.stress_warned` is added: true if the burnout warning's limit record is from the current quarter, so a warning already shown doesn't repeat until Stress drops below the line. Queued `info` cards get `tip_label` `""` (the usual "Tip"). The `ignored_warning` flag is removed: nothing reads it and it has no expiry.
  - Performance plan (OIN-178 PR 3): `job.low_streak` is the number of Needs Improvement ratings at the end of `rating_history`. If that is 2 or more with no plan running, the old plan was passed, so it is 0. `job.pip` becomes `{active, extensions}`: the old `goals` list is dropped, and a running plan carries on under the new goals with `extensions` 0. Code reads both keys directly.

  `save_v2.json` is a real v0.1.8 save, mid-sprint with an event card open (OIN-161). Its test checks that loading it changes nothing but the fields this step adds. OIN-178's burnout and performance plan PRs add their fields to this same step, because no build with v3 has shipped yet. **No build from `main` goes to testers until all the v3 PRs are merged**: a save from a build with only some of them would already say version 3 and never get the rest.
- **v3 → v4 (OIN-213):** light days after a burnout, the Welcome back card and Stress falling day by day while away. v3 shipped to `main`, so this is its own step. `_migrate_3_to_4` adds:
  - `employment.light_days_left` (0), `employment.light_kind` (`""`, or `burnout` / `extended`), `employment.return_card` (`""`, or the text key of the Welcome back card still to show; these keys are saved IDs, so don't rename them without a migration) and `employment.light_started_day` (-1, the day the last light days started, for `leave.light_cooldown_days`).
  - `sprint.light_days` and `quarter_counters.light_days` (0): light days taken. `sprint_target()` and `committed_target()` use `(10 - a_s - light_day_weight x l_s) / 10`, and `quarter_share()` uses `(30 - a_q - light_day_weight x l_q) / 30`. `l_q` stays 0 unless `leave.light_in_quarter` is true: light days lower only the sprint target (OIN-227).
  - `day_state.light_counted` (false): today was counted as a light day. If today then becomes a day away, `_count_away_today` gives the light day back.
  - Queued `away` cards get `stress: -1` (no Stress line).
  The light-day meeting change is a `meeting_mods` entry `{value, until_day: -1, source: "light"}`, removed on the first morning after the light days run out (before that week's meetings are placed), at a new burnout, or when the job ends or changes. A burnout running in a v3 save gets its light days and card when it ends, and its Stress falls from the next leave day on. `save_v3.json` is a real v3 save made on `main` after OIN-178, day 2 of a burnout with the away card open.
- **v4 → v5 (OIN-217):** `_migrate_4_to_5` adds `attended` to each `forced_rewards` entry: whether the player went to any of its help sessions. Older saves don't say, so they get `true`. Sessions still booked are paid even if the rest are missed, and a reward already stuck with no sessions left is paid the next morning (`ActionTray.settle_missed_sessions()`). `save_v4.json` is a real 0.2.0 save with both.
- `load_save()` only checks that the top-level keys exist. If a new top-level key becomes required, add it to that check **and** to the migration.
- IDs stored in saves (events, employers, shop items, skills) are never renamed. To remove one, ship a migration that drops it.

## 8. Naming and style

Follow the official GDScript style guide. On top of that:

| Thing | Convention | Example |
|---|---|---|
| Files and folders | `snake_case` | `modal_layer.gd`, `run_bot.gd` |
| `class_name` | `PascalCase`, for scripts used from other files | `Sim`, `EventEngine`, `ModalLayer`, `UIKit` |
| Functions and vars | `snake_case`. Private members start with `_` | `available_actions()`, `_day_start()` |
| Constants and enums | `CONSTANT_CASE` | `SAVE_VERSION`, `BLOCK_NAMES` |
| Signals | §5 | `changed`, `game_started` |
| Data IDs | events `EV_FAMILY_NAME`. Everything else `snake_case` | `EV_BUG_FRIDAY`, `standing_desk` |
| Balance keys | `snake_case`, grouped by system, read via `Data.b("group.key")` | `stress.warning_at` |

- **Static typing on new code:** typed vars (`:=` or `: Type`), parameters and return types. `st` is a `Dictionary` by design, so cast values as you read them (`int(st.day)`).
- Script member order: `class_name`, `extends`, `##` doc comment, signals, enums, constants, `@export`, vars, `@onready`, built-ins (`_init`, `_ready`, …), public methods, private methods.
- Every script starts with a `##` comment saying what it owns. Long scripts use `# ====` section banners, as `sim.gd` does.
- Tabs for indentation.
- Player-facing strings live in `data/` (events, `strings/en.json`). Code reads them with `Data.s()`, or `D.s()` in `scripts/core/`. `run_tests.gd` fails on most text written in a script, a key that isn't in `en.json`, and a `%d` or `%s` that doesn't match its value (OIN-168). Keep text within the Desk 9 glyph set (no `( ) & " # < > =`). The validator checks this for data files.
- Comments that cite the design reference the GDD section or the task (`GDD 3.10`, `OIN-27 5a`). Keep doing that.

## 9. Testing, performance, PRs

**Checks (all in CI, `.github/workflows/ci.yml`; run them locally before pushing):**
```
godot --headless --script res://tools/validate_events.gd                 # schema, chances, text caps, glyphs
godot --headless --script res://tools/tests/event_validator_test.gd      # each validator rule against a broken event
godot --headless --script res://tools/run_tests.gd                       # unit and integration checks, save round-trip
godot --headless --path . res://tools/tests/save_safety_test.tscn        # atomic save, .bak fallback, failed writes
godot --headless --path . res://tools/tests/<touch|resize|text_fit|next_step|tutorial>_test.tscn  # layout, touch and text fit on real UI
godot --path . res://tools/tests/sharp_present_test.tscn                 # sharp fractional scaling, read back from the GPU; needs a window (CI: Xvfb)
godot --headless --path . res://tools/tests/sound_test.tscn              # one sound per tap, priorities, music, volume, every sound file exists
godot --headless --script res://tools/run_bot.gd -- --seeds 10 --days 120 --roundtrip
```
A behaviour change needs a check in `run_tests.gd`. A UI layout or touch fix needs a scene test in `tools/tests/`. End a scene test that plays sound (any that opens the title or the office) with `QuietQuit.quit()`, which waits for the audio server to let go, so Godot's leak warnings at exit mean a real leak (OIN-126). A balance change needs a bot table in the PR (`--seeds 100 --days 360`).

**Performance budget (low-end phone):**
- No game logic in `_process`. `Sim` advances only on player input. The UI uses `_process` only for animation and the debug FPS overlay (which is debug-only).
- Redraw on `sim_changed`, never by polling.
- Don't `load()` textures or scenes inside `refresh()` paths. `OfficeView` builds once, then updates.
- Debug-only features (debug menu, `--autoplay`, `--shots`, FPS overlay) are gated on `OS.is_debug_build()`.
- Target 60 fps on the reference device, measured with the FPS overlay (README).

**PRs:**
- One feature per PR, on a `feat/…`, `fix/…` or `docs/…` branch. The title references the task.
- Fill in the PR template (`.github/pull_request_template.md`). It covers what changed, proof, existing flows checked, commands and results, and what wasn't tested.
- **Every PR has visual proof of testing in its description.** The PR template has a section for each part:
  1. The description itself contains a screen recording or screenshot showing that the change was tested and that the existing flow still works. A task link or text on its own doesn't count.
  2. It says what was run, on which commit (short SHA) and platform (editor, desktop, Android emulator or device, headless), the result, and which existing flows were checked. Anything not tested is stated plainly.
  3. The proof is in place before merge. If the code changes after the capture, re-test and refresh the proof and the commit SHA.
- What counts as proof depends on the kind of PR:
  - UI or gameplay: a capture of the changed screen or flow, plus the existing flow around it (for example a full day: plan, standup, events, end of day, Review).
  - Logic, data, balance or refactor: a capture of the real game running through the affected existing flow, plus the check results (a screenshot of the local run or the green CI run).
  - Docs-only or CI-only: a screenshot of the rendered page or of the passing check run.
- How to attach proof: commit small images to `docs/screenshots/` named `oin<task>_<what>.png`, or drag the image or video into the GitHub description box. Link committed images by commit SHA (`https://github.com/oandrz/SweStory/blob/<sha>/docs/screenshots/<file>?raw=1`), not by branch name, so the links still work after the branch is deleted. Keep each image under about 500 KB. Crop or downscale it, or use a short GIF or MP4 for recordings.
- The repo is public, so captures must not show secrets, tokens, signing keys, personal data, or private paths. Crop them out, or capture from a clean window.
- **Every PR is reviewed before merge, never by its author (OIN-154).** What the PR changes decides who reviews it. A PR that touches more than one reviewer's rows goes to the Software Architect.

  | Change | Reviewer |
  |---|---|
  | Code, tests, tools, CI and build settings, art, scenes, and anything not listed below | Software Architect |
  | Anything that could break saves, renamed or removed IDs, and new kinds of event rule (condition, effect or hook), even if the PR only touches data or docs | Software Architect |
  | Data (`data/`), documents, audio files and version bumps (version fields only) | CTO. Backup: the game engineer who didn't write it |

  - A PR that changes balance numbers needs a simulated run in its description, whoever reviews it (the bot table above).
  - The architect's own PRs are reviewed by the CTO. The CTO's own PRs follow the table: the architect reviews anything in the first two rows, and the backup engineer or the architect reviews the rest.
  - Style nits are labelled **nit** and never block a merge. GitHub won't let the shared account approve its own PRs, so the review is recorded as a comment that says who reviewed it and Approved or Request changes.
- **Review gate for proof:** the reviewer opens every capture and checks that it matches the diff and the latest commit. A review can't say Approved while the proof is missing, doesn't show the change, or is stale (the code changed after the capture). In any of those cases the review is Request changes, whatever the code looks like.
- Bump `config/version` and the export preset versions only in release PRs.

## 10. Ownership map (for parallel work)

| Area | Files | Notes |
|---|---|---|
| Simulation core: state, calendar, day pipeline, public API | `scripts/core/sim.gd` (928 lines) | `st`, `new_game`/save/load/migrate, calendar and stat helpers, the modal queue, `advance()` and the day stages (`_day_start` … `_day_end`), Desk Shop, debug hooks, and the one-line forwarders for every model's public API. No longer a single hotspot (OIN-53), but still shared: keep changes small. |
| Week cycle | `scripts/core/week_cycle.gd` (`WeekCycle`) | Week start, weekend start/end, the weekly settle and expenses. |
| Path | `scripts/core/path_model.gd` (`PathModel`), `scripts/core/career_path.gd` (`CareerPath`) | What shared rules ask the current way of playing (§11). `PathModel` does nothing; `CareerPath` calls the career models. Day, week and event hooks so far (OIN-253 PRs 3 and 4). |
| Work week | `scripts/core/work_week.gd` (`WorkWeek`) | Career. On-call weeks and night rolls, meeting placement and counts, the standup helpers (OIN-253). |
| Time off | `scripts/core/time_off.gd` (`TimeOff`) | Shared. Burnout, booked days away (`skip_days`), the burnout tip, the end of a leave and the recovery Stress steps (OIN-253). Counting a day away for the targets stays in `CareerModel`. |
| Sprints and tasks | `scripts/core/sprint_model.gd` (`SprintModel`) | Task progress and efficiency, bug rolls and debt, sprint start, planning cards and commit, Sprint Review and pay. |
| Career | `scripts/core/career_model.gd` (`CareerModel`) | Quarter end, performance review, promotion and committee, days away counted for the targets, light days and leave check-ins, performance plan, let-go and layoff, Fresh Start and New Game+, starting a job. |
| Next step | `scripts/core/next_step.gd` (`NextStep`) | Which promotion requirement or state the hub's next-step strip shows, its words and what a tap opens (OIN-177). Reads only, no RNG. The order is `next_step_priority` in `balance.json`. The requirements come from `CareerModel.promotion_requirements()`, never from the saved checklist rows. |
| Job market | `scripts/core/job_market.gd` (`JobMarket`) | Postings, interview odds and modifiers, the Job Board, interviews, offers, counter-offers and the employer switch. |
| Action tray | `scripts/core/action_tray.gd` (`ActionTray`) | Which day/evening/weekend actions are offered (`available_actions`) and what each does (`act`). |
| Events and content | `scripts/core/event_engine.gd`, `data/events/*.json`, `tools/validate_events.gd`, `tools/event_validator.gd` | Separable today. |
| First-day tutorial | `data/tutorial/first_day.json`, `scripts/core/tutorial_progress.gd` (`TutorialProgress`), `scripts/ui/tutorial.gd` (`Tutorial`), `scripts/ui/coach_bubble.gd` (`CoachBubble`), `tools/tutorial_validator.gd` | OIN-180. `TutorialProgress` only reads `Sim` and uses no RNG, so bots play the same game with or without tips. `Tutorial` is a node owned by `Hub`, not an autoload: it only matters while the hub exists, and the file carries its state between hubs. `Hub` and `ModalLayer` name what a tip can point at and say what the player did; they know nothing about the tips. |
| Balance and economy | `data/balance.json`, `data/shop.json`, `data/employers.json`, `scripts/bot/`, `tools/run_bot.gd` | Data-only changes rarely conflict. Edit only your section of `balance.json`. |
| Hub and sheets | `scripts/ui/hub.gd`, `scripts/ui/modal_layer.gd`, `scripts/ui/ui_kit.gd` | `modal_layer.gd` draws every sheet (775 lines). New sheets go in their own script. |
| Sound | `scripts/ui/sound.gd`, `data/audio.json`; the Music Director owns `audio/` | Changing or adding a sound is a data change. A new kind of moment needs a `UIKit.sound()` call. |
| Office world | `scripts/ui/office_view.gd`, `scripts/ui/cat_sprite.gd` | Separable today. |
| Send feedback | `scripts/core/feedback_report.gd` (`FeedbackReport`), `scripts/core/play_log.gd` (`PlayLog`), `scripts/ui/feedback_sheet.gd` (`FeedbackSheet`), `data/feedback.json` | OIN-164, below. |
| Build, export and CI | `export_presets.cfg`, `.github/workflows/`, README build section | Separable today. |
| Shared, change with care | `project.godot`, `scripts/core/game.gd`, `scripts/core/data.gd`, `ARCHITECTURE.md` | Small PRs, announced first. |

**Send feedback (OIN-164).** The Menu opens `FeedbackSheet` on top of the `ModalLayer`. The player writes a message, sees the whole report, and only then taps a button that copies it and opens the Google Form in the browser; they paste it and submit there. The game never posts anything and has no internet permission. Rules:
- The preview shows the exact string that is sent. `FeedbackSheet.send_to_form()` is the only place a report leaves the game; change it to change the destination.
- `FeedbackReport` is pure. It puts the message and version first, then the log, then the save between `----- SAVE START -----` and `----- SAVE END -----`. The sent save has `player.name` set to `Player`, and nothing else changes: it is the only place the name is stored (a `run_tests` check fails if a second place appears), and every other string is an id or enum that a name like `Block` would corrupt. It still loads: the debug menu's Import save accepts a whole pasted report. The real save is never touched.
- The log is short and capped (`data/feedback.json`): up to 60 opens, then errors and recent `Sim.log_lines` steps under 2,000 letters. The typed name (as a whole word; `_` counts as part of a word, so ids stay whole), user-data, home and install paths, other home-folder paths and email addresses are scrubbed, before lines are cut. Godot's own file logging stays off on mobile, because it would hold full paths and grow.
- The report and the message box use `FeedbackSheet.readable_font()`, because Desk 9 has no quotes or braces. It asks for a system monospace font and falls back to Godot's built-in font, which is what Android shows (no listed monospace font is found there). Screen text still comes from `strings.feedback`.

**How the simulation is split** (OIN-53, a move-only refactor checked by `run_tests.gd`, the event validator and a byte-identical bot `--roundtrip` diff). The models are `RefCounted` helpers that extend `SimModel` (`scripts/core/sim_model.gd`). They hold no state of their own: they read and write the same `st` through a weak back-reference to `Sim` (getters for `st`, `D`, `rng` and `events`), the pattern `EventEngine` uses (QA OIN-24 B9). Rules for working in them:
- **Callers only talk to `Sim`.** UI, bot and tools code calls `Sim` methods, and `Sim` forwards to the model. A new public rule method goes in its model **plus** a one-line forwarder in the forwarder section of `sim.gd`. The save format never depends on which model owns the code.
- **Inside a model**, call another area through `sim` (`sim.employed()`, `sim.add_rep()`, a forwarder such as `sim.on_call()`), or `sim.<model>._private()` when there's no forwarder.
- **RNG order is behaviour.** Moving code between models is free; reordering `rng` calls is a balance change, and the bot diff will show it.
- **Two engineers in parallel:** each owns a model file. `sim.gd` changes only when you add a forwarder or touch the day pipeline itself, so announce those.
- **Planned next:** §11 separates career rules from shared ones. Until it is built, avoid adding new `employed()` checks to shared code.

## 11. Planned: separate the career from the shared rules (OIN-252)

> **Not built yet.** No class, function or test in this section exists on `main`, except where it says "today". It is built after the 0.2.1 test build and the OIN-186 stories. The last PR below rewrites this section as a description of the code.

**Why.** Shared code often asks "is the player employed?", and today "no" always means "between jobs". A second way to play, such as running a company, would also answer "no". It would then get unemployment weeks, job postings and Fresh Start. After this split, shared code asks the current **path** what it needs, and the career is the only path.

**Tried out.** All 22 functions below were built in a throwaway copy of `main` at e946b89, without the file moves in PR 2. All 16,274 `run_tests` checks passed. `run_bot` printed the same output for 550 careers in all five styles. A second bot run played 90 careers of up to 360 days, 60 of them set to lose the job, and **the save was identical after each of 290,388 steps**. That included 32 Fresh Starts.

### 11.1 The boundary

| Shared | Career |
|---|---|
| Calendar: days, turns, evenings, weekends, and the 10-day and 30-day counts | Sprints, tasks, planning and the Sprint Review |
| Energy, Stress, burnout, days away | Light days after a burnout, leave check-ins |
| Money, and when weekly expenses are paid | Salary, how large weekly expenses are, overdraft weeks |
| Skills, XP, Clout, Desk Shop | Level, Reputation, Tech Debt, promotion, performance review and plan |
| Events: choosing, showing, limits, flags, chains | Employer, meetings, on-call, standup |
| Saves, cards, toasts | Job Board, interviews, offers, layoffs, the next-step strip |

Today there are 70 `employed()` calls in 12 files under `scripts/`, plus 4 in `tools/run_bot.gd`, which only plays the career. Each call is one of three kinds:

| File | Shared rule that should ask the path (24) | Really about being between jobs (13) | Career rule (33) |
|---|---|---|---|
| `sim.gd` (15) | `_day_start` 2, `_quarter_start` 1, `_block_start` 2, `_end_of_block_checks` 1, `_day_end` 2, `_eod_notable` 1 | | the six `debug_*` hooks |
| `week_cycle.gd` (5) | `_week_start` 1 | `_weekend_end` 1, `_settle_week` 1 (overdraft) | `_oncall_for_week` 1, `on_call` 1 |
| `event_engine.gd` (13) | `on_block_start` 1, `_random_roll` 1, `pick_random` 1 (tag weights), `_due_today` 1, `_cond` 6, `_hook_condition` 1 | `pick_random` 1 (only `home` events) | `_add_task` 1 |
| `career_model.gd` (7) | `burnout_tip` 2 | | `_quarter_end`, `_count_away_today`, `_start_light_days`, `on_performance_plan`, `pip_banner` |
| `job_market.gd` (6) | | `_hopper_penalty_applies` 1, `_refresh_postings` 1 | `add_recruiter_posting`, `can_counter_offer`, `accept_switch`, `_do_switch` |
| `next_step.gd` (4) | | `_state` 2 | `next_promotion_step` 2 |
| `sprint_model.gd` (1) | | | `add_committed_task` |
| `office_view.gd` (1) | `update_state` 1 (office or home) | | |
| `hub.gd` (7) | | `refresh` 1, `_refresh_task_card` 1 | `_refresh_task_card` 3, `_refresh_tray` 1, `more_actions` 1 |
| `modal_layer.gd` (3) | | `_profile` 1 | `_offer`, `_tasks_sheet` |
| `debug_menu.gd` (4) | | | all 4 |
| `balanced_bot.gd` (4) | | `job_board_answer`, `offer_decision`, `choose_action` | `_shop` |

**Career rules in shared code that a search for `employed()` misses.** They move too:
- `_day_start`: the job switch, and the end of light days.
- `_day_end`: the on-call roll, the quarter end and offer expiry.
- `_weekend_start` and `_settle_week`: the on-call week.
- `weekly_expenses()`: reads the salary.
- `ActionTray`: picks its list from the turn kind `"unemployed"`.

One goes the other way. `CareerModel._quarter_end()` resets `quarter_counters` and the quarter's treats, which are shared. A path that never ran it would never reset its burnout count.

**The rule afterwards:** `employed()` keeps its name and meaning ("has a job right now"), but only career code may call it. Career code runs only on the career path, so there `not employed()` really does mean between jobs.

### 11.2 How a path plugs in

Two new files in `scripts/core/`. `PathModel` (`path_model.gd`) extends `SimModel` and holds the 22 functions below, with defaults that do nothing. `CareerPath` (`career_path.gd`) extends it, and mostly calls `CareerModel`, `SprintModel`, `WorkWeek` and `JobMarket`. It decides what is due with the calendar helpers (`weekday()`, `sprint_day()`, `quarter_day()`), so there is one hook per stage and none per sprint or quarter.

```gdscript
# Day stages: things the path does
func start_day() -> void                  # job switch, light days end, week start, sprint start, new postings
func start_work() -> void                 # days at employer, light day, Welcome back card, standup
func end_day() -> void                    # on-call roll, Reputation drift, Sprint Review, quarter end, offer expiry
func start_weekend() -> void              # on-call roll
func settle_week() -> String              # quiet on-call week, overdraft weeks; returns the card's note
func day_away(kind: String) -> void       # count the day away for the targets
func back_from_leave(kind: String) -> void  # start the light days

# Questions: things shared rules ask
func turn_kind(booked: String) -> String  # "work", "meeting", "interview", "unemployed", or `booked` (a help session)
func actions(stage: String) -> Array      # action ids for the tray. The day and weekend lists need at least one
                                          # action that is always enabled, or the player is stuck. Evenings: §11.8
func weekly_expenses() -> float
func needs_fresh_start() -> bool
func burnout_tip() -> String              # "" = use the shared tips
func burnout_warning() -> String          # event id, "" = no warning
func is_big_day() -> bool                 # show the full End of Day sheet
func planned_events() -> Array            # ids to try on the day's first turn
func rolls_events_today() -> bool         # false in the first days of a job
func allows_event(e: Dictionary) -> bool  # may this event be picked at random
func event_tag_weights() -> Dictionary
func event_condition(key: String, value) -> bool  # §11.4
func works_from_home() -> bool            # which scene the office view shows
func calendar_note() -> String            # replaces the date on the hub, "" = show the date
func next_step() -> Dictionary            # the next-step strip
```

| Shared code | Calls, in order |
|---|---|
| `_day_start()` | Clear yesterday, expire timed things, `WeekCycle._week_start()` on Mondays (only its three shared resets) → **`start_day()`** → morning Energy, snapshot, missed help sessions → on a day away: Stress step, away card, **`day_away()`**; otherwise **`start_work()`** |
| `_block_start()` | Find a booked help session → **`turn_kind()`** → `EventEngine.on_block_start()` (**`planned_events()`**, **`rolls_events_today()`**, **`allows_event()`**, **`event_tag_weights()`**, **`event_condition()`**) |
| `_end_of_block_checks()` | Burnout (**`burnout_tip()`**, **`day_away()`**), or **`burnout_warning()`** |
| `_day_end()` | End of Day card (**`is_big_day()`**) → **`end_day()`** → on day 30, the shared counter reset → **`needs_fresh_start()`** → days away count down (**`back_from_leave()`**) → autosave |
| Weekend | **`start_weekend()`** → **`weekly_expenses()`** and item Stress → **`settle_week()`** → Weekend card; after the last turn, **`needs_fresh_start()`** |

- **Callers still only talk to `Sim`.** `sim.path` is for `scripts/core/`. The screens get one-line forwarders: `sim.at_home()` (weekend, day away or `works_from_home()`), `sim.calendar_note()`, and today's `sim.next_promotion_step()`.
- **A path holds no state**, like every model. `Sim._pick_path()` chooses it in `_init_state()` and `load_save()`. Until there is a second path, it always returns `CareerPath`.
- **Keep two weekend hooks.** An old mid-weekend save settles the week in `_weekend_end()`, and must not roll on-call again.
- **Three things change order, with no effect on play:**
  - The on-call roll comes after the End of Day card is queued. Its card still goes in front.
  - An offer expires before the Fresh Start check instead of after.
  - `_day_end()` also checks overdraft weeks. They change only at the weekend, which has already checked them.

### 11.3 Saves: no change now

**`SAVE_VERSION` stays as it is, and no PR here adds, renames or removes a saved key.** Every save made before a second path exists is a career save, so nothing is lost by waiting. The PR that adds the second path adds one key for the path and a migration step that sets it to `"career"` in every older save. `_pick_path()` then reads that key. Doing it now would add a migration and a fixture for a value that can only be `"career"`.

Saved names stay even where they no longer fit. `employment.skip_days_left` and `career.stress_warned` are shared rules with career names, and a tidier name isn't worth a migration.

### 11.4 Events on a path with no employer

- **The path chooses first.** `allows_event()` filters the random pool, and `planned_events()` lists the planned cards. The default allows none, so no career event can appear at random on another path.
- **The engine answers only the 11 shared conditions:** `weekday`, `weekday_in`, `block`, `quarter_day`, `stress_gte`, `energy_lt`, `clout_gte`, `skill_gte`, `flags_all`, `flags_none` and `days_since_flag_gte`.
- **The other 20 go to `event_condition()`**, and only `CareerPath` knows them. On any other path **they are false, whatever value they ask for**: `tier`, `days_at_employer_gte`, and also `on_call: false` and `level_max: 4`. A missing job must never make an event eligible. In an if/else, the `else` outcome is used.
- **Between jobs, nothing changes.** `CareerPath` keeps today's answers: `tier` and `days_at_employer_gte` are false, `level_min` and `rep_gte` read the last job, and `on_call: false` is true.
- **Chained cards skip the pool filter.** Of today's 39 chained events (counted at `f1f42f9`), 36 have a career condition and would drop themselves. `EV_LRN_EARLY_EXPERT`, `EV_ONCALL_POSTMORTEM` and `EV_STY_ODE_PHOTO` have none and would show up on the new path. The PR that adds a second path must clear `event_state.chains` when the player changes path.
- **Effects stay in the engine.** An effect only runs from a card that was shown. The first path with its own effects adds the hook for them.
- The validator and the key lists don't change. For a new condition, §6.2 step 2 becomes: put a shared one in `_cond()`, a career one in `CareerPath.event_condition()`.

### 11.5 Order of work

Five PRs, one engineer, in this order, because most of them touch `sim.gd`. Event and balance PRs can continue alongside. Each PR leaves career play identical and includes the proof in §11.6. Tests may change which object they call, never what they expect.

| PR | What | Files |
|---|---|---|
| 1. Proof tool | `run_bot` gets `--hash` (per seed, one hash covering the save after every step) and `--force-let-go DAY`, and exits 1 on an option it doesn't know. Today it ignores one, so a mistyped option looks like a pass. Ordinary bot runs rarely lose a job: 3 of 550 careers ended unemployed. | `tools/run_bot.gd` |
| 2. Moves only | No logic edits. On-call, meetings and the standup helpers go to `work_week.gd` (`WorkWeek`, career). Burnout and days away go to `time_off.gd` (`TimeOff`, shared). `EventEngine._add_task()` goes to `SprintModel`. | new `work_week.gd`, `time_off.gd`; `sim.gd`, `week_cycle.gd`, `career_model.gd`, `sprint_model.gd`, `event_engine.gd`; callers in `tools/` |
| 3. Day, week and money | `PathModel` and `CareerPath` with every function except the event, tray and screen ones. Shared counter reset moves to `Sim`. | new `path_model.gd`, `career_path.gd`; `sim.gd`, `week_cycle.gd`, `time_off.gd`, `career_model.gd` |
| 4. Events | §11.4. | `event_engine.gd`, both path files, `docs/EVENTS.md` (line references) |
| 5. Tray, screens and guards | `actions()`, `works_from_home()`, `calendar_note()`, `next_step()`, and the two tests below. §2, §6.2, §10 and this section describe the result. | `action_tray.gd`, `sim.gd`, both path files, `hub.gd`, `office_view.gd`, `run_tests.gd`, `ARCHITECTURE.md`, `README.md` |

The two tests in PR 5 keep the split in place:
1. **No new checks.** `run_tests` fails if `employed()` appears in `sim.gd` (outside its definition and the `debug_*` hooks), `week_cycle.gd`, `time_off.gd`, `event_engine.gd`, `action_tray.gd` or `office_view.gd`, or if anything outside `scripts/core/` uses `sim.path`.
2. **An empty path works.** A plain `PathModel` plays 130 days from the middle of a career without getting stuck, and `st.job`, `st.career`, `st.sprint` and `st.job_market` don't change. This passed in the throwaway copy.

### 11.6 Proof that career play is unchanged

Run from the PR's checkout. `BEFORE` is a second checkout of the commit the branch started from.

```bash
BEFORE=../swestory-before
git worktree add --detach "$BEFORE" "$(git merge-base origin/main HEAD)"

bots() {  # $1 = checkout, $2 = output file
  ( cd "$1" && godot --headless --editor --quit >/dev/null 2>&1
    for s in balanced steady grinder lazy random; do
      godot --headless --script res://tools/run_bot.gd -- --style $s --seeds 100 --days 360 --roundtrip --ratings --verbose "${HASH[@]}"
      godot --headless --script res://tools/run_bot.gd -- --style $s --seeds 20 --days 360 --roundtrip --verbose "${HASH[@]}" "${LOSE[@]}"
    done
    godot --headless --script res://tools/run_bot.gd -- --seeds 50 --days 360 --roundtrip --treats --force-pip 40 --force-burnout 70,80 --verbose "${HASH[@]}"
  ) > "$2" 2>&1
}
HASH=(--hash); LOSE=(--force-let-go 45)   # arrays, because zsh passes an unquoted "$LOSE" as one argument
bots "$BEFORE" /tmp/before.txt; bots . /tmp/after.txt
cmp /tmp/before.txt /tmp/after.txt && echo SAME
grep -c '^failures: 0$' /tmp/after.txt              # 11: every run finished
grep -c '^careers let go 20/20;' /tmp/after.txt     # 5: every career in the five LOSE runs lost the job

godot --headless --script res://tools/run_tests.gd
godot --headless --script res://tools/validate_events.gd
godot --headless --script res://tools/tests/event_validator_test.gd
```

- `cmp` must print nothing, then `SAME`, and the two counts must be 11 and 5. CI must be green, including the scene tests.
- **PR 1 adds the two options, so `BEFORE` doesn't have them.** Compare with `HASH=(); LOSE=()`, where the second count is 0. Then set both as above and run `bots . /tmp/after.txt` again: the counts must be 11 and 5.
- **The hash also proves the random order.** The save holds `rng_state`, so one extra, missing or reordered draw changes every hash after it. Swapping two calls in the throwaway copy changed the hash of every seed.
- The order that matters: in `start_day()`, job switch, on-call week, meetings, sprint cards, postings; in `end_day()`, on-call roll, review, promotion, layoff.
- PR 5 also needs captures of the hub at work, between jobs and at the weekend, before and after.

### 11.7 What we leave alone

- **`career_model.gd`, `job_market.gd`, `next_step.gd` and `sprint_model.gd` keep their own `employed()` checks.** They are career code, where the question has one meaning.
- **Career screens:** the task card, the day tray layout, the Tasks sheet, the offer card and Profile. A second path brings its own, chosen in one place in `hub.gd`. Hiding career widgets behind more questions would grow the interface for no gain.
- **The bot and the debug menu.** They play and test the career. A second path gets its own bot.
- **The `st.job.is_empty()` guards** (10). Losing a job keeps the job record, so they never trigger during play.
- **End of Day and the event card** still list Reputation and Tech Debt. Lines with no change are already hidden.
- **Save keys, event ids, effect code and balance numbers.**

### 11.8 Questions about the company path

None of these block the work. The defaults hold until the design says otherwise.

| Question | Default |
|---|---|
| Is the job record kept while the player runs a company? | Yes, kept and paused, as after a layoff. Progress at the level isn't lost. |
| Does `employment.status` get a new value? | No. The path is its own key. Status says `"unemployed"`, so a check we missed finds no job. |
| What happens to waiting career things when the path changes? | Cleared in one function: chains, booked help sessions, interviews, the offer, the pending switch, meeting changes, light days, booked days away (`skip_days_left`). |
| Do burnout, days away and the weekend work the same? | Yes, they are shared. The path supplies its own warning and tip. |
| Does it use the 10-day and 30-day periods? | Yes. Shared counters still reset every 30 days. |
| Is there an evening turn? | **No** (CPO, OIN-263). A founder's day is three work blocks, then the End of Day card. The PR that adds the path lets an empty `actions("evening")` go straight to the day end, with no new hook. The career never returns an empty list, so nothing changes for it. Until that PR, the evening list needs an always-enabled action too. |
| Can Fresh Start happen during a company? | No. The company ends first, and the player returns to the career. |

Two notes for whoever builds the company path:
- **Stress still falls by 4 at the end of each founding day.** In the career, that recovery comes from the evening turn, which a founder doesn't have.
- **The path key also takes the value `notice`**, for the days between handing in notice and the company starting. The player still has the job then, so `_pick_path()` returns `CareerPath` for it.
