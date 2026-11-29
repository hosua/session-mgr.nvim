local cleanup = require "session-mgr.cleanup"
local render = require "session-mgr.ui.cleanup_render"

local NOW = os.time { year = 2026, month = 9, day = 19, hour = 12 }
local DAY = 86400

local function row(key, name, last_used, updated)
  return { key = key, name = name, label = key, last_used = last_used, updated = updated or NOW - 400 * DAY, uses = 1 }
end

local function names(rows)
  return vim.tbl_map(function(r)
    return r.name
  end, rows)
end

describe("cleanup.parse_date", function()
  it("accepts YYYY-MM-DD as local midnight", function()
    eq(os.time { year = 2026, month = 1, day = 31, hour = 0 }, cleanup.parse_date("2026-01-31", NOW))
  end)
  for text, secs in pairs {
    ["30d"] = 30 * DAY,
    ["2w"] = 14 * DAY,
    ["6m"] = 180 * DAY,
    ["1y"] = 365 * DAY,
    ["3D"] = 3 * DAY,
  } do
    it(text .. " is relative to now", function()
      eq(NOW - secs, cleanup.parse_date(text, NOW))
    end)
  end
  it("rejects nonsense with a reason", function()
    for _, bad in ipairs { "", "soon", "2026-13-01", "2026-02-31", "30", "d30" } do
      local ts, err = cleanup.parse_date(bad, NOW)
      eq(nil, ts, bad)
      ok(type(err) == "string" and err ~= "", bad)
    end
  end)
end)

describe("cleanup.matches", function()
  local rows = {
    row("a", "scratch", nil),
    row("a", "Work-Notes", NOW - 5 * DAY),
    row("b", "old", NOW - 200 * DAY),
    row("b", "scratch2", nil),
  }
  it("never used: no last_used", function()
    eq({ "scratch", "scratch2" }, names(cleanup.filter(rows, { never = true })))
  end)
  it("older than uses last_used, falling back to updated", function()
    local f = { older_than = NOW - 30 * DAY }
    -- never-used rows have updated 400d ago, so they count as old too
    eq({ "scratch", "old", "scratch2" }, names(cleanup.filter(rows, f)))
  end)
  it("name is a case-insensitive substring", function()
    eq({ "Work-Notes" }, names(cleanup.filter(rows, { name = "WORK" })))
    eq({ "scratch", "scratch2" }, names(cleanup.filter(rows, { name = "scr" })))
  end)
  it("project matches by key", function()
    eq({ "old", "scratch2" }, names(cleanup.filter(rows, { project = "b" })))
  end)
  it("filters combine with AND", function()
    eq({ "scratch2" }, names(cleanup.filter(rows, { never = true, project = "b" })))
    eq({ "scratch2" }, names(cleanup.filter(rows, { never = true, project = "b", name = "2", older_than = NOW })))
    eq({}, names(cleanup.filter(rows, { never = true, name = "old" })))
  end)
  it("no filter shows everything", function()
    eq(4, #cleanup.filter(rows, {}))
    ok(cleanup.is_empty {})
    ok(not cleanup.is_empty { never = true })
  end)
end)

describe("cleanup state", function()
  local rows = { row("a", "x", nil), row("a", "y", NOW), row("b", "z", nil) }
  it("opens on never-used with those rows marked", function()
    local s = cleanup.new(rows, "all")
    eq({ "x", "z" }, names(cleanup.visible(s)))
    eq({ "x", "z" }, names(cleanup.marked(s)))
  end)
  it("toggle, unmark all, mark all visible", function()
    local s = cleanup.new(rows, "all")
    s = cleanup.toggle_mark(s)
    eq({ "z" }, names(cleanup.marked(s)))
    s = cleanup.unmark_all(s)
    eq({}, names(cleanup.marked(s)))
    eq({ "x", "z" }, names(cleanup.marked(cleanup.mark_visible(s))))
  end)
  it("changing filters re-marks exactly what is shown", function()
    local s = cleanup.set_filters(cleanup.new(rows, "all"), { never = false, name = "y" })
    eq({ "y" }, names(cleanup.marked(s)))
  end)
  it("clear shows all with nothing marked; hidden marks never delete", function()
    local s = cleanup.clear_filters(cleanup.new(rows, "all"))
    eq(3, #cleanup.visible(s))
    eq({}, names(cleanup.marked(s)))
    s = cleanup.mark_visible(s)
    s = cleanup.set_filters(s, { project = "b" })
    eq({ "z" }, names(cleanup.marked(s)))
  end)
  it("move clamps to the list", function()
    local s = cleanup.move(cleanup.new(rows, "all"), 10)
    eq(2, s.cursor)
    eq(1, cleanup.move(s, -10).cursor)
  end)
  it("set_rows drops marks of rows that vanished", function()
    local s = cleanup.set_rows(cleanup.new(rows, "all"), { rows[1] })
    eq({ "x" }, names(cleanup.marked(s)))
  end)
  it("split_active holds back the loaded session", function()
    local deletable, act = cleanup.split_active(rows, { key = "a", name = "y" })
    eq({ "x", "z" }, names(deletable))
    eq("y", act.name)
  end)
  it("lists distinct projects A-Z", function()
    local ps = cleanup.projects { row("b", "1"), row("a", "2"), row("b", "3") }
    eq(
      { "a", "b" },
      vim.tbl_map(function(p)
        return p.key
      end, ps)
    )
    eq(2, ps[2].count)
  end)
end)

describe("cleanup order", function()
  it("sorts by label, then name, whatever the input order", function()
    local all = { row("b", "z"), row("a", "m"), row("b", "a"), row("a", "B") }
    local s = cleanup.clear_filters(cleanup.new(all, "all"))
    eq({ "B", "m", "a", "z" }, names(cleanup.visible(s)))
    s.all = { all[4], all[3], all[2], all[1] }
    eq({ "B", "m", "a", "z" }, names(cleanup.visible(s)))
  end)
end)

describe("cleanup render", function()
  local rows = { row("a", "x", nil), row("b", "y", NOW - DAY) }
  it("shows never for unused rows, a header, and marks", function()
    local out = render.render(cleanup.new(rows, "all"), NOW, { height = 10 })
    ok(out.lines[1]:find "never used" and out.lines[1]:find "1 marked", out.lines[1])
    ok(out.lines[3]:find "%[x%]" and out.lines[3]:find "never", out.lines[3])
    eq(1, out.marked)
  end)
  it("is never narrower than its legend", function()
    local out = render.render(cleanup.new(rows, "all"), NOW, { height = 10 })
    local w = 2
    for _, c in ipairs(out.footer) do
      w = w + vim.fn.strdisplaywidth(c[1])
    end
    ok(out.width >= w)
  end)
  it("legend uses icons, not <CR>", function()
    local text = ""
    for _, c in ipairs(render.footer "all") do
      text = text .. c[1]
    end
    ok(text:find "⏎" and text:find "␣" and not text:find "<", text)
  end)
  it("says so when nothing matches", function()
    local out = render.render(cleanup.set_filters(cleanup.new(rows, "all"), { name = "zzz" }), NOW, { height = 10 })
    ok(out.lines[3]:find "nothing matches")
  end)
  it("scrolls to keep the cursor in view", function()
    local many = {}
    for i = 1, 30 do
      many[i] = row("a", ("s%02d"):format(i), nil)
    end
    local s = cleanup.new(many, "all")
    s.cursor = 25
    local out = render.render(s, NOW, { height = 5 })
    eq(21, out.top)
    eq(5 + render.CHROME, #out.lines)
  end)
end)
