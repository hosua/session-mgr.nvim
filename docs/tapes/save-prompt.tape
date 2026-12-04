# docs/tapes/save-prompt.tape: `<leader>ss`: the one-line save prompt, name checked as you type, `⇥` completes.
# Regenerate:  bash docs/tapes/capture.sh save-prompt
# Rows shown:  S08 (docs/tapes/FEATURES.md)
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
Type " ss"
Sleep 1500ms
Ctrl+u
Type "cool"
Sleep 1s
Screenshot docs/media/save-prompt.png
Sleep 500ms
