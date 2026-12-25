-- A grid layout for Hyprland: windows cover whole cells, together always fill
-- the screen, and move and grow by cells.
--
-- At the end of ~/.config/hypr/hyprland.lua, after everything that sets gaps:
--   dofile(os.getenv("HOME") .. "/.config/omarchy/plugins/mg.window-grid/grid.lua").setup()
--
-- The first half is plain logic, tested without Hyprland (tests/grid_test.lua).
-- A rect is { x, y, w, h } in cells, counted from 0. A board holds the size of
-- the grid, the rects by window address, and the order they came in.

local M = {}

-- ---------------------------------------------------------------- the board

local AXES = {
  x = { at = "x", size = "w", cross = "y", breadth = "h", max = "cols", least = "least_w" },
  y = { at = "y", size = "h", cross = "x", breadth = "w", max = "rows", least = "least_h" },
}
local DIRECTIONS = {
  l = { axis = AXES.x, step = -1 }, r = { axis = AXES.x, step = 1 },
  u = { axis = AXES.y, step = -1 }, d = { axis = AXES.y, step = 1 },
}

-- least_w and least_h are the fewest cells a window is made to have, for grids
-- with cells too small to use on their own.
function M.board(cols, rows, least_w, least_h)
  return { cols = cols, rows = rows, least_w = least_w or 1, least_h = least_h or 1, rects = {}, order = {} }
end

-- How many cells it takes to show some pixels of window beside the padding.
function M.least(pixels, padding, full, count)
  return math.max(1, math.min(count, math.ceil((pixels + padding) * count / full)))
end

function M.copy(board)
  local next = M.board(board.cols, board.rows, board.least_w, board.least_h)
  for i, key in ipairs(board.order) do
    local r = board.rects[key]
    next.order[i] = key
    next.rects[key] = { x = r.x, y = r.y, w = r.w, h = r.h }
  end
  return next
end

local OPPOSITE = { l = "r", r = "l", u = "d", d = "u" }

local function overlap(a, b)
  return a.x < b.x + b.w and b.x < a.x + a.w and a.y < b.y + b.h and b.y < a.y + a.h
end

local function inside(board, r)
  return r.x >= 0 and r.y >= 0 and r.w >= 1 and r.h >= 1 and r.x + r.w <= board.cols and r.y + r.h <= board.rows
end

local function is_free(board, r)
  if not inside(board, r) then return false end
  for _, key in ipairs(board.order) do
    if overlap(board.rects[key], r) then return false end
  end
  return true
end

-- Puts a window on cells of its own. False when they are taken.
function M.put(board, key, r)
  if board.rects[key] or not is_free(board, r) then return false end
  board.rects[key] = { x = r.x, y = r.y, w = r.w, h = r.h }
  table.insert(board.order, key)
  return true
end

function M.remove(board, key)
  board.rects[key] = nil
  for i, other in ipairs(board.order) do
    if other == key then table.remove(board.order, i) break end
  end
end

local function first_free(board)
  for y = 0, board.rows - 1 do
    for x = 0, board.cols - 1 do
      if is_free(board, { x = x, y = y, w = 1, h = 1 }) then return { x = x, y = y, w = 1, h = 1 } end
    end
  end
end

-- The strip of cells right outside one side of a rect.
local function strip(r, direction)
  local a = direction.axis
  local s = { x = r.x, y = r.y, w = r.w, h = r.h }
  s[a.at] = direction.step > 0 and r[a.at] + r[a.size] or r[a.at] - 1
  s[a.size] = 1
  return s
end

local function extend(r, direction, by)
  local a = direction.axis
  r[a.size] = r[a.size] + by
  if direction.step < 0 then r[a.at] = r[a.at] - by end
end

-- When everything along one side of a gap fits that side exactly, all of it
-- grows into the gap together, so that the rest stays as it was.
local function close_gap(board, gap)
  for _, name in ipairs({ "l", "r", "u", "d" }) do
    local direction = DIRECTIONS[name]
    local a = direction.axis
    local covered, growing, fits = 0, {}, true
    local side = strip(gap, direction)
    for _, key in ipairs(board.order) do
      local r = board.rects[key]
      if overlap(r, side) then
        if r[a.cross] < gap[a.cross] or r[a.cross] + r[a.breadth] > gap[a.cross] + gap[a.breadth] then fits = false end
        covered = covered + r[a.breadth]
        table.insert(growing, r)
      end
    end
    if fits and covered == gap[a.breadth] then
      local back = { axis = a, step = -direction.step }
      for _, r in ipairs(growing) do extend(r, back, gap[a.size]) end
      return true
    end
  end
  return false
