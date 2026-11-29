local session = require "session-mgr.session"

local dirs = { ["/a"] = true, ["/b"] = true }
local function isdir(p)
  return dirs[p] == true
end

describe("start_dir", function()
  it("is nil with no arguments", function()
    eq(nil, session.start_dir({}, isdir))
  end)

  it("picks the directory argument", function()
    eq("/a", session.start_dir({ "/a" }, isdir))
  end)

  it("picks the first of several directories", function()
    eq("/b", session.start_dir({ "/b", "/a" }, isdir))
  end)

  it("is nil when any argument is a file", function()
    eq(nil, session.start_dir({ "/a", "/file.txt" }, isdir))
  end)
end)
