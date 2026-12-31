# Event authoring guide

Owner: Events and content (ARCHITECTURE.md §10). Written for OIN-19 / OIN-49 against `main` at v0.1.5.

This guide explains how to add or change an event in `data/events/*.json` without reading any code. It describes what the engine (`scripts/core/event_engine.gd`) and the validator (`tools/validate_events.gd`) do today. Where they behave oddly, that is noted inline and listed under [Known gaps](#14-known-gaps). If something here disagrees with the code, the code wins. Please raise it on a PR so this doc gets fixed.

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
- **Never rename or delete a shipped ID.** Saves store event IDs in cooldowns, limits, the seen-events list, queued chains and queued cards. Removing one needs a save migration (ARCHITECTURE.md §7).
- **Don't reorder or remove the choices of a shipped event.** A card that is queued in a save resolves by choice *index*, so a save made before the change would apply a different choice.

## 2. Event keys

Every key the engine reads. Any other key fails validation.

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

| Key | Type | Default | Meaning |
|---|---|---|---|
| `text` | string | **required** | Button label. Cap 28 chars. Icon tags don't render here (§10). |
| `uses_block` | bool | `false` | Picking this choice uses up the current block, so the player loses that block's action. The button shows "Uses block". |
| `check` | object | none | A skill check: `{"skill": "<skill>", "difficulty": <int>}`. Needs `result`. |
| `result` | object | none | With a check: `{"success": [outcomes], "fail": [outcomes]}`. Both branches are required. |
| `outcomes` | array | none | Without a check: the list of outcomes. Required when there's no `check`. |

If a choice has both `check` and `outcomes`, the `outcomes` are silently ignored. Don't do that.

### 4.2 Skill checks

Chance of success = `check_base + check_per_level × (skill level − difficulty)`, clamped to `[check_min, check_max]`. Today (`balance.json` `events`): 50% at equal level, ±10% per level of difference, never below 10% or above 95%. The button shows the skill, the difficulty and the current chance, for example `Fix it now  - Dbg 3 - 60%`. The outcome card stamps SUCCESS or FAIL.

### 4.3 Picking an outcome inside a branch

A branch is a choice's `outcomes`, or one of `result.success` / `result.fail`. The engine picks one outcome:

1. **One outcome with no `chance`:** always that one.
2. **Chance list:** every outcome has a `chance`, and the chances must add up to 1.0. One is picked at random by those chances.
3. **If/else list:** outcomes with `"if": {conditions}` are tried in order, and the first whose conditions pass wins. Otherwise the outcome with `"else": true` is used. An `if` needs an `else` in the same branch. The conditions are checked when the player taps the choice, not when the card opened.

Don't mix chance and if/else outcomes in one branch. When any outcome has `if` or `else`, the engine ignores every `chance` in that branch.

### 4.4 Outcome keys

| Key | Type | Default | Meaning |
|---|---|---|---|
| `chance` | number 0-1 | none | Probability, for chance lists. |
| `if` | conditions object | none | See §4.3. |
| `else` | bool | none | See §4.3. |
| `text` | string | `""` | Shown on the outcome card. Cap 100 chars. Icon tags allowed. |
| `effects` | object | `{}` | What happens (§7). `{}` = nothing. |

### 4.5 What the player sees

- **On the event card:** the portrait, title, category and body, then one button per choice. Under each label is a hint line built from the effects of **all** the choice's outcomes: `Rep`, `S` (stress), `E` (energy and `next_morning_energy`), `$`, `Debt`, `Clout`, and skill short names for XP, each with `+` or `-`, at most 4. When outcomes disagree (one gives rep +3, another rep -2), the hint shows the sign of the first one listed. Other effects don't appear in the hint.
- **On the outcome card:** "You: <choice text>", the outcome `text`, and the actual change in energy, stress, money, rep, clout, debt and total XP.

## 5. When events appear

### 5.1 Order on a block start

Events are considered at the start of each **work block** (morning, midday and afternoon on weekdays). They never roll in the evening, at the weekend, or on skipped days (PTO, sick days, conferences, burnout leave).

At the start of the **morning** block:
1. **Calendar events:** if you're employed, `EV_MTG_ALL_HANDS`, `EV_PERF_SELF_REVIEW` and `EV_DL_DEMO_DAY` are each shown if eligible (§5.2). This list is in code (`SCHEDULED_DAY_EVENTS`).
2. **Chains due today** (§6).

At the start of **every** work block:

3. **The random roll** (§5.3).

Cards queue in that order. Cards that `sim.gd` triggers (on-call pages, the counter-offer, the layoff) jump to the front of the queue.

### 5.2 Eligibility

An event is eligible when it isn't on cooldown, hasn't hit its `limit` for the current period, and all its `conditions` pass. Showing an event starts its cooldown and adds one to its limit count. That happens however it was triggered, chains and debug included.

### 5.3 The random roll

- At most **one random event per day**. Scheduled, chained and code-triggered events don't count towards this and aren't stopped by it.
- No random events on your first 2 days at an employer.
- Each block, the chance that a random event happens at all is `events.roll_p` (0.18).
- If one happens, it's picked from every eligible event with `scheduled: false`, in proportion to its weight × the employer's `tag_weights` for each of its tags.
- While unemployed, only events tagged `home` can be picked (today only `EV_JOB_RECRUITER`).

### 5.4 Events triggered by code

These are `scheduled: true` and are pushed by `sim.gd`:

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

### 7.1 Stats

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

| Key | Value | Effect |
|---|---|---|
| `task_progress` | number | Add this many points of progress to the active task. |
| `task_rushed` | any (use `true`) | Mark the active task as rushed. |
| `task_efficiency_mult` | number | Multiply the active task's efficiency, for example `1.2`. |
| `bug_chance_next` | number | Add to the bug chance of the next finished task (`-0.1` = 10 points less likely). |
| `add_task` | object (below) | Add a task. |
| `remove_active_task` | any (use `true`) | Remove the active task and take its points out of the sprint commitment. |
| `swap_task_out` | any (use `true`) | Turn the first unstarted, non-hotfix task into "Benji's sharing ask" (a feature), so the commitment stays the same. The title is fixed in code. |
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

| Key | Value | Effect |
|---|---|---|
| `skip_blocks` | any (use `1`) | Use up the current block. The number is ignored. It's always the current block. |
| `skip_days` | `{"n": int, "start": "today" or "tomorrow"}` | Skip *n* days, starting with the rest of today or tomorrow (default tomorrow). The away screen says "At the conference" for `EV_LRN_CONFERENCE`, "Sick day" for `EV_WB_SNIFFLES` and "Day off" for every other event. That's decided by event ID in code. |
| `force_evening` | string, or object | Tonight's evening action is fixed. String: `"overtime"`, `"study"`, `"hang_out"`, `"resume"` or `"go_home"`. Object: `{"action": ..., "free": bool, "skill": "<skill>", "xp": number}`. `free: true` makes `hang_out` cost nothing. `skill` and `xp` set what `study` trains and how much XP it gives. |
| `forced_blocks` | `{"action": str, "count": int, "within_days": int, "then": effects}` | Book `count` blocks within the next `within_days` days for a fixed action (today only `"help"` is used), avoiding meetings. When all are done, `then` is applied and the toast "Onboarding buddy done!" shows. That text is fixed in code. |
| `consume_weekend_block` | int | Take that many blocks from next weekend. |
| `meeting_to_action` | any (use `true`) | If this block is a meeting, it becomes a work block. Otherwise one of today's meetings is cancelled. |
| `meeting_also_code` | number | Meetings also make this fraction of normal coding progress. |
| `meetings_per_week_delta` | `{"value": int, "days": int}` | Change the meeting load by `value` for `days` days. `days: -1` = permanent. A negative value also cancels the next upcoming meeting. |
| `modifier` | `{"id": str, "stat": str, "mult": number, "days": int}` | A timed multiplier for `days` days, default 1, including today. Only `"stat": "efficiency"` with `mult` has any effect today. |
| `extra_oncall_week` | any (use `true`) | You're on call next week as well. |

### 7.4 Career and story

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

| Kind | Name | What it does |
|---|---|---|
| condition | `theo_oncall_next_week` | You're at least `oncall.unlock_level`, not on call this week, and not on call next week. |
| effect | `mentor` | Sets the `mentor` flag and shows "Odessa is now your mentor." |
| effect | `flaky_retry` | For `flaky_retry.days` days, up to `flaky_retry.blocks` work blocks can lose progress (`balance.json` `flaky_retry`). |

### 8.2 Flags
Flags are named story markers in the save. Each records the day it was set, plus an optional expiry. Any name is allowed (use `snake_case`). These have meaning in code as well:

| Flag | Set by | Read by |
|---|---|---|
| `mentor` | the `mentor` hook | Code: bonus XP (`xp.mentor_bonus`), a mentor meeting each sprint, and sprint-review XP for your lowest skill. Also `EV_LRN_MENTOR` (`flags_none`). |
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
| `counter_accepted` | Cancels the pending switch. You stay. |
| `switch_proceeds` | Accepts the pending offer and switches employer. |

## 9. Portraits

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

**Icons.** `[i:name]` puts a small icon inline, for example `"[i:pager] Checkout error rate: 40%."`. Icons only render in the **event body** and **outcome text**. In titles and choice labels the tag shows up as literal text. Names that have art: `money`, `coin`, `energy`, `calendar`, `code`, `social`, `heart`, `star`, `pager`, `tooth`, `check`, `stress`. The validator also accepts `auto`, `menu`, `lock` and `box`, but those render as nothing.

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

## 12. Validating and testing

### 12.1 Commands
```sh
godot --headless --script res://tools/validate_events.gd       # prints "validated N events, M errors"; exit 1 on any error
godot --headless --script res://tools/run_tests.gd             # forces every event x every choice, plus the rest of the suite
godot --headless --script res://tools/run_bot.gd -- --seeds 10 --days 120 --roundtrip
```
CI runs all three on every push (`.github/workflows/ci.yml`). A content PR must pass all three. If the change affects balance, attach a bot table (`--seeds 100 --days 360`) to the PR (ARCHITECTURE.md §9).

### 12.2 What the validator rejects
- An event, choice, outcome, condition or effect key that isn't in the engine's key lists.
- A missing `id`, `category`, `title`, `text` or `choices`, or a duplicate `id`.
- Not 1-3 choices.
- A `check` without a known `skill` and a `difficulty`, or without both `result.success` and `result.fail`. A choice without a `check` that has no `outcomes`.
- An empty branch. Chances in a branch that don't add up to 1.0 (to within 0.0001). Several outcomes with neither chances nor if/else. An `if` without an `else`.
- A random event (`scheduled: false`) with `weight` ≤ 0 and no `weight_formula`.
- A `limit` that isn't `{per, count}` with a known period.
- An unknown portrait, condition hook, effect hook, `state`, `force_evening` action, `add_task.type`, or `xp` skill. A `chain` to an event that doesn't exist.
- Text over its cap (§10), glyphs the font doesn't have, emoji, or an unknown `[i:]` icon name. That covers event text, `add_task` titles, `tasks.json` and `strings/en.json`.
- `EV_WB_BURNOUT_WARNING.conditions.stress_gte` not equal to `balance.json` `stress.warning_at`.

What it **doesn't** check yet is listed in §14.

### 12.3 Playing your event
In a debug build, triple-tap the calendar to open the debug menu, pick the event in the event list and force it. Forcing skips conditions, cooldowns and limits, so you also need to check that the conditions work in normal play.

`run_tests.gd` forces every event in `data/events/` and plays every choice twice with different seeds, so a new event is covered automatically. It catches crashes, cards that don't resolve, and impossible stats. It doesn't check that the event ever fires in normal play. The bot run lists events that were `never seen`.

## 13. Adding a new condition, effect, hook, portrait or state
These need code, so they aren't designer changes. Follow ARCHITECTURE.md §6.2: add the key to the key list in `event_engine.gd`, implement it, teach the validator its value type, add a `run_tests.gd` case, update this guide, and mention it in the PR.

## 14. Known gaps

Found while writing this guide (OIN-49). None is fixed in this PR. The CTO triages them.

**Validator: rules that are missing**
1. **Condition values aren't checked.** A typo like `"block": "afternon"`, or `"evening"`, `"weekday": "Fri"`, `weekday_in` outside 1-5, an unknown `tier` or `active_task_type`, or an unknown skill in `skill_gte` all pass. The event just never fires. (Checked with a probe event.)
2. **Flag names aren't cross-checked.** A flag read by a condition but never set by any event or by code (or the other way round) isn't reported.
3. **Effect values and sub-keys aren't checked.** `"rep": "five"` passes and applies 0. Sub-keys of `add_task` (`"comitted"`), `modifier`, `forced_blocks`, `skip_days`, `bonus_blocks`, `meetings_per_week_delta`, `chain` and the `force_evening` object aren't checked. Nor are `modifier.stat` (only `efficiency` works), `forced_blocks.action` and `open_screen` (only `job_board` works).
4. **A choice with both `check` and `outcomes`** passes, and the `outcomes` are ignored. Extra keys inside `check` and `result` pass too.
5. **Mixing chance and if/else outcomes in one branch:** the engine ignores the chances, and the validator only reports the chance sum.
6. **`weight_formula` isn't parsed** by the validator. A syntax error gives weight 0 at runtime with no message. A random event with `weight: 0` and a broken formula passes.
7. **A missing `portrait`** passes, and the card shows "?".
8. **The icon list doesn't match the art.** The validator accepts `auto`, `menu`, `lock` and `box`, which render as nothing. Icon tags in titles and choice labels pass but render as literal text.
9. `category`, `tags` and the `EV_<FAMILY>_<NAME>` ID format aren't checked. A scheduled event that nothing triggers isn't reported.

**Engine: behaviour that is odd or undocumented in code**

10. **"Flag" effects ignore their value.** `"task_rushed": false`, `"remove_active_task": false` and similar still run, and `skip_blocks` ignores its count.
11. **Content written in code.** The `skip_days` away-screen label is picked by event ID (`EV_LRN_CONFERENCE`, `EV_WB_SNIFFLES`). `swap_task_out` hard-codes the title "Benji's sharing ask". `forced_blocks` always toasts "Onboarding buddy done!". The `mentor` hook toasts "Odessa is now your mentor.". None of these strings are in `strings/en.json`, and the validator doesn't check them.
12. **`modifier.add`** is stored but never read, and only the `efficiency` stat is read.
13. **`balance.json` `events.max_random_per_day`** isn't used. The one-per-day cap is in code.
14. **The `limit` period `flag`** is accepted but behaves like `game`.
15. **Chains:** a chain whose target's conditions fail on the due morning is dropped without a retry or a log line. Chains ignore the target's cooldown and limit.
16. **Choice hints** show the sign of the first outcome when outcomes disagree. For example, `EV_CR_47_COMMENTS` "Propose a linter" shows `Rep+`, but half the time it's rep -2. The code's duplicate check for skill hints compares the wrong key, but that's harmless.
17. **Values stored twice and not guarded:** `EV_ONCALL_SWAP` has `level_min: 2` and its hook also checks `oncall.unlock_level`. Only the burnout-warning pair is checked (ARCHITECTURE.md §6.3).
18. **Queued cards resolve by choice index** (§1). Editing the choices of a shipped event can make an old save apply a different choice. There's no check or migration rule for that.
19. `run_tests.gd` checks `count >= 41 * 2`, so it won't notice if the event count drops below 41.

**Content**

20. `EV_TEAM_*` events (category `team`) live in `career.json`. The rule is one file per family. Moving them would change the roll order (§1), so it's for the CTO and Game Designer to decide.
21. In the 10-seed, 120-day bot run, `EV_JOB_COUNTER_OFFER` and `EV_CR_NEW_HIRE_PR` (L3+) are never seen. That's expected given their gates, not a bug. No text, glyph or chance errors were found in the 41 events.
