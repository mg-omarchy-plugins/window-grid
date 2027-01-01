-- A grid for floating windows on Hyprland: a window that is let go of lands on
-- the nearest lines, and the keys move and size it by cells. Nothing moves a
-- window but its owner.
--
-- At the end of ~/.config/hypr/hyprland.lua:
--   dofile(os.getenv("HOME") .. "/.config/omarchy/plugins/mg.window-grid/grid.lua").setup()
--
-- The first half is plain logic, tested without Hyprland (tests/grid_test.lua).
-- A rect is { x, y, w, h } in cells, counted from 0. A box is the same in pixels.

local M = {}

-- ----------------------------------------------------------------- the grid

local AXES = {
  x = { at = "x", size = "w", max = "cols", least = "least_w" },
  y = { at = "y", size = "h", max = "rows", least = "least_h" },
}
AXES.x.cross, AXES.y.cross = AXES.y, AXES.x
local DIRECTIONS = {
  l = { axis = AXES.x, step = -1 }, r = { axis = AXES.x, step = 1 },
  u = { axis = AXES.y, step = -1 }, d = { axis = AXES.y, step = 1 },
}
local OPPOSITE = { l = "r", r = "l", u = "d", d = "u" }
-- The side to take of a window too small to be cut the way that was asked.
local ACROSS = { l = "u", r = "u", u = "l", d = "l" }

local LEAST_WIDTH, LEAST_HEIGHT = 120, 80

local function round(value) return math.floor(value + 0.5) end

local function copy(r) return { x = r.x, y = r.y, w = r.w, h = r.h } end

local function same(a, b) return a.x == b.x and a.y == b.y and a.w == b.w and a.h == b.h end

-- How many cells it takes to show some pixels of window beside the padding.
function M.least(pixels, padding, full, count)
  if full <= 0 then return count end
  return math.max(1, math.min(count, math.ceil((pixels + padding) * count / full)))
end

-- The grid of a room. Its lines divide the room drawn in by half the padding,
-- and a window is drawn in by the other half. So windows are one padding from
-- the edge of the room and one from each other. least_w and least_h are the
-- fewest cells a window has, for grids with cells too small to use alone.
function M.grid(columns, rows, padding, area)
  local half = math.floor(padding / 2)
  local g = { cols = columns, rows = rows, half = half, x = area.x + half, y = area.y + half, w = area.w - 2 * half, h = area.h - 2 * half }
  g.least_w = M.least(LEAST_WIDTH, padding, g.w, columns)
  g.least_h = M.least(LEAST_HEIGHT, padding, g.h, rows)
  return g
end

local function line(g, a, cell)
  return g[a.at] + round(g[a.size] * cell / g[a.max])
end

-- Where a window on some cells is.
function M.box(g, r)
  local x, y = line(g, AXES.x, r.x), line(g, AXES.y, r.y)
  return {
    x = x + g.half, y = y + g.half,
    w = line(g, AXES.x, r.x + r.w) - x - 2 * g.half, h = line(g, AXES.y, r.y + r.h) - y - 2 * g.half,
  }
end

-- The line a place is closest to, counted in cells.
local function nearest_line(g, a, at)
  return round((at - g[a.at]) / g[a.size] * g[a.max])
end

-- The cells a box is closest to: every edge on its nearest line, no smaller
-- than a window gets, and wholly on the grid.
function M.cells(g, box)
  local r = {}
  for _, a in pairs(AXES) do
    local count = g[a.max]
    local first = math.max(0, math.min(count, nearest_line(g, a, box[a.at] - g.half)))
    local last = math.max(first, math.min(count, nearest_line(g, a, box[a.at] + box[a.size] + g.half)))
    local size = math.min(count, math.max(g[a.least], last - first))
    r[a.at], r[a.size] = math.min(first, count - size), size
  end
  return r
end

-- Where a window lands that was let go of. One that was only moved keeps its
-- size, so that it does not lose a cell to a line it came close to. The size
-- is counted from its pixels and not from where it was, as it may have come
-- from another screen, with another grid.
local MOVED_ONLY = 2
function M.drop(g, before, after)
  if math.abs(after.w - before.w) > MOVED_ONLY or math.abs(after.h - before.h) > MOVED_ONLY then return M.cells(g, after) end
  local r = {}
  for _, a in pairs(AXES) do
    local count = g[a.max]
    local size = round((after[a.size] + 2 * g.half) * count / g[a.size])
    r[a.size] = math.max(g[a.least], math.min(count, size))
    r[a.at] = math.max(0, math.min(count - r[a.size], nearest_line(g, a, after[a.at] - g.half)))
  end
  return r
end

-- The cells a window had on one screen, on the grid of another: the same ones,
-- but no fewer than a window gets there.
function M.fit(g, r)
  local next = {}
  for _, a in pairs(AXES) do
    local size = math.min(g[a.max], math.max(g[a.least], r[a.size]))
    next[a.size], next[a.at] = size, math.max(0, math.min(r[a.at], g[a.max] - size))
  end
  return next
