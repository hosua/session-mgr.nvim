# Decisions

## 2026-12-04: session-mgr on the OpenTUI core (branch feature/tabs-on-core)

Spec: `design/docs/plugins/session-mgr.md` of the OpenTUI rewrite. Core: opentui.nvim @ 4c41a7b.

- **One window, four tabs.** `ui.tabs` with Sessions, Cleanup, Settings and Processes. Every
  window that used to be its own float (picker, clean-up, settings menu, processes tab) is a tab;
  `ui/*.lua` renderers and `hl.lua` are gone. The plugin defines no highlight groups any more.
- **Settings is a list, not a form.** Tab bodies are list, table or tree only, so Settings is a list
  of setting rows: ⏎ or ␣ flips a toggle or cycles an enum (autoload, saved in settings.json;
  autosave, for this nvim). ⏎ on the autosave interval opens a `ui.input` with validation. When the
  core grows form tab bodies this can become a `ui.form` without touching the data side
  (`ui/view.lua` builds the rows, `ui/window.lua` answers them).
- **`n` is `e` in the window.** The spec binds `n` to "new session", but a list reserves `n`/`N` for
  search. The window uses `e` ("new empty"); `<leader>sn` and `:SessionMgr new` are unchanged.
- **Cleanup keys.** `d` (delete marked) is a danger key with `confirm = false`: it opens its own
  confirm that lists every marked session (the core's automatic confirm would name only the row
  under the cursor). Filters: `u` never loaded (on at open, rows start marked, as before), `f`
  folder gone (the "orphaned" sessions of the spec), `o` older than (an input), `t` this project or
  all, `c` clear. The old name and project filters are the core's `/` search now.
- **"Other projects", not "All projects".** The spec lists "This project" and "All projects". A row
  id must be unique in a window, so the second section lists the sessions of the other projects;
  together the two sections are every session. `<leader>sL` opens on the first of them, `<leader>sl`
  folds them away.
- **Keymaps.** `:SessionMgr`, `load`, `all`, `procs`, `cleanup`, `settings` open the window on their
  tab. `<leader>ss` / `:SessionMgr save` opens the one-line save prompt (a `ui.input`), not the
  window, so a quick save stays quick. `sa sA sn sS` stay instant, as before.
- **Save prompt.** `ui.input`: the name is checked as you type (no path separators, no leading
  dot), ⇥ completes from this project's saved names, saving over an existing name asks with a
  danger `ui.confirm`.
- **Row text.** A session row shows loads and the last load (or "never loaded · saved …"), with the
  project for other projects and "active" / "folder gone". Branch and buffer count are not in the
  row: the preview pane shows the layout and files, and a branch would cost a `git` call per row.
- **Processes stays the old design, as a table.** The forest is flattened with its tree glyphs in
  the command column (a table has no folds); marks, `x`/`X` with their own confirm (they list the
  processes and warn about your own nvim), `r` refresh. Rows read "loading" until the first sample.
  It moves to nvim-proc-mgr.nvim later; `ui/procs.lua` and `ui/procs_model.lua` are what moves.
- **Dialogs answer after the window is gone.** `session-mgr.dialog` calls back from `on_close`, so a
  load or the "fresh start" check never sees the dialog as an open float. `guard.collect` ignores
  terminal buffers of filetype `opentui` (the core's windows): the window you load from is not
  "a running terminal".
- **Info rows use `desc`.** The core draws `dim` and `disabled` below 4.5:1 (measured: 1.5:1 on
  catppuccin), so notes and the paths in Settings are plain `desc` rows. ⏎ on them does nothing.
- **Config.** `picker.*` and `save_prompt.width` / `max_list_height` are removed (the core sizes and
  draws the window); passing them reports "unknown key". `procs.*` stays.
- **Hard dependency on opentui.nvim.** Without the plugin the window, the questions and the toasts
  say so once and do nothing. Without its binary the core draws the same specs with popup.nvim.

## Requests to the core (opentui.nvim)

- A custom description for ⏎ on a list (`on_select`): the legend says `⏎ select`, the Sessions tab
  means "load".
- Choice keys in `ui.confirm` are shown lowercased (`Y` and `y` both read `y`); the startup question
  works around it with `(Shift+Y)` in the label.
- `ui.toast`: `position` accepts only `center` and `bottom_right`, `close_on_activity = false` is
  refused, and toasts do not stack. session-mgr asks for both and falls back to a delayed toast.
- `disabled` and `dim` rows should keep 4.5:1 like `desc`.
- A preview pane title (it shows the row id: `%home%me%proj/livework`) and a table column that
  takes the room left (the Command column is cut at about 40 cells on a wide terminal).
- The preview pane does not give way in a 70-column terminal (it shrinks the list instead).
- Form tab bodies, for a real Settings form.
- opentui.nvim as a lazy `dependencies` entry of the session-mgr spec in the config repo (`require`
  finds it through lazy's module loader today).

## Processes tab moved to nvim-proc-mgr.nvim (2026-12-04)

- The Processes tab, the `/proc` collector, the kill code, the `procs` config table and their tests are
  gone; nvim-proc-mgr.nvim owns them (design/docs/plugins/session-mgr.md, nvim-proc-mgr.md).
- Sessions gets a `P` "processes…" key only when `pcall(require, "nvim-proc-mgr")` works, so the legend never
  shows a key that does nothing (rule 07). `:SessionMgr procs` runs `:NvimProcMgr` or says how to install it.
- A leftover `procs = {...}` in a user's setup() gives one "moved" warning instead of many "unknown key" lines.
- Media captured with four tabs (sessions.png and others) still show `4 Processes`; recapture with docs/tapes/capture.sh.
