# docs/tapes/processes.tape: `:SessionMgr procs`: the Processes tab, only this nvim (the tape runs in its own process namespace).
# Regenerate:  bash docs/tapes/capture.sh processes
# Rows shown:  S07 (docs/tapes/FEATURES.md)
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
Type 'nvim() { unshare --user --map-root-user --pid --fork --mount-proc nvim --clean -u "$INIT" "$@"; }; cd $SMOKE_ROOT/work && clear'
Enter
Show

Type "nvim a.txt"
Enter
Sleep 5s
Type ":SessionMgr procs"
Enter
Sleep 4s
Screenshot docs/media/processes.png
Sleep 500ms
