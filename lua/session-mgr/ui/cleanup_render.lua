--- Pure render of the clean-up window: state in, lines + spans + footer out.
--- No windows, so the layout is a plain table test.
local cleanup = require "session-mgr.cleanup"
local timefmt = require "session-mgr.timefmt"

local M = {}

local dw = vim.fn.strdisplaywidth

M.TITLE = "Clean up sessions"
--- Header line + blank line above the list.
M.CHROME = 2

--- Key legend as { text, hl } chunks (the shape a float `footer` takes).
--- @param scope "all"|"project"
function M.footer(scope)
  local hints = {
    { "j/k", "move" },
    { "␣", "mark" },
    { "a/A", "all/none" },
    { "n", "never used" },
    { "o", "older" },
    { "m", "name" },
    { "p", "project" },
    { "c", "clear" },
    { "t", scope == "all" and "this project" or "all projects" },
    { "⏎/d", "delete" },
    { "q/Esc", "close" },
  }
  local chunks = { { " ", "SessionMgrFooter" } }
  for _, h in ipairs(hints) do
    chunks[#chunks + 1] = { h[1], "SessionMgrFooterKey" }
    chunks[#chunks + 1] = { " " .. h[2] .. "  ", "SessionMgrFooter" }
  end
  return chunks
end

local function pad(s, w)
  return s .. string.rep(" ", math.max(0, w - dw(s)))
end

--- @param s SessionMgrCleanupState
--- @param now integer
--- @param opts { height: integer, top: integer|nil, min_width: integer|nil }
--- @return table out lines, spans, line_hl, width, footer, title, cursor_row (0-based), top, shown, marked
function M.render(s, now, opts)
  local rows = cleanup.visible(s)
  local marked = #cleanup.marked(s)
  local label_of = function(key)
    for _, r in ipairs(s.all) do
      if r.key == key then
        return r.label
      end
    end
    return key
  end
  local desc = cleanup.describe(s.filters, timefmt.date, label_of)
  local header = (" %s · %s · %d shown · %d marked"):format(
    s.scope == "all" and "all projects" or "this project",
    desc,
    #rows,
    marked
  )

  -- Column widths from the rows that exist, not only the visible slice.
  local wl, wn, wt = 7, 4, 9
  local times = {}
  for i, r in ipairs(rows) do
    times[i] = r.last_used and timefmt.datetime(r.last_used) or "never"
    wl, wn, wt = math.max(wl, dw(r.label)), math.max(wn, dw(r.name)), math.max(wt, dw(times[i]))
  end

  local footer = M.footer(s.scope)
  local footer_w = 2
  for _, c in ipairs(footer) do
    footer_w = footer_w + dw(c[1])
  end

  local height = math.max(1, opts.height)
  local top = opts.top or 1
  if s.cursor < top then
    top = s.cursor
  elseif s.cursor > top + height - 1 then
    top = s.cursor - height + 1
  end
  top = math.max(1, math.min(top, math.max(1, #rows - height + 1)))

  local lines = { header, "" }
  local spans = { { row = 0, col_start = 0, col_end = -1, hl = "SessionMgrDim" } }
  local line_hl = {}
  local last = math.min(#rows, top + height - 1)
  local cursor_row
  for i = top, last do
    local r = rows[i]
    local on = s.marks[cleanup.id(r)]
    local line = ("  • %s %s  %s  %s  %3d uses"):format(
      on and "[x]" or "[ ]",
      pad(r.label, wl),
      pad(r.name, wn),
      pad(times[i], wt),
      r.uses or 0
    )
    lines[#lines + 1] = line
    local row = #lines - 1
    spans[#spans + 1] = {
      row = row,
      col_start = 0,
      col_end = -1,
      hl = on and "SessionMgrDanger" or "SessionMgrName",
    }
    if i == s.cursor then
      line_hl[row] = "SessionMgrCursorLine"
      cursor_row = row
    end
  end
  if #rows == 0 then
    lines[#lines + 1] = "  • nothing matches these filters"
    spans[#spans + 1] = { row = #lines - 1, col_start = 0, col_end = -1, hl = "SessionMgrDim" }
  end

  local width = math.max(footer_w, opts.min_width or 0, dw(header) + 2)
  for _, l in ipairs(lines) do
    width = math.max(width, dw(l) + 2)
  end
  return {
    lines = lines,
    spans = spans,
    line_hl = line_hl,
    width = width,
    footer = footer,
    title = M.TITLE,
    cursor_row = cursor_row or M.CHROME,
    top = top,
    shown = #rows,
    marked = marked,
  }
end

return M