end

-- The first gap, as wide and then as high as it goes.
local function first_gap(board)
  local gap = first_free(board)
  if not gap then return nil end
  for _, size in ipairs({ "w", "h" }) do
    gap[size] = gap[size] + 1
    while is_free(board, gap) do gap[size] = gap[size] + 1 end
    gap[size] = gap[size] - 1
  end
  return gap
end

-- Stretches windows over the cells nobody has.
function M.fill(board)
  if #board.order == 0 then return end
  while true do
    local gap = first_gap(board)
    if not gap then return end

    if not close_gap(board, gap) then
      local grew = false
      for _, key in ipairs(board.order) do
        for _, name in ipairs({ "r", "l", "d", "u" }) do
          local r = board.rects[key]
          while is_free(board, strip(r, DIRECTIONS[name])) do
            extend(r, DIRECTIONS[name], 1)
            grew = true
          end
        end
      end
      if not grew then return end
    end
  end
end

local function splits(board, r, a) return r[a.size] >= 2 * board[a.least] end

-- Takes half of a rect, on one side, and gives that half.
local function halve(from, side)
  local direction = DIRECTIONS[side]
  local a = direction.axis
  local r = { x = from.x, y = from.y, w = from.w, h = from.h }
  r[a.size] = math.floor(from[a.size] / 2)
  from[a.size] = from[a.size] - r[a.size]
  if direction.step > 0 then r[a.at] = from[a.at] + from[a.size] else from[a.at] = from[a.at] + r[a.size] end
  return r
end

-- Finds room for a window: a gap, or else half of the one it opens beside, cut
-- across its longer side. With none, or one too small to share, it is half of
-- the largest. The aspect is a cell's width over its height. False when every
-- window is as small as they get.
function M.insert(board, key, aspect, beside)
  if #board.order == 0 then return M.put(board, key, { x = 0, y = 0, w = board.cols, h = board.rows }) end
  local gap = first_gap(board)
  if gap and gap.w >= board.least_w and gap.h >= board.least_h then
    M.put(board, key, gap)
    M.fill(board)
    return true
  end

  local function shares(r) return splits(board, r, AXES.x) or splits(board, r, AXES.y) end
  local from = beside and board.rects[beside]
  if not from or not shares(from) then
    from = nil
    for _, other in ipairs(board.order) do
      local r = board.rects[other]
      if shares(r) and (not from or r.w * r.h >= from.w * from.h) then from = r end
    end
  end
  if not from then return false end

  local wide = not splits(board, from, AXES.y) or (splits(board, from, AXES.x) and from.w * (aspect or 1) >= from.h)
  return M.put(board, key, halve(from, wide and "r" or "d"))
end

-- A spot is half of a window: the one beside it, and the side to take. The other
-- side is for windows too small to split that way. This is the spot at a point,
-- in cells: the side of the window there that the point is closest to.
function M.spot(board, x, y)
  x, y = math.max(0, math.min(board.cols - 0.001, x)), math.max(0, math.min(board.rows - 0.001, y))
  for _, key in ipairs(board.order) do
    local r = board.rects[key]
    if x >= r.x and x < r.x + r.w and y >= r.y and y < r.y + r.h then
      local across, down = (x - r.x) / r.w, (y - r.y) / r.h
      local side_x, side_y = across < 0.5 and "l" or "r", down < 0.5 and "u" or "d"
      if math.min(across, 1 - across) < math.min(down, 1 - down) then return { beside = key, side = side_x, other = side_y } end
      return { beside = key, side = side_y, other = side_x }
    end
  end
end

-- Puts a window on a spot, on a new board. Nil when there is no room, or else
-- also the side it took.
function M.land(board, key, spot)
  local next = M.copy(board)
  if #next.order == 0 then
    M.put(next, key, { x = 0, y = 0, w = next.cols, h = next.rows })
    return next
  end
  local from = spot and next.rects[spot.beside]
  if not from or next.rects[key] then return nil end
  for _, side in ipairs({ spot.side, spot.other }) do
    if splits(next, from, DIRECTIONS[side].axis) then
      M.put(next, key, halve(from, side))
      return next, side
    end
  end
end

