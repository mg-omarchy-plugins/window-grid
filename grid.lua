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
local DIRECTIONS = {
  l = { axis = AXES.x, step = -1 }, r = { axis = AXES.x, step = 1 },
  u = { axis = AXES.y, step = -1 }, d = { axis = AXES.y, step = 1 },
}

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
-- size in cells, so that it does not lose a cell to a line it came close to.
local MOVED_ONLY = 2
function M.drop(g, before, after)
  if math.abs(after.w - before.w) > MOVED_ONLY or math.abs(after.h - before.h) > MOVED_ONLY then return M.cells(g, after) end
  local r = M.cells(g, before)
  for _, a in pairs(AXES) do
    r[a.at] = math.max(0, math.min(g[a.max] - r[a.size], nearest_line(g, a, after[a.at] - g.half)))
  end
  return r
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

-- Used by the selector: mg_window_grid.set(3, 2, 10), mg_window_grid.off()
function M.set(columns, rows, padding)
  settings = {
    enabled = true,
    columns = clamp(columns, 1, M.MAX_COLUMNS, settings.columns),
    rows = clamp(rows, 1, M.MAX_ROWS, settings.rows),
    padding = clamp(padding, 0, M.MAX_PADDING, settings.padding),
  }
  save_settings()
end

function M.off()
  settings.enabled = false
  save_settings()
end

function M.setup(options)
  options = options or {}
  settings = load_settings()
  _G.mg_window_grid = M
  return M
end

return M
