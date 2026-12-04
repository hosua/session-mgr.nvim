--- Window specs for the OpenTUI core. Pure: data in, `ui.tabs` spec parts out. No windows, no
--- disk, no clock (`now` is passed in), so every tab and its empty states are plain table tests
--- and can be drawn headless by the host (tests/spec/frames_spec.lua).
---
--- Rows carry ids (`key/name` for a session, the pid for a process); the glue
--- (ui/window.lua) keeps the session logic in Lua and looks rows up by id.
local cleanup = require "session-mgr.cleanup"
local parse = require "session-mgr.procs.parse"
local paths = require "session-mgr.paths"
local timefmt = require "session-mgr.timefmt"

local M = {}

--- Tab ids, in tab order. A tab id has no dot (patches address `tabs.<id>.…`).
M.TABS = {
  { id = "sessions", title = "Sessions" },
  { id = "cleanup", title = "Cleanup" },
  { id = "settings", title = "Settings" },
  { id = "procs", title = "Processes" },
}

--- @param id string
--- @return boolean
function M.is_tab(id)
  for _, t in ipairs(M.TABS) do
    if t.id == id then
      return true
    end
  end
  return false
end

local function plural(n, word)
  return ("%d %s%s"):format(n, word, n == 1 and "" or "s")
end

--- Seconds in the short form the settings use: whole minutes as minutes.
--- @param seconds integer
--- @return string
function M.every(seconds)
  if seconds <= 0 then
    return "off"
  end
  return seconds % 60 == 0 and ("%dm"):format(seconds / 60) or ("%ds"):format(seconds)
end

-- Sessions ---------------------------------------------------------------------------------

--- @param row SessionMgrRow
--- @return string
function M.id(row)
  return cleanup.id(row)
end

--- Default first, then A-Z, then by project key so the order is repeatable.
--- @param rows SessionMgrRow[]
--- @param default_name string
--- @param by_project boolean|nil group by project label first
--- @return SessionMgrRow[] sorted copy
function M.sort(rows, default_name, by_project)
  local out = vim.list_slice(rows)
  table.sort(out, function(a, b)
    if by_project and a.label ~= b.label then
      return a.label:lower() < b.label:lower()
    end
    if (a.name == default_name) ~= (b.name == default_name) then
      return a.name == default_name
    end
    local x, y = a.name:lower(), b.name:lower()
    if x ~= y then
      return x < y
    end
    return a.key < b.key
  end)
  return out
end

