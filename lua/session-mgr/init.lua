--- session-mgr.nvim: public API.
---
--- setup() is optional: every entry point resolves the config on first use,
--- so the plugin works with `opts = {}` or with no setup call at all.
local M = {}

-- Declared before setup(): setup resets it so a changed `root` is re-checked.
local migrated = false
-- Autoload is a startup thing: once per nvim, however often setup() runs.
local autoload_armed = false

local DEFAULT_KEYS = {
  { "<leader>ss", "save", "session save as" },
  { "<leader>sl", "load", "session load picker" },
  { "<leader>sa", "autosave", "session autosave on/off" },
  { "<leader>sA", "autoload", "session autoload on/off" },
  { "<leader>sn", "new", "session new (start empty)" },
  { "<leader>sS", "save!", "session save default" },
  { "<leader>sL", "all", "session picker, all projects" },
}

--- "300s" reads worse than "5m": whole minutes as minutes, else seconds.
local function every(seconds)
  return seconds % 60 == 0 and ("%dm"):format(seconds / 60) or ("%ds"):format(seconds)
end

--- Switch autosave for this nvim: starts or stops the timer, and the exit
--- save follows the same flag. Not persisted; the next start uses `autosave`
--- from your config again.
--- @param on boolean
--- @param opts { quiet: boolean|nil }|nil quiet: no message
--- @return boolean on
function M.set_autosave(on, opts)
  local cfg = require("session-mgr.config").get()
  cfg.autosave = on
  local timer = require "session-mgr.autosave"
  timer.stop()
  if on and cfg.autosave_interval > 0 then
    timer.start(cfg.autosave_interval * 1000)
  end
  if not (opts and opts.quiet) then
    local when = cfg.autosave_interval > 0 and ("every %s, "):format(every(cfg.autosave_interval)) or ""
    require("session-mgr.session").notify(
      on and ("Autosave on: autosave.vim %son exit and before a load"):format(when) or "Autosave off"
    )
  end
  return on
end

--- @return boolean on
function M.toggle_autosave()
  return M.set_autosave(not require("session-mgr.config").get().autosave)
end

--- Offer autosave.vim once nvim has entered and a UI is attached (a y/N
--- question by default, see `autoload`). Waiting for VimEnter lets a start
--- screen draw first (a load replaces it), and a headless run never gets a
--- UI, so scripts are left alone. Its own augroup, since setup() clears
--- "session-mgr" and would drop the wait.
function M.arm_autoload()
  local group = vim.api.nvim_create_augroup("session-mgr-autoload", { clear = true })
  local function run()
    vim.schedule(function()
      M.ensure_migrated()
      require("session-mgr.session").autoload()
    end)
  end
  local function when_ui()
    if #vim.api.nvim_list_uis() > 0 then
      return run()
    end
    vim.api.nvim_create_autocmd("UIEnter", { group = group, once = true, callback = run })
  end
  if vim.v.vim_did_enter == 1 then
    return when_ui()
  end
  vim.api.nvim_create_autocmd("VimEnter", { group = group, once = true, callback = when_ui })
end

--- @param opts table|nil user overrides, merged over config.defaults
function M.setup(opts)
  local cfg = require("session-mgr.config").resolve(opts)
  migrated = false
  require("session-mgr.approved").reset_declined()
  require("session-mgr.settings").reset_warned()
  local group = vim.api.nvim_create_augroup("session-mgr", { clear = true })
  -- Always registered, since autosave can be switched on later with
  -- set_autosave(). Each save checks its own option.
  vim.api.nvim_create_autocmd("VimLeavePre", {
    group = group,
    desc = "session-mgr: write autosave.vim and re-save the active session",
    callback = function()
      -- The window is a modal over a host process: close it first, so the save never runs with it
      -- open and nvim does not leave while the host is still tearing down.
      local win = package.loaded["session-mgr.ui.window"]
      if win then
        pcall(win.close)
      end
      local session = require "session-mgr.session"
      session.resave_active()
      session.autosave()
    end,
  })
  M.set_autosave(cfg.autosave, { quiet = true })
  -- The same call session.autoload makes: setup(autoload = false) or
  -- autosave = false is the hard off switch, else settings.json decides.
  if require("session-mgr.settings").effective "autoload" ~= "never" and not autoload_armed then
    autoload_armed = true
    M.arm_autoload()
  end
  if cfg.keymaps then
    for _, k in ipairs(DEFAULT_KEYS) do
      vim.keymap.set("n", k[1], ("<cmd>SessionMgr %s<cr>"):format(k[2]), { desc = k[3] })
    end
  end
end

local function current_project()
  return require("session-mgr.project").detect()
end

