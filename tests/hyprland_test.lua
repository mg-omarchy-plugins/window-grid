-- lua tests/hyprland_test.lua, from the plugin's folder
-- The half of grid.lua that talks to Hyprland, with a small stand-in for it.
local files, windows, order, spaces, layout, handlers, cursor = {}, {}, {}, {}, nil, {}, nil
local SCREENS = {
  wide = { name = "WIDE", width = 5120, height = 1440, x = 1920, y = 0, transform = 0, area = { x = 1930, y = 36, w = 4076, h = 1106 } },
  laptop = { name = "LAPTOP", width = 3840, height = 2400, x = 0, y = 0, transform = 0, area = { x = 10, y = 36, w = 1900, h = 1154 } },
}
local COLS, ROWS = 12, 2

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
local function anything()
  return setmetatable({}, { __index = anything, __call = function() return {} end })
end
o = { bind = function() end, rebind = function() end }
hl = {
  dsp = anything(), dispatch = function() end, bind = anything(), unbind = function() end, config = function() end,
  timer = function() return { set_enabled = function() end } end,
  get_config = function() return 0 end,
  layout = { register = function(_, provider) layout = provider end },
  on = function(event, handler) handlers[event] = handler end,
  get_cursor_pos = function() return cursor end,
  get_windows = function(filter)
    local all = {}
    for _, key in ipairs(filter and {} or order) do all[#all + 1] = windows[key] end
    return all
  end,
  get_window = function(selector) return windows[(selector:gsub("address:", ""))] end,
  get_active_workspace = function() end,
}

local function load(options) dofile("grid.lua").setup(options) end
local function space(id, screen) spaces[id] = { id = id, monitor = SCREENS[screen], tiled_layout = "lua:grid" } end
local function start()
  files, windows, order, spaces, cursor = {}, {}, {}, {}, nil
  files["/test/omarchy/window-grid.conf"] = "enabled=true\ncolumns=12\nrows=2\npadding=10\n"
  load()
  space(1, "laptop")
  space(12, "wide")
end

local function draw(id)
  local a, lines = spaces[id].monitor.area, {}
  for y = 0, ROWS - 1 do
    local line = ""
    for x = 0, COLS - 1 do
      local found = "."
      local px, py = a.x + (x + 0.5) * a.w / COLS, a.y + (y + 0.5) * a.h / ROWS
      for _, key in ipairs(order) do
        local window = windows[key]
        local b = window.box
        if window.workspace.id == id and not window.floating and b and px > b.x and px < b.x + b.w and py > b.y and py < b.y + b.h then
          found = found == "." and key or "#"
        end
      end
      line = line .. found
    end
    if line ~= lines[#lines] then lines[#lines + 1] = line end
  end
  return table.concat(lines, "/")
end
local function lay(id, only)
  local targets = {}
  for _, key in ipairs(only or order) do
    local window = windows[key]
    if window.workspace.id == id and not window.floating then
      targets[#targets + 1] = { window = window, box = window.box, place = function(_, box) window.box = box end }
    end
  end
  layout.recalculate({ area = spaces[id].monitor.area, targets = targets })
  return draw(id)
end
local function focus(key)
  local history = {}
  for _, other in ipairs(order) do if other ~= key then history[#history + 1] = windows[other] end end
  table.sort(history, function(a, b) return a.focus_history_id < b.focus_history_id end)
  table.insert(history, 1, windows[key])
  for i, window in ipairs(history) do window.focus_history_id = i - 1 end
end
local function open(key, id, beside)
  if beside then focus(beside) end
  windows[key] = { address = key, floating = false, workspace = spaces[id], focus_history_id = 99 }
  order[#order + 1] = key
  local drawn = lay(id)
  focus(key)
  return drawn
end
local function close(key)
  local window = windows[key]
  windows[key] = nil
  for i, other in ipairs(order) do if other == key then table.remove(order, i) break end end
  local drawn = lay(window.workspace.id)
  handlers["window.destroy"](window)
  return drawn
end
local function send(key, id)
  local from = windows[key].workspace.id
  windows[key].workspace = spaces[id]
  lay(from)
  return lay(id)
end
local function move(id, screen) spaces[id].monitor = SCREENS[screen] return lay(id) end
local function renumber(id, to)
  spaces[to], spaces[id] = spaces[id], nil
  spaces[to].id = to
  return lay(to)
end
local function unplug(id, to) move(id, "laptop") return renumber(id, to) end
local function replug(id, to) move(id, "wide") return renumber(id, to) end
-- Windows come back one at a time after a reload.
local function reload(options)
  load(options)
  for id in pairs(spaces) do
    local back = {}
    for _, key in ipairs(order) do
      if windows[key].workspace.id == id and not windows[key].floating then
        back[#back + 1] = key
        lay(id, back)
      end
    end
  end
end

local failed, passed = 0, 0
local function is(what, got, want)
  if got == want then passed = passed + 1 else failed = failed + 1 print("FAIL " .. what .. ": got " .. tostring(got) .. ", want " .. tostring(want)) end
end

start()
is("one", open("a", 12), "...aaaaaa...")
is("two", open("b", 12), "...aaabbb...")
is("three", open("c", 12, "a"), "cccaaabbb...")
reload()
is("a reload", draw(12), "cccaaabbb...")
is("unplugged", unplug(12, 4), "cccaaabbbbbb")
is("back", replug(4, 12), "cccaaabbb...")
unplug(12, 4)
reload()
close("b")
is("back, with a reload and one closed", replug(4, 12), "...cccaaa...")
reload({ sides = false })
is("turned off", draw(12), "cccaaaaaaaaa")
start()
is("a laptop", open("a", 1) .. " " .. open("b", 1), "aaaaaaaaaaaa aaaaaabbbbbb")

-- A window that is alone gets the middle, wherever it comes from.
for _, case in ipairs({ { "stacked", "0 0 12 1", "0 1 12 1" }, { "wide", "0 0 9 2", "9 0 3 2" }, { "right", "3 0 9 2", "0 0 3 2" } }) do
  for _, id in ipairs({ 1, 12 }) do
    start()
    space(13, "wide")
    open("a", id)
    open("b", id)
    files["/test/hypr/one/mg-window-grid"] = string.format("12 2\na %d %s\nb %d %s\nkind %d %s\n", id, case[2], id, case[3], id, id == 1 and "plain" or "wide")
    reload()
    is("sent alone, " .. case[1] .. " on " .. id, send("a", 13), "...aaaaaa...")
    is("left alone, " .. case[1] .. " on " .. id, id == 1 and draw(1) or draw(12), id == 1 and "bbbbbbbbbbbb" or "...bbbbbb...")
  end
end
start()
open("a", 12)
files["/test/hypr/one/mg-window-grid"] = "12 2\na 12 3 0 7 2\nkind 12 wide\n"
reload()
is("grown by hand stays, after a reload", lay(12), "...aaaaaaa..")
is("and after a trip", unplug(12, 4) .. " " .. replug(4, 12), "aaaaaaaaaaaa ...aaaaaaa..")

-- A floated window is remembered but does not come back.
start()
for _, key in ipairs({ "a", "b", "c", "d" }) do open(key, 12) end
windows.d.floating = true
local before = lay(12)
reload()
is("reloaded with one floating", draw(12), before)
for i = 1, 3 do
  unplug(12, 4)
  is("trip " .. i .. " with one floating", replug(4, 12), before)
end
is("and after that", lay(12), before)

-- A workspace that began with a window from the other kind of screen.
local function build(id, first_from)
  start()
  space(first_from, first_from == 1 and "laptop" or "wide")
  open("a", first_from)
  if first_from ~= id then send("a", id) end
  open("b", id, "a")
  open("c", id, "a")
  open("d", id, "b")
  return draw(id)
end
for _, case in ipairs({ { 12, 1, "laptop" }, { 1, 12, "wide" } }) do
  local control = build(case[1], case[1]) .. " " .. move(case[1], case[3])
  is("began elsewhere, on " .. case[1], build(case[1], case[2]) .. " " .. move(case[1], case[3]), control)
end

start()
open("a", 12)
open("b", 12)
unplug(12, 4)
replug(4, 12)
open("c", 12)
windows.c.floating = true
lay(12)
unplug(12, 4)
close("c")
replug(4, 12)
is("nothing is kept of a closed window", files["/test/hypr/one/mg-window-grid"]:find("c 12", 1, true), nil)

print(passed .. " passed, " .. failed .. " failed")
os.exit(failed == 0)
