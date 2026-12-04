#!/usr/bin/env bash
# Live check (real config, throwaway sessions dir, never run in CI): the
# autosave timer, <leader>sa, the window's autosave line (a), <leader>sA, and
# the timer writing autosave.vim. Also covers <leader>sL choosing autosave
# or default.
set -uo pipefail
export LIVE_ISOLATE="sessions"
# shellcheck source=tests/live/_env.sh
source "$(dirname "$0")/_env.sh"
rc=0
TIMER_PRINT=':lua print("timer=" .. tostring(require("session-mgr.autosave").running()))'

live_prepare
echo hello >a.txt
live_nvim 140 32 a.txt
smoke_expect 'hello' || rc=1

echo "-- autosave timer and <leader>sa"
smoke_keys "${TIMER_PRINT}" Enter
smoke_expect 'timer=true' || rc=1
smoke_type ' sa'
smoke_expect 'Autosave off' || rc=1
smoke_keys "${TIMER_PRINT}" Enter
smoke_expect 'timer=false' || rc=1
smoke_type ' sa'
smoke_expect 'Autosave on: autosave.vim every 5m, on exit and before a load' || rc=1

echo "-- the window: a on the Sessions tab flips autosave, A is autoload, sL opens on other projects"
sleep 3
smoke_type ' sl'
sleep 2.5
smoke_expect 'Session manager' || rc=1
smoke_expect 'Autosave +on' || rc=1
smoke_keys a
sleep 0.5
smoke_expect 'Autosave +off' || rc=1
smoke_keys a
sleep 0.5
smoke_expect 'Autosave +on' || rc=1
smoke_keys q
sleep 1
smoke_type ' sL'
sleep 2.5
smoke_expect 'Other projects' || rc=1
smoke_keys q

echo "-- timer writes autosave.vim"
smoke_keys ':lua require("session-mgr.autosave").start(1000)' Enter
sleep 2
if compgen -G "${LIVE_TMP}/data/nvim/sessions/*/autosave.vim" >/dev/null; then
    echo "  ok    timer wrote autosave.vim"
else
    echo "  FAIL  no autosave.vim under the throwaway sessions dir"
    rc=1
fi

echo "-- :SessionMgr load! opens default while a newer autosave.vim exists (<leader>sL is the window since #25)"
smoke_keys ':lua require("session-mgr.autosave").start(300000)' Enter
smoke_type ' sS'
smoke_expect 'Reload with :SessionMgr load!' || rc=1
echo bravo >b.txt
echo charlie >c.txt
smoke_keys ':e b.txt | lua require("session-mgr.session").autosave()' Enter
smoke_keys ':e c.txt' Enter
smoke_keys ':SessionMgr load!' Enter
sleep 1.5
smoke_expect 'Loaded default' || rc=1
smoke_expect 'hello' || rc=1
smoke_reject 'bravo' || rc=1
smoke_type ' sa'
smoke_expect 'Autosave off' || rc=1
smoke_keys ':SessionMgr load!' Enter
sleep 1.5
smoke_expect 'Loaded default' || rc=1
smoke_expect 'hello' || rc=1

smoke_reject 'E[0-9]+:' || rc=1
smoke_reject 'INSERT' || rc=1
smoke_keys ':qa!' Enter
sleep 1
live_teardown
exit "${rc}"
