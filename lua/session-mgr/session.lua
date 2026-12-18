--- Saving and loading: the only module that runs :mksession and :source.
local config = require "session-mgr.config"
local guard = require "session-mgr.guard"
local hints = require "session-mgr.hints"
local paths = require "session-mgr.paths"
local state = require "session-mgr.state"
local store = require "session-mgr.store"
local validate = require "session-mgr.validate"
local approved = require "session-mgr.approved"
local ignore = require "session-mgr.ignore"
local settings = require "session-mgr.settings"
local project_mod = require "session-mgr.project"

local M = {}
local TITLE = "session-mgr"
--- Session name `autosave` writes to, so the file is <project>/autosave.vim.
M.AUTOSAVE_NAME = "autosave"

--- Messages go to a corner toast when there is a UI to draw it on, else to
--- vim.notify (headless, or toast = false). Warnings and errors always show.
local function notify(msg, level)
  local cfg = config.get()
  if not (cfg.notify or (level or 0) >= vim.log.levels.WARN) then
    return
  end
  local ok, ui = pcall(require, "opentui.ui")
  if ok and cfg.toast and #vim.api.nvim_list_uis() > 0 then
    local lvl = level or vim.log.levels.INFO
    local lines = vim.split(msg, "\n", { plain = true })
    local opts = {
      level = lvl >= vim.log.levels.ERROR and "error" or lvl >= vim.log.levels.WARN and "warn" or "info",
      timeout_ms = lvl >= vim.log.levels.WARN and 7000 or 4500,
      position = "bottom_right",
      -- A toast that survives the dialog or window that just closed (the cursor moves back).
      close_on_activity = false,
    }
    if not pcall(ui.toast, lines, opts) then
      -- An older core takes no close_on_activity: let the focus settle first.
      opts.close_on_activity = nil
      vim.defer_fn(function()
        pcall(ui.toast, lines, opts)
      end, 150)
    end
  else
    vim.notify(msg, level or vim.log.levels.INFO, { title = TITLE })
  end
end
M.notify = notify

--- Run a user hook or fire a User autocmd; a failing hook must never break a save.
local function emit(event, ctx)
  local hook = config.get().hooks[event]
  if hook then
    local ok, err = pcall(hook, ctx)
    if not ok then
      notify(("hooks.%s failed: %s"):format(event, err), vim.log.levels.WARN)
    end
  end
  local pattern = "SessionMgr" .. event:gsub("^%l", string.upper):gsub("_(%l)", function(c)
    return c:upper()
  end)
  pcall(vim.api.nvim_exec_autocmds, "User", { pattern = pattern, data = ctx, modeline = false })
end

--- Close windows that would come back as empty splits: floats, file trees,
--- quickfix and friends. Never closes the last window of a tab.
--- @return boolean tree_was_open
local function close_special_windows()
  local cfg = config.get().close_before_save
  local tree_was_open = false
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_is_valid(win) then
      local buf = vim.api.nvim_win_get_buf(win)
      local ft, bt = vim.bo[buf].filetype, vim.bo[buf].buftype
      local is_float = vim.api.nvim_win_get_config(win).relative ~= ""
      local special = is_float or vim.tbl_contains(cfg.filetypes, ft) or vim.tbl_contains(cfg.buftypes, bt)
      local tab_wins = #vim.api.nvim_tabpage_list_wins(vim.api.nvim_win_get_tabpage(win))
      if special and (is_float or tab_wins > 1) then
        tree_was_open = tree_was_open or ft == "NvimTree"
        pcall(vim.api.nvim_win_close, win, false)
      end
    end
  end
  return tree_was_open
end

local function reopen_tree()
  local ok, api = pcall(require, "nvim-tree.api")
  if ok then
    local win = vim.api.nvim_get_current_win()
    pcall(api.tree.open)
    pcall(vim.api.nvim_set_current_win, win)
  end
end

