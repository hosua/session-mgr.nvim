#!/usr/bin/env bash
# Live data-safety check of the session manager window (real config of NVIM_CONFIG_REPO, this checkout,
# a built opentui-nvim; never run in CI). Everything happens in a throwaway data dir: the owner's real
# sessions are never read or written. Processes it starts are its own (`sleep 7351`, an `nvim` on a
# private socket) and are stopped by pid, never by pattern.
#
#   SECTIONS="unsaved terminal delete cleanup overwrite gone dialogs" (default: all)
#
#   unsaved   load with unsaved buffers: cancel keeps them, write all & load writes, discard & load keeps the files
#   terminal  load while a terminal job runs: cancel keeps the job, discard kills only that job
#   delete    d on the Sessions tab asks first and removes only that session; the default one asks twice
#   cleanup   d on the Cleanup tab lists exactly the marked sessions; No keeps all; the loaded one is asked apart
#   overwrite saving over an existing name asks (No is the default) and changes nothing until yes
#   gone      a session whose folder is gone shows it, the `f` filter finds it, loading it never crashes
#   dialogs   every dialog reads at 4.5:1 or better in catppuccin, ashes and one_light
#   exit      quitting writes autosave.vim, with the window open too, and nothing of the window ends up in it
#   startup   the startup question (Y/N labels, default No) in three themes
#   keys      every <leader>s? map and :SessionMgr subcommand opens what it should
#   settings  the Settings tab flips, validates, cycles and resets, in the isolated settings.json
set -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
# shellcheck disable=SC2034
LIVE_ISOLATE="sessions base46"
# shellcheck source=tests/live/_env.sh
source "$HERE/_env.sh"
SECTIONS=${SECTIONS:-"unsaved terminal delete cleanup cleandefault range overwrite gone dialogs exit startup keys settings"}
rc=0
live_prepare
cp -r "$LIVE_REAL_DATA/base46" "$LIVE_TMP/data/nvim/base46"
[ ! -L "$LIVE_TMP/data/nvim/sessions" ] || { echo "FAIL: sessions dir is a symlink to real data"; exit 1; }
SESS="$LIVE_TMP/data/nvim/sessions"
srv="$LIVE_TMP/server"
KEY="$(printf '%s' "$LIVE_PROJ" | tr / %)"
D="$SESS/$KEY"
PIDS=()

