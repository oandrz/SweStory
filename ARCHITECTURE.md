# SWEStory architecture and conventions

Owner: Software Architect (OIN-18). Status: **v1**, written before the career prototype (OIN-3) lands. It describes what is in `main` today and sets the rules for new gameplay code. Where this doc and the code disagree, raise it on the PR. Fix the code or update this doc, but don't leave the two out of step.

Target: Godot **4.7.x**, GDScript only, Mobile renderer, portrait 270×480 viewport with integer scaling, low-end Android and iOS phones. The art and display rules in `README.md` (pixel snapping, Nearest filter, `centered=false` sprites) still apply. This doc doesn't repeat them.

---

## 1. Principles

1. **Simulation is separate from presentation.** Game rules (time, stats, work, events, levels) run in plain scripts that don't touch nodes, so they can be tested headless. Scenes only show state and forward input.
2. **Content is data.** Events, job levels and balance numbers live in `data/*.json`. Adding an event must never require a code change.
3. **One owner per piece of state.** Each stat, flag or counter is written by one system. Everything else reads it or listens to a signal.
4. **Small files, clear owners.** Each feature has its own folder, so two engineers rarely edit the same file (see §10).
5. **Cheap on phones.** No per-frame polling for UI, no allocations in `_process`, no work while the game is paused or in the background.

## 2. Folder layout

Folders marked `*` exist today. The others are created when they're first needed. Don't create empty folders ahead of time.

```
res://
  * art/               Art pack (source PNGs, fonts, manifest). Owned by the Pixel Art Director.
    * resources/       GENERATED TileSet + SpriteFrames (tools/build_art_resources.gd). Don't hand-edit.
    * tools/           Python art generators (.gdignore).
  * ui/
    * theme/           GENERATED swestory_theme.tres. Don't hand-edit.
    hud/               Always-on HUD: hud.tscn/.gd and its widgets
    screens/           Full-screen or modal UI, one folder each: screens/event_dialog/, screens/career/, …
    widgets/           Reusable controls (stat_bar.tscn, money_label.tscn, …)
  * scenes/
    * smoke/           GENERATED art smoke scene. Not gameplay, never the shipping main scene.
    main/              main.tscn: the root scene. It composes world + HUD + screen stack.
    office/            Office world: office.tscn, desk stations, workers, props
  core/                Autoload scripts (§4) and shared non-node classes
  systems/             Pure simulation: time, stats, work, events, career. RefCounted or Resource, no nodes.
  data/                Content JSON (§6). Hand-edited by designers and engineers.
    events/            One file per event family, e.g. events/office_social.json
  tests/               Headless test runner and test_*.gd files (§9)
  * tools/             Build scripts (art resources, smoke scene) and content tools (validate_content.gd)
    * dev/             Dev-only helpers (screenshot.gd, pixel_diff.gd)
  * docs/              Reference images and screenshots (.gdignore)
```

When OIN-3 has a real gameplay scene, `run/main_scene` should change from `scenes/smoke/mock_office.tscn` to `scenes/main/main.tscn`.

## 3. Scene and script structure

- **One scene, one script, same name, same folder:** `ui/hud/hud.tscn` + `ui/hud/hud.gd`. The script is attached to the scene's root node.
- **Scene tree of `main.tscn`:**
  ```
  Main (Node)                 main.gd: boot order, owns nothing else
    World (Node2D)            office.tscn instance (y-sorted objects as in the smoke scene)
    UI (CanvasLayer)
      HUD                     ui/hud/hud.tscn
      Screens (Control)       screen stack: event dialog, career, settings
  ```
- **Calls down, signals up.** A parent may call methods on its children. A child never reaches up with `get_parent()` or `../` paths. It emits a signal, and the parent (or the bus, §5) handles it.
- **No hard-coded node paths across scenes.** Use `%UniqueName` inside a scene and `@export` node references between scenes.
- **Systems don't know about nodes.** A file in `systems/` must not `extends Node`, use `get_tree()`, `load()` a scene, or reference `ui/`. If a system needs a time source or randomness, pass one in (see `Clock` and `Rng` in §4).
- **Generated files** (`art/resources/`, `ui/theme/`, `scenes/smoke/`) are changed only through their build scripts. A PR that edits them by hand will get "request changes".
- Prefer composing small scenes (a `desk_station.tscn` instanced N times) over one big hand-built scene. Small scenes also merge much more cleanly in git.

## 4. Autoloads

