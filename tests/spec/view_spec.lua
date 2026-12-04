-- ui/view: the specs of every tab as pure data (rows, hints, empty states, ids).
local view = require "session-mgr.ui.view"
local cleanup = require "session-mgr.cleanup"
local F = require "fixture_rows"

local NOW = F.NOW
local D = 86400

local function opts(extra)
  return vim.tbl_extend("force", { now = NOW, default_name = "default" }, extra or {})
end

local function labels(rows)
  return vim.tbl_map(function(r)
    return r.label
  end, rows)
end

describe("view.sort", function()
  it("puts the default first, then A-Z ignoring case, then by project key", function()
    local rows = {
      { key = "b", label = "b", name = "Zed" },
      { key = "a", label = "a", name = "abc" },
      { key = "c", label = "c", name = "default" },
      { key = "a2", label = "a", name = "ABC" },
    }
    local out = view.sort(rows, "default")
    eq(
      { "default", "abc", "ABC", "Zed" },
      vim.tbl_map(function(r)
        return r.name
      end, out)
    )
    eq({ "a", "a2" }, { out[2].key, out[3].key })
  end)
  it("groups by project label first for the other projects", function()
    local out = view.sort({
      { key = "2", label = "zeta", name = "a" },
      { key = "1", label = "Alpha", name = "z" },
    }, "default", true)
    eq(
      { "Alpha", "zeta" },
      vim.tbl_map(function(r)
        return r.label
      end, out)
    )
  end)
  it("does not touch its input", function()
    local rows = F.rows_a()
    local first = rows[1].name
    view.sort(rows, "default")
    eq(first, rows[1].name)
  end)
end)

describe("view.session_row", function()
  local row = F.rows_a()[1] -- cool: 42 uses, loaded 8 days ago
  it("has an id of key/name and no data", function()
    local r = view.session_row(row, opts())
    eq("%a/cool", r.id)
    eq("cool", r.label)
    eq(nil, r.data)
  end)
  it("says how often and when it was loaded", function()
    local r = view.session_row(row, opts())
    ok(r.hint:find("42 loads", 1, true), r.hint)
    ok(r.hint:find("last ", 1, true), r.hint)
  end)
  it("says never loaded and when it was saved for a session no one loaded", function()
    local never = F.rows_a()[5]
    local r = view.session_row(never, opts())
    ok(r.hint:find("never loaded · saved", 1, true), r.hint)
  end)
  it("marks the active session in ok", function()
    local r = view.session_row(row, opts { active = { key = "%a", name = "cool" } })
    eq("ok", r.hl)
    ok(r.hint:find("active", 1, true))
    eq(nil, view.session_row(row, opts { active = { key = "%a", name = "abc" } }).hl)
  end)
  it("warns when the project folder is gone", function()
    local r = view.session_row(
      row,
      opts {
        gone = function()
          return true
        end,
      }
    )
    eq("warn", r.hl)
    ok(r.hint:find("folder gone", 1, true))
  end)
  it("shows the project after the name for other projects", function()
    local r = view.session_row(F.rows_all()[6], opts { show_project = true })
    ok(r.hint:find("repo-b", 1, true), r.hint)
  end)
  it("one load is singular", function()
    local one = vim.tbl_extend("force", row, { uses = 1 })
    ok(view.session_row(one, opts()).hint:find("1 load ", 1, true))
  end)
end)

