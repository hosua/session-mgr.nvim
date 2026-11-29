#!/usr/bin/env bash
# Live check (real config, throwaway sessions dir, never run in CI): startup
# autoload and `:SessionMgr load!` pick the most recently saved NAMED session,
# never autosave while a named one exists. Save foo, let autosave write a newer
# autosave.vim, start a fresh nvim: the prompt offers foo. Then save "default"
# later: it is a normal name and wins. Autosave is the fallback only when it is
# the only session.
set -uo pipefail
export LIVE_ISOLATE="sessions"
# shellcheck source=/dev/null
source "${LIVE_LIB:-${HOME}/.config/nvim/.claude/skills/nvim-create-and-integrate-plugin/scripts/live_lib.sh}"
rc=0
live_setup
git init -q "${LIVE_PROJ}"
echo alpha >a.txt
echo bravo >b.txt
echo charlie >c.txt
SDIR() { ls -d "${LIVE_TMP}"/data/nvim/sessions/*/ 2>/dev/null | head -1; }

echo "-- run 1: save foo (a.txt), then autosave writes a newer autosave.vim (b.txt)"
live_nvim 140 32 a.txt
smoke_keys ':SessionMgr save foo' Enter
sleep 1
smoke_keys ':e b.txt' Enter
sleep 2
smoke_keys ':lua require("session-mgr.session").autosave()' Enter
sleep 1
smoke_keys ':qa!' Enter
sleep 1
d=$(SDIR)
if [[ -f "${d}foo.vim" && -f "${d}autosave.vim" ]]; then echo "  ok    foo.vim and autosave.vim exist"; else echo "  FAIL  files: $(ls "${d}" 2>&1)"; rc=1; fi
if [[ "${d}autosave.vim" -nt "${d}foo.vim" ]]; then echo "  ok    autosave.vim is newer than foo.vim"; else echo "  FAIL  autosave not newer"; rc=1; fi

echo "-- run 2: fresh nvim offers foo, not autosave"
live_nvim 140 32
sleep 1
smoke_expect 'Load your last session' || rc=1
smoke_expect 'Session +foo' || rc=1
smoke_reject 'Session +autosave' || rc=1
smoke_keys y
sleep 1
smoke_expect 'Loaded foo' || rc=1
smoke_expect 'alpha' || rc=1
smoke_reject 'E[0-9]+:' || rc=1
smoke_keys ':qa!' Enter
sleep 1

echo "-- run 3: :SessionMgr load! loads foo while autosave is newer"
live_nvim 140 32 c.txt
smoke_keys ':SessionMgr load!' Enter
sleep 1
smoke_expect 'Loaded foo' || rc=1
smoke_reject 'E[0-9]+:' || rc=1
smoke_keys ':qa!' Enter
sleep 1

echo "-- run 4: a later 'default' is a normal name and wins"
live_nvim 140 32 c.txt
smoke_keys ':SessionMgr save!' Enter
sleep 1
smoke_keys ':qa!' Enter
sleep 1
live_nvim 140 32
sleep 1
smoke_expect 'Session +default' || rc=1
smoke_keys y
sleep 1
smoke_expect 'Loaded default' || rc=1
smoke_expect 'charlie' || rc=1
smoke_keys ':qa!' Enter
sleep 1

echo "-- run 5: only autosave exists: it is the fallback"
rm -f "$(SDIR)foo.vim" "$(SDIR)default.vim"
live_nvim 140 32
sleep 1
smoke_expect 'Session +autosave' || rc=1
smoke_keys ':qa!' Enter
sleep 1

live_teardown
exit "${rc}"
