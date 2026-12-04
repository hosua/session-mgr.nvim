local config = require "session-mgr.config"

local function quiet(fn)
  local notify, msgs = vim.notify, {}
  vim.notify = function(m)
    msgs[#msgs + 1] = m
  end
  local ok, err = pcall(fn)
  vim.notify = notify
  if not ok then
    error(err, 0)
  end
  return msgs
end

describe("config", function()
  it("resolves defaults with no opts and no problems", function()
    local cfg, problems = config.resolve()
    eq({}, problems)
    eq("default", cfg.default_name)
    eq(true, cfg.load.replace)
    eq(true, cfg.autosave)
    eq(300, cfg.autosave_interval)
    eq(false, cfg.resave_active)
    eq(vim.fs.normalize(vim.fn.stdpath "data" .. "/sessions"), cfg.root)
  end)

  it("reports unknown keys, nested too, instead of ignoring them", function()
    local problems
    local msgs = quiet(function()
      problems = select(2, config.resolve { autosav = true, save_prompt = { prefil_active = false } })
    end)
    eq({ "unknown key autosav", "unknown key save_prompt.prefil_active" }, problems)
    eq(1, #msgs)
  end)

  it("rejects an autosave_interval between 0 and 10 seconds", function()
    local cfg, problems
    quiet(function()
      cfg, problems = config.resolve { autosave_interval = 3 }
    end)
    eq({ "autosave_interval must be 0 or >= 10 seconds, got 3" }, problems)
    eq(300, cfg.autosave_interval)
    eq({}, select(2, config.resolve { autosave_interval = 0 }))
    eq({}, select(2, config.resolve { autosave_interval = 60 }))
  end)

  it("validates autoload, project.fallback and the string lists", function()
    local cfg, problems
    eq("prompt", config.resolve().autoload)
    for _, v in ipairs { "prompt", "always", false } do
      eq({}, select(2, config.resolve { autoload = v }))
    end
    quiet(function()
      cfg, problems = config.resolve { autoload = "sometimes" }
    end)
    eq({ 'autoload must be prompt|always|false, got "sometimes"' }, problems)
    eq("prompt", cfg.autoload)
    quiet(function()
      problems = select(2, config.resolve { autoload = true })
    end)
    eq({ "autoload must be string or false, got boolean" }, problems)

    quiet(function()
      cfg, problems = config.resolve { project = { fallback = "root" } }
    end)
    eq({ "project.fallback must be home|cwd, got root" }, problems)
    eq("home", cfg.project.fallback)
    eq({}, select(2, config.resolve { project = { fallback = "cwd", markers = { ".git-ish" } } }))

    eq(true, config.resolve().project.require_access)
    eq(false, config.resolve({ project = { require_access = false } }).project.require_access)
    quiet(function()
      cfg, problems = config.resolve { project = { require_access = "no" } }
    end)
    eq({ "project.require_access must be boolean, got string" }, problems)
    eq(true, cfg.project.require_access)

    quiet(function()
      cfg, problems = config.resolve { project = { markers = { 1 } }, ignore = { patterns = { {} } } }
    end)
    eq({ "project.markers must be a list of strings", "ignore.patterns must be a list of strings" }, problems)
    eq({ ".hg", ".session-root" }, cfg.project.markers)
    eq("COMMIT_EDITMSG$", cfg.ignore.patterns[1])
  end)

  it("reports a wrong type with the dotted option name", function()
    local problems
    quiet(function()
      problems = select(2, config.resolve { load = { replace = "yes" } })
    end)
    eq({ "load.replace must be boolean, got string" }, problems)
  end)

  it("accepts the optional types for false-by-default options", function()
    local _, problems = config.resolve {
      sessionoptions = false,
      hints = { load_key = "<leader>sl" },
      hooks = { pre_save = function() end },
    }
    eq({}, problems)
  end)

  it("reports the options of the old picker as unknown", function()
    local problems
    quiet(function()
      problems = select(2, config.resolve { picker = { max_width = 40 }, save_prompt = { width = 50 } })
    end)
    eq({ "unknown key picker", "unknown key save_prompt.width" }, problems)
  end)

  it("deep-merges without mutating the defaults", function()
    local before = vim.deepcopy(config.defaults)
    local cfg = config.resolve { procs = { orphans = false } }
    eq(false, cfg.procs.orphans)
    eq(2000, cfg.procs.refresh_ms)
    eq(before, config.defaults)
  end)

  it("normalises root (~ and trailing slash)", function()
    local cfg = config.resolve { root = "~/sess/" }
    eq(vim.fs.normalize "~/sess", cfg.root)
  end)
end)

describe("config procs", function()
  local config = require "session-mgr.config"
  local notify = vim.notify
  vim.notify = function() end
  it("rejects a bad memory mode, sort and negative numbers", function()
    local cfg, problems = config.resolve { procs = { memory = "vss", default_sort = { key = "x" }, refresh_ms = -1 } }
    eq("pss", cfg.procs.memory)
    eq({ key = "tree", dir = "desc" }, cfg.procs.default_sort)
    eq(2000, cfg.procs.refresh_ms)
    eq(3, #problems)
  end)
  it("accepts rss", function()
    local cfg, problems = config.resolve { procs = { memory = "rss" } }
    eq("rss", cfg.procs.memory)
    eq({}, problems)
  end)
  vim.notify = notify
  config.resolve()
end)
