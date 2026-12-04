# docs/tapes/delete-confirm.tape: `d` on the Sessions tab: confirm before one session file goes.
# Regenerate:  bash docs/tapes/capture.sh delete-confirm
# Rows shown:  S11 (docs/tapes/FEATURES.md)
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
Type "/abc"
Enter
Sleep 500ms
Type "d"
Sleep 1500ms
Screenshot docs/media/delete-confirm.png
Sleep 500ms
