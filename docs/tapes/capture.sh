#!/usr/bin/env bash
# Regenerates the README media in docs/media/ with vhs, no AI needed.
# Fixtures live under a fixed /tmp path so frames show no home dir or hostname.
# Needs a built opentui.nvim (OPENTUI_DIR, else the dev checkout) and popup.nvim (POPUP_DIR).
#   sessions                -> sessions.png               (<leader>sl)
#   sessions-autosave-off   -> sessions-autosave-off.png  (<leader>sl, a)
#   other-projects          -> other-projects.png         (<leader>sL)
#   cleanup                 -> cleanup.png                (:SessionMgr cleanup)
#   cleanup-confirm         -> cleanup-confirm.png        (d on Cleanup)
#   settings                -> settings.png               (:SessionMgr settings)
#   processes               -> processes.png              (<leader>sP, own process namespace)
#   save-prompt             -> save-prompt.png            (<leader>ss)
#   overwrite               -> overwrite.png              (save over an existing name)
#   unsaved                 -> unsaved.png                (load with an unsaved buffer)
#   delete-confirm          -> delete-confirm.png         (d on Sessions)
#   load-flow               -> load-flow.gif              (<leader>sl, search, load)
#   autoload                -> autoload.png               (startup question)
#   new-session             -> new-session.png            (<leader>sn)
# Usage: bash docs/tapes/capture.sh [tape-name]
set -euo pipefail

REPO="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/../.." && pwd)"
DEMO=/tmp/session-mgr-demo
ONLY="${1:-}"

command -v vhs >/dev/null || {
    echo "error: vhs not found (sudo pacman -S vhs)" >&2
    exit 1
}

cd "${REPO}"
for tape in sessions sessions-autosave-off other-projects cleanup cleanup-confirm settings processes save-prompt overwrite unsaved delete-confirm load-flow autoload new-session; do
    [ -z "${ONLY}" ] || [ "${ONLY}" = "${tape}" ] || continue
    # Fresh fixtures for every tape, so one run's saves never show in the next.
    rm -rf "${DEMO}"
    mkdir -p "${DEMO}/picker/work" "${DEMO}/auto/work"
    printf 'hello\n' >"${DEMO}/picker/work/a.txt"
    printf 'notes for the demo\nsecond line\n' >"${DEMO}/auto/work/a.txt"
    # Quitting once with a file open writes autosave.vim, which the autoload
    # tape then finds at startup.
    (cd "${DEMO}/auto/work" && DEMO_ROOT="${DEMO}/auto" nvim --headless --clean \
        -u "${REPO}/docs/tapes/init.lua" a.txt +qa)
    vhs "docs/tapes/${tape}.tape"
done
