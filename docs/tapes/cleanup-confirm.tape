# docs/tapes/cleanup-confirm.tape: `d` on the Cleanup tab: the confirm lists every marked session, No is the default.
# Regenerate:  bash docs/tapes/capture.sh cleanup-confirm
# Rows shown:  S05 (docs/tapes/FEATURES.md)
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
Type ":SessionMgr cleanup"
Enter
Sleep 2s
Type "d"
Sleep 1500ms
Screenshot docs/media/cleanup-confirm.png
Sleep 500ms