rx() { nvim --server "$(cat "$srv")" --remote-expr "$1"; }
fail() { echo "  FAIL  $*"; smoke_screen | sed 's/^/        |/'; rc=1; }
on_screen() { if smoke_screen | grep -qE -- "$1"; then echo "  ok    on screen: $1"; else fail "expected on screen: $1"; fi; }
off_screen() { if smoke_screen | grep -qE -- "$1"; then fail "unexpected on screen: $1"; else echo "  ok    not on screen: $1"; fi; }
no_errors() { off_screen 'E[0-9]+:'; off_screen 'Error executing'; }
check() { # description, then a command that must succeed
    local what=$1; shift
    if "$@"; then echo "  ok    $what"; else echo "  FAIL  $what"; rc=1; fi
}
has() { [ -f "$D/$1.vim" ]; }
hasnt() { [ ! -f "$D/$1.vim" ]; }
sum() { md5sum <"$D/$1.vim" | cut -c1-12; }
modified() { rx "luaeval('table.concat(vim.tbl_map(function(b) return vim.fn.fnamemodify(vim.api.nvim_buf_get_name(b), \":t\") end, vim.tbl_filter(function(b) return vim.bo[b].modified end, vim.api.nvim_list_bufs())), \",\")')"; }
nmodified() { rx "luaeval('#vim.tbl_filter(function(b) return vim.bo[b].modified end, vim.api.nvim_list_bufs())')"; }
curbuf() { rx "luaeval('vim.fn.fnamemodify(vim.api.nvim_buf_get_name(0), \":t\")')"; }
active() { rx "luaeval('(require(\"session-mgr\").active() or {}).name or \"none\"')"; }
start() { live_nvim 150 44 "$@"; smoke_keys ':set laststatus=0 showtabline=0 nonumber norelativenumber signcolumn=no' Enter; server; }
server() { smoke_keys ":call writefile([v:servername], '$srv')" Enter; }
cmd() { smoke_keys "$1" Enter; sleep "${2:-1}"; }
# The filter is fuzzy over name + hint ("one" also matches "autosave  never loaded") and the cursor
# lands on the first row left, so drop the `autosave` session autosave writes: the test is about the one it names.
open_window() { find "$SESS" -name 'autosave.vim' -delete 2>/dev/null; smoke_type ' sl'; sleep 2.5; on_screen 'Session manager'; }
pick() { # pick <name>: filter the Sessions tab by it, leave the cursor on the row
    smoke_keys /; smoke_type "$1"; smoke_keys Enter; sleep 0.6
}
reset_files() { printf 'alpha\n' >"$LIVE_PROJ/a.txt"; printf 'beta\n' >"$LIVE_PROJ/b.txt"; printf 'gamma\n' >"$LIVE_PROJ/c.txt"; }
fresh() { # a clean sessions dir and a nvim on a.txt
    smoke_stop; sleep 1.5
    rm -rf "$SESS"; mkdir -p "$SESS"; reset_files
    cd "$LIVE_PROJ" || exit 1
    start a.txt
}
want() { case " $SECTIONS " in *" $1 "*) return 0 ;; *) return 1 ;; esac; }
cleanup_pids() { local p; for p in "${PIDS[@]:-}"; do [ -n "$p" ] && kill -0 "$p" 2>/dev/null && kill "$p" 2>/dev/null; done; return 0; }

: >"$LIVE_PROJ/.session-root"
reset_files
start a.txt

if want unsaved; then
    echo "== load with unsaved buffers"
    cmd ':SessionMgr save one'
    check "one.vim written" has one
    cmd ':e b.txt'
    smoke_keys i; smoke_type x; smoke_keys Escape
    check "b.txt is modified: $(modified)" test "$(modified)" = b.txt
    open_window; pick one; smoke_keys Enter; sleep 1.5
    on_screen '1 unsaved buffer'
    on_screen 'M +b\.txt'
    on_screen 'write all & load'
    on_screen 'discard & load'
    on_screen 'cancel'
    no_errors
    smoke_keys Enter; sleep 1                       # the default answer
    check "Enter (default) cancels: b.txt still modified" test "$(modified)" = b.txt
    check "cancel wrote nothing to b.txt" test "$(cat "$LIVE_PROJ/b.txt")" = beta
    open_window; pick one; smoke_keys Enter; sleep 1.5
    smoke_keys c; sleep 1
    check "c cancels: b.txt still modified" test "$(modified)" = b.txt
    check "the layout is unchanged after cancel (current buffer $(curbuf))" test "$(curbuf)" = b.txt
    open_window; pick one; smoke_keys Enter; sleep 1.5
    smoke_keys d; sleep 2
    check "discard & load loaded one: $(active)" test "$(active)" = one
    check "discard left b.txt on disk alone" test "$(cat "$LIVE_PROJ/b.txt")" = beta
    check "nothing is modified after discard: '$(modified)'" test -z "$(modified)"
    cmd ':e b.txt'; smoke_keys i; smoke_type y; smoke_keys Escape
    open_window; pick one; smoke_keys Enter; sleep 1.5
    smoke_keys w; sleep 2
    check "write all & load wrote b.txt" test "$(cat "$LIVE_PROJ/b.txt")" = ybeta
    check "write all & load loaded one: $(active)" test "$(active)" = one
    reset_files
    echo "-- a buffer with no file name cannot be written"
    cmd ':enew'
    smoke_keys i; smoke_type scratch; smoke_keys Escape
    cmd ':SessionMgr load one'
    on_screen 'has no file name'
    off_screen 'write all'
    smoke_keys c; sleep 1
    check "the unnamed buffer survived the cancel" test "$(nmodified)" -ge 1
    no_errors
