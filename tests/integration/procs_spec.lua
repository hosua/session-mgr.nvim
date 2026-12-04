-- The Processes tab against real processes, over the core's fake host. It only ever signals
-- processes this test started, and checks they are its own descendants first.
local real = vim.fn.expand "~/.local/share/nvim"
assert(not vim.startswith(vim.fn.stdpath "data", real), "refusing to run against real data")

local rig = require "ui_rig"
if rig.skip or vim.fn.isdirectory "/proc/self" == 0 then
  return
end
local FX = require "fixture_store"
local window = require "session-mgr.ui.window"

local function wait_for(fn, ms)
  ok(vim.wait(ms or 5000, fn, 20), "timed out")
end
local function alive(pid)
  return vim.uv.kill(pid, 0) == 0
end

describe("procs tab", function()
  local fx = FX.new { here = { "default" } }
  require("session-mgr").setup { root = fx.root, procs = { refresh_ms = 0 }, migrate_legacy = false }
  -- A child nvim with a grandchild we can recognise by its argument.
  local marker = "31415" .. tostring(vim.fn.getpid() % 1000)
  local job = vim.fn.jobstart({
    "nvim",
    "--headless",
    "--clean",
    "--cmd",
    ("call jobstart(['sleep', '%s'])"):format(marker),
  }, { pty = false })
  local child = vim.fn.jobpid(job)
  local function grandchild()
    local out = vim.fn.system { "pgrep", "-P", tostring(child), "-f", "sleep " .. marker }
    return tonumber(vim.split(out, "\n")[1])
  end
  wait_for(function()
    return grandchild() ~= nil
  end)
  local gc = grandchild()

  local rec = rig.rig()
  window.open "procs"
  local id = rig.hello(rec)
  local w = window.current()

  it("nests the child nvim under us and its job under it, with memory, as table rows", function()
    wait_for(function()
      return w.procs.state.forest ~= nil and w.procs.state.forest.by_id[tostring(child)] ~= nil
    end)
    local node = w.procs.state.forest.by_id[tostring(child)]
    eq(vim.fn.getpid(), node.parent.pid)
    eq(gc, node.children[1].pid)
    ok(node.own > 0 and node.tree >= node.own)
    eq(true, node.own_session)
    local rows = rig.op(rec, "tabs.procs.rows")
    local by = {}
    for _, r in ipairs(rows) do
      by[r.id] = r
    end
    ok(by[tostring(child)] and by[tostring(gc)], "both rows")
    ok(by[tostring(gc)].cells.command:find("sleep " .. marker, 1, true))
    ok(by[tostring(gc)].cells.command:find("└─", 1, true), by[tostring(gc)].cells.command)
    eq(tostring(child), by[tostring(child)].cells.pid)
  end)

  it("X on a mark asks, lists both processes, and kills the whole subtree after y", function()
    rig.event(
      rec,
      id,
      { action = "kill_tree", row = tostring(child), tab = "procs", marked = { tostring(child) } }
    )
    rig.hello(rec)
    ok(rec.opts.title:find("SIGKILL", 1, true), rec.opts.title)
    local lines = rec.last("mount").payload.spec.lines
    local text = table.concat(lines, "\n")
    ok(text:find(tostring(child), 1, true), text)
    ok(text:find("2 processes", 1, true), text)
    rig.answer(rec, "n")
    ok(alive(child) and alive(gc), "n keeps them")
    rig.event(
      rec,
      id,
      { action = "kill_tree", row = tostring(child), tab = "procs", marked = { tostring(child) } }
    )
    rig.answer(rec, "y")
    wait_for(function()
      return not alive(child) and not alive(gc)
    end)
    vim.fn.jobwait({ job }, 1000)
  end)

  it("the tab survives a refresh after the kill and the dead row is gone", function()
    wait_for(function()
      require("session-mgr.ui.procs").refresh(w.procs) -- a sample already in flight is dropped
      return w.procs.state.forest and w.procs.state.forest.by_id[tostring(child)] == nil
    end)
  end)

  window.close()
  rec.done()
  fx.done()
  pcall(vim.fn.jobstop, job)
end)
