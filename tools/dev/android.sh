#!/bin/bash
# Android emulator helper for test proof. Guide: docs/ANDROID_EMULATOR.md
#
# Everything it creates (AVD, adb keys, debug keystore, Godot settings) lives in one
# throwaway state folder per checkout, and `stop` deletes it. It never installs anything
# and never touches your own AVDs, adb server or Godot editor settings.
set -euo pipefail
trap 'rc=$?; [ $rc = 0 ] || [ -z "${c:-}" ] || echo "android.sh: \"$c\" did not finish (exit $rc)" >&2' EXIT

PKG=com.swestory.prototype
REPO=$(cd "$(dirname "$0")/../.." && pwd -P)
APK="$REPO/build/android/SWEStory-debug.apk"
STATE=${SWE_ANDROID_STATE:-/tmp/swestory-android-$(id -u)-$(printf %s "$REPO" | cksum | cut -d' ' -f1)}
# One lock for every checkout on this machine, so it can't live in the state folder.
BOOT_LOCK=/tmp/swestory-android-$(id -u).lock
MAX_RUNNING=${SWE_ANDROID_MAX:-2}
BOOT_TIMEOUT=${SWE_ANDROID_BOOT_TIMEOUT:-300}

die() { echo "android.sh: $*" >&2; exit 1; }

# A relative path would mean a different folder depending on where you run this from.
case "$STATE" in /*) ;; *) die "SWE_ANDROID_STATE must be an absolute path, got '$STATE'" ;; esac

usage() {
	cat <<'EOF'
usage: tools/dev/android.sh <command>
  doctor             show which SDK, image, JDK and Godot files were found
  boot               create a throwaway phone and start it with no window
  build              export the debug APK from this checkout
  template           make the patched export templates only (build does this for you)
  install [apk]      install the APK (default: build/android/SWEStory-debug.apk)
  launch             start the game and wait until it is in front
  shot <file.png>    screenshot; fails if the game isn't in front
  record <file.mp4> [seconds]   screen recording (default 10 s, max 180)
  adb <args...>      run adb against this checkout's emulator only
  stop               shut the emulator down and delete its state
EOF
}

# Agent runners replace $HOME with an empty folder, so ask the account database instead.
real_home() { eval echo "~$(id -un)"; }

find_sdk() {
	local d
	for d in "${ANDROID_HOME:-}" "${ANDROID_SDK_ROOT:-}" "$(real_home)/Library/Android/sdk" "$(real_home)/Android/Sdk"; do
		if [ -n "$d" ] && [ -x "$d/platform-tools/adb" ] && [ -x "$d/emulator/emulator" ]; then echo "$d"; return; fi
	done
	die "no Android SDK with platform-tools and emulator found. Set ANDROID_HOME. Don't download one without asking first."
}

# Newest installed arm64 image, as a path relative to the SDK. The APK is ARM-only.
find_image() {
	local d
	d=$(cd "$SDK" && ls -d system-images/android-*/*/arm64-v8a 2>/dev/null | sort -t- -k3 -n | tail -1)
	[ -n "$d" ] || die "no arm64-v8a system image is installed. Ask before downloading one."
	echo "$d"
}

find_jdk() {
	if [ -n "${JAVA_HOME:-}" ] && [ -x "$JAVA_HOME/bin/keytool" ]; then echo "$JAVA_HOME"; return; fi
	/usr/libexec/java_home -v 17 2>/dev/null || die "JDK 17 not found. Set JAVA_HOME."
}

# Look for this Godot version's debug APK, not just the folder: any headless editor run
# leaves an empty export_templates folder in the session's own $HOME.
find_templates() {
	local d v
	v=$(godot --version 2>/dev/null) || die "godot is not on PATH."
	v=${v%.*.*}  # 4.7.2.stable.official.ed1daf0bf -> 4.7.2.stable
	for d in "$HOME" "$(real_home)"; do
		d="$d/Library/Application Support/Godot/export_templates"
		if [ -f "$d/$v/android_debug.apk" ]; then echo "$d"; return; fi
	done
	die "Godot $v export templates for Android not found. Ask before downloading them."
}

