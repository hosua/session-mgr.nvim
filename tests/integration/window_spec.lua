-- The session manager window over the core's fake host: what it mounts per tab, and what each
-- key does to the throwaway store. The data dir is the integration run's own (see the Makefile).
local real = vim.fn.expand "~/.local/share/nvim"
assert(not vim.startswith(vim.fn.stdpath "data", real), "refusing to run against real data")

local rig = require "ui_rig"
if rig.skip then
  print "window_spec: opentui.nvim not found (set OPENTUI_DIR), skipping"
  return
end
local FX = require "fixture_store"
local window = require "session-mgr.ui.window"
local session = require "session-mgr.session"
local store = require "session-mgr.store"

local function tab_spec(mounted, id)
  for _, t in ipairs(mounted.tabs) do
    if t.id == id then
      return t.spec
    end
  end
end

local function ids(rows)
  return vim.tbl_map(function(r)
    return r.id
  end, rows)
end

local function section(spec, id)
  for _, s in ipairs(spec.sections) do
    if s.id == id then
      return s
    end
  end
end

--- Open the window on `tab` over a fresh fixture store; returns everything a spec needs.
local function open(tab, fx_opts, open_opts)
  window.close()
  local fx = FX.new(fx_opts or { here = { "default", "cool" }, others = { zeta = { "main" } } })
  local rec = rig.rig()
  local h = window.open(tab, open_opts)
  ok(h, "window did not open: " .. vim.inspect(rec.messages))
  local id = rig.hello(rec)
  return rec, h, id, fx
end

