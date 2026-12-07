--- The session manager window: one `ui.tabs` of the OpenTUI core with four tabs (Sessions,
--- Cleanup, Settings). This is glue only. The tab specs come from ui/view (pure), the
--- window and its keys from the core, and every session decision from the modules that already
--- held it (store, session, cleanup, settings). Rows carry ids; the data behind an id is looked
--- up here, in Lua.
local cleanup = require "session-mgr.cleanup"
local config = require "session-mgr.config"
local settings = require "session-mgr.settings"
local state_mod = require "session-mgr.state"
local store = require "session-mgr.store"
local validate = require "session-mgr.validate"
local view = require "session-mgr.ui.view"

local M = {}

M.ID = "session-mgr"

--- The one open window. @type table|nil
local W

local function notify(msg, level)
  require("session-mgr.session").notify(msg, level)
end

--- The core, or nil with one error saying how to get it.
--- @return table|nil ui
local function core()
  local ok, ui = pcall(require, "opentui.ui")
  if not ok then
    notify(
      "session-mgr needs hosua/opentui.nvim (add it to the plugin's dependencies): " .. tostring(ui),
      vim.log.levels.ERROR
    )
    return nil
  end
  return ui
end

--- Whether the installed core offers an optional field (`opentui.ui.features`).
--- @param name string
--- @return boolean
local function core_feature(name)
  local ok, ui = pcall(require, "opentui.ui")
  return ok and ui.features ~= nil and ui.features[name] == true
end

local function project_of(row)
  return { key = row.key, root = row.root or "", label = row.label, is_git = row.is_git }
end
M.project_of = project_of

--- Whether the folder a project was saved from is gone. Asked once per project key.
--- @return fun(row: SessionMgrRow): boolean
local function gone_checker()
  local seen = {}
  return function(row)
    if not row.root or row.root == "" then
      return false
    end
    if seen[row.key] == nil then
      seen[row.key] = vim.uv.fs_stat(row.root) == nil
    end
    return seen[row.key]
  end
end

local function annotate(rows, gone)
  for _, r in ipairs(rows) do
    r.gone = gone(r) or nil
  end
  return rows
end

