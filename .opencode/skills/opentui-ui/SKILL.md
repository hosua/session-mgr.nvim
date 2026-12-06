---
name: opentui-ui
description: Load this for any window, modal, legend, message or dialog work in this Neovim config or its plugins on OpenTUI. Covers picking a modal kind, the keys table, levels, the eight rules toggles, messages and built-in dialogs, hook-before-rewrite order, API docs pages and the test levels to add.
---

# OpenTUI UI

Use this skill before you draw or change any window. The full specs are in `design/docs/`. This file is the short guide.

## Read first

- `design/docs/07-ui-guidelines.md`: the house style and the eight toggles.
- `design/docs/03-lua-api.md`: every spec field.
- `design/docs/11-messages.md`: messages, error modal and dialogs.
- `design/docs/12-docs-format.md`: API docs pages.

## Pick a modal kind

- `ui.notice`: a message that waits for `⏎`. Use it for an error that needs reading.
- `ui.toast`: a result that needs no answer. It closes by itself. Set `focusable = false`.
- `ui.confirm`: a choice with named consequences. Default No for anything destructive.
- `ui.confirm.yn` and `ui.confirm.ync`: a quick `[y/n]` or `[y/n/c]`.
- `ui.confirm.sync`: only where old code used `vim.fn.confirm`. It waits and answers keys.
- `ui.input`: one line of text. Use `secret = true` for passwords.
- `ui.form`: a settings screen with toggles and choices.
- `ui.list`: menus, pickers and grouped rows.
- `ui.table`: rows with columns and sorting.
- `ui.tree`: nested rows that load on expand.
- `ui.tabs`: several list, table or tree bodies. Up to 9 tabs.
- `ui.preview`: flat rows with a side pane.
- `ui.app`: a full screen written in TypeScript or TSX.

## Keys table

- Every modal kind takes the same `keys` table. The legend is built from it.

```lua
keys = {
  { key = "s", desc = "stage", action = "stage" },
  { key = "D", desc = "discard", action = "discard", danger = true },
}
```

- Write keys in Neovim notation (`<Space>`). The legend shows icons (`␣`).
- Every key that does something goes in the legend. Nothing else does.
- `danger = true` colours the key and asks first. Use `confirm = false` only when the action cannot lose work.
- Standard navigation is always on. Do not rebind it.

## Levels

- `level = "plain" | "info" | "warn" | "danger"` on `ui.notice` and `ui.confirm`.
- `warn` uses the `warn` token and the warning icon. `danger` uses the `danger` token and the danger icon.
- Icons come from `icons.warn` and `icons.danger` in config.
- Colours are theme tokens. Never write hex.
- `danger = true` means `level = "danger"`.

## The eight toggles

All are `true` by default. Set them in `setup({ rules = { … } })` or in `:OpenTUI settings`.

- `legend_position` (value: `"bottom"`, `"top"` or `"none"`)
- `icons`
- `contrast_guard`
- `danger_confirm`
- `centered_title`
- `meaning_colors`
- `error_modal`
- `dialog_takeover`

Rules for code:

- A plugin that only uses `ui.list` must not load the message code.
- Check the toggle before you rely on a behaviour that it controls.

## Messages and dialogs

- Errors, warnings and messages go through the core when `error_modal` is on. Do not add a raw float for them.
- The error modal closes on any key. That key is not swallowed, so it still does its job.
- Built-in prompts (`:confirm q`, `:s///c`, swap-file warnings) are display only. Neovim still reads the answer.
- Lua callers move to `ui.list`, `ui.input` and `ui.confirm.sync`. Do not call `vim.fn.confirm` or `vim.ui.select` from new code.

## Hook before rewrite

Use the first option that reaches the visual. Stop there.

- 1. A `vim.ui.*` override.
- 2. `ext_messages` or `ext_popupmenu`.
- 3. An autocmd.
- 4. A rewrite, only when none of the above reaches it.

Vimscript-only visuals (`inputlist()`, `:menu`, `:popup`, `:browse`) need the owner's yes before any build.

## API docs page

- One page per function or concept under `docs/api/` in `opentui.nvim`.
- Each page has, in order: a summary, fields as bullets, at least two examples, errors, and the feature flag.
- Each example is a Lua block, then an `output` block.
- The `output` blocks come from the snapshot tests. Never type them by hand.
- Run `make docs` to write them. `make check` fails when they are stale.
- Add the page to `docs/api/index.json` as `{ name, path, type }`.

## Test levels to add

Use the levels in `design/docs/08-testing.md`.

- New spec field: level 3 (Lua spec validation), with the field path in the error.
- New state or screen: level 1 (reducer) and level 2 (frame in three themes).
- Legend or icon change: level 2, at 80 and 200 columns.
- Event or timer behaviour: level 5 (fake host). No timer may survive a close.
- Message or dialog change: level 5 and level 7 (integration). Check the toggles off too.
- New feature: level 9 (live) on the real config in a throwaway data dir.

## Rules

- No hex colours, no `<CR>` or `<Space>` text, no bare `vim.fn.confirm` in new code.
- No test sleeps. Wait on a condition.
- Never touch the user's data in a test.