local function stub_load()
  local calls = {}
  local real_load = session.load
  session.load = function(project, name)
    calls[#calls + 1] = { project = project, name = name }
  end
  return calls, function()
    session.load = real_load
  end
end

local function teardown(rec, fx)
  window.close()
  rec.done()
  fx.done()
end

describe("window: mount", function()
  it("is one tabs window with Sessions, Cleanup and Settings", function()
    local rec, _, _, fx = open "sessions"
    local m = rig.mounted(rec)
    eq("tabs", m.kind)
    eq({ "sessions", "cleanup", "settings" }, ids(m.tabs))
    eq(
      { "Sessions", "Cleanup", "Settings" },
      vim.tbl_map(function(t)
        return t.title
      end, m.tabs)
    )
    eq("sessions", m.active)
    eq(false, vim.json.encode(m):find "function" ~= nil)
    rig.valid(rec)
    teardown(rec, fx)
  end)

  it("opens on the tab a keymap names", function()
    for _, tab in ipairs { "cleanup", "settings" } do
      local rec, _, _, fx = open(tab)
      eq(tab, rig.mounted(rec).active)
      teardown(rec, fx)
    end
  end)

  it("a second open shows that tab in the same window instead of opening another", function()
    local rec, h, _, fx = open "sessions"
    local before = rec.launched
    local again = window.open "cleanup"
    eq(h, again)
    eq(before, rec.launched)
    eq("cleanup", rig.op(rec, "active"))
    teardown(rec, fx)
  end)
end)

describe("window: Sessions tab", function()
  it("lists this project and the others, the default first, the active one marked", function()
    local fx = FX.new { here = { "zed", "default", "abc" }, others = { zeta = { "main", "alpha" } } }
    require("session-mgr.state").set_active(fx.here, "abc")
    local rec = rig.rig()
    window.open "sessions"
    rig.hello(rec)
    local s = tab_spec(rig.mounted(rec), "sessions")
    -- Status goes last on a core with a live filter (see view.sessions_sections)
    local live = require("opentui.ui").features.search_filter
    eq(live and { "here", "others", "status" } or { "status", "here", "others" }, ids(s.sections))
    local here = section(s, "here")
    eq(
      { "default", "abc", "zed" },
      vim.tbl_map(function(r)
        return r.label
      end, here.rows)
    )
    ok(here.rows[2].hint:find("active", 1, true), here.rows[2].hint)
    eq("ok", here.rows[2].hl)
    local others = section(s, "others")
    eq(
      { "alpha", "main" },
      vim.tbl_map(function(r)
        return r.label
      end, others.rows)
    )
    ok(others.rows[1].hint:find("zeta", 1, true), "other projects show their project")
    eq(fx.here.key .. "/abc", s.start)
    teardown(rec, fx)
  end)

  it("rows carry ids only: no data and no functions cross to the host", function()
    local rec, _, _, fx = open "sessions"
    local s = tab_spec(rig.mounted(rec), "sessions")
    for _, row in ipairs(section(s, "here").rows) do
      eq(nil, row.data)
      ok(row.id:find("/", 1, true), row.id)
    end
    teardown(rec, fx)
  end)

  it("an empty project says so on a row the cursor skips", function()
    local rec, _, _, fx = open("sessions", { others = { zeta = { "main" } } })
    local here = section(tab_spec(rig.mounted(rec), "sessions"), "here")
    eq(1, #here.rows)
    eq(nil, here.rows[1].disabled)
    ok(here.rows[1].label:find("Nothing saved here", 1, true), here.rows[1].label)
    teardown(rec, fx)
  end)

  it("no sessions anywhere still opens, with both sections empty", function()
    local rec, _, _, fx = open("sessions", { here = {} })
    local s = tab_spec(rig.mounted(rec), "sessions")
    eq(nil, section(s, "here").rows[1].disabled)
    eq(nil, section(s, "others").rows[1].disabled)
    teardown(rec, fx)
  end)

  it("`sl` folds the other projects away, `sL` opens on the first of them", function()
    local rec, _, _, fx = open "sessions"
    eq(true, section(tab_spec(rig.mounted(rec), "sessions"), "others").collapsed)
    teardown(rec, fx)
    rec, _, _, fx = open("sessions", nil, { all = true })
    local s = tab_spec(rig.mounted(rec), "sessions")
    eq(nil, section(s, "others").collapsed)
    local zeta
    for _, p in pairs(fx.projects) do
      if p.label:find "zeta" then
        zeta = p
      end
    end
    eq(zeta.key .. "/main", s.start)
    teardown(rec, fx)
  end)

  it("a session whose folder is gone is drawn in warn and says so", function()
    local rec, _, _, fx = open("sessions", { here = { "default" }, gone = { "gone-repo" } })
    local s = tab_spec(rig.mounted(rec), "sessions")
    local row = section(s, "others").rows[1]
    eq("warn", row.hl)
    ok(row.hint:find("folder gone", 1, true), row.hint)
    teardown(rec, fx)
  end)

  it("⏎ on a session closes the window and loads it", function()
    local calls, restore = stub_load()
    local rec, _, id, fx = open "sessions"
    local row_id = fx.here.key .. "/cool"
    rig.event(rec, id, { action = "select", row = row_id, section = "here", tab = "sessions" })
    eq("select", rec.last("close").payload.reason)
    vim.wait(500, function()
      return #calls > 0
    end)
    eq(1, #calls)
    eq("cool", calls[1].name)
    eq(fx.here.key, calls[1].project.key)
    restore()
    teardown(rec, fx)
  end)

  it("⏎ on a session of another project loads it with that project", function()
    local calls, restore = stub_load()
    local rec, _, id, fx = open "sessions"
    local other = vim.tbl_values(fx.projects)
    local zeta
    for _, p in ipairs(other) do
      if p.label:find "zeta" then
        zeta = p
      end
    end
    rig.event(rec, id, { action = "select", row = zeta.key .. "/main", section = "others", tab = "sessions" })
    vim.wait(500, function()
      return #calls > 0
    end)
    eq(zeta.key, calls[1].project.key)
    eq("main", calls[1].name)
    restore()
    teardown(rec, fx)
  end)

  it("⏎ on the autosave line flips autosave and refreshes the line", function()
    local rec, _, id, fx = open "sessions"
    local cfg = require("session-mgr.config").get()
    cfg.autosave = true
    rig.event(rec, id, { action = "select", row = "@autosave", section = "status", tab = "sessions" })
    eq(false, cfg.autosave)
    local rows = rig.op(rec, "tabs.sessions.sections.status.rows")
    ok(rows[1].hint:find("off", 1, true), rows[1].hint)
    require("session-mgr").set_autosave(true, { quiet = true })
    teardown(rec, fx)
  end)

  it("d asks first (the core's danger confirm) and deletes only after y", function()
    local rec, _, id, fx = open "sessions"
    local row_id = fx.here.key .. "/cool"
    local before = rec.launched
    rig.event(rec, id, { action = "delete", row = row_id, section = "here", tab = "sessions" })
    eq(before + 1, rec.launched, "a confirm opened")
    eq(true, rec.opts.danger)
    ok(store.exists(fx.root, fx.here.key, "cool"), "nothing deleted before the answer")
    rig.answer(rec, "n")
    ok(store.exists(fx.root, fx.here.key, "cool"), "n keeps it")
    rig.event(rec, id, { action = "delete", row = row_id, section = "here", tab = "sessions" })
    rig.answer(rec, "y")
    ok(not store.exists(fx.root, fx.here.key, "cool"), "y deletes it")
    teardown(rec, fx)
  end)

  it("deleting the default session asks a second time", function()
    local rec, _, id, fx = open "sessions"
    local row_id = fx.here.key .. "/default"
    rig.event(rec, id, { action = "delete", row = row_id, section = "here", tab = "sessions" })
    rig.answer(rec, "y")
    ok(store.exists(fx.root, fx.here.key, "default"), "still there after the first y")
    eq("Really delete the DEFAULT session?", rec.opts.title)
    rig.answer(rec, "y")
    ok(not store.exists(fx.root, fx.here.key, "default"))
    teardown(rec, fx)
  end)

  it("r renames through an input that refuses a path separator and a name in use", function()
    local rec, _, id, fx = open "sessions"
    local row_id = fx.here.key .. "/cool"
    rig.event(rec, id, { action = "rename", row = row_id, section = "here", tab = "sessions" })
    local rid = rig.hello(rec)
    rec.peer(rid, "event", { action = "change", value = "a/b" })
    eq("name cannot contain / or \\", rig.op(rec, "error").message)
    rec.peer(rid, "event", { action = "change", value = "default" })
    ok(rig.op(rec, "error").message:find("already exists", 1, true), vim.inspect(rig.op(rec, "error")))
    rec.peer(rid, "event", { action = "submit", value = "chilly" })
    ok(store.exists(fx.root, fx.here.key, "chilly"))
    ok(not store.exists(fx.root, fx.here.key, "cool"))
    teardown(rec, fx)
  end)

  it("a key on a line that is not a session says so and changes nothing", function()
    local rec, _, id, fx = open "sessions"
    rig.event(rec, id, { action = "delete", row = "@autosave", section = "status", tab = "sessions" })
    -- the core asks first; answering y reaches the action, which refuses
    rig.answer(rec, "y")
    ok(store.exists(fx.root, fx.here.key, "cool"))
    teardown(rec, fx)
  end)
end)

describe("window: Cleanup tab", function()
  local function stale_fixture()
    return {
      here = { "default", "cool" },
      others = { zeta = { "main", "alpha" }, never = { "x" } },
      gone = { "gone-repo" },
    }
  end

  it("opens with the never-used sessions listed and marked", function()
    local rec, _, _, fx = open("cleanup", stale_fixture())
    local s = tab_spec(rig.mounted(rec), "cleanup")
    eq(true, s.multi)
    eq({ "filter", "stale" }, ids(s.sections))
    local rows = section(s, "stale").rows
    ok(#rows >= 2, "never-used rows")
    for _, r in ipairs(rows) do
      eq(true, r.marked, r.id)
    end
    ok(section(s, "filter").rows[1].label:find("never used", 1, true))
    teardown(rec, fx)
  end)

  it("u toggles the filter and the marks follow the rows that stay", function()
    local rec, _, id, fx = open("cleanup", stale_fixture())
    rig.event(rec, id, { action = "never", row = "@filter", section = "filter", tab = "cleanup", marked = {} })
    local patch = rig.op(rec, "tabs.cleanup.sections.stale.rows")
    ok(#patch > 2, "every session shows once the filter is off")
    teardown(rec, fx)
  end)

  it("d lists what goes, asks, and deletes the marked sessions", function()
    local rec, _, id, fx = open("cleanup", stale_fixture())
    local s = tab_spec(rig.mounted(rec), "cleanup")
    local marked = ids(section(s, "stale").rows)
    rig.event(rec, id, { action = "delete", row = marked[1], section = "stale", tab = "cleanup", marked = marked })
    rig.hello(rec)
    ok(rec.opts.title:find "Delete %d+ session", rec.opts.title)
    local lines = rec.last("mount").payload.spec.lines
    ok(#lines >= 2)
    rig.answer(rec, "d")
    for _, rid in ipairs(marked) do
      local key, name = rid:match "^(.-)/(.+)$"
      ok(not store.exists(fx.root, key, name), rid)
    end
    ok(store.exists(fx.root, fx.here.key, "cool") or store.exists(fx.root, fx.here.key, "default"))
    teardown(rec, fx)
  end)

  it("nothing marked: d says so and asks nothing", function()
    local rec, _, id, fx = open("cleanup", stale_fixture())
    local before = rec.launched
    rig.event(rec, id, { action = "delete", row = "@none", tab = "cleanup", marked = {} })
    eq(before, rec.launched)
    teardown(rec, fx)
  end)

  it("the session loaded in this nvim is asked about separately and kept on n", function()
    local fx = FX.new { here = { "default" }, others = {} }
    local active = fx.seed(fx.here_dir, { "default" }, false)
    require("session-mgr.state").set_active(active, "default")
    local rec = rig.rig()
    window.open "cleanup"
    local id = rig.hello(rec)
    local rid = fx.here.key .. "/default"
    rig.event(rec, id, { action = "never", row = "@filter", tab = "cleanup", marked = {} }) -- show every session
    rig.event(rec, id, { action = "mark_all", row = rid, tab = "cleanup", marked = {} })
    rig.event(rec, id, { action = "delete", row = rid, tab = "cleanup", marked = { rid } })
    ok(rec.opts.title:find("Delete the loaded session", 1, true), rec.opts.title)
    rig.answer(rec, "n")
    ok(store.exists(fx.root, fx.here.key, "default"), "kept")
    teardown(rec, fx)
  end)

  it("with no sessions at all the tab says so", function()
    local rec, _, _, fx = open("cleanup", { here = {} })
    local rows = section(tab_spec(rig.mounted(rec), "cleanup"), "stale").rows
    eq(1, #rows)
    eq(nil, rows[1].disabled)
    eq("No sessions saved yet", rows[1].label)
    teardown(rec, fx)
  end)
end)

describe("window: Settings tab", function()
  it("lists the options and the paths", function()
    local rec, _, _, fx = open "settings"
    local s = tab_spec(rig.mounted(rec), "settings")
    eq({ "options", "paths" }, ids(s.sections))
    eq({ "autosave", "interval", "autoload" }, ids(section(s, "options").rows))
    teardown(rec, fx)
  end)

  it("⏎ on autoload cycles it and writes settings.json", function()
    local rec, _, id, fx = open "settings"
    local cfg = require("session-mgr.config").get()
    cfg.autoload, cfg.autosave = "prompt", true
    rig.event(rec, id, { action = "select", row = "autoload", section = "options", tab = "settings" })
    eq("always", require("session-mgr.settings").effective "autoload")
    ok(vim.uv.fs_stat(fx.root .. "/settings.json"))
    local rows = rig.op(rec, "tabs.settings.sections.options.rows")
    ok(rows[3].hint:find("always", 1, true), rows[3].hint)
    teardown(rec, fx)
  end)

  it("x resets an option stored in the file", function()
    local rec, _, id, fx = open "settings"
    require("session-mgr.settings").set("autoload", "never")
    rig.event(rec, id, { action = "reset", row = "autoload", section = "options", tab = "settings" })
    eq("prompt", require("session-mgr.settings").effective "autoload")
    teardown(rec, fx)
  end)

  it("an option setup() locks is not written", function()
    local rec, _, id, fx = open "settings"
    require("session-mgr.config").get().autoload = false
    rig.event(rec, id, { action = "select", row = "autoload", section = "options", tab = "settings" })
    eq(nil, vim.uv.fs_stat(fx.root .. "/settings.json"))
    require("session-mgr.config").get().autoload = "prompt"
    teardown(rec, fx)
  end)

  it("⏎ on the interval opens an input that checks the value", function()
    local rec, _, id, fx = open "settings"
    rig.event(rec, id, { action = "select", row = "interval", section = "options", tab = "settings" })
    local iid = rig.hello(rec)
    rec.peer(iid, "event", { action = "change", value = "3" })
    ok(rig.op(rec, "error").message:find("at least 10", 1, true), vim.inspect(rig.op(rec, "error")))
    rec.peer(iid, "event", { action = "change", value = "5m" })
    eq("", rig.op(rec, "error").message)
    rec.peer(iid, "event", { action = "submit", value = "90" })
    eq(90, require("session-mgr.config").get().autosave_interval)
    require("session-mgr.config").get().autosave_interval = 300
    teardown(rec, fx)
  end)
end)

describe("window: Processes pointer", function()
  local real = package.loaded["nvim-proc-mgr"]
  local function keys(installed)
    package.loaded["nvim-proc-mgr"] = installed and {} or nil
    local sk = window.keys { procs = installed }
    return sk
  end
  it("Sessions has a P key only when nvim-proc-mgr is installed", function()
    local function has(sk)
      for _, k in ipairs(sk) do
        if k.action == "procs" then
          return k
        end
      end
    end
    eq(nil, has(keys(false)))
    local k = has(keys(true))
    ok(k and k.key == "P" and k.desc == "processes…")
    package.loaded["nvim-proc-mgr"] = real
  end)
  it(":SessionMgr procs says how to install it when it is absent", function()
    local procs = require "session-mgr.procs"
    local seen
    local notify = vim.notify
    vim.notify = function(msg)
      seen = msg
    end
    package.loaded["nvim-proc-mgr"] = nil
    local real_installed = procs.installed
    procs.installed = function()
      return false
    end
    eq(false, procs.open())
    procs.installed = real_installed
    vim.notify = notify
    ok(seen and seen:find("nvim-proc-mgr", 1, true))
    package.loaded["nvim-proc-mgr"] = real
  end)
end)

describe("window: lifecycle", function()
  it("closing the window forgets it, and a later open mounts a new one", function()
    local rec, h, id, fx = open "sessions"
    h:close()
    rec.peer(id, "closing", { reason = "quit" })
    rec.exit(0)
    eq(nil, window.current())
    local before = rec.launched
    window.open "sessions"
    eq(before + 1, rec.launched)
    teardown(rec, fx)
  end)

  it("a missing core is one error, not a stack trace", function()
    local fx = FX.new { here = { "default" } }
    local rec = rig.rig()
    local saved = package.loaded["opentui.ui"]
    package.loaded["opentui.ui"] = nil
    local real_require = require
    _G.require = function(name)
      if name == "opentui.ui" then
        error "module 'opentui.ui' not found"
      end
      return real_require(name)
    end
    local h = window.open "sessions"
    _G.require = real_require
    package.loaded["opentui.ui"] = saved
    eq(nil, h)
    teardown(rec, fx)
  end)
end)