--- Run `cb(project)` for this directory's project. In a pending directory (a
--- parent of $HOME, or one you cannot read or write) that is not approved
--- yet it asks first (see session.ensure_approved), so `cb`
--- may run after you answer, or never.
--- @param cb fun(project: SessionMgrProject)
function M.with_project(cb)
  M.ensure_migrated()
  require("session-mgr.session").ensure_approved(current_project(), function(project)
    if project then
      cb(project)
    end
  end)
end

--- Import legacy sessions once per nvim instance (and, thanks to the marker
--- file, effectively once ever). Called by every entry point that reads or
--- writes the store, so it happens before the first listing.
function M.ensure_migrated()
  local cfg = require("session-mgr.config").get()
  if migrated or not cfg.migrate_legacy then
    return
  end
  migrated = true
  local migrate = require "session-mgr.migrate"
  if migrate.has_run(cfg.root) then
    return
  end
  local imported, problems = migrate.run(cfg.root, require("session-mgr.project").detect_legacy, cfg.default_name)
  local notify = require("session-mgr.session").notify
  if #imported > 0 then
    local lines = { ("Imported %d legacy session(s); the original files were left untouched:"):format(#imported) }
    for _, a in ipairs(imported) do
      lines[#lines + 1] = ("  %s  ->  %s / %s"):format(vim.fs.basename(a.from), a.project.label, a.name)
    end
    notify(table.concat(lines, "\n"))
  end
  if #problems > 0 then
    notify("Legacy sessions not imported:\n  " .. table.concat(problems, "\n  "), vim.log.levels.WARN)
  end
end

--- Save the current project's session `name`; nil/"" means the default session.
--- In an unapproved pending directory this returns false at once and saves
--- after you answer yes to the question it asks.
--- @param name string|nil
--- @return boolean ok, string|nil err
function M.save(name)
  M.ensure_migrated()
  local cfg = require("session-mgr.config").get()
  local session = require "session-mgr.session"
  local result = { false, "waiting for approval" }
  session.ensure_approved(current_project(), function(project)
    if project then
      result = { session.save(project, (name and name ~= "") and name or cfg.default_name) }
    else
      result = { false, "not approved" }
    end
  end)
  return result[1], result[2]
end

--- Load the current project's session `name`. nil/"" picks the most recently
--- saved one (see session.default_target).
--- @param name string|nil
--- @param on_done fun(ok: boolean)|nil
function M.load(name, on_done)
  M.ensure_migrated()
  local session = require "session-mgr.session"
  session.ensure_approved(current_project(), function(project)
    if not project then
      return (on_done or function() end)(false)
    end
    if name and name ~= "" then
      return session.load(project, name, on_done)
    end
    local target, why = session.default_target(project)
    if not target then
      session.notify(why, vim.log.levels.WARN)
      return (on_done or function() end)(false)
    end
    session.load(project, target, on_done)
  end)
end

--- Start an empty session in this project. See session.new.
--- @param on_done fun(ok: boolean)|nil
function M.new(on_done)
  M.with_project(function()
    require("session-mgr.session").new(on_done)
  end)
end

--- @return boolean ok, string|nil err
function M.rename(old, new)
  M.ensure_migrated()
  local cfg = require("session-mgr.config").get()
  local clean, err = require("session-mgr.validate").name(new)
  if not clean then
    return false, err
  end
  local project = current_project()
  local ok, rerr = require("session-mgr.store").rename(cfg.root, project, old, clean)
  local state = require "session-mgr.state"
  if ok and state.active_in(project) == old then
    state.set_active(project, clean)
  end
  return ok, rerr
end

--- @return boolean ok, string|nil err
function M.delete(name)
  M.ensure_migrated()
  return M.delete_in(current_project(), name)
end

--- Delete one session of any project; forgets it as the active one.
--- Shared by :SessionMgr delete, the picker and the clean-up window.
--- @param project SessionMgrProject
--- @return boolean ok, string|nil err
function M.delete_in(project, name)
  local cfg = require("session-mgr.config").get()
  local ok, err = require("session-mgr.store").remove(cfg.root, project, name)
  local state = require "session-mgr.state"
  if ok and state.active_in(project) == name then
    state.clear()
  end
  return ok, err
end

--- Names of the current project's sessions, default first, then A-Z.
--- @return string[]
function M.names()
  M.ensure_migrated()
  local cfg = require("session-mgr.config").get()
  local names = vim.tbl_map(function(r)
    return r.name
  end, require("session-mgr.store").list(cfg.root, current_project()))
  table.sort(names, function(a, b)
    if (a == cfg.default_name) ~= (b == cfg.default_name) then
      return a == cfg.default_name
    end
    return a:lower() < b:lower()
  end)
  return names
end

--- @return { key: string, name: string }|nil
function M.active()
  return require("session-mgr.state").active()
end

return M
