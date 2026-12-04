#!/usr/bin/env bash
# Screen-level smoke test of the Processes tab in a real TUI (tmux). Linux only (/proc).
set -euo pipefail
cd "$(dirname "$0")/../.."
source tests/smoke/lib.sh
[ -d /proc/self ] || {
  echo "  skip  no /proc"
  exit 0
}
OT=${OPENTUI_DIR:-$HOME/dev/hosua/nvim/submodules/opentui.nvim}
[ -x "$OT/bin/opentui-nvim" ] || {
  echo "  skip  opentui-nvim binary not built in $OT"
  exit 0
}
export OPENTUI_DIR=$OT
SMOKE_ROOT=$(mktemp -d)
export SMOKE_ROOT
mkdir -p "$SMOKE_ROOT/work"
echo hi >"$SMOKE_ROOT/work/a.txt"
rc=0
smoke_start 160 32 env SMOKE_ROOT="$SMOKE_ROOT" nvim --clean -u tests/smoke/init.lua
sleep 1
smoke_keys ':SessionMgr procs' Enter
sleep 3
smoke_expect '4 Processes' || rc=1
smoke_expect 'PID +Tree +PSS +Thr +CPU% *│?$|PID +Tree +PSS +Thr +CPU%' || rc=1
smoke_expect 'x term +X kill tree' || rc=1
smoke_reject 'ps -eo' || rc=1
smoke_keys /
smoke_type 'smoke/init.lua'
smoke_keys Enter
sleep 0.5
smoke_expect 'smoke/init.lua' || rc=1
smoke_keys Space
smoke_keys x
sleep 1
smoke_expect 'Send SIGTERM\?' || rc=1
smoke_expect 'this includes the nvim you are typing in' || rc=1
smoke_keys n                                               # the default answer keeps it
sleep 0.5
smoke_reject 'Send SIGTERM' || rc=1
smoke_keys 1
smoke_expect 'This project' || rc=1
smoke_resize 80 24
smoke_keys 4
sleep 1
smoke_expect 'Processes' || rc=1
smoke_reject 'E[0-9]+:' || rc=1
smoke_stop
rm -rf "$SMOKE_ROOT"
exit $rc
