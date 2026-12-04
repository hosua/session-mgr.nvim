# shellcheck shell=bash
# Shared start of every tests/live/*.sh: the real config of NVIM_CONFIG_REPO (default ~/.config/nvim),
# this checkout of session-mgr, and the core and popup checkouts under test (OPENTUI_DIR, POPUP_DIR),
# all run in a throwaway data dir. `live_prepare` replaces `live_setup` in the scripts.
_HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
_SM=$(cd "$_HERE/../.." && pwd)
export NVIM_CONFIG_REPO=${NVIM_CONFIG_REPO:-$HOME/.config/nvim}
OT=${OPENTUI_DIR:-$HOME/dev/hosua/nvim/submodules/opentui.nvim}
PU=${POPUP_DIR:-$HOME/dev/hosua/nvim/submodules/popup.nvim}
export LIVE_SUBMODULE_OVERRIDES="opentui.nvim=$OT popup.nvim=$PU session-mgr.nvim=$_SM ${LIVE_SUBMODULE_OVERRIDES:-}"
# shellcheck source=/dev/null
source "$NVIM_CONFIG_REPO/scripts/live_lib.sh"
if [ ! -x "$OT/bin/opentui-nvim" ]; then
  echo "live: opentui binary not built in $OT, skipping"
  exit 0
fi
live_prepare() {
  live_setup
  live_config_from_repo
}
# live_fake_home_dev <fake home>: the config resolves its own plugins (`dev = true`: formatter-picker.nvim,
# markdown-tuiview.nvim, ...) through `~/dev/...`. Under a fake $HOME that path is empty, lazy falls back
# to cloning the private repos from GitHub (no credentials in a fake home), and its install screen covers
# the first screen of every case. Pointing <fake home>/dev at the real one keeps the plugins found.
live_fake_home_dev() {
  [ -e "$1/dev" ] || ln -s "${REAL_HOME:-$HOME}/dev" "$1/dev"
}
