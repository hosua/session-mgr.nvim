--- Clean-up view model. Pure: no windows, no disk, no clock (`now` is always
--- passed in), so filters, dates and marks are plain table tests.
---
--- A *filter set* is { never = bool, gone = bool, older_than = ts|nil,
--- name = string|nil, project = key|nil }. Every active filter must match
--- (AND). `gone` keeps rows whose project folder no longer exists (the glue
--- sets `row.gone`). A row's identity is `key .. "/" .. name`.
local M = {}

local DAY = 86400

--- Seconds in one relative-date unit. A month is 30 days, a year 365.
local UNITS = { d = DAY, w = 7 * DAY, m = 30 * DAY, y = 365 * DAY }

--- `YYYY-MM-DD` (local midnight) or relative `30d`, `2w`, `6m`, `1y` meaning
--- "that long before now".
--- @param text string
--- @param now integer
--- @return integer|nil ts, string|nil err
function M.parse_date(text, now)
  text = vim.trim(text or "")
  if text == "" then
    return nil, "empty date"
  end
  local n, unit = text:match "^(%d+)([dDwWmMyY])$"
  if n then
    return now - tonumber(n) * UNITS[unit:lower()]
  end
  local y, mo, d = text:match "^(%d%d%d%d)-(%d%d)-(%d%d)$"
  if y then
    y, mo, d = tonumber(y), tonumber(mo), tonumber(d)
    local ts = os.time { year = y, month = mo, day = d, hour = 0 }
    -- os.time normalises 2026-02-31 to March: reject that.
    local back = os.date("*t", ts)
    if ts and back.year == y and back.month == mo and back.day == d then
      return ts
    end
    return nil, ("%q is not a real date"):format(text)
  end
  return nil, ("%q: use YYYY-MM-DD or a relative age like 30d, 2w, 6m"):format(text)
end

--- @param row table SessionMgrRow
--- @return string
function M.id(row)
  return row.key .. "/" .. row.name
end

--- Last activity: when it was last loaded, else last saved.
--- @return integer
function M.activity(row)
  return row.last_used or row.updated or row.created or 0
end

--- @return boolean
function M.never_used(row)
  return row.last_used == nil
end

--- @param row table
--- @param f table filter set
--- @return boolean
function M.matches(row, f)
  if f.never and not M.never_used(row) then
    return false
  end
  if f.gone and not row.gone then
    return false
  end
  if f.older_than and not (M.activity(row) < f.older_than) then
    return false
  end
  if f.name and f.name ~= "" and not row.name:lower():find(f.name:lower(), 1, true) then
    return false
  end
  if f.project and row.key ~= f.project then
    return false
  end
  return true
end

--- @return table[] rows matching, input order kept
function M.filter(rows, f)
  return vim.tbl_filter(function(r)
    return M.matches(r, f)
  end, rows)
end

--- @return boolean true when no filter is active
function M.is_empty(f)
  return not f.never and not f.gone and not f.older_than and (f.name == nil or f.name == "") and not f.project
end

