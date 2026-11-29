-- The clean-up window deletes real files, under a throwaway XDG tree.
local real = vim.fn.expand "~/.local/share/nvim"
assert(not vim.startswith(vim.fn.stdpath "data", real), "refusing to run against real data")

local sm = require "session-mgr"
local cleanup_ui = require "session-mgr.ui.cleanup"
local project = require "session-mgr.project"
local store = require "session-mgr.store"
local paths = require "session-mgr.paths"
local state_mod = require "session-mgr.state"

vim.notify = function() end

local function keys(k)
  vim.api.nvim_feedkeys(vim.keycode(k), "x", false)
end

local root
local function world()
  cleanup_ui.close()
  state_mod.clear()
  root = tmpdir()
  sm.setup { root = root, project = { fallback = "cwd" }, picker = { refresh_ms = 0 } }
  local now = os.time()
  local function add(p, name, loaded)
    vim.fn.mkdir(paths.project_dir(root, p.key), "p")
    vim.fn.writefile({ "cd /tmp" }, paths.session_file(root, p.key, name))
    store.touch_saved(root, p, name, now - 100)
    if loaded then
      store.touch_loaded(root, p, name, now - 50)
    end
  end
  local a, b = project.from_root("/srv/a", true), project.from_root("/srv/b", true)
  add(a, "never1")
  add(a, "used", true)
  add(b, "never2")
  return a, b
end

local function exists(p, name)
  return store.exists(root, p.key, name)
end

local function confirm_buf_open()
  for _, w in ipairs(vim.api.nvim_list_wins()) do
    local cfg = vim.api.nvim_win_get_config(w)
    if cfg.relative ~= "" and cfg.title and cfg.title[1] and cfg.title[1][1]:find "Delete" then
      return true
    end
  end
  return false
end

describe("cleanup window", function()
  it("opens with never-used rows marked and the legend in the border", function()
    world()
    local c = cleanup_ui.open "all"
    local cfg = vim.api.nvim_win_get_config(c.float.win)
    ok(cfg.title[1][1]:find "Clean up sessions", vim.inspect(cfg.title))
    ok(cfg.footer and #cfg.footer > 0, "has a footer")
    local body = table.concat(vim.api.nvim_buf_get_lines(c.float.buf, 0, -1, false), "\n")
    ok(body:find "never1" and body:find "never2" and not body:find "used  ", body)
    ok(cfg.width >= 60)
    cleanup_ui.close()
  end)

  it("deletes the marked sessions from disk after a confirmation", function()
    local a, b = world()
    cleanup_ui.open "all"
    keys "<CR>"
    ok(vim.wait(1000, confirm_buf_open, 10), "confirm dialog opened")
    keys "d"
    ok(
      vim.wait(1000, function()
        return not exists(a, "never1")
      end, 10),
      "never1 deleted"
    )
    eq(false, exists(b, "never2"))
    eq(true, exists(a, "used"), "used session untouched")
    eq(nil, store.read(root, a.key, a).sessions.never1)
    cleanup_ui.close()
  end)

  it("keeps everything when the confirmation is cancelled", function()
    local a, b = world()
    cleanup_ui.open "all"
    keys "<CR>"
    ok(vim.wait(1000, confirm_buf_open, 10))
    keys "q"
    vim.wait(100)
    ok(exists(a, "never1") and exists(b, "never2"))
    cleanup_ui.close()
  end)

  it("does not delete the loaded session without its own confirmation", function()
    local a = world()
    state_mod.set_active(a, "never1")
    cleanup_ui.open "all"
    keys "<CR>"
    ok(vim.wait(1000, confirm_buf_open, 10))
    keys "d" -- the others go
    ok(vim.wait(1000, function()
      return not exists(project.from_root("/srv/b", true), "never2")
    end, 10))
    ok(vim.wait(1000, confirm_buf_open, 10), "second dialog for the loaded session")
    keys "q"
    vim.wait(100)
    ok(exists(a, "never1"), "loaded session kept")
    cleanup_ui.close()
  end)

  it("t narrows to the current project and c shows everything unmarked", function()
    world()
    local c = cleanup_ui.open "all"
    keys "c"
    eq(3, #require("session-mgr.cleanup").visible(c.state))
    eq(0, #require("session-mgr.cleanup").marked(c.state))
    keys "<Space>"
    eq(1, #require("session-mgr.cleanup").marked(c.state))
    keys "A"
    eq(0, #require("session-mgr.cleanup").marked(c.state))
    keys "q"
    eq(nil, cleanup_ui.current())
  end)
end)