init_state() {
	# `stop` deletes this folder, so never adopt one that already holds something else.
	if [ ! -f "$STATE/.swestory-android" ] && [ -n "$(ls -A "$STATE" 2>/dev/null)" ]; then
		die "$STATE already exists and isn't an emulator state folder. Set SWE_ANDROID_STATE to a new path."
	fi
	mkdir -p "$STATE/home/.android"
	touch "$STATE/.swestory-android"
}

# Free means nobody holds the emulator's two ports or its private adb server's port, and no
# emulator is still starting on it. Check ports one by one: given several, lsof only
# succeeds if all of them are in use. Here and below, [-] keeps a search from matching
# another session's pgrep or grep, which would count as an extra emulator.
port_free() {
	local q
	for q in "$1" $(($1 + 1)) $(($1 + 10000)); do
		if lsof -nP -iTCP:"$q" -sTCP:LISTEN >/dev/null 2>&1; then return 1; fi
	done
	! pgrep -f "[-]avd swestory_$1 " >/dev/null
}

port() { cat "$STATE/port" 2>/dev/null || true; }

running() {
	local pid
	pid=$(cat "$STATE/pid" 2>/dev/null) || return 1
	# Check the command line too, in case the pid was reused.
	ps -p "$pid" -o command= 2>/dev/null | grep -q "[-]avd swestory_$(port) "
}

# A private HOME (adb keys) and a private adb server, so other sessions can't interfere.
run_adb() {
	HOME="$STATE/home" ANDROID_ADB_SERVER_PORT=$(($(port) + 10000)) \
		"$SDK/platform-tools/adb" -s "emulator-$(port)" "$@"
}

need_running() { SDK=$(find_sdk); running || die "no emulator is running for this checkout. Run: tools/dev/android.sh boot"; }

in_front() { run_adb shell dumpsys window 2>/dev/null | grep mCurrentFocus | grep -q "$PKG/"; }

need_in_front() {
	in_front && return
	run_adb shell dumpsys window | grep mCurrentFocus >&2 || true
	die "the game isn't in front (see the focused window above). Try: launch, or adb logcat -d | grep -i godot"
}

# True once the game itself is drawing. While it starts, the window is black and then shows
# Godot's boot splash on #242424 with a logo in the middle. Look at one pixel a tenth of the
# way in from the top-left corner: clear of the logo, and of the 1-2 px black edge a
# whole-number scale can leave (1344x2992 draws 1340x2990, OIN-103). Raw screencap is a
# 16-byte header (width, height, format, colour space) and then RGBA rows.
drawing() {
	local w h
	in_front || return 1
	run_adb exec-out screencap > "$STATE/frame.raw"
	read -r w h < <(od -An -tu4 -N8 "$STATE/frame.raw")
	[ -n "${h:-}" ] && [ "$w" -gt 0 ] || return 1
	case "$(od -An -tx1 -j$((16 + 4 * (h / 10 * w + w / 10))) -N3 "$STATE/frame.raw" | tr -d ' \n')" in
		000000|242424|'') return 1 ;;
	esac
}

cmd_doctor() {
	SDK=$(find_sdk)
	echo "SDK        $SDK"
	echo "image      $(find_image)"
	echo "JDK        $(find_jdk)"
	echo "templates  $(find_templates)"
	echo "godot      $(command -v godot || echo 'NOT ON PATH') $(godot --version 2>/dev/null || true)"
	echo "accel      $("$SDK/emulator/emulator" -accel-check 2>&1 | sed -n 3p)"
	echo "state      $STATE"
	if running; then echo "emulator   running, emulator-$(port)"; else echo "emulator   not running"; fi
}