fi

if want terminal; then
    echo "== load while a terminal runs"
    fresh
    cmd ':SessionMgr save one'
    cmd ':terminal sleep 7351' 1.5
    smoke_keys 'C-\' 'C-n'
    pid=$(pgrep -u "$(id -u)" -f '^sleep 7351$' | head -1)
    PIDS+=("$pid")
    check "my sleep runs (pid ${pid:-none})" test -n "$pid"
    cmd ':SessionMgr load one' 1.5
    on_screen '1 running terminal'
    on_screen 'running job will be killed'
    off_screen 'write all'
    smoke_keys Enter; sleep 1                       # default: cancel
    check "cancel keeps the job alive" kill -0 "$pid"
    check "cancel keeps the terminal buffer" test "$(rx "luaeval('#vim.tbl_filter(function(b) return vim.bo[b].buftype==\"terminal\" end, vim.api.nvim_list_bufs())')")" = 1
    smoke_keys 'C-\' 'C-n'                           # the config re-enters terminal mode when focus returns
    open_window; pick one; smoke_keys Enter; sleep 1.5
    on_screen '1 running terminal'
    smoke_keys d; sleep 2.5
    check "discard & load loaded one: $(active)" test "$(active)" = one
    if kill -0 "$pid" 2>/dev/null; then echo "  FAIL  the job is still running after discard"; rc=1; else echo "  ok    discard stopped that job"; fi
    cleanup_pids
    no_errors
fi

if want delete; then
    echo "== delete on the Sessions tab"
    fresh
    cmd ':SessionMgr save s1'; cmd ':SessionMgr save s2'; cmd ':SessionMgr save s3'; smoke_type ' sS'; sleep 1.5
    check "four files" test -f "$D/s1.vim" -a -f "$D/s2.vim" -a -f "$D/s3.vim" -a -f "$D/default.vim"
    open_window; pick s2
    smoke_keys d; sleep 1
    on_screen 'Delete'
    on_screen 's2'
    smoke_keys Enter; sleep 1                       # default: keep
    check "Enter on the confirm keeps s2" has s2
    smoke_keys d; sleep 1; smoke_keys n; sleep 1
    check "n keeps s2" has s2
    smoke_keys d; sleep 1; smoke_keys y; sleep 1.5
    check "y deleted s2.vim" hasnt s2
    check "s1 s3 default are untouched" test -f "$D/s1.vim" -a -f "$D/s3.vim" -a -f "$D/default.vim"
    check "index dropped s2 only" bash -c "! jq -e '.sessions|has(\"s2\")' '$D/index.json' >/dev/null && jq -e '.sessions|has(\"s1\") and has(\"s3\") and has(\"default\")' '$D/index.json' >/dev/null"
    echo "-- the default session asks twice"
    smoke_keys q; sleep 1; open_window; pick default
    smoke_keys d; sleep 1; smoke_keys y; sleep 1.2
    on_screen 'Really delete the DEFAULT'
    smoke_keys Enter; sleep 1
    check "the second question defaults to keep" has default
    no_errors
    smoke_keys q
fi

