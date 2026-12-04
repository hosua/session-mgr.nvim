--- The OpenTUI core's fake host, shaped for session-mgr's window specs: open a window, answer
--- as the TUI would (select, action, tab, choice, submit) and read back what Lua sent.
local fake = require "fake_host"
local schema_lib = require "schema"

local M = {}

M.skip = vim.g.session_mgr_opentui == false

function M.schema()
  local core = vim.g.session_mgr_opentui
  return schema_lib.load(core)
end

--- Start a rig and a quiet vim.notify; `rec.messages` collects what session-mgr said.
local current
function M.rig()
  -- A spec that failed halfway left its rig installed: restore it first.
  if current then
    pcall(current.done)
  end
  local rec = fake.rig()
  current = rec
  local done = rec.done
  rec.done = function()
    current = nil
    done()
  end
  rec.helloed = {}
  rec.messages = {}
  vim.notify = function(msg, level)
    -- the core's own notices land in rec.notices; session-mgr's go here too
    rec.messages[#rec.messages + 1] = { msg = msg, level = level }
  end
  return rec
end

--- The session id of the newest launched window.
function M.sid(rec)
  return rec.opts.env.OPENTUI_NVIM_SESSION
end

--- Complete the handshake of the newest window.
function M.hello(rec, kind)
  local id = M.sid(rec)
  if rec.helloed[id] then
    return id
  end
  rec.helloed[id] = true
  rec.peer(id, "hello", { protocol = 1, binary_version = "0.1.0", kind = kind or "host", chan = 5 })
  rec.peer(id, "event", { action = "ready" })
  return id
end

--- The mount spec of the newest window.
function M.mounted(rec)
  return rec.last("mount").payload.spec
end

--- The patch ops sent so far, in order.
function M.ops(rec)
  local out = {}
  for _, s in ipairs(rec.sent) do
    if s.env.name == "patch" then
      vim.list_extend(out, s.env.payload.ops)
    end
  end
  return out
end

--- The value of the last op on `path`.
function M.op(rec, path)
  local found
  for _, o in ipairs(M.ops(rec)) do
    if o.path == path then
      found = o
    end
  end
  return found and found.value
end

--- Every message so far validates against the core's protocol schema.
function M.valid(rec)
  local schema = M.schema()
  for _, s in ipairs(rec.sent) do
    eq({}, schema_lib.validate_message(schema, s.env), s.env.name)
  end
end

--- An event of the TUI of the newest window.
function M.event(rec, id, p)
  p.marked = p.marked or {}
  p.query = p.query or ""
  return rec.peer(id, "event", p)
end

--- Answer a dialog the plugin opened (the newest window): handshake, then the choice key.
function M.answer(rec, key)
  local id = M.hello(rec)
  return rec.peer(id, "event", { action = "choice", value = key }), id
end

--- Submit text in an input dialog (the newest window).
function M.submit(rec, text)
  local id = M.hello(rec)
  return rec.peer(id, "event", { action = "submit", value = text }), id
end

return M
