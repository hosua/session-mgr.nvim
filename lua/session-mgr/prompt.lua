--- The two questions session-mgr asks on its own: "load the autosave you
--- left in this project?" at startup, and "may a parent of your home, or a
--- directory you cannot read or write, hold a session?". Both are `ui.confirm`
--- dialogs of the OpenTUI core, default No.
---
--- The startup question has four keys: y and n answer for this start only,
--- Y and N answer and are saved to settings.json (session.autoload does the
--- saving). j/k move over the choices and ⏎ picks the highlighted one.
---
--- ask_autoload and ask_approve are function fields so tests can stub them,
--- like guard.ask. The line builders are pure.
local paths = require "session-mgr.paths"
local project_mod = require "session-mgr.project"
local timefmt = require "session-mgr.timefmt"

local M = {}

local function row(label, value)
  return ("%-8s%s"):format(label, value)
end

--- @class SessionMgrAutoloadInfo
--- @field project SessionMgrProject
--- @field name string session name
--- @field saved integer|nil epoch seconds the session was written
--- @field now integer
--- @field home string|nil

--- The line under the rows of the startup question, naming the remember keys.
M.AUTOLOAD_HINT = "Shift+Y or Shift+N picks and never asks again (:SessionMgr settings to change)."

--- Body of the startup question: the facts, a blank line, the hint. Pure.
--- @param info SessionMgrAutoloadInfo
--- @return string[] lines
function M.autoload_lines(info)
  local p = info.project
  local saved = "unknown"
  if info.saved then
    local rel = timefmt.relative(info.now, info.saved)
    saved = rel == timefmt.datetime(info.saved) and rel or ("%s (%s)"):format(rel, timefmt.datetime(info.saved))
  end
  return {
    row("Project", paths.tilde(p.root, info.home)),
    row("Why", project_mod.why(p)),
    row("Session", info.name .. ".vim"),
    row("Saved", saved),
    "",
    M.AUTOLOAD_HINT,
  }
end

--- @class SessionMgrApproveInfo
--- @field project SessionMgrProject
--- @field sessions_root string config.root
--- @field home string|nil
--- @field owner { user: string, group: string }|nil owner and group of the directory

--- The first line of the approval question: the reason. Pure.
--- @param info SessionMgrApproveInfo
--- @return string
local function reason_line(info)
  local where = paths.tilde(info.project.root, info.home)
  local reason = info.project.pending_reason or "home_parent"
  if reason == "home_parent" then
    return where .. " is a parent of your home directory."
  end
  local lacks = reason == "no_read" and "read" or reason == "no_write" and "write" or "read or write"
  local line = "You have no " .. lacks .. " access to " .. where
  if info.owner then
    line = line .. (" (owner %s, group %s)"):format(info.owner.user, info.owner.group)
  end
  return line .. "."
end

--- Body of the approval question (a parent of your home, or a directory you
--- cannot read or write). Pure.
--- @param info SessionMgrApproveInfo
--- @return string[]
function M.approve_lines(info)
  return {
    reason_line(info),
    "A session saved here is stored under THIS user's data dir:",
    "  " .. paths.tilde(info.sessions_root, info.home),
    "root and sudo have their own $HOME and data dir, so they will",
    "not find it unless they use the same sessions root.",
  }
end

--- @param opts { title: string, lines: string[], yes: string, no: string, danger: boolean|nil }
--- @param cb fun(yes: boolean)
local function yes_no(opts, cb)
  require("session-mgr.dialog").confirm({
    title = opts.title,
    danger = opts.danger,
    lines = opts.lines,
    choices = {
      { key = "y", label = opts.yes },
      { key = "n", label = opts.no, default = true },
    },
  }, function(key)
    cb(key == "y")
  end)
end

--- Ask whether to load the latest session. A function field so tests can stub it.
--- `cb(yes, remember)`: remember is true after Y or N, and means "always" (yes)
--- or "never" (no). Cancelling is `cb(false, false)`.
--- @param info SessionMgrAutoloadInfo
--- @param cb fun(yes: boolean, remember: boolean)
function M.ask_autoload(info, cb)
  -- a core that shows Y/N as written (`confirm_key_case`) already puts the key in front of the label
  local ok, ui = pcall(require, "opentui.ui")
  local shown = ok and ui.features and ui.features.confirm_key_case
  require("session-mgr.dialog").confirm({
    title = "Load your last session?",
    lines = M.autoload_lines(info),
    choices = {
      { key = "y", label = "Load it" },
      { key = "n", label = "Start empty", default = true },
      { key = "Y", label = "Load it, and always load it" .. (shown and "" or " (Shift+Y)") },
      { key = "N", label = "Start empty, and never ask again" .. (shown and "" or " (Shift+N)") },
    },
  }, function(key)
    cb(key == "y" or key == "Y", key == "Y" or key == "N")
  end)
end

--- Ask whether a pending directory may hold a session. A function field so
--- tests can stub it.
--- @param info SessionMgrApproveInfo
--- @param cb fun(yes: boolean)
function M.ask_approve(info, cb)
  yes_no({
    title = ("Create a session for %s ?"):format(paths.tilde(info.project.root, info.home)),
    danger = true,
    lines = M.approve_lines(info),
    yes = "create sessions here",
    no = "no session here",
  }, cb)
end

return M