if want cleanup; then
    echo "== delete marked on the Cleanup tab"
    fresh
    for n in c1 c2 c3 c4; do cmd ":SessionMgr save $n" 0.7; done
    cmd ':SessionMgr load c3' 1.5
    smoke_type ' sl'; sleep 2.5; smoke_keys 2; sleep 1
    on_screen 'never used'
    smoke_keys d; sleep 1
    on_screen 'Delete [0-9]+ session'
    on_screen 'c1'; on_screen 'c2'; on_screen 'c4'
    off_screen '• c3 '
    smoke_keys Enter; sleep 1
    check "the default answer keeps every file" test -f "$D/c1.vim" -a -f "$D/c2.vim" -a -f "$D/c3.vim" -a -f "$D/c4.vim"
    echo "-- unmark all, mark only c4"
    smoke_keys A; sleep 0.6
    smoke_keys gg; sleep 0.4; smoke_keys Space; sleep 0.6   # the first row is the filter description, not a session
    smoke_keys d; sleep 1
    off_screen 'Delete [0-9]+ session'
    check "d with no session marked deletes nothing" test -f "$D/c1.vim" -a -f "$D/c2.vim" -a -f "$D/c3.vim" -a -f "$D/c4.vim"
    smoke_keys Escape; sleep 0.5
    smoke_keys A; sleep 0.6
    smoke_keys G; sleep 0.4; smoke_keys Space; sleep 0.6      # the last row is c4
    smoke_keys d; sleep 1
    on_screen 'Delete 1 session'
    on_screen 'c4'; off_screen '• c2 '; off_screen '• c1 '
    smoke_keys d; sleep 1.5
    check "only c4 is gone" bash -c "[ -f '$D/c1.vim' ] && [ -f '$D/c2.vim' ] && [ -f '$D/c3.vim' ] && [ ! -f '$D/c4.vim' ]"
    echo "-- every filter off, mark all: the loaded session is asked apart"
    smoke_keys u; sleep 0.6; smoke_keys a; sleep 0.6
    smoke_keys d; sleep 1
    on_screen 'Delete [0-9]+ session'
    smoke_keys d; sleep 1.5
    on_screen 'Delete the loaded session c3'
    smoke_keys Enter; sleep 1.2
    check "No on the loaded one keeps c3" has c3
    check "c1 c2 are deleted" bash -c "[ ! -f '$D/c1.vim' ] && [ ! -f '$D/c2.vim' ]"
    no_errors
    smoke_keys q
fi

if want cleandefault; then
    echo "== Cleanup asks apart before it deletes the default session (No is the default answer)"
    fresh
    for n in default x1 x2; do cmd ":SessionMgr save $n" 0.7; done
    cmd ':SessionMgr load x2' 1.5
    smoke_type ' sl'; sleep 2.5; smoke_keys 2; sleep 1
    on_screen 'never used'
    smoke_keys d; sleep 1
    on_screen 'Delete [0-9]+ sessions'; on_screen '• default '; on_screen '• x1 '
    smoke_keys d; sleep 1.5
    on_screen 'Really delete the DEFAULT'
    smoke_keys Enter; sleep 1.2
    check "Enter on the default question keeps default" has default
    check "x1 was deleted by the first confirm" bash -c "[ ! -f '$D/x1.vim' ]"
    echo "-- everything marked, No on default and No on the loaded one"
    smoke_keys u; sleep 0.6; smoke_keys A; sleep 0.5; smoke_keys a; sleep 0.6
    smoke_keys d; sleep 1
    on_screen 'Delete 1 session'
    smoke_keys d; sleep 1.5
    on_screen 'Really delete the DEFAULT'
    smoke_keys n; sleep 1.2
    on_screen 'Delete the loaded session x2'
    smoke_keys n; sleep 1.2
    check "default and x2 are both kept" bash -c "[ -f '$D/default.vim' ] && [ -f '$D/x2.vim' ]"
    echo "-- y on the default question deletes it"
    smoke_keys A; sleep 0.5; smoke_keys a; sleep 0.6
    smoke_keys d; sleep 1; smoke_keys d; sleep 1.5
    on_screen 'Really delete the DEFAULT'
    smoke_keys y; sleep 1.2
    smoke_keys n; sleep 1.2
    check "y deleted default, the loaded x2 stays" bash -c "[ ! -f '$D/default.vim' ] && [ -f '$D/x2.vim' ]"
    no_errors
    smoke_keys q
fi