--- Everything the tabs show, read from disk and from this nvim. Not pure.
--- @return table snapshot
local function snapshot()
  require("session-mgr").ensure_migrated()
  local cfg = config.get()
  local project = require("session-mgr.project").detect()
  local gone = gone_checker()
  local all = annotate(store.list_all(cfg.root), gone)
  local here, others = {}, {}
  for _, r in ipairs(all) do
    if r.key == project.key then
      here[#here + 1] = r
    else
      others[#others + 1] = r
    end
  end
  -- The current project may have no index yet; list() knows its files anyway.
  if #here == 0 then
    here = annotate(store.list(cfg.root, project), gone)
  end
  local by_id = {}
  for _, r in ipairs(all) do
    by_id[view.id(r)] = r
  end
  for _, r in ipairs(here) do
    by_id[view.id(r)] = r
  end
  local load, source, locked = settings.get "autoload"
  return {
    cfg = cfg,
    project = project,
    all = all,
    here = here,
    others = others,
    by_id = by_id,
    gone = gone,
    status = { autosave = cfg.autosave, interval = cfg.autosave_interval, autoload = load, locked = locked },
    source = source,
  }
end

local function view_opts(snap)
  return {
    now = os.time(),
    default_name = snap.cfg.default_name,
    active = state_mod.active(),
    gone = snap.gone,
  }
end

local function sessions_sections(snap, collapse_others)
  return view.sessions_sections {
    here = snap.here,
    others = snap.others,
    project = snap.project,
    status = snap.status,
    opts = view_opts(snap),
    collapse_others = collapse_others,
    status_last = core_feature "search_filter",
  }
end

local function file_size(row)
  local st = row.file and vim.uv.fs_stat(row.file)
  return st and st.size or nil
end

local function cleanup_sections(snap)
  return view.cleanup_sections(W and W.cl or cleanup.new(snap.all, "all"), { now = os.time(), size = file_size })
end

local function settings_sections(snap)
  local file = settings.read()
  return view.settings_sections {
    settings = settings.rows(),
    autosave = snap.cfg.autosave,
    interval = snap.cfg.autosave_interval,
    root = snap.cfg.root,
    file = settings.file(),
    default_name = snap.cfg.default_name,
    home = vim.env.HOME,
    file_error = file.status == "error" and file.err or nil,
  }
end

local function patch_sections(sections)
  local out = {}
  for _, s in ipairs(sections) do
    out[s.id] = { rows = s.rows }
  end
  return out
end

local function open_handle()
  return W and W.handle and W.handle:is_open() and W.handle or nil
end

local function marks_of(state)
  local ids = {}
  for _, r in ipairs(cleanup.marked(state)) do
    ids[#ids + 1] = cleanup.id(r)
  end
  return ids
end

--- The sessions a Cleanup scope covers.
--- @param snap table
--- @param scope "all"|"project"
--- @return SessionMgrRow[]
function M.scope_rows(snap, scope)
  return scope == "all" and snap.all or snap.here
end

--- Re-read the disk and push every tab. Cheap: a few small files.
function M.refresh()
  local h = open_handle()
  if not h then
    return
  end
  local snap = snapshot()
  W.snap = snap
  W.cl = cleanup.set_rows(W.cl, M.scope_rows(snap, W.cl.scope))
  h:update {
    tabs = {
      sessions = { sections = patch_sections(sessions_sections(snap)) },
      cleanup = { sections = patch_sections(cleanup_sections(snap)), marks = marks_of(W.cl) },
      settings = { sections = patch_sections(settings_sections(snap)) },
    },
  }
end

--- Push only the Cleanup tab (a filter or a mark changed).
local function push_cleanup()
  local h = open_handle()
  if not h then
    return
  end
  h:update {
    tabs = { cleanup = { sections = patch_sections(cleanup_sections(W.snap)), marks = marks_of(W.cl) } },
  }
end

-- Actions ----------------------------------------------------------------------------------

local function session_of(ctx)
  local id = ctx.row and ctx.row.id
  return id and W and W.snap.by_id[id] or nil
end

local function no_session()
  notify("Select a session first", vim.log.levels.WARN)
end

local function close_then(fn)
  local h = open_handle()
  if h then
    h:close "select"
  end
  -- Sourcing a session while the window is the current one would restore the layout around it,
  -- so wait (events keep running) until the host has gone.
  vim.schedule(function()
    if h then
      vim.wait(1500, function()
        return not h:is_open()
      end, 10)
    end
    fn()
  end)
end

local function load_session(row)
  close_then(function()
    require("session-mgr.session").load(project_of(row), row.name)
  end)
end

local function save_here(name)
  close_then(function()
    require("session-mgr").save(name)
  end)
end

local function rename_session(row)
  local ui = core()
  if not ui then
    return
  end
  local root = config.get().root
  ui.input {
    id = "session-mgr.rename",
    title = ("Rename %s"):format(row.name),
    prompt = "New name",
    default = row.name,
    validate = function(text)
      local clean, err = validate.name(text)
      if not clean then
        return err
      end
      if clean ~= row.name and store.exists(root, row.key, clean) then
        return ("%s.vim already exists in %s"):format(clean, row.label)
      end
    end,
    on_submit = function(text)
      if not text then
        return
      end
      local clean = validate.name(text)
      if clean and clean ~= row.name then
        local ok, err = store.rename(root, project_of(row), row.name, clean)
        if ok and state_mod.active_in(project_of(row)) == row.name then
          state_mod.set_active(project_of(row), clean)
        end
        if not ok then
          notify("Not renamed: " .. tostring(err), vim.log.levels.ERROR)
        end
      end
      M.refresh()
    end,
  }
end

local function delete_session(row)
  local ui = core()
  if not ui then
    return
  end
  local cfg = config.get()
  local function really()
    local ok, err = require("session-mgr").delete_in(project_of(row), row.name)
    if not ok then
      notify("Not deleted: " .. tostring(err), vim.log.levels.ERROR)
    end
    M.refresh()
  end
  if row.name == cfg.default_name and cfg.confirm.delete_default_twice then
    ui.confirm {
      title = "Really delete the DEFAULT session?",
      danger = true,
      lines = { ":SessionMgr load! opens the most recently saved session, not this name." },
      choices = { { key = "y", label = "delete it" }, { key = "n", label = "keep", default = true } },
      on_choice = function(key)
        if key == "y" then
          really()
        end
      end,
    }
  else
    really()
  end
end

local function toggle_autosave()
  require("session-mgr.commands").subcommands.autosave {}
  M.refresh()
end

local function toggle_autoload()
  require("session-mgr.commands").subcommands.autoload {}
  M.refresh()
end

local function sessions_select(row, _)
  if not row then
    return
  end
  if row.id == "@autosave" then
    return toggle_autosave()
  elseif row.id == "@autoload" then
    return toggle_autoload()
  end
  local data = W.snap.by_id[row.id]
  if data then
    load_session(data)
  end
end

local function sessions_action(action, ctx)
  if action == "autosave" then
    return toggle_autosave()
  elseif action == "autoload" then
    return toggle_autoload()
  elseif action == "save" then
    return require("session-mgr.ui.save").open { on_done = M.refresh }
  elseif action == "save_default" then
    return save_here ""
  elseif action == "new" then
    return close_then(function()
      require("session-mgr").new()
    end)
  elseif action == "procs" then
    return close_then(function()
      require("session-mgr.procs").open()
    end)
  end
  local row = session_of(ctx)
  if not row then
    return no_session()
  end
  if action == "rename" then
    rename_session(row)
  elseif action == "delete" then
    delete_session(row)
  end
end

-- Cleanup ----------------------------------------------------------------------------------

--- The marks the core holds become the state's marks (a ␣ is never seen by Lua until an action).
local function sync_marks(ctx)
  if ctx and ctx.marked then
    local marks = {}
    for _, id in ipairs(ctx.marked) do
      marks[id] = true
    end
    W.cl.marks = marks
  end
end

local function set_cl(next_state)
  W.cl = next_state
  push_cleanup()
end

local function remove_rows(rows)
  local sm = require "session-mgr"
  local n, errs = 0, {}
  for _, r in ipairs(rows) do
    local ok, err = sm.delete_in(project_of(r), r.name)
    if ok then
      n = n + 1
    else
      errs[#errs + 1] = ("%s/%s: %s"):format(r.label, r.name, tostring(err))
    end
  end
  return n, errs
end
M._remove_rows = remove_rows

--- The lines of the delete confirm. Pure.
--- @param rows table[]
--- @param all boolean|nil name every row (default: whatever the core can show; an older core
---   cannot scroll a tall body, so it keeps the cap of eight)
--- @return string[]
function M.confirm_lines(rows, all)
  if all == nil then
    all = core_feature "key_marks"
  end
  local lines = {}
  for i, r in ipairs(rows) do
    if not all and i > 8 then
      lines[#lines + 1] = ("… and %d more"):format(#rows - 8)
      break
    end
    lines[#lines + 1] = ("• %s  in %s"):format(r.name, r.label)
  end
  return lines
end

local function delete_marked()
  local ui = core()
  if not ui then
    return
  end
  local marked = cleanup.marked(W.cl)
  if #marked == 0 then
    return notify("Nothing is marked. Press ␣ to mark a session.", vim.log.levels.WARN)
  end
  local all_deletable, active_row = cleanup.split_active(marked, state_mod.active())
  -- A `default` session is asked about apart, like on the Sessions tab (No is the default answer).
  local cfg = config.get()
  local deletable, defaults = {}, {}
  for _, r in ipairs(all_deletable) do
    if r.name == cfg.default_name and cfg.confirm.delete_default_twice then
      defaults[#defaults + 1] = r
    else
      deletable[#deletable + 1] = r
    end
  end
  local function finish(n, errs, skipped)
    local msg = ("Deleted %d session%s"):format(n, n == 1 and "" or "s")
    if #skipped > 0 then
      local names = vim.tbl_map(function(r)
        return r.name .. " (" .. r.label .. ")"
      end, skipped)
      msg = msg .. "\nKept: " .. table.concat(names, ", ")
    end
    if #errs > 0 then
      msg = msg .. "\nFailed:\n" .. table.concat(errs, "\n")
    end
    notify(msg, #errs > 0 and vim.log.levels.ERROR or nil)
    M.refresh()
    -- the confirms took the focus: give it back, so the next key still reaches the list
    local h = open_handle()
    if h then
      h:focus()
    end
  end
  local function ask_active(n, errs, skipped)
    if not active_row then
      return finish(n, errs, skipped)
    end
    ui.confirm {
      title = ("Delete the loaded session %s?"):format(active_row.name),
      danger = true,
      lines = M.confirm_lines { active_row },
      choices = { { key = "d", label = "delete it" }, { key = "n", label = "keep", default = true } },
      on_choice = function(key)
        if key == "d" then
          local n2, e2 = remove_rows { active_row }
          return finish(n + n2, vim.list_extend(errs, e2), skipped)
        end
        skipped[#skipped + 1] = active_row
        finish(n, errs, skipped)
      end,
    }
  end
  local function ask_defaults(n, errs, skipped)
    if #defaults == 0 then
      return ask_active(n, errs, skipped)
    end
    ui.confirm {
      title = ("Really delete the DEFAULT session%s?"):format(#defaults == 1 and "" or "s"),
      danger = true,
      lines = vim.list_extend(
        M.confirm_lines(defaults),
        { ":SessionMgr load! opens the most recently saved session, not this name." }
      ),
      choices = { { key = "y", label = "delete it" }, { key = "n", label = "keep", default = true } },
      on_choice = function(key)
        if key == "y" then
          local n2, e2 = remove_rows(defaults)
          return ask_active(n + n2, vim.list_extend(errs, e2), skipped)
        end
        vim.list_extend(skipped, defaults)
        ask_active(n, errs, skipped)
      end,
    }
  end
  if #all_deletable == 0 then
    return ask_active(0, {}, {})
  end
  ui.confirm {
    title = ("Delete %d session%s?"):format(#all_deletable, #all_deletable == 1 and "" or "s"),
    danger = true,
    lines = M.confirm_lines(all_deletable),
    choices = { { key = "d", label = "delete them" }, { key = "n", label = "keep", default = true } },
    on_choice = function(key)
      if key ~= "d" then
        return
      end
      local n, errs = remove_rows(deletable)
      ask_defaults(n, errs, {})
    end,
  }
end

local function filter_older()
  local ui = core()
  if not ui then
    return
  end
  ui.input {
    id = "session-mgr.older",
    title = "Older than",
    prompt = "2026-01-31, 30d, 2w, 6m (empty clears)",
    default = "",
    validate = function(text)
      if vim.trim(text) == "" then
        return nil
      end
      local _, err = cleanup.parse_date(text, os.time())
      return err
    end,
    on_submit = function(text)
      if text == nil or not W then
        return
      end
      if vim.trim(text) == "" then
        return set_cl(cleanup.set_filters(W.cl, { older_than = false }))
      end
      local ts = cleanup.parse_date(text, os.time())
      if ts then
        set_cl(cleanup.set_filters(W.cl, { older_than = ts }))
      end
    end,
  }
end

local function toggle_scope()
  local scope = W.cl.scope == "all" and "project" or "all"
  W.cl.filters.project = nil
  W.cl = cleanup.set_rows(W.cl, M.scope_rows(W.snap, scope), scope)
  push_cleanup()
end

local function cleanup_action(action, ctx)
  sync_marks(ctx)
  if action == "mark_all" then
    set_cl(cleanup.mark_visible(W.cl))
  elseif action == "unmark_all" then
    set_cl(cleanup.unmark_all(W.cl))
  elseif action == "never" then
    set_cl(cleanup.set_filters(W.cl, { never = not W.cl.filters.never }))
  elseif action == "gone" then
    set_cl(cleanup.set_filters(W.cl, { gone = not W.cl.filters.gone }))
  elseif action == "older" then
    filter_older()
  elseif action == "scope" then
    toggle_scope()
  elseif action == "clear" then
    set_cl(cleanup.clear_filters(W.cl))
  elseif action == "delete" then
    delete_marked()
  end
end

-- Settings ---------------------------------------------------------------------------------

--- "300", "300s", "5m", "0" as seconds.
--- @param text string
--- @return integer|nil seconds, string|nil err
function M.parse_interval(text)
  text = vim.trim(text or "")
  local n, unit = text:match "^(%d+)%s*([smSM]?)$"
  if not n then
    return nil, "use seconds or minutes: 300, 90s, 5m (0 = only on exit and before a load)"
  end
  local seconds = tonumber(n) * ((unit == "m" or unit == "M") and 60 or 1)
  if seconds ~= 0 and seconds < 10 then
    return nil, "0 (only on exit) or at least 10 seconds"
  end
  if seconds > 86400 then
    return nil, "at most 24 hours"
  end
  return seconds
end

local function edit_interval()
  local ui = core()
  if not ui then
    return
  end
  local cfg = config.get()
  ui.input {
    id = "session-mgr.interval",
    title = "Autosave interval",
    prompt = "seconds, or 5m (0 = only on exit)",
    default = tostring(cfg.autosave_interval),
    validate = function(text)
      local _, err = M.parse_interval(text)
      return err
    end,
    on_submit = function(text)
      local seconds = text and M.parse_interval(text)
      if not seconds then
        return
      end
      config.get().autosave_interval = seconds
      require("session-mgr").set_autosave(config.get().autosave, { quiet = true })
      notify("Autosave interval is " .. view.every(seconds) .. " until nvim exits")
      M.refresh()
    end,
  }
end

local function settings_change(id)
  if id == "autosave" then
    toggle_autosave()
  elseif id == "interval" then
    edit_interval()
  elseif settings.SCHEMA[id] then
    local row
    for _, r in ipairs(settings.rows()) do
      if r.key == id then
        row = r
      end
    end
    if row and row.locked then
      notify(
        ("%s is set by setup() (%s), so settings.json cannot change it"):format(id, row.locked),
        vim.log.levels.WARN
      )
      return
    end
    local ok, err = settings.cycle(id)
    if not ok then
      notify("Could not save the setting: " .. tostring(err), vim.log.levels.ERROR)
    end
    M.refresh()
  end
end

local function settings_action(action, ctx)
  local id = ctx.row and ctx.row.id
  if action == "change" then
    return id and settings_change(id)
  elseif action == "reset" then
    if not (id and settings.SCHEMA[id]) then
      return notify("Only the options stored in settings.json can be reset", vim.log.levels.WARN)
    end
    local ok, err = settings.reset(id)
    if not ok then
      notify("Could not save the setting: " .. tostring(err), vim.log.levels.ERROR)
    end
    M.refresh()
  elseif action == "edit" then
    close_then(function()
      local path = settings.file()
      vim.fn.mkdir(vim.fn.fnamemodify(path, ":h"), "p")
      vim.cmd.split(vim.fn.fnameescape(path))
    end)
  end
end

-- Spec -------------------------------------------------------------------------------------

--- The keys of each tab. Pure. A lower `priority` stays longer when the legend does not fit.
--- @param opts { procs: boolean|nil }|nil procs: nvim-proc-mgr is installed, so Sessions gets a key for it
--- @return table sessions_keys, table cleanup_keys, table settings_keys
function M.keys(opts)
  local sessions = {
    { key = "s", desc = "save as", action = "save", priority = 1 },
    { key = "S", desc = "save default", action = "save_default", priority = 3 },
    { key = "e", desc = "new empty", action = "new", priority = 3 },
    { key = "r", desc = "rename", action = "rename", priority = 2 },
    { key = "d", desc = "delete", action = "delete", danger = true, priority = 1 },
    { key = "a", desc = "autosave", action = "autosave", priority = 4 },
    { key = "A", desc = "autoload", action = "autoload", priority = 4 },
  }
  if opts and opts.procs then
    sessions[#sessions + 1] = { key = "P", desc = "processes…", action = "procs", priority = 3 }
  end
  return sessions,
    {
      { key = "a", desc = "mark all", action = "mark_all", priority = 1 },
      { key = "A", desc = "unmark", action = "unmark_all", priority = 4 },
      { key = "u", desc = "never used", action = "never", priority = 2 },
      { key = "f", desc = "folder gone", action = "gone", priority = 3 },
      { key = "o", desc = "older than", action = "older", priority = 2 },
      { key = "t", desc = "scope", action = "scope", priority = 3 },
      { key = "c", desc = "clear filters", action = "clear", priority = 4 },
      { key = "d", desc = "delete marked", action = "delete", danger = true, confirm = false, priority = 1 },
    },
    {
      { key = "<Space>", desc = "change", action = "change", priority = 1 },
      { key = "x", desc = "reset", action = "reset", priority = 2 },
      { key = "e", desc = "edit file", action = "edit", priority = 3 },
    }
end

--- The sections of the three data tabs for a snapshot. Not pure (the cleanup state and the
--- settings file are read), but it is the only place that is.
--- @param snap table
--- @param collapse_others boolean|nil
--- @return { sessions: table[], cleanup: table[], settings: table[] }
function M.parts(snap, collapse_others)
  return {
    sessions = sessions_sections(snap, collapse_others),
    cleanup = cleanup_sections(snap),
    settings = settings_sections(snap),
  }
end

--- The `ui.tabs` spec. `parts` are the sections of each tab (see M.parts, or plain fixtures in a
--- test); the callbacks reach the window through the module state, so a spec built from
--- fixtures can be drawn headless.
--- @param parts table
--- @param tab string
--- @param opts table|nil { start: string|nil }
--- @return table spec
function M.build_spec(parts, tab, opts)
  opts = opts or {}
  local sk, ck, tk = M.keys {
    procs = opts.procs == nil and require("session-mgr.procs").installed() or opts.procs,
  }
  local preview_info = {}
  -- `/` narrows the list as you type on a core that can; older cores keep the jump search.
  local filter = opts.filter
  if filter == nil then
    filter = core_feature "search_filter"
  end
  local search = filter and "filter" or true
  return {
    id = M.ID,
    title = "Session manager",
    active = tab,
    on_tab = function()
      M.refresh()
    end,
    on_close = function()
      W = nil
    end,
    tabs = {
      {
        id = "sessions",
        title = "Sessions",
        spec = {
          sections = parts.sessions,
          columns = 1,
          search = search,
          start = opts.start,
          keys = sk,
          select_desc = core_feature "select_desc" and "load" or nil,
          preview = {
            position = "right",
            on_preview = function(row, cb)
              local data = row and W and W.snap.by_id[row.id]
              if not data then
                return cb(nil, "Select a session to see what is inside it")
              end
              local sessfile = require "session-mgr.sessfile"
              preview_info[data.file] = preview_info[data.file] or { sessfile.parse(data.file) }
              local info, err = preview_info[data.file][1], preview_info[data.file][2]
              cb(view.preview_lines(data, info, { home = vim.env.HOME, now = os.time(), err = err }))
            end,
          },
          on_select = sessions_select,
          on_action = sessions_action,
        },
      },
      {
        id = "cleanup",
        title = "Cleanup",
        spec = {
          sections = parts.cleanup,
          columns = 1,
          multi = true,
          search = search,
          keys = ck,
          on_action = cleanup_action,
        },
      },
      {
        id = "settings",
        title = "Settings",
        spec = {
          sections = parts.settings,
          columns = 1,
          keys = tk,
          on_select = function(row)
            if row then
              settings_change(row.id)
            end
          end,
          on_action = settings_action,
        },
      },
    },
  }
end

--- Open the window on a tab (or show that tab when it is open already).
--- @param tab string|nil "sessions" (default), "cleanup", or "settings"
--- @param opts { scope: "all"|"project"|nil, all: boolean|nil }|nil
---   scope: Cleanup's scope on a fresh open; all: Sessions opens on the other projects
--- @return table|nil handle
function M.open(tab, opts)
  opts = opts or {}
  tab = view.is_tab(tab or "") and tab or "sessions"
  local ui = core()
  if not ui then
    return nil
  end
  local h = open_handle()
  if h then
    M.refresh()
    h:select_tab(tab)
    h:focus()
    return h
  end
  local snap = snapshot()
  local scope = opts.scope == "project" and "project" or "all"
  W = { snap = snap, cl = cleanup.new(M.scope_rows(snap, scope), scope) }
  local w = W
  local start
  if opts.all then
    local first = view.sort(snap.others, snap.cfg.default_name, true)[1]
    start = first and view.id(first)
  else
    local active = state_mod.active()
    local here = view.sort(snap.here, snap.cfg.default_name)
    if active and snap.by_id[active.key .. "/" .. active.name] then
      start = active.key .. "/" .. active.name
    elseif here[1] then
      start = view.id(here[1])
    end
  end
  local parts = M.parts(snap, not opts.all and #snap.others > 0 or nil)
  local spec = M.build_spec(parts, tab, { start = start })
  local ok, handle = pcall(ui.tabs, spec)
  if not ok then
    W = nil
    notify("Cannot open the window: " .. tostring(handle), vim.log.levels.ERROR)
    return nil
  end
  w.handle = handle
  return handle
end

function M.close()
  local h = open_handle()
  if h then
    h:close()
  end
end

--- For tests. @return table|nil
function M.current()
  return W
end

return M
