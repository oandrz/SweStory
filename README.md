# SWEStory

A cozy pixel-art management sim about a software engineer's career, built in **Godot 4** (GDScript) for iOS and Android, portrait and touch-first.

> Status: **playable career-path prototype (v0.1.0)**, built from the approved game design document (GDD v2, approved 2026-12-30). The business path, final art and audio are out of scope for this milestone.

## What's in the prototype
- **Time loop** (GDD 1): days of 3 blocks plus an Evening, 5-day weeks with a 2-block Weekend, 10-day sprints and 30-day quarters, all following the end-of-period pipeline in GDD 1.3.
- **Stats** (GDD 2): energy, stress, money, reputation, clout and team debt, plus five skills that level up on the 50·n² XP curve.
- **Work loop** (GDD 3.2): Sprint Planning (commit 50-150% of capacity), tasks, bugs and hotfixes, tech debt, Sprint Reviews and pay.
- **Career** (GDD 3.4-3.7): quarterly performance reviews, promotions from L1 Junior to L4 Staff (with the Staff Project), on-call weeks, and job switching between Pebblebyte, Harborline and Omnistack (job board, interviews, offers, counter-offers).
- **Failure states** (GDD 3.9): burnout and extended leave, PIP, Let Go, layoff, unemployment, overdraft, and Fresh Start leading to New Game+.
- **All 41 events** from the GDD catalogue, loaded from JSON, with skill checks, chained events and the CI validator.
- **Desk Shop**, books, courses and treats (GDD 5.2).
- **Save/load**: a single JSON slot including the RNG state. Autosaves every day and after reviews.
- **Office Hub UI** (GDD 6): office scene built from the starter art pack, stat strip, task card, contextual action tray with Auto and More, event cards and review screens.
- **Debug menu** for dev builds (GDD 7.1): triple-tap the calendar.

## Requirements
- Godot **4.7.x** (`godot` on PATH, or `/Applications/Godot.app/Contents/MacOS/Godot`)
- For builds: Godot 4.7.2 export templates (*Editor → Manage Export Templates*). Android builds also need the Android SDK and JDK 17.

## Run
```sh
godot --path .            # play
godot --path . -e         # open in the editor
```
The window opens at 540×960. The game renders at 270×480 with integer scaling.

## Tests and tools (headless)
```sh
godot --headless --script res://tools/validate_events.gd                # event/text validator (GDD 3.10)
godot --headless --script res://tools/run_tests.gd                      # save round-trip, all 41 events x every choice, failure states, formulas
godot --headless --script res://tools/run_bot.gd -- --seeds 10 --days 120 --roundtrip   # bot years (balanced|grinder|lazy|random via --style)
godot --path . -- --autoplay --days 120                                 # one in-game year through the real UI at 10x, exits 0 when done
godot --path . --resolution 270x480 -- --shots /tmp/shots               # screenshots of key screens
```
After adding new `class_name` scripts, run `godot --headless --editor --quit` once to refresh the class cache.

CI (`.github/workflows/ci.yml`) runs the validator, the test suite and a 10-seed bot year on every push.

## Project layout
| Path | What |
|---|---|
| `data/` | **All designer-tunable content.** `balance.json` (every constant from GDD 1-5), `events/*.json` (41 events), `employers.json`, `shop.json`, `tasks.json` (task titles), `strings/en.json` (UI text), `cosmetics.json` (empty schema, GDD 8.4). |
| `scripts/core/` | `sim.gd`: the rules engine (pure logic, no nodes, no file IO). `event_engine.gd`: conditions, selection and effects. `data.gd` (autoload `Data`) and `game.gd` (autoload `Game`: save file and settings). |
| `scripts/ui/` | Office Hub, office scene, modal layer, debug menu, title and avatar creator. The UI is built in code with the art pack theme. |
| `scripts/bot/` | Auto-play bot used by tests, balance runs and the debug menu. |
| `tools/` | Headless validator, tests, bot runner and the art resource builders. |
| `art/` | Starter art pack v1 from the Pixel Art Director (see `art/manifest.md`). `art/resources/` and `ui/theme/` are generated; don't hand-edit them. |
| `scenes/main.tscn` | Main scene. `scenes/smoke/mock_office.tscn` is the art-import smoke test. |

### Tuning content without code
- **Balance:** edit `data/balance.json`. Keys follow the GDD sections and each block has a `_doc` note.
- **Events:** add or edit entries in `data/events/<category>.json` using the schema in GDD 3.10, then run the validator. It rejects:
  - unknown keys
  - chances that don't sum to 1.0
  - text over its cap (body 140, choice 28, outcome 100, task title 30)
  - emoji or glyphs the Desk 9 font doesn't have
  - unknown portraits or chain targets

  The font has only `A-Z a-z 0-9 $ : . , ! ? / + - % '` and space. Inline icons use `[i:name]` tags.
- **Currency symbol:** `currency_symbol` in `balance.json`. The GDD still has `$` as an open question for the user.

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
   godot --headless --export-debug "Android" build/android/SWEStory-debug.apk
   adb install -r build/android/SWEStory-debug.apk
   ```
3. For a store release, create a private release keystore and enter it only in your local export settings, or set it through the `GODOT_ANDROID_KEYSTORE_RELEASE_PATH`, `_USER` and `_PASSWORD` environment variables. Never commit it.

The package is `com.swestory.prototype`, min SDK 24, arm64-v8a + armeabi-v7a, portrait.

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

## Known gaps (tracked for follow-up)
- **Art still pending from the art list (GDD 7.1):**
  - 48×48 portraits: event cards show a 3× head crop from the character sheets, tinted per NPC.
  - Null the cat: a code-drawn 12×9 placeholder.
  - The layered avatar: the avatar creator stores skin, hair and shirt choices but only previews a tint.
  - The employer palette-swap shader: approximated with a floor tint.
  - A dedicated Home tileset: the Home scene reuses office tiles.
- **Font:** Desk 9 has no `( ) & " # < > =` or brackets, so text avoids them. For example "Lunch & Learn" is written "Lunch and Learn".
- **Not in the prototype by design:** audio, the business path, the manager track, the Style Shop and ads (GDD 7.2).
- **Interpretation to confirm with the Game Designer:** while unemployed, only events tagged `home` roll (currently the recruiter), because the rest happen at the office.
- **Balance:** bot runs reach L2 / L3 / L4 at a median of Q2 / Q5 / Q9, within the GDD 5.3 targets. Ratings skew higher than the designer's no-events re-sim (more Outstanding ratings), because events add Rep and perf bonus. That's for the QA re-sim (GDD Appendix A).

## Licenses
See [LICENSES.md](LICENSES.md).
