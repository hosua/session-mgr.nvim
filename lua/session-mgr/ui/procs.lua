--- The Processes tab's sampler and its kill flow, on the core's `ui.table`. `ps` and /proc are read
--- off the main loop (procs/collect), the forest is built by procs/tree, and the rows come from
--- ui/view. The tab itself is drawn by the host; this file only feeds it rows.
---
--- Moves to nvim-proc-mgr.nvim in a later step (see DECISIONS.md); nothing here knows about
--- the other tabs except `get_handle`.
local collect = require "session-mgr.procs.collect"
local config = require "session-mgr.config"
local paths = require "session-mgr.paths"
local parse = require "session-mgr.procs.parse"
local pm = require "session-mgr.ui.procs_model"
local signal = require "session-mgr.procs.signal"
local tree = require "session-mgr.procs.tree"
local view = require "session-mgr.ui.view"

local M = {}

--- @class SessionMgrProcsTab
--- @field get_handle fun(): table|nil the open tabs handle
--- @field state SessionMgrProcsState
--- @field prev SessionMgrSample|nil
--- @field busy boolean a sample is being read
--- @field timer uv.uv_timer_t|nil
--- @field alive boolean

local function notify(msg, level)
  require("session-mgr.session").notify(msg, level)
end

local function ui()
  return require "opentui.ui"
end

local function build_opts()
  local cfg = config.get().procs
  return {
    own_pid = vim.fn.getpid(),
    mason = cfg.orphans and (vim.fn.stdpath "data" .. "/mason") or nil,
    orphans = cfg.orphans,
    memory = cfg.memory,
  }
end

--- A state that shows the whole forest: the table has no folds.
--- @return SessionMgrProcsState
local function new_state()
  return pm.new { sort = config.get().procs.default_sort }
end

--- @param get_handle fun(): table|nil
--- @return SessionMgrProcsTab
function M.new(get_handle)
  return { get_handle = get_handle, state = new_state(), busy = false, alive = true }
end

--- Rows for a forest. Pure given the state.
--- @param state SessionMgrProcsState
--- @return table[]
function M.rows(state)
  local open = pm.reduce(state, { type = "open_all" })
  return view.procs_rows(pm.visible(open), { big_kb = config.get().procs.big_mb * 1024 })
end

--- @param t SessionMgrProcsTab
--- @param sample SessionMgrSample|nil
--- @param err string|nil
function M.apply(t, sample, err)
  local h = t.get_handle()
  if not h or not h:is_open() then
    return
  end
  local opts = build_opts()
  if not sample then
    t.state = pm.reduce(t.state, { type = "set_forest", error = err })
    h:busy(tostring(err))
    return
  end
  opts.prev = t.prev
  t.prev = sample
  t.state = pm.reduce(t.state, { type = "set_forest", forest = tree.build(sample, opts) })
  h:idle()
  h:set_rows("procs", M.rows(t.state))
end

--- Take one sample and show it. Overlapping samples are dropped, not queued.
--- @param t SessionMgrProcsTab
function M.refresh(t)
  if t.busy or not t.alive then
    return
  end
  local ok, why = collect.supported()
  if not ok then
    return M.apply(t, nil, why)
  end
  t.busy = true
  collect.run(build_opts(), function(sample, err)
    t.busy = false
    if t.alive then
      M.apply(t, sample, err)
    end
  end)
end

--- Start sampling (the tab was shown).
--- @param t SessionMgrProcsTab
function M.start(t)
  local h = t.get_handle()
  if h and h:is_open() and not t.state.forest then
    h:busy "Reading processes…"
  end
  M.refresh(t)
  local ms = config.get().procs.refresh_ms
  if ms > 0 and not t.timer then
    t.timer = vim.uv.new_timer()
    t.timer:start(
      ms,
      ms,
      vim.schedule_wrap(function()
        -- Paused while a confirm is open, so the rows do not move under it.
        if t.alive and not t.paused then
          M.refresh(t)
        end
      end)
    )
  end
end

--- Stop sampling (another tab was shown, or the window closed).
--- @param t SessionMgrProcsTab
function M.stop(t)
  if t.timer then
    t.timer:stop()
    t.timer:close()
    t.timer = nil
  end
end

--- @param t SessionMgrProcsTab
function M.close(t)
  t.alive = false
  M.stop(t)
end

--- pids that would take this editor down with them: our own pid and every ancestor inside the
--- forest (the TUI client above an --embed server).
local function lifeline(forest)
  local set = {}
  local n = forest and forest.by_id[tostring(vim.fn.getpid())]
  while n do
    if n.pid then
      set[n.pid] = true
    end
    n = n.parent
  end
  return set