-- The board without a window, for finding it another spot.
function M.without(board, key)
  local next = M.copy(board)
  M.remove(next, key)
  M.fill(next)
  return next
end

-- The spot an arrow leads to: the other side of the same window first, then the
-- near side of the next one. Nil at the edge of the screen.
function M.step(board, key, spot, name)
  local axis = DIRECTIONS[name].axis
  local landed, side = M.land(board, key, spot)
  if not landed or not side then return nil end
  local from = board.rects[spot.beside]
  local across = axis == AXES.x and "u" or "l"
  if side ~= name and splits(board, from, axis) then return { beside = spot.beside, side = name, other = side } end
  local seen = { [spot.beside] = true }
  local other = M.neighbor(landed, key, name)
  if other == spot.beside then other = M.neighbor(board, other, name) end
  while other and not seen[other] do
    local next = { beside = other, side = OPPOSITE[name], other = across }
    if M.land(board, key, next) then return next end
    seen[other] = true
    other = M.neighbor(board, other, name)
  end
end

function M.same(a, b)
  if #a.order ~= #b.order then return false end
  for key, r in pairs(a.rects) do
    local o = b.rects[key]
    if not o or o.x ~= r.x or o.y ~= r.y or o.w ~= r.w or o.h ~= r.h then return false end
  end
  return true
end

-- Moves the line a window ends (or starts) at by one cell, with all that
-- shares the line. Windows with no cell to give pass the push on.
local function move_line(board, a, key, at_end, step)
  local r = board.rects[key]
  local line = at_end and r[a.at] + r[a.size] or r[a.at]
  if line <= 0 or line >= board[a.max] then return false end

  local from, to = r[a.cross], r[a.cross] + r[a.breadth]
  local before, after, found = {}, {}, {}
  local grew = true
  while grew do
    grew = false
    for _, other in ipairs(board.order) do
      local o = board.rects[other]
      local ends, starts = o[a.at] + o[a.size] == line, o[a.at] == line
      if not found[other] and (ends or starts) and o[a.cross] < to and o[a.cross] + o[a.breadth] > from then
        found[other] = true
        table.insert(ends and before or after, other)
        from, to = math.min(from, o[a.cross]), math.max(to, o[a.cross] + o[a.breadth])
        grew = true
      end
    end
  end

  for _, other in ipairs(step > 0 and after or before) do
    if board.rects[other][a.size] <= board[a.least] and not move_line(board, a, other, step > 0, step) then return false end
  end
  for _, other in ipairs(before) do board.rects[other][a.size] = board.rects[other][a.size] + step end
  for _, other in ipairs(after) do
    board.rects[other][a.at] = board.rects[other][a.at] + step
    board.rects[other][a.size] = board.rects[other][a.size] - step
  end
  return true
end

-- An arrow moves the window's far edge that way: the right or lower one, or
-- the opposite one when that is at the edge of the screen. Gives the new board,
-- or nil when there is no room.
function M.resize(board, key, name)
  local direction = DIRECTIONS[name]
  local a = direction.axis
  local r = board.rects[key]
  if not r then return nil end
  local next = M.copy(board)
  local at_end = r[a.at] + r[a.size] < board[a.max]
  if r[a.size] <= board[a.least] and at_end == (direction.step < 0) then return nil end
  return move_line(next, a, key, at_end, direction.step) and next or nil
end

-- The window next to one, the nearest and then the one with the most in common.
function M.neighbor(board, key, name)
  local direction = DIRECTIONS[name]
  local a = direction.axis
  local r = board.rects[key]
  if not r then return nil end
  local best, best_distance, best_shared
  for _, other in ipairs(board.order) do
    local o = board.rects[other]
    local distance = direction.step > 0 and o[a.at] - (r[a.at] + r[a.size]) or r[a.at] - (o[a.at] + o[a.size])
    local shared = math.min(r[a.cross] + r[a.breadth], o[a.cross] + o[a.breadth]) - math.max(r[a.cross], o[a.cross])
    if other ~= key and distance >= 0 and shared > 0
        and (not best or distance < best_distance or (distance == best_distance and shared > best_shared)) then
      best, best_distance, best_shared = other, distance, shared
    end
  end
  return best
end

function M.swap(board, key, name)
  local other = M.neighbor(board, key, name)
  if not other then return nil end
  local next = M.copy(board)
  next.rects[key], next.rects[other] = next.rects[other], next.rects[key]
  return next