cmd_boot() {
	local image p try count
	SDK=$(find_sdk)
	image=$(find_image)

	# One boot at a time from here until the new emulator shows up in the process list, so two
	# can't take the last slot or the same port. The kernel drops the lock if this is killed.
	exec 9>>"$BOOT_LOCK"
	lockf -s -t 60 9 || die "another boot has held $BOOT_LOCK for 60s. Try again."
	if running; then echo "already running for this checkout: emulator-$(port)"; return; fi
	count=$( (pgrep -f "[-]avd swestory_" || true) | wc -l | tr -d ' ')
	[ "$count" -lt "$MAX_RUNNING" ] || die "$count SWEStory emulators are already running on this machine (limit $MAX_RUNNING). Wait for one to stop; don't kill someone else's."

	# Ports from 5600 up stay clear of Android Studio, which starts at 5554. adb servers
	# also only scan up to 5585, so nobody else's adb attaches to this emulator.
	init_state
	p=
	for try in $(seq 5600 2 5680); do
		if port_free "$try"; then p=$try; break; fi
	done
	[ -n "$p" ] || die "no free emulator port between 5600 and 5680"
	echo "$p" > "$STATE/port"

	local avd="$STATE/avd/swestory_$p.avd"
	rm -rf "$STATE/avd"
	mkdir -p "$avd"
	printf 'avd.ini.encoding=UTF-8\npath=%s\ntarget=%s\n' "$avd" "$(echo "$image" | cut -d/ -f2)" > "$STATE/avd/swestory_$p.ini"
	cat > "$avd/config.ini" <<EOF
avd.ini.encoding=UTF-8
AvdId=swestory_$p
abi.type=arm64-v8a
hw.cpu.arch=arm64
hw.cpu.ncore=4
hw.ramSize=2048
hw.lcd.width=1080
hw.lcd.height=2400
hw.lcd.density=420
hw.gpu.enabled=yes
hw.keyboard=yes
hw.initialOrientation=portrait
disk.dataPartition.size=6G
image.sysdir.1=$image/
tag.id=$(echo "$image" | cut -d/ -f3)
EOF

	echo "booting emulator-$p ($image)..."
	HOME="$STATE/home" ANDROID_HOME="$SDK" ANDROID_SDK_ROOT="$SDK" ANDROID_AVD_HOME="$STATE/avd" \
		ANDROID_ADB_SERVER_PORT=$((p + 10000)) \
		nohup "$SDK/emulator/emulator" -avd "swestory_$p" -port "$p" -no-window -no-audio \
		-no-snapshot -no-boot-anim -gpu swiftshader_indirect > "$STATE/emulator.log" 2>&1 < /dev/null 9>&- &
	echo $! > "$STATE/pid"
	for try in $(seq 1 50); do running && break; sleep 0.1; done
	exec 9>&-

	local start=$SECONDS
	until [ "$(run_adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ]; do
		sleep 3
		running || { tail -15 "$STATE/emulator.log" >&2; die "the emulator exited while booting (log above)"; }
		[ $((SECONDS - start)) -lt "$BOOT_TIMEOUT" ] || die "not booted after ${BOOT_TIMEOUT}s. See $STATE/emulator.log, then run stop."
	done
	# Skip the "Viewing full screen" hint, which would cover the game's first screenshot.
	run_adb shell settings put secure immersive_mode_confirmations confirmed
	# The emulator's Bluetooth service crash-loops without a virtual radio, and its error
	# dialog could cover the game.
	run_adb shell svc bluetooth disable > /dev/null 2>&1 || true
	echo "ready: emulator-$p, Android $(run_adb shell getprop ro.build.version.release | tr -d '\r') (API $(run_adb shell getprop ro.build.version.sdk | tr -d '\r')), $((SECONDS - start))s"
}

# Godot's template lets Android kill the game when the font size or wallpaper changes, so
# export_presets.cfg points at patched copies (OIN-123). Made afresh each time, so they
# can't be left over from an older Godot.
cmd_template() {
	local kind dir="$REPO/build/android" templates v
	templates=$(find_templates)
	v=$(godot --version)
	mkdir -p "$dir"
	for kind in ${1:-debug release}; do
		rm -f "$dir/template_$kind.apk"
		python3 "$REPO/tools/dev/android_manifest.py" patch "$templates/${v%.*.*}/android_$kind.apk" "$dir/template_$kind.apk"
		echo "made build/android/template_$kind.apk"
	done
}

cmd_build() {
	SDK=$(find_sdk)
	local jdk templates ghome="$STATE/home/Library/Application Support/Godot" log="$STATE/build.log" step
	jdk=$(find_jdk)
	templates=$(find_templates)
	init_state
	mkdir -p "$ghome" "$(dirname "$APK")"
	ln -sfn "$templates" "$ghome/export_templates"
	# A throwaway debug key with Android's public default password. Not a secret.
	[ -f "$STATE/debug.keystore" ] || "$jdk/bin/keytool" -genkeypair -keystore "$STATE/debug.keystore" \
		-storepass android -alias androiddebugkey -keypass android -keyalg RSA -keysize 2048 \
		-validity 10000 -dname "CN=Android Debug,O=Android,C=US" 2>/dev/null
	rm -f "$APK"
	cmd_template debug
	for step in "--import" "--export-debug Android $APK"; do
		# shellcheck disable=SC2086
		HOME="$STATE/home" ANDROID_HOME="$SDK" JAVA_HOME="$jdk" \
			GODOT_ANDROID_KEYSTORE_DEBUG_PATH="$STATE/debug.keystore" \
			GODOT_ANDROID_KEYSTORE_DEBUG_USER=androiddebugkey \
			GODOT_ANDROID_KEYSTORE_DEBUG_PASSWORD=android \
			godot --headless --path "$REPO" $step > "$log" 2>&1 || { tail -30 "$log" >&2; die "godot $step failed (log above)"; }
	done
	[ -s "$APK" ] || { tail -30 "$log" >&2; die "Godot reported success but wrote no APK (log above)"; }
	python3 "$REPO/tools/dev/android_manifest.py" check "$APK"
	echo "built ${APK#"$REPO"/} from $(git -C "$REPO" rev-parse --short HEAD)$([ -z "$(git -C "$REPO" status --porcelain)" ] || echo ' + uncommitted changes')"
}

cmd_install() {
	local apk=${1:-$APK}
	need_running
	[ -f "$apk" ] || die "no APK at $apk. Run: tools/dev/android.sh build"
	run_adb install --no-incremental -r "$apk"
}

cmd_launch() {
	need_running
	run_adb shell am start -W -a android.intent.action.MAIN -c android.intent.category.LAUNCHER -p "$PKG" > "$STATE/launch.log" 2>&1 || true
	local start=$SECONDS
	while [ $((SECONDS - start)) -lt 90 ]; do
		# Twice, two seconds apart, so a transition frame can't pass.
		if drawing && sleep 2 && drawing; then echo "game is in front and drawing ($((SECONDS - start))s)"; return; fi
		sleep 1
	done
	cat "$STATE/launch.log" >&2
	need_in_front
	die "still black or on the Godot splash after 90s. Try: adb logcat -d | grep -i godot"
}

cmd_shot() {
	[ -n "${1:-}" ] || die "usage: shot <file.png>"
	need_running
	need_in_front
	run_adb exec-out screencap -p > "$1"
	[ -s "$1" ] || die "the screenshot is empty"
	echo "saved $1 ($(($(wc -c < "$1") / 1024)) KB)"
}

cmd_record() {
	[ -n "${1:-}" ] || die "usage: record <file.mp4> [seconds]"
	need_running
	need_in_front
	run_adb shell screenrecord --time-limit "${2:-10}" --size 540x1200 --bit-rate 1000000 /sdcard/swestory.mp4
	run_adb pull /sdcard/swestory.mp4 "$1" > /dev/null
	run_adb shell rm /sdcard/swestory.mp4
	echo "saved $1 ($(($(wc -c < "$1") / 1024)) KB)"
}

cmd_stop() {
	[ -f "$STATE/.swestory-android" ] || { echo "nothing to stop for this checkout"; return; }
	SDK=$(find_sdk)
	local pid i
	if running; then
		pid=$(cat "$STATE/pid")
		run_adb emu kill > /dev/null 2>&1 || true
		for i in $(seq 1 30); do running || break; sleep 1; done
		if running; then kill "$pid"; sleep 3; fi
		if running; then die "emulator pid $pid won't stop; state kept in $STATE"; fi
	fi
	# Only this checkout's private adb server.
	[ -z "$(port)" ] || run_adb kill-server > /dev/null 2>&1 || true
	rm -rf "$STATE"
	echo "stopped and cleaned up"
}

case "${1:-}" in
	doctor|boot|build|template|install|launch|shot|record|stop) c=$1; shift; "cmd_$c" "$@" ;;
	adb) c=$1; shift; need_running; run_adb "$@" ;;
	*) usage; [ -z "${1:-}" ] || exit 2 ;;
esac