Keep autoloads **few and thin**: they hold shared state and services. Game rules belong in `systems/`. Proposed set (scripts in `core/`, registered in `project.godot` in this order):

| Autoload | Script | Responsibility |
|---|---|---|
| `Events` | `core/events_bus.gd` | Signal bus only (§5). No state, no methods besides signals. |
| `Content` | `core/content.gd` | Loads and validates `data/*.json` once at startup, then exposes read-only lookups (`Content.event(id)`, `Content.level(id)`, `Content.balance`). |
| `Game` | `core/game.gd` | Owns the one `GameState` instance (`systems/game_state.gd`) and the `systems/*` objects. Runs the clock tick. The only place the simulation is mutated from UI input. |
| `Save` | `core/save_service.gd` | Serialises `GameState` to and from `user://` (§7). Autosaves on `Events.day_ended` and on `NOTIFICATION_APPLICATION_PAUSED` / `WM_CLOSE_REQUEST`. |

Rules:
- Don't add a new autoload without a note on the PR saying why a scene-owned node won't do.
- Autoloads don't reference each other in `_init`. Startup order is handled in `_ready` or by `main.gd`.
- `Settings` (volume, language) can join the list later as its own small autoload, saved separately from game progress.

## 5. Signals

- **Names are past tense, snake_case, and describe what happened:** `day_ended`, `stat_changed`, `event_resolved`, `level_promoted`. No `on_` prefix in signal names.
- **Handlers are `_on_<emitter>_<signal>`:** `_on_events_day_ended`, `_on_choice_button_pressed`.
- **Typed parameters:** `signal stat_changed(stat_id: StringName, old_value: int, new_value: int)`.
- **Connect in code with callables,** `Events.day_ended.connect(_on_events_day_ended)`, not with editor connections. Editor connections are invisible in a diff review. Exception: a scene's internal button connections, if they stay inside that scene.
- **Local vs global.** A signal that only matters inside one scene is declared on that scene's script. A signal that crosses features (simulation → HUD, event → career) goes on the `Events` bus. The bus starts with:
  ```
  time_ticked(minute_of_day: int)    day_started(day: int)       day_ended(day: int)
  stat_changed(stat_id, old, new)    money_changed(old, new)
  work_progressed(task_id, progress) task_completed(task_id)
  event_triggered(event_id)          event_resolved(event_id, choice_id)
  level_promoted(old_level_id, new_level_id)
  game_loaded()                      game_saved()
  ```
  Add a signal to the bus only if two or more features need it.
- Only the system that owns a piece of state emits its change signal (§1.3). UI never emits `stat_changed`.
- Disconnect isn't needed for children freed with their parent. Do disconnect from `Events` in `_exit_tree` for nodes that are freed while the bus lives on (screens, dialogs).

## 6. Content data format

All content is **JSON** (UTF-8, 2-space indent, sorted keys not required). JSON matches the existing `art/manifest.json`, diffs well, and can be edited without the Godot editor. Every file has a top-level `"schema"` integer so the loader can reject files it doesn't understand.

IDs are `snake_case` strings, unique within their type, and **never renamed once shipped**, because saves refer to them. Stat IDs are a fixed set defined in `balance.json` (prototype: `energy`, `skill`, `social`, `reputation`, plus `money`). Player-facing text goes in `"text"` fields, so localisation can later replace them with `tr()` keys.

### 6.1 Events: `data/events/*.json`
```json
{
  "schema": 1,
  "events": [
    {
      "id": "coffee_machine_chat",
      "title": "Coffee break",
      "text": "A coworker is complaining about the build again.",
      "weight": 10,
      "cooldown_days": 3,
      "once": false,
      "when": {
        "time": ["morning", "afternoon"],
        "min_day": 2,
        "levels": ["junior", "mid"],
        "stats": { "energy": { "min": 20 } },
        "flags_all": [],
        "flags_none": ["met_cto"]
      },
      "choices": [
        {
          "id": "listen",
          "text": "Listen and nod",
          "effects": { "stats": { "social": 5, "energy": -5 }, "set_flags": [], "clear_flags": [] }
        },
        {
          "id": "fix_it",
          "text": "Offer to fix the build",
          "requires": { "stats": { "skill": { "min": 30 } } },
          "effects": { "stats": { "reputation": 8, "energy": -15 }, "set_flags": ["fixed_build_once"] }
        }
      ]
    }
  ]
}
```
- `when` keys are all optional and combined with AND. Unknown keys are a **validation error**, not ignored, so typos fail loudly.
- An event needs 1–3 choices, so the dialog fits a portrait screen. A choice with no `requires` is always available, and each event must have at least one.
- Effects are deltas. The system clamps stats to the ranges in `balance.json`.
- Event chains use flags (`set_flags` + `flags_all`), not direct "next event" links. That keeps every event independently testable.