--- One session row. `opts`: now, default_name, active ({key,name}|nil), gone (fun(row): boolean),
--- show_project (the project goes in the hint).
--- @param row SessionMgrRow
--- @param opts table
--- @return table
function M.session_row(row, opts)
  local parts = {}
  local is_active = opts.active and opts.active.key == row.key and opts.active.name == row.name
  if is_active then
    parts[#parts + 1] = "active"
  end
  if opts.show_project then
    parts[#parts + 1] = row.label
  end
  if row.last_used then
    parts[#parts + 1] = ("%s · last %s"):format(
      plural(row.uses or 0, "load"),
      timefmt.relative(opts.now, row.last_used)
    )
  else
    parts[#parts + 1] = "never loaded · saved " .. timefmt.relative(opts.now, row.updated)
  end
  local gone = opts.gone and opts.gone(row)
  if gone then
    parts[#parts + 1] = "folder gone"
  end
  return {
    id = M.id(row),
    label = row.name,
    hint = table.concat(parts, " · "),
    hl = gone and "warn" or (is_active and "ok" or nil),
  }
end

--- @param rows SessionMgrRow[]
--- @param opts table see session_row
--- @param by_project boolean|nil
--- @return table[]
function M.session_rows(rows, opts, by_project)
  local out = {}
  for _, r in ipairs(M.sort(rows, opts.default_name, by_project)) do
    out[#out + 1] = M.session_row(r, opts)
  end
  return out
end

--- A line that is not a choice: the cursor skips it.
--- @param id string
--- @param text string
--- @return table
function M.note(id, text)
  return { id = id, label = text, hl = "dim", disabled = true }
end

--- The autosave and autoload lines at the top of the Sessions tab. ⏎ on one flips it.
--- @param o { autosave: boolean, interval: integer, autoload: string, locked: string|nil }
--- @return table[]
function M.status_rows(o)
  local auto = "off"
  if o.autosave then
    auto = "on · " .. (o.interval > 0 and ("every " .. M.every(o.interval)) or "on exit and before a load")
  end
  local load = o.autoload
  if o.locked then
    load = load .. " (setup: " .. o.locked .. ")"
  end
  return {
    { id = "@autosave", label = "Autosave", hint = auto, hl = o.autosave and "ok" or "warn" },
    {
      id = "@autoload",
      label = "Autoload",
      hint = load,
      hl = o.locked and "warn" or (o.autoload == "never" and "dim" or "ok"),
    },
  }
end

--- The sections of the Sessions tab.
--- @param d { here: SessionMgrRow[], others: SessionMgrRow[], project: table, status: table, opts: table, collapse_others: boolean|nil }
--- @return table[] sections
function M.sessions_sections(d)
  local here = M.session_rows(d.here, d.opts)
  if #here == 0 then
    here = { M.note("@none-here", "Nothing saved here yet · s saves one") }
  end
  local others = M.session_rows(d.others, vim.tbl_extend("force", d.opts, { show_project = true }), true)
  if #others == 0 then
    others = { M.note("@none-others", "No sessions in other projects") }
  end
  return {
    { id = "status", title = "Status", rows = M.status_rows(d.status) },
    { id = "here", title = "This project · " .. d.project.label, rows = here },
    { id = "others", title = "Other projects", rows = others, collapsed = d.collapse_others or nil },
  }
end

--- The lines of the preview pane for one session file.
--- @param row SessionMgrRow|nil
--- @param info SessionMgrSessInfo|nil
--- @param o { home: string|nil, now: integer, err: string|nil }
--- @return string[]
function M.preview_lines(row, info, o)
  if not row then
    return { "nothing selected" }
  end
  if not info then
    return { "cannot read this session", o.err or "" }
  end
  local lines = {
    ("project  %s%s"):format(row.label, row.is_git and "" or "  (not a git repo)"),
    ("cwd      %s"):format(info.cwd and paths.tilde(info.cwd, o.home) or "not recorded"),
    ("layout   %s, %s"):format(plural(info.tabs, "tab"), plural(info.wins, "window")),
    ("saved    %s"):format(timefmt.relative(o.now, row.updated)),
    ("loaded   %s"):format(
      row.last_used and (timefmt.relative(o.now, row.last_used) .. ", " .. plural(row.uses or 0, "time")) or "never"
    ),
    "",
    plural(#info.files, "file"),
  }
  for i, f in ipairs(info.files) do
    if i > 40 then
      lines[#lines + 1] = ("  … and %d more"):format(#info.files - 40)
      break
    end
    lines[#lines + 1] = "  • " .. paths.tilde(f, o.home)
  end
  if #info.files == 0 then
    lines[#lines + 1] = "  no files (empty workspace)"
  end
  return lines
end

-- Cleanup ----------------------------------------------------------------------------------

--- @param bytes integer|nil
--- @return string
function M.bytes(bytes)
  if not bytes then
    return "?"
  end
  if bytes < 1024 then
    return bytes .. " B"
  end
  if bytes < 1024 * 1024 then
    return ("%.0f KB"):format(bytes / 1024)
  end
  return ("%.1f MB"):format(bytes / 1024 / 1024)
end

--- The Cleanup tab: a filter line and the rows those filters show. Marks come from the state.
--- Rows may carry `gone = true` (the project folder no longer exists).
--- @param s SessionMgrCleanupState
--- @param o { now: integer, size: (fun(row): integer|nil)|nil }
--- @return table[] sections
function M.cleanup_sections(s, o)
  local visible = cleanup.visible(s)
  local marked = #cleanup.marked(s)
  local function label_of(key)
    for _, r in ipairs(s.all) do
      if r.key == key then
        return r.label
      end
    end
    return key
  end
  local describe = cleanup.describe(s.filters, timefmt.date, label_of)
  local rows = {}
  for _, r in ipairs(visible) do
    local id = cleanup.id(r)
    local parts = { r.label, M.bytes(o.size and o.size(r)) }
    if r.gone then
      parts[#parts + 1] = "folder gone"
    end
    parts[#parts + 1] = r.last_used and ("last " .. timefmt.relative(o.now, r.last_used))
      or ("never loaded · saved " .. timefmt.relative(o.now, r.updated))
    rows[#rows + 1] = {
      id = id,
      label = r.name,
      hint = table.concat(parts, " · "),
      hl = r.gone and "warn" or nil,
      marked = s.marks[id] or nil,
    }
  end
  if #rows == 0 then
    rows = {
      M.note("@none", #s.all == 0 and "No sessions saved yet" or "Nothing matches · c clears the filters"),
    }
  end
  return {
    {
      id = "filter",
      title = "Showing",
      rows = {
        {
          id = "@filter",
          label = ("%s · %s"):format(s.scope == "all" and "all projects" or "this project", describe),
          hint = ("%d shown · %d marked"):format(#visible, marked),
          hl = marked > 0 and "info" or "dim",
          disabled = true,
        },
      },
    },
    { id = "stale", title = "Sessions", rows = rows },
  }
end

-- Settings ---------------------------------------------------------------------------------

--- @param o { settings: table[], autosave: boolean, interval: integer, root: string, file: string, default_name: string, home: string|nil, file_error: string|nil }
--- @return table[] sections
function M.settings_sections(o)
  local opts = {
    {
      id = "autosave",
      label = "autosave",
      hint = (o.autosave and "on" or "off") .. " · this nvim only · ⏎ flips",
      hl = o.autosave and "ok" or "warn",
    },
    {
      id = "interval",
      label = "autosave interval",
      hint = (o.interval > 0 and M.every(o.interval) or "only on exit and before a load")
        .. " · this nvim only · ⏎ edits",
    },
  }
  for _, r in ipairs(o.settings) do
    local from = r.locked and ("setup, file ignored: " .. r.locked)
      or (r.source == "settings" and "settings file" or "setup")
    opts[#opts + 1] = {
      id = r.key,
      label = r.key,
      hint = ("%s · %s%s"):format(r.value, from, r.locked and "" or " · ⏎ cycles"),
      hl = r.locked and "warn" or nil,
    }
  end
  local file_hint = paths.tilde(o.file, o.home)
  if o.file_error then
    file_hint = ("%s · ignored: %s"):format(file_hint, o.file_error)
  end
  return {
    { id = "options", title = "Options", rows = opts },
    {
      id = "paths",
      title = "Paths",
      rows = {
        { id = "@root", label = "sessions", hint = paths.tilde(o.root, o.home), disabled = true },
        {
          id = "@file",
          label = "settings.json",
          hint = file_hint,
          hl = o.file_error and "warn" or nil,
          disabled = true,
        },
        { id = "@default", label = "default session", hint = o.default_name, disabled = true },
      },
    },
  }
end

-- Processes --------------------------------------------------------------------------------

--- @param memory "pss"|"rss"|nil
--- @return table[] columns
function M.procs_columns(memory)
  return {
    { id = "command", title = "Command" },
    { id = "pid", title = "PID", align = "right" },
    { id = "tree", title = "Tree", align = "right" },
    { id = "own", title = memory == "rss" and "RSS" or "PSS", align = "right" },
    { id = "threads", title = "Thr", align = "right" },
    { id = "cpu", title = "CPU%", align = "right" },
  }
end

--- Table rows for the rows `procs_model.visible` flattens (every branch open).
--- @param visible SessionMgrProcRow[]
--- @param o { big_kb: integer|nil }|nil
--- @return table[]
function M.procs_rows(visible, o)
  local big = (o and o.big_kb) or math.huge
  local out = {}
  for _, r in ipairs(visible) do
    local n = r.node
    local cmd = n.proc and n.proc.args or n.label
    out[#out + 1] = {
      id = n.id,
      cells = {
        command = (n.own_session and "● " or "") .. r.prefix .. cmd,
        pid = n.pid and tostring(n.pid) or "",
        tree = parse.size(n.tree),
        own = n.pid and (parse.size(n.own) .. (n.approx and "*" or "")) or "",
        threads = n.proc and tostring(n.proc.threads) or "",
        cpu = n.pid and (n.cpu and ("%.1f"):format(n.cpu) or "…") or "",
      },
      sort = {
        pid = n.pid or 0,
        tree = n.tree,
        own = n.own,
        threads = n.proc and n.proc.threads or 0,
        cpu = n.cpu or 0,
      },
      hl = (n.tree >= big) and "warn" or (n.pid == nil and "dim" or nil),
    }
  end
  return out
end

return M
