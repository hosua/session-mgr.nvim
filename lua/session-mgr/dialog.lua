--- Questions session-mgr asks outside its window (a load that would lose work, the startup
--- autoload, an unapproved directory). One helper over the core's `ui.confirm`.
---
--- The answer is delivered after the dialog's window is gone: the code that acts on it (a load, a
--- fresh-start check) must not see the dialog as an open float or a running terminal.
local M = {}

--- @param spec table `ui.confirm` fields without on_choice / on_close
--- @param cb fun(key: string|nil) the key of the choice, nil when cancelled or the core is missing
function M.confirm(spec, cb)
  local ok, ui = pcall(require, "opentui.ui")
  if not ok then
    require("session-mgr.session").notify(
      "session-mgr needs hosua/opentui.nvim to ask this question: " .. tostring(ui),
      vim.log.levels.ERROR
    )
    return cb(nil)
  end
  local key, finished = nil, false
  local function finish()
    if finished then
      return
    end
    finished = true
    vim.schedule(function()
      cb(key)
    end)
  end
  ui.confirm(vim.tbl_extend("force", spec, {
    on_choice = function(k)
      key = k
    end,
    on_close = finish,
  }))
end

return M