end

-- The cells a box on screen is closest to.
function M.snap(board, box, area)
  local function near(at, size, from, full, count)
    local first = math.floor((at - from) / full * count + 0.5)
    local last = math.floor((at + size - from) / full * count + 0.5)
    first = math.max(0, math.min(count - 1, first))
    return first, math.max(1, math.min(count, last) - first)
  end
  local r = {}
  r.x, r.w = near(box.x, box.w, area.x, area.w, board.cols)
  r.y, r.h = near(box.y, box.h, area.y, area.h, board.rows)
  return r
end

function M.box(board, r, area)
  local function edge(cell, from, full, count) return from + math.floor(full * cell / count + 0.5) end
  local x, y = edge(r.x, area.x, area.w, board.cols), edge(r.y, area.y, area.h, board.rows)
  return { x = x, y = y, w = edge(r.x + r.w, area.x, area.w, board.cols) - x, h = edge(r.y + r.h, area.y, area.h, board.rows) - y }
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

-- Where windows are, as text: the size of the grid, then a line for each window.
function M.format_places(places, columns, rows)
  local lines = {}
  for key, p in pairs(places) do
    table.insert(lines, string.format("%s %d %d %d %d %d\n", key, p.ws, p.x, p.y, p.w, p.h))
  end
  table.sort(lines)
  return string.format("%d %d\n", columns, rows) .. table.concat(lines)
end

-- Nothing when they were on a grid of another size.
function M.parse_places(text, columns, rows)
  local places = {}
  local size, rest = tostring(text or ""):match("^(%d+ %d+)\n(.*)$")
  if size ~= columns .. " " .. rows then return places end
  for key, ws, x, y, w, h in rest:gmatch("(%S+) (%-?%d+) (%d+) (%d+) (%d+) (%d+)\n") do
    places[key] = { ws = tonumber(ws), x = tonumber(x), y = tonumber(y), w = tonumber(w), h = tonumber(h) }
  end
  return places
end

-- ----------------------------------------------------------------- Hyprland

local NAME = "grid"
local LAYOUT = "lua:" .. NAME
local OVERFLOW = "mg-grid-overflow"

local settings
local original
-- Where each window is: { ws, x, y, w, h }. A config load starts all of this
-- anew, after Hyprland laid the windows out in its own way, so it is kept in a
-- file for as long as this Hyprland runs. Without one it is read back from where
-- the windows are.
local places = {}
local saved_places
-- After a load the windows come back one at a time, and the first ones stretch
-- over the rest. So the places from the file hold until all of them are back:
-- by workspace, { places, seen }.
local returning = {}
local read_back = {}
local cascade = 0
-- The room each workspace has, without the bar and the outer padding.
local areas = {}
-- Windows off the grid for now, floating or being dragged, with the places on
-- their workspace from before they left.
local away = {}
-- The window that was picked up last, for as long as it may be dragged.
local held
-- A move with the arrows that is still going on.
local session
local LEAST_WIDTH, LEAST_HEIGHT = 120, 80

local function new_board(ws)
  local s, area = settings, areas[ws]
  if not area then return M.board(s.columns, s.rows) end
  return M.board(s.columns, s.rows, M.least(LEAST_WIDTH, s.padding, area.w, s.columns), M.least(LEAST_HEIGHT, s.padding, area.h, s.rows))
end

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

local function places_path()
  local runtime, instance = os.getenv("XDG_RUNTIME_DIR"), os.getenv("HYPRLAND_INSTANCE_SIGNATURE")
  return runtime and instance and runtime .. "/hypr/" .. instance .. "/mg-window-grid"
end

local function load_places()
  local path = places_path()
  local file = path and io.open(path, "r")
  if not file then return {} end
  local text = file:read("*a")
  file:close()
  return M.parse_places(text, settings.columns, settings.rows)
end

local function await_return()
  returning = {}
  for key, place in pairs(places) do
    returning[place.ws] = returning[place.ws] or { places = {}, seen = 0 }
    returning[place.ws].places[key] = place
  end
end

-- Where the windows of a workspace were: from before the load while they are
-- still coming back, which ends with the last, a new one, or one that left.
local function places_for(ws, targets)
  local back = returning[ws]
  if not back then return places end
  local missing = 0
  for _ in pairs(back.places) do missing = missing + 1 end
  for _, target in ipairs(targets) do
    if not back.places[target.window.address] then
      returning[ws] = nil
      return places
    end
    missing = missing - 1
  end
  if missing <= 0 or #targets < back.seen then returning[ws] = nil end
  if #targets < back.seen then return places end
  back.seen = #targets
  return back.places
