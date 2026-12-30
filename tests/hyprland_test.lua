-- lua tests/hyprland_test.lua, from the plugin's folder
-- The half of grid.lua that talks to Hyprland, with a small stand-in for it.
local failed, passed = 0, 0
local function is(what, got, want)
  if got == want then passed = passed + 1 else failed = failed + 1 print("FAIL " .. what .. ": got " .. tostring(got) .. ", want " .. tostring(want)) end
end

-- ------------------------------------------------------------- the stand-in

local files, windows, order, spaces, handlers, timers, binds, sent = {}, {}, {}, {}, {}, {}, {}, {}
local WIDE, LAPTOP
local configured, layouts, moves = 0, 0, {}
-- The height of the title bars, when there are any.
local bar_height
local active, cursor, shown

os.getenv = function(name)
  return ({ HOME = "/test", XDG_CONFIG_HOME = "/test", XDG_RUNTIME_DIR = "/test", HYPRLAND_INSTANCE_SIGNATURE = "one" })[name]
end
io.open = function(path, mode)
  if mode == "r" and not files[path] then return nil end
  if mode == "w" then files[path] = "" end
  return {
    read = function() return files[path] end,
    write = function(_, text) files[path] = files[path] .. text end,
    close = function() end,
  }
end

-- A dispatcher is only a note of what was asked for.
local function dispatchers(prefix)
  return setmetatable({}, { __index = function(_, name)
    if name == "window" or name == "group" or name == "workspace" then return dispatchers(name .. ".") end
    return function(args) return { kind = prefix .. name, args = args } end
  end })
end

local function window_of(selector)
  return windows[(tostring(selector):gsub("address:", ""))]
end

local function words(args)
  local direction = args.direction or args.into_group or args.monitor
  if direction then return direction end
  return string.format("%d %d", args.x or 0, args.y or 0)
end

