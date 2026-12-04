#!/usr/bin/env bash
# Live check of the session manager on the OpenTUI core, with the real config of NVIM_CONFIG_REPO,
# this checkout of the plugin and a built opentui-nvim binary. Everything happens in a throwaway
# data dir (LIVE_ISOLATE keeps `sessions` apart: the owner's real sessions are never read or written).
#
#   save (<leader>ss) -> quit -> reopen (the startup question, n) -> <leader>sl -> search -> ⏎ loads
#   every tab opens, its legend is generated (icons, no <angle> names, q close) and keeps `1-4 tab`
#   every cell of the window reads at 4.5:1 or better in catppuccin, ashes and one_light
#
#   NVIM_CONFIG_REPO=~/.claude/worktrees/nvim/nvim-opentui-rewrite-08f588 \
#   OPENTUI_DIR=<opentui.nvim checkout> POPUP_DIR=<popup.nvim checkout> tests/live/window.sh
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
SM=$(cd "$HERE/../.." && pwd)
export NVIM_CONFIG_REPO=${NVIM_CONFIG_REPO:-$HOME/.config/nvim}
OT=${OPENTUI_DIR:-$HOME/dev/hosua/nvim/submodules/opentui.nvim}
PU=${POPUP_DIR:-$HOME/dev/hosua/nvim/submodules/popup.nvim}
export LIVE_SUBMODULE_OVERRIDES="opentui.nvim=$OT popup.nvim=$PU session-mgr.nvim=$SM ${LIVE_SUBMODULE_OVERRIDES:-}"
# shellcheck disable=SC2034
LIVE_ISOLATE="sessions base46"
# shellcheck source=/dev/null
source "$NVIM_CONFIG_REPO/scripts/live_lib.sh"
[ -x "$OT/bin/opentui-nvim" ] || { echo "live window: opentui binary not built in $OT, skipping"; exit 0; }
live_setup
live_config_from_repo
cp -r "$LIVE_REAL_DATA/base46" "$LIVE_TMP/data/nvim/base46"
echo "resolved session-mgr -> $(readlink -f "$LIVE_CONFIG_HOME/nvim/submodules/session-mgr.nvim")"
[ ! -e "$LIVE_TMP/data/nvim/sessions" ] || [ ! -L "$LIVE_TMP/data/nvim/sessions" ] || { echo "FAIL: sessions dir is a symlink to real data"; exit 1; }

: >"$LIVE_PROJ/.session-root"
printf 'alpha\nbravo\n' >"$LIVE_PROJ/a.txt"
SESS="$LIVE_TMP/data/nvim/sessions"
srv="$LIVE_TMP/server"
rx() { nvim --server "$(cat "$srv")" --remote-expr "$1"; }
colors() { tmux -L "$SMOKE_SOCK" capture-pane -p -e; }
fail() { echo "  FAIL $*"; smoke_screen | sed 's/^/        |/'; live_teardown; exit 1; }
on_screen() { smoke_screen | grep -qE -- "$1" || fail "expected on screen: $1"; echo "  ok    on screen: $1"; }
off_screen() { if smoke_screen | grep -qE -- "$1"; then fail "unexpected on screen: $1"; fi; echo "  ok    not on screen: $1"; }
start() { live_nvim 170 48 "$@"; }
server() { smoke_keys ":call writefile([v:servername], '$srv')" Enter; }

echo "== save, quit, reopen, load"
start "$LIVE_PROJ/a.txt"
server
smoke_keys ':set nonumber norelativenumber laststatus=0' Enter
smoke_type ' ss'
sleep 2
on_screen 'Save session for'
smoke_type 'livework'
smoke_keys Enter
sleep 2
[ -f "$SESS"/*/livework.vim ] || fail "livework.vim was not written under $SESS"
echo "  ok    $(ls "$SESS"/*/livework.vim | sed "s|$LIVE_TMP/||")"
smoke_keys ':qa' Enter
sleep 1.5
start
sleep 3
on_screen 'Load your last session'
smoke_keys n
sleep 1.5
off_screen 'Load your last session'
off_screen 'bravo'
server
smoke_type ' sl'
sleep 2.5
on_screen 'Session manager'
on_screen '1 Sessions +2 Cleanup +3 Settings +4 Processes'
on_screen 'livework'
smoke_keys /
smoke_type livework
smoke_keys Enter
sleep 0.8
smoke_keys Enter
sleep 2.5
off_screen 'Session manager'
active=$(rx "luaeval('(require(\"session-mgr\").active() or {}).name or \"none\"')")
[ "$active" = livework ] || fail "the active session is '$active', expected livework"
echo "  ok    livework is the active session"
on_screen 'bravo'
echo "  ok    the saved session came back"

echo "== tabs, legends and contrast"
legend_ok() { # rule 07: icons not <CR>/<Space>, `q close`, `1-4 tab` (<C-d> stays text)
  smoke_screen | grep -E '^[│ ]*╰' | grep -qiE '<(CR|Enter|Esc|Space|Tab|S-Tab|BS|Up|Down|Left|Right)>' && fail "angle-bracket key name in the legend (rule 07: icons)"
  on_screen 'q (close|/Esc close)'
  on_screen '1-4 tab'
}
switch_theme() {
  rx "luaeval('(function() require(\"nvconfig\").base46.theme=\"$1\"; require(\"base46\").load_all_highlights() return 1 end)()')" >/dev/null
  sleep 1.5
}
contrast() { # <label>
  colors > "$LIVE_TMP/last_capture.txt"
  colors | python3 -I "$HERE/cells.py" "$rgb" >"$LIVE_TMP/contrast.txt" || {
    echo "  FAIL contrast on $theme ($1):"; cat "$LIVE_TMP/contrast.txt"; colors | sed 's/\x1b\[[0-9;:]*m//g'; live_teardown; exit 1; }
  sed "s/^/  [$theme $1] /" "$LIVE_TMP/contrast.txt"
}
first=1
for theme in catppuccin ashes one_light; do
  switch_theme "$theme"
  bg=$(rx "luaeval('require(\"opentui.theme\").resolve().tokens.bg')")
  rgb=$(printf '%d,%d,%d' "0x${bg:1:2}" "0x${bg:3:2}" "0x${bg:5:2}")
  echo "-- $theme (bg $bg)"
  # no status line, tab line or numbers behind the window: cells.py reads every row that has a border
  smoke_keys ':set laststatus=0 showtabline=0 nonumber norelativenumber signcolumn=no' Enter
  smoke_type ' sl'
  sleep 2.5
  on_screen 'Session manager'
  legend_ok
  contrast "sessions"
  smoke_keys 2; sleep 1; on_screen 'never used'; legend_ok; contrast "cleanup"
  smoke_keys 3; sleep 1; on_screen 'autoload'; on_screen 'change'; legend_ok; contrast "settings"
  smoke_keys 4; sleep 2.5; on_screen 'PID'; on_screen 'x term'; legend_ok; contrast "processes"
  smoke_keys 1; sleep 0.8
  if [ "$first" = 1 ]; then
    # a danger key asks first, with No as the default: the session is still there afterwards
    smoke_keys d; sleep 1.5
    on_screen 'Delete'
    contrast "delete confirm"
    smoke_keys Enter; sleep 1.5       # Enter answers the default, which is No
    [ -f "$SESS"/*/autosave.vim ] || [ -f "$SESS"/*/livework.vim ] || fail "a session was deleted by Enter"
    echo "  ok    Enter on the delete confirm keeps the session"
    first=0
  fi
  smoke_keys q; sleep 1
  off_screen 'Session manager'
done
echo "live window: ok"
live_teardown
