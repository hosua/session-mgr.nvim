local save = require "session-mgr.ui.save"
local window = require "session-mgr.ui.window"

describe("save.check", function()
  it("is silent for a good name and says why for a bad one", function()
    eq(nil, save.check "work")
    eq(nil, save.check "my work.vim")
    ok(save.check("a/b"):find("/", 1, true))
    ok(save.check("a\\b"):find("\\", 1, true))
    ok(save.check(".hidden"):find("dot", 1, true))
    ok(save.check(""):find("empty", 1, true))
    ok(save.check(("x"):rep(101)):find("longer than", 1, true))
    ok(save.check("a\nb"):find("control", 1, true))
  end)
end)

describe("save.candidates", function()
  local rows = { { name = "zed" }, { name = "default" }, { name = "Cool" }, { name = "cooli" } }
  it("lists the default first, then A-Z", function()
    eq({ "default", "Cool", "cooli", "zed" }, save.candidates(rows, "default", ""))
  end)
  it("narrows to names that contain what was typed, ignoring case", function()
    eq({ "Cool", "cooli" }, save.candidates(rows, "default", "COO"))
    eq({}, save.candidates(rows, "default", "nope"))
  end)
end)

describe("window.parse_interval", function()
  it("takes seconds, s, m", function()
    eq(300, window.parse_interval "300")
    eq(90, window.parse_interval "90s")
    eq(300, window.parse_interval "5m")
    eq(0, window.parse_interval "0")
    eq(120, window.parse_interval " 2 M ")
  end)
  it("refuses what config would refuse, with the reason", function()
    for _, bad in ipairs { "", "soon", "-5", "3", "5h", "100000" } do
      local n, err = window.parse_interval(bad)
      eq(nil, n, bad)
      ok(type(err) == "string" and err ~= "", bad)
    end
  end)
end)

describe("window.confirm_lines", function()
  it("names each session and its project, capping at eight", function()
    local rows = {}
    for i = 1, 10 do
      rows[i] = { name = "s" .. i, label = "repo" }
    end
    local lines = window.confirm_lines(rows, false)
    eq(9, #lines)
    eq("• s1  in repo", lines[1])
    eq("… and 2 more", lines[9])
  end)
  it("names every session when the core scrolls a tall confirm", function()
    local rows = {}
    for i = 1, 12 do
      rows[i] = { name = "s" .. i, label = "repo" }
    end
    local lines = window.confirm_lines(rows, true)
    eq(12, #lines)
    eq("• s12  in repo", lines[12])
  end)
end)