describe("view.sessions_sections", function()
  local function sections(here, others)
    return view.sessions_sections {
      here = here,
      others = others,
      project = F.project_a,
      status = { autosave = true, interval = 300, autoload = "prompt" },
      opts = opts(),
    }
  end
  it("has status, this project and other projects, in that order", function()
    local s = sections(F.rows_a(), {})
    eq(
      { "status", "here", "others" },
      vim.tbl_map(function(x)
        return x.id
      end, s)
    )
    eq("This project · repo-a", s[2].title)
  end)
  it("lists the default first", function()
    eq({ "default", "abc", "cool", "cooli", "coolio" }, labels(sections(F.rows_a(), {})[2].rows))
  end)
  it("an empty project and no other projects each get one line the cursor skips", function()
    local s = sections({}, {})
    for _, i in ipairs { 2, 3 } do
      eq(1, #s[i].rows)
      eq(true, s[i].rows[1].disabled)
      eq("dim", s[i].rows[1].hl)
    end
    ok(s[2].rows[1].label:find("s saves one", 1, true))
  end)
  it("one project with a single session", function()
    local s = sections({ F.rows_a()[1] }, {})
    eq({ "cool" }, labels(s[2].rows))
  end)
  it("many sessions across projects keep every project's rows apart", function()
    local all = F.rows_all()
    local others = vim.tbl_filter(function(r)
      return r.key ~= "%a"
    end, all)
    local s = sections(F.rows_a(), others)
    eq(3, #s[3].rows)
    eq(
      { "Notes", "repo-b", "repo-b" },
      vim.tbl_map(function(r)
        return r.hint:match "^(%S+)"
      end, s[3].rows)
    )
  end)
  it("collapses the other projects on request", function()
    local s = view.sessions_sections {
      here = F.rows_a(),
      others = {},
      project = F.project_a,
      status = { autosave = true, interval = 300, autoload = "prompt" },
      opts = opts(),
      collapse_others = true,
    }
    eq(true, s[3].collapsed)
  end)
end)

describe("view.status_rows", function()
  it("autosave says on with its interval, or off", function()
    eq("on · every 5m", view.status_rows({ autosave = true, interval = 300, autoload = "prompt" })[1].hint)
    eq("on · every 90s", view.status_rows({ autosave = true, interval = 90, autoload = "prompt" })[1].hint)
    eq(
      "on · on exit and before a load",
      view.status_rows({ autosave = true, interval = 0, autoload = "prompt" })[1].hint
    )
    local off = view.status_rows({ autosave = false, interval = 300, autoload = "prompt" })[1]
    eq("off", off.hint)
    eq("warn", off.hl)
  end)
  it("autoload names its value, and a setup() lock in warn", function()
    local rows =
      view.status_rows { autosave = true, interval = 300, autoload = "never", locked = "setup() has autoload = false" }
    eq("warn", rows[2].hl)
    ok(rows[2].hint:find("setup()", 1, true))
    eq("dim", view.status_rows({ autosave = true, interval = 300, autoload = "never" })[2].hl)
    eq("ok", view.status_rows({ autosave = true, interval = 300, autoload = "always" })[2].hl)
  end)
end)

describe("view.preview_lines", function()
  local info = { cwd = "/home/me/dev/repo-a", files = { "a.lua", "/home/me/b.lua" }, tabs = 2, wins = 3 }
  local o = { home = "/home/me", now = NOW }
  it("says what is inside a session", function()
    local lines = view.preview_lines(F.rows_a()[1], info, o)
    eq("project  repo-a", lines[1])
    eq("cwd      ~/dev/repo-a", lines[2])
    eq("layout   2 tabs, 3 windows", lines[3])
    ok(table.concat(lines, "\n"):find("2 files", 1, true))
    ok(table.concat(lines, "\n"):find("• ~/b.lua", 1, true))
  end)
  it("copes with an unreadable session and with nothing selected", function()
    eq({ "cannot read this session", "boom" }, view.preview_lines(F.rows_a()[1], nil, { now = NOW, err = "boom" }))
    eq({ "nothing selected" }, view.preview_lines(nil, nil, o))
  end)
  it("an empty workspace says so and caps a long file list", function()
    local empty = view.preview_lines(F.rows_a()[1], { files = {}, tabs = 1, wins = 1 }, o)
    ok(empty[#empty]:find("empty workspace", 1, true))
    local many = {}
    for i = 1, 60 do
      many[i] = "f" .. i
    end
    local lines = view.preview_lines(F.rows_a()[1], { files = many, tabs = 1, wins = 1 }, o)
    ok(lines[#lines]:find("and 20 more", 1, true), lines[#lines])
  end)
end)

describe("view.cleanup_sections", function()
  local rows = {
    { key = "a", label = "repo-a", name = "x", uses = 0, updated = NOW - 3 * D },
    { key = "b", label = "repo-b", name = "y", uses = 2, last_used = NOW - D, updated = NOW - 9 * D, gone = true },
  }
  it("opens on never-used sessions, marked, with a filter line", function()
    local s = view.cleanup_sections(cleanup.new(rows, "all"), {
      now = NOW,
      size = function()
        return 2048
      end,
    })
    eq(
      { "filter", "stale" },
      vim.tbl_map(function(x)
        return x.id
      end, s)
    )
    eq({ "x" }, labels(s[2].rows))
    eq(true, s[2].rows[1].marked)
    ok(s[1].rows[1].label:find("all projects · never used", 1, true), s[1].rows[1].label)
    eq("1 shown · 1 marked", s[1].rows[1].hint)
    ok(s[2].rows[1].hint:find("2 KB", 1, true), s[2].rows[1].hint)
  end)
  it("shows a gone folder in warn when every session is listed", function()
    local s = view.cleanup_sections(cleanup.clear_filters(cleanup.new(rows, "all")), { now = NOW })
    eq({ "x", "y" }, labels(s[2].rows))
    eq("warn", s[2].rows[2].hl)
    ok(s[2].rows[2].hint:find("folder gone", 1, true))
    eq(nil, s[2].rows[1].marked)
  end)
  it("the folder-gone filter names itself", function()
    local state = cleanup.set_filters(cleanup.new(rows, "project"), { never = false, gone = true })
    local s = view.cleanup_sections(state, { now = NOW })
    eq({ "y" }, labels(s[2].rows))
    ok(s[1].rows[1].label:find("this project · folder gone", 1, true), s[1].rows[1].label)
  end)
  it("empty states: no sessions at all, and filters that match nothing", function()
    local none = view.cleanup_sections(cleanup.new({}, "all"), { now = NOW })
    eq("No sessions saved yet", none[2].rows[1].label)
    eq(true, none[2].rows[1].disabled)
    local nomatch =
      view.cleanup_sections(cleanup.set_filters(cleanup.new(rows, "all"), { name = "zzz" }), { now = NOW })
    ok(nomatch[2].rows[1].label:find("Nothing matches", 1, true))
  end)
end)

describe("view.bytes", function()
  it("is B, KB or MB", function()
    eq("12 B", view.bytes(12))
    eq("2 KB", view.bytes(2048))
    eq("1.5 MB", view.bytes(1572864))
    eq("?", view.bytes(nil))
  end)
end)

describe("view.settings_sections", function()
  local base = {
    settings = { { key = "autoload", value = "prompt", source = "setup" } },
    autosave = true,
    interval = 300,
    root = "/home/me/.local/share/nvim/sessions",
    file = "/home/me/.local/share/nvim/sessions/settings.json",
    default_name = "default",
    home = "/home/me",
  }
  it("lists autosave, its interval and every stored option", function()
    local s = view.settings_sections(base)
    eq(
      { "autosave", "interval", "autoload" },
      vim.tbl_map(function(r)
        return r.id
      end, s[1].rows)
    )
    ok(s[1].rows[1].hint:find("this nvim only", 1, true))
    ok(s[1].rows[3].hint:find("⏎ cycles", 1, true))
  end)
  it("names the paths with ~", function()
    local s = view.settings_sections(base)
    eq("~/.local/share/nvim/sessions", s[2].rows[1].hint)
    eq(true, s[2].rows[1].disabled)
  end)
  it("a locked option says why and does not offer ⏎", function()
    local locked = vim.deepcopy(base)
    locked.settings[1].locked = "setup() has autoload = false"
    local row = view.settings_sections(locked)[1].rows[3]
    eq("warn", row.hl)
    ok(row.hint:find("file ignored", 1, true) and not row.hint:find("cycles", 1, true), row.hint)
  end)
  it("an unusable settings.json is said on its row", function()
    local broken = vim.tbl_extend("force", base, { file_error = "not a JSON object" })
    local row = view.settings_sections(broken)[2].rows[2]
    eq("warn", row.hl)
    ok(row.hint:find("ignored: not a JSON object", 1, true))
  end)
end)

describe("view.every", function()
  it("is minutes when whole, else seconds, off at 0", function()
    eq("5m", view.every(300))
    eq("90s", view.every(90))
    eq("off", view.every(0))
  end)
end)

describe("view.procs", function()
  local fx = require "fixture_procs"
  local pm = require "session-mgr.ui.procs_model"
  local forest = fx.forest()
  local state = pm.reduce(pm.new { forest = forest, sort = { key = "pid", dir = "asc" } }, { type = "open_all" })
  local rows = view.procs_rows(pm.visible(state), { big_kb = 1 })

  it("a table row per process with the tree glyphs in the command", function()
    ok(#rows > 3)
    local nested
    for _, r in ipairs(rows) do
      if r.cells.command:find("└─", 1, true) or r.cells.command:find("├─", 1, true) then
        nested = r
      end
    end
    ok(nested, "a nested row")
  end)
  it("ids are the pids as strings, so a refresh keeps the cursor and marks", function()
    for _, r in ipairs(rows) do
      if r.cells.pid ~= "" then
        eq(r.cells.pid, r.id)
      end
    end
  end)
  it("sort values are numbers so `s` orders memory by size, not by text", function()
    for _, r in ipairs(rows) do
      eq("number", type(r.sort.tree))
      eq("number", type(r.sort.cpu))
    end
  end)
  it("memory at or above big_mb is a warn row; the orphans root is dim and has no pid", function()
    eq("warn", rows[1].hl)
    local small = view.procs_rows(pm.visible(state), { big_kb = math.huge })
    local orphans
    for _, r in ipairs(small) do
      if r.id == "orphans" then
        orphans = r
      end
    end
    ok(orphans, "orphans row")
    eq("dim", orphans.hl)
    eq("", orphans.cells.pid)
  end)
  it("columns say PSS or RSS", function()
    eq("PSS", view.procs_columns("pss")[4].title)
    eq("RSS", view.procs_columns("rss")[4].title)
  end)
end)

describe("view.is_tab", function()
  it("knows the four tabs", function()
    for _, id in ipairs { "sessions", "cleanup", "settings", "procs" } do
      eq(true, view.is_tab(id))
    end
    eq(false, view.is_tab "nope")
    eq(false, view.is_tab "")
  end)
end)
