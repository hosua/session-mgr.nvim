-- Frame snapshots: every tab of the window, drawn headless by the core's host, for no sessions,
-- one project, many sessions and a project whose folder is gone. A change to a snapshot is a
-- change to what the user sees: review it, then `UPDATE_SNAPSHOTS=1 make test`.
local frames = require "frames"

if not frames.binary() then
  print "frames_spec: opentui-nvim binary not found (build opentui.nvim, set OPENTUI_DIR), skipping"
  return
end

local SIZE = "100x26"
local SHOT = {
  { key = "1" },
  { frame = "sessions" },
  { key = "2" },
  { frame = "cleanup" },
  { key = "3" },
  { frame = "settings" },
  { key = "4" },
  { frame = "procs" },
}

local function check(name, shots)
  for tab, frame in pairs(shots) do
    local same, diff = frames.compare(("%s-%s"):format(name, tab), frame)
    ok(same, diff)
  end
end

describe("frames", function()
  for _, name in ipairs { "empty", "one", "many", "gone" } do
    it(name .. ": every tab matches its snapshot", function()
      local shots = frames.run(frames.parts(name), "sessions", SHOT, SIZE)
      check(name, shots)
    end)
  end

  it("a narrow window drops the preview pane and the legend keeps q close", function()
    local shots = frames.run(
      frames.parts "many",
      "sessions",
      { { frame = "narrow" }, { key = "2" }, { frame = "narrow-cleanup" } },
      "62x20"
    )
    ok(shots.narrow:find("q close", 1, true), shots.narrow)
    check("narrow", { sessions = shots.narrow, cleanup = shots["narrow-cleanup"] })
  end)

  it("a window too small says so instead of breaking", function()
    local shots = frames.run(frames.parts "many", "sessions", { { frame = "tiny" } }, "20x6")
    ok(shots.tiny:find("too small", 1, true), shots.tiny)
  end)

  it("the empty project says how to save, and the cursor skips the line", function()
    local shots =
      frames.run(frames.parts "empty", "sessions", { { keys = { "j", "j", "j" } }, { frame = "after-j" } }, SIZE)
    ok(shots["after-j"]:find("s saves one", 1, true), shots["after-j"])
  end)

  it("the Cleanup tab marks the never-loaded rows and says how many", function()
    local shots = frames.run(frames.parts "many", "cleanup", { { frame = "c" } }, SIZE)
    ok(shots.c:find("never used", 1, true) and shots.c:find("marked", 1, true), shots.c)
  end)
end)
