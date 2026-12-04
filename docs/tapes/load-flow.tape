# docs/tapes/load-flow.tape: Load a session: `<leader>sl`, search `cool`, `⏎` (a GIF).
# Regenerate:  bash docs/tapes/capture.sh load-flow
# Rows shown:  S12 (docs/tapes/FEATURES.md)
Output docs/media/load-flow.gif
Require bash
Set Shell "bash"
Set FontSize 15
Set Width 1300
Set Height 700
Set Padding 14
Set TypingSpeed 60ms
Set Theme "Catppuccin Mocha"
Set CursorBlink false

Hide
Type "export PS1='$ ' HISTFILE=/dev/null INIT=$PWD/tests/smoke/init.lua SMOKE_ROOT=/tmp/session-mgr-demo/picker"
Enter
Type 'nvim() { command nvim --clean -u "$INIT" "$@"; }; cd $SMOKE_ROOT/work && clear'
Enter
Show

Type "nvim a.txt"
Enter
Sleep 2s
Type " sl"
Sleep 2s
Type "/cool"
Enter
Sleep 1s
Enter
Sleep 2s
Sleep 500ms
