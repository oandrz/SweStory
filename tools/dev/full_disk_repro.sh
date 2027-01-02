#!/bin/bash
# OIN-162: run tools/dev/full_disk_repro.gd with the game's user folder on a tiny, really full
# disk image. macOS only. Uses a throwaway HOME under build/, so the real save is never touched.
#   tools/dev/full_disk_repro.sh                  # text report
#   tools/dev/full_disk_repro.sh --shot out.png   # also opens a window and captures the notice
set -euo pipefail
REPO=$(cd "$(dirname "$0")/../.." && pwd -P)
WORK="$REPO/build/full_disk"
export HOME="$WORK/home"
USERDIR="$HOME/Library/Application Support/Godot/app_userdata/SWEStory"
rm -rf "$WORK"
mkdir -p "$(dirname "$USERDIR")"
# Mounting onto an external volume can fail, so mount under /tmp and link the user folder to it.
MNT=$(mktemp -d /tmp/swestory-full-disk.XXXXXX)
hdiutil create -quiet -size 2m -fs HFS+ -volname SweFull "$MNT.dmg"
hdiutil attach -quiet -nobrowse -mountpoint "$MNT" "$MNT.dmg"
trap 'hdiutil detach -quiet "$MNT" || hdiutil detach -force -quiet "$MNT"; rm -rf "$MNT" "$MNT.dmg"' EXIT
ln -s "$MNT" "$USERDIR"
# --log-file keeps Godot's own log off the tiny volume.
HEADLESS=--headless
SHOT=()
if [ "${1:-}" = --shot ]; then HEADLESS=; SHOT=(-- --shot "$(cd "$(dirname "$2")" && pwd -P)/$(basename "$2")"); fi
# ${SHOT[@]+...}: macOS bash 3.2 treats an empty array as unset under set -u.
status=0
godot $HEADLESS --log-file "$WORK/godot.log" --path "$REPO" res://tools/dev/full_disk_repro.tscn ${SHOT[@]+"${SHOT[@]}"} \
	> "$WORK/out.txt" 2>&1 || status=$?
grep -E "^[0-9]\.|^   (free|save|saved)|^filled" "$WORK/out.txt" || { echo "full_disk_repro: no report, see $WORK/out.txt" >&2; status=1; }
exit $status