if want range; then
    echo "== a V range on the Cleanup tab marks 12 stale sessions, and the confirm names all 12"
    fresh
    for n in a1 a2 r01 r02 r03 r04 r05 r06 r07 r08 r09 r10 r11 r12; do cmd ":SessionMgr save $n" 0.6; done
    cmd ':SessionMgr load a1' 1.5
    smoke_type ' sl'; sleep 2.5; smoke_keys 2; sleep 1
    smoke_keys A; sleep 0.6                                  # nothing marked
    smoke_keys G; sleep 0.4                                  # the last row is r12
    smoke_keys V; sleep 0.4
    for _ in 1 2 3 4 5 6 7 8 9 10 11; do smoke_keys k; done  # r12 up to r01
    smoke_keys V; sleep 0.8                                  # mark the range
    smoke_keys d; sleep 1
    on_screen 'Delete 12 sessions'
    for n in 01 02 03 04 05 06 07 08 09 10 11 12; do on_screen "• r$n "; done
    off_screen '• a2 '
    smoke_keys n; sleep 1
    check "n keeps all 14 files" bash -c "[ \$(ls '$D'/*.vim | wc -l) -ge 14 ]"
    smoke_keys d; sleep 1
    on_screen 'Delete 12 sessions'
    smoke_keys d; sleep 2
    check "exactly the 12 range-marked sessions are gone" bash -c "[ ! -f '$D/r01.vim' ] && [ ! -f '$D/r12.vim' ] && [ -f '$D/a1.vim' ] && [ -f '$D/a2.vim' ] && [ \$(ls '$D'/r*.vim 2>/dev/null | wc -l) -eq 0 ]"
    no_errors
    smoke_keys q
fi

if want overwrite; then
    echo "== saving over an existing name"
    fresh
    cmd ':SessionMgr save keep'
    before=$(sum keep)
    cmd ':vsplit b.txt'
    smoke_type ' ss'; sleep 2; on_screen 'Save session for'
    on_screen '› keep'                               # the prompt starts on the active session's name
    smoke_keys Enter; sleep 1.5
    on_screen 'Overwrite session'
    on_screen 'keep.vim already exists'
    smoke_keys Enter; sleep 1.2                      # default: keep
    check "the default answer leaves keep.vim byte-for-byte" test "$(sum keep)" = "$before"
    smoke_type ' ss'; sleep 2; smoke_keys Enter; sleep 1.5
    smoke_keys n; sleep 1.2
    check "n leaves keep.vim byte-for-byte" test "$(sum keep)" = "$before"
    smoke_type ' ss'; sleep 2; smoke_keys Enter; sleep 1.5
    smoke_keys o; sleep 1.5
    check "overwrite rewrote keep.vim" test "$(sum keep)" != "$before"
    echo "-- invalid names are refused while typing"
    smoke_type ' ss'; sleep 2; smoke_keys C-u; sleep 0.3; smoke_type 'a/b'; sleep 0.6
    on_screen 'cannot contain'
    smoke_keys Enter; sleep 1
    check "a/b was not written" test ! -e "$D/a/b.vim" -a ! -e "$D/a%b.vim"
    smoke_keys C-u; sleep 0.3; smoke_type '.hid'; sleep 0.6
    on_screen 'cannot start with a dot'
    smoke_keys Enter; sleep 1
    check ".hid was not written" test ! -e "$D/.hid.vim"
    smoke_keys Escape; sleep 1
    no_errors
fi