end

local function on_grid(g, r)
  return r.x >= 0 and r.y >= 0 and r.w >= g.least_w and r.h >= g.least_h and r.x + r.w <= g.cols and r.y + r.h <= g.rows
end

-- One cell over. Nil at the edge.
function M.shift(g, r, name)
  local direction = DIRECTIONS[name]
  local next = copy(r)
  next[direction.axis.at] = next[direction.axis.at] + direction.step
  return on_grid(g, next) and next or nil
end

-- Right and up make a window larger, left and down smaller, by one cell. The
-- edge an arrow points along does the moving: the right one, or the upper one.
-- When that edge is at the end of the grid the opposite one moves instead, so
-- that a window at the edge of the screen stays there. Nil when there is no room.
function M.resize(g, r, name)
  local a = DIRECTIONS[name].axis
  local grows = name == "r" or name == "u"
  local at_start, at_end = r[a.at] == 0, r[a.at] + r[a.size] == g[a.max]
  -- The upper edge is where a window starts, the right one where it ends.
  local own_is_end = a == AXES.x
  local own_stuck, other_stuck = at_end, at_start
  if not own_is_end then own_stuck, other_stuck = at_start, at_end end
  if grows and own_stuck and other_stuck then return nil end

  local moves_end = own_is_end ~= (own_stuck and not other_stuck)
  local next = copy(r)
  next[a.size] = next[a.size] + (grows and 1 or -1)
  if not moves_end then next[a.at] = next[a.at] - (grows and 1 or -1) end
  return on_grid(g, next) and next or nil
end

-- A window exactly on top of another goes a cell right and down, for as long
-- as there is room, so that the one under it shows.
function M.aside(g, r, others)
  local next = copy(r)
  local function covered()
    for _, other in ipairs(others) do
      if same(other, next) then return true end
    end
    return false
  end
  while covered() do
    local right, down = next.x + next.w < g.cols, next.y + next.h < g.rows
    if not right and not down then break end
    if right then next.x = next.x + 1 end
    if down then next.y = next.y + 1 end
  end
  return next
end

-- Twice the middle of a rect along an axis, to stay in whole numbers.
local function middle(r, a) return 2 * r[a.at] + r[a.size] end

-- The window an arrow points at, of those whose middle is further that way:
-- one in the same rows or columns before any other, by the gap between the two,
-- and then the closest middle. Windows may lie over each other, so the gap of
-- two that overlap counts as none.
function M.nearest(r, others, name)
  local direction = DIRECTIONS[name]
  local a = direction.axis
  local c = a.cross
  local best, best_shares, best_gap, best_distance
  for _, other in ipairs(others) do
    if direction.step * (middle(other, a) - middle(r, a)) > 0 then
      local shares = other[c.at] < r[c.at] + r[c.size] and r[c.at] < other[c.at] + other[c.size]
      local gap = direction.step > 0 and other[a.at] - r[a.at] - r[a.size] or r[a.at] - other[a.at] - other[a.size]
      gap = shares and math.max(0, gap) or 0
      local distance = (middle(other, a) - middle(r, a)) ^ 2 + (middle(other, c) - middle(r, c)) ^ 2
      local better = not best or (shares and not best_shares)
      if best and shares == best_shares then
        better = gap < best_gap or (gap == best_gap and distance < best_distance)
      end
      if better then best, best_shares, best_gap, best_distance = other, shares, gap, distance end
    end
  end
  return best
end

-- The room a window can fill: the largest rectangle of cells that no other
-- window is on. One that covers more of the cells it has now comes first, so a
-- window with room around it grows where it is, and one that lies on others
-- goes to the hole they leave. Nil when there is none, or it fills it already.
function M.fill(g, r, others)
  local taken = {}
  for y = 0, g.rows - 1 do taken[y] = {} end
  for _, other in ipairs(others) do
    for y = math.max(0, other.y), math.min(g.rows, other.y + other.h) - 1 do
      for x = math.max(0, other.x), math.min(g.cols, other.x + other.w) - 1 do taken[y][x] = true end
    end
  end

  local best, best_covers
  local function try(x, y, w, h)
    if w < g.least_w or h < g.least_h then return end
    local covers = math.max(0, math.min(x + w, r.x + r.w) - math.max(x, r.x)) * math.max(0, math.min(y + h, r.y + r.h) - math.max(y, r.y))
    local better = not best or covers > best_covers
    if best and covers == best_covers then
      local area, best_area = w * h, best.w * best.h
      better = area > best_area or (area == best_area and (y < best.y or (y == best.y and x < best.x)))
    end
    if better then best, best_covers = { x = x, y = y, w = w, h = h }, covers end
  end

  -- Every run of columns that are free in all the rows from one to another.
  for top = 0, g.rows - 1 do
    local free = {}
    for x = 0, g.cols - 1 do free[x] = true end
    for bottom = top, g.rows - 1 do
      local start
      for x = 0, g.cols do
        free[x] = x < g.cols and free[x] and not taken[bottom][x]
        if free[x] and not start then start = x end
        if not free[x] and start then
          try(start, top, x - start, bottom - top + 1)
          start = nil
        end
      end
    end
  end
  if not best or same(best, r) then return nil end
  return best
