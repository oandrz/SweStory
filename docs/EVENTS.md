# Event authoring guide

Owner: Events and content (ARCHITECTURE.md §10). Written for OIN-19 / OIN-49 against `main` at v0.1.5. Corrected after the architect review on PR #16.

This guide explains how to add or change an event in `data/events/*.json` without reading any code. It describes what the engine (`scripts/core/event_engine.gd`) and the validator (`tools/event_validator.gd`, run by `tools/validate_events.gd`) do today. Where they behave oddly, that is noted inline and listed under [Known gaps](#14-known-gaps). If something here disagrees with the code, the code wins. Please raise it on a PR so this doc gets fixed.

**Sources.** Each table has a **Source** line with the `file:line` it was checked against. Line numbers were last refreshed in the OIN-80 PR, on top of OIN-79 at `d83d923`, and again in OIN-168. A PR that changes one of those lines should update this guide too (ARCHITECTURE.md §6.2). Short forms: `engine` = `scripts/core/event_engine.gd`, `validator` = `tools/event_validator.gd` (the rules; `tools/validate_events.gd` only runs them and sets the exit code), `sim` = `scripts/core/sim.gd`, and `week_cycle`, `sprint_model`, `career_model`, `job_market`, `action_tray` = the model scripts of the same name in `scripts/core/`.

**Quick start**
1. Copy an existing event in the right family file (`data/events/<family>.json`) and give it a new `id`.
2. Edit the text, conditions, choices and effects using the tables below.
3. Run the validator, then the tests (§12). Both must pass.
4. Force your event from the debug menu and play it (§12.3).

---

## 1. Files and IDs

- Events live in `data/events/*.json`. Each file is `{"events": [ ... ]}` and holds one event family (`bugs.json`, `meetings.json`, …). A top-level `"_doc"` key is allowed in the file for notes. A `"_doc"` key **inside an event is a validation error** (unknown key), and so is any other top-level key (`validator:199-204`).
- The game loads the files in **alphabetical order of file name**, then the events in array order. That order is used for weighted random picks. Moving an event, or adding one in the middle, changes which event a given seed rolls. That's fine, but bot tables from before and after the change won't match exactly.
- **IDs** are `EV_<FAMILY>_<NAME>` in capitals, for example `EV_BUG_FRIDAY`. Only capitals, digits and `_` are allowed (`validator:218-220`). They must be unique across all files (the loader reports duplicates and the validator fails).
- **Never rename or delete a shipped ID** without the architect's agreement. Saves store event IDs in cooldowns, limits, the seen-events list, queued chains and queued cards, and removing one still needs a save migration (ARCHITECTURE.md §7). See the last row of the table below for what players would lose.

### 1.1 Changing a shipped event

A player can close the game with an event card open. The save keeps that card's button labels, and when it loads, the button the player taps is matched to the event's current choices **by its text**. If no choice has that text, the engine uses the button's position instead and logs a warning. Everything else, such as effects, chances and the event's own text, comes from the current data. Only what's printed on the buttons (label, skill check % and hint line) stays as it was saved.

Source: `_tapped_choice_index()` at `engine:364-372`, called from `resolve_choice()` at `engine:333`. Deleted events: `drop_deleted_event_cards()` at `engine:378-383`, called from `load_save()` at `sim:149`. Chains to a deleted event are dropped by `_due_this_morning()` at `engine:100-124`. Tests: `test_oin75_*` in `tools/run_tests.gd`.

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

Source: key list `engine:7-8`. Unknown and required keys `validator:214-217`. `tags` and `scheduled` in the random pool `engine:148-156`. `weight` and `weight_formula` `engine:171-180`, `validator:249-252`. `cooldown_days` `engine:218-219, 240-241`, `validator:253-257`. `limit` `engine:220-224, 228-234, 242-249`, `validator:255-266`, periods `engine:25`. `category` list `engine:37-38`, `validator:221-222`. `tags` check `validator:304-313`. `weight_formula` check `validator:317-349`, its variables `engine:40`. `portrait` `engine:26`, `validator:226-227`. `choices` count `validator:235-236`. Duplicate IDs and load order `scripts/core/data.gd:32-38, 41-51`.

| Key | Type | Default if omitted | Meaning |
|---|---|---|---|
| `id` | string | **required** | Unique ID (§1). |
| `category` | string | **required** | Shown on the card under the title, capitalised (`"bug"` → "Bug"). One of `bug`, `career`, `team`, `review`, `deadline`, `learning`, `meeting`, `oncall`, `debt`, `wellbeing`. A new one needs adding to `EventEngine.CATEGORIES`. |
| `tags` | array of strings | `[]` | Weighting and gating tags. `"home"` means the event can roll while unemployed (§5.3). Others are multiplied by the current employer's `tag_weights` in `data/employers.json` (today `chaos` ×1.5 at Pebblebyte and `process` ×1.5 at Omnistack). Only `home` and tags that some employer weights are allowed. |
| `title` | string | **required** | Card title. Cap 40 chars. |
| `text` | string | **required** | Card body. Cap 140 chars. Icon tags allowed (§10). |
| `portrait` | string | **required** | Who is talking. One of the IDs in §9. If you want the "?" portrait, write `"?"`. |
| `weight` | number | `0` | Relative chance of being picked by the random roll (§5.3). Must be > 0 for a random event unless `weight_formula` is set. |
| `weight_formula` | string or `null` | `null` | Replaces `weight` when set. A maths expression over `clout`, `rep`, `debt` and `level`, for example `"3 + clout / 10"`. The validator runs it for low, middle and high values of each at every level. It must parse, always give a number, and be above 0 for at least one of them. |
| `cooldown_days` | int | `0` | After the event is shown on day *d*, it can't be shown again until day *d* + `cooldown_days`. `0` = no cooldown. A random event needs `cooldown_days` or a `limit`, so it can't show every day. The exceptions are listed in `NO_COOLDOWN_NEEDED` in the validator (`validator:23`): `EV_TEAM_FAVOR_RETURNED` and `EV_DEBT_COMES_DUE`, which need a flag to appear and clear it in every outcome. The validator checks that they clear it (`validator:391-393`). |
| `limit` | object or `null` | `null` | `{"per": <period>, "count": <int>}`: show at most `count` times per period. Periods: `sprint`, `quarter`, `year`, `employer` (resets when you join a new employer, or rejoin), `game`. The GDD also lists `flag`, but it isn't built yet and the validator rejects it. |
| `scheduled` | bool | `false` | `true` = never picked by the random roll. It only appears when something triggers it: the calendar, `sim.gd`, or a chain (§6). |
| `conditions` | object | `{}` | All must be true for the event to be eligible (§3). |
| `choices` | array | **required** | 1 to 3 choices (§4). |

Every existing event writes out every key, even when it's the default. Please keep doing that: it makes files easy to compare.

Write numbers without quotes, here and in conditions, choices and effects. The validator rejects `"weight": "1"`, although the engine would accept it.

## 3. Conditions

`conditions` is an object. **Every key must pass** (AND). There is no OR, except the list forms of `weekday_in` and `active_task_type`. The same keys work in an outcome's `"if"` (§4.3).

"Needs a sprint" means the condition is false unless you're employed and a sprint is running. "Needs a job" means it's false while unemployed.

The validator checks every value against the tables below: calendar and level numbers must be whole and in range, other numbers must be numbers, and names must exist.

Source: key list `engine:11-17`, values checked at `validator:409-513`. The 11 shared keys are implemented in `_cond()` at `engine:417-447`; every other key is asked of the current path, and `CareerPath.event_condition()` at `career_path:168-201` has one `match` arm per career key in the order of the key list (ARCHITECTURE.md §11.4). Calendar sources: weekday is `sim:271` (0-based internally, so the engine adds 1 at `engine:420-421`), sprint day `sim:272`, quarter day `sim:273`. "Needs a sprint" is `career_path:170`. `block` is `engine:422` with `Sim.BLOCK_NAMES` at `sim:23`. The evening never matches because the evening is its own stage (`sim:615-618`). Hooks `engine:28`, `career_path:204-211`. At runtime an unknown key returns false with a warning (`career_path:200-201`).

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

Source: key list `engine:9`, checked at `validator:274`. `check`/`result`/`outcomes` rules `validator:281-301`. Resolution in `resolve_choice()` at `engine:331-358`: a check rolls and uses `result.success`/`result.fail`, and otherwise `outcomes` is used (`engine:336-340`). Which choice a button applies is in §1.1. `uses_block` only applies when the card opened during a block action (`engine:344-345`).

| Key | Type | Default | Meaning |
|---|---|---|---|
| `text` | string | **required** | Button label. Cap 28 chars. Must be different from the event's other choices (§1.1). Icon tags don't render here (§10). |
| `uses_block` | bool | `false` | Picking this choice uses up the current block, so the player loses that block's action. The button shows "Takes this turn" (players see a block called a turn). |
| `check` | object | none | A skill check: `{"skill": "<skill>", "difficulty": <int>}`, both required, difficulty 1 or more. Needs `result`. |
| `result` | object | none | With a check: `{"success": [outcomes], "fail": [outcomes]}`. Both branches are required. |
| `outcomes` | array | none | Without a check: the list of outcomes. Required when there's no `check`. |

The engine never uses `outcomes` next to a `check`, or a `result` without one, so the validator rejects both.

### 4.2 Skill checks

Source: `check_chance()` at `engine:324-327`, the roll at `engine:337`, the button label at `engine:262-264`, and the numbers in `data/balance.json` `events`.

Chance of success = `check_base + check_per_level × (skill level − difficulty)`, clamped to `[check_min, check_max]`. Today (`balance.json` `events`): 50% at equal level, ±10% per level of difference, never below 10% or above 95%. The button shows the skill, the difficulty and the current chance, for example `Fix it now  - Dbg 3 - 60%`. The outcome card stamps SUCCESS or FAIL.

### 4.3 Picking an outcome inside a branch

A branch is a choice's `outcomes`, or one of `result.success` / `result.fail`. The engine picks one outcome:

Source: `pick_outcome()` at `engine:387-404`. If/else at `engine:388-396`, the single outcome at `engine:397-398`, and the chance walk at `engine:399-404` (when chances don't add up to 1.0, the last outcome takes the rest). Validator rules `validator:352-406`.

1. **One outcome with no `chance`:** always that one.
2. **Chance list:** every outcome has a `chance`, and the chances must add up to 1.0. One is picked at random by those chances.
3. **If/else list:** outcomes with `"if": {conditions}` are tried in order, and the first whose conditions pass wins. Otherwise the outcome with `"else": true` is used. An `if` needs exactly one `else` in the same branch. The conditions are checked when the player taps the choice, not when the card opened.

Don't mix the three. When any outcome has `if` or `else`, the engine only looks at the `if` and `else` outcomes: it ignores every `chance`, and never picks an outcome with neither `if` nor `else`. In a chance list, an outcome without a `chance` is never picked either. The validator rejects all of these.

### 4.4 Outcome keys

Source: key list `engine:10`, checked at `validator:372`. Text cap `validator:373`. The outcome card and its deltas `engine:348-355`.

| Key | Type | Default | Meaning |
|---|---|---|---|
| `chance` | number above 0, up to 1 | none | Probability, for chance lists. |
| `if` | conditions object | none | See §4.3. |
| `else` | `true` | none | See §4.3. |
| `text` | string | `""` | Shown on the outcome card. Cap 100 chars. Icon tags allowed. |
| `effects` | object | `{}` | What happens (§7). `{}` = nothing. |

### 4.5 What the player sees

Source: `choice_view()` and the hint line `_choice_hint()` at `engine:259-321`, labels and the limit at `engine:53-55`. The card layout is in `scripts/ui/modal_layer.gd`. Tests: `test_oin79_*` in `tools/run_tests.gd`.

- **On the event card:** the portrait, title, category and body, then one button per choice. A choice with a skill check has a line under its label with the chance and the skill: `20% chance - uses Communication`. Then comes a hint line built from the effects of the choice's outcomes: `Rep`, `Stress`, `Energy` (energy and `next_morning_energy`), `Money`, `Tech Debt`, `Clout`, and skill names for XP (`hints.labels` and `skills` in `strings/en.json`). Other effects don't appear in the hint. A choice that uses the block starts the line with `Takes this turn`. A line too long for the button continues on a second one, always between two entries. Two hint lines is the limit, and the validator fails a choice that needs more. After each name comes what can happen to it:

  | Hint | Meaning |
  |---|---|
  | `Rep +` or `Rep -` | Rep goes up, or down. |
  | `Rep ?` | It could go either way: some outcomes raise it and some lower it. |
  | `Rep -?` or `Rep +?` | It might happen: only some outcomes touch it. Used only on choices **without** a skill check, because the check % already says the result isn't certain. |

  - **If/else outcomes:** only the branch that fits the player right now counts. "Demo what works" (`EV_DL_DEMO_DAY`) shows `Communication +  Rep +` with Communication 4 or more, and `Communication +  Rep -` below that. Like the skill check %, the hint is set when the card is queued. If the state changes while the card waits behind other cards, the hint can be out of date.
  - **An amount of exactly 0** counts as no change.
  - **At most 4 entries**, in the order the effects are written. If there are more, XP is dropped first, then other stats, starting from the last. Entries with a `?` are never dropped, so a choice with 5 or more of those would show them all. No shipped choice has more than 4 entries.
- **On the outcome card:** "You chose: <choice text>", the outcome `text`, and the actual change in energy, stress, money, rep, clout, debt and total XP.

## 5. When events appear

### 5.1 Order on a block start

Source: `on_block_start()` at `engine:74-89` and `_due_this_morning()` at `engine:100-124`, called from `sim:607` for each work block. The evening is a separate stage (`sim:615-618`).

Events are considered at the start of each **work block** (morning, midday and afternoon on weekdays). They never roll in the evening, at the weekend, or on skipped days (PTO, sick days, conferences, burnout leave).

At the start of the **morning** block:
1. **Calendar events:** if you're employed, `EV_MTG_ALL_HANDS`, `EV_PERF_SELF_REVIEW` and `EV_DL_DEMO_DAY` are each shown if eligible (§5.2). This list is in code (`SCHEDULED_DAY_EVENTS`).
2. **Chains due today** (§6). Later story cards keep to quiet days: none shows on a morning with a calendar card, and at most one a morning (§6.1).

At the start of **every** work block:

3. **The random roll** (§5.3).

The standup shows before all of these. Its "Meetings today" counts the booked meeting turns plus every calendar event and chained card that will show today with the category `meeting`, such as `EV_MTG_ALL_HANDS` (`Sim.standup_meetings()`, OIN-248). A random `meeting` card isn't known yet at the standup, so it isn't counted.

Cards queue in that order. On-call pages and the counter-offer jump to the front of the queue, and so does an event forced from the debug menu. Every other event joins the back, including the burnout warning and the quarterly layoff.

### 5.2 Eligibility

Source: `eligible()` at `engine:215-225`, and `push_event()` at `engine:237-256`, which starts the cooldown, counts the limit and records `seen_events`.

An event is eligible when it isn't on cooldown, hasn't hit its `limit` for the current period, and all its `conditions` pass. Showing an event starts its cooldown and adds one to its limit count. That happens however it was triggered, chains and debug included.

### 5.3 The random roll

Source: `_random_roll()` at `engine:127-139` (the daily flag is reset at `sim:515`), `pick_random()` at `engine:142-168`, and `event_weight()` at `engine:171-180`.

**Limit periods** (`period_key()` at `engine:228-234`). A new count starts when the key changes (`engine:242-249`):

| `per` | Count resets | Key |
|---|---|---|
| `sprint` | each sprint | `s<sprint_abs>` |
| `quarter` | each quarter | `q<quarter_abs>` |
| `year` | each year | `y<year>` |
| `employer` | each time you join, rejoins included | `e<employer_id><joined_day>` |
| `game` | never | `game` |

- **No random event on a day that shows a later story card** (§6.1, OIN-245).
- At most **one random event per day**. The cap is fixed in the engine and isn't tunable: `balance.json` has no key for it. To make random events rarer or more common, change `events.roll_p`. Scheduled, chained and code-triggered events don't count towards the cap and aren't stopped by it.
- No random events on your first day at an employer.
- Each block, the chance that a random event happens at all is `events.roll_p` (0.18).
- If one happens, it's picked from every eligible event with `scheduled: false`, in proportion to its weight × the employer's `tag_weights` for each of its tags.
- While unemployed, only events tagged `home` can be picked (today only `EV_JOB_RECRUITER`).

### 5.4 Events triggered by code

These are `scheduled: true` and are pushed by `sim.gd`:

Source: `SCHEDULED_DAY_EVENTS` at `engine:33`, listed by `CareerPath.planned_events()` at `career_path:148-149` and tried at `engine:79-81` through `try_scheduled()` at `engine:207-212`, which checks eligibility. Burnout warning `career_path:137`, tried at `sim:740-741`. Layoff `career_model:42` (`try_scheduled`) and `sim:909`. On-call `work_week:86` and `sim:933`. Counter-offer `job_market:204`. `push_event()` skips eligibility, and so does `debug_force_event()` at `sim:883-886`.

| Event | Trigger | Checks eligibility? |
|---|---|---|
| `EV_WB_BURNOUT_WARNING` | End of a block, employed, stress ≥ `stress.warning_at` | Yes. Its `stress_gte` must equal `stress.warning_at` (the validator checks this). |
| `EV_ONCALL_PAGE_3AM` / `EV_ONCALL_MINOR` | The on-call night roll at the end of a day | No: shown whenever the roll hits |
| `EV_JOB_COUNTER_OFFER` | Accepting a job offer, when a counter-offer is allowed and the `jobs.counter_chance` roll hits | No |
| `EV_TEAM_LAYOFF` | The quarterly layoff roll (employer `layoff_chance`) | Yes |
| `EV_MTG_ALL_HANDS`, `EV_PERF_SELF_REVIEW`, `EV_DL_DEMO_DAY` | Every morning (§5.1). Their `conditions` (`quarter_day`, `sprint_day`) decide the day. | Yes |

`EV_LRN_EARLY_EXPERT` and `EV_ONCALL_POSTMORTEM` are scheduled events that only appear through chains.

A new scheduled event needs a trigger: a chain from another event, or a code change (talk to the events engineer). A scheduled event that nothing can start never appears, so the validator rejects it (`validator:98-111`). The events that code fires are listed in `EventEngine.CODE_FIRED_EVENTS` (`engine:43-44`). A new trigger in code goes in that list too.

## 6. Chains

Source: queued by the `chain` effect at `engine:551`, then picked by `_due_this_morning()` at `engine:100-124` and fired at `engine:74-89`. Only `check_conditions()` is checked, not `eligible()`. The validator checks the target exists at `validator:680-687`.

A chain makes another event appear later:
```json
"chain": { "event_id": "EV_ONCALL_POSTMORTEM", "delay_days": 1 }
```
- `delay_days` is a whole number, 1 or more, and defaults to 1. On the morning of day (today + `delay_days`) or later, the chained event is shown **if its `conditions` pass**. If they don't, the chain is **dropped** and isn't retried. A later story card can wait a few mornings longer (§6.1).
- Chains ignore the target's cooldown and limit, but still start them. They don't count towards the one-random-per-day cap.
- Mark chain targets `scheduled: true` so they don't also roll at random.
- The target must exist (the validator checks).
- To branch a chain on chance, put the `chain` effect in only some outcomes. `EV_LRN_SHINY_FRAMEWORK` chains to `EV_LRN_EARLY_EXPERT` 50% of the time.
- For story state that lasts longer, or that several events read, use flags (§8.2).

### 6.1 Stories

`data/events/stories.json` holds stories told over two or three cards (OIN-183 and OIN-186, from the approved OIN-159 plan). IDs are `EV_STY_<STORY>_<STEP>` and flags are `sty_<story>_<word>`. The pattern for a new one:

- **First card:** a random event (`scheduled: false`, weight 25) with `"limit": {"per": "game", "count": 1}`. It waits for the story clock: every outcome of `EV_STY_PLANT_ARRIVES` sets the flag `sty_clock`, and later stories start with `"days_since_flag_gte": {"sty_clock": N}`.
- **Later cards:** `scheduled: true`, reached by `chain`. Each one has `days_at_employer_gte` set to **all the story's chain delays so far + 1**. For delays of 7 and then 20 days, that's 8 and then 28. If the player loses or changes their job, the chain is dropped and the story ends quietly.
- **The plant story is the exception.** Its cards weigh 60 and 30, and its second card (`EV_STY_PLANT_NOTE`) is a random card that waits for `sty_clock`, not a chained one.
- **Odessa's photo is the other exception.** `EV_STY_ODE_PHOTO` has no `days_at_employer_gte`, so it reaches the player at a new job or with no job. A card like that can't use `rep`, `add_task` or `force_evening`.
- **A story about the next level** needs `"level_max": 3` on every card, not only the first, because the player can reach level 4 partway (`EV_STY_PACKET_*`).
- **Time in card text:** chain delays and `days_since_flag_gte` count workdays, and a game week is 5 of them. So 5 is a week and about 20 is a month. If a card's text mentions time, it has to match.
- **Later cards keep to quiet days (OIN-245).** A due story card waits until the next morning if today has a calendar card (§5.1), or if another story card is due and has waited longer. No random card shows on the day it appears. Its conditions are checked again each morning, and it's dropped at once if they fail. This is for every event whose ID starts with `EV_STY_` and that a chain brings (`is_story_card()`). Other chains don't wait.
- **Don't promise an exact day in card text.** A card can come a few days after its `delay_days`. "Two weeks later" is fine, "tomorrow" or "on Friday" isn't.
- **Days away** delay a due card until the player is back. They don't count as days at the employer, so a story that starts in someone's first days at a job can be dropped after a long leave.
- **Earlier choices:** a card's body can't change with a flag. So the body has to be true after every choice that leads to it (`EV_STY_DUCK_MISSING` follows keeping the duck, lending it and refusing it). If that isn't enough, set a flag, then read it in the next card's if/else outcomes, or chain to a separate card for each choice (`EV_STY_HACK_DEMO_*`, `EV_STY_MIG_LEAD` / `_SUPPORT` / `_WAIT`). Separate cards are also the way to go when a choice needs a random chance that depends on an earlier choice, because one branch can't mix `chance` with `if`/`else` (`EV_STY_VISIT_DAY` and `EV_STY_VISIT_DAY_BACKUP`).
- **`task_rushed` marks the task the player is on now**, not one added by `add_task` on the same card. To make an added task costly, put the cost on a later card.
- **Remind the player** who and what the story is about in every later card. Weeks pass, and several stories run at once.

## 7. Effects

`effects` is an object. Each key applies in turn. Numbers are added unless the table says otherwise. The validator checks every value and every key inside an object against the tables below (OIN-78), and every amount against the limits in §7.5 (OIN-161).

Source: key list `engine:18-24`, checked at `validator:517-687`. Implemented in `apply_effects()` at `engine:451-554`, one `match` arm per key. An unknown key only logs a warning at runtime (`engine:553-554`). Nested effects run from `action_tray:272-274` (`forced_blocks.then`), `sprint_model:134-135` (`on_complete`) and `career_model:18-20` (`on_quarter_end_unfinished`). In all three the context has no `follow` list, which is why `open_screen` does nothing there (`engine:544`).

### 7.1 Stats

Source: `engine:457-467`. `xp` is checked at `validator:587-593`.

| Key | Value | Effect |
|---|---|---|
| `energy` | number | Add to energy (clamped by the game). |
| `stress` | number | Add to stress. |
| `money` | number | Add to money. |
| `rep` | number | Add to reputation. |
| `clout` | number | Add to clout. |
| `debt` | number | Add to team debt. |
| `xp` | object `{skill: amount}` | Add XP to each skill (`cod`, `dbg`, `arc`, `com`, `ldr`). |
| `next_morning_energy` | number | Add to tomorrow morning's energy. |
| `set_next_morning_energy` | number 0-100 | Set tomorrow morning's energy to this value. |

### 7.2 Tasks and work

Source: task effects `engine:468-501`. `add_task` `engine:483`, `sprint_model:447-461`, validated at `validator:594-596, 614-630`. `swap_task_out` `engine:557-563`. Quarter counters `engine:529-535`.

| Key | Value | Effect |
|---|---|---|
| `task_progress` | number | Add this many points of progress to the active task. |
| `task_rushed` | `true` | Mark the active task as rushed. |
| `task_efficiency_mult` | number above 0 | Multiply the active task's efficiency, for example `1.2`. |
| `bug_chance_next` | number | Add to the bug chance of the next finished task (`-0.1` = 10 points less likely). |
| `add_task` | object (below) | Add a task. |
| `remove_active_task` | `true` | Remove the active task and take its points out of the sprint commitment. |
| `swap_task_out` | `true` | Turn the first unstarted sprint task that isn't a hotfix or the staff project into "Benji's sharing ask" (a feature), so the commitment stays the same. The backlog isn't looked at. The title is `events.sharing_ask_title` in `strings/en.json`; keep it within 30 characters, like other task titles. |
| `complete_hotfix` | `true` | Finish the first open hotfix. |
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
| `points` | int, 1 or more | **required** | Size. |
| `title_key` | string | random title for the type, not one already in the sprint or backlog unless all are | Despite the name, this is the **literal title**, not a strings key. Cap 30 chars. |
| `committed` | bool | `false` | `true` and a sprint is running: added to the sprint, with its points added to the commitment. Otherwise it goes to the backlog for the next planning. |
| `hotfix` | bool | `false` | Make it a hotfix. |
| `delivery_mult` | number above 0 | `1.0` | Multiplier on how much its points count towards delivery. |
| `on_complete` | effects object | none | Applied when the task is finished. |
| `on_quarter_end_unfinished` | effects object | none | Applied at quarter end if it's still unfinished. |

Nested effects (`on_complete`, `on_quarter_end_unfinished`, `forced_blocks.then`) are validated like normal effects, except that `open_screen` does nothing inside them, so the validator rejects it there.

### 7.3 Time and schedule

Source: `engine:502-514`. `skip_days` `engine:503-504`, its kinds `engine:31`, titles `away` in `data/strings/en.json`, start and length `time_off:50-61`. `force_evening` actions `engine:32`, validated at `validator:659-677`. `forced_blocks` `engine:566-587`, paid or missed in `action_tray:263-295`, every morning from `sim:681`. Meetings `engine:590-612`. `modifier` `engine:522-528`. Only `modifier_mult("efficiency")` reads modifiers (`sim:388-392`, `sprint_model:72`). Modifier expiry `sim:704-707`. `extra_oncall_week` `engine:536-538`.

| Key | Value | Effect |
|---|---|---|
| `skip_blocks` | `1` | Use up the current block. It can't skip more than that one. |
| `skip_days` | `{"n": int, "start": "today" or "tomorrow", "kind": str}` | Skip *n* days, starting with the rest of today or tomorrow (default tomorrow). `kind` sets the title of the away screen: `"pto"` (default) "Day off", `"conference"` "At the conference", `"sick"` "Sick day". The away screen only shows on full days off. With `"start": "today"` the rest of today counts as the first day and has no away screen, so `n: 1` never shows one (gap G28). |
| `force_evening` | string, or object | Tonight's evening action is fixed. String: `"overtime"`, `"study"`, `"hang_out"`, `"resume"` or `"go_home"`. Object: `{"action": ..., "free": bool, "skill": "<skill>", "xp": number}`. `free: true` makes `hang_out` cost nothing. `skill` and `xp` set what `study` trains and how much XP it gives. The other actions ignore these keys, so the validator rejects them there. |
| `forced_blocks` | `{"action": str, "count": int, "within_days": int, "then": effects}` | Book `count` blocks within the next `within_days` days for a fixed action, avoiding meetings. Only `"help"` is allowed: the other actions never count as done, so `then` would never be applied. A session is missed when the player can't use its turn: a day away, an interview on the same turn, or an event that uses it up. Once none are left: **if the player attended at least one, all of `then` is applied** and the toast "Help sessions done!" shows (`events.buddy_toast` in `strings/en.json`), whichever event booked them. If they attended none, nothing is applied and the toast "Help sessions over. Your calendar never lined up with theirs. Maybe next time." shows (`events.sessions_missed_toast`). This happens right after the last session, or the next morning if the last one was missed (OIN-217). If the player loses or changes their job first, the booked blocks and `then` are cleared and nothing is paid (`_clear_booked_sessions()` in `career_model`, OIN-216). |
| `consume_weekend_block` | int 1-2 | Take that many blocks from next weekend. |
| `meeting_to_action` | `true` | If this block is a meeting, it becomes a work block. Otherwise one of today's meetings is cancelled. |
| `meeting_also_code` | number above 0 | Until the end of the week, meetings also make this fraction of normal coding progress. |
| `meetings_per_week_delta` | `{"value": int, "days": int}` | Change the meeting load by `value` for `days` days. `days: -1` = permanent. A negative value also cancels the next upcoming meeting. |
| `modifier` | `{"id": str, "stat": str, "mult": number, "days": int}` | A timed multiplier for `days` days, default 1, including today. Only `"stat": "efficiency"` with a `mult` above 0 is built. The validator rejects other stats, and `add`, as not implemented (gap G16). |
| `extra_oncall_week` | `true` | You're on call next week as well. |

### 7.4 Career and story

Source: flags `engine:453, 515-521`, with `set_flag` at `sim:380-381` and expiry at `sim:700-702`. `salary_mult` and `threshold_mod` `engine:539-542`. `open_screen` `engine:543-545`. `state` `engine:30, 546-550`, validated at `validator:585`. `chain` `engine:551`. `hook` `engine:29, 552, 615-622`, validated at `validator:586`.

| Key | Value | Effect |
|---|---|---|
| `set_flags` | array of names | Set the flags (§8.2). |
| `clear_flags` | array of names | Clear the flags. |
| `expires_days` | int, 1 or more | The flags set by `set_flags` **in the same effects object** expire after this many days. Without it, flags don't expire. It needs a `set_flags` next to it. |
| `salary_mult` | number above 0 | Multiply your salary. |
| `threshold_mod` | number | Boost one existing Job Board card: an unapplied card that isn't your employer, isn't the unemployed lower-level card and isn't already boosted. It is marked "via recruiter" and its interview threshold modifier becomes `max(current, number)`, so it doesn't stack. No card is ever added. If no card qualifies, a toast (`jobs.recruiter_nothing_new`) shows instead. |
| `open_screen` | `"job_board"` | Open the job board after the outcome card. No other screen is built. |
| `state` | `"layoff"`, `"counter_accepted"` or `"switch_proceeds"` | Run a named career transition in code (§8.3). |
| `chain` | `{"event_id": str, "delay_days": int}` | See §6. |
| `hook` | string | Run a named effect written in code (§8.1). |

### 7.5 Limits on amounts

Source: `validator:125-136` (loading the table) and `validator:538-557` (the check). Tests: the `OIN-161` cases in `tools/tests/fixtures/broken_events.json`, and `test_every_number_has_a_limit` in `tools/tests/event_validator_test.gd`.

Every number in `effects` must be inside its limit, so an event can't pay $50,000 for petting the cat. The limits are in `data/balance.json`, in `events.effect_limits`, as `"effect": [lowest, highest]`. Both ends are allowed. **The Game Designer owns the values**, and changing one needs no code and no test edits, as long as the shipped events still fit. Only the validator reads them: the game never clamps to them.

- Amounts inside an object use a dot: `add_task.points`, `skip_days.n`. One `xp` limit covers each skill separately.
- **Effects that run later** (`on_complete`, `on_quarter_end_unfinished`, `then`) use the same limits, unless the table has a `later.` entry. `later.xp` and `later.debt` allow more, because the player has to do the work first.
- `meetings_per_week_delta.days` starts at -1 because -1 means permanent.
- The limits are on top of the tables above. A limit can't allow something the engine doesn't support, such as `skip_blocks: 2`.
- A number with no limit fails the check. A new numeric effect needs a line in the table, and one in `limits` in `tools/tests/fixtures/broken_events.json`, which the validator's own tests use.

| Effect | Limit | Used today | Effect | Limit | Used today |
|---|---|---|---|---|---|
| `energy` | -15 to 10 | -15 to 5 | `skip_blocks` | 1 | 1 |
| `stress` | -30 to 20 | -25 to 15 | `skip_days.n` | 1 to 3 | 1 to 2 |
| `money` | -450 to 450 | -60 to 200 | `consume_weekend_block` | 1 to 2 | 1 |
| `rep` | -12 to 8 | -10 to 6 | `force_evening.xp` | 5 to 35 | 25 |
| `clout` | -5 to 10 | 1 to 8 | `forced_blocks.count` | 1 to 4 | 1 to 4 |
| `debt` | -12 to 8 | -8 to 6 | `forced_blocks.within_days` | 1 to 15 | 5 to 10 |
| `later.debt` | -20 to 8 | -15 | `meeting_also_code` | 0.25 to 0.75 | 0.5 |
| `xp`, per skill | 1 to 50 | 5 to 40 | `meetings_per_week_delta.value` | -2 to 2 | -1 |
| `later.xp`, per skill | 1 to 75 | 10 to 60 | `meetings_per_week_delta.days` | -1 to 15 | -1 and 10 |
| `next_morning_energy` | -35 to 10 | -30 to -5 | `perf_bonus` | -6 to 8 | 2 to 6 |
| `set_next_morning_energy` | 20 to 100 | 40 | `collab` | 1 to 4 | 1 to 3 |
| `task_progress` | 0.5 to 3 | 1 to 2 | `reviews` | 1 to 3 | 1 to 2 |
| `task_efficiency_mult` | 0.7 to 1.3 | 1.2 | `incidents_caused` | 1 to 2 | 1 |
| `bug_chance_next` | -0.2 to 0.2 | -0.1 to 0.05 | `escaped_bugs` | 0.5 to 2 | never |
| `add_task.points` | 1 to 13 | 2 to 13 | `escaped_bugs_team` | 0.5 to 2 | 1 |
| `add_task.delivery_mult` | 0.5 to 2 | 1.5 | `salary_mult` | 0.9 to 1.15 | 1.1 |
| `bonus_blocks.count` | 1 to 3 | 2 | `threshold_mod` | 1 to 8 | 5 |
| `bonus_blocks.eff_mult` | 0.5 to 1 | 0.8 | `expires_days` | 1 to 90 | 60 |
| `modifier.mult` | 0.5 to 1.2 | 0.6 to 1.1 | `chain.delay_days` | 1 to 25 | 1 to 25 |
| `modifier.days` | 1 to 15 | 1 to 10 | | | |

"Used today" was measured in the 96 events after OIN-186. If this table and `balance.json` disagree, `balance.json` is right.

**Where the `money` limit comes from.** Take-home pay is salary ÷ 52 × `pay.take_home` a week. The lowest is $942 (L1 at Pebblebyte: $80,000 × 0.85 ÷ 52 × 0.72), and $450 is about half of it. So one event can't be worth a week of normal work at any level or employer. `test_money_limit_against_pay` fails if the limit ever goes above a full week of the lowest pay.

## 8. Hooks, flags and states

### 8.1 Hooks
A hook is a named piece of logic in code, for when the data can't express a rule. To add one, ask the events engineer.

Source: condition hooks `engine:28`, `career_path:204-211`, effect hooks `engine:29, 615-622`. Flags the simulation reads by name: `mentor` `sim:346`, `sprint_model:261, 374`, `heisenbug_open` `work_week:72`, `resume_ready` `job_market:25, 45`. States `engine:546-550`.

| Kind | Name | What it does |
|---|---|---|
| condition | `theo_oncall_next_week` | You're at least `oncall.unlock_level`, not on call this week, and not on call next week. |
| effect | `mentor` | Sets the `mentor` flag and shows "Odessa is now your mentor." (`events.mentor_toast` in `strings/en.json`). |
| effect | `flaky_retry` | For `flaky_retry.days` days, up to `flaky_retry.blocks` work blocks can lose progress (`balance.json` `flaky_retry`). |

### 8.2 Flags
Flags are named story markers in the save. Each records the day it was set, plus an optional expiry. Any name is allowed (use `snake_case`). These have meaning in code as well:

| Flag | Set by | Read by |
|---|---|---|
| `mentor` | the `mentor` hook | Code: bonus XP (`xp.mentor_bonus`), a mentor meeting each sprint, and sprint-review XP for your lowest skill. Also `EV_LRN_MENTOR` (`flags_none`). Cleared on promotion to L3 or higher. |
| `flight_risk` | Code: the `counter_accepted` state | Code: no more counter-offers while it's set. Cleared when you switch employer. **Don't reuse this name in content:** setting it turns off counter-offers. |
| `heisenbug_open` | `EV_BUG_HEISENBUG` | Code: raises the on-call incident chance. Cleared by the next incident. |
| `resume_ready` | `EV_TEAM_REORG_RUMOR` (expires in 60 days) | Code: a better interview score, shown on the job board. |
| `shortcut_taken` | `EV_DL_SHORTCUT` | `EV_DEBT_COMES_DUE` (`days_since_flag_gte` 14) |
| `theo_owes` | `EV_ONCALL_SWAP` | `EV_TEAM_FAVOR_RETURNED` (`flags_all`) |
| `sty_clock` | Every outcome of `EV_STY_PLANT_ARRIVES` | The first card of every later story (`days_since_flag_gte`, §6.1) |
| `sty_plant_*`, `sty_rin_*`, `sty_mentee_soft`, `sty_letters_*`, `sty_hack_*`, `sty_null_search`, `sty_bakery_*`, `sty_mig_*`, `sty_bet_small`, `sty_g_ask`, `sty_a11y_*`, `sty_callum_*`, `sty_ode_*`, `sty_packet_help`, `sty_hacker_*` | A choice in that story | That story's next cards (`flags_all` in if/else outcomes) |

The validator checks that every flag that's read is set somewhere, and the other way round (`validator:77-88`). The first four rows, which code reads or sets, are listed in `EventEngine.CODE_FLAGS` (`engine:45-51`). Names in `clear_flags` aren't cross-checked (gap G26).

### 8.3 States
| State | Effect |
|---|---|
| `layoff` | You're laid off (severance and the unemployment flow). |
| `counter_accepted` | Cancels the pending switch. You stay. Sets the `flight_risk` flag. |
| `switch_proceeds` | Accepts the pending offer and switches employer. |

## 9. Portraits

Source: `engine:26`, validated at `validator:226-227`. Art mapping `scripts/ui/ui_kit.gd:29`.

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
| `pager` | The pager | The pager icon |
| `?` | Unknown | A "?" |

These are placeholders until the 48×48 portrait set lands (README "Known gaps"). The roles above are inferred from the event text. The Game Designer owns the cast. A new portrait needs a code change in two places (`EventEngine.PORTRAITS` and `UIKit.PORTRAIT_SHEETS`) and is announced on the PR.

## 10. Text: caps, glyphs and icons

Source: glyphs `validator:17`, icons `validator:20`, the check itself `validator:177-193`, which caps apply where `validator:69, 224-225, 275, 373, 624, 699`. Icon art `scripts/ui/ui_kit.gd:17`.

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

**Icons.** `[i:name]` puts a small icon inline, for example `"[i:pager] Checkout error rate: 40%."`. Icons only render in the **event body** and **outcome text**. In event titles, choice labels and task titles the tag would show up as literal text, so the validator rejects it. Names that have art: `money`, `energy`, `calendar`, `code`, `social`, `heart`, `star`, `check`, `rep` (Reputation), `stress` (Stress) and `pager` (on call). These use another icon's art for now: `coin` (money) and `tooth` (calendar). Any other name fails validation. To add an icon, add it to `UIKit.ICON_FILES` and to `ICONS` in the validator. A test keeps the two lists the same.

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
- **Choice 1** is a debugging check at difficulty 3, so a player with Debugging 3 sees `50% chance - uses Debugging`. It uses the block. Both branches have a single outcome. Success: rep +5 and 25 Debugging XP. Fail: rep +2, 15 XP, and a 2-point bug task in the backlog. Either way the evening is forced to overtime.
- **Choice 2** has a single outcome with no chance: always rep +1, 10 Communication XP and the same backlog task. It doesn't use the block.
- **Choice 3** is a chance list (0.4 + 0.6 = 1.0). Both outcomes take stress down by 3. The 40% one costs 6 rep.
- **Hints:** choice 1 shows `Takes this turn  Rep +  Debugging +`, choice 3 shows `Stress -  Rep -?`, because rep only drops 40% of the time.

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
godot --headless --script res://tools/tests/event_validator_test.gd   # only if you change the validator: each rule against a broken event
godot --headless --script res://tools/run_tests.gd             # forces every event x every choice, plus the rest of the suite
godot --headless --script res://tools/run_bot.gd -- --seeds 10 --days 120 --roundtrip
```
CI runs all four on every push (`.github/workflows/ci.yml`), and a PR must pass them all. If the change affects balance, attach a bot table (`--seeds 100 --days 360`) to the PR (ARCHITECTURE.md §9).

### 12.2 What the validator catches, and what it misses

The validator fails CI with exit code 1 on any error (`tools/validate_events.gd:22-25`). `tools/tests/event_validator_test.gd` tests it in CI (OIN-77, OIN-78). It takes a valid event, breaks one thing at a time using the cases in `tools/tests/fixtures/broken_events.json`, and expects exactly the listed errors. Every rule is covered. A new rule needs a case there, and a new condition or effect key fails until the validator checks its value.

The command also fails if any script error happens while the content loads or is checked. That covers broken content no rule expects (G25).

The "missed" table comes from throwaway probe events and from reading the code (OIN-49, OIN-75, OIN-77, OIN-78).

**Caught today**

| Authoring mistake | Error printed | Source |
|---|---|---|
| Unknown key in an event, choice, `check`, `result`, outcome, condition, effect or an object inside an effect, for example `level_minimum` or `reputation` | `conditions: unknown key 'level_minimum'` | `validator:158-161, 165-173`, used throughout |
| Missing `id`, `category`, `title`, `text`, `portrait` (G8) or `choices` | `missing 'portrait'` | `validator:215-217` |
| Duplicate event ID, in any file | `duplicate event id EV_BUG_LOG_SPAM` | `data.gd:35-36`, reported at `validator:50` |
| Text over its cap, a glyph the font doesn't have, emoji, an `[i:]` icon with no art (G9) | `title: glyph '(' is missing from the Desk 9 font` | `validator:177-193` |
| An icon tag in an event title, choice label or task title (G9) | `title: icon tag 'pager' would show as plain text...` | `validator:183-184` |
| Unknown portrait | `unknown portrait "..."` | `validator:226-227` |
| `limit` with a bad shape, an unknown `per`, or a missing or zero `count` | `limit: missing 'count'` | `validator:262-266` |
| Random event with no weight and no formula | `random event with zero weight` | `validator:251-252` |
| **A missing cooldown**: a random event with neither `cooldown_days` nor `limit`, unless it's in `NO_COOLDOWN_NEEDED` (G13) | `random event with no cooldown_days and no limit, so it could show every day` | `validator:253-257` |
| `weight`, `cooldown_days`, `scheduled` or `uses_block` of the wrong type | `cooldown_days must be a whole number, 0 or more, got "10"` | `validator:247-254, 280` |
| 0 or more than 3 choices | `needs 1-3 choices` | `validator:235-236` |
| Two choices in one event with the same text | `choice2: same text as another choice: 'Address every one'` | `validator:276-279` |
| A choice whose hint needs more than 2 lines on its button (OIN-193) | `choice0: the hint needs 3 lines and the button has room for 2...` | `validator:702-717` |
| **Bad skill name in a `check`**, or a missing or bad `difficulty` | `choice0.check: skill must be one of cod, dbg, arc, com, ldr, got "debug"` | `validator:289-293` |
| `check` without both result branches, or no `check` and no `outcomes` | `check needs result.success and result.fail`, `missing outcomes` | `validator:284-287, 296-301` |
| A choice with both `check` and `outcomes`, or `result` without `check` (G5) | `has both check and outcomes, so the outcomes are never used` | `validator:282-283, 294-295` |
| Empty branch | `no outcomes` | `validator:356-358` |
| **Outcome chances that don't add up to 1.0**, or a chance that isn't above 0 and up to 1 | `choice0.fail: chances sum to 0.900, not 1.0` | `validator:374-380, 396-397` |
| Several outcomes with neither chances nor if/else | `several outcomes but no chance or if/else` | `validator:401-402` |
| Chance and if/else outcomes mixed in one branch, or one outcome with none of them (G6) | `mixes chance and if/else outcomes, so the chances are ignored`, `has no chance, if or else, so it's never picked` | `validator:394-400` |
| `if` without `else`, more than one `else`, or `else: false` | `choice1: if without else` | `validator:384-386, 403-406` |
| **Effect values of the wrong type or out of range**, and missing or bad values inside object effects: `"rep": "five"`, `add_task` with an unknown type, `skip_days` without `n`, `open_screen: "shop"` (G4) | `effects: rep must be a number, got "five"` | `validator:517-687` |
| **An amount outside its limit**, in direct effects or ones that run later, and a number with no limit (§7.5, OIN-161) | `choice0.outcome0.effects: money is 50000, but the limit is -450 to 450 (balance.json events.effect_limits 'money')`, `money has no limit, add 'money' to balance.json events.effect_limits` | `validator:538-557` |
| A limit that isn't `[lowest, highest]` | `balance.json events.effect_limits: rep must be [lowest, highest], got [5,-5]` | `validator:125-136` |
| Effect options the engine ignores: `expires_days` without `set_flags`, `open_screen` in effects that run later, `free` on `force_evening` without `hang_out`, `skill` or `xp` without `study` (G4) | `force_evening: xp only works with study` | `validator:533-536, 667-677` |
| On/off effects that aren't `true`, `skip_blocks` that isn't `1` (G14) | `task_rushed must be true, got false. Remove the key to turn it off` | `validator:489-491, 576-581` |
| `modifier.add`, or a `modifier.stat` other than `efficiency` (G16) | `stat "focus" is not implemented, only efficiency is...` | `validator:644-650` |
| **Dangling `chain` target** | `chain to unknown event 'EV_NOPE'` | `validator:683-685` |
| A condition value that's out of range or the wrong type: `weekday: 6`, `block: "evening"`, `tier: "enterprise"`, `active_task_type: "featur"`, `stress_gte: "40"`, a bad skill in `skill_gte` (G2) | `conditions: weekday must be a whole number from 1 to 5, got 6` | `validator:409-513` |
| **A flag that's read but never set**, or set but never read, in content or code (G3) | `reads flag 'mentr', but nothing sets it`, `sets flag 'leftover', but nothing reads it` | `validator:77-88` |
| A `weight_formula` that doesn't parse, uses an unknown name, doesn't always give a number, or is never above 0 (G7) | `weight_formula 'clout +' doesn't parse: Expected expression.` | `validator:317-349` |
| Unknown `category` or tag (G10) | `unknown tag "chaoss" (known: home, chaos, process)` | `validator:221-223, 304-313` |
| An ID that isn't `EV_` plus capitals, digits and `_` (G10) | `id must look like EV_FAMILY_NAME (capitals, digits and _)` | `validator:218-220` |
| Removing an event that code uses by ID (G11) | `EV_ONCALL_MINOR: used by code, but missing from data/events` | `validator:91-94` |
| **A `scheduled` event that nothing can start**: no code fires it, and no event that can appear chains to it (G11) | `scheduled, but no code fires it and no event that can appear chains to it` | `validator:98-111` |
| `limit.per: "flag"` (G1) | `limit.per 'flag' is not implemented yet (GDD 3.10)...` | `validator:260-261` |
| Unknown condition hook, effect hook, `state` or `force_evening` action | `unknown condition hook 'nope'`, `state must be one of ...` | `validator:440-442, 585-586, 659-666` |
| `EV_WB_BURNOUT_WARNING.stress_gte` that doesn't match `stress.warning_at`, or `EV_ONCALL_SWAP.level_min` that doesn't match `oncall.unlock_level` (G20) | `conditions.level_min (2) must equal balance.json oncall.unlock_level (3)` | `validator:65-66, 114-121` |
| JSON of the wrong shape: a number where a choice should be, `"chain": "EV_X"`, a file without an `events` list (G25) | `chain: must be an object with event_id, got "EV_X"` | `validator:165-173, 199-204, 231-234, 270-273, 352-371, 517-520` |
| An entry in `events` that isn't an object, or has no `id` (OIN-80). The loader stops there, so expect a SCRIPT ERROR and follow-on errors too. Fix this one first | `bugs.json: events[0] must be an object with an id, got 5` | `validator:205-208` |
| Broken content that no rule expects (G25) | `1 script error(s) while checking, see SCRIPT ERROR above...` | `tools/validate_events.gd:19-20` |

**Missed today** (the validator reports 0 errors for all of these)

| Authoring mistake | What happens in the game | Gap |
|---|---|---|
| A choice with no `text` | The card can't open. `run_tests.gd` does fail on it | G24 |
| A misspelt name in `clear_flags` | The flag is never cleared, so an event that clears its own trigger keeps firing | G26 |
| Conditions that are valid one by one but can't all be true, or a threshold a stat can't reach: `level_min` above `level_max`, `stress_gte: 150` | Never eligible | G27 |
| A duplicate ID's *first* copy | Never validated, because only the second copy is kept | G12 |


### 12.3 Playing your event
In a debug build, triple-tap the calendar to open the debug menu, pick the event in the event list and force it. Forcing skips conditions, cooldowns and limits, so you also need to check that the conditions work in normal play.

`run_tests.gd` forces every event in `data/events/` and plays every choice twice with different seeds, so a new event is covered automatically. It then compares what was played with the event files, and fails if any event or choice was missed. It catches crashes, cards that don't resolve, and impossible stats. It doesn't check that the event ever fires in normal play. The bot run lists events that were `never seen`.

## 13. Adding a new condition, effect, hook, portrait or state
These need code, so they aren't designer changes. Follow ARCHITECTURE.md §6.2: add the key to the key list in `event_engine.gd`, implement it, teach the validator its value type (it fails on a key without one), give every number in it a limit in `balance.json` `events.effect_limits` (§7.5, it fails on a number without one), add a `run_tests.gd` case, update this guide, and mention it in the PR.

## 14. Known gaps

Found while writing this guide (OIN-49, with the CTO additions from OIN-51; G24 is from OIN-75, G25 to G27 from OIN-77 and G28 from OIN-80). The CTO triages from this list, and a gap is removed when it's fixed. Format: `ID | type | file:line | why it matters | touches sim.gd? | size`.

G24 was confirmed with a throwaway probe event (§12.2). The rest come from reading the code.

```
G12 | validator gap  | scripts/core/data.gd:35-38; tools/event_validator.gd:57-58 | duplicate IDs are reported, but event_order holds the ID twice and events[] keeps the second copy, so the validator checks the second copy twice and the first never. data.gd is "Shared, change with care" | n | S
G16 | engine feature | scripts/core/event_engine.gd:552-558; scripts/core/sim.gd:388-392; sprint_model.gd:72 | modifier.add is stored but never read, and only the efficiency stat is read. Since OIN-78 the validator rejects both as not implemented. Making them work needs sim.gd to read them, and waits until a design spec needs it | y | M
G18 | docs           | scripts/core/event_engine.gd:101-125 | a chain whose target fails its conditions on the due morning is dropped, with no retry and no log line. Chains ignore cooldown and limit. Documented in §6. It only needs engine work if a spec asks for a retry | n | S
G23 | content gap    | data/events/career.json | the EV_TEAM_* events (category team) are in career.json, which breaks the one-file-per-family rule. Moving them changes the roll order (§1), so the CTO and Game Designer should decide | n | S
G24 | validator gap  | tools/event_validator.gd:275 | a choice with no text passes the validator, because a missing text is checked as an empty string. The card then errors when it opens. run_tests.gd catches it, so CI does fail, but with a confusing message | n | S
G26 | validator gap  | tools/event_validator.gd:583 | clear_flags names aren't cross-checked. A typo leaves the flag set, so EV_DEBT_COMES_DUE and EV_TEAM_FAVOR_RETURNED, which rely on clearing their trigger, would keep firing | n | S
G27 | validator gap  | tools/event_validator.gd:420-465 | contradictory conditions (level_min above level_max, weekday outside weekday_in) and thresholds a stat can't reach (stress_gte 150) still make a dead event | n | S
G28 | content gap    | data/events/wellbeing.json EV_WB_SNIFFLES; scripts/core/career_model.gd:293-300 | the "Sick day" away screen never shows. EV_WB_SNIFFLES is the only event with kind "sick", and it skips 1 day starting today, which only uses up the rest of today. Fine if the outcome card is enough, otherwise it needs n: 2 or start: "tomorrow", which is a design call | n | S
```

G21 (queued cards resolved by choice position) was fixed in OIN-75. See §1.1. G1, G2, G3, G7, G10, G11 and G20 were fixed in OIN-77, and G4, G5, G6, G8, G9, G13, G14, G25 and the validator half of G16 in OIN-78. See §12.2. G19 (hints that hid mixed outcomes) was fixed in OIN-79. See §4.5. G15 (player-facing text in code), G17 (the unused `max_random_per_day` key) and G22 (the hard-coded event count) were fixed in OIN-80. See §7.3, §5.3 and §12.3.

**Needs `sim.gd` or a model script:** G16 only. Its efficiency read is in `sprint_model.gd`. Everything else lives in `event_engine.gd`, `event_validator.gd`, `run_tests.gd`, data or docs, plus `data.gd` for G12, which is a shared file and gets a small, announced PR.

**Not a gap:** in the 10-seed, 120-day bot run, `EV_JOB_COUNTER_OFFER` and `EV_CR_NEW_HIRE_PR` (L3+) are never seen. That's expected from their gates. No text, glyph or chance errors were found in the 41 shipped events.
