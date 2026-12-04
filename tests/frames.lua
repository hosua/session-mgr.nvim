--- Draw a session-mgr window headless with the core's host (`opentui-nvim host --script`): one
--- character frame per step, no terminal. Specs are built from plain fixtures (no disk), so a
--- frame only changes when the window does. `UPDATE_SNAPSHOTS=1 make test` rewrites the files.
local F = require "fixture_rows"
local cleanup = require "session-mgr.cleanup"
local view = require "session-mgr.ui.view"

local M = {}

local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")
M.THEME = root .. "/tests/fixtures/theme_dark.json"
M.DIR = root .. "/tests/snapshots"

--- The host binary of the core under test, or nil.
function M.binary()
  local core = vim.g.session_mgr_opentui
  local bin = core and (core .. "/bin/opentui-nvim")
  if bin and vim.fn.executable(bin) == 1 then
    return bin
  end
end

local D = 86400

--- The data of a scenario as view parts. NOW is fixed, `gone` marks folders that no longer exist.
--- @param name "empty"|"one"|"many"|"gone"
function M.parts(name)
  local here, others, all = {}, {}, {}
  local active
  if name == "one" then
    here = { F.rows_a()[3] }
    all = here
  elseif name == "many" then
    here = F.rows_a()
    for _, r in ipairs(F.rows_all()) do
      if r.key ~= "%a" then
        others[#others + 1] = r
      end
    end
    all = F.rows_all()
    active = { key = "%a", name = "cool" }
  elseif name == "gone" then
    here = { F.rows_a()[3], F.rows_a()[4] }
    local lost =
      vim.tbl_extend("force", F.rows_a()[1], { key = "%lost", label = "old-repo", name = "main", gone = true })
    lost.last_used = nil
    others = { lost }
    all = vim.list_extend(vim.list_slice(here), others)
  end
  local o = { now = F.NOW + D / 2, default_name = "default", active = active }
  local state = cleanup.new(all, "all")
  if name == "many" then
    state = cleanup.clear_filters(state)
    state = cleanup.mark_visible(cleanup.set_filters(state, { never = true }))
  end
  if name == "gone" then
    state = cleanup.set_filters(state, { never = false, gone = true })
  end
  local procs = "loading"
  if name == "many" then
    local fx = require "fixture_procs"
    local pm = require "session-mgr.ui.procs_model"
    procs = require("session-mgr.ui.procs").rows(pm.new { forest = fx.forest(), sort = { key = "pid", dir = "asc" } })
  end
  local project = { key = "%a", root = "/home/me/dev/repo-a", label = "repo-a", is_git = true }
  return {
    sessions = view.sessions_sections {
      here = here,
      others = others,
      project = project,
      status = { autosave = name ~= "one", interval = 300, autoload = "prompt" },
      opts = o,
    },
    cleanup = view.cleanup_sections(state, {
      now = o.now,
      size = function(r)
        return 1024 * (#r.name + 3)
      end,
    }),
    settings = view.settings_sections {
      settings = { { key = "autoload", value = "prompt", source = name == "many" and "settings" or "setup" } },
      autosave = name ~= "one",
      interval = 300,
      root = "/home/me/.local/share/nvim/sessions",
      file = "/home/me/.local/share/nvim/sessions/settings.json",
      default_name = "default",
      home = "/home/me",
    },
    procs = procs,
    memory = "pss",
  }
end

--- Run `steps` over the tabs window of `parts` and return the frames by name.
--- @param parts table
--- @param tab string
--- @param steps table[] host script steps ({ key = "j" }, { frame = "name" }, ...)
--- @param size string "WxH"
--- @return table<string, string> frames, table effects
function M.run(parts, tab, steps, size)
  local window = require "session-mgr.ui.window"
  local spec = window.build_spec(parts, tab, { start = nil }, nil)
  local norm = require("opentui.pane").normalize("tabs", spec)
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, "p")
  vim.fn.writefile({ vim.json.encode(require("opentui.ui").wire(norm)) }, dir .. "/spec.json")
  vim.fn.writefile({ vim.json.encode(vim.list_extend({ { wait = "idle" } }, steps)) }, dir .. "/script.json")
  local res = vim
    .system({
      M.binary(),
      "host",
      "--spec=" .. dir .. "/spec.json",
      "--theme=" .. M.THEME,
      "--script=" .. dir .. "/script.json",
      "--frames=" .. dir .. "/frames",
      "--size=" .. size,
    }, { text = true })
    :wait(30000)
  if res.code ~= 0 then
    error("host failed: " .. tostring(res.stderr))
  end
  local frames = {}
  for _, s in ipairs(steps) do
    if s.frame then
      frames[s.frame] = table.concat(vim.fn.readfile(dir .. "/frames/" .. s.frame .. ".txt"), "\n")
    end
  end
  local effects = vim.json.decode(table.concat(vim.fn.readfile(dir .. "/frames/effects.json"), "\n"))
  vim.fn.delete(dir, "rf")
  return frames, effects
end

--- Compare a frame with tests/snapshots/<name>.txt; UPDATE_SNAPSHOTS=1 writes it.
--- @return boolean same, string|nil diff
function M.compare(name, frame)
  local path = M.DIR .. "/" .. name .. ".txt"
  local text = frame:gsub("%s+\n", "\n"):gsub("%s+$", "") .. "\n"
  if vim.env.UPDATE_SNAPSHOTS == "1" then
    vim.fn.mkdir(M.DIR, "p")
    vim.fn.writefile(vim.split(text, "\n", { plain = true, trimempty = true }), path)
    return true
  end
  if vim.fn.filereadable(path) == 0 then
    return false, "no snapshot " .. path .. " (UPDATE_SNAPSHOTS=1 writes it)"
  end
  local want = table.concat(vim.fn.readfile(path), "\n") .. "\n"
  if want == text then
    return true
  end
  return false, ("snapshot %s differs\n--- want\n%s--- got\n%s"):format(name, want, text)
end

return M
