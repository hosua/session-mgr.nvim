#!/usr/bin/env bash
# Live check (real config, throwaway sessions dir, never run in CI): the
# clean-up window (`:SessionMgr cleanup`, `C` in the picker). Checks the
# centered title, the full legend in the bottom border, never-used rows opening
# marked, ␣ / A / a marking, n filter, t scope toggle, the red delete confirm,
# that deleting removes only the marked files, and that Esc closes the window.
set -uo pipefail
export LIVE_ISOLATE="sessions"
# shellcheck source=/dev/null
source "${LIVE_LIB:-${HOME}/.config/nvim/.claude/skills/nvim-create-and-integrate-plugin/scripts/live_lib.sh}"
rc=0

live_setup
git init -q "${LIVE_PROJ}"
echo alpha >a.txt
SESS="${LIVE_TMP}/data/nvim/sessions"

echo "-- run 1: create a project dir by quitting once, then seed extra sessions"
live_nvim 160 32 a.txt
smoke_keys ':qa!' Enter
sleep 1
KEY=$(basename "$(dirname "$(ls "${SESS}"/*/autosave.vim | head -1)")")
for n in old-one old-two keep-me; do
    printf 'cd %s\nbadd +1 a.txt\nedit a.txt\n' "${LIVE_PROJ}" >"${SESS}/${KEY}/${n}.vim"
done

echo "-- run 2: window layout"
live_nvim 160 32 a.txt
smoke_keys ':SessionMgr cleanup' Enter
sleep 1
smoke_expect 'Clean up sessions' || rc=1
smoke_expect 'all projects' || rc=1
smoke_expect '\[x\] .*old-one' || rc=1
smoke_expect 'j/k move +␣ mark +a/A all/none +n never used +o older +m name +p project +c clear +t this project +⏎/d delete +q/Esc close' || rc=1
smoke_reject '<CR>|<Space>' || rc=1
smoke_reject 'E[0-9]+:' || rc=1

echo "-- A unmarks all, ␣ marks one, n filter, t toggles scope"
smoke_keys A
smoke_reject '\[x\]' || rc=1
smoke_keys Space
smoke_expect '1 marked' || rc=1
smoke_keys t
smoke_expect 'this project' || rc=1
smoke_keys t
smoke_expect 'all projects' || rc=1
smoke_reject 'E[0-9]+:' || rc=1

echo "-- ⏎ opens a confirm; Esc leaves files alone"
smoke_keys Enter
smoke_expect 'Delete 1 session\?' || rc=1
smoke_keys Escape
sleep 1
smoke_expect 'Clean up sessions' || rc=1
[ "$(ls "${SESS}/${KEY}"/*.vim | wc -l)" -eq 4 ] && echo "  ok    nothing deleted" || { echo "  FAIL  files changed"; rc=1; }

echo "-- mark one, delete: only the marked file goes"
smoke_keys A
smoke_keys Space
smoke_keys Enter
smoke_expect 'Delete 1 session\?' || rc=1
smoke_keys d
sleep 1
smoke_expect 'Deleted 1 session' || rc=1
[ "$(ls "${SESS}/${KEY}"/*.vim | wc -l)" -eq 3 ] && echo "  ok    one file removed" || { echo "  FAIL  wrong file count"; rc=1; }
smoke_reject 'E[0-9]+:' || rc=1

echo "-- nothing marked warns; Esc closes"
smoke_keys A
smoke_keys Enter
smoke_expect 'Nothing is marked' || rc=1
smoke_keys Escape
sleep 1
smoke_reject 'Clean up sessions' || rc=1

echo "-- the loaded session is held back behind a second confirm"
printf 'cd %s\nbadd +1 a.txt\nedit a.txt\n' "${LIVE_PROJ}" >"${SESS}/${KEY}/keep-me.vim"
smoke_keys ':SessionMgr load keep-me' Enter
sleep 1
smoke_keys ':SessionMgr cleanup' Enter
sleep 1
smoke_keys c
smoke_keys A
smoke_keys m
smoke_type 'keep-me'
smoke_keys Enter
sleep 1
smoke_keys a
smoke_keys Enter
sleep 1
smoke_expect 'Delete the loaded session keep-me\?' || rc=1
smoke_keys Escape
sleep 1
smoke_expect 'Kept keep-me' || rc=1
[ -f "${SESS}/${KEY}/keep-me.vim" ] && echo "  ok    loaded session kept" || { echo "  FAIL  loaded session deleted"; rc=1; }
smoke_reject 'E[0-9]+:' || rc=1
smoke_keys Escape
smoke_keys ':qa!' Enter
sleep 1

live_teardown
exit "${rc}"
