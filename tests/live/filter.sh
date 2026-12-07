#!/usr/bin/env bash
# Live check of the live filter and V range on the Sessions and Cleanup tabs (isolated data dir, never real sessions).
#   sessions  filter, <CR> loads the matching session and never toggles autosave
#   cleanup   filter, V range marks only visible rows; confirm; n keeps; 20 marked deleted exactly; loaded one asked apart
set -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
# shellcheck disable=SC2034
LIVE_ISOLATE="sessions base46"
# shellcheck source=tests/live/_env.sh
source "$HERE/_env.sh"
rc=0
live_prepare
cp -r "$LIVE_REAL_DATA/base46" "$LIVE_TMP/data/nvim/base46"
[ ! -L "$LIVE_TMP/data/nvim/sessions" ] || { echo "FAIL: sessions dir is a symlink to real data"; exit 1; }
SESS="$LIVE_TMP/data/nvim/sessions"; srv="$LIVE_TMP/server"
KEY="$(printf '%s' "$LIVE_PROJ" | tr / %)"; D="$SESS/$KEY"
rx() { nvim --server "$(cat "$srv")" --remote-expr "$1"; }
fail() { echo "  FAIL  $*"; smoke_screen | sed 's/^/        |/'; rc=1; }
on_screen() { if smoke_screen | grep -qE -- "$1"; then echo "  ok    on screen: $1"; else fail "expected on screen: $1"; fi; }
off_screen() { if smoke_screen | grep -qE -- "$1"; then fail "unexpected on screen: $1"; else echo "  ok    not on screen: $1"; fi; }
check() { local w=$1; shift; if "$@"; then echo "  ok    $w"; else echo "  FAIL  $w"; rc=1; fi; }
active() { rx "luaeval('(require(\"session-mgr\").active() or {}).name or \"none\"')"; }
timer() { rx "luaeval('tostring(require(\"session-mgr.autosave\").running())')"; }
cmd() { smoke_keys "$1" Enter; sleep "${2:-1}"; }
start() { live_nvim 150 44 "$@"; smoke_keys ':set laststatus=0 showtabline=0 nonumber norelativenumber signcolumn=no' Enter; smoke_keys ":call writefile([v:servername], '$srv')" Enter; }
: >"$LIVE_PROJ/.session-root"
printf 'alpha\n' >"$LIVE_PROJ/a.txt"
cd "$LIVE_PROJ" || exit 1
rm -rf "$SESS"; mkdir -p "$SESS"
start a.txt
echo "== Sessions: filter then <CR> loads the match, autosave untouched"
for n in zebra yak quokka; do cmd ":SessionMgr save $n" 0.6; done
cmd ':SessionMgr load zebra' 1.5
t0=$(timer); echo "  timer before: $t0"
find "$SESS" -name 'autosave.vim' -delete 2>/dev/null
smoke_type ' sl'; sleep 2.5; on_screen 'Session manager'
smoke_keys /; smoke_type quokka; sleep 0.8
off_screen '• yak '
smoke_keys Enter; sleep 0.6
smoke_screen | grep -E 'zebra|yak|quokka' | sed 's/^/   scr|/'
smoke_keys Enter; sleep 2
check "<CR> loaded quokka, got: $(active)" test "$(active)" = quokka
check "autosave timer unchanged ($t0 -> $(timer))" test "$(timer)" = "$t0"
off_screen 'E[0-9]+:'

echo "== Cleanup: filtered V range, 20 marked"
smoke_stop; sleep 1.5; rm -rf "$SESS"; mkdir -p "$SESS"; start a.txt
for n in keep1 keep2; do cmd ":SessionMgr save $n" 0.6; done
for i in $(seq -w 1 20); do cmd ":SessionMgr save zz$i" 0.5; done
smoke_type ' sS'; sleep 1.5
cmd ':SessionMgr load keep1' 1.5
find "$SESS" -name 'autosave.vim' -delete 2>/dev/null
smoke_type ' sl'; sleep 2.5; smoke_keys 2; sleep 1
smoke_keys A; sleep 0.6
smoke_keys /; smoke_type zz; smoke_keys Enter; sleep 0.8
off_screen '• keep2 '
smoke_keys gg; sleep 0.6; smoke_keys j; sleep 0.4; smoke_keys V; sleep 0.8; smoke_keys G; sleep 0.8; smoke_keys V; sleep 1.2
smoke_keys d; sleep 1
on_screen 'Delete 20 sessions'
off_screen 'keep2'
smoke_keys Escape; sleep 1
check "Esc keeps all 24+ files" bash -c "[ \$(ls '$D'/*.vim | wc -l) -ge 23 ]"
smoke_keys d; sleep 1; on_screen 'Delete 20 sessions'
smoke_keys n; sleep 1
check "n keeps zz01 and zz20" bash -c "[ -f '$D/zz01.vim' ] && [ -f '$D/zz20.vim' ]"
smoke_keys d; sleep 1; smoke_keys d; sleep 2
check "exactly the 20 zz are gone" bash -c "[ \$(ls '$D'/zz*.vim 2>/dev/null | wc -l) -eq 0 ]"
check "keep1 keep2 default survive" bash -c "[ -f '$D/keep1.vim' ] && [ -f '$D/keep2.vim' ] && [ -f '$D/default.vim' ]"
echo "-- mark everything: the loaded and default sessions are asked apart"
smoke_keys Escape; sleep 0.5
smoke_keys u; sleep 0.6
smoke_keys a; sleep 0.6; smoke_keys d; sleep 1
smoke_screen | sed 's/^/        |/'
smoke_keys d; sleep 1
on_screen 'Really delete the DEFAULT'
smoke_keys Enter; sleep 1.2     # No is the default answer
check "No on the default question keeps default" test -f "$D/default.vim"
on_screen 'Delete the loaded session keep1'
smoke_keys Enter; sleep 1.2
smoke_screen | sed 's/^/        |/'
check "No on the loaded one keeps keep1" test -f "$D/keep1.vim"
sleep 0.5; echo "   files: $(cd "$D" && ls *.vim | tr '\n' ' ')"; smoke_screen | grep -E "Delete|default|Sessions +\(" | cut -c1-120 | sed 's/^/   scr|/'
smoke_keys q
smoke_stop
live_teardown 2>/dev/null
exit $rc