end

local function save_places()
  local text = M.format_places(places, settings.columns, settings.rows)
  if text == saved_places then return end
  local path = places_path()
  local file = path and io.open(path, "w")
  if not file then return end
  file:write(text)
  file:close()
  saved_places = text
end

-- A comfortable size in the middle, a step on from the last one.
local function middle(area)
  local w, h = math.min(1100, math.floor(area.w * 0.64)), math.min(760, math.floor(area.h * 0.68))
  local step = cascade * 36
  return { x = math.floor(area.x + (area.w - w) / 2 + step), y = math.floor(area.y + (area.h - h) / 2 + step), w = w, h = h }
end

-- A layout may not change windows while it runs, so this happens right after.
local function float_later(window, box)
  local selector = "address:" .. window.address
  hl.timer(function()
    local current = hl.get_window(selector)
    if not current or current.floating then return end
    hl.dispatch(hl.dsp.window.tag({ tag = "+" .. OVERFLOW, window = selector }))
    hl.dispatch(hl.dsp.window.float({ action = "on", window = selector }))
    hl.dispatch(hl.dsp.window.resize({ x = box.w, y = box.h, relative = false, window = selector }))
    hl.dispatch(hl.dsp.window.move({ x = box.x, y = box.y, relative = false, window = selector }))
    hl.dispatch(hl.dsp.window.alter_zorder({ mode = "top", window = selector }))
  end, { type = "oneshot", timeout = 1 })
end

local function remember(board, ws)
  for _, key in ipairs(board.order) do
    local r = board.rects[key]
    places[key] = { ws = ws, x = r.x, y = r.y, w = r.w, h = r.h }
  end
  save_places()
end

-- The window that was focused last, of those already on the board. A new one may
-- have the focus by now, or a launcher that opened it.
local function last_focused(board, targets)
  local last, age
  for _, target in ipairs(targets) do
    local key, id = target.window.address, target.window.focus_history_id
    if board.rects[key] and id and id >= 0 and (not age or id < age) then last, age = key, id end
  end
  return last
end

-- Keeps the places from before a window left, for when it is put right back.
local function note_away(ws, targets)
  local here, before = {}, {}
  for _, target in ipairs(targets) do
    here[target.window.address] = true
    away[target.window.address] = nil
  end
  for key, place in pairs(places) do
    if place.ws == ws and not away[key] then before[key] = place end
  end
  for key in pairs(before) do
    if not here[key] then away[key] = before end
  end
end

-- The spot under the pointer, on a board that fills an area.
local function spot_at(board, area, cursor)
  return M.spot(board, (cursor.x - area.x) / area.w * board.cols, (cursor.y - area.y) / area.h * board.rows)
end

local PUT_BACK = 12

local function moved(cursor)
  return math.abs(cursor.x - held.from.x) >= PUT_BACK or math.abs(cursor.y - held.from.y) >= PUT_BACK
end

-- The window that is let go of over this workspace, if one is, and the spot it
-- goes to. When it was hardly moved, everything goes back to where it was.
local function drop(ws, targets, board, area)
  if not held then return end
  local others = M.copy(board)
  local found
  for _, target in ipairs(targets) do
    local key = target.window.address
    if key == held.key then found = true
    elseif places[key] and places[key].ws == ws then M.put(others, key, places[key]) end
  end
  local cursor = found and hl.get_cursor_pos()
  if not cursor then return end
  if moved(cursor) then
    M.fill(others)
    return held.key, spot_at(others, area, cursor)
  end
  local before = held.before
  if not before or not before[held.key] or before[held.key].ws ~= ws then return end
  local count = 0
  for _ in pairs(before) do count = count + 1 end
  if count ~= #targets then return end
  for _, target in ipairs(targets) do
    if not before[target.window.address] then return end
  end
  return held.key, nil, before
end