--- The "Reload with ..." line, naming the key the user really has. load!
--- opens the latest session, which a save of "default" has just become.
local function reload_hint(name)
  local cfg = config.get()
  local cmd = (name == cfg.default_name) and ":SessionMgr load!" or (":SessionMgr load " .. name)
  local key = hints.key_for "load"
  return key and ("Reload with %s  or  %s"):format(cmd, key) or ("Reload with " .. cmd)
end

--- @param project SessionMgrProject
--- @param raw_name string
--- @param opts { silent: boolean|nil, background: boolean|nil }|nil
---   silent: no success message. background: an autosave; keep your windows
---   open and leave the active session as it is.
--- @return boolean ok, string|nil err
function M.save(project, raw_name, opts)
  local cfg = config.get()
  local background = opts and opts.background or false
  if project.kind == "pending" then
    local why = ("%s (%s) has not been approved for sessions"):format(
      paths.tilde(project.root, vim.uv.os_homedir()),
      project_mod.reason_short(project.pending_reason)
    )
    if not background then
      notify("Not saved: " .. why, vim.log.levels.WARN)
    end
    return false, why
  end
  local name, err = validate.name(raw_name)
  if not name then
    notify("Not saved: " .. err, vim.log.levels.ERROR)
    return false, err
  end
  local file = paths.session_file(cfg.root, project.key, name)
  local ctx = { project = project, name = name, file = file, autosave = background }
  if vim.fn.mkdir(vim.fs.dirname(file), "p") == 0 then
    err = "cannot create " .. vim.fs.dirname(file)
    notify("Not saved: " .. err, vim.log.levels.ERROR)
    return false, err
  end

  emit("pre_save", ctx)
  -- :mksession already skips floats, quickfix and nofile windows. Closing them
  -- first only keeps manual saves tidy, and a timer must not shut your windows.
  local tree_was_open = not background and close_special_windows()
  local saved_ssop = vim.o.sessionoptions
  if cfg.sessionoptions then
    vim.o.sessionoptions = table.concat(cfg.sessionoptions, ",")
  end
  local ok, mk_err = pcall(vim.cmd.mksession, { args = { vim.fn.fnameescape(file) }, bang = true })
  vim.o.sessionoptions = saved_ssop
  if tree_was_open and cfg.reopen_after_save then
    reopen_tree()
  end
  if not ok then
    notify("Not saved: " .. tostring(mk_err), vim.log.levels.ERROR)
    return false, tostring(mk_err)
  end

  local stored, store_err = store.touch_saved(cfg.root, project, name)
  if not stored then
    notify("Saved, but the index was not updated: " .. tostring(store_err), vim.log.levels.WARN)
  end
  if not background then
    state.set_active(project, name)
  end
  emit("post_save", ctx)
  if not (opts and opts.silent) then
    notify(
      ("Saved %s\nProject: %s\n%s"):format(
        vim.fn.fnamemodify(file, ":~"),
        project_mod.describe(project),
        reload_hint(name)
      )
    )
  end
  return true
end

--- Re-save the ACTIVE session if `resave_active` is on. Never creates a
--- session: with nothing active, or with the file gone, it does nothing.
--- @return boolean saved
function M.resave_active()
  local cfg = config.get()
  local project, name = state.active_target()
  if not (cfg.resave_active and project and name) or not store.exists(cfg.root, project.key, name) then
    return false
  end
  return (M.save(project, name, { silent = true }))
end

--- True when some listed buffer is a file. A start screen, an empty buffer
--- or an ignored one (a COMMIT_EDITMSG) is not worth a session, and saving
--- it would replace a good autosave.vim.
local function has_files()
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if
      vim.bo[buf].buflisted
      and vim.bo[buf].buftype == ""
      and vim.api.nvim_buf_get_name(buf) ~= ""
      and not ignore.is_ignored(buf)
    then
      return true
    end
  end
  return false
end

