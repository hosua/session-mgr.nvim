local prompt = require "session-mgr.prompt"
local project = require "session-mgr.project"

local rig = require "ui_rig"

--- The lines are plain text now: the core draws them.
local function text(lines)
  return lines
end

describe("autoload question", function()
  local now = 1800000000
  it("states the project, why, the session and when it was saved", function()
    local p = project.from_root("/home/me/dev/foo", true)
    local lines =
      text(prompt.autoload_lines { project = p, name = "autosave", saved = now - 300, now = now, home = "/home/me" })
    eq("Project ~/dev/foo", lines[1])
    eq("Why     git root", lines[2])
    eq("Session autosave.vim", lines[3])
    ok(lines[4]:find("5m ago", 1, true) and lines[4]:find("(", 1, true), lines[4])
  end)
  it("names the marker, the home fallback and the approved directory", function()
    local function why(p)
      return text(prompt.autoload_lines { project = p, name = "autosave", now = now, home = "/home/me" })[2]
    end
    eq("Why     marker .hg", why(project.from_root("/home/me/x", false, "marker", ".hg")))
    eq("Why     home fallback", why(project.from_root("/home/me", false, "home")))
    eq("Why     approved directory", why(project.from_root("/", false, "approved")))
  end)
  it("shows the full date for an old save and copes with an unknown one", function()
    local p = project.from_root("/home/me", false, "home")
    local old = text(prompt.autoload_lines { project = p, name = "autosave", saved = now - 3 * 86400, now = now })[4]
    ok(old:find "%d%d%d%d%-%d%d%-%d%d %d%d:%d%d", old)
    ok(text(prompt.autoload_lines { project = p, name = "autosave", now = now })[4]:find "unknown")
  end)
end)

describe("approval question", function()
  it("warns that the session lives under this user's data dir", function()
    local p = project.from_root("/", false, "pending")
    local body = table.concat(
      text(
        prompt.approve_lines { project = p, sessions_root = "/home/me/.local/share/nvim/sessions", home = "/home/me" }
      ),
      "\n"
    )
    ok(body:find("/ is a parent of your home", 1, true), body)
    ok(body:find("THIS user's data dir", 1, true), body)
    ok(body:find("~/.local/share/nvim/sessions", 1, true), body)
    ok(body:find("root and sudo", 1, true), body)
  end)
end)

describe("approval question reasons", function()
  local function body(reason, owner)
    local p = project.from_root("/etc/gitea", false, "pending", nil, reason)
    return table.concat(
      text(prompt.approve_lines {
        project = p,
        sessions_root = "/home/me/.local/share/nvim/sessions",
        home = "/home/me",
        owner = owner,
      }),
      "\n"
    )
  end

  it("says why, with the owner and group", function()
    local owner = { user = "root", group = "gitea" }
    ok(body("no_write", owner):find("You have no write access to /etc/gitea (owner root, group gitea).", 1, true))
    ok(body("no_read", owner):find("You have no read access to /etc/gitea (owner root, group gitea).", 1, true))
    ok(body("no_access", owner):find("You have no read or write access to /etc/gitea", 1, true))
    ok(body("no_write"):find("You have no write access to /etc/gitea.", 1, true))
  end)

  it("keeps the sudo warning for every reason", function()
    for _, r in ipairs { "home_parent", "no_read", "no_write", "no_access" } do
      local b = body(r)
      ok(b:find("root and sudo", 1, true), r)
      ok(b:find("THIS user's data dir", 1, true), r)
    end
  end)
end)

describe("autoload question layout", function()
  it("ends with a blank line and the remember hint", function()
    local p = project.from_root("/home/me/dev/foo", true)
    local lines = prompt.autoload_lines { project = p, name = "autosave", now = 1800000000, home = "/home/me" }
    eq(6, #lines)
    eq("", lines[5])
    eq(prompt.AUTOLOAD_HINT, lines[6])
    eq("Shift+Y or Shift+N picks and never asks again (:SessionMgr settings to change).", lines[6])
  end)
end)

describe("prompt keys over the fake host", function()
  if rig.skip then
    return
  end
  require("session-mgr.config").resolve()
  local function ask(answer)
    local rec = rig.rig()
    local got
    prompt.ask_autoload({
      project = project.from_root("/home/me", false, "home"),
      name = "autosave",
      now = os.time(),
    }, function(yes, remember)
      got = { yes, remember }
    end)
    local id = rig.hello(rec)
    local spec = rig.mounted(rec)
    if answer == "cancel" then
      rec.peer(id, "closing", { reason = "quit" })
    else
      rec.peer(id, "event", { action = "choice", value = answer })
    end
    -- the answer comes after the window has gone
    eq(nil, got, "not before the window is gone")
    rec.exit(0)
    vim.wait(500, function()
      return got ~= nil
    end)
    rec.done()
    return got, spec
  end

  it("names Y and N once: no (Shift+Y) in the labels when the core shows the key as written", function()
    local _, spec = ask "n"
    local shown = require("opentui.ui").features.confirm_key_case
    for _, c in ipairs(spec.choices) do
      eq(not shown, c.label:find("(Shift+", 1, true) ~= nil, c.key)
    end
  end)

  it("offers y, n, Y and N, starts on Start empty and shows the facts", function()
    local _, spec = ask "n"
    eq(
      { "y", "n", "Y", "N" },
      vim.tbl_map(function(c)
        return c.key
      end, spec.choices)
    )
    eq(
      "n",
      vim.tbl_filter(function(c)
        return c.default
      end, spec.choices)[1].key
    )
    ok(spec.lines[1]:find("Project", 1, true))
  end)
  it("y and n answer for this start only", function()
    eq({ true, false }, (ask "y"))
    eq({ false, false }, (ask "n"))
  end)
  it("Y and N answer and remember", function()
    eq({ true, true }, (ask "Y"))
    eq({ false, true }, (ask "N"))
  end)
  it("cancelling answers no and does not remember", function()
    eq({ false, false }, (ask "cancel"))
  end)
end)

describe("approval question over the fake host", function()
  if rig.skip then
    return
  end
  it("y answers yes; n and cancelling answer no", function()
    require("session-mgr.config").resolve()
    local function ask(answer)
      local rec = rig.rig()
      local got
      prompt.ask_approve({ project = project.from_root("/", false, "pending"), sessions_root = "/tmp/x" }, function(yes)
        got = yes
      end)
      local id = rig.hello(rec)
      eq(
        "n",
        vim.tbl_filter(function(c)
          return c.default
        end, rig.mounted(rec).choices)[1].key
      )
      if answer == "cancel" then
        rec.peer(id, "closing", { reason = "quit" })
      else
        rec.peer(id, "event", { action = "choice", value = answer })
      end
      rec.exit(0)
      vim.wait(500, function()
        return got ~= nil
      end)
      rec.done()
      return got
    end
    eq(true, ask "y")
    eq(false, ask "n")
    eq(false, ask "cancel")
  end)
end)