local function recalculate(ctx)
  local targets = {}
  for _, target in ipairs(ctx.targets) do
    if target.window then table.insert(targets, target) end
  end
  if #targets == 0 then return end

  local area = ctx.area
  local ws = targets[1].window.workspace and targets[1].window.workspace.id or 0
  areas[ws] = { x = area.x, y = area.y, w = area.w, h = area.h }
  local board = new_board(ws)
  note_away(ws, targets)
  local dropped, spot, back = drop(ws, targets, board, area)

  -- A workspace can be given another number, which moves all of its windows.
  -- One that comes from elsewhere on its own is new here.
  local moved_from, renumbered = nil, true
  for _, target in ipairs(targets) do
    local place = target.window.address ~= dropped and places[target.window.address]
    if place then
      if place.ws == ws or (moved_from and place.ws ~= moved_from) then renumbered = false end
      moved_from = moved_from or place.ws
    end
  end

  local new, known = {}, false
  local from = back or places_for(ws, targets)
  for _, target in ipairs(targets) do
    local key = target.window.address
    local place = from[key]
    if place and (key ~= dropped or back) and (place.ws == ws or renumbered) and M.put(board, key, place) then known = true
    else table.insert(new, target) end
  end

  -- After a reload, or when the grid is turned on or resized.
  if not known and not read_back[ws] then
    local rest = {}
    for _, target in ipairs(new) do
      local box = target.box
      if not (box and box.w > 0 and box.h > 0 and M.put(board, target.window.address, M.snap(board, box, area))) then
        table.insert(rest, target)
      end
    end
    new = rest
  end
  read_back[ws] = true

  M.fill(board)
  local aspect = (area.w / board.cols) / (area.h / board.rows)
  local extra = {}
  local beside = last_focused(board, targets)
  for _, target in ipairs(new) do
    local landed = target.window.address == dropped and spot and M.land(board, dropped, spot)
    if landed then board = landed end
    local found = landed or M.insert(board, target.window.address, aspect, beside)
    -- More at once go where there is most room.
    beside = nil
    if not found then
      places[target.window.address] = nil
      extra[target.window.address] = true
    end
  end
  remember(board, ws)

  for _, target in ipairs(targets) do
    local key = target.window.address
    if extra[key] then
      local box = middle(area)
      cascade = (cascade + 1) % 4
      target:place(box)
      float_later(target.window, box)
    else
      target:place(M.box(board, board.rects[key], area))
    end
  end
end

-- The board of the workspace a window is on, from what is remembered.
local function board_of(ws)
  local board = new_board(ws)
  for _, window in ipairs(hl.get_windows()) do
    local place = places[window.address]
    if place and place.ws == ws and not window.floating and window.workspace and window.workspace.id == ws then
      M.put(board, window.address, place)
    end
  end
  return board
end

-- The shell draws the highlight (Landing.qml). It is told only of changes.
local shown = "hide"
local function show(text)
  if text == shown then return end
  shown = text
  hl.dispatch(hl.dsp.event("mg.window-grid " .. text))
end

-- Where a window on a board shows, inside its padding.
local function highlight(board, key, ws, monitor)
  local area, r = areas[ws], board and board.rects[key]
  if not r or not area or not monitor then return show("hide") end
  local box, half = M.box(board, r, area), math.floor(settings.padding / 2)
  local left, top = r.x > 0 and half or 0, r.y > 0 and half or 0
  local right, bottom = r.x + r.w < board.cols and half or 0, r.y + r.h < board.rows and half or 0
  show(string.format("%s %d %d %d %d", monitor.name, box.x + left - monitor.x, box.y + top - monitor.y,
    box.w - left - right, box.h - top - bottom))
end

-- Hyprland tells when a window starts to float, but not that it is being
-- dragged. One that is moves along with the pointer. The wait for that ends too.
local follower
local floating_by_key
local LONG_STILL, LONG_APART = 1200, 12
local function let_go()
  held = nil
  if follower then follower:set_enabled(false) end
  show("hide")
end

local function follow()
  local window = held and hl.get_window("address:" .. held.key)
  local cursor = hl.get_cursor_pos()
  if not window or not window.floating or not cursor then return let_go() end
  local last = held.last
  held.last = { x = cursor.x, y = cursor.y, wx = window.at.x, wy = window.at.y }
  if last and math.abs(cursor.x - last.x) + math.abs(cursor.y - last.y) >= 2 then
    if math.abs(window.at.x - last.wx - cursor.x + last.x) <= 3 and math.abs(window.at.y - last.wy - cursor.y + last.y) <= 3 then
      held.dragged, held.apart = true, 0
    else
      held.apart = held.apart + 1
      if held.apart > LONG_APART then return let_go() end
    end
  end
  if not held.dragged then
    held.ticks = held.ticks + 1
    if held.ticks > LONG_STILL then let_go() end
    return
  end
  local workspace = window.workspace
  if not workspace or workspace.tiled_layout ~= LAYOUT or not areas[workspace.id] or not moved(cursor) then return show("hide") end
  local board = board_of(workspace.id)
  M.fill(board)
  highlight(M.land(board, held.key, spot_at(board, areas[workspace.id], cursor)), held.key, workspace.id, window.monitor)
