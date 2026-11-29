--- :SessionMgr cleanup (and `C` in the picker): delete sessions in bulk.
--- Glue only; the decisions live in `session-mgr.cleanup` and the layout in
--- `ui/cleanup_render`.
---
---   j/k  move        ␣  mark        a / A  mark all visible / unmark all
---   n  never used    o  older than  m  name     p  project     c  clear filters
---   t  this project <-> all projects
---   ⏎ / d  delete the marked rows (after a confirmation)      q / Esc  close
local cleanup = require "session-mgr.cleanup"
local config = require "session-mgr.config"
local float = require "popup.float"
local input = require "session-mgr.ui.input"
local render = require "session-mgr.ui.cleanup_render"
local state_mod = require "session-mgr.state"
local store = require "session-mgr.store"
local ui = require "session-mgr.ui.style"

local M = {}

--- The one open window. @type table|nil
local C

local function notify(msg, level)
  require("session-mgr.session").notify(msg, level)
end

local function rows_for(scope)
  local root = config.get().root
  if scope == "all" then
    return store.list_all(root)
  end
  local project = require("session-mgr.project").detect()
  return store.list(root, project)
end

local function project_of(row)
  return { key = row.key, root = row.root or "", label = row.label, is_git = row.is_git }
end

function M.close()
  local c = C
  if not c then
    return
  end
  C = nil
  pcall(vim.api.nvim_del_augroup_by_id, c.augroup)
  float.close(c.float)
end

local function redraw()
  local c = C
  if not c or not float.is_open(c.float) then
    return
  end
  local editor = ui.editor()
  local out = render.render(c.state, os.time(), {
    height = math.max(3, math.min(20, editor.height - 8)),
    top = c.top,
    min_width = 60,
  })
  c.top = out.top
  local width = math.min(out.width, math.max(20, editor.width - 4))
  local height = #out.lines
  float.configure(c.float, ui.centered(width, height), out.title, out.footer)
  ui.paint(c.float, out)
  pcall(vim.api.nvim_win_set_cursor, c.float.win, { out.cursor_row + 1, 0 })
  vim.api.nvim_win_call(c.float.win, function()
    vim.fn.winrestview { topline = 1, leftcol = 0 }
  end)
end
M.redraw = redraw

local function set(state)
  if C then
    C.state = state
    redraw()
  end
end

--- Run `fn` with a child float open: the window must not close on WinLeave.
local function with_child(fn)
  local c = C
  if not c then
    return
  end
  c.child = true
  fn(function()
    if C == c then
      c.child = false
      if float.is_open(c.float) then
        vim.api.nvim_set_current_win(c.float.win)
      end
      redraw()
    end
  end)
end

local function prompt(title, hint, on_value)
  with_child(function(done)
    input.open {
      rect = ui.centered(44, 1),
      title = " " .. title .. " ",
      footer = {
        { " ⏎", "SessionMgrFooterKey" },
        { " apply  ", "SessionMgrFooter" },
        { "esc", "SessionMgrFooterKey" },
        { " cancel ", "SessionMgrFooter" },
      },
      text = hint,
      on_cancel = done,
      on_submit = function(text)
        on_value(text)
        done()
      end,
    }
  end)
end

local function filter_never()
  local s = C.state
  set(cleanup.set_filters(s, { never = not s.filters.never }))
end

local function filter_older()
  prompt("Older than (2026-01-31, 30d, 2w, 6m)", "", function(text)
    if vim.trim(text) == "" then
      return set(cleanup.set_filters(C.state, { older_than = false }))
    end
    local ts, err = cleanup.parse_date(text, os.time())
    if not ts then
      return notify("Not applied: " .. err, vim.log.levels.ERROR)
    end
    set(cleanup.set_filters(C.state, { older_than = ts }))
  end)
end

local function filter_name()
  prompt("Name contains", C.state.filters.name or "", function(text)
    text = vim.trim(text)
    set(cleanup.set_filters(C.state, { name = text ~= "" and text or false }))
  end)
end

local function filter_project()
  local projects = cleanup.projects(C.state.all)
  if #projects == 0 then
    return notify("No sessions to filter", vim.log.levels.WARN)
  end
  with_child(function(done)
    local items = {}
    for _, p in ipairs(projects) do
      items[#items + 1] = {
        id = p.key,
        label = p.label,
        hint = ("%d session%s"):format(p.count, p.count == 1 and "" or "s"),
        mark = C.state.filters.project == p.key or nil,
      }
    end
    local menu
    menu = require("popup.list_menu").open {
      title = "Project",
      groups = { { title = "Projects", hide_count = true, items = items } },
      select_desc = "filter",
      border_legend = true,
      border = ui.border() or "rounded",
      on_select = function(item, close)
        close()
        set(cleanup.set_filters(C.state, { project = item.id }))
        done()
      end,
      on_dismiss = done,
    }
    return menu
  end)
end

