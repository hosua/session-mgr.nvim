--- `<leader>ss`: name a session. A one-line `ui.input` of the OpenTUI core: the name is checked as
--- you type (no path separators, no dots first), ⇥ cycles through this project's saved names,
--- and saving over an existing one asks first.
local config = require "session-mgr.config"
local session = require "session-mgr.session"
local state_mod = require "session-mgr.state"
local store = require "session-mgr.store"
local validate = require "session-mgr.validate"

local M = {}

--- Names to complete: this project's sessions, the default first, then A-Z. Pure.
--- @param rows SessionMgrRow[]
--- @param default_name string
--- @param text string what is typed so far
--- @return string[]
function M.candidates(rows, default_name, text)
  local names = {}
  for _, r in ipairs(rows) do
    names[#names + 1] = r.name
  end
  table.sort(names, function(a, b)
    if (a == default_name) ~= (b == default_name) then
      return a == default_name
    end
    return a:lower() < b:lower()
  end)
  local want = vim.trim(text):lower()
  return vim.tbl_filter(function(n)
    return want == "" or n:lower():find(want, 1, true) ~= nil
  end, names)
end

--- The message under the field while typing, or nil when the name is fine. Pure.
--- @param text string
--- @return string|nil
function M.check(text)
  local _, err = validate.name(text)
  return err
end

--- @param opts { on_done: fun()|nil }|nil
--- @return table|nil handle
function M.open(opts)
  opts = opts or {}
  local ok, ui = pcall(require, "opentui.ui")
  if not ok then
    return session.notify("session-mgr needs hosua/opentui.nvim: " .. tostring(ui), vim.log.levels.ERROR)
  end
  require("session-mgr").ensure_migrated()
  local cfg = config.get()
  local project = require("session-mgr.project").detect()
  local rows = store.list(cfg.root, project)
  local prefill = cfg.save_prompt.prefill_active and state_mod.active_in(project) or ""
  local desc = require("session-mgr.project").describe(project, nil, 40)

  local function save(name)
    -- The input and any window behind it are floats, and a save closes floats first.
    vim.schedule(function()
      session.save(project, name)
      if opts.on_done then
        opts.on_done()
      end
    end)
  end

  return ui.input {
    id = "session-mgr.save",
    title = ("Save session for %s"):format(desc),
    prompt = ("Name (%d saved, ⇥ completes)"):format(#rows),
    default = prefill or "",
    validate = M.check,
    complete = function(text)
      return M.candidates(rows, cfg.default_name, text)
    end,
    on_submit = function(text)
      if not text then
        return
      end
      local name, err = validate.name(text)
      if not name then
        return session.notify("Not saved: " .. tostring(err), vim.log.levels.ERROR)
      end
      if not store.exists(cfg.root, project.key, name) then
        return save(name)
      end
      ui.confirm {
        title = "Overwrite session?",
        danger = true,
        lines = { ("%s.vim already exists in %s"):format(name, desc) },
        choices = { { key = "o", label = "overwrite it" }, { key = "n", label = "keep", default = true } },
        on_choice = function(key)
          if key == "o" then
            save(name)
          end
        end,
      }
    end,
  }
end

return M