--- Write the current layout to this project's "autosave" session if
--- `autosave` is on, a file is open, and the current buffer is not an ignored
--- one. Never asks anything: a pending directory (parent of $HOME, or one you
--- cannot read or write) that is not approved is skipped.
--- @return boolean saved
function M.autosave()
  if not (config.get().autosave and has_files() and not ignore.is_ignored(0)) then
    return false
  end
  local project = project_mod.detect()
  if project.kind == "pending" then
    return false
  end
  return (M.save(project, M.AUTOSAVE_NAME, { silent = true, background = true }))
end

--- Make sure `project` may hold sessions, then call `cb(project)`. Anything
--- but a pending directory calls back at once. For that one, ask
--- (once ever per directory: a yes is written to approved_roots.json); a no
--- calls `cb(nil)`.
--- @param project SessionMgrProject
--- @param cb fun(project: SessionMgrProject|nil)
function M.ensure_approved(project, cb)
  if project.kind ~= "pending" then
    return cb(project)
  end
  local cfg = config.get()
  local home = vim.uv.os_homedir()
  require("session-mgr.prompt").ask_approve({
    project = project,
    sessions_root = cfg.root,
    home = home,
    owner = require("session-mgr.access").owner(project.root),
  }, function(yes)
    local where = paths.tilde(project.root, home)
    if not yes then
      approved.decline(project.root)
      notify(("No session for %s in this nvim run: autosave and autoload skip it"):format(where))
      return cb(nil)
    end
    local ok, err = approved.add(cfg.root, project.root)
    if not ok then
      notify(
        ("Not approved: could not write %s: %s"):format(approved.file(cfg.root), tostring(err)),
        vim.log.levels.ERROR
      )
      return cb(nil)
    end
    cb(project_mod.detect(project.root))
  end)
end

--- Which session `load!` (no name) and the startup autoload open in
--- `project`: the most recently saved one (newest `updated`), not counting
--- autosave. "default" is an ordinary name here. With no other session,
--- autosave.vim, while autosave is on.
--- @param project SessionMgrProject
--- @return string|nil name, string|nil why  why: the message when nothing fits
function M.default_target(project)
  local cfg = config.get()
  local idx = store.read(cfg.root, project.key, project)
  local best, best_t
  for name, e in pairs(idx.sessions) do
    if name ~= M.AUTOSAVE_NAME then
      local t = e.updated or 0
      if not best or t > best_t or (t == best_t and name < best) then
        best, best_t = name, t
      end
    end
  end
  if best then
    return best
  end
  if idx.sessions[M.AUTOSAVE_NAME] then
    if cfg.autosave then
      return M.AUTOSAVE_NAME
    end
    return nil,
      ("No saved session for %s. Autosave is off, so autosave.vim is skipped: :SessionMgr load %s"):format(
        project_mod.describe(project),
        M.AUTOSAVE_NAME
      )
  end
  return nil, ("No session for %s"):format(project_mod.describe(project))
end

--- Source `file`, after proving it lives under the sessions root: a session
--- file is Vimscript, and sourcing runs it.
local function source(file)
  local cfg = config.get()
  local real_root, real_file = vim.uv.fs_realpath(cfg.root), vim.uv.fs_realpath(file)
  if not (real_root and real_file and paths.is_under(real_root, real_file)) then
    return false, "refusing to source a file outside " .. cfg.root
  end
  local ok, err = pcall(vim.cmd.source, vim.fn.fnameescape(real_file))
  return ok, ok and nil or tostring(err)
end

--- Before wiping every buffer: ask about unsaved buffers and running
--- terminals, then run `go`, or call on_done(false) if you cancel.
--- @param verb "load"|"clear" names the button ("discard & load")
--- @param failed string message prefix when :wall fails
local function after_guard(verb, failed, go, on_done)
  local loss = guard.collect()
  if guard.is_clean(loss) then
    return go()
  end
  guard.ask(loss, function(choice)
    if choice == "write" then
      local ok, err = pcall(vim.cmd.wall)
      if not ok then
        notify(failed .. ", :wall failed: " .. tostring(err), vim.log.levels.ERROR)
        return on_done(false)
      end
      go()
    elseif choice == "discard" then
      go()
    else
      on_done(false)
    end
  end, verb)
