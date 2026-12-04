#!/usr/bin/env bash
# Screen-level smoke test of the save prompt (a core `ui.input`) in a real TUI (tmux).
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
mkdir -p "$SMOKE_ROOT/work"; echo hi >"$SMOKE_ROOT/work/a.txt"
rc=0
smoke_start 130 30 env SMOKE_ROOT="$SMOKE_ROOT" nvim --clean -u tests/smoke/init.lua
sleep 1
smoke_keys ' ss'
sleep 1.5
smoke_expect 'Save session for marker' || rc=1
smoke_expect 'Name \(5 saved' || rc=1
smoke_type 'a/b'
sleep 0.5
smoke_expect 'cannot contain' || rc=1                      # checked as you type
smoke_keys C-u
smoke_type co
smoke_keys Tab
sleep 0.5
smoke_expect '› cool' || rc=1                              # ⇥ cycles this project's names
smoke_keys Enter
sleep 1
smoke_expect 'Overwrite session\?' || rc=1
smoke_expect 'cool\.vim already exists' || rc=1
smoke_keys n
sleep 0.5
smoke_reject 'Saved ' || rc=1
smoke_keys ' ss'
sleep 1.5
smoke_keys C-u
smoke_type 'brand new'
smoke_keys Enter
sleep 1.5
smoke_expect 'Saved .*brand new\.vim' || rc=1
smoke_expect 'Reload with :SessionMgr load brand new' || rc=1
smoke_reject 'Overwrite' || rc=1
smoke_reject 'Press ENTER' || rc=1
smoke_keys ' ss'
sleep 1.5
smoke_expect '› brand new' || rc=1                         # pre-filled with the active session
smoke_keys Escape
sleep 0.5
smoke_keys ' sS'
sleep 1
smoke_expect 'Saved .*default\.vim' || rc=1                # save! never asks
smoke_reject 'E[0-9]+:' || rc=1
smoke_stop; rm -rf "$SMOKE_ROOT"
exit $rc
