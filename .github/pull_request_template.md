<!--
Title: reference the task, e.g. "OIN-123: short summary".
Every section below is required. ARCHITECTURE.md §9 "PRs" has the full rule.
The architect review can't say Approved while the proof is missing or stale.
The repo is public: no secrets, tokens, personal data or private paths in captures.
-->

## What changed
<!-- What changed and why, in a few lines. Link the task. -->

Task:

## Proof
<!--
REQUIRED: a screenshot or screen recording embedded here. A task link or text on its own doesn't count.
- UI or gameplay: the changed screen or flow, plus the existing flow around it.
- Logic, data, balance or refactor: the real game running through the affected flow, plus the check results.
- Docs-only or CI-only: the rendered page or the passing check run.
Committed image: ![what](https://github.com/oandrz/SweStory/blob/<sha>/docs/screenshots/oin<task>_<what>.png?raw=1)
Or drag the image or video into this box. Keep each image under about 500 KB.
If the code changes after the capture, re-test and refresh it.
-->

- Commit tested: `<short sha>`
- Platform: <!-- editor / desktop / Android emulator (model) / device (model) / headless CI -->

## Existing flows checked
<!-- Which existing flows you ran end to end, and that they still work. -->

- [ ]

## Commands and results
<!-- What you ran and what it printed. Paste a summary or link the CI run. -->

```
godot --headless --script res://tools/validate_events.gd        ->
godot --headless --script res://tools/run_tests.gd              ->
```

## Not tested
<!-- Say plainly what you didn't test and why. Write "Nothing" only if that's true. -->