end

local function picked_up(window, changes)
  if not window or not changes or changes.float == nil then return end
  if held and held.key == window.address then let_go() end
  local cursor = hl.get_cursor_pos()
  local by_key = floating_by_key == window.address
  floating_by_key = nil
  if not changes.float or by_key or not places[window.address] or not cursor then return end
  held = { key = window.address, before = away[window.address], from = { x = cursor.x, y = cursor.y }, ticks = 0, apart = 0 }
  follower = follower or hl.timer(follow, { type = "repeat", timeout = 25 })
  follower:set_enabled(true)
end

-- A group is one window to the layout, known by any one of its members.
local function key_of(window, board)
  if board.rects[window.address] then return window.address end
  local members = window.group and window.group.members
  for _, member in ipairs(type(members) == "table" and members or {}) do
    if board.rects[member.address] then return member.address end
  end
end

-- Lays the workspace in front out again, if it is a grid.
local function refresh()
  local workspace = hl.get_active_workspace()
  if workspace and workspace.tiled_layout == LAYOUT then hl.dispatch(hl.dsp.layout("refresh")) end
end

-- On the grid: change. On a floating window, or a workspace with a layout of
-- its own: otherwise.
local function act(change, otherwise)
  return function()
    local window = hl.get_active_window()
    local workspace = window and window.workspace
    if not window or not workspace then return end
    if window.floating or workspace.tiled_layout ~= LAYOUT then return otherwise and hl.dispatch(otherwise(window)) end
    if (window.fullscreen or 0) ~= 0 then return end
    returning[workspace.id] = nil
    local board = board_of(workspace.id)
    local key = key_of(window, board)
    local next = key and change(board, key)
    if next then
      remember(next, workspace.id)
      refresh()
    end
  end
end

local HELD_KEYS = {
  SUPER = { "Super_L", "Super_R" }, CTRL = { "Control_L", "Control_R" },
  SHIFT = { "Shift_L", "Shift_R" }, ALT = { "Alt_L", "Alt_R", "Meta_L", "Meta_R" },
}

-- The keys of a move are let go of, or it is taken back.
local function finish(undo)
  local ended = session
  if not ended then return end
  session = nil
  -- Not from inside one of them.
  hl.timer(function() for _, bind in ipairs(ended.binds) do bind:remove() end end, { type = "oneshot", timeout = 1 })
  if undo and M.same(board_of(ended.ws), ended.board) then
    remember(ended.start, ended.ws)
    refresh()
  end
end

-- With the arrows a window goes to the same spots as with the mouse, right away.
-- Until the keys are let go of it can be taken back.
local function land(mods, name, otherwise)
  local function leave()
    finish()
    hl.dispatch(otherwise)
  end
  local window = hl.get_active_window()
  local workspace = window and window.workspace
  if not workspace then return end
  if window.floating or workspace.tiled_layout ~= LAYOUT or not areas[workspace.id] then return leave() end
  if (window.fullscreen or 0) ~= 0 then return end
  returning[workspace.id] = nil
  local board = board_of(workspace.id)
  local key = key_of(window, board)
  if not key then return end

  if not session or session.key ~= key or session.ws ~= workspace.id or not M.same(board, session.board) then
    finish()
    local r = board.rects[key]
    local rest = M.without(board, key)
    session = { key = key, ws = workspace.id, start = board, rest = rest, board = board, binds = {},
      spot = M.spot(rest, r.x + r.w / 2, r.y + r.h / 2) }
    for mod in mods:gmatch("%a+") do
      for _, held_key in ipairs(HELD_KEYS[mod:upper()] or {}) do
        table.insert(session.binds, hl.bind(held_key, function() finish() end,
          { release = true, ignore_mods = true, non_consuming = true, transparent = true }))
      end
    end
    table.insert(session.binds, hl.bind(mods .. " + Escape", function() finish(true) end))
  end

  local spot = session.spot and M.step(session.rest, key, session.spot, name)
  if not spot then return leave() end
  session.spot = spot
  session.board = M.land(session.rest, key, spot)
  remember(session.board, workspace.id)
  refresh()