local function toggle_scope()
  local scope = C.state.scope == "all" and "project" or "all"
  C.state.filters.project = nil
  set(cleanup.set_rows(C.state, rows_for(scope), scope))
end

local function refresh_rows()
  set(cleanup.set_rows(C.state, rows_for(C.state.scope)))
end

--- Delete `rows`; returns how many went and the error lines for the rest.
local function remove_rows(rows)
  local sm = require "session-mgr"
  local n, errs = 0, {}
  for _, r in ipairs(rows) do
    local ok, err = sm.delete_in(project_of(r), r.name)
    if ok then
      n = n + 1
    else
      errs[#errs + 1] = ("%s/%s: %s"):format(r.label, r.name, tostring(err))
    end
  end
  return n, errs
end
M._remove_rows = remove_rows

local function confirm_lines(rows)
  local lines = {}
  for i, r in ipairs(rows) do
    if i > 8 then
      lines[#lines + 1] = { { ("  … and %d more"):format(#rows - 8), "SessionMgrDim" } }
      break
    end
    lines[#lines + 1] = { { "  • " }, { r.name, "SessionMgrDanger" }, { "  in " .. r.label, "SessionMgrDim" } }
  end
  return lines
end

local function delete_marked()
  local marked = cleanup.marked(C.state)
  if #marked == 0 then
    return notify("Nothing is marked. Press ␣ to mark a session.", vim.log.levels.WARN)
  end
  local deletable, active_row = cleanup.split_active(marked, state_mod.active())
  with_child(function(done)
    local function finish(n, errs, skipped)
      local msg = ("Deleted %d session%s"):format(n, n == 1 and "" or "s")
      if skipped then
        msg = msg .. ("\nKept %s: it is loaded in this nvim"):format(skipped.name)
      end
      if #errs > 0 then
        msg = msg .. "\nFailed:\n" .. table.concat(errs, "\n")
      end
      notify(msg, #errs > 0 and vim.log.levels.ERROR or nil)
      done()
      if C then
        refresh_rows()
      end
    end
    local function ask_active(n, errs)
      ui.confirm {
        title = ("Delete the loaded session %s?"):format(active_row.name),
        danger = true,
        lines = confirm_lines { active_row },
        choices = { { key = "d", label = "delete it", value = true, danger = true } },
        on_choice = function(yes)
          if yes then
            local n2, e2 = remove_rows { active_row }
            return finish(n + n2, vim.list_extend(errs, e2))
          end
          finish(n, errs, active_row)
        end,
      }
    end
    if #deletable == 0 then
      return ask_active(0, {})
    end
    ui.confirm {
      title = ("Delete %d session%s?"):format(#deletable, #deletable == 1 and "" or "s"),
      danger = true,
      lines = confirm_lines(deletable),
      choices = { { key = "d", label = "delete them", value = true, danger = true } },
      on_choice = function(yes)
        if not yes then
          return done()
        end
        local n, errs = remove_rows(deletable)
        if active_row then
          return ask_active(n, errs)
        end
        finish(n, errs)
      end,
    }
  end)
end

local function set_keymaps(buf)
  local function map(lhs, fn)
    for _, l in ipairs(type(lhs) == "table" and lhs or { lhs }) do
      vim.keymap.set("n", l, fn, { buffer = buf, nowait = true, silent = true })
    end
  end
  local function act(fn, ...)
    local args = { ... }
    return function()
      if C then
        set(fn(C.state, unpack(args)))
      end
    end
  end
  map({ "j", "<Down>", "<C-n>" }, act(cleanup.move, 1))
  map({ "k", "<Up>", "<C-p>" }, act(cleanup.move, -1))
  map("<Space>", act(cleanup.toggle_mark))
  map("a", act(cleanup.mark_visible))
  map("A", act(cleanup.unmark_all))
  map("c", act(cleanup.clear_filters))
  map("n", filter_never)
  map("o", filter_older)
  map("m", filter_name)
  map("p", filter_project)
  map("t", toggle_scope)
  map({ "<CR>", "d" }, delete_marked)
  map({ "q", "<Esc>" }, M.close)
end

--- @param scope "all"|"project"|nil default "all"
function M.open(scope)
  M.close()
  require("session-mgr").ensure_migrated()
  scope = scope == "project" and "project" or "all"
  local f = ui.open { rect = ui.centered(60, 5), title = "", footer = "" }
  C = {
    float = f,
    state = cleanup.new(rows_for(scope), scope),
    augroup = vim.api.nvim_create_augroup("session-mgr-cleanup", { clear = true }),
  }
  local c = C
  set_keymaps(f.buf)
  vim.api.nvim_create_autocmd("VimResized", { group = c.augroup, callback = redraw })
  vim.api.nvim_create_autocmd("WinLeave", {
    group = c.augroup,
    buffer = f.buf,
    callback = function()
      if C == c and not c.child then
        vim.schedule(M.close)
      end
    end,
  })
  redraw()
  return c
end

--- For tests. @return table|nil
function M.current()
  return C
end

return M