end

-- Cuts a rect in two. Gives the half on one side, the rest, and the side that
-- was taken: the other way round when it is too small to be cut as asked. Nil
-- when it is too small either way.
function M.split(g, whole, side)
  for _, taken in ipairs({ side, ACROSS[side] }) do
    local direction = DIRECTIONS[taken]
    local a = direction.axis
    if whole[a.size] >= 2 * g[a.least] then
      local mine, theirs = copy(whole), copy(whole)
      mine[a.size] = math.floor(whole[a.size] / 2)
      theirs[a.size] = whole[a.size] - mine[a.size]
      if direction.step > 0 then mine[a.at] = whole[a.at] + theirs[a.size] else theirs[a.at] = whole[a.at] + mine[a.size] end
      return mine, theirs, taken
    end
  end
end

-- A spot is half of a window: { beside, side }. This is the spot an arrow leads
-- to from another one: the far side of the same window first, then the near
-- side of the next window that way that can be cut, and nil past the last. The
-- rects are the windows as they were before the first press, each with its key.
function M.next_spot(g, rects, key, spot, name)
  local by_key = {}
  for _, r in ipairs(rects) do by_key[r.key] = r end
  local a = DIRECTIONS[name].axis
  local beside = spot and by_key[spot.beside]
  if beside and spot.side ~= name and beside[a.size] >= 2 * g[a.least] then return { beside = spot.beside, side = name } end

  local from, passed = beside or by_key[key], { [key] = true }
  if spot then passed[spot.beside] = true end
  while from do
    local others = {}
    for _, r in ipairs(rects) do
      if not passed[r.key] then others[#others + 1] = r end
    end
    from = M.nearest(from, others, name)
    if from and M.split(g, from, OPPOSITE[name]) then return { beside = from.key, side = OPPOSITE[name] } end
    if from then passed[from.key] = true end
  end
end

-- Hyprland does not say when a floating window is dragged, sized or let go of.
-- So the window is looked at again and again, and this tells what happened in
-- between: "hold" while it is held, "drop" when it is let go of, nothing else.
-- A window is held when its edges move along with the pointer. One that changes
-- any other way was placed by its app, by Omarchy or by this plugin.
--
-- down is whether a mouse button is: true, false, or nil when that is not
-- known. Then a held window counts as let go of when the pointer leaves
-- without it, or when both have come to rest. state.before is the box the
-- window last rested on, state.box where it is now.
local WITH_POINTER, LEFT_BEHIND, AT_REST = 3, 4, 250

local function follows(old, new, dx, dy)
  if dx == 0 and dy == 0 then return false end
  local moved = false
  local function along(change, pointer)
    if change == 0 then return true end
    moved = true
    return math.abs(change - pointer) <= WITH_POINTER
  end
  return along(new.x - old.x, dx) and along(new.x + new.w - old.x - old.w, dx)
    and along(new.y - old.y, dy) and along(new.y + new.h - old.y - old.h, dy) and moved
end

function M.watch(state, box, cursor, down, elapsed)
  if not state then return { box = copy(box), cursor = { x = cursor.x, y = cursor.y }, held = false } end
  local dx, dy = cursor.x - state.cursor.x, cursor.y - state.cursor.y
  local changed = not same(box, state.box)
  local what

  if not state.held then
    if not changed then
      state.before = copy(box)
    elseif down ~= false and follows(state.box, box, dx, dy) then
      state.held, state.before, state.still, state.apart = true, state.before or state.box, 0, 0
      what = "hold"
    elseif down ~= true then
      -- Placed by something else: where it rested before says nothing now.
      state.before = nil
    end
  else
    what = "hold"
    if down == false then
      what = "drop"
    elseif changed then
      state.still, state.apart = 0, 0
    elseif down == nil then
      if math.abs(dx) + math.abs(dy) >= 2 then
        state.apart = state.apart + 1
      else
        state.still = state.still + elapsed
      end
      if state.apart >= LEFT_BEHIND or state.still >= AT_REST then what = "drop" end
    end
    if what == "drop" then state.held = false end
  end

  state.box, state.cursor = copy(box), { x = cursor.x, y = cursor.y }
  return state, what
end

-- ------------------------------------------------------------- the settings

M.MAX_COLUMNS, M.MAX_ROWS, M.MAX_PADDING = 40, 40, 60

local function clamp(value, low, high, fallback)
  value = tonumber(value)
  if not value then return fallback end
  return math.max(low, math.min(high, math.floor(value + 0.5)))
end

function M.parse(text)
  local found = {}
  for key, value in tostring(text or ""):gmatch("([%a]+)%s*=%s*([%w]+)") do found[key] = value end
  return {
    enabled = found.enabled == "true",
    columns = clamp(found.columns, 1, M.MAX_COLUMNS, 3),
    rows = clamp(found.rows, 1, M.MAX_ROWS, 2),
    padding = clamp(found.padding, 0, M.MAX_PADDING, 10),
  }
end

function M.format(settings)
  return string.format("enabled=%s\ncolumns=%d\nrows=%d\npadding=%d\n",
    tostring(settings.enabled), settings.columns, settings.rows, settings.padding)
end

-- A screen that is turned off or unplugged takes its grid with it: Hyprland
-- puts its workspaces on another screen, where the windows get the grid of
-- that one. So the place a window had is kept, counted from the corner of its
-- screen, and the window goes back to it when its workspace comes home. A
-- screen that sleeps may be gone for no more than a moment as it wakes.
--
-- A line for each window: its address, the screen by name and size, the box.
function M.parse_kept(text)
  local kept = {}
  for line in tostring(text or ""):gmatch("[^\n]+") do
    local address, screen, rest = line:match("^(%S+) (%S+) (.+)$")
    local n = {}
    for number in (rest or ""):gmatch("%-?%d+") do n[#n + 1] = tonumber(number) end
    if address and #n == 6 then kept[address] = { screen = screen, sw = n[1], sh = n[2], x = n[3], y = n[4], w = n[5], h = n[6] } end
  end
  return kept
end

function M.format_kept(kept)
  local lines = {}
  for address, k in pairs(kept) do
    lines[#lines + 1] = string.format("%s %s %d %d %d %d %d %d\n", address, k.screen, round(k.sw), round(k.sh), round(k.x), round(k.y), round(k.w), round(k.h))
  end
  table.sort(lines)
  return table.concat(lines)
end

-- ----------------------------------------------------------------- Hyprland

local settings

local function config_path()
  return (os.getenv("XDG_CONFIG_HOME") or os.getenv("HOME") .. "/.config") .. "/omarchy/window-grid.conf"
end

local function load_settings()
  local file = io.open(config_path(), "r")
  local text = file and file:read("*a")
  if file then file:close() end
  return M.parse(text)
end

local function save_settings()
  local file = io.open(config_path(), "w")
  if not file then return false end
  file:write(M.format(settings))
  file:close()
  return true
end

-- Omarchy's floating mode puts this tag on every ordinary window it floats, and
-- not on dialogs or on apps that float by a rule of their own. Those keep their
-- size, so only tagged windows are grid windows.
local GRID_TAG = "omarchy-mode-floated"
-- The windows mg.named-workspaces gives a title bar.
local NAMED_TAG = "mg-named"
-- Omarchy places a window a moment after an event; the grid comes after that.
local SETTLE = 50

-- A tag a rule gave is listed with a star after it.
local function has_tag(window, name)
  for _, tag in ipairs(type(window.tags) == "table" and window.tags or {}) do
    if tag == name or tag == name .. "*" then return true end
  end
  return false
end

-- A screen by its name, its corner and its size, the way it is turned, and
-- the room windows have on it without the bar, counted from its corner.
local function screen_of(monitor)
  if not monitor or not monitor.width or not monitor.height then return nil end
  local scale = monitor.scale or 1
  local w, h = round(monitor.width / scale), round(monitor.height / scale)
  if (monitor.transform or 0) % 2 == 1 then w, h = h, w end
  local reserved = type(monitor.reserved) == "table" and monitor.reserved or {}
  local left, top = reserved.left or 0, reserved.top or 0
  local room = { x = left, y = top, w = w - left - (reserved.right or 0), h = h - top - (reserved.bottom or 0) }
  return { name = monitor.name, x = monitor.x or 0, y = monitor.y or 0, w = w, h = h, room = room.w > 0 and room.h > 0 and room or nil }
end

-- That room, where it is.
local function room_of(monitor)
  local screen = screen_of(monitor)
  local room = screen and screen.room
  return room and { x = screen.x + room.x, y = screen.y + room.y, w = room.w, h = room.h }
end

local function grid_of(window)
  local room = room_of(window.monitor or (window.workspace and window.workspace.monitor))
  return room and M.grid(settings.columns, settings.rows, settings.padding, room)
end

local function is_grid(window)
  if not settings.enabled or not window or not window.address then return false end
  if not window.floating or window.mapped == false or window.hidden or window.pinned or (window.fullscreen or 0) ~= 0 then return false end
  -- Special workspaces, such as the scratchpad, have an id below 1.
  local id = window.workspace and window.workspace.id
  if not id or id < 1 or not has_tag(window, GRID_TAG) then return false end
  return grid_of(window) ~= nil
end

-- A title bar is part of its window but above where the window says it is.
local function bar_of(window)
  if not (hl.plugin and hl.plugin.hyprbars) or not has_tag(window, NAMED_TAG) then return 0 end
  return tonumber(hl.get_config("plugin.hyprbars.bar_height")) or 0
end

local function box_of(window)
  local bar = bar_of(window)
  return { x = window.at.x, y = window.at.y - bar, w = window.size.x, h = window.size.y + bar }
end

-- The size first: a window may be sized about its middle, and the move then
-- puts it right either way.
local function place(window, box)
  if same(box_of(window), box) then return end
  local selector, bar = "address:" .. window.address, bar_of(window)
  hl.dispatch(hl.dsp.window.resize({ x = box.w, y = box.h - bar, relative = false, window = selector }))
  hl.dispatch(hl.dsp.window.move({ x = box.x, y = box.y + bar, relative = false, window = selector }))
end

-- The cells of every grid window on a workspace, but for one.
local function rects_of(id, g, but)
  local rects = {}
  for _, window in ipairs(hl.get_windows()) do
    if window.address ~= but and is_grid(window) and window.workspace.id == id then
      local r = M.cells(g, box_of(window))
      r.key = window.address
      rects[#rects + 1] = r
    end
  end
  return rects
end

local function snap(window)
  if not is_grid(window) then return end
  local g = grid_of(window)
  place(window, M.box(g, M.cells(g, box_of(window))))
end

-- The window that is looked at for a drag, and what is known of it (M.watch).
local watched, state

-- The screen each grid window was last seen on, the cells each one brings
-- along to a screen it has just come to, and the places that are kept
-- (M.parse_kept). The first two are lost when Hyprland reads its config
-- again, which a screen that is plugged in brings about. What is kept must
-- not be, so it is in a file: in the folder of this run of Hyprland, as
-- another run has other addresses.
local seen, coming, kept = {}, {}, {}

local function kept_path()
  local runtime, instance = os.getenv("XDG_RUNTIME_DIR"), os.getenv("HYPRLAND_INSTANCE_SIGNATURE")
  return runtime and instance and runtime .. "/hypr/" .. instance .. "/mg-window-grid"
end

local function load_kept()
  local path = kept_path()
  local file = path and io.open(path, "r")
  local text = file and file:read("*a")
  if file then file:close() end
  return M.parse_kept(text)
end

local function save_kept()
  local path = kept_path()
  local file = path and io.open(path, "w")
  if not file then return end
  file:write(M.format_kept(kept))
  file:close()
end

-- A window gives up the place that is kept for it.
local function give_up(address)
  if not kept[address] then return end
  kept[address] = nil
  save_kept()
end

-- A screen that is going away is still listed while its workspaces are taken
-- from it, but it is off by then.
local function is_there(name)
  for _, monitor in ipairs(hl.get_monitors()) do
    if monitor.name == name then return monitor.enabled ~= false end
  end
  return false
end

-- A workspace has come to another screen, and Hyprland has moved its windows
-- as far from the corner of that one as they were from the corner of their
-- own. Nothing else has touched them yet, so where a window is now tells the
-- place it had. It brings its cells along: every screen has as many. And when
-- its screen is gone, the place is kept. A window that is away already keeps
-- the place it first left. True when one is kept.
local function leave(window)
  local from, to = seen[window.address], screen_of(window.monitor)
  if not to or not to.name or not is_grid(window) then return false end
  seen[window.address] = to
  if not from or from.name == to.name or not from.room then return false end
  local box = box_of(window)
  box.x, box.y = box.x - to.x, box.y - to.y
  coming[window.address] = M.cells(M.grid(settings.columns, settings.rows, settings.padding, from.room), box)
  if kept[window.address] or is_there(from.name) then return false end
  kept[window.address] = { screen = from.name, sw = from.w, sh = from.h, x = box.x, y = box.y, w = box.w, h = box.h }
  return true
end

-- The place that is kept for a window on the screen it is on now, and no
-- longer after this. None when another screen of that name came in its place.
local function home_of(window)
  local k, screen = kept[window.address], seen[window.address]
  if not k or k.screen ~= screen.name then return nil end
  give_up(window.address)
  if k.sw ~= screen.w or k.sh ~= screen.h then return nil end
  return { x = screen.x + k.x, y = screen.y + k.y, w = k.w, h = k.h }
end

-- A window that has just become a grid window goes onto the lines, and off
-- any window it would cover exactly. One that is on its lines already stays,
-- unless it has only just opened. One that is held is left to the hand that
-- holds it: it lands when it is let go of. One that came to another screen
-- with its workspace takes the cells it had, and one that came back to its
-- own screen goes where it was.
local function settle(window, opened)
  if not is_grid(window) then return end
  seen[window.address] = screen_of(window.monitor)
  local brought = coming[window.address]
  coming[window.address] = nil
  if watched == window.address and state and state.held then return end
  local home = not opened and home_of(window)
  if home then return place(window, home) end
  local g, box = grid_of(window), box_of(window)
  if brought and not opened then return place(window, M.box(g, M.fit(g, brought))) end
  local r = M.cells(g, box)
  if not opened and same(M.box(g, r), box) then return end
  place(window, M.box(g, M.aside(g, r, rects_of(window.workspace.id, g, window.address))))
end

-- A window may not be changed from inside an event, and is read anew after it.
local function later(window, opened)
  if not window or not window.address then return end
  local selector = "address:" .. window.address
  hl.timer(function() settle(hl.get_window(selector), opened) end, { type = "oneshot", timeout = SETTLE })
end

-- Hyprland cannot be asked whether a mouse button is down. So two keys that
-- let everything through note each press and release. This is true while one
-- is down, false once right after it came up, and otherwise not known: a drag
-- by a title bar never gets as far as a key.
local BUTTONS = { "mouse:272", "mouse:273" }
local down_now, came_up = {}, false
local function button()
  if next(down_now) then return true end
  if came_up then
    came_up = false
    return false
  end
  return nil
end

local function note_buttons()
  down_now, came_up = {}, false
  for _, name in ipairs(BUTTONS) do
    local through = { ignore_mods = true, non_consuming = true, transparent = true }
    hl.bind(name, function() down_now[name] = true end, through)
    hl.bind(name, function()
      down_now[name] = nil
      came_up = true
    end, { release = true, ignore_mods = true, non_consuming = true, transparent = true })
  end
end

-- The shell draws the highlight (Landing.qml). It is told only of changes.
local shown = "hide"
local function show(text)
  if text == shown then return end
  shown = text
  hl.dispatch(hl.dsp.event("mg.window-grid " .. text))
end

-- Where a window will be, in its screen's own coordinates.
local function highlight(window, box)
  local monitor = window.monitor
  if not monitor or not monitor.name then return show("hide") end
  show(string.format("%s %d %d %d %d", monitor.name, round(box.x - (monitor.x or 0)), round(box.y - (monitor.y or 0)), round(box.w), round(box.h)))
end

-- The focused window is looked at ten times a second, and forty while it is
-- held, for the highlight to keep up with it.
local SLOW, FAST = 100, 25
local slow, fast
-- Which of the two runs: "held", "idle" or "off". They are only turned on and
-- off when that changes, and not from every look.
local pacing

local function pace(held)
  local wanted = not settings.enabled and "off" or held and "held" or "idle"
  if wanted == pacing then return end
  pacing = wanted
  if fast then fast:set_enabled(wanted == "held") end
  if slow then slow:set_enabled(wanted == "idle") end
end

local function forget()
  watched, state = nil, nil
  pace(false)
  show("hide")
end

local function look(elapsed)
  local down = button()
  local window = hl.get_active_window()
  local cursor = hl.get_cursor_pos()
  if not window or not cursor or not is_grid(window) then return forget() end
  if watched ~= window.address then
    forget()
    watched = window.address
  end
  local what
  state, what = M.watch(state, box_of(window), cursor, down, elapsed)
  if not what then return end
  local g = grid_of(window)
  local landing = M.box(g, M.drop(g, state.before, state.box))
  if what == "hold" then
    pace(true)
    highlight(window, landing)
  else
    pace(false)
    show("hide")
    place(window, landing)
  end
end

-- An error in a timer shows on the screen every time it goes off. So the first
-- one stops the looking, and shows once. A new grid starts it again.
local function look_safely(elapsed)
  local ok, problem = pcall(look, elapsed)
  if ok then return end
  watched, state, pacing = nil, nil, "off"
  if fast then fast:set_enabled(false) end
  if slow then slow:set_enabled(false) end
  pcall(show, "hide")
  error("window grid stopped watching: " .. tostring(problem), 0)
end

local function start_watching()
  slow = slow or hl.timer(function() look_safely(SLOW) end, { type = "repeat", timeout = SLOW })
  fast = fast or hl.timer(function() look_safely(FAST) end, { type = "repeat", timeout = FAST })
  pacing = nil
  forget()
end

-- Used by the selector: mg_window_grid.set(3, 2, 10), mg_window_grid.off()
function M.set(columns, rows, padding)
  settings = {
    enabled = true,
    columns = clamp(columns, 1, M.MAX_COLUMNS, settings.columns),
    rows = clamp(rows, 1, M.MAX_ROWS, settings.rows),
    padding = clamp(padding, 0, M.MAX_PADDING, settings.padding),
  }
  save_settings()
  -- The places that are kept were on the lines of the grid before this one.
  coming, kept = {}, {}
  save_kept()
  for _, window in ipairs(hl.get_windows()) do snap(window) end
  start_watching()
end

-- Windows stay where they are.
function M.off()
  settings.enabled = false
  save_settings()
  forget()
end

-- What a key does on a grid window, and what it does on any other window, or
-- with the grid off: that is what the key did before it was taken.
local function on_window(change, otherwise)
  return function()
    local window = hl.get_active_window()
    if window and is_grid(window) then return change(window, grid_of(window)) end
    local asked = otherwise and otherwise(window)
    if asked then hl.dispatch(asked) end
  end
end

-- Puts a window on other cells, when there are any to go to.
local function to_cells(window, g, r)
  if r then place(window, M.box(g, r)) end
end

local function cells_of(window, g) return M.cells(g, box_of(window)) end

local HELD_KEYS = {
  SUPER = { "Super_L", "Super_R" }, CTRL = { "Control_L", "Control_R" },
  SHIFT = { "Shift_L", "Shift_R" }, ALT = { "Alt_L", "Alt_R", "Meta_L", "Meta_R" },
}

-- A walk with the split keys that is still going on: the windows as they were
-- at the first press, the spot the focused one is on, and the cells it has.
local session

local function put_back(ended, key)
  local window, r = hl.get_window("address:" .. key), ended.start[key]
  if window and r then place(window, M.box(ended.g, r)) end
end

-- The keys are let go of, or the walk is taken back.
local function finish(undo)
  local ended = session
  if not ended then return end
  session = nil
  -- Not from inside one of them.
  hl.timer(function() for _, bind in ipairs(ended.binds) do bind:remove() end end, { type = "oneshot", timeout = 1 })
  if not undo then return end
  if ended.spot then put_back(ended, ended.spot.beside) end
  put_back(ended, ended.key)
end

-- The focused window goes beside another one, which is cut in two for it. Each
-- press of an arrow goes one spot on, and the window that was cut before gets
-- its whole place back. Past the last one the key does what it did before.
-- Only ever the focused window and the one beside it are somewhere new, so Esc
-- can put both back for as long as the keys are held.
local function split(mods, name, otherwise)
  local window = hl.get_active_window()
  if not window or not is_grid(window) then
    finish()
    if window then hl.dispatch(otherwise) end
    return
  end
  local key, id = window.address, window.workspace.id

  -- Moved by hand since the last press, or another window: a new walk. The
  -- cells are compared, as an app may not take the very size it was given.
  if session and (session.key ~= key or session.id ~= id or not same(M.cells(session.g, box_of(window)), session.mine)) then finish() end
  if not session then
    local g = grid_of(window)
    session = { key = key, id = id, g = g, rects = rects_of(id, g), start = {}, mine = M.cells(g, box_of(window)), binds = {} }
    for _, r in ipairs(session.rects) do session.start[r.key] = r end
    for mod in mods:gmatch("%a+") do
      for _, held in ipairs(HELD_KEYS[mod:upper()] or {}) do
        table.insert(session.binds, hl.bind(held, function() finish() end,
          { release = true, ignore_mods = true, non_consuming = true, transparent = true }))
      end
    end
    table.insert(session.binds, hl.bind(mods .. " + Escape", function() finish(true) end))
  end

  local spot = M.next_spot(session.g, session.rects, key, session.spot, name)
  local before = session.spot
  if before and (not spot or spot.beside ~= before.beside) then put_back(session, before.beside) end
  if not spot then
    finish()
    return hl.dispatch(otherwise)
  end
  local mine, theirs = M.split(session.g, session.start[spot.beside], spot.side)
  local beside = hl.get_window("address:" .. spot.beside)
  if beside then place(beside, M.box(session.g, theirs)) end
  place(window, M.box(session.g, mine))
  session.spot, session.mine = spot, mine
end

-- Hyprland only unbinds keys that are written in the same order.
local function unbind_any_order(mods, key)
  local names = {}
  for name in mods:gmatch("%a+") do table.insert(names, name) end
  local function go(chosen, left)
    if #left == 0 then return hl.unbind(chosen .. key) end
    for i, name in ipairs(left) do
      local rest = { table.unpack(left) }
      table.remove(rest, i)
      go(chosen .. name .. " + ", rest)
    end
  end
  go("", names)
end

local ARROWS = { l = { "LEFT", "left" }, r = { "RIGHT", "right" }, u = { "UP", "up" }, d = { "DOWN", "down" } }
-- How far a window off the grid goes, in pixels. Right and up are larger there too.
local NUDGE = 80
local MOVES = { l = { -NUDGE, 0 }, r = { NUDGE, 0 }, u = { 0, -NUDGE }, d = { 0, NUDGE } }
local SIZES = { l = { -NUDGE, 0 }, r = { NUDGE, 0 }, u = { 0, NUDGE }, d = { 0, -NUDGE } }

-- Any key can be another, or false for none. Focus stays on the Super+arrows
-- Omarchy has, unless it is given.
function M.setup(options)
  options = options or {}
  -- The same keys, in whatever order and case they are written.
  local function keys_of(text)
    local names = {}
    for name in tostring(text):gmatch("[%w_]+") do names[#names + 1] = name:upper() end
    table.sort(names)
    return table.concat(names, "+")
  end
  -- A key that was given wins over the usual key of another, which then has none.
  local function key(name, usual)
    if options[name] ~= nil then return options[name] end
    for _, given in pairs(options) do
      if type(given) == "string" and keys_of(given) == keys_of(usual) then return false end
    end
    return usual
  end
  local function arrows(mods, description, action)
    if not mods then return end
    for name, arrow in pairs(ARROWS) do
      unbind_any_order(mods, arrow[1])
      o.bind(mods .. " + " .. arrow[1], description .. " " .. arrow[2], action(name), { repeating = true })
    end
  end

  settings = load_settings()
  seen, coming, kept = {}, {}, load_kept()

  -- An address that is kept and opens again is another window's now.
  hl.on("window.open", function(window)
    if window and window.address then
      coming[window.address] = nil
      give_up(window.address)
    end
    later(window, true)
  end)
  hl.on("window.update_state", function(window, changes)
    if changes and changes.float == true then later(window) end
  end)
  hl.on("window.fullscreen", function(window) later(window) end)
  -- A window that is taken to another workspace has left its place.
  hl.on("window.move_to_workspace", function(window)
    if window and window.address then
      coming[window.address] = nil
      give_up(window.address)
    end
    later(window)
  end)
  hl.on("workspace.move_to_monitor", function(workspace)
    -- Without a workspace to go by, no window is touched.
    local kind = type(workspace)
    local id = (kind == "table" or kind == "userdata") and workspace.id
    if not id then return end
    local more = false
    for _, window in ipairs(hl.get_windows()) do
      if window.workspace and window.workspace.id == id then
        more = leave(window) or more
        later(window)
      end
    end
    if more then save_kept() end
  end)
  -- After a reload: the windows are seen where they are, and one that came
  -- back to its screen while nothing was looking goes where it was. A place
  -- whose window has closed is no longer kept.
  hl.timer(function()
    local open = {}
    for _, window in ipairs(hl.get_windows()) do
      open[window.address] = true
      if is_grid(window) then
        seen[window.address] = seen[window.address] or screen_of(window.monitor)
        if kept[window.address] then settle(window) end
      end
    end
    for address in pairs(kept) do
      if not open[address] then give_up(address) end
    end
  end, { type = "oneshot", timeout = SETTLE })

  note_buttons()
  if settings.enabled then start_watching() end

  local selector, float, fill = key("selector", "SUPER + T"), key("float", "SUPER + ALT + T"), key("fill", "SUPER + SHIFT + RETURN")
  if selector then o.rebind(selector, "Window grid", { panel = "mg.window-grid" }) end
  if float then o.rebind(float, "Toggle window floating/tiling", hl.dsp.window.float({ action = "toggle" })) end
  arrows(key("focus", false), "Focus window", function(name) return hl.dsp.focus({ direction = name }) end)

  arrows(key("move", "SUPER + CTRL"), "Move window", function(name)
    return on_window(function(window, g) to_cells(window, g, M.shift(g, cells_of(window, g), name)) end, function(window)
      if not window then return end
      if not window.floating then return hl.dsp.window.swap({ direction = name }) end
      return hl.dsp.window.move({ x = MOVES[name][1], y = MOVES[name][2], relative = true })
    end)
  end)
  arrows(key("resize", "SUPER + SHIFT"), "Resize window", function(name)
    return on_window(function(window, g) to_cells(window, g, M.resize(g, cells_of(window, g), name)) end, function(window)
      return window and hl.dsp.window.resize({ x = SIZES[name][1], y = SIZES[name][2], relative = true })
    end)
  end)
  -- The two windows trade their cells.
  arrows(key("swap", "SUPER + ALT"), "Swap window", function(name)
    return on_window(function(window, g)
      local mine = cells_of(window, g)
      local other = M.nearest(mine, rects_of(window.workspace.id, g, window.address), name)
      local other_window = other and hl.get_window("address:" .. other.key)
      if not other_window then return end
      place(window, M.box(g, other))
      place(other_window, M.box(g, mine))
    end, function(window)
      return window and hl.dsp.window.move({ into_group = name })
    end)
  end)
  local place_keys = key("place", "SUPER + CTRL + SHIFT")
  arrows(place_keys, "Place window", function(name)
    local monitors = o.workspaces and o.workspaces.move_window_to_monitor
    local otherwise = monitors and monitors(name) or hl.dsp.window.move({ monitor = name })
    return function() split(place_keys, name, otherwise) end
  end)
  if fill then
    o.rebind(fill, "Fill the free room", on_window(function(window, g)
      to_cells(window, g, M.fill(g, cells_of(window, g), rects_of(window.workspace.id, g, window.address)))
    end, function()
      return hl.dsp.exec_cmd("omarchy-launch-browser")
    end))
  end

  _G.mg_window_grid = M
  return M
end

return M
