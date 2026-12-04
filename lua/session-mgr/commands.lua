--- :SessionMgr <sub>[!] [args] dispatcher and its completion.
---
--- `!` may follow the subcommand (`:SessionMgr save!`) or the command
--- (`:SessionMgr! save`); both mean "the default session, no questions".
local M = {}

local function notify(msg, level)
  require("session-mgr.session").notify(msg, level)
end

local function report(ok, err, done)
  if ok then
    notify(done)
  else
    notify(tostring(err), vim.log.levels.ERROR)
  end
end

local AUTOSAVE_ARGS = { on = true, off = true, toggle = true }
local AUTOLOAD_ARGS = { prompt = true, always = true, never = true }

--- @type table<string, fun(args: string[], bang: boolean)>
M.subcommands = {
  save = function(args, bang)
    local sm = require "session-mgr"
    if bang or #args > 0 then
      return sm.save(table.concat(args, " "))
    end
    sm.with_project(function()
      require("session-mgr.ui.save").open()
    end)
  end,
  load = function(args, bang)
    local sm = require "session-mgr"
    if bang or #args > 0 then
      return sm.load(table.concat(args, " "))
    end
    sm.with_project(function()
      require("session-mgr.ui.window").open "sessions"
    end)
  end,
  all = function()
    require("session-mgr.ui.window").open("sessions", { all = true })
  end,
  procs = function()
    require("session-mgr.ui.window").open "procs"
  end,
  cleanup = function(args)
    if #args > 1 or (args[1] and args[1] ~= "all" and args[1] ~= "project") then
      return notify("Usage: :SessionMgr cleanup [all|project]", vim.log.levels.ERROR)
    end
    require("session-mgr.ui.window").open("cleanup", { scope = args[1] })
  end,
  new = function()
    require("session-mgr").new()
  end,
  autosave = function(args)
    local sm = require "session-mgr"
    local arg = args[1] or "toggle"
    if #args > 1 or not AUTOSAVE_ARGS[arg] then
      return notify("Usage: :SessionMgr autosave [on|off|toggle]", vim.log.levels.ERROR)
    end
    if arg == "toggle" then
      return sm.toggle_autosave()
    end
    sm.set_autosave(arg == "on")
  end,
  autoload = function(args)
    local settings = require "session-mgr.settings"
    local arg = args[1] or "toggle"
    if #args > 1 or not (AUTOLOAD_ARGS[arg] or arg == "toggle") then
      return notify("Usage: :SessionMgr autoload [prompt|always|never|toggle]", vim.log.levels.ERROR)
    end
    local why = settings.SCHEMA.autoload.locked(require("session-mgr.config").get())
    if why then
      return notify(("Autoload is off: %s"):format(why), vim.log.levels.WARN)
    end
    local value = arg
    if arg == "toggle" then
      value = settings.effective "autoload" == "never" and "prompt" or "never"
    end
    local ok, err = settings.set("autoload", value)
    report(ok, err, ('Autoload is now "%s"'):format(value))
  end,
  settings = function(args)
    if #args > 0 then
      return notify("Usage: :SessionMgr settings", vim.log.levels.ERROR)
    end
    require("session-mgr.ui.window").open "settings"
  end,
  delete = function(args)
    if #args ~= 1 then
      return notify("Usage: :SessionMgr delete {name}", vim.log.levels.ERROR)
    end
    local ok, err = require("session-mgr").delete(args[1])
    report(ok, err, "Deleted " .. args[1])
  end,
}

M.subcommands.rename = function(args)
  if #args ~= 2 then
    return notify("Usage: :SessionMgr rename {old} {new}", vim.log.levels.ERROR)
  end
  local ok, err = require("session-mgr").rename(args[1], args[2])
  report(ok, err, ("Renamed %s to %s"):format(args[1], args[2]))
end

local BANG_OK = { save = true, load = true }
local TAKES_NAME = { save = true, load = true, rename = true, delete = true }

--- @param fargs string[]
--- @param bang boolean
function M.dispatch(fargs, bang)
  local sub = fargs[1] or ""
  if sub == "" and not bang then
    -- Bare `:SessionMgr` opens the window on its first tab.
    return M.subcommands.load({}, false)
  end
  if sub:sub(-1) == "!" then
    sub, bang = sub:sub(1, -2), true
  end
  local fn = M.subcommands[sub]
  if not fn then
    local names = vim.tbl_keys(M.subcommands)
    table.sort(names)
    return notify(
      ("Unknown subcommand %q (have: %s)"):format(fargs[1] or "", table.concat(names, ", ")),
      vim.log.levels.ERROR
    )
  end
  if bang and not BANG_OK[sub] then
    return notify(("%s does not take !"):format(sub), vim.log.levels.ERROR)
  end
  fn(vim.list_slice(fargs, 2), bang)
end

local function starting_with(list, lead)
  return vim.tbl_filter(function(n)
    return vim.startswith(n, lead)
  end, list)
end

--- @return string[]
function M.complete(arglead, cmdline, _)
  local words = vim.split(vim.trim(cmdline), "%s+")
  local n = #words + (cmdline:match "%s$" and 1 or 0) -- index of the word being completed
  if n <= 2 then
    local subs = vim.tbl_keys(M.subcommands)
    vim.list_extend(subs, { "save!", "load!" })
    table.sort(subs)
    return starting_with(subs, arglead)
  end
  local sub = (words[2] or ""):gsub("!$", "")
  if TAKES_NAME[sub] and (n == 3) then
    return starting_with(require("session-mgr").names(), arglead)
  end
  if sub == "cleanup" and n == 3 then
    return starting_with({ "all", "project" }, arglead)
  end
  if sub == "autosave" and n == 3 then
    return starting_with({ "off", "on", "toggle" }, arglead)
  end
  if sub == "autoload" and n == 3 then
    return starting_with({ "always", "never", "prompt", "toggle" }, arglead)
  end
  return {}
end

return M
