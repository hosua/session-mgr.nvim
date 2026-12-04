# docs/tapes/other-projects.tape: `<leader>sL`: the window opens on the sessions of other projects (one has its folder gone).
# Regenerate:  bash docs/tapes/capture.sh other-projects
# Rows shown:  S03 (docs/tapes/FEATURES.md)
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
Type " sL"
Sleep 2s
Screenshot docs/media/other-projects.png
Sleep 500ms
