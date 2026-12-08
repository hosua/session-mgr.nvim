local session = require "session-mgr.session"

local dirs = { ["/a"] = true, ["/b"] = true, ["/a/b"] = true, ["/a/b/c"] = true }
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

  it("ties go to the first argument", function()
    eq("/b", session.start_dir({ "/b", "/a" }, isdir))
  end)

  it("the directory closest to / wins", function()
    eq("/a", session.start_dir({ "/a/b", "/a" }, isdir))
    eq("/a", session.start_dir({ "/a/b", "/a/b/c", "/a" }, isdir))
  end)

  it("is nil when any argument is a file", function()
    eq(nil, session.start_dir({ "/a", "/file.txt" }, isdir))
  end)
end)
