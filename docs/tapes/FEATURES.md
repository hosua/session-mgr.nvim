Every screen of the OpenTUI window and its dialogs, the startup question and the new-session result. Recorded 2026-12-04 by the tester of PR #27.

| Row | Feature | Media | Tape |
|---|---|---|---|
| S01 | Session manager window, Sessions tab: Status, this project, other projects, preview pane, legend | docs/media/sessions.png | docs/tapes/sessions.tape |
| S02 | `a` on the Sessions tab turns autosave off, the Status line says so | docs/media/sessions-autosave-off.png | docs/tapes/sessions-autosave-off.tape |
| S03 | `<leader>sL`: the window opens on the sessions of other projects | docs/media/other-projects.png | docs/tapes/other-projects.tape |
| S04 | Cleanup tab: filters, rows with size and age, never-loaded rows start marked | docs/media/cleanup.png | docs/tapes/cleanup.tape |
| S05 | Cleanup: `d` confirm lists every marked session, keep is the default | docs/media/cleanup-confirm.png | docs/tapes/cleanup-confirm.tape |
| S06 | Settings tab: options with their source, paths | docs/media/settings.png | docs/tapes/settings.tape |
| S07 | Processes tab (table of nvim processes, tree glyphs, kill keys in the legend) | docs/media/processes.png | docs/tapes/processes.tape |
| S08 | Save prompt (`<leader>ss`): one input, validated as you type | docs/media/save-prompt.png | docs/tapes/save-prompt.tape |
| S09 | Saving over an existing name asks (overwrite / keep) | docs/media/overwrite.png | docs/tapes/overwrite.tape |
| S10 | Loading with an unsaved buffer asks (write all / discard / cancel) | docs/media/unsaved.png | docs/tapes/unsaved.tape |
| S11 | `d` on the Sessions tab confirms before deleting one session | docs/media/delete-confirm.png | docs/tapes/delete-confirm.tape |
| S12 | Load flow: open, search, load (GIF) | docs/media/load-flow.gif | docs/tapes/load-flow.tape |
| A03 | Startup autoload question (Load it / Start empty, Shift+Y / Shift+N remember) | docs/media/autoload.png | docs/tapes/autoload.tape |
| A04 | `:SessionMgr new` / `<leader>sn` result | docs/media/new-session.png | docs/tapes/new-session.tape |
| A05 | `<leader>sa` toast, `load!` and its warnings | excluded: one-line messages, asserted in tests/live/*.sh | |
| S13 | Folder-gone sessions, rename input, interval input, Y/N toasts | excluded: states of screens above, asserted in tests/live/safety.sh and tests/spec/*_spec.lua | |
