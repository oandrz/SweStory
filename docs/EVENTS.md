# Event authoring guide

Owner: Events and content (ARCHITECTURE.md §10). Written for OIN-19 / OIN-49 against `main` at v0.1.5. Corrected after the architect review on PR #16.

This guide explains how to add or change an event in `data/events/*.json` without reading any code. It describes what the engine (`scripts/core/event_engine.gd`) and the validator (`tools/validate_events.gd`) do today. Where they behave oddly, that is noted inline and listed under [Known gaps](#14-known-gaps). If something here disagrees with the code, the code wins. Please raise it on a PR so this doc gets fixed.

**Sources.** Each table has a **Source** line with the `file:line` it was checked against. Line numbers were last refreshed in the OIN-75 PR, on top of `main` at `4c915c6`. A PR that changes one of those lines should update this guide too (ARCHITECTURE.md §6.2). Short forms: `engine` = `scripts/core/event_engine.gd`, `validator` = `tools/validate_events.gd`, `sim` = `scripts/core/sim.gd`, and `week_cycle`, `sprint_model`, `career_model`, `job_market`, `action_tray` = the model scripts of the same name in `scripts/core/`.

**Quick start**
1. Copy an existing event in the right family file (`data/events/<family>.json`) and give it a new `id`.
2. Edit the text, conditions, choices and effects using the tables below.
3. Run the validator, then the tests (§12). Both must pass.
4. Force your event from the debug menu and play it (§12.3).

---

## 1. Files and IDs

- Events live in `data/events/*.json`. Each file is `{"events": [ ... ]}` and holds one event family (`bugs.json`, `meetings.json`, …). A top-level `"_doc"` key is allowed in the file for notes. A `"_doc"` key **inside an event is a validation error** (unknown key).
- The game loads the files in **alphabetical order of file name**, then the events in array order. That order is used for weighted random picks. Moving an event, or adding one in the middle, changes which event a given seed rolls. That's fine, but bot tables from before and after the change won't match exactly.
- **IDs** are `EV_<FAMILY>_<NAME>` in capitals, for example `EV_BUG_FRIDAY`. They must be unique across all files (the loader reports duplicates and the validator fails).
- **Never rename or delete a shipped ID** without the architect's agreement. Saves store event IDs in cooldowns, limits, the seen-events list, queued chains and queued cards, and removing one still needs a save migration (ARCHITECTURE.md §7). See the last row of the table below for what players would lose.

### 1.1 Changing a shipped event

A player can close the game with an event card open. The save keeps that card's button labels, and when it loads, the button the player taps is matched to the event's current choices **by its text**. If no choice has that text, the engine uses the button's position instead and logs a warning. Everything else, such as effects, chances and the event's own text, comes from the current data. Only what's printed on the buttons (label, skill check % and hint line) stays as it was saved.

Source: `_tapped_choice_index()` at `engine:276-284`, called from `resolve_choice()` at `engine:245`. Deleted events: `drop_deleted_event_cards()` at `engine:290-295`, called from `load_save()` at `sim:147`. Chains to a deleted event are skipped at `engine:68-69`. Tests: `test_oin75_*` in `tools/run_tests.gd`.

| Change to a shipped event | Safe for saves with that card open? |
|---|---|
| Edit the title, body text, portrait, conditions, weight, effects, chances or outcome text | **Yes.** The card uses the new version, though its buttons still show the old skill check % and hints. |
| Reorder choices | **Yes.** Each button still applies the choice it shows. |
| Add a choice, in any position | **Yes.** The open card keeps its old buttons, and the new choice shows from the next time the event fires. |
| Reword a choice and leave the order and number of choices alone | **Yes.** The position still points to the same choice. |
| Reword a choice **and** add, remove or reorder choices in the same release | **No.** The old label isn't found, and its position may now hold a different choice. Ship the two changes in separate releases. A player who skips the release in between can still hit this. |
| Remove a choice | **Partly.** The other buttons are fine. The removed one applies whichever choice is now in its position, or the last one. |
| Move an old label onto a choice that does something else | **No.** The button applies the new meaning. |
| Rename or delete the event ID | **No crash, but the player loses the card.** Its open event or outcome card is dropped on load, and queued chains to it never fire. An outcome card's effects were already applied. A renamed event also starts with a fresh cooldown and limit, so a once-per-game event can fire again. |

Two choices in one event can't have the same text, because the match would be ambiguous. The validator checks this.

## 2. Event keys

Every key the engine reads. Any other key fails validation.

Source: key list `engine:7-8`. Unknown and required keys `validator:77-80`. `tags` and `scheduled` in the random pool `engine:95-103`. `weight` and `weight_formula` `engine:118-127`, `validator:90-91`. `cooldown_days` `engine:158-159, 180-181`. `limit` `engine:160-164, 168-174, 182-189`, `validator:85-88`, periods `engine:25`. `portrait` `engine:26`, `validator:83-84`. `choices` count `validator:92-94`. Duplicate IDs and load order `scripts/core/data.gd:32-38, 41-51`.

| Key | Type | Default if omitted | Meaning |
|---|---|---|---|
| `id` | string | **required** | Unique ID (§1). |
| `category` | string | **required** | Shown on the card under the title, capitalised (`"bug"` → "Bug"). Free text. Current values: `bug`, `career`, `team`, `review`, `deadline`, `learning`, `meeting`, `oncall`, `debt`, `wellbeing`. |
| `tags` | array of strings | `[]` | Weighting and gating tags. `"home"` means the event can roll while unemployed (§5.3). Others are multiplied by the current employer's `tag_weights` in `data/employers.json` (today `chaos` ×1.5 at Pebblebyte and `process` ×1.5 at Omnistack). |
| `title` | string | **required** | Card title. Cap 40 chars. |
| `text` | string | **required** | Card body. Cap 140 chars. Icon tags allowed (§10). |
| `portrait` | string | `"?"` | Who is talking. One of the IDs in §9. |
| `weight` | number | `0` | Relative chance of being picked by the random roll (§5.3). Must be > 0 for a random event unless `weight_formula` is set. |
| `weight_formula` | string or `null` | `null` | Replaces `weight` when set. A maths expression over `clout`, `rep`, `debt` and `level`, for example `"3 + clout / 10"`. If it doesn't parse or doesn't return a number, the weight is **0** (the event never rolls). |
| `cooldown_days` | int | `0` | After the event is shown on day *d*, it can't be shown again until day *d* + `cooldown_days`. `0` = no cooldown. |
| `limit` | object or `null` | `null` | `{"per": <period>, "count": <int>}`: show at most `count` times per period. Periods: `sprint`, `quarter`, `year`, `employer` (resets when you join a new employer, or rejoin), `game`. `flag` is also accepted but behaves exactly like `game`. |
| `scheduled` | bool | `false` | `true` = never picked by the random roll. It only appears when something triggers it: the calendar, `sim.gd`, or a chain (§6). |
| `conditions` | object | `{}` | All must be true for the event to be eligible (§3). |
| `choices` | array | **required** | 1 to 3 choices (§4). |

Every existing event writes out every key, even when it's the default. Please keep doing that: it makes files easy to compare.

## 3. Conditions

`conditions` is an object. **Every key must pass** (AND). There is no OR, except the list forms of `weekday_in` and `active_task_type`. The same keys work in an outcome's `"if"` (§4.3).

"Needs a sprint" means the condition is false unless you're employed and a sprint is running. "Needs a job" means it's false while unemployed.

Source: key list `engine:11-17`, checked by the validator at `validator:151-155`. Implemented in `_cond()` at `engine:327-388`, one `match` arm per key in the order of the key list. Calendar sources: weekday is `sim:268` (0-based internally, so the engine adds 1 at `engine:335-336`), sprint day `sim:269`, quarter day `sim:270`. "Needs a sprint" is `engine:330`. `block` is `engine:337` with `Sim.BLOCK_NAMES` at `sim:23`. The evening never matches because the evening is its own stage (`sim:612-615`). Hooks `engine:28, 391-398`. At runtime an unknown key returns false with a warning (`engine:387-388`).

### Calendar

| Key | Value | True when |
|---|---|---|
| `weekday` | int 1-5 | Today is that weekday. **1 = Mon … 5 = Fri.** There are no weekend days: the weekend is a separate screen, and events never roll there. |
| `weekday_in` | array of ints 1-5 | Today is any of them. |
| `block` | `"morning"`, `"midday"` or `"afternoon"` | The current block has that name. `"evening"` is never true, because events don't roll in the evening. |
| `sprint_day` | int 1-10 | Day *n* of the 10-day sprint. Needs a sprint. |
| `sprint_day_min` / `sprint_day_max` | int 1-10 | Sprint day ≥ / ≤ *n*. Needs a sprint. |
| `quarter_day` | int 1-30 | Day *n* of the 30-day quarter. |
| `days_at_employer_gte` | int | You've been at your current employer at least *n* days. Needs a job. |

### Player stats and career

| Key | Value | True when |
|---|---|---|
| `level_min` / `level_max` | int 1-4 | Job level ≥ / ≤ *n* (L1 Junior … L4 Staff). |
| `tier` | `"startup"`, `"mid"` or `"big"` | The current employer has that tier (Pebblebyte, Harborline, Omnistack). Needs a job. |
| `stress_gte` | number | Stress ≥ *n*. |
| `energy_lt` | number | Energy < *n* (note: strictly less). |
| `rep_gte` | number | Reputation ≥ *n*. |
| `clout_gte` | number | Clout ≥ *n*. |
| `debt_gte` | number | Team debt ≥ *n*. Needs a job. |
| `skill_gte` | object `{skill: level}` | Every listed skill is at least that level, for example `{"com": 4}`. Skills: `cod`, `dbg`, `arc`, `com`, `ldr`. |

### Work

| Key | Value | True when |
|---|---|---|
| `active_task_type` | string, or array of strings | The task you're working on has that type (or one of them). Types: `feature`, `bug`, `debt`, `design`, `chore`. False when you have no active task. |
| `hotfix_open` | bool | Whether an unfinished hotfix task exists matches the value. |
| `tasks_completed_sprint_gte` | int | At least *n* tasks completed this sprint. Needs a sprint. |
| `days_since_task_completed_lte` | int | You finished a task at most *n* days ago (this sprint). Needs a sprint. |
| `task_completed_sprint_points_gte` | int | The biggest task you completed this sprint was at least *n* points. Needs a sprint. |
| `delivered_ratio_lt` | number 0-1 | Delivered points ÷ committed points < *n*. Needs a sprint. |
| `behind_pace` | bool | Whether you're behind a straight-line pace (delivered < committed × sprint day ÷ 10) matches the value. Needs a sprint. |
| `has_meeting_today` | bool | Whether you have a meeting today matches the value. Needs a job. |
| `meetings_per_week_gte` | int | Your meeting load is at least *n* per week. Needs a job. |
| `on_call` | bool | Whether you're on call this week matches the value. |

### Flags and hooks

| Key | Value | True when |
|---|---|---|
| `flags_all` | array of flag names | Every flag is set. |
| `flags_none` | array of flag names | None of the flags is set. |
| `days_since_flag_gte` | object `{flag: days}` | Every flag is set **and** was set at least that many days ago. |
| `hook` | string | A named check written in code (§8.1). |

## 4. Choices and outcomes

### 4.1 Choice keys

Source: key list `engine:9`, checked at `validator:99`. `check`/`result`/`outcomes` rules `validator:105-118`. Resolution in `resolve_choice()` at `engine:243-270`: a check rolls and uses `result.success`/`result.fail`, and otherwise `outcomes` is used (`engine:248-252`). Which choice a button applies is in §1.1. `uses_block` only applies when the card opened during a block action (`engine:256-257`).

| Key | Type | Default | Meaning |
|---|---|---|---|
| `text` | string | **required** | Button label. Cap 28 chars. Must be different from the event's other choices (§1.1). Icon tags don't render here (§10). |
| `uses_block` | bool | `false` | Picking this choice uses up the current block, so the player loses that block's action. The button shows "Uses block". |
| `check` | object | none | A skill check: `{"skill": "<skill>", "difficulty": <int>}`. Needs `result`. |
| `result` | object | none | With a check: `{"success": [outcomes], "fail": [outcomes]}`. Both branches are required. |
| `outcomes` | array | none | Without a check: the list of outcomes. Required when there's no `check`. |

If a choice has both `check` and `outcomes`, the `outcomes` are silently ignored. Don't do that.

### 4.2 Skill checks

Source: `check_chance()` at `engine:236-239`, the roll at `engine:249`, the button label at `engine:202-204`, and the numbers in `data/balance.json` `events`.

Chance of success = `check_base + check_per_level × (skill level − difficulty)`, clamped to `[check_min, check_max]`. Today (`balance.json` `events`): 50% at equal level, ±10% per level of difference, never below 10% or above 95%. The button shows the skill, the difficulty and the current chance, for example `Fix it now  - Dbg 3 - 60%`. The outcome card stamps SUCCESS or FAIL.

### 4.3 Picking an outcome inside a branch

A branch is a choice's `outcomes`, or one of `result.success` / `result.fail`. The engine picks one outcome:

Source: `pick_outcome()` at `engine:299-316`. If/else at `engine:300-308`, the single outcome at `engine:309-310`, and the chance walk at `engine:311-316` (when chances don't add up to 1.0, the last outcome takes the rest). Validator rules `validator:121-148`.

1. **One outcome with no `chance`:** always that one.
2. **Chance list:** every outcome has a `chance`, and the chances must add up to 1.0. One is picked at random by those chances.
3. **If/else list:** outcomes with `"if": {conditions}` are tried in order, and the first whose conditions pass wins. Otherwise the outcome with `"else": true` is used. An `if` needs an `else` in the same branch. The conditions are checked when the player taps the choice, not when the card opened.

Don't mix chance and if/else outcomes in one branch. When any outcome has `if` or `else`, the engine only looks at the `if` and `else` outcomes. It ignores every `chance`, and an outcome with neither `if` nor `else` is never picked.

### 4.4 Outcome keys

Source: key list `engine:10`, checked at `validator:132`. Text cap `validator:133`. The outcome card and its deltas `engine:260-267`.

| Key | Type | Default | Meaning |
|---|---|---|---|
| `chance` | number 0-1 | none | Probability, for chance lists. |
| `if` | conditions object | none | See §4.3. |
| `else` | bool | none | See §4.3. |
| `text` | string | `""` | Shown on the outcome card. Cap 100 chars. Icon tags allowed. |
| `effects` | object | `{}` | What happens (§7). `{}` = nothing. |

### 4.5 What the player sees

Source: the hint line `engine:199-233`. The card layout is in `scripts/ui/modal_layer.gd`.

- **On the event card:** the portrait, title, category and body, then one button per choice. Under each label is a hint line built from the effects of **all** the choice's outcomes: `Rep`, `S` (stress), `E` (energy and `next_morning_energy`), `$`, `Debt`, `Clout`, and skill short names for XP, each with `+` or `-`, at most 4. When outcomes disagree (one gives rep +3, another rep -2), the hint shows the sign of the first one listed. XP always shows `+`, even when the amount is negative, and a stat change of exactly 0 shows `-`. Other effects don't appear in the hint.
- **On the outcome card:** "You: <choice text>", the outcome `text`, and the actual change in energy, stress, money, rep, clout, debt and total XP.

## 5. When events appear

### 5.1 Order on a block start

Source: `on_block_start()` at `engine:51-71`, called from `sim:604` for each work block. The evening is a separate stage (`sim:612-615`).

Events are considered at the start of each **work block** (morning, midday and afternoon on weekdays). They never roll in the evening, at the weekend, or on skipped days (PTO, sick days, conferences, burnout leave).

At the start of the **morning** block:
1. **Calendar events:** if you're employed, `EV_MTG_ALL_HANDS`, `EV_PERF_SELF_REVIEW` and `EV_DL_DEMO_DAY` are each shown if eligible (§5.2). This list is in code (`SCHEDULED_DAY_EVENTS`).
2. **Chains due today** (§6).

At the start of **every** work block:

3. **The random roll** (§5.3).

Cards queue in that order. On-call pages and the counter-offer jump to the front of the queue, and so does an event forced from the debug menu. Every other event joins the back, including the burnout warning and the quarterly layoff.

### 5.2 Eligibility

Source: `eligible()` at `engine:155-165`, and `push_event()` at `engine:177-196`, which starts the cooldown, counts the limit and records `seen_events`.

An event is eligible when it isn't on cooldown, hasn't hit its `limit` for the current period, and all its `conditions` pass. Showing an event starts its cooldown and adds one to its limit count. That happens however it was triggered, chains and debug included.

### 5.3 The random roll

Source: `_random_roll()` at `engine:74-86` (the daily flag is reset at `sim:512`), `pick_random()` at `engine:89-115`, and `event_weight()` at `engine:118-127`.

**Limit periods** (`period_key()` at `engine:168-174`). A new count starts when the key changes (`engine:182-189`):

| `per` | Count resets | Key |
|---|---|---|
| `sprint` | each sprint | `s<sprint_abs>` |
| `quarter` | each quarter | `q<quarter_abs>` |
| `year` | each year | `y<year>` |
| `employer` | each time you join, rejoins included | `e<employer_id><joined_day>` |
| `game` | never | `game` |
| `flag` | never: there's no case for it, so it falls through to `game` (gap G1) | `game` |

- At most **one random event per day**. Scheduled, chained and code-triggered events don't count towards this and aren't stopped by it.
- No random events on your first day at an employer.
- Each block, the chance that a random event happens at all is `events.roll_p` (0.18).
- If one happens, it's picked from every eligible event with `scheduled: false`, in proportion to its weight × the employer's `tag_weights` for each of its tags.
- While unemployed, only events tagged `home` can be picked (today only `EV_JOB_RECRUITER`).

### 5.4 Events triggered by code

These are `scheduled: true` and are pushed by `sim.gd`:

Source: `SCHEDULED_DAY_EVENTS` at `engine:32, 55-57` through `try_scheduled()` at `engine:147-152`, which checks eligibility. Burnout warning `sim:624`. Layoff `career_model:42` (`try_scheduled`) and `sim:901`. On-call `week_cycle:156` and `sim:925`. Counter-offer `job_market:204`. `push_event()` skips eligibility, and so does `debug_force_event()` at `sim:875-878`.

| Event | Trigger | Checks eligibility? |
|---|---|---|
| `EV_WB_BURNOUT_WARNING` | End of a block, employed, stress ≥ `stress.warning_at` | Yes. Its `stress_gte` must equal `stress.warning_at` (the validator checks this). |
| `EV_ONCALL_PAGE_3AM` / `EV_ONCALL_MINOR` | The on-call night roll at the end of a day | No: shown whenever the roll hits |
| `EV_JOB_COUNTER_OFFER` | Accepting a job offer, when a counter-offer is allowed and the `jobs.counter_chance` roll hits | No |
| `EV_TEAM_LAYOFF` | The quarterly layoff roll (employer `layoff_chance`) | Yes |
| `EV_MTG_ALL_HANDS`, `EV_PERF_SELF_REVIEW`, `EV_DL_DEMO_DAY` | Every morning (§5.1). Their `conditions` (`quarter_day`, `sprint_day`) decide the day. | Yes |

`EV_LRN_EARLY_EXPERT` and `EV_ONCALL_POSTMORTEM` are scheduled events that only appear through chains.

A new scheduled event needs a trigger: a chain from another event, or a code change (talk to the events engineer). A scheduled event with nothing pointing at it never appears.

## 6. Chains

Source: queued by the `chain` effect at `engine:506`, then popped and fired at `engine:59-70`. Only `check_conditions()` is checked, not `eligible()`. The validator checks the target exists at `validator:163-164`.

A chain makes another event appear later:
```json
"chain": { "event_id": "EV_ONCALL_POSTMORTEM", "delay_days": 1 }
```
- `delay_days` defaults to 1. On the morning of day (today + `delay_days`) or later, the chained event is shown **if its `conditions` pass**. If they don't, the chain is **dropped** and isn't retried.
- Chains ignore the target's cooldown and limit, but still start them. They don't count towards the one-random-per-day cap.
- Mark chain targets `scheduled: true` so they don't also roll at random.
- The target must exist (the validator checks).
- To branch a chain on chance, put the `chain` effect in only some outcomes. `EV_LRN_SHINY_FRAMEWORK` chains to `EV_LRN_EARLY_EXPERT` 50% of the time.
- For story state that lasts longer, or that several events read, use flags (§8.2).

## 7. Effects

`effects` is an object. Each key applies in turn. Numbers are added unless the table says otherwise.

Source: key list `engine:18-24`, checked at `validator:157-184`. Implemented in `apply_effects()` at `engine:402-509`, one `match` arm per key. An unknown key only logs a warning at runtime (`engine:508-509`). Nested effects run from `action_tray:270-272` (`forced_blocks.then`), `sprint_model:134-135` (`on_complete`) and `career_model:18-20` (`on_quarter_end_unfinished`). In all three the context has no `follow` list, which is why `open_screen` does nothing there (`engine:499`).

### 7.1 Stats

Source: `engine:408-418`. The skill names in `xp` are checked at `validator:159-162`.

| Key | Value | Effect |
|---|---|---|
| `energy` | number | Add to energy (clamped by the game). |
| `stress` | number | Add to stress. |
| `money` | number | Add to money. |
| `rep` | number | Add to reputation. |
| `clout` | number | Add to clout. |
| `debt` | number | Add to team debt. |
| `xp` | object `{skill: amount}` | Add XP to each skill (`cod`, `dbg`, `arc`, `com`, `ldr`). The validator checks the skill names. |
| `next_morning_energy` | number | Add to tomorrow morning's energy. |
| `set_next_morning_energy` | number | Set tomorrow morning's energy to this value. |

### 7.2 Tasks and work

Source: task effects `engine:419-452`. `add_task` `engine:434, 512-527`, validated at `validator:174-181`. `swap_task_out` `engine:530-536`. Quarter counters `engine:484-490`.

| Key | Value | Effect |
|---|---|---|
| `task_progress` | number | Add this many points of progress to the active task. |
| `task_rushed` | any (use `true`) | Mark the active task as rushed. |
| `task_efficiency_mult` | number | Multiply the active task's efficiency, for example `1.2`. |
| `bug_chance_next` | number | Add to the bug chance of the next finished task (`-0.1` = 10 points less likely). |
| `add_task` | object (below) | Add a task. |
| `remove_active_task` | any (use `true`) | Remove the active task and take its points out of the sprint commitment. |
| `swap_task_out` | any (use `true`) | Turn the first unstarted sprint task that isn't a hotfix or the staff project into "Benji's sharing ask" (a feature), so the commitment stays the same. The backlog isn't looked at. The title is fixed in code. |
| `complete_hotfix` | any (use `true`) | Finish the first open hotfix. |
| `bonus_blocks` | `{"count": int, "eff_mult": number}` | Work `count` extra blocks on the active task at `eff_mult` efficiency. |
| `escaped_bugs` | number | Add escaped bugs to this quarter's review. |
| `escaped_bugs_team` | number | The same, weighted by `events.team_escape_weight` (0.5). |
| `incidents_caused` | int | Add incidents to this quarter's review. |
| `reviews` | int | Add code reviews to this quarter's count. |
| `collab` | int | Add collaboration points for this quarter's review. |
| `perf_bonus` | number | Add to this quarter's performance score. |

`add_task` keys:

| Key | Type | Default | Meaning |
|---|---|---|---|
| `type` | string | **required** | `feature`, `bug`, `debt`, `design` or `chore` (a key in `data/tasks.json`). |
| `points` | int | **required** | Size. |
| `title_key` | string | random title for the type | Despite the name, this is the **literal title**, not a strings key. Cap 30 chars. |
| `committed` | bool | `false` | `true` and a sprint is running: added to the sprint, with its points added to the commitment. Otherwise it goes to the backlog for the next planning. |
| `hotfix` | bool | `false` | Make it a hotfix. |
| `delivery_mult` | number | `1.0` | Multiplier on how much its points count towards delivery. |
| `on_complete` | effects object | none | Applied when the task is finished. |
| `on_quarter_end_unfinished` | effects object | none | Applied at quarter end if it's still unfinished. |

Nested effects (`on_complete`, `on_quarter_end_unfinished`, `forced_blocks.then`) are validated like normal effects, but `open_screen` does nothing inside them.

### 7.3 Time and schedule

Source: `engine:453-469`. `skip_days` kind by event ID `engine:454-459`. `force_evening` actions `engine:31`, validated at `validator:169-173`. `forced_blocks` `engine:539-560` and its completion `action_tray:264-274`. Meetings `engine:563-586`. `modifier` `engine:477-483`. Only `modifier_mult("efficiency")` reads modifiers (`sim:385-389`, `sprint_model:72`). Modifier expiry `sim:701-704`. `extra_oncall_week` `engine:491-493`.

| Key | Value | Effect |
|---|---|---|
| `skip_blocks` | any (use `1`) | Use up the current block. The number is ignored. It's always the current block. |
| `skip_days` | `{"n": int, "start": "today" or "tomorrow"}` | Skip *n* days, starting with the rest of today or tomorrow (default tomorrow). The away screen says "At the conference" for `EV_LRN_CONFERENCE`, "Sick day" for `EV_WB_SNIFFLES` and "Day off" for every other event. That's decided by event ID in code. |
| `force_evening` | string, or object | Tonight's evening action is fixed. String: `"overtime"`, `"study"`, `"hang_out"`, `"resume"` or `"go_home"`. Object: `{"action": ..., "free": bool, "skill": "<skill>", "xp": number}`. `free: true` makes `hang_out` cost nothing. `skill` and `xp` set what `study` trains and how much XP it gives. |
| `forced_blocks` | `{"action": str, "count": int, "within_days": int, "then": effects}` | Book `count` blocks within the next `within_days` days for a fixed action (today only `"help"` is used), avoiding meetings. When all are done, `then` is applied and the toast "Onboarding buddy done!" shows. That text is fixed in code. |
| `consume_weekend_block` | int | Take that many blocks from next weekend. |
| `meeting_to_action` | any (use `true`) | If this block is a meeting, it becomes a work block. Otherwise one of today's meetings is cancelled. |
| `meeting_also_code` | number | Until the end of the week, meetings also make this fraction of normal coding progress. |
| `meetings_per_week_delta` | `{"value": int, "days": int}` | Change the meeting load by `value` for `days` days. `days: -1` = permanent. A negative value also cancels the next upcoming meeting. |
| `modifier` | `{"id": str, "stat": str, "mult": number, "days": int}` | A timed multiplier for `days` days, default 1, including today. Only `"stat": "efficiency"` with `mult` has any effect today. |
| `extra_oncall_week` | any (use `true`) | You're on call next week as well. |

### 7.4 Career and story

Source: flags `engine:404, 470-476`, with `set_flag` at `sim:377-378` and expiry at `sim:697-699`. `salary_mult` and `threshold_mod` `engine:494-497`. `open_screen` `engine:498-500`. `state` `engine:30, 501-505`, validated at `validator:167-168`. `chain` `engine:506`. `hook` `engine:29, 507, 588-595`, validated at `validator:165-166`.

| Key | Value | Effect |
|---|---|---|
| `set_flags` | array of names | Set the flags (§8.2). |
| `clear_flags` | array of names | Clear the flags. |
| `expires_days` | int | The flags set by `set_flags` **in the same effects object** expire after this many days. Without it, flags don't expire. |
| `salary_mult` | number | Multiply your salary. |
| `threshold_mod` | number | Add a recruiter posting at your level, from a different employer, to the job board. The number is that posting's interview threshold modifier. |
| `open_screen` | `"job_board"` | Open the job board after the outcome card. No other value does anything. |
| `state` | `"layoff"`, `"counter_accepted"` or `"switch_proceeds"` | Run a named career transition in code (§8.3). |
| `chain` | `{"event_id": str, "delay_days": int}` | See §6. |
| `hook` | string | Run a named effect written in code (§8.1). |

## 8. Hooks, flags and states

### 8.1 Hooks
A hook is a named piece of logic in code, for when the data can't express a rule. To add one, ask the events engineer.

Source: condition hooks `engine:28, 391-398`, effect hooks `engine:29, 588-595`. Flags the simulation reads by name: `mentor` `sim:343`, `sprint_model:244, 347`, `ignored_warning` `career_model:83`, `heisenbug_open` `week_cycle:142`, `resume_ready` `job_market:25, 45`. States `engine:501-505`.

| Kind | Name | What it does |
|---|---|---|
| condition | `theo_oncall_next_week` | You're at least `oncall.unlock_level`, not on call this week, and not on call next week. |
| effect | `mentor` | Sets the `mentor` flag and shows "Odessa is now your mentor." |
| effect | `flaky_retry` | For `flaky_retry.days` days, up to `flaky_retry.blocks` work blocks can lose progress (`balance.json` `flaky_retry`). |

### 8.2 Flags
Flags are named story markers in the save. Each records the day it was set, plus an optional expiry. Any name is allowed (use `snake_case`). These have meaning in code as well:

| Flag | Set by | Read by |
|---|---|---|
| `mentor` | the `mentor` hook | Code: bonus XP (`xp.mentor_bonus`), a mentor meeting each sprint, and sprint-review XP for your lowest skill. Also `EV_LRN_MENTOR` (`flags_none`). Cleared on promotion to L3 or higher. |
| `flight_risk` | Code: the `counter_accepted` state | Code: no more counter-offers while it's set. Cleared when you switch employer. **Don't reuse this name in content:** setting it turns off counter-offers. |
| `heisenbug_open` | `EV_BUG_HEISENBUG` | Code: raises the on-call incident chance. Cleared by the next incident. |
| `ignored_warning` | `EV_WB_BURNOUT_WARNING` | Code: an extra perf-review penalty if you burn out that quarter. Cleared at quarter end. |
| `resume_ready` | `EV_TEAM_REORG_RUMOR` (expires in 60 days) | Code: a better interview score, shown on the job board. |
| `shortcut_taken` | `EV_DL_SHORTCUT` | `EV_DEBT_COMES_DUE` (`days_since_flag_gte` 14) |
| `theo_owes` | `EV_ONCALL_SWAP` | `EV_TEAM_FAVOR_RETURNED` (`flags_all`) |

The validator doesn't check flag names. A misspelt flag in a condition makes the event never fire, without any error.

### 8.3 States
| State | Effect |
|---|---|
| `layoff` | You're laid off (severance and the unemployment flow). |
| `counter_accepted` | Cancels the pending switch. You stay. Sets the `flight_risk` flag. |
| `switch_proceeds` | Accepts the pending offer and switches employer. |

## 9. Portraits

Source: `engine:26`, validated at `validator:83-84`. Art mapping `scripts/ui/ui_kit.gd:28`.

| ID | Who | Shown today as |
|---|---|---|
| `player` | You | Head crop of the player sheet |
| `marisol` | Manager | Coworker A |
| `benji` | Product manager | Coworker B |
| `odessa` | Senior engineer and mentor | Coworker C |
| `rin` | QA | Coworker B, green tint |
| `theo` | Teammate | Coworker C, blue tint |
| `callum` | Teammate | Coworker A, red tint |
| `newhire` | The new hire | Player sheet, yellow tint |
| `recruiter` | Recruiter | Coworker C, purple tint |
| `null` | Null, the office cat | The animated cat sprite |
| `pager` | The pager | The energy icon |
| `?` | Unknown | A "?" |

These are placeholders until the 48×48 portrait set lands (README "Known gaps"). The roles above are inferred from the event text. The Game Designer owns the cast. A new portrait needs a code change in two places (`EventEngine.PORTRAITS` and `UIKit.PORTRAIT_SHEETS`) and is announced on the PR.

## 10. Text: caps, glyphs and icons

Source: glyphs `validator:10`, icons `validator:11`, the check itself `validator:58-72`, which caps apply where `validator:26, 81-82, 100, 133, 178, 195`. Icon art `scripts/ui/ui_kit.gd:17`.

**Caps** (`balance.json` `text_caps`, counted in characters after icon tags are removed):

| Text | Cap |
|---|---|
| Event `title` | 40 |
| Event `text` (body) | 140 |
| Choice `text` | 28 |
| Outcome `text` | 100 |
| `add_task.title_key`, and titles in `tasks.json` | 30 |
| Any string in `strings/en.json` | 200 |

**Glyphs.** The Desk 9 font only has:
```
A-Z  a-z  0-9  $ : . , ! ? / + - % '  and space
```
So there are no `( ) & " # < > = ; * _ @` or brackets, no curly quotes, no em or en dashes, no accented letters, no emoji and no line breaks. In practice:
- Quote people with single quotes: `Theo: 'You in?'`
- Write "and" for `&` ("Lunch and Learn") and "Q and A" for "Q&A".
- Use `-` or a full stop where you'd use a dash.
- The cap counts characters, not pixels, so all-caps text is wider. Check long lines in the game.

**Icons.** `[i:name]` puts a small icon inline, for example `"[i:pager] Checkout error rate: 40%."`. Icons only render in the **event body** and **outcome text**. In titles and choice labels the tag shows up as literal text. Names that have art: `money`, `energy`, `calendar`, `code`, `social`, `heart`, `star` and `check`. These use another icon's art for now: `coin` (money), `pager` (energy), `tooth` (calendar) and `stress` (heart). The validator also accepts `auto`, `menu`, `lock` and `box`, but those render as nothing.

## 11. Worked example: `EV_BUG_FRIDAY`

From `data/events/bugs.json`, exactly as shipped:

```json
{
 "id": "EV_BUG_FRIDAY",
 "category": "bug",
 "tags": ["chaos"],
 "title": "4:55 PM on a Friday",
 "text": "The Save button vanished in dark mode. Marisol: 'Anyone free to peek?'",
 "portrait": "marisol",
 "weight": 10,
 "weight_formula": null,
 "cooldown_days": 10,
 "limit": null,
 "scheduled": false,
 "conditions": { "weekday": 5, "block": "afternoon" },
 "choices": [
  {
   "text": "Fix it now",
   "uses_block": true,
   "check": { "skill": "dbg", "difficulty": 3 },
   "result": {
    "success": [
     { "text": "Found it in five minutes. Marisol sends a thank-you gif.",
       "effects": { "rep": 5, "xp": { "dbg": 25 }, "force_evening": "overtime" } }
    ],
    "fail": [
     { "text": "Half fixed. The rest goes on the board for Monday.",
       "effects": { "rep": 2, "xp": { "dbg": 15 },
                    "add_task": { "type": "bug", "points": 2, "title_key": "Dark mode Save button" },
                    "force_evening": "overtime" } }
    ]
   }
  },
  {
   "text": "Ticket it for Monday",
   "uses_block": false,
   "outcomes": [
    { "text": "A clear ticket. Future you says thanks.",
      "effects": { "rep": 1, "xp": { "com": 10 },
                   "add_task": { "type": "bug", "points": 2, "title_key": "Dark mode Save button" } } }
   ]
  },
  {
   "text": "Quietly log off",
   "uses_block": false,
   "outcomes": [
    { "chance": 0.4, "text": "Someone noticed the green dot go grey.", "effects": { "stress": -3, "rep": -6 } },
    { "chance": 0.6, "text": "Nobody noticed. The weekend begins.", "effects": { "stress": -3 } }
   ]
  }
 ]
}
```

How it plays:
- **When:** a random event (`scheduled: false`) that's only eligible on Friday afternoons. With `weight` 10 it competes with the other eligible events. At Pebblebyte its `chaos` tag makes it 1.5 times as likely. After it's shown, it's on cooldown for 10 days, so at most every other Friday.
- **Card:** Marisol's portrait, "4:55 PM on a Friday", category "Bug". Every character is in the glyph set, and the speech uses single quotes.
- **Choice 1** is a debugging check at difficulty 3, so a player with Debugging 3 sees `Dbg 3 - 50%`. It uses the block. Both branches have a single outcome. Success: rep +5 and 25 Debugging XP. Fail: rep +2, 15 XP, and a 2-point bug task in the backlog. Either way the evening is forced to overtime.
- **Choice 2** has a single outcome with no chance: always rep +1, 10 Communication XP and the same backlog task. It doesn't use the block.
- **Choice 3** is a chance list (0.4 + 0.6 = 1.0). Both outcomes take stress down by 3. The 40% one costs 6 rep.
- **Hints:** choice 1 shows `Uses block  Rep+ Dbg+`, choice 3 shows `S- Rep-`.

To make a variant, copy the object, change `id`, the text and the numbers, run the validator, and force it from the debug menu.

### 11.1 A new event from scratch: `EV_BUG_LOG_SPAM`

This one is **not** in `data/events/`. It's an example only, and it covers the parts `EV_BUG_FRIDAY` doesn't use: `weekday_in`, a sprint `limit` alongside a cooldown, sprint and flag conditions, a check whose fail branch is a chance list, an if/else choice, and a flag that expires.

```json
{
  "id": "EV_BUG_LOG_SPAM",
  "category": "bug",
  "tags": ["chaos"],
  "title": "The Log That Would Not Stop",
  "text": "Rin pings you: one service is writing a warning every millisecond and the disk alert is going off.",
  "portrait": "rin",
  "weight": 8,
  "cooldown_days": 10,
  "limit": {"per": "sprint", "count": 1},
  "conditions": {
    "level_min": 1,
    "weekday_in": [2, 3, 4],
    "block": "midday",
    "sprint_day_min": 3,
    "flags_none": ["log_spam_fixed"]
  },
  "choices": [
    {
      "text": "Trace the noisy logger",
      "uses_block": true,
      "check": {"skill": "dbg", "difficulty": 2},
      "result": {
        "success": [
          {"text": "One bad retry loop. Fixed, and the disk sighs with relief.",
           "effects": {"rep": 3, "debt": -2, "xp": {"dbg": 20}, "set_flags": ["log_spam_fixed"], "expires_days": 20}}
        ],
        "fail": [
          {"chance": 0.6, "text": "You turn the log level down. The real bug is still in there somewhere.",
           "effects": {"stress": 3, "xp": {"dbg": 10}}},
          {"chance": 0.4, "text": "You find it, but only after lunch is gone.",
           "effects": {"stress": 5, "energy": -10, "xp": {"dbg": 15}, "set_flags": ["log_spam_fixed"], "expires_days": 20}}
        ]
      }
    },
    {
      "text": "Mute the alert",
      "uses_block": false,
      "outcomes": [
        {"if": {"debt_gte": 40}, "text": "The alert was the only thing holding this codebase together.",
         "effects": {"debt": 3, "stress": 2, "bug_chance_next": 0.05}},
        {"else": true, "text": "Quiet again. Future you will deal with it.",
         "effects": {"stress": -2, "debt": 1}}
      ]
    }
  ]
}
```

How it plays:
- **When:** Tue, Wed or Thu (`weekday_in` is 1-based), in the midday block, from sprint day 3 on, at L1 or above, and only while `log_spam_fixed` isn't set. Because of `sprint_day_min` it needs a sprint, so it never rolls while you're unemployed. It also has no `home` tag.
- **How often:** at most once per sprint, and at least 10 days apart. Weight 8, ×1.5 at Pebblebyte (`chaos`).
- **Choice 1** shows `Dbg 2 - 50%` to a player with Debugging 2, and it uses the block. Success sets `log_spam_fixed` for 20 days, which keeps the event away until the flag expires. The fail branch is a 60/40 chance list, and its 40% outcome also sets the flag.
- **Choice 2** is if/else. With team debt at 40 or more you get the worse outcome, otherwise the `else`. The condition is checked when the player taps the choice. It doesn't use the block.

**Proof it validates.** In the PR worktree I appended it to `data/events/bugs.json`, ran both tools, and then restored the file. `git status` was clean afterwards.
```
$ godot --headless --script res://tools/validate_events.gd
validated 42 events, 0 errors
$ godot --headless --script res://tools/run_tests.gd
1382 checks passed, 0 failed
```
Without the example the counts are 41 events and 1362 checks. `test_all_events_resolve` forced the new event and resolved both its choices, which added 20 checks.

## 12. Validating and testing

### 12.1 Commands
```sh
godot --headless --script res://tools/validate_events.gd       # prints "validated N events, M errors"; exit 1 on any error
godot --headless --script res://tools/run_tests.gd             # forces every event x every choice, plus the rest of the suite
godot --headless --script res://tools/run_bot.gd -- --seeds 10 --days 120 --roundtrip
```
CI runs all three on every push (`.github/workflows/ci.yml`). A content PR must pass all three. If the change affects balance, attach a bot table (`--seeds 100 --days 360`) to the PR (ARCHITECTURE.md §9).

### 12.2 What the validator catches, and what it misses

The validator fails CI with exit code 1 on any error (`validator:29-32`). I checked both tables below with throwaway probe events, appended to `bugs.json` in the PR worktree and then removed. Two "caught" probes produced every error quoted below. The only rows I didn't trigger were "no outcomes" and the burnout-warning check, and those come from reading the code. The "missed" probe had the G1, G2, G3, G4, G5, G6, G7 and G10 rows of the second table in one event, and it produced `validated 42 events, 0 errors`. The G11, G12 and G13 rows come from reading the code. The same-text row and the G24 row were added in OIN-75 and probed the same way.

**Caught today**

| Authoring mistake | Error printed | Source |
|---|---|---|
| Unknown key in an event, choice, outcome, condition or effect, for example `level_minimum` or `reputation` | `conditions: unknown key 'level_minimum'` | `validator:52-55, 77, 99, 132, 152, 158` |
| Missing `id`, `category`, `title`, `text` or `choices` | `missing 'title'` | `validator:78-80` |
| Duplicate event ID, in any file | `duplicate event id EV_BUG_LOG_SPAM` | `data.gd:35-36`, reported at `validator:20` |
| Text over its cap, a glyph the font doesn't have, emoji, an unknown `[i:]` icon | `title: glyph '(' is missing from the Desk 9 font` | `validator:58-72` |
| Unknown portrait | `unknown portrait '...'` | `validator:83-84` |
| `limit` with a bad shape, an unknown `per` or no `count` | `bad limit` | `validator:85-88` |
| Random event with no weight and no formula | `random event with zero weight` | `validator:90-91` |
| 0 or more than 3 choices | `needs 1-3 choices` | `validator:93-94` |
| Two choices in one event with the same text | `choice2: same text as another choice: 'Address every one'` | `validator:101-104` |
| **Bad skill name in a `check`**, or a missing `difficulty` | `choice0: bad check` | `validator:107-108` |
| `check` without both result branches, or no `check` and no `outcomes` | `check needs result.success and result.fail`, `missing outcomes` | `validator:109-116` |
| Empty branch | `no outcomes` | `validator:122-124` |
| **Outcome chances that don't add up to 1.0** | `choice0.fail: chances sum to 0.900, not 1.0` | `validator:143-144` |
| Several outcomes with neither chances nor if/else | `several outcomes but no chance or if/else` | `validator:145-146` |
| `if` without `else` | `choice1: if without else` | `validator:147-148` |
| Unknown skill in `xp` | `unknown skill '...'` | `validator:159-162` |
| **Dangling `chain` target** | `chain to unknown event 'EV_NOPE'` | `validator:163-164` |
| Unknown condition hook, effect hook, `state` or `force_evening` action | `unknown condition hook` and similar | `validator:153-154, 165-173` |
| `add_task` with an unknown type or a long title, and bad nested effects | `unknown task type '...'` | `validator:174-183` |
| `EV_WB_BURNOUT_WARNING.stress_gte` that doesn't match `stress.warning_at` | `... must equal balance.json stress.warning_at` | `validator:37-45` |

**Missed today** (all of these pass with 0 errors)

| Authoring mistake | What happens in the game | Gap |
|---|---|---|
| **Unknown condition key value**: `weekday: 6`, `block: "evening"`, `tier: "enterprise"`, `active_task_type: "featur"` | The event **can never become eligible**, and nothing reports it | G2 |
| **Bad skill name in `skill_gte`** (it's only checked in `check` and `xp`) | Indexes `st.skills[...]` (`sim:299`), which is a script error when the condition is evaluated | G2 |
| A flag read in a condition that nothing ever sets, for example `flags_all: ["never_set_anywhere"]` | Never eligible | G3 |
| Bad effect values or sub-keys: `modifier.stat: "focus"`, `open_screen: "shop"`, `"rep": "five"`, a misspelt `add_task` key | No effect, or a runtime error | G4, G16 |
| A choice with both `check` and `outcomes` | `outcomes` are ignored | G5 |
| Chance and if/else outcomes mixed in one branch | The chance outcomes are never picked | G6 |
| A `weight_formula` that doesn't parse (`"clout +"`) | Weight 0, so it never rolls | G7 |
| `limit.per: "flag"` | Accepted, but never resets (acts as `game`) | G1 |
| Typos in `category` or `tags` (`chaoss`) | Loses the employer `tag_weights` or the unemployed `home` pool | G10 |
| A `scheduled` event that nothing fires or chains to, or a code-referenced ID missing from data | Never appears, or `push_event` errors (`engine:178`) | G11 |
| **A missing cooldown**: a random event with neither `cooldown_days` nor `limit` | Can fire on back-to-back days. There's no rule for it | G13 |
| A choice with no `text` | The card can't open. `run_tests.gd` does fail on it | G24 |
| A duplicate ID's *first* copy | Never validated, because only the second copy is kept | G12 |


### 12.3 Playing your event
In a debug build, triple-tap the calendar to open the debug menu, pick the event in the event list and force it. Forcing skips conditions, cooldowns and limits, so you also need to check that the conditions work in normal play.

`run_tests.gd` forces every event in `data/events/` and plays every choice twice with different seeds, so a new event is covered automatically. It catches crashes, cards that don't resolve, and impossible stats. It doesn't check that the event ever fires in normal play. The bot run lists events that were `never seen`.

## 13. Adding a new condition, effect, hook, portrait or state
These need code, so they aren't designer changes. Follow ARCHITECTURE.md §6.2: add the key to the key list in `event_engine.gd`, implement it, teach the validator its value type, add a `run_tests.gd` case, update this guide, and mention it in the PR.

## 14. Known gaps

Found while writing this guide (OIN-49, with the CTO additions from OIN-51; G24 is from OIN-75). The CTO triages from this list, and a gap is removed when it's fixed. Format: `ID | type | file:line | why it matters | touches sim.gd? | size`.

Items 1, 2, 4, 5, 6, 7, 8 and 10 of the validator section were confirmed with throwaway probe events (§12.2). The rest come from reading the code.

```
G1  | bug            | scripts/core/event_engine.gd:25,168-174 | limit.per "flag" passes the validator, but period_key() has no case for it, so it acts as "game" and never resets. No content uses it yet | n | S
G2  | validator gap  | tools/validate_events.gd:151-155 | condition values aren't checked: weekday and weekday_in outside 1-5, block other than morning, midday or afternoon ("evening" can never match), an unknown tier or active_task_type, an unknown skill in skill_gte (a runtime error at sim.gd:299). The event silently never fires | n | S
G3  | validator gap  | tools/validate_events.gd:151-155 | flag names aren't cross-checked. A flag that a condition reads but no set_flags, hook or sim.gd code sets (or one that's set but never read) isn't reported | n | M
G4  | validator gap  | tools/validate_events.gd:157-184 | effect values and sub-keys aren't checked: "rep": "five" applies 0, and add_task, modifier, forced_blocks, skip_days, bonus_blocks, meetings_per_week_delta, chain and the force_evening object accept any sub-keys. Neither modifier.stat (only efficiency works), forced_blocks.action nor open_screen (only job_board works) is checked | n | M
G5  | validator gap  | tools/validate_events.gd:105-118; scripts/core/event_engine.gd:248-252 | a choice with both check and outcomes passes, and the outcomes are ignored. Extra keys inside check and result pass too | n | S
G6  | validator gap  | tools/validate_events.gd:143-148; scripts/core/event_engine.gd:300-308 | chance and if/else outcomes mixed in one branch pass, and the engine never picks the chance outcomes | n | S
G7  | validator gap  | tools/validate_events.gd:90-91; scripts/core/event_engine.gd:118-126 | weight_formula isn't parsed. A syntax error gives weight 0 at runtime without any message | n | S
G8  | validator gap  | tools/validate_events.gd:83-84 | a missing portrait passes, because the default "?" is in PORTRAITS, and the card shows "?" | n | S
G9  | validator gap  | tools/validate_events.gd:11,62-65; scripts/ui/ui_kit.gd:17 | the validator's icon list doesn't match the art: auto, menu, lock and box pass but render as nothing. Icon tags in titles and choice labels pass but show up as literal text | n | S
G10 | validator gap  | tools/validate_events.gd:75-91 | category, tags and the EV_<FAMILY>_<NAME> ID format aren't checked. A tag typo silently loses the employer tag_weights or the unemployed home pool | n | S
G11 | validator gap  | scripts/core/event_engine.gd:32; scripts/core/sim.gd:624,901,925; career_model.gd:42; week_cycle.gd:156; job_market.gd:204 | event IDs hard-coded in code aren't checked to exist, so removing EV_ONCALL_MINOR passes and then errors in push_event (event_engine.gd:178). A scheduled event that nothing fires or chains to isn't reported. Fix: a list constant in event_engine.gd that the validator checks, with no sim.gd change | n | S
G12 | validator gap  | scripts/core/data.gd:35-38; tools/validate_events.gd:22 | duplicate IDs are reported, but event_order holds the ID twice and events[] keeps the second copy, so the validator checks the second copy twice and the first never. data.gd is "Shared, change with care" | n | S
G13 | validator gap  | tools/validate_events.gd:90-91 | there's no rule that a random event has cooldown_days or a limit. EV_TEAM_FAVOR_RETURNED and EV_DEBT_COMES_DUE have neither, which is safe today because each clears its own trigger flag. Rule or exemption list to be decided with the Game Designer | n | S
G14 | bug            | scripts/core/event_engine.gd:423-453 | effects that act like on/off switches ignore their value: "task_rushed": false and "remove_active_task": false still run, and skip_blocks ignores its count | n | S
G15 | content gap    | scripts/core/event_engine.gd:454-459,534,592; scripts/core/action_tray.gd:273 | player-facing content lives in code: the skip_days away label is chosen by event ID, plus the "Benji's sharing ask" title, the mentor toast and the "Onboarding buddy done!" toast. None of it is in strings/en.json or glyph-checked. The first three are engine-only, but the toast is in action_tray.gd (sim.gd before OIN-53) | y | S
G16 | engine feature | scripts/core/event_engine.gd:477-483; scripts/core/sim.gd:385-389; sprint_model.gd:72 | modifier.add is stored but never read, and only the efficiency stat is read, so a modifier on any other stat does nothing. Making them work needs sim.gd to read them. The validator half (reject other stats) is n | y | M
G17 | docs           | data/balance.json events.max_random_per_day; scripts/core/event_engine.gd:76,85 | max_random_per_day isn't read. The one-per-day cap is a bool in the engine, so tuning the key does nothing. Wire it into the engine, or have the Balance owner delete it | n | S
G18 | docs           | scripts/core/event_engine.gd:59-70 | a chain whose target fails its conditions on the due morning is dropped, with no retry and no log line. Chains ignore cooldown and limit. Documented in §6. It only needs engine work if a spec asks for a retry | n | S
G19 | bug            | scripts/core/event_engine.gd:223-228 | choice hints show the sign of the first outcome when outcomes disagree (EV_CR_47_COMMENTS "Propose a linter" shows Rep+ but is -2 half the time). The skill-hint duplicate check compares the skill ID against short-name keys, which is harmless but wrong | n | S
G20 | engine feature | tools/validate_events.gd:37-45; scripts/core/event_engine.gd:395; ARCHITECTURE.md §6.3 | some values are stored twice and not guarded: EV_ONCALL_SWAP level_min 2 alongside its hook's oncall.unlock_level check. Only the burnout pair is checked. The fix is a condition that references a balance key | n | M
G22 | validator gap  | tools/run_tests.gd:121; scripts/ui/debug_menu.gd:179; tools/run_bot.gd:103 | the event count 41 is hard-coded three times: the all-events test asserts count >= 41 * 2, so it won't notice if the count drops, the debug menu shows "events seen %d/41", and the bot run prints "distinct overall %d/41" | n | S
G23 | content gap    | data/events/career.json | the EV_TEAM_* events (category team) are in career.json, which breaks the one-file-per-family rule. Moving them changes the roll order (§1), so the CTO and Game Designer should decide | n | S
G24 | validator gap  | tools/validate_events.gd:100 | a choice with no text passes the validator, because a missing text is checked as an empty string. The card then errors when it opens. run_tests.gd catches it, so CI does fail, but with a confusing message | n | S
```

G21 (queued cards resolved by choice position) was fixed in OIN-75. See §1.1.

**Needs `sim.gd`:** G15 (the toast only) and G16. Sequence them after the move-only `sim.gd` split (ARCHITECTURE.md §10, OIN-53). After it, G15's toast is in `action_tray.gd` and G16's efficiency read in `sprint_model.gd`. Everything else lives in `event_engine.gd`, `validate_events.gd`, `run_tests.gd`, data or docs, plus `data.gd` for G12, which is a shared file and gets a small, announced PR.

**Not a gap:** in the 10-seed, 120-day bot run, `EV_JOB_COUNTER_OFFER` and `EV_CR_NEW_HIRE_PR` (L3+) are never seen. That's expected from their gates. No text, glyph or chance errors were found in the 41 shipped events.