end

--- @param project SessionMgrProject the project the session belongs to
--- @param name string
--- @param on_done fun(ok: boolean)|nil
--- @param opts { silent: boolean|nil }|nil silent: no "Loaded ..." message
function M.load(project, name, on_done, opts)
  on_done = on_done or function() end
  local cfg = config.get()
  local file = paths.session_file(cfg.root, project.key, name)
  if not vim.uv.fs_stat(file) then
    notify(("No session named %q for %s"):format(name, project_mod.describe(project)), vim.log.levels.WARN)
    return on_done(false)
  end
  local ctx = { project = project, name = name, file = file }

  local function go()
    -- Switching away: keep the session being left up to date first. Skipped
    -- when reloading the active session itself, which would defeat "load".
    if not (state.active_in(project) == name) then
      M.resave_active()
    end
    -- The layout a load is about to wipe goes to autosave.vim, so a wrong
    -- load can be undone. Not when loading this project's autosave: that
    -- would overwrite the very file being loaded.
    if not (name == M.AUTOSAVE_NAME and project.key == project_mod.detect().key) then
      M.autosave()
    end
    emit("pre_load", ctx)
    if cfg.load.replace then
      vim.cmd "silent! %bwipeout!"
    end
    local ok, err = source(file)
    if not ok then
      notify(("Could not load %s: %s"):format(name, err), vim.log.levels.ERROR)
      return on_done(false)
    end
    store.touch_loaded(cfg.root, project, name)
    state.set_active(project, name)
    emit("post_load", ctx)
    if not (opts and opts.silent) then
      notify(("Loaded %s (%s)"):format(name, project_mod.describe(project)))
    end
    on_done(true)
  end

  if not cfg.load.replace then
    return go()
  end
  after_guard("load", "Not loaded", go, on_done)
end

--- How to reach a subcommand: the user's own key if they mapped one,
--- else the command itself.
local function key_or_cmd(sub)
  return hints.key_for(sub) or (":SessionMgr " .. sub)
end

--- Start over: wipe every buffer, window and tab and leave no session
--- active. The layout being left goes to autosave.vim first (and to the
--- active session with resave_active), so `:SessionMgr load autosave`
--- brings it back until the next autosave.
--- @param on_done fun(ok: boolean)|nil
function M.new(on_done)
  on_done = on_done or function() end
  after_guard("clear", "Not cleared", function()
    M.resave_active()
    M.autosave()
    vim.cmd "silent! %bwipeout!"
    vim.cmd "silent! tabonly!"
    vim.cmd "silent! only!"
    state.clear()
    notify(("New session: nothing open. Save it with %s"):format(key_or_cmd "save"))
    on_done(true)
  end, on_done)
end

local function is_dir(path)
  local st = vim.uv.fs_stat(path)
  return st ~= nil and st.type == "directory"
end

local function depth(path)
  local n = 0
  for _ in path:gmatch "[^/]+" do
    n = n + 1
  end
  return n
end

--- The directory nvim was started on (`nvim ./dest/folder`): when every
--- argument is a directory, the one closest to `/` (fewest path components,
--- the earliest argument on a tie), else nil. A file argument means the user
--- wants that file, not a session.
--- @param args string[]
--- @param isdir (fun(path: string): boolean)|nil
--- @return string|nil
function M.start_dir(args, isdir)
  isdir = isdir or is_dir
  if #args == 0 then
    return nil
  end
  local best, best_depth
  for _, a in ipairs(args) do
    if not isdir(a) then
      return nil
    end
    local dir = vim.fs.normalize(vim.fn.fnamemodify(a, ":p"))
    local d = depth(dir)
    if not best_depth or d < best_depth then
      best, best_depth = dir, d
    end
  end
  return best