### 6.2 Job levels: `data/levels.json`
```json
{
  "schema": 1,
  "levels": [
    { "id": "intern", "title": "Intern", "salary_per_day": 40,
      "promote_to": "junior", "requires": { "stats": { "skill": { "min": 20 }, "reputation": { "min": 10 } }, "min_days_at_level": 5 } },
    { "id": "junior", "title": "Junior Engineer", "salary_per_day": 80, "promote_to": null, "requires": {} }
  ]
}
```
The list order is the career order. `promote_to: null` marks the last level.

### 6.3 Balance: `data/balance.json`
A single flat file for every tunable number: day length, tick rate, stat ranges and starting values, energy cost per work tick, work progress per tick, event chance per tick, and so on. **No magic numbers in `systems/`.** If a number is something a designer would want to tune, it belongs here. Group keys by system:
```json
{ "schema": 1,
  "time":  { "day_start_minute": 540, "day_end_minute": 1080, "minutes_per_tick": 10, "seconds_per_tick": 1.0 },
  "stats": { "energy": { "min": 0, "max": 100, "start": 100 }, "skill": { "min": 0, "max": 100, "start": 5 } },
  "work":  { "energy_per_tick": 2, "progress_per_tick": 5 },
  "events":{ "chance_per_tick": 0.08 } }
```

### 6.4 Loading and validation
- `Content` loads every file at startup and validates it. It checks types, required keys, unknown keys, ID uniqueness, and cross-references: level IDs in `when.levels`, stat IDs, and `promote_to`. Validation errors are fatal in debug builds (`push_error` + `assert`). In release builds the bad entry is skipped.
- `tools/validate_content.gd` runs the same validation headless (`godot --headless --script res://tools/validate_content.gd`) and exits non-zero on errors. Run it before you push any change to `data/`.
- Loaded content is read-only. Systems copy what they need. Nothing writes back into `Content`.
- **Exports:** `.json` files aren't Godot resources, so exports leave them out by default. Every export preset must list `data/*.json, data/events/*.json` in `include_filter` (Export → Resources → "Filters to export non-resource files"). Enumerate `data/events/` with `DirAccess.get_files_at()`, and verify on an exported build that events actually load.

## 7. Save data

**Location:** `user://save/slot_0.json`. JSON written through `FileAccess` with `JSON.stringify`. **Never use `ResourceSaver`/`ResourceLoader` or `str_to_var` on `user://` saves.** Loading a `.tres` from a writable location can run embedded scripts, and JSON keeps the schema explicit.

**Envelope:**
```json
{
  "save_version": 1,
  "game_version": "0.1.0",
  "saved_at_unix": 1767225600,
  "state": {
    "day": 3,
    "minute_of_day": 600,
    "money": 120,
    "stats": { "energy": 80, "skill": 12, "social": 30, "reputation": 5 },
    "level_id": "intern",
    "days_at_level": 2,
    "flags": ["fixed_build_once"],
    "event_cooldowns": { "coffee_machine_chat": 5 },
    "events_seen": ["coffee_machine_chat"],
    "current_task": { "id": "task_0007", "progress": 40 },
    "rng_state": "123456789"
  }
}
```
- `GameState` owns `to_dict() -> Dictionary` and `static from_dict(d: Dictionary) -> GameState`. No other class serialises game state.
- **Versioning:** `save_version` is an int, bumped on any change to the `state` shape. `SaveService` holds an ordered list of `_migrate_1_to_2(d) -> Dictionary` steps and applies them in order on load. Never edit an old migration after it ships. A save with a higher version than the game knows is refused and the file is left alone. The player sees a message, not a crash.
- Missing keys load with defaults from `balance.json`. Unknown IDs (a removed event, for example) are dropped with a warning, and the load continues.
- **Atomic writes:** write `slot_0.json.tmp`, then rename it over `slot_0.json`. Keep the previous file as `slot_0.json.bak` and fall back to it if the main file fails to parse.
- Store integers where possible: money in whole coins, time in minutes, stats as ints. Avoid floats in saves.
- **Godot's `JSON.parse` returns every number as a `float`.** `from_dict` must cast each one back with `int(...)` (and stat or ID dictionaries need their values cast too). Floats are exact only up to 2^53, so **64-bit values such as `rng_state` are saved as decimal strings** (`str(rng.state)` / `String.to_int()`) or they will silently lose precision.
- Randomness goes through one seeded `RandomNumberGenerator` owned by `GameState`. Its `state` is saved, so a reloaded game replays the same way, which makes bugs reproducible.