if want gone; then
    echo "== a session whose folder is gone"
    fresh
    G="$LIVE_TMP/gonedir"; mkdir -p "$G"; : >"$G/.session-root"; echo g >"$G/g.txt"
    smoke_keys ":cd $G | e g.txt" Enter; sleep 0.8
    cmd ':SessionMgr save ghost'
    GK="$SESS/$(printf '%s' "$G" | tr / %)"
    check "ghost.vim saved under the other folder" test -f "$GK/ghost.vim"
    smoke_keys ":cd $LIVE_PROJ | e a.txt" Enter; sleep 0.8
    cmd ':SessionMgr save here'
    smoke_stop; sleep 2; rm -rf "$G"
    cd "$LIVE_PROJ" || exit 1
    start a.txt
    smoke_type ' sL'; sleep 2.5
    on_screen 'ghost'
    on_screen 'folder gone'
    smoke_keys 2; sleep 1; smoke_keys f; sleep 0.8
    on_screen 'ghost'
    off_screen '• here '
    smoke_keys 1; sleep 0.8; smoke_keys /; smoke_type ghost; smoke_keys Enter; sleep 0.6
    smoke_keys Enter; sleep 2.5
    on_screen 'Could not load ghost'
    off_screen 'stack traceback|attempt to|Error executing'
    check "the ghost session file is still there (loading never deletes)" test -f "$GK/ghost.vim"
    check "here.vim untouched" has here
fi


if want dialogs; then
    echo "== dialogs in three themes"
    fresh
    cmd ':SessionMgr save one'
    cmd ':SessionMgr save two' 1
    colors() { tmux -L "$SMOKE_SOCK" capture-pane -p -e; }
    switch_theme() {
        rx "luaeval('(function() require(\"nvconfig\").base46.theme=\"$1\"; require(\"base46\").load_all_highlights() return 1 end)()')" >/dev/null
        sleep 1.5
    }
    dialog_contrast() { # <label> (the dialog is on screen)
        colors >"$LIVE_TMP/cap.txt"
        if python3 -I "$HERE/cells.py" "$rgb" <"$LIVE_TMP/cap.txt" >"$LIVE_TMP/contrast.txt"; then
            sed "s/^/  [$theme $1] /" "$LIVE_TMP/contrast.txt"
        else
            echo "  FAIL contrast ($theme, $1):"; sed "s/^/        /" "$LIVE_TMP/contrast.txt"; rc=1
        fi
    }
    for theme in catppuccin ashes one_light; do
        switch_theme "$theme"
        bg=$(rx "luaeval('require(\"opentui.theme\").resolve().tokens.bg')")
        rgb=$(printf '%d,%d,%d' "0x${bg:1:2}" "0x${bg:3:2}" "0x${bg:5:2}")
        echo "-- $theme (bg $bg)"
        cmd ':e b.txt'; smoke_keys i; smoke_type x; smoke_keys Escape
        cmd ':SessionMgr load one' 1.5
        on_screen '1 unsaved buffer'; dialog_contrast "unsaved buffers"
        smoke_keys c; sleep 0.8; cmd ':e! b.txt' 0.5
        smoke_type ' ss'; sleep 2; on_screen 'Save session for'; dialog_contrast "save prompt"
        smoke_keys Enter; sleep 1.5
        on_screen 'Overwrite session'; dialog_contrast "overwrite confirm"
        smoke_keys n; sleep 0.8; smoke_keys Escape; sleep 0.8
        open_window; pick two; smoke_keys d; sleep 1.2
        on_screen 'Delete'; dialog_contrast "delete confirm"
        smoke_keys n; sleep 0.8
        smoke_keys 2; sleep 1; smoke_keys d; sleep 1.2
        on_screen 'Delete|Nothing'; dialog_contrast "cleanup delete confirm"
        smoke_keys n; sleep 0.8
        smoke_keys q; sleep 0.8
    done
fi

