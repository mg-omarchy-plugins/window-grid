-- lua tests/hyprland_test.lua, from the plugin's folder
-- The half of grid.lua that talks to Hyprland, with a small stand-in for it.
local failed, passed = 0, 0
local function is(what, got, want)
  if got == want then passed = passed + 1 else failed = failed + 1 print("FAIL " .. what .. ": got " .. tostring(got) .. ", want " .. tostring(want)) end
end

-- ------------------------------------------------------------- the stand-in

local files, windows, order, spaces, handlers, timers, binds, sent = {}, {}, {}, {}, {}, {}, {}, {}
local WIDE, LAPTOP
-- The screens Hyprland lists. One that is going away is still among them, off.
local screens = {}
local configured, layouts, moves = 0, 0, {}
-- The height of the title bars, when there are any.
local bar_height
local active, cursor, shown
-- Whether a press of the mouse button is seen. A drag by a title bar is not.
local button_known, pressed = true, false
-- How often a timer was turned on or off.
local switches = 0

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
  WIDE.enabled, LAPTOP.enabled = true, true
  screens = { WIDE, LAPTOP }
  spaces = { [1] = { id = 1, monitor = WIDE }, [11] = { id = 11, monitor = LAPTOP } }
  configured, layouts, bar_height, active, cursor, shown = 0, 0, nil, nil, { x = 0, y = 0 }, nil
  button_known, pressed = true, false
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
      function timer:set_enabled(on)
        self.enabled = on
        switches = switches + 1
      end
      function timer:set_timeout(timeout) self.timeout = timeout end
      timers[#timers + 1] = timer
      return timer
    end,
    bind = function(keys, action, options)
      local name = keys .. (options and options.release and " release" or "")
      binds[name] = action
      -- Another bind on the same keys is not this one's to take away.
      return { remove = function() if binds[name] == action then binds[name] = nil end end }
    end,
    unbind = function(keys) binds[keys] = nil end,
    get_windows = function()
      local all = {}
      for _, key in ipairs(order) do all[#all + 1] = windows[key] end
      return all
    end,
    get_window = window_of,
    get_monitors = function() return { table.unpack(screens) } end,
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

local function focus(key) active = key end

local function close(key)
  local window = windows[key]
  windows[key] = nil
  for i, other in ipairs(order) do if other == key then table.remove(order, i) break end end
  if active == key then active = nil end
  fire("window.destroy", window)
end

-- Lets some time pass for the timer that looks at the focused window.
local function watch(ms)
  local runs
  repeat
    local timer
    for _, other in ipairs(timers) do
      if other.kind == "repeat" and other.enabled and (not timer or other.timeout < timer.timeout) then timer = other end
    end
    if not timer then return end
    runs = runs or math.max(1, (ms or 25) // timer.timeout)
    timer.callback()
    runs = runs - 1
  until runs == 0
end

local function drag(key, dx, dy)
  if button_known and not pressed then
    pressed = true
    binds["mouse:272"]()
  end
  local window = windows[key]
  window.at = { x = window.at.x + dx, y = window.at.y + dy }
  cursor = { x = cursor.x + dx, y = cursor.y + dy }
  watch()
end

local function release()
  if pressed then
    pressed = false
    binds["mouse:272 release"]()
  end
  watch()
end

-- Hyprland puts a workspace on another screen. Its windows go along, as far
-- from the corner of that one as they were from the corner of their own.
-- unseen is for a plugin that does not get to what it put off for later.
local function carry(space, to, unseen)
  local from = space.monitor
  space.monitor = to
  for _, key in ipairs(order) do
    local window = windows[key]
    if window.workspace == space then
      window.monitor = to
      window.at = { x = window.at.x - from.x + to.x, y = window.at.y - from.y + to.y }
    end
  end
  for _, handler in ipairs(handlers["workspace.move_to_monitor"] or {}) do handler(space, to) end
  if not unseen then tick() end
end

-- A screen goes away. It is off by the time its workspaces are taken from it,
-- and said to be gone only after that.
local function unplug(monitor, backup)
  monitor.enabled = false
  for _, id in ipairs({ 1, 11 }) do
    if spaces[id].monitor == monitor then carry(spaces[id], backup) end
  end
  for i, screen in ipairs(screens) do if screen == monitor then table.remove(screens, i) break end end
  fire("monitor.removed", monitor)
end

-- It comes back, and its workspace comes home.
local function plug(monitor, space, unseen)
  monitor.enabled = true
  screens[#screens + 1] = monitor
  carry(space, monitor, unseen)
  if not unseen then fire("monitor.added", monitor) end
end

-- Hyprland reads its config again. Of what the plugin knew and what it had put
-- off for later, only its files are left.
local function reload()
  handlers, timers, binds = {}, {}, {}
  dofile("grid.lua").setup()
  tick()
end

local KEPT = "/test/hypr/one/mg-window-grid"

local function press(keys) return binds[keys]() end
local function bound(keys) return binds[keys] ~= nil end
-- A key that was held is let go of.
local function let_go(key) return binds[key .. " release"]() end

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

-- Let go with the mouse.
start()
open("a", 10, 46, 290, 190)
focus("a")
watch() watch()
drag("a", 60, 20)
is("shows where it would land", shown, "mg.window-grid WIDE 110 46 290 190")
drag("a", 100, 100)
is("free while held", box("a"), "170,166 290x190")
is("shows where it will land", shown, "mg.window-grid WIDE 210 146 290 190")
release()
is("lands", box("a"), "210,146 290x190")
is("hides", shown, "mg.window-grid hide")

-- Never while the button is down.
watch() watch()
count = placed("a")
drag("a", 30, 0)
watch(5000)
is("not while held", placed("a"), count)
release()
is("back where it was", box("a"), "210,146 290x190")

-- Resized with the mouse: every edge to its line.
watch() watch()
w = windows["a"]
pressed = true
binds["mouse:272"]()
w.size = { x = 420, y = 190 }
cursor = { x = cursor.x + 130, y = cursor.y }
watch()
release()
is("resized", box("a"), "210,146 390x190")

-- An app that takes sizes of its own is placed once.
start()
w = open("t", 10, 46, 290, 190)
w.takes = function(size) return { x = size.x - size.x % 7, y = size.y - size.y % 7 } end
focus("t")
watch() watch()
drag("t", 160, 100)
release()
is("as near as it takes", box("t"), "210,146 287x189")
count = placed("t")
for _ = 1, 20 do watch(100) end
is("placed once", placed("t"), count)

-- Gone or out of focus while held.
start()
open("a", 10, 46, 290, 190)
open("b", 510, 46, 290, 190)
focus("a")
watch() watch()
drag("a", 60, 20)
focus("b")
is("no error", (pcall(watch)), true)
is("hides when the focus goes", shown, "mg.window-grid hide")
release()
focus("a")
watch() watch()
drag("a", 60, 20)
close("a")
is("no error when it closes", (pcall(watch)), true)
is("hides when it closes", shown, "mg.window-grid hide")

-- Without the button: when it comes to rest.
start()
button_known = false
open("a", 10, 46, 290, 190)
focus("a")
watch() watch()
drag("a", 160, 100)
watch(100) watch(100)
is("not yet", box("a"), "170,146 290x190")
watch(100)
is("at rest", box("a"), "210,146 290x190")

-- Off: no watching.
start("enabled=false\ncolumns=12\nrows=6\npadding=10\n")
open("a", 10, 46, 290, 190)
focus("a")
watch() watch()
drag("a", 160, 100)
release()
is("off leaves it", box("a"), "170,146 290x190")
mg_window_grid.set(12, 6, 10)
is("on again snaps it", box("a"), "210,146 290x190")
watch() watch()
drag("a", 100, 0)
release()
is("and watches again", box("a"), "310,146 290x190")
mg_window_grid.off()
watch() watch()
drag("a", 60, 0)
release()
is("off again leaves it", box("a"), "370,146 290x190")

-- The keys.
start()
open("a", 10, 46, 290, 190)
open("b", 510, 46, 390, 590)
focus("a")
press("SUPER + CTRL + RIGHT")
is("moves a cell", box("a"), "110,46 290x190")
press("SUPER + CTRL + UP")
is("stays at the edge", box("a"), "110,46 290x190")
press("SUPER + SHIFT + UP")
is("up grows a cell", box("a"), "110,46 290x290")
press("SUPER + SHIFT + LEFT")
is("left shrinks a cell", box("a"), "110,46 190x290")
press("SUPER + SHIFT + RIGHT")
is("right grows a cell", box("a"), "110,46 290x290")
press("SUPER + SHIFT + DOWN")
is("down shrinks a cell", box("a"), "110,46 290x190")
press("SUPER + SHIFT + LEFT")
press("SUPER + SHIFT + UP")
press("SUPER + ALT + RIGHT")
is("swapped", box("a") .. " " .. box("b"), "510,46 390x590 110,46 190x290")
press("SUPER + ALT + RIGHT")
is("nothing further that way", box("a"), "510,46 390x590")
press("SUPER + SHIFT + RETURN")
is("fills what is free", box("a"), "310,46 890x590")
is("nothing else was asked of Hyprland", #sent, 0)

-- Off the grid, each key does what it did.
open("dialog", 333, 222, 301, 177, { tags = {} })
focus("dialog")
press("SUPER + CTRL + RIGHT") press("SUPER + SHIFT + RIGHT") press("SUPER + ALT + RIGHT") press("SUPER + SHIFT + RETURN")
is("a dialog", table.concat(sent, ", "), "move 80 0, resize 80 0, group r, exec omarchy-launch-browser")
sent = {}
press("SUPER + SHIFT + UP") press("SUPER + SHIFT + DOWN") press("SUPER + SHIFT + LEFT") press("SUPER + CTRL + UP")
is("up is larger there too", table.concat(sent, ", "), "resize 0 80, resize 0 -80, resize -80 0, move 0 -80")
open("tiled", 0, 0, 600, 600, { floating = false })
focus("tiled")
sent = {}
press("SUPER + CTRL + RIGHT")
is("a tiled window", table.concat(sent, ", "), "swap r")
focus(nil)
sent = {}
press("SUPER + SHIFT + RETURN")
is("with no window the browser still opens", table.concat(sent, ", "), "exec omarchy-launch-browser")
is("with no window the arrows do nothing", (pcall(press, "SUPER + CTRL + RIGHT")), true)

-- With the grid off the keys are as off the grid.
start("enabled=false\ncolumns=12\nrows=6\npadding=10\n")
open("a", 10, 46, 290, 190)
focus("a")
press("SUPER + CTRL + RIGHT")
is("grid off", table.concat(sent, ", "), "move 80 0")

-- Keys of one's own, and none.
start(nil, { move = "SUPER + M", fill = false })
open("a", 10, 46, 290, 190)
focus("a")
press("SUPER + M + RIGHT")
is("another key", box("a"), "110,46 290x190")
is("no fill key", bound("SUPER + SHIFT + RETURN"), false)
is("the usual move keys are left", bound("SUPER + CTRL + RIGHT"), false)

-- Splitting another window with the arrows.
start()
open("a", 10, 46, 190, 590)
open("b", 410, 46, 390, 590)
open("c", 910, 46, 290, 590)
focus("a")
press("SUPER + CTRL + SHIFT + RIGHT")
is("near half", box("a") .. " " .. box("b"), "410,46 190x590 610,46 190x590")
press("SUPER + CTRL + SHIFT + RIGHT")
is("far half", box("a") .. " " .. box("b"), "610,46 190x590 410,46 190x590")
press("SUPER + CTRL + SHIFT + RIGHT")
is("on to the next, cut the other way", box("a") .. " " .. box("c"), "910,46 290x290 910,346 290x290")
is("the one before is whole again", box("b"), "410,46 390x590")
is("Esc is bound", bound("SUPER + CTRL + SHIFT + Escape"), true)
press("SUPER + CTRL + SHIFT + Escape")
tick()
is("taken back", box("a") .. " " .. box("b") .. " " .. box("c"), "10,46 190x590 410,46 390x590 910,46 290x590")
is("Esc is unbound", bound("SUPER + CTRL + SHIFT + Escape"), false)

-- Past the last one, and off the grid: what Omarchy has on the key.
press("SUPER + CTRL + SHIFT + RIGHT") press("SUPER + CTRL + SHIFT + RIGHT") press("SUPER + CTRL + SHIFT + RIGHT")
sent = {}
press("SUPER + CTRL + SHIFT + RIGHT")
tick()
is("to the next monitor", table.concat(sent, ", "), "monitor r")
is("the last one whole again", box("c"), "910,46 290x590")
is("Esc is unbound then too", bound("SUPER + CTRL + SHIFT + Escape"), false)
open("dialog", 333, 222, 301, 177, { tags = {} })
focus("dialog")
sent = {}
press("SUPER + CTRL + SHIFT + LEFT")
is("a dialog goes to the monitor", table.concat(sent, ", "), "monitor l")

-- Let go, then press again: a new start from where things are.
start()
open("a", 10, 46, 190, 590)
open("b", 410, 46, 390, 590)
focus("a")
press("SUPER + CTRL + SHIFT + RIGHT")
let_go("Super_L")
tick()
is("Esc is gone with the keys", bound("SUPER + CTRL + SHIFT + Escape"), false)
is("what was done stays", box("a") .. " " .. box("b"), "410,46 190x590 610,46 190x590")
press("SUPER + CTRL + SHIFT + RIGHT")
is("splits what is there now", box("a") .. " " .. box("b"), "610,46 190x290 610,346 190x290")
let_go("Shift_L")
tick()

-- Moved by hand in between: a new start as well.
start()
open("a", 10, 46, 190, 590)
open("b", 410, 46, 390, 590)
open("c", 910, 46, 290, 590)
focus("a")
press("SUPER + CTRL + SHIFT + RIGHT")
windows["a"].at = { x = 10, y = 46 }
press("SUPER + CTRL + SHIFT + RIGHT")
is("b stays cut, and is cut again", box("a") .. " " .. box("b"), "610,46 190x290 610,346 190x290")

-- The focus goes, or the window closes, with the keys down.
start()
open("a", 10, 46, 190, 590)
open("b", 410, 46, 390, 590)
focus("a")
press("SUPER + CTRL + SHIFT + RIGHT")
focus("b")
is("no error", (pcall(press, "SUPER + CTRL + SHIFT + LEFT")), true)
is("a new start for the one in focus", box("b") .. " " .. box("a"), "410,46 190x290 410,346 190x290")
close("a")
is("no error when it is gone", (pcall(press, "SUPER + CTRL + SHIFT + Escape")), true)
tick()
is("the one that is left goes back", box("b"), "610,46 190x590")

-- A key of one's own, and none.
start(nil, { place = false })
is("no split keys", bound("SUPER + CTRL + SHIFT + RIGHT"), false)

-- Dragged to another screen: not touched on the way, and its size kept.
start()
w = open("a", 610, 46, 590, 390)
focus("a")
watch() watch()
drag("a", 300, 0)
w.monitor, w.workspace = LAPTOP, spaces[11]
count = placed("a")
fire("window.move_to_workspace", w, spaces[11])
is("not placed while it is held", placed("a"), count)
drag("a", 400, 100)
is("shows its size on the other screen", shown, "mg.window-grid LAPTOP 77 146 590 390")
release()
is("keeps its size on the other screen", box("a"), "1287,146 590x390")

-- A key that was given wins over the usual key of another.
start(nil, { focus = "SUPER + ALT" })
is("the given keys are focus", type(binds["SUPER + ALT + RIGHT"]), "table")
start(nil, { focus = "ALT + SUPER" })
is("in any order", bound("SUPER + ALT + RIGHT"), false)
is("and bound as given", type(binds["ALT + SUPER + RIGHT"]), "table")

-- A workspace that cannot be told moves no window.
start()
w = open("a", 10, 46, 290, 190)
w.at = { x = 333, y = 222 }
count = placed("a")
fire("workspace.move_to_monitor", nil)
fire("workspace.move_to_monitor", {})
is("nothing moves", placed("a"), count)

-- A screen that sleeps is gone for a moment: its windows come back to where
-- they were, and not to where the other screen's grid left them.
start()
open("a", 10, 46, 290, 190)
open("b", 910, 46, 290, 590)
unplug(WIDE, LAPTOP)
is("on the same cells of the other screen meanwhile", box("a"), "1220,46 190x190")
is("the one that had no room too", box("b"), "1820,46 190x590")
plug(WIDE, spaces[1])
is("back where it was", box("a"), "10,46 290x190")
is("and the other one", box("b"), "910,46 290x590")
is("nothing is kept after that", files[KEPT], "")

-- Hyprland reloads while the screen is away.
start()
open("a", 910, 46, 290, 590)
unplug(WIDE, LAPTOP)
reload()
plug(WIDE, spaces[1])
is("back after a reload", box("a"), "910,46 290x590")

-- And right as it comes back, before the window was put anywhere.
start()
open("a", 10, 46, 290, 190)
unplug(WIDE, LAPTOP)
plug(WIDE, spaces[1], true)
reload()
is("back when the reload came first", box("a"), "10,46 290x190")

-- A reload as the screen goes, before the windows were put anywhere: they go
-- to the nearest lines of the other screen, and still come back.
start()
open("a", 910, 46, 290, 590)
WIDE.enabled = false
carry(spaces[1], LAPTOP, true)
reload()
is("the nearest lines when the cells are lost", box("a"), "1887,46 123x590")
plug(WIDE, spaces[1])
is("and back all the same", box("a"), "910,46 290x590")

-- The screen moved while it was away: the place is counted from its corner.
start()
open("a", 10, 46, 290, 190)
unplug(WIDE, LAPTOP)
WIDE.x, WIDE.y = 3000, 200
plug(WIDE, spaces[1])
is("as far from its corner", box("a"), "3010,246 290x190")

-- Another screen in its place: the grid of that one.
start()
open("a", 610, 346, 590, 290)
unplug(WIDE, LAPTOP)
WIDE.width = 2410
plug(WIDE, spaces[1])
is("the same cells of a larger screen", box("a"), "1210,346 1190x290")
is("and nothing is kept", files[KEPT], "")

-- A workspace that is sent to another screen: the same cells there, and no
-- place is left behind, so what is changed there comes along on the way back.
start()
w = open("a", 910, 46, 290, 590)
carry(spaces[1], LAPTOP)
is("the same cells on the screen it is sent to", box("a"), "1820,46 190x590")
is("nothing kept of a screen that is there", files[KEPT], nil)
w.at = { x = 1220, y = 46 }
carry(spaces[1], WIDE)
is("and on the way back, from where it was put", box("a"), "10,46 290x590")

-- Taken to another workspace while its screen is away: it has left its place.
start()
w = open("a", 910, 46, 290, 590)
unplug(WIDE, LAPTOP)
w.workspace = spaces[11]
fire("window.move_to_workspace", w, spaces[11])
is("its place is given up", files[KEPT], "")
w.at, w.workspace = { x = 1220, y = 46 }, spaces[1]
fire("window.move_to_workspace", w, spaces[1])
plug(WIDE, spaces[1])
is("and it does not go back", box("a"), "10,46 290x590")

-- A new grid while the screen is away: the old places are not on its lines.
start()
open("a", 10, 46, 290, 190)
unplug(WIDE, LAPTOP)
mg_window_grid.set(4, 2, 10)
plug(WIDE, spaces[1])
is("the new grid, not the old place", box("a"), "10,46 290x290")

-- A window that opens with an address that was kept is a new window.
start()
open("a", 910, 46, 290, 590)
unplug(WIDE, LAPTOP)
close("a")
open("a", 1220, 46, 190, 590)
plug(WIDE, spaces[1])
is("a new window with an old address", box("a"), "10,46 290x590")

-- Dragged to another screen, which then goes away: that is the screen it is
-- seen on, though it was held when it came there.
start()
w = open("a", 610, 46, 590, 390)
focus("a")
watch() watch()
drag("a", 300, 0)
w.monitor, w.workspace = LAPTOP, spaces[11]
fire("window.move_to_workspace", w, spaces[11])
drag("a", 400, 100)
release()
unplug(LAPTOP, WIDE)
is("on the wide screen meanwhile", box("a"), "110,146 890x390")
plug(LAPTOP, spaces[11])
is("back on the screen it was dragged to", box("a"), "1287,146 590x390")

-- With the grid off nothing is kept, and nothing moved.
start("enabled=false\ncolumns=12\nrows=6\npadding=10\n")
open("a", 10, 46, 290, 190)
unplug(WIDE, LAPTOP)
plug(WIDE, spaces[1])
is("off: as Hyprland left it", box("a"), "10,46 290x190")
is("off: never placed", placed("a"), 0)

-- The timers are only turned on and off when that changes.
start()
open("a", 10, 46, 290, 190)
watch()
local before = switches
for _ = 1, 5 do watch() end
is("no window in focus", switches, before)
focus("a")
for _ = 1, 5 do watch() end
is("one in focus", switches, before)

-- Something goes wrong while looking: said once, and then no more.
start()
open("a", 10, 46, 290, 190)
focus("a")
watch()
hl.get_cursor_pos = function() error("broken") end
is("the error shows", (pcall(watch)), false)
is("and not again", (pcall(watch)), true)
hl.get_cursor_pos = function() return cursor end
mg_window_grid.set(12, 6, 10)
watch() watch()
drag("a", 100, 0)
release()
is("watching again after a new grid", box("a"), "110,46 290x190")

print(passed .. " passed, " .. failed .. " failed")
os.exit(failed == 0)