end

local MAX_LISTED = 8

--- The confirm body for a signal. Pure given the nodes.
--- @return string[] lines
function M.kill_lines(nodes, pids, kb, mode, suicide)
  local lines = {}
  for i, n in ipairs(nodes) do
    if i > MAX_LISTED then
      lines[#lines + 1] = ("… and %d more"):format(#nodes - MAX_LISTED)
      break
    end
    local extra = mode == "kill_tree" and n.descendants > 0 and ("  +%d below"):format(n.descendants) or ""
    local where = n.depth == 0 and n.cwd and ("  " .. paths.display_path(n.cwd, vim.env.HOME, 30)) or ""
    lines[#lines + 1] = ("%7s  %s%s%s  %s"):format(
      n.pid and tostring(n.pid) or "",
      vim.fn.strcharpart(n.proc and n.proc.args or n.label or "", 0, 40),
      where,
      extra,
      parse.size(mode == "kill_tree" and n.tree or n.own)
    )
  end
  lines[#lines + 1] = ""
  lines[#lines + 1] = ("%d process%s, about %s freed"):format(#pids, #pids == 1 and "" or "es", parse.size(kb))
  if mode == "term" then
    lines[#lines + 1] = "nvim exits cleanly and stops its own language servers"
  else
    lines[#lines + 1] = "SIGKILL: unsaved buffers in these nvims are lost"
  end
  if suicide then
    lines[#lines + 1] = "! this includes the nvim you are typing in"
  end
  return lines
end

--- x / X: confirm, then signal. The marked rows if there are any, else the row under the cursor.
--- @param t SessionMgrProcsTab
--- @param mode "term"|"kill_tree"
--- @param ctx { row: table|nil, marked: string[] }
function M.kill(t, mode, ctx)
  local state = vim.tbl_extend("force", t.state, { marks = {}, cursor = 1 })
  for _, id in ipairs(ctx.marked or {}) do
    state.marks[id] = true
  end
  local open = pm.reduce(state, { type = "open_all" })
  open.marks = state.marks
  local visible = pm.visible(open)
  for i, r in ipairs(visible) do
    if ctx.row and r.node.id == ctx.row.id then
      open.cursor = i
    end
  end
  local nodes, pids, kb = pm.targets(open, mode)
  if #pids == 0 then
    return notify("Nothing to signal on this row", vim.log.levels.WARN)
  end
  local sig = mode == "term" and "SIGTERM" or "SIGKILL"
  local forest = t.state.forest
  local self_pids = lifeline(forest)
  local suicide = false
  for _, pid in ipairs(pids) do
    suicide = suicide or self_pids[pid] == true
  end

  local function fire()
    local targets = {}
    for _, pid in ipairs(pids) do
      local n = forest and forest.by_id[tostring(pid)]
      targets[#targets + 1] = { pid = pid, start = n and n.start }
    end
    local res = signal.send(targets, sig:lower())
    local msg = ("Sent %s to %d process%s"):format(sig, #res.sent, #res.sent == 1 and "" or "es")
    if #res.gone > 0 then
      msg = msg .. (" (%d already gone)"):format(#res.gone)
    end
    notify(msg)
    for _, f in ipairs(res.failed) do
      notify(("Not signalled %d: %s"):format(f.pid, f.err), vim.log.levels.ERROR)
    end
    M.refresh(t)
    -- Processes take a moment to exit after SIGTERM.
    vim.defer_fn(function()
      if t.alive then
        M.refresh(t)
      end
    end, 700)
  end

  t.paused = true
  local function done()
    t.paused = false
  end
  ui().confirm {
    title = ("Send %s?"):format(sig),
    danger = true,
    lines = M.kill_lines(nodes, pids, kb, mode, suicide),
    choices = {
      { key = "y", label = "send " .. sig },
      { key = "n", label = "keep", default = true },
    },
    on_choice = function(key)
      if key ~= "y" then
        return done()
      end
      if not suicide then
        done()
        return fire()
      end
      ui().confirm {
        title = "Really kill this nvim?",
        danger = true,
        lines = { "Your current editor will close. Unsaved work here is lost." },
        choices = { { key = "y", label = "yes, kill it" }, { key = "n", label = "keep", default = true } },
        on_choice = function(really)
          done()
          if really == "y" then
            fire()
          end
        end,
      }
    end,
  }
end

return M
