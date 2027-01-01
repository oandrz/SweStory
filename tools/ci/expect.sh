#!/usr/bin/env bash
# Runs a command and fails unless it exits 0 AND prints a line matching PATTERN (grep -E).
# Godot exits 0 when a --script file fails to parse, so the exit code alone can show green
# on a broken test (OIN-33 N3). Every test prints a summary line; this checks it is there.
# Usage: tools/ci/expect.sh 'PATTERN' godot --headless --script res://tools/run_tests.gd
set -uo pipefail
pattern="$1"; shift
log="$(mktemp)"
"$@" 2>&1 | tee "$log"
code=${PIPESTATUS[0]}
if [ "$code" -ne 0 ]; then
  echo "::error::'$*' exited $code"; exit "$code"
fi
if ! grep -Eq "$pattern" "$log"; then
  echo "::error::'$*' exited 0 but never printed a line matching /$pattern/ (parse error or crash?)"; exit 1
fi
