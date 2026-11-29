# docs/tapes/cleanup-confirm.tape: the bulk clean-up window (the red delete confirmation).
# Regenerate:  bash docs/tapes/capture.sh cleanup-confirm
# Rows shown:  :SessionMgr cleanup (docs/tapes/FEATURES.md)
Require bash
Set Shell "bash"
Set FontSize 15
Set Width 1300
Set Height 600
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

Type "nvim"
Enter
Sleep 2s
Type ":SessionMgr cleanup"
Enter
Sleep 1500ms
Enter
Sleep 1s
Screenshot docs/media/cleanup-confirm.png
Sleep 500ms
