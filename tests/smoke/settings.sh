#!/usr/bin/env bash
# Screen-level smoke test of the Settings tab in a real TUI (tmux): ⏎ cycles the autoload value and
# writes settings.json, x resets it, e opens the file, ⏎ on the interval opens an input.
set -euo pipefail
cd "$(dirname "$0")/../.."
source tests/smoke/lib.sh
OT=${OPENTUI_DIR:-$HOME/dev/hosua/nvim/submodules/opentui.nvim}
[ -x "$OT/bin/opentui-nvim" ] || {
  echo "  skip  opentui-nvim binary not built in $OT"
  exit 0
}
export OPENTUI_DIR=$OT
SMOKE_ROOT=$(mktemp -d); export SMOKE_ROOT
mkdir -p "$SMOKE_ROOT/work"
: >"$SMOKE_ROOT/work/.session-root"
cd "$SMOKE_ROOT/work"
INIT="$OLDPWD/tests/smoke/autoload_init.lua"
SETTINGS="$SMOKE_ROOT/sessions/settings.json"
rc=0

smoke_start 130 30 env SMOKE_ROOT="$SMOKE_ROOT" nvim --clean -u "$INIT"
smoke_keys ':SessionMgr settings' Enter
sleep 2
smoke_expect 'Session manager' || rc=1
smoke_expect 'autoload +prompt · setup' || rc=1
smoke_expect '␣ change +x reset +e edit file' || rc=1
smoke_reject 'E[0-9]+:' || rc=1

echo "-- the cursor starts on a header: j j j reaches autoload; ⏎ cycles to always and writes the file"
smoke_keys j; smoke_keys j; smoke_keys j
smoke_keys Enter
sleep 0.5
smoke_expect 'autoload +always · settings file' || rc=1
grep -q '"autoload": "always"' "$SETTINGS" && echo "  ok    file has always" || { echo "  FAIL  $(cat "$SETTINGS" 2>&1)"; rc=1; }
smoke_keys Space
sleep 0.5
smoke_expect 'autoload +never · settings file' || rc=1

echo "-- x resets: the key goes, setup decides again"
smoke_keys x
sleep 0.5
smoke_expect 'autoload +prompt · setup' || rc=1
grep -q autoload "$SETTINGS" && { echo "  FAIL  key still in file"; rc=1; } || echo "  ok    key removed"

echo "-- the interval opens an input that checks the value"
smoke_keys k
smoke_keys Enter
sleep 1
smoke_expect 'Autosave interval' || rc=1
smoke_keys C-u
smoke_type 3
sleep 0.5
smoke_expect 'at least 10 seconds' || rc=1
smoke_keys C-u
smoke_type 90
smoke_keys Enter
sleep 1
smoke_expect 'autosave interval +90s' || rc=1

echo "-- e opens settings.json in a split"
smoke_keys e
sleep 1
smoke_expect 'settings\.json' || rc=1
smoke_keys ':qa!' Enter
rm -rf "$SMOKE_ROOT"
exit "$rc"