end

--- True when nvim looks freshly started: no file arguments (directory
--- arguments are fine, see start_dir), no named or modified buffer other
--- than a directory one, no active session, and no float focused (a picker
--- the first :SessionMgr opened).
local function fresh_start()
  if state.active() then
    return false
  end
  if vim.fn.argc(-1) > 0 and not M.start_dir(vim.fn.argv(-1, -1)) then
    return false
  end
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    local name = vim.api.nvim_buf_get_name(buf)
    if vim.bo[buf].buflisted and ((name ~= "" and not is_dir(name)) or vim.bo[buf].modified) then
      return false
    end
  end
  return vim.api.nvim_win_get_config(0).relative == ""
end

--- Offer this project's latest session (default_target) once nvim has started without files.
--- What happens comes from settings.effective("autoload"): "prompt" asks
--- first (default No), "always" loads it, "never" does nothing (so does
--- setup() with autoload = false or autosave off). Y, N and Shift+Enter in
--- the question save "always" or "never" to settings.json. Nothing is offered while an ignored
--- buffer is open, or in a pending directory you have not approved (a parent
--- of $HOME, or one you cannot read or write). It only asks to approve one
--- that already holds an autosave.vim. Never loads
--- without a yes. `on_done(true)` means the session was loaded.
--- @param on_done fun(loaded: boolean)|nil
function M.autoload(on_done)
  on_done = on_done or function() end
  local cfg = config.get()
  local mode = settings.effective "autoload"
  if mode == "never" or not fresh_start() or ignore.any_open() then
    return on_done(false)
  end
  -- `nvim ./dest/folder`: the session is that folder's, so work from there.
  local dir = vim.fn.argc(-1) > 0 and M.start_dir(vim.fn.argv(-1, -1)) or nil
  if dir and vim.fs.normalize(vim.fn.getcwd()) ~= dir then
    vim.cmd.cd(vim.fn.fnameescape(dir))
  end
  local project = project_mod.detect()
  if project.kind == "pending" and approved.is_declined(project.root) then
    return on_done(false)
  end
  if not M.default_target(project) then
    return on_done(false)
  end

  -- `extra` is a second line for the message: what a remembered answer set.
  local function load(p, target, extra)
    M.load(p, target, function(ok)
      if ok then
        notify(
          ("Loaded %s (%s). You can start a new session with %s"):format(
            target,
            project_mod.describe(p),
            key_or_cmd "new"
          ) .. (extra and ("\n" .. extra) or "")
        )
      end
      on_done(ok)
    end, { silent = true })
  end

  M.ensure_approved(project, function(p)
    if not p or not fresh_start() then
      return on_done(false)
    end
    local target = M.default_target(p)
    if not target then
      return on_done(false)
    end
    if mode == "always" then
      return load(p, target)
    end
    local saved = store.read(cfg.root, p.key, p).sessions[target]
    require("session-mgr.prompt").ask_autoload({
      project = p,
      name = target,
      saved = saved and saved.updated,
      now = os.time(),
      home = vim.uv.os_homedir(),
    }, function(yes, remember)
      local extra
      if remember then
        local value = yes and "always" or "never"
        local saved, err = settings.set("autoload", value)
        if saved then
          extra = ('Autoload is now "%s". Change it with :SessionMgr settings'):format(value)
        else
          notify("Could not save the answer: " .. tostring(err), vim.log.levels.ERROR)
        end
      end
      if yes and fresh_start() then
        return load(p, target, extra)
      end
      notify(
        ("Session %s not loaded. Load it later with %s"):format(target, key_or_cmd "load!")
          .. (extra and ("\n" .. extra) or "")
      )
      on_done(false)
    end)
  end)
end

return M
