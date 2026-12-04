--- What would be lost if every buffer were wiped right now?
---
--- Only relevant for load.replace = true: an additive :source closes windows
--- but keeps hidden buffers, so it loses nothing.
local M = {}

--- @class SessionMgrLoss
--- @field modified { bufnr: integer, name: string }[] writable with :wall
--- @field unnamed { bufnr: integer, name: string }[] modified but have no file name
--- @field terminals { bufnr: integer, name: string }[] with a running job

--- @return SessionMgrLoss
function M.collect()
  local loss = { modified = {}, unnamed = {}, terminals = {} }
  for _, b in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(b) then
      local bt, name = vim.bo[b].buftype, vim.api.nvim_buf_get_name(b)
      if bt == "terminal" then
        local chan = vim.bo[b].channel
        if chan and chan > 0 and vim.fn.jobwait({ chan }, 0)[1] == -1 then
          table.insert(loss.terminals, { bufnr = b, name = name })
        end
      elseif vim.bo[b].modified and (bt == "" or bt == "acwrite") then
        local short = name ~= "" and vim.fn.fnamemodify(name, ":~:.") or "[No Name]"
        table.insert(name ~= "" and loss.modified or loss.unnamed, { bufnr = b, name = short })
      end
    end
  end
  return loss
end

--- @param loss SessionMgrLoss
--- @return boolean
function M.is_clean(loss)
  return #loss.modified == 0 and #loss.unnamed == 0 and #loss.terminals == 0
end

--- The body of the question, one plain line per buffer. Pure.
--- @param loss SessionMgrLoss
--- @return string[]
function M.lines(loss)
  local lines = {}
  for _, b in ipairs(loss.modified) do
    lines[#lines + 1] = "M  " .. b.name
  end
  for _, b in ipairs(loss.unnamed) do
    lines[#lines + 1] = "M  " .. b.name .. "  has no file name, cannot be written"
  end
  for _, b in ipairs(loss.terminals) do
    lines[#lines + 1] = "T  " .. b.name .. "  running job will be killed"
  end
  return lines
end

--- Ask what to do, in a float. Calls back with "write", "discard" or nil
--- (cancel). A function field so tests can stub it.
--- @param loss SessionMgrLoss
--- @param cb fun(choice: "write"|"discard"|nil)
--- @param verb string|nil what happens after: "load" (default) or "clear"
function M.ask(loss, cb, verb)
  verb = verb or "load"
  local lines = M.lines(loss)
  local choices = {}
  -- "write all" is only offered when it would actually save everything.
  if #loss.modified > 0 and #loss.unnamed == 0 then
    choices[#choices + 1] = { key = "w", label = "write all & " .. verb }
  end
  choices[#choices + 1] = { key = "d", label = "discard & " .. verb }
  choices[#choices + 1] = { key = "c", label = "cancel", default = true }
  local n = #loss.modified + #loss.unnamed
  local title = n > 0 and ("%d unsaved buffer%s"):format(n, n == 1 and "" or "s")
    or ("%d running terminal%s"):format(#loss.terminals, #loss.terminals == 1 and "" or "s")
  local ok, ui = pcall(require, "opentui.ui")
  if not ok then
    -- Nothing to ask with: refuse rather than wipe buffers unasked.
    require("session-mgr.session").notify("Not " .. verb .. "ed: hosua/opentui.nvim is missing", vim.log.levels.ERROR)
    return cb(nil)
  end
  ui.confirm {
    title = title,
    danger = true,
    lines = lines,
    choices = choices,
    on_choice = function(key)
      cb(key == "w" and "write" or key == "d" and "discard" or nil)
    end,
  }
end

return M