end

local function apply()
  if settings.enabled then
    hl.config({ general = { layout = LAYOUT, gaps_in = math.floor(settings.padding / 2), gaps_out = settings.padding } })
  end
end

-- Windows that found no room get another chance on a new grid.
local function return_extra()
  for _, window in ipairs(hl.get_windows({ tag = OVERFLOW })) do
    local selector = "address:" .. window.address
    hl.dispatch(hl.dsp.window.tag({ tag = "-" .. OVERFLOW, window = selector }))
    if window.floating then hl.dispatch(hl.dsp.window.float({ action = "off", window = selector })) end
  end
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
  places, returning, read_back, away, cascade = {}, {}, {}, {}, 0
  save_places()
  apply()
  refresh()
  return_extra()
end

function M.off()
  settings.enabled = false
  save_settings()
  places, returning, read_back, away = {}, {}, {}, {}
  save_places()
  hl.config({ general = { layout = original.layout, gaps_in = original.gaps_in, gaps_out = original.gaps_out } })
  return_extra()
end

local function gap(key)
  local value = hl.get_config(key)
  if type(value) ~= "table" then return value end
  return { top = value.top, right = value.right, bottom = value.bottom, left = value.left }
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
local NUDGE = 80

-- Any key can be another, or false for none. Focus stays on the Super+arrows
-- Omarchy has, unless it is given.
function M.setup(options)
  options = options or {}
  local function key(name, usual)
    if options[name] == nil then return usual end
    return options[name]
  end
  local function arrows(mods, description, dispatcher)
    if not mods then return end
    for name, arrow in pairs(ARROWS) do
      unbind_any_order(mods, arrow[1])
      o.bind(mods .. " + " .. arrow[1], description .. " " .. arrow[2], dispatcher(name), { repeating = true })
    end
  end

  settings = load_settings()
  if settings.enabled then
    places = load_places()
    await_return()
  end
  original = { layout = hl.get_config("general.layout"), gaps_in = gap("general.gaps_in"), gaps_out = gap("general.gaps_out") }
  hl.layout.register(NAME, {
    recalculate = recalculate,
    layout_msg = function() return true end,
  })
  apply()
  hl.on("window.destroy", function(window)
    if not window or not places[window.address] then return end
    local back = returning[places[window.address].ws]
    if back then back.places[window.address] = nil end
    places[window.address] = nil
    away[window.address] = nil
    save_places()
  end)
  hl.on("window.update_state", picked_up)

  local selector, float = key("selector", "SUPER + T"), key("float", "SUPER + ALT + T")
  if selector then o.rebind(selector, "Window grid", { panel = "mg.window-grid" }) end
  if float then o.rebind(float, "Toggle window floating/tiling", function()
    local window = hl.get_active_window()
    -- Its event comes a little later.
    floating_by_key = window and window.address
    hl.dispatch(hl.dsp.window.float({ action = "toggle" }))
  end) end

  arrows(key("focus", false), "Focus window", function(name) return hl.dsp.focus({ direction = name }) end)

  local function shift(name, amount)
    return (name == "l" and -amount) or (name == "r" and amount) or 0, (name == "u" and -amount) or (name == "d" and amount) or 0
  end
  arrows(key("move", "SUPER + CTRL"), "Move window", function(name)
    return act(function(board, window) return M.swap(board, window, name) end, function(window)
      if window.floating then
        local x, y = shift(name, NUDGE)
        return hl.dsp.window.move({ x = x, y = y, relative = true })
      end
      return hl.dsp.window.swap({ direction = name })
    end)
  end)
  arrows(key("resize", "SUPER + SHIFT"), "Resize window", function(name)
    return act(function(board, window) return M.resize(board, window, name) end, function()
      local x, y = shift(name, NUDGE)
      return hl.dsp.window.resize({ x = x, y = y, relative = true })
    end)
  end)

  local place = key("place", "SUPER + CTRL + SHIFT")
  arrows(place, "Place window", function(name)
    local monitors = o.workspaces and o.workspaces.move_window_to_monitor
    local otherwise = monitors and monitors(name) or hl.dsp.window.move({ monitor = name })
    return function() land(place, name, otherwise) end
  end)

  _G.mg_window_grid = M
  return M
end

return M