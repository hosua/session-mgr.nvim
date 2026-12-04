# docs/tapes/sessions-autosave-off.tape: `a` on the Sessions tab turns autosave off; the Status line says so.
# Regenerate:  bash docs/tapes/capture.sh sessions-autosave-off
# Rows shown:  S02 (docs/tapes/FEATURES.md)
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
Type "a"
Sleep 1s
Screenshot docs/media/sessions-autosave-off.png
Sleep 500ms
