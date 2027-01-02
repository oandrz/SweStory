# Android emulator proof

How to run your branch on an Android emulator and capture a screenshot or recording for the PR. The PR proof rule itself is in [ARCHITECTURE.md](../ARCHITECTURE.md) §9.

## Quick start
Run this from **your own checkout or git worktree**:

```sh
tools/dev/android.sh doctor                # what was found on this machine
tools/dev/android.sh build                 # debug APK from this checkout; prints the commit
tools/dev/android.sh boot                  # throwaway phone, no window (about 20-60 s)
tools/dev/android.sh install
tools/dev/android.sh launch                # returns once the game is drawing
tools/dev/android.sh shot docs/screenshots/oin<task>_android_<what>.png
tools/dev/android.sh stop                  # as soon as you have your captures, even if something failed
```

- `build` doesn't need the emulator, so build first. If both emulator slots are taken, you can build while you wait.
- Run every command from your worktree folder. Agent shells can reset the working folder between calls, and then you'd be building or testing a different checkout.
- Allow `boot` and `build` a tool timeout of a few minutes.

**Open every capture and look at it before you attach it.** `shot` only checks that the game is in front, not that it shows your change.

In the PR template, give the platform as "Android emulator (1080x2400, API N)". `boot` prints the API level. Use the commit that `build` printed. If it says `+ uncommitted changes`, commit and build again first.

## Reaching the screen you need
```sh
tools/dev/android.sh adb shell input tap 540 1235                # x y, in screenshot pixels (1080x2400)
tools/dev/android.sh adb shell input swipe 540 1800 540 900 300  # x1 y1 x2 y2 ms
tools/dev/android.sh record build/flow.mp4 20                    # 20 s; run it in the background and tap meanwhile
tools/dev/android.sh adb logcat -d | grep -i godot               # script errors and crashes
```
Take a screenshot, read the button's position from it, then tap. Scale the position back up if your viewer shrank the image: if it is shown at 900x2000, multiply both numbers by 1.2. On a fresh install, *New Game* is at about `540 1235` and then *Start my first day* at about `540 1700`.

## Setting changes that used to close the game
Android restarts an app when a setting changes that its manifest doesn't list, and Godot can't survive that (OIN-123). `build` patches the manifest and checks the result. To test it, change a setting while the game is open. The process ID must stay the same:
```sh
tools/dev/android.sh adb shell pidof com.swestory.prototype
tools/dev/android.sh adb shell settings put system font_scale 1.3             # back: 1.0
tools/dev/android.sh adb shell settings put secure font_weight_adjustment 300  # bold text; back: 0
```

## Why the script exists
Agent runners give each session a new, empty `HOME`. The Android SDK is still installed, but `adb`, the emulator's devices, and Godot's export templates and Android settings are all looked up through `HOME`, so they seem to be missing. The script finds the real home folder and passes the paths on.

It looks for the SDK in `ANDROID_HOME`, then `ANDROID_SDK_ROOT`, then the default Android Studio location. It uses the newest arm64 system image that is already installed. It needs a Mac with Apple silicon, JDK 17 and the Godot export templates.

If `doctor` says something is missing, **don't download it, accept a licence or change the machine's settings**. Report what is missing on your task and ask.

## Sharing the machine
- Each checkout gets its own emulator, port (5600 and up), adb server and data. Nobody shares a device, so nobody can install over your build.
- Two people in the *same* checkout would share one emulator. Use a separate worktree.
- `/tmp` is shared by every agent. Save scratch captures under your checkout's git-ignored `build/` folder, not as `/tmp/shot.png`, or someone else's file may replace yours.
- To attach a capture to a Paperclip task, first copy it into the `build/` folder of the task's workspace. Files outside the workspace, such as in a worktree under `/tmp`, can't be attached.
- At most two of these emulators run at once, because each needs a few GB of memory. Run `stop` as soon as you have your captures, so the next person gets the slot. If `boot` refuses, wait and try again. Don't stop one you didn't start.
- Don't run plain `adb kill-server`, `pkill qemu` or similar. Use `stop`, which only touches your own.
- Don't use the AVDs in Android Studio. They belong to the machine's owner and may show personal data.
- Run `stop` before you delete the worktree. It finds the emulator by the checkout's path.

## Limits
- **It's not a real phone.** Graphics are rendered in software, so never use it for frame rate or performance claims.
- Each `boot` is a clean install with no save. To test loading an old save or an upgrade, keep the same emulator running and `install` the second APK over the first. Don't run `stop` between the two builds, because it also throws away the debug signing key.
- The repo is public. Capture only the game. Don't paste `doctor` output into a PR, because it shows local paths.
- iOS isn't covered.
