# First-day tutorial: how to change the tips

Marisol gives a new player up to 10 short tips on day one and the next morning (OIN-180). Every tip is data. You can reword, reorder, add or remove one without touching code:

- **When, where and how a tip ends:** `data/tutorial/first_day.json`
- **What it says:** `data/strings/en.json`, under `tutorial`

After a change, run:
```sh
godot --headless --script res://tools/validate_events.gd                # bad data fails here, and in CI
godot --headless --path . res://tools/tests/tutorial_test.tscn          # plays day one with real taps, checks every size
godot --path . res://tools/dev/oin180_shots.tscn -- build/shots         # pictures of every tip (needs a window)
```
If you add, remove or reorder tips, `tutorial_test.gd` and `test_oin180_*` in `run_tests.gd` list the expected order and need the same change. New words don't.

## How the game picks a tip
It shows the **first step in the list** that isn't done, whose `when` fits right now, and whose `after` step is over. Then it waits until the player does one of the things in `ends`. Nothing is ever blocked: the player can always do something else, and a tip hides while a menu covers it.

Tips have a time window. In a new career, they may show on day one only, and a step with `day_offset: 1` only on day two. After that they are too late and never show. The tutorial is over when the last step in the list ends.

## Settings at the top of the file
| Key | Meaning |
|---|---|
| `window_days` | How many workdays the tips may show in a new career |
| `replay_window_days` | The same after Settings > Replay tips. Counted from the Sprint Planning where the first tip shows |
| `bubble_width` | Width of the bubble in px. A step's `width` replaces it |

## Keys of a step
| Key | Meaning |
|---|---|
| `id` | Small letters, digits and `_`. The player's file stores it, so don't rename one after release |
| `when` | Conditions, all of which must be true. See below |
| `after` | Id of an earlier step that must be done or too late first |
| `anchor` | List of things to draw an outline around. The pointer and the bubble's place follow the first one |
| `one_outline` | `true` draws one outline around all the anchors together |
| `text` | Key of the text, at most 140 letters. The part up to the first `:` is bold |
| `args` | Values for the `%d` and `%s` in the text, in order: `capacity_round` (`%d`, points to aim for, only on Sprint Planning), `work_label` (`%s`, the first tray button, such as Code) |
| `text_alt` | `{"if": "planning_pct_gt_100", "text": "..."}`: other words while the plan is over 100% |
| `ends` | List of what ends the tip. See below |
| `width` | Bubble width for this step, 120 to 262 px |
| `optional` | `true` if the tip doesn't show on every first day. Only the tests read it: they check that all the others always show |

### `when`
| Key | True when |
|---|---|
| `modal` | This card is open: `planning` or `event` |
| `no_modal` | `true`: no card is open, so the player sees the office. Every step needs either this or `modal` |
| `stage` | `block_action` (the three turns) or `evening`, or a list of both |
| `block_kind` | This turn is `work`, `meeting`, `interview` or `unemployed` |
| `energy_lt`, `stress_gte` | Energy is below, or Stress is at or above, the number |
| `worked` | `true`: the player has taken a turn of real work (Code, Fix Bug, Clean Up, Design) since the tips began |
| `day_offset` | At least this many workdays after the `after` step ended |
| `any_of` | An object of the conditions above. One of them is enough |

### `ends`
| Value | The player |
|---|---|
| `got_it` | Taps "Got it". The button shows only if this is in the list |
| `action_any`, `action:<id>` | Uses a turn on anything, or on this action, such as `action:meeting`. It must be one the player can do in that kind of turn |
| `evening_action` | Does any evening action |
| `planning_card_on`, `planning_resolved` | Picks a task, or starts the sprint |
| `event_choice` | Answers the event card |
| `anchor_tapped` | Taps the thing itself. Works for `hub.task_card` and `hub.next_step` |

If the same action also ends the steps right after this one (by `after`), they end together. That is why Start Sprint finishes all three planning tips.

### Anchors
`planning.title`, `planning.card0` (the first task's points), `planning.meter`, `event.hint` (the hint of the first choice that has one), `hub.task_card`, `hub.next_step`, `hub.stat.energy`, `hub.stat.stress`, `hub.tray.slot0` (the first button), and `hub.tray.` plus `review`, `help`, `learn`, `coffee`, `walk`, `go_home`, `overtime`, `study` or `hang_out`.

If the thing isn't on screen, the tip shows without an outline.

## What needs code
A new anchor, condition, end or arg. Add it to the lists at the top of `scripts/core/tutorial_progress.gd`, handle it there (an anchor: `register_anchor()` in `hub.gd` or `modal_layer.gd`), teach `tools/tutorial_validator.gd` its values, and use it in the base of `tools/tests/fixtures/broken_tutorial.json`. The tests fail until all of that is done.

## The player's file
`user://tutorial.json`, apart from the save: `{"version": 1, "status": "active", "done": {"plan_hello": 0}, "window_day": 0, "replay": false, "worked": false}`. `status` is `active`, `done` or `skipped`, `done` gives the day each tip ended, and `window_day` is the first day tips may show (-1: a replay waiting for its first tip). Only the title screen's Start button and Replay tips turn tips on. To see them again while testing, use Settings > Replay tips or delete the file.