if want exit; then
    echo "== exit: autosave still writes, with the window open too"
    fresh
    smoke_keys ':qa' Enter; sleep 2.5
    check "quitting wrote autosave.vim" has autosave
    check "autosave.vim names a.txt" grep -q 'a\.txt' "$D/autosave.vim"
    cp "$D/autosave.vim" "$LIVE_TMP/autosave.plain"
    echo "-- the window is open when nvim is told to quit"
    smoke_stop; sleep 1.5
    rm -rf "$SESS"; mkdir -p "$SESS"
    cd "$LIVE_PROJ" || exit 1
    live_nvim 150 44 --listen "$LIVE_TMP/sock" a.txt
    echo "$LIVE_TMP/sock" >"$srv"
    open_window
    nvim --server "$LIVE_TMP/sock" --remote-send '<C-\><C-n>:qa<CR>' >/dev/null 2>&1; sleep 3
    if tmux -L "$SMOKE_SOCK" has-session 2>/dev/null && smoke_screen | grep -q 'Session manager'; then
        echo "  note  :qa with the window open did not quit (E948-like)"; smoke_screen | grep -E "E[0-9]+|Job" | head -3
        smoke_keys q; sleep 1; smoke_keys ':qa' Enter; sleep 2.5
    fi
    check "autosave.vim exists after quitting with the window open" has autosave
    check "it holds a.txt" grep -q 'a\.txt' "$D/autosave.vim"
    check "it holds no trace of the window (opentui, term://)" bash -c "! grep -qiE 'opentui|term://' '$D/autosave.vim'"
fi

if want startup; then
    echo "== startup question"
    fresh
    smoke_keys ':qa' Enter; sleep 2.5
    check "autosave.vim from the exit" has autosave
    smoke_stop; sleep 1.5
    cd "$LIVE_PROJ" || exit 1
    rm -f "$LIVE_TMP/sock"
    live_nvim 150 44 --listen "$LIVE_TMP/sock"
    echo "$LIVE_TMP/sock" >"$srv"
    sleep 2
    on_screen 'Load your last session'
    on_screen 'autosave\.vim'
    on_screen 'Shift\+Y'
    on_screen 'y .*n '
    colors() { tmux -L "$SMOKE_SOCK" capture-pane -p -e; }
    for theme in catppuccin ashes one_light; do
        rx "luaeval('(function() require(\"nvconfig\").base46.theme=\"$theme\"; require(\"base46\").load_all_highlights() return 1 end)()')" >/dev/null
        sleep 1.5
        bg=$(rx "luaeval('require(\"opentui.theme\").resolve().tokens.bg')")
        rgb=$(printf '%d,%d,%d' "0x${bg:1:2}" "0x${bg:3:2}" "0x${bg:5:2}")
        colors >"$LIVE_TMP/cap.txt"
        if python3 -I "$HERE/cells.py" "$rgb" <"$LIVE_TMP/cap.txt" >"$LIVE_TMP/contrast.txt"; then
            sed "s/^/  [$theme startup question] /" "$LIVE_TMP/contrast.txt"
        else
            echo "  FAIL contrast ($theme, startup question):"; sed "s/^/        /" "$LIVE_TMP/contrast.txt"; rc=1
        fi
    done
    smoke_screen | sed 's/^/        > /'
    smoke_keys Enter; sleep 1.5                       # the default is No
    check "Enter (default No) loads nothing" test "$(active)" = none
    no_errors
fi

