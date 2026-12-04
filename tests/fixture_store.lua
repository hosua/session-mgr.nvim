--- A throwaway session store for the window specs: projects with no sessions, one, many, and
--- one whose folder is gone. NOW is fixed so every relative time is deterministic.
---
---   local fx = require("fixture_store").new { projects = { "one", "many", "gone" } }
---   fx.here        the current project (cwd is moved into it)
---   fx.root        the sessions root (already passed to config.resolve)
local F = {}

F.NOW = os.time { year = 2026, month = 9, day = 19, hour = 12, min = 0, sec = 0 }
local D = 86400

--- @param opts { here: string[]|nil, others: table<string, string[]>|nil, gone: string[]|nil, active: string|nil }
function F.new(opts)
  opts = opts or {}
  local base = tmpdir()
  local root = base .. "/sessions"
  vim.fn.mkdir(root, "p")
  require("session-mgr.config").resolve { root = root, migrate_legacy = false, toast = false }
  local project_mod = require "session-mgr.project"
  local store = require "session-mgr.store"
  local fx = { root = root, base = base, projects = {} }

  local function seed(dir, names, is_git, project_opts)
    local p = project_mod.from_root(dir, is_git)
    vim.fn.mkdir(root .. "/" .. p.key, "p")
    for i, name in ipairs(names) do
      vim.fn.writefile(
        { "cd " .. dir, "badd +1 a.txt", "badd +1 b.txt", "edit a.txt" },
        root .. "/" .. p.key .. "/" .. name .. ".vim"
      )
      store.touch_saved(root, p, name, F.NOW - i * D)
      if i % 2 == 1 and not (project_opts and project_opts.never) then
        store.touch_loaded(root, p, name, F.NOW - i * 3600)
      end
    end
    fx.projects[dir] = p
    return p
  end
  fx.seed = seed

  local here_dir = base .. "/work-here"
  vim.fn.mkdir(here_dir, "p")
  vim.fn.writefile({}, here_dir .. "/.session-root") -- a project of its own, not the home fallback
  here_dir = vim.uv.fs_realpath(here_dir)
  fx.here_dir = here_dir
  if opts.here and #opts.here > 0 then
    fx.here = seed(here_dir, opts.here, false)
  else
    fx.here = project_mod.from_root(here_dir, false)
  end
  for name, sessions in pairs(opts.others or {}) do
    local dir = base .. "/" .. name
    vim.fn.mkdir(dir, "p")
    seed(vim.uv.fs_realpath(dir), sessions, true, { never = name == "never" })
  end
  for _, name in ipairs(opts.gone or {}) do
    -- never created: the folder the session was saved from is gone
    seed(base .. "/" .. name, { "old" }, true, { never = true })
  end
  vim.cmd.cd(here_dir)
  function fx.done()
    require("session-mgr.state").clear()
  end
  return fx
end

return F