local function dispatch(asked)
  if type(asked) == "function" then return asked() end
  local args = type(asked.args) == "table" and asked.args or {}
  local window = args.window and window_of(args.window)
  if asked.kind == "event" then
    shown = asked.args
  elseif asked.kind == "window.resize" and args.window and args.relative == false then
    if not window then return end
    local size = { x = args.x, y = args.y }
    window.size = window.takes and window.takes(size) or size
  elseif asked.kind == "window.move" and args.window and args.relative == false then
    if not window then return end
    window.at = { x = args.x, y = args.y }
    moves[window.address] = (moves[window.address] or 0) + 1
  elseif asked.kind == "window.move" and args.into_group then
    sent[#sent + 1] = "group " .. words(args)
  elseif asked.kind == "window.move" and args.monitor then
    sent[#sent + 1] = "monitor " .. words(args)
  elseif asked.kind == "exec_cmd" then
    sent[#sent + 1] = "exec " .. tostring(asked.args)
  else
    sent[#sent + 1] = asked.kind:gsub("^window%.", "") .. " " .. words(args)
  end
end

local function fresh()
  WIDE = { name = "WIDE", x = 0, y = 0, width = 1210, height = 646, scale = 1, transform = 0, reserved = { top = 36, right = 0, bottom = 0, left = 0 } }
  LAPTOP = { name = "LAPTOP", x = 1210, y = 0, width = 1620, height = 1292, scale = 2, transform = 0, reserved = { top = 36, right = 0, bottom = 0, left = 0 } }
  files, windows, order, handlers, timers, binds, sent, moves = {}, {}, {}, {}, {}, {}, {}, {}
  spaces = { [1] = { id = 1, monitor = WIDE }, [11] = { id = 11, monitor = LAPTOP } }
  configured, layouts, bar_height, active, cursor, shown = 0, 0, nil, nil, { x = 0, y = 0 }, nil
  o = {
    bind = function(keys, _, action) binds[keys] = action end,
    rebind = function(keys, _, action) binds[keys] = action end,
    has_tag = function(window, name)
      for _, tag in ipairs(window.tags or {}) do
        if tag == name or tag == name .. "*" then return true end
      end
      return false
    end,
  }
  hl = {
    dsp = dispatchers(""),
    dispatch = dispatch,
    config = function() configured = configured + 1 end,
    layout = { register = function() layouts = layouts + 1 end },
    get_config = function(key) if key == "plugin.hyprbars.bar_height" then return bar_height end return 0 end,
    on = function(event, handler)
      handlers[event] = handlers[event] or {}
      table.insert(handlers[event], handler)
    end,
    timer = function(callback, options)
      local timer = { callback = callback, enabled = true, timeout = options.timeout, kind = options.type }
      function timer:set_enabled(on) self.enabled = on end
      function timer:set_timeout(timeout) self.timeout = timeout end
      timers[#timers + 1] = timer
      return timer
    end,
    bind = function(keys, action, options)
      local name = keys .. (options and options.release and " release" or "")
      binds[name] = action
      return { remove = function() binds[name] = nil end }
    end,
    unbind = function(keys) binds[keys] = nil end,
    get_windows = function()
      local all = {}
      for _, key in ipairs(order) do all[#all + 1] = windows[key] end
      return all
    end,
    get_window = window_of,
    get_active_window = function() return windows[active] end,
    get_cursor_pos = function() return cursor end,
  }
end

-- Runs every timer that waits to go off once.
local function tick()
  local waiting = true
  while waiting do
    waiting = false
    for i = #timers, 1, -1 do
      local timer = timers[i]
      if timer.kind == "oneshot" then
        table.remove(timers, i)
        waiting = true
        if timer.enabled then timer.callback() end
      end
    end
  end
end

local function fire(event, ...)
  for _, handler in ipairs(handlers[event] or {}) do handler(...) end
  tick()
end

local function start(conf, options)
  fresh()
  files["/test/omarchy/window-grid.conf"] = conf or "enabled=true\ncolumns=12\nrows=6\npadding=10\n"
  dofile("grid.lua").setup(options)
end

-- A floating window on the wide screen, as Omarchy's floating mode leaves one.
local function open(key, x, y, w, h, extra)
  local window = {
    address = key, at = { x = x, y = y }, size = { x = w, y = h }, floating = true, mapped = true, pinned = false,
    fullscreen = 0, tags = { "omarchy-mode-floated" }, workspace = spaces[1],
  }
  for name, value in pairs(extra or {}) do window[name] = value end
  if window.monitor == nil then window.monitor = window.workspace.monitor end
  if window.monitor == false then window.monitor = nil end
  windows[key] = window
  order[#order + 1] = key
  fire("window.open", window)
  return window
end

local function box(key)
  local window = windows[key]
  return string.format("%d,%d %dx%d", window.at.x, window.at.y, window.size.x, window.size.y)
end

-- How many times the plugin put a window somewhere.
local function placed(key) return moves[key] or 0 end

-- ---------------------------------------------------------------- the tests

start()
is("no layout", layouts, 0)
mg_window_grid.set(8, 4, 20)
is("saved", files["/test/omarchy/window-grid.conf"], "enabled=true\ncolumns=8\nrows=4\npadding=20\n")
mg_window_grid.off()
is("off", files["/test/omarchy/window-grid.conf"], "enabled=false\ncolumns=8\nrows=4\npadding=20\n")
is("leaves the layout and gaps", configured, 0)

-- Windows onto the grid.
start()
open("a", 150, 80, 330, 260)
is("opens on the grid", box("a"), "110,46 390x290")
open("b", 150, 80, 330, 260)
is("the next one beside it", box("b"), "210,146 390x290")
open("dialog", 333, 222, 301, 177, { tags = {} })
is("a dialog is left", box("dialog") .. " " .. placed("dialog"), "333,222 301x177 0")
open("tiled", 333, 222, 301, 177, { floating = false })
is("a tiled window is left", placed("tiled"), 0)
open("full", 0, 0, 1210, 646, { fullscreen = 2 })
is("a fullscreen window is left", placed("full"), 0)
open("pinned", 333, 222, 301, 177, { pinned = true })
is("a pinned window is left", placed("pinned"), 0)
open("special", 333, 222, 301, 177, { workspace = { id = -98, monitor = WIDE } })
is("the scratchpad is left", placed("special"), 0)

-- Becoming a grid window in place.
start()
local w = open("a", 333, 222, 301, 177, { floating = false })
w.floating = true
fire("window.update_state", w, { float = true })
is("floated", box("a"), "310,246 290x190")
local count = placed("a")
fire("window.fullscreen", w)
is("on its lines already", placed("a"), count)
fire("window.update_state", w, { pin = true })
is("another change of state", placed("a"), count)

-- Another screen has another grid.
w.at, w.workspace = { x = 1400, y = 300 }, spaces[11]
w.monitor = LAPTOP
fire("window.move_to_workspace", w, spaces[11])
is("the grid of the other screen", box("a"), "1420,346 257x190")
w.at = { x = 1500, y = 100 }
fire("workspace.move_to_monitor", spaces[11], LAPTOP)
is("when its workspace changes screens", box("a"), "1487,146 256x190")

-- A new grid, and off.
start()
open("a", 150, 80, 330, 260)
open("dialog", 333, 222, 301, 177, { tags = {} })
mg_window_grid.set(6, 3, 20)
is("a new grid", box("a"), "20,56 575x373")
is("still not the dialog", placed("dialog"), 0)
count = placed("a")
mg_window_grid.off()
is("off moves nothing", placed("a"), count)
open("c", 150, 80, 330, 260)
is("off snaps nothing", placed("c"), 0)

-- A title bar stays inside the cell.
start()
hl.plugin = { hyprbars = {} }
bar_height = 24
open("n", 150, 80, 330, 260, { tags = { "omarchy-mode-floated", "mg-named" } })
is("under its bar", box("n"), "110,70 390x266")

-- A window without a screen, and a screen that reserves nothing.
start()
is("no monitor", (pcall(open, "x", 10, 10, 300, 200, { monitor = false, workspace = { id = 1 } })), true)
is("left alone", placed("x"), 0)
WIDE.reserved = nil
open("y", 150, 80, 330, 260)
is("nothing reserved", box("y"), "110,116 390x202")

print(passed .. " passed, " .. failed .. " failed")
os.exit(failed == 0)
