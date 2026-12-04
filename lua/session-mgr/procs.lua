--- The processes view lives in nvim-proc-mgr.nvim. This module only feature-detects it, so the
--- Sessions tab shows a "Processes…" key when it is installed and nothing otherwise.
local M = {}

M.INSTALL_HINT =
  "The processes view moved to nvim-proc-mgr.nvim. Install it (hosua/nvim-proc-mgr.nvim) and run :NvimProcMgr."

--- @return boolean
function M.installed()
  return (pcall(require, "nvim-proc-mgr"))
end

--- Open nvim-proc-mgr, or say how to get it.
function M.open()
  if M.installed() and vim.fn.exists ":NvimProcMgr" == 2 then
    vim.cmd "NvimProcMgr"
    return true
  end
  vim.notify("session-mgr: " .. M.INSTALL_HINT, vim.log.levels.WARN)
  return false
end

return M