## 8. Naming and style

Follow the official GDScript style guide. On top of that:

| Thing | Convention | Example |
|---|---|---|
| Files and folders | `snake_case` | `event_dialog.tscn`, `stat_bar.gd` |
| `class_name` | `PascalCase`, only for classes used from other files | `class_name EventSystem` |
| Nodes in scenes | `PascalCase` | `ChoiceList`, `EnergyBar` |
| Functions and vars | `snake_case`. Private members start with `_` | `apply_effects()`, `_tick_accum` |
| Constants and enums | `CONSTANT_CASE` and `PascalCase` enums | `const MAX_CHOICES := 3`, `enum TimeOfDay { MORNING, AFTERNOON }` |
| Signals | past tense (§5) | `day_ended` |
| Data IDs | `snake_case` strings / `StringName` | `&"energy"` |

- **Static typing everywhere:** typed vars (`:=` or `: Type`), typed parameters, return types, and typed arrays (`Array[EventDef]`). Turn on `debug/gdscript/warnings/untyped_declaration = warn` once OIN-3 lands.
- Script member order: `class_name`, `extends`, `##` doc comment, signals, enums, constants, `@export`, public vars, private vars, `@onready`, `_init`/`_ready`/other built-ins, public methods, private methods. This matches the existing `tools/*.gd`.
- Give every script in `core/` and `systems/` a `##` doc comment at the top saying what it owns.
- Tabs for indentation, which is the Godot default and what the repo uses.
- Player-facing strings live in `data/` or are wrapped in `tr()` in scenes. Don't build sentences out of concatenated fragments.

## 9. Testing, performance, PRs

**Tests.** `tests/run_tests.gd` (`extends SceneTree`) finds `tests/test_*.gd`, runs every `test_*` method, and exits non-zero on a failure. That's a ~50-line runner with no addon dependency; a framework like GUT can replace it later. Prototype minimum: event condition matching, effect application and clamping, promotion rules, a save round-trip, and a save migration from every older version.

**Performance budget (low-end phone).**
- The simulation runs on a tick (a `Timer`, or an accumulator in `Game._process`), not every frame. UI updates on signals only.
- Don't use `_process` in UI scripts unless something is animating. Disable processing when idle (`set_process(false)`).
- Don't call `load()` at runtime in hot paths. `preload()` scenes you instance often, and pool repeated popups.
- Keep textures in the art pack's sizes, with no runtime scaling of sprites. The 270×480 viewport is already the cheap path.
- Pause the simulation tick on `NOTIFICATION_APPLICATION_PAUSED`, and save there, because mobile apps can be killed without notice.

**PRs.**
- One feature per PR, on a `feat/…`, `fix/…` or `docs/…` branch. The title references the task (`(OIN-3)`).
- The PR description says what changed, how to run or test it, and screenshots for UI changes (`tools/dev/screenshot.gd`).
- Before you push: `--import` is clean, `validate_content.gd` passes, `run_tests.gd` passes, and `git status` shows no stray generated files.
- The architect reviews every gameplay PR. Style nits are labelled **nit** and never block a merge.

## 10. Ownership map (for parallel work)

| Area | Files | Typical owner |
|---|---|---|
| Core loop and save | `core/game.gd`, `core/save_service.gd`, `systems/game_state.gd`, `systems/time_*.gd`, `systems/work_*.gd` | Engineer 1 |
| Events and content pipeline | `systems/event_*.gd`, `core/content.gd`, `data/**`, `tools/validate_content.gd` | can be split off |
| Career and levels | `systems/career_*.gd`, `data/levels.json`, `ui/screens/career/` | can be split off |
| UI screens and HUD | `ui/hud/`, `ui/screens/`, `ui/widgets/` | can be split off |
| Office world | `scenes/office/` | can be split off |
| Build and export | `export_presets.cfg`, CI, `README.md` build section | can be split off |
| Shared, change with care | `core/events_bus.gd`, `project.godot`, `ARCHITECTURE.md` | small PRs, announce first |

Shared files (the bus, `project.godot`) are the main collision risk. Keep edits to them small, and land them in their own PR first.