if want keys; then
    echo "== every key and command still opens what it did"
    fresh
    smoke_type ' sa'; sleep 1; on_screen 'Autosave off'
    smoke_type ' sa'; sleep 1; on_screen 'Autosave on'
    smoke_type ' sS'; sleep 1.5; on_screen 'Saved'; check "<leader>sS wrote default.vim" has default
    smoke_type ' ss'; sleep 2; on_screen 'Save session for'; smoke_keys Escape; sleep 0.8; off_screen 'Save session for'
    smoke_type ' sl'; sleep 2.5; on_screen 'Session manager'; on_screen 'This project'; smoke_keys q; sleep 0.8
    smoke_type ' sL'; sleep 2.5; on_screen 'Other projects'; smoke_keys q; sleep 0.8
    smoke_type ' sA'; sleep 1.2; on_screen '[Aa]utoload'; no_errors
    smoke_type ' sn'; sleep 1.5; on_screen 'New session: nothing open'; off_screen 'a\.txt'
    cmd ':e a.txt'
    echo "-- the commands"
    cmd ':SessionMgr' 2; on_screen 'Session manager'; on_screen 'This project'
    smoke_keys q; sleep 0.8
    cmd ':SessionMgr load' 2; on_screen 'This project'; smoke_keys q; sleep 0.8
    cmd ':SessionMgr all' 2; on_screen 'Other projects'; smoke_keys q; sleep 0.8
    cmd ':SessionMgr cleanup' 2; on_screen 'never used'; on_screen 'mark all'; smoke_keys q; sleep 0.8
    cmd ':SessionMgr cleanup project' 2; on_screen 'this project|project'; smoke_keys q; sleep 0.8
    cmd ':SessionMgr cleanup bogus' 1; on_screen 'Usage: :SessionMgr cleanup'
    cmd ':SessionMgr settings' 2; on_screen 'autosave interval'; smoke_keys q; sleep 0.8
    cmd ':SessionMgr procs' 3; on_screen 'PID|nvim-proc-mgr'; smoke_keys q; sleep 0.8   # nvim-proc-mgr, or the install hint
    cmd ':SessionMgr save' 2; on_screen 'Save session for'; smoke_keys Escape; sleep 0.8
    cmd ':SessionMgr save viacmd' 1.2; check "save <name> wrote viacmd.vim" has viacmd
    cmd ':SessionMgr rename viacmd renamed' 1; check "rename moved the file" test -f "$D/renamed.vim" -a ! -f "$D/viacmd.vim"
    cmd ':SessionMgr load renamed' 2; on_screen 'Loaded renamed'
    cmd ':SessionMgr delete renamed' 1; check "delete removed renamed.vim" hasnt renamed
    cmd ':SessionMgr load nosuch' 1; on_screen 'No session named'
    echo "-- one window at a time, tab keys"
    cmd ':SessionMgr' 2
    smoke_keys 3; sleep 0.8; on_screen 'autosave interval'
    smoke_keys 1; sleep 0.8; on_screen 'This project'
    smoke_keys ']'; sleep 0.8; on_screen 'never used'
    smoke_keys '['; sleep 0.8; on_screen 'This project'
    check "one session-manager window" test "$(smoke_screen | grep -c 'Session manager')" = 1
    smoke_keys q; sleep 0.8; off_screen 'Session manager'
    no_errors
fi

if want settings; then
    echo "== Settings tab"
    fresh
    cmd ':SessionMgr settings' 2
    on_screen 'autosave +on'
    smoke_keys j; sleep 0.3                           # first row is the header, autosave is next
    smoke_keys Enter; sleep 1
    on_screen 'autosave +off'
    smoke_keys Enter; sleep 1
    on_screen 'autosave +on'
    echo "-- the interval is validated"
    smoke_keys j; sleep 0.3; smoke_keys Enter; sleep 1
    on_screen 'Autosave interval'
    smoke_keys C-u; smoke_type abc; sleep 0.6; on_screen 'use seconds or minutes'
    smoke_keys C-u; smoke_type 5; sleep 0.6; on_screen 'at least 10 seconds'
    smoke_keys C-u; smoke_type 99999; sleep 0.6; on_screen 'at most 24 hours'
    smoke_keys C-u; smoke_type 30; sleep 0.6
    smoke_keys Enter; sleep 1.2
    on_screen 'autosave interval +30s'
    echo "-- autoload cycles and resets, settings.json is the isolated one"
    smoke_keys j; sleep 0.3; smoke_keys Enter; sleep 1
    on_screen 'autoload +always'
    check "settings.json holds always" bash -c "grep -q always '$SESS/settings.json'"
    smoke_keys Enter; sleep 1; on_screen 'autoload +never'
    smoke_keys x; sleep 1; on_screen 'autoload +prompt'
    check "x removed the saved value" bash -c "! grep -q 'never\\|always' '$SESS/settings.json'"
    smoke_keys e; sleep 2
    on_screen 'settings\.json'
    smoke_keys ':qa!' Enter; sleep 1
    no_errors
fi

cleanup_pids
echo "live safety: rc=$rc"
live_teardown
exit "$rc"
