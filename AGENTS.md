<!-- nvim-plugin-workflow:start -->
# Plugin workflow (shared by every plugin made from ~/.config/nvim)

This block is copied in by `sync_workflow.sh` from `~/.config/nvim/.agents/workflow.md`.
Edit it there and re-sync; a local edit is overwritten and `gates.sh` reports drift.
The role texts live in `.agents/roles/<role>.md`; the harness files in `.opencode/agents/`
and `.claude/agents/` are generated from them and are never edited by hand.

## Who does what

The lead (the main session or the person) plans, briefs the other roles and is the
only one that talks to the owner. Its roles:

- builder (`.agents/roles/builder.md`): creates the repo or changes the plugin and
  its config-repo wiring, commits on a `feature/` or `fix/` branch, pushes,
  opens the PR. It never merges.
- tester (`.agents/roles/tester.md`): runs the gates, CI, the live check with the
  real config, records README media with vhs, and returns PASS or FAIL with
  the fixes needed. It changes no feature code.
- doc-writer (`.agents/roles/doc-writer.md`): README and other docs, from the
  tester's capture list.

## The loop

1. The lead settles the behaviour with the owner (questions, plan) and
   briefs the builder with the repo, the branch and the spec.
2. The tester verifies the branch. On FAIL the lead sends its
   findings to the builder, and the tester runs again.
3. On PASS the doc-writer updates the README using the images the tester
   listed in `docs/media/CAPTURES.md`.
4. The lead reruns `scripts/gates.sh` (the README is checked by a
   spec), pushes, runs the local gates as CI, and merges without asking: plugin PR first,
   then the config PR. A tester PASS is the approval.
5. After merging: `git switch main && git pull --ff-only` in both repos.

Anything the tester could not check (mouse, colours, Neovide, feel) is
listed in the final report to the owner, not silently skipped.

## Scripts

All under the config repo's `scripts/` (`${NVIM_CONFIG_REPO:-~/.config/nvim}/scripts/`; each script also finds its
siblings through its own location, so no path is hard-coded):

- `gates.sh [--live] <repo>`: workflow sync, `make test`, `make integration`,
  `make smoke`, `stylua --check`, secrets sweep, adapters check. Prints one line per gate.
- `live_lib.sh`: sourced by `tests/live/*.sh` to run the real config in tmux
  against a throwaway data dir. `LIVE_ISOLATE` names the data dirs the
  plugin writes, so the owner's real ones are never touched.
- `sync_workflow.sh <repo>`: copies `.agents/roles/`, `.agents/workflow.md`,
  `.agents/adapters.conf` and both adapter folders, writes this block into the
  repo's `AGENTS.md` and keeps `CLAUDE.md` as `@AGENTS.md`. `--check` reports drift.
- `gen_adapters.sh [--check]`: generates `.opencode/agents/` and `.claude/agents/`
  from the role files and `.agents/adapters.conf`.
- `secrets_sweep.sh`, `preflight.sh`, `scaffold.sh`: as in the skill.

## Shared dependencies (builder and tester)

- Layout follows nvim-lua/nvim-lua-plugin-template (`.agents/docs/nvim-plugin-template.md`). A plugin that drifts gets a `refactor/template-layout` PR with no behaviour change.
- Use plenary.nvim (`plenary.path`, `plenary.job`, `plenary.async`, `plenary.scandir`, `plenary.busted`) wherever it covers the job, and declare it in the lazy spec `dependencies`.
- Every float, popup and key-legend list comes from `popup.nvim` (`~/dev/hosua/nvim/submodules/popup.nvim`). Never copy window or legend code into a plugin. Tester: FAIL a branch that does.
- CI runs locally: `scripts/gates.sh <repo>` is the CI run, hermetic (empty `XDG_*` dirs, no user config). GitHub Actions workflows stay in `.github/workflows/` but every job has `if: vars.CI_ENABLED == 'true'`, so they skip unless that repo variable is set (`gh variable set CI_ENABLED --body true -R hosua/<repo>`). Never wait on `gh pr checks`. Keep the `if:` on every new job.

## Window template (builder and tester)

Every float, popup and prompt looks like session-mgr's "Load your last session?" prompt. Build it through `popup.nvim`, never by hand. Tester: FAIL a branch that drifts from it.

- The title sits in the top border, centered (`title_pos = "center"`), plain text.
- The key legend is one line in the bottom border (the float `footer`), `key desc` pairs two spaces apart. It is the only place keybinds are listed. Every key that does something is in it, and nothing that does nothing is. The window is at least as wide as the legend, so the border never clips it.
- Keys use icons, not Vim notation: `⏎` for Enter, `␣` for Space, `⇧⏎` for Shift+Enter. Never `<CR>`, `<Space>` or `<S-CR>`. Other keys stay as text (`j/k`, `Esc`, `C-c`, `Tab`).
- No blocky background on the title or the keys. Foreground color only: the title uses a `FloatTitle`-style group with `bg = NONE`, the key group links to `Special` and the description group to `Comment`, both with no `bg`.
- Colors are theme-linked highlight groups, never hard-coded hex.

## Rules that do not bend

- Branches are `feature/<slug>` or `fix/<slug>`; no worktrees, no stash.
- Never test against real user data: integration runs under a throwaway XDG
  tree, live checks isolate the plugin's own data dirs.
- Repo visibility is always given by the owner; a builder never guesses it.
- Commit messages and PR text follow the humanize rules: the concrete change
  in the subject, why in the body, what was run and seen in the test plan.
<!-- nvim-plugin-workflow:end -->
