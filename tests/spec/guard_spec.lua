local guard = require "session-mgr.guard"

describe("guard.collect", function()
  local function terminal(filetype)
    vim.cmd "enew"
    local buf = vim.api.nvim_get_current_buf()
    vim.fn.jobstart({ "sleep", "30" }, { term = true })
    if filetype then
      vim.bo[buf].filetype = filetype
    end
    return buf
  end

  it("reports a running terminal of yours", function()
    local buf = terminal()
    local loss = guard.collect()
    local found = vim.tbl_filter(function(t)
      return t.bufnr == buf
    end, loss.terminals)
    eq(1, #found)
    vim.cmd("bwipeout! " .. buf)
  end)

  it("does not report a window of the OpenTUI core (a terminal buffer of filetype opentui)", function()
    local buf = terminal "opentui"
    local loss = guard.collect()
    eq(0, #vim.tbl_filter(function(t)
      return t.bufnr == buf
    end, loss.terminals))
    vim.cmd("bwipeout! " .. buf)
  end)
end)

describe("guard.lines", function()
  it("one plain line per buffer, saying what cannot be written or will be killed", function()
    local lines = guard.lines {
      modified = { { name = "a.lua" } },
      unnamed = { { name = "[No Name]" } },
      terminals = { { name = "term://x" } },
    }
    eq({
      "M  a.lua",
      "M  [No Name]  has no file name, cannot be written",
      "T  term://x  running job will be killed",
    }, lines)
  end)
end)