--- Distinct projects of `rows`, A-Z by label.
--- @return { key: string, label: string, count: integer }[]
function M.projects(rows)
  local by, out = {}, {}
  for _, r in ipairs(rows) do
    local p = by[r.key]
    if not p then
      p = { key = r.key, label = r.label, count = 0 }
      by[r.key] = p
      out[#out + 1] = p
    end
    p.count = p.count + 1
  end
  table.sort(out, function(a, b)
    return a.label:lower() < b.label:lower()
  end)
  return out
end

--- Short text for the header line, e.g. "never used · older than 2026-01-01".
--- @param f table
--- @param fmt_date fun(ts: integer): string
--- @param label_of fun(key: string): string
function M.describe(f, fmt_date, label_of)
  local parts = {}
  if f.never then
    parts[#parts + 1] = "never used"
  end
  if f.gone then
    parts[#parts + 1] = "folder gone"
  end
  if f.older_than then
    parts[#parts + 1] = "older than " .. fmt_date(f.older_than)
  end
  if f.name and f.name ~= "" then
    parts[#parts + 1] = ("name ~ %q"):format(f.name)
  end
  if f.project then
    parts[#parts + 1] = "project " .. label_of(f.project)
  end
  return #parts > 0 and table.concat(parts, " · ") or "all sessions"
end

-- State ----------------------------------------------------------------------

--- @class SessionMgrCleanupState
--- @field scope "all"|"project"
--- @field all table[] every row in the current scope
--- @field filters table filter set
--- @field marks table<string, true> by M.id
--- @field cursor integer index into visible rows

--- Opens with the "never used" filter on and its rows marked.
--- @param rows table[]
--- @param scope "all"|"project"
--- @return SessionMgrCleanupState
function M.new(rows, scope)
  local s = { scope = scope, all = rows, filters = { never = true }, marks = {}, cursor = 1 }
  return M.mark_visible(s)
end

--- @return table[]
function M.visible(s)
  local rows = M.filter(s.all, s.filters)
  -- Directory order is not stable: sort so the cursor and tests are repeatable.
  table.sort(rows, function(x, y)
    if x.label ~= y.label then
      return x.label:lower() < y.label:lower()
    end
    if x.name ~= y.name then
      return x.name:lower() < y.name:lower()
    end
    return x.key < y.key
  end)
  return rows
end

--- @return table|nil row under the cursor
function M.current(s)
  return M.visible(s)[s.cursor]
end

local function clamp(s)
  local n = #M.visible(s)
  s.cursor = math.max(1, math.min(s.cursor, n))
  return s
end

--- @return SessionMgrCleanupState new state
function M.move(s, delta)
  s = vim.deepcopy(s)
  s.cursor = s.cursor + delta
  return clamp(s)
end

function M.toggle_mark(s)
  s = vim.deepcopy(s)
  local row = M.current(s)
  if row then
    local id = M.id(row)
    s.marks[id] = (not s.marks[id]) or nil
  end
  return s
end

--- Marks every visible row.
function M.mark_visible(s)
  s = vim.deepcopy(s)
  for _, r in ipairs(M.visible(s)) do
    s.marks[M.id(r)] = true
  end
  return s
end

function M.unmark_all(s)
  s = vim.deepcopy(s)
  s.marks = {}
  return s
end

--- Change the filters. The marks become exactly the rows the new filters
--- show, so a mark is never left on a row the user cannot see.
--- @param patch table fields to set (use `false` to clear a field)
function M.set_filters(s, patch)
  s = vim.deepcopy(s)
  for k, v in pairs(patch) do
    s.filters[k] = v or nil
  end
  s.marks = {}
  s.cursor = 1
  return M.mark_visible(s)
end

--- Shows every session, nothing marked.
function M.clear_filters(s)
  s = vim.deepcopy(s)
  s.filters, s.marks, s.cursor = {}, {}, 1
  return s
end

--- Swap the row set (scope change or after a delete). Filters stay; marks
--- survive only for rows that are still visible.
function M.set_rows(s, rows, scope)
  s = vim.deepcopy(s)
  s.all, s.scope = rows, scope or s.scope
  local keep = {}
  for _, r in ipairs(M.visible(s)) do
    local id = M.id(r)
    if s.marks[id] then
      keep[id] = true
    end
  end
  s.marks = keep
  return clamp(s)
end

--- Marked rows that are visible, in list order.
--- @return table[]
function M.marked(s)
  return vim.tbl_filter(function(r)
    return s.marks[M.id(r)]
  end, M.visible(s))
end

--- Split the marked rows into those that may go and the one that is loaded
--- in this nvim, which needs its own confirmation.
--- @param active { key: string, name: string }|nil
--- @return table[] deletable, table|nil active_row
function M.split_active(rows, active)
  local out, act = {}, nil
  for _, r in ipairs(rows) do
    if active and r.key == active.key and r.name == active.name then
      act = r
    else
      out[#out + 1] = r
    end
  end
  return out, act
end

return M
