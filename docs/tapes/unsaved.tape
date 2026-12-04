# docs/tapes/unsaved.tape: Loading a session with an unsaved buffer asks: write all, discard, or cancel.
# Regenerate:  bash docs/tapes/capture.sh unsaved
# Rows shown:  S10 (docs/tapes/FEATURES.md)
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
Type "ix"
Escape
Type " sl"
Sleep 2s
Type "/abc"
Enter
Sleep 500ms
Enter
Sleep 2s
Screenshot docs/media/unsaved.png
Sleep 500ms
