#!/usr/bin/env bash
# Screen-level smoke test of the session manager window in a real TUI (tmux), drawn by the
# opentui-nvim binary of the core (OPENTUI_DIR, built). Text only: colours and the mouse are
# checked by the live script and by a human. Skips when the binary is not built.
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
smoke_start 150 34 env SMOKE_ROOT="$SMOKE_ROOT" nvim --clean -u tests/smoke/init.lua
sleep 1
smoke_keys ' sl'
sleep 2
smoke_expect 'Session manager' || rc=1
smoke_expect '1 Sessions +2 Cleanup +3 Settings' || rc=1
smoke_expect 'This project' || rc=1
smoke_expect '• default +never loaded' || rc=1
smoke_expect 'Other projects' || rc=1
smoke_expect 'layout +1 tab, 1 window' || rc=1             # the preview pane
smoke_expect 's save as' || rc=1
smoke_expect 'd delete' || rc=1
smoke_expect '1-3 tab' || rc=1
smoke_reject 'E[0-9]+:' || rc=1
smoke_keys p
smoke_reject 'layout +1 tab' || rc=1
smoke_keys p
smoke_expect 'layout +1 tab' || rc=1

echo "-- / filters: the query line names the query and how many rows match"
smoke_keys /; smoke_type coo; smoke_keys Enter
smoke_expect '/coo +[0-9]+ of [0-9]+' || rc=1
smoke_keys Escape

echo "-- every tab"
smoke_keys 2
smoke_expect 'all projects · never used' || rc=1
smoke_expect '● ' || rc=1                                  # the never-loaded rows start marked
smoke_expect 'd delete marked' || rc=1
smoke_expect 'folder gone' || rc=1                          # the seeded other-repo does not exist here
smoke_keys 3
smoke_expect 'autosave +on · this nvim only' || rc=1
smoke_expect 'autoload +prompt' || rc=1
smoke_keys 4                       # no fourth tab any more: the key does nothing
sleep 0.5
smoke_expect 'autoload +prompt' || rc=1
smoke_keys 1
smoke_expect 'This project' || rc=1

echo "-- autosave line flips"
smoke_keys a
smoke_expect 'Autosave +off' || rc=1
smoke_keys a
smoke_expect 'Autosave +on' || rc=1

echo "-- delete asks, n keeps"
smoke_keys d
smoke_expect 'Delete' || rc=1
smoke_keys n
smoke_expect '• default' || rc=1

echo "-- the all-projects key opens on the other projects"
smoke_keys q
smoke_keys ' sL'
sleep 2
smoke_expect 'other-repo' || rc=1
smoke_expect '• zeta' || rc=1
smoke_keys q

echo "-- narrow window"
smoke_keys ' sl'
sleep 1.5
smoke_resize 70 24
sleep 1
smoke_expect 'Session manager' || rc=1
smoke_expect 'q close' || rc=1
smoke_reject 'E[0-9]+:' || rc=1
smoke_resize 150 34
sleep 1

echo "-- load: j then Enter loads that session"
smoke_keys j
smoke_keys Enter
sleep 1
smoke_expect 'Loaded abc' || rc=1
smoke_reject 'Session manager' || rc=1
smoke_stop; rm -rf "$SMOKE_ROOT"
exit $rc
