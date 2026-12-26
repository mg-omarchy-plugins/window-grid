-- A grid layout for Hyprland: windows cover whole cells, together always fill
-- the screen, and move and grow by cells. On super wide screens they fill the
-- middle, and the sides last.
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
-- with cells too small to use on their own. side is how many columns at each end
-- stay free for as long as they can, on super wide screens. The columns between
-- them are the middle. Without sides the middle is the whole board.
function M.board(cols, rows, least_w, least_h, side)
  return { cols = cols, rows = rows, least_w = least_w or 1, least_h = least_h or 1, side = side or 0, rects = {}, order = {} }
end

-- The width of the sides: a quarter of the columns, when both the screen and the
-- room for windows are at least so many times as wide as they are high. The room
-- alone is not enough, a console over half of a laptop's screen is wide too.
function M.sides(cols, least_w, times, area, screen)
  local function wide(size) return not size or size.w >= times * size.h end
  if not times or not wide(area) or not wide(screen) then return 0 end
  local side = math.floor(cols / 4)
  if side < least_w or cols - 2 * side < 2 * least_w then return 0 end
  return side
end

-- How many cells it takes to show some pixels of window beside the padding.
function M.least(pixels, padding, full, count)
  return math.max(1, math.min(count, math.ceil((pixels + padding) * count / full)))
end

function M.copy(board)
  local next = M.board(board.cols, board.rows, board.least_w, board.least_h, board.side)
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

local function within(r, room)
  return r.x >= room.x and r.y >= room.y and r.x + r.w <= room.x + room.w and r.y + r.h <= room.y + room.h
end

local function middle_of(board)
  return { x = board.side, y = 0, w = board.cols - 2 * board.side, h = board.rows }
end

local function side_of(board, name)
  return { x = name == "l" and 0 or board.cols - board.side, y = 0, w = board.side, h = board.rows }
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

local function first_free(board, room)
  for y = room.y, room.y + room.h - 1 do
    for x = room.x, room.x + room.w - 1 do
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

-- With a gap from top to bottom, the windows between it and one end of the board
-- slide into it, so that the sides empty first.
local function slide(board, gap)
  if gap.h < board.rows then return false end
  local left, right = false, false
  for _, key in ipairs(board.order) do
    local r = board.rects[key]
    if r.x < board.side then left = true end
    if r.x + r.w > board.cols - board.side then right = true end
  end
  if not left and not right then return false end
  local from_left = left and (not right or 2 * gap.x + gap.w < board.cols)
  for _, key in ipairs(board.order) do
    local r = board.rects[key]
    if from_left and r.x < gap.x then r.x = r.x + gap.w
    elseif not from_left and r.x > gap.x then r.x = r.x - gap.w end
  end
  return true
end

-- When everything along one side of a gap fits that side exactly, all of it
-- grows into the gap together, so that the rest stays as it was. Windows on a
-- side of the board only come out of it when nothing else fills the gap.
local function close_gap(board, gap, sides_too)
  for _, name in ipairs({ "l", "r", "u", "d" }) do
    local direction = DIRECTIONS[name]
    local a = direction.axis
    local covered, growing, fits = 0, {}, true
    local side = strip(gap, direction)
    for _, key in ipairs(board.order) do
      local r = board.rects[key]
      if overlap(r, side) then
        if r[a.cross] < gap[a.cross] or r[a.cross] + r[a.breadth] > gap[a.cross] + gap[a.breadth] then fits = false end
        if a == AXES.x and not sides_too and not within(r, middle_of(board)) then fits = false end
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

-- Makes a free rect as wide and then as high as it goes in a part of the board.
local function widen(board, gap, room)
  for _, name in ipairs({ "l", "r", "u", "d" }) do
    local direction = DIRECTIONS[name]
    local next = strip(gap, direction)
    while within(next, room) and is_free(board, next) do
      extend(gap, direction, 1)
      next = strip(gap, direction)
    end
  end
  return gap
end

-- The first gap in the middle.
local function first_gap(board)
  local room = middle_of(board)
  local gap = first_free(board, room)
  return gap and widen(board, gap, room)
end

-- Grows windows one by one over free cells, but never sideways into a side.
local function spread(board, names, sides_too)
  local room, grew = middle_of(board), false
  for _, key in ipairs(board.order) do
    local r = board.rects[key]
    for _, name in ipairs(names) do
      local direction = DIRECTIONS[name]
      local across = direction.axis == AXES.x
      if not across or sides_too or within(r, room) then
        local next = strip(r, direction)
        while is_free(board, next) and (not across or within(next, room)) do
          extend(r, direction, 1)
          next = strip(r, direction)
          grew = true
        end
      end
    end
  end
  return grew
end

local EVERY_WAY, UP_AND_DOWN = { "r", "l", "d", "u" }, { "d", "u" }

-- Stretches windows over the cells nobody has in the middle. Free cells in the
-- sides are only taken by windows that are there already.
function M.fill(board)
  if #board.order == 0 then return end
  while true do
    local gap = first_gap(board)
    if not gap then break end
    if not slide(board, gap) and not close_gap(board, gap) and not spread(board, EVERY_WAY)
        and not close_gap(board, gap, true) and not spread(board, EVERY_WAY, true) then break end
  end
  spread(board, UP_AND_DOWN)
end

-- The free place around a free cell in a side, and which side that is. Nil when
-- it is too small for a window.
local function place_at(board, x, y)
  local name = x < board.side and "l" or x >= board.cols - board.side and "r"
  local place = { x = x, y = y, w = 1, h = 1 }
  if not name or not is_free(board, place) then return nil end
  widen(board, place, side_of(board, name))
  if place.w < board.least_w or place.h < board.least_h then return nil end
  return place, name
end

local function side_place(board, name)
  local cell = first_free(board, side_of(board, name))
  return cell and place_at(board, cell.x, cell.y)
end

-- A window on its own gets the whole middle.
function M.centre(board)
  board.rects[board.order[1]] = middle_of(board)
end

-- Fits windows that fill the whole screen into the middle, when they are one or
-- two beside each other. More than that would be too narrow there, and stay.
function M.squeeze(board)
  if board.side == 0 or #board.order == 0 then return false end
  local room = middle_of(board)
  local cells, beside = 0, {}
  for _, key in ipairs(board.order) do
    local r = board.rects[key]
    cells = cells + r.w * r.h
    for y = r.y, r.y + r.h - 1 do beside[y] = (beside[y] or 0) + 1 end
  end
  if cells < board.cols * board.rows then return false end
  for _, count in pairs(beside) do if count > 2 then return false end end

  local function line(x) return room.x + math.floor(x * room.w / board.cols + 0.5) end
  for _, key in ipairs(board.order) do
    local r = board.rects[key]
    if line(r.x + r.w) - line(r.x) < board.least_w then return false end
  end
  for _, key in ipairs(board.order) do
    local r = board.rects[key]
    local x = line(r.x)
    r.x, r.w = x, line(r.x + r.w) - x
  end
  return true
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

local function largest(board, fits)
  local found
  for _, key in ipairs(board.order) do
    local r = board.rects[key]
    if fits(r) and (not found or r.w * r.h >= found.w * found.h) then found = r end
  end
  return found
end

-- Finds room for a window: a gap, or else half of the one it opens beside, cut
-- across its longer side. With none, or one too small to share, it is half of
-- the largest. On a board with sides two windows share the middle first, and the
-- next ones take the sides, the closer one before the other. The aspect is a
-- cell's width over its height. False when every window is as small as they get.
function M.insert(board, key, aspect, beside)
  local room = middle_of(board)
  if #board.order == 0 then return M.put(board, key, room) end
  local gap = first_gap(board)
  if gap and gap.w >= board.least_w and gap.h >= board.least_h then
    M.put(board, key, gap)
    M.fill(board)
    return true
  end

  local from = beside and board.rects[beside]
  if board.side > 0 then
    local whole = from or largest(board, function() return true end)
    if whole.x <= room.x and whole.x + whole.w >= room.x + room.w and splits(board, whole, AXES.x) then
      return M.put(board, key, halve(whole, "r"))
    end
    local at_left = from and 2 * from.x + from.w < board.cols
    for _, name in ipairs(at_left and { "l", "r" } or { "r", "l" }) do
      local place = side_place(board, name)
      if place then
        M.put(board, key, place)
        M.fill(board)
        return true
      end
    end
  end

  local function shares(r) return splits(board, r, AXES.x) or splits(board, r, AXES.y) end
  if not from or not shares(from) then from = largest(board, shares) end
  if not from then return false end

  local wide = not splits(board, from, AXES.y) or (splits(board, from, AXES.x) and from.w * (aspect or 1) >= from.h)
  return M.put(board, key, halve(from, wide and "r" or "d"))
end

-- A spot is half of a window: the one beside it, and the side to take. The other
-- side is for windows too small to split that way. This is the spot at a point,
-- in cells: the side of the window there that the point is closest to. Over free
-- cells in a side of the board it is the place there, { place, side }.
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
  local place, side = place_at(board, math.floor(x), math.floor(y))
  return place and { place = place, side = side }
end

-- Puts a window on a spot, on a new board. Nil when there is no room, or else
-- also the side it took.
function M.land(board, key, spot)
  local next = M.copy(board)
  if #next.order == 0 then
    M.put(next, key, middle_of(next))
    return next
  end
  if spot and spot.place then
    if not M.put(next, key, spot.place) then return nil end
    M.fill(next)
    return next, spot.side
  end
  local from = spot and next.rects[spot.beside]
  if not from or next.rects[key] then return nil end
  for _, side in ipairs({ spot.side, spot.other }) do
    if splits(next, from, DIRECTIONS[side].axis) then
      M.put(next, key, halve(from, side))
      if next.side > 0 then M.fill(next) end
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

-- How far a rect is from another one, the way an arrow points, in half cells.
local function ahead(direction, r, from)
  local a = direction.axis
  return direction.step * (2 * r[a.at] + r[a.size] - 2 * from[a.at] - from[a.size])
end

-- The spot an arrow leads to: the other side of the same window first, then the
-- near side of the next one, and past the last one the free place in the side of
-- the board. Nil at the edge of the screen.
function M.step(board, key, spot, name)
  local axis = DIRECTIONS[name].axis
  local landed, side = M.land(board, key, spot)
  if not landed or not side then return nil end
  local from = board.rects[spot.beside]
  local across = axis == AXES.x and "u" or "l"
  if from and side ~= name and splits(board, from, axis) then return { beside = spot.beside, side = name, other = side } end
  local seen = from and { [spot.beside] = true } or {}
  local other = M.neighbor(landed, key, name)
  if other and other == spot.beside then other = M.neighbor(board, other, name) end
  while other and not seen[other] do
    local next = { beside = other, side = OPPOSITE[name], other = across }
    if M.land(board, key, next) then return next end
    seen[other] = true
    other = M.neighbor(board, other, name)
  end
  local place = axis == AXES.x and side_place(board, name)
  if place and ahead(DIRECTIONS[name], place, landed.rects[key]) > 0 then return { place = place, side = name } end
end

-- How many windows are on another side of a window than on another board.
local function turned_about(board, other_board, key)
  local function where(b, other, a)
    local r, o = b.rects[key], b.rects[other]
    return r[a.at] >= o[a.at] + o[a.size] and 1 or r[a.at] + r[a.size] <= o[a.at] and -1 or 0
  end
  local count = 0
  for _, other in ipairs(board.order) do
    for _, a in pairs(AXES) do
      if other ~= key and where(board, other, a) ~= where(other_board, other, a) then count = count + 1 end
    end
  end
  return count
end

-- The spot a window is on now, or else the one most like it, on the board without
-- it: among the same windows first, and then the closest.
local function closest_spot(start, rest, key)
  local was = start.rects[key]
  local best, best_distance
  local function try(spot)
    local landed, side = M.land(rest, key, spot)
    if not landed or side ~= spot.side then return end
    local r = landed.rects[key]
    local distance = 1000 * turned_about(landed, start, key) + math.abs(r.x - was.x) + math.abs(r.x + r.w - was.x - was.w)
      + math.abs(r.y - was.y) + math.abs(r.y + r.h - was.y - was.h)
    if not best or distance < best_distance then best, best_distance = spot, distance end
  end
  for _, name in ipairs({ "l", "r", "u", "d" }) do
    local place = rest.side > 0 and side_place(rest, name)
    if place and DIRECTIONS[name].axis == AXES.x then try({ place = place, side = name }) end
    for _, other in ipairs(rest.order) do
      try({ beside = other, side = name, other = DIRECTIONS[name].axis == AXES.x and "u" or "l" })
    end
  end
  return best
end

-- Where the first press of an arrow takes a window. The others may have slid into
-- its place, so this goes on until the window is no further back than it was.
function M.first_step(start, rest, key, name)
  local was = start.rects[key]
  if start.side == 0 then
    local spot = M.spot(rest, was.x + was.w / 2, was.y + was.h / 2)
    return spot and M.step(rest, key, spot, name)
  end
  local spot = closest_spot(start, rest, key)
  for _ = 1, 4 * #start.order + 4 do
    spot = spot and M.step(rest, key, spot, name)
    if not spot then return nil end
    local landed = M.land(rest, key, spot)
    local by = ahead(DIRECTIONS[name], landed.rects[key], was)
    if by > 0 or (by == 0 and not M.same(landed, start)) then return spot end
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

local function free_in_middle(board)
  local room, free = middle_of(board), 0
  for y = 0, board.rows - 1 do
    for x = room.x, room.x + room.w - 1 do
      if is_free(board, { x = x, y = y, w = 1, h = 1 }) then free = free + 1 end
    end
  end
  return free
end

-- Whether a window ends or starts where another one does, on the other side.
local function shares_line(board, a, key, at_end)
  local r = board.rects[key]
  local side = strip(r, { axis = a, step = at_end and 1 or -1 })
  for _, other in ipairs(board.order) do
    if other ~= key and overlap(board.rects[other], side) then return true end
  end
  return false
end

-- An arrow moves the window's far edge that way: the right or lower one, or
-- the opposite one when that is at the edge of the screen, or when the far one
-- would leave the middle empty. Gives the new board, or nil when there is no room.
function M.resize(board, key, name)
  local direction = DIRECTIONS[name]
  local a = direction.axis
  local r = board.rects[key]
  if not r then return nil end
  local function move(at_end)
    local next = M.copy(board)
    if r[a.size] <= board[a.least] and at_end == (direction.step < 0) then return nil end
    return move_line(next, a, key, at_end, direction.step) and next or nil
  end
  local at_end = r[a.at] + r[a.size] < board[a.max]
  local next
  if board.side > 0 and a == AXES.x and not at_end and direction.step < 0 and r.x < board.cols - board.side and not shares_line(board, a, key, false)
      and r.w > board.least_w then
    -- Grown to the end of the screen on its own: that edge comes back.
    next = M.copy(board)
    next.rects[key].w = r.w - 1
  else
    next = move(at_end)
  end
  if not next or board.side == 0 then return next end

  local free = free_in_middle(board)
  if free_in_middle(next) <= free then return next end
  next = shares_line(board, a, key, not at_end) and move(not at_end)
  return next and free_in_middle(next) <= free and next or nil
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

-- A workspace has places for screens with sides and others for screens without.
-- The ones that are not in use are parked. When its screen becomes one of the
-- other kind, this trades them, for a board that is still empty. The first time
-- there are none for these windows yet: then they stay on the cells they had. So
-- they do when only one of several has a place, which says nothing about the rest.
function M.turn(places, parked, ws, keys, board)
  local had = {}
  for key, place in pairs(places) do if place.ws == ws then had[key] = place end end
  for key in pairs(had) do places[key] = nil end
  local back, count = {}, 0
  for key, place in pairs(parked) do if place.ws == ws then back[key], count = place, count + 1 end end
  for key, place in pairs(back) do
    parked[key] = nil
    -- Not one that lives on another workspace by now.
    if not places[key] and (count > 1 or #keys == 1) then places[key] = place end
  end
  for key, place in pairs(had) do parked[key] = place end

  for _, key in ipairs(keys) do
    if places[key] and places[key].ws == ws then return end
  end
  for _, key in ipairs(keys) do
    if had[key] then M.put(board, key, had[key]) end
  end
  M.squeeze(board)
  for _, key in ipairs(board.order) do
    local r = board.rects[key]
    places[key] = { ws = ws, x = r.x, y = r.y, w = r.w, h = r.h }
  end
end

-- A workspace got another number, with these windows on it.
function M.renumber(places, parked, keys, from, to)
  for _, list in ipairs({ places, parked }) do
    for _, key in ipairs(keys) do
      local p = list[key]
      if p and p.ws == from then list[key] = { ws = to, x = p.x, y = p.y, w = p.w, h = p.h } end
    end
  end
end

-- Where windows are, as text: the size of the grid, then a line for each window,
-- each parked place, and the kind of screen each workspace was on last.
function M.format_places(places, columns, rows, parked, kinds)
  local lines = {}
  local function add(start, list)
    for key, p in pairs(list) do
      table.insert(lines, string.format("%s%s %d %d %d %d %d\n", start, key, p.ws, p.x, p.y, p.w, p.h))
    end
  end
  add("", places)
  add("parked ", parked or {})
  for ws, kind in pairs(kinds or {}) do table.insert(lines, string.format("kind %d %s\n", ws, kind)) end
  table.sort(lines)
  return string.format("%d %d\n", columns, rows) .. table.concat(lines)
end

local function read_places(text, columns, rows, start)
  local places = {}
  local size, rest = tostring(text or ""):match("^(%d+ %d+)\n(.*)$")
  if size ~= columns .. " " .. rows then return places, "" end
  for line in rest:gmatch("[^\n]+") do
    local key, ws, x, y, w, h = line:match("^" .. start .. "(%S+) (%-?%d+) (%d+) (%d+) (%d+) (%d+)$")
    if key then places[key] = { ws = tonumber(ws), x = tonumber(x), y = tonumber(y), w = tonumber(w), h = tonumber(h) } end
  end
  return places, rest
end

-- Nothing when they were on a grid of another size.
function M.parse_places(text, columns, rows)
  local places = read_places(text, columns, rows, "")
  return places
end

function M.parse_parked(text, columns, rows)
  local parked, rest = read_places(text, columns, rows, "parked ")
  local kinds = {}
  for ws, kind in rest:gmatch("kind (%-?%d+) (%a+)\n") do kinds[tonumber(ws)] = kind end
  return parked, kinds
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
-- The same for the other kind of screen, see M.turn, and which kind each
-- workspace was on last: "wide" has sides, "plain" has none.
local parked, kinds = {}, {}
-- How many times as wide as high a screen with sides is, or false for no sides.
local WIDE = 3
local wide_from = WIDE
local saved_places
-- After a load the windows come back one at a time, and the first ones stretch
-- over the rest. So the places from the file hold until all of them are back:
-- by workspace, { places, seen }.
local returning = {}
local read_back = {}
-- The window that was alone on each workspace when it was last laid out, or false
-- for several, by the kind of screen.
local alone = {}
local cascade = 0
-- The room each workspace has, without the bar and the outer padding, and the
-- size of its screen.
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
  local least_w, least_h = M.least(LEAST_WIDTH, s.padding, area.w, s.columns), M.least(LEAST_HEIGHT, s.padding, area.h, s.rows)
  return M.board(s.columns, s.rows, least_w, least_h, M.sides(s.columns, least_w, wide_from, area, area.screen))
end

-- The size of a screen the way it is turned. The odd transforms are quarter turns.
local function screen_of(workspace)
  local monitor = workspace and workspace.monitor
  if not monitor or not monitor.width or not monitor.height then return nil end
  if (monitor.transform or 0) % 2 == 1 then return { w = monitor.height, h = monitor.width } end
  return { w = monitor.width, h = monitor.height }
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
  parked, kinds = M.parse_parked(text, settings.columns, settings.rows)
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
  local text = M.format_places(places, settings.columns, settings.rows, parked, kinds)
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

-- Trades the places of a workspace when it is on another kind of screen now.
local function turn(ws, targets)
  local kind = new_board(ws).side > 0 and "wide" or "plain"
  local before = kinds[ws]
  kinds[ws] = kind
  if not before or before == kind then return end
  local keys, back = {}, returning[ws]
  if back then for key in pairs(back.places) do table.insert(keys, key) end end
  for _, target in ipairs(targets) do
    if not back or not back.places[target.window.address] then table.insert(keys, target.window.address) end
  end
  M.turn(places, parked, ws, keys, new_board(ws))
  for key, was in pairs(away) do
    if was[key] and was[key].ws == ws then away[key] = nil end
  end
  if back then
    back.places = {}
    for key, place in pairs(places) do if place.ws == ws then back.places[key] = place end end
  end
end

-- A workspace was given another number, with these windows on it.
local function renumber(keys, from, to)
  M.renumber(places, parked, keys, from, to)
  kinds[to], alone[to] = kinds[from], alone[from]
  alone[from] = nil
  local back = returning[from]
  returning[from], returning[to] = nil, back
  if not back then return end
  for key, p in pairs(back.places) do
    back.places[key] = { ws = to, x = p.x, y = p.y, w = p.w, h = p.h }
  end
end

-- Whether windows still live on a workspace that others came from. Then it was
-- not renumbered, they were sent.
local function left_behind(ws)
  for _, window in ipairs(hl.get_windows()) do
    if window.workspace and window.workspace.id == ws then return true end
  end
  return false
end

local function recalculate(ctx)
  local targets = {}
  for _, target in ipairs(ctx.targets) do
    if target.window then table.insert(targets, target) end
  end
  if #targets == 0 then return end

  local area = ctx.area
  local workspace = targets[1].window.workspace
  local ws = workspace and workspace.id or 0
  areas[ws] = { x = area.x, y = area.y, w = area.w, h = area.h, screen = screen_of(workspace) }

  -- A workspace can be given another number, which moves all of its windows.
  -- One that comes from elsewhere on its own is new here.
  local moved_from, renumbered, moving = nil, true, {}
  for _, target in ipairs(targets) do
    local key = target.window.address
    local place = not (held and held.key == key) and places[key]
    if place then
      if place.ws == ws or (moved_from and place.ws ~= moved_from) then renumbered = false end
      moved_from = moved_from or place.ws
      table.insert(moving, key)
    end
  end
  if moved_from and renumbered and not left_behind(moved_from) then renumber(moving, moved_from, ws) end
  turn(ws, targets)

  local board = new_board(ws)
  note_away(ws, targets)
  local dropped, spot, back = drop(ws, targets, board, area)

  local new, known = {}, false
  local from = back or places_for(ws, targets)
  for _, target in ipairs(targets) do
    local key = target.window.address
    local place = from[key]
    if place and (key ~= dropped or back) and place.ws == ws and M.put(board, key, place) then known = true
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
    M.squeeze(board)
  end
  read_back[ws] = true

  M.fill(board)
  -- One that is alone now, and was not before, starts over in the middle.
  local only, kind = #targets == 1 and targets[1].window.address or false, kinds[ws]
  alone[ws] = alone[ws] or {}
  local before = alone[ws][kind]
  if only and board.side > 0 and board.rects[only] and not back and (not known or (before ~= nil and before ~= only)) then
    M.centre(board)
  end
  alone[ws][kind] = only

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
  -- On a scaled screen the room can start between two pixels.
  local function whole(value) return math.floor(value + 0.5) end
  show(string.format("%s %d %d %d %d", monitor.name, whole(box.x + left - monitor.x), whole(box.y + top - monitor.y),
    whole(box.w - left - right), whole(box.h - top - bottom)))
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
    session = { key = key, ws = workspace.id, start = board, rest = M.without(board, key), board = board, binds = {} }
    for mod in mods:gmatch("%a+") do
      for _, held_key in ipairs(HELD_KEYS[mod:upper()] or {}) do
        table.insert(session.binds, hl.bind(held_key, function() finish() end,
          { release = true, ignore_mods = true, non_consuming = true, transparent = true }))
      end
    end
    table.insert(session.binds, hl.bind(mods .. " + Escape", function() finish(true) end))
  end

  local spot
  if session.spot then spot = M.step(session.rest, key, session.spot, name)
  else spot = M.first_step(session.start, session.rest, key, name) end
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
  places, parked, kinds, returning, read_back, alone, away, cascade = {}, {}, {}, {}, {}, {}, {}, 0
  save_places()
  apply()
  refresh()
  return_extra()
end

function M.off()
  settings.enabled = false
  save_settings()
  places, parked, kinds, returning, read_back, alone, away = {}, {}, {}, {}, {}, {}, {}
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

  -- Sides at another width of the screen, or none at all.
  if options.sides ~= nil then wide_from = options.sides == true and WIDE or tonumber(options.sides) or false end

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
    local key = window and window.address
    if not key or not (places[key] or parked[key]) then return end
    local back = places[key] and returning[places[key].ws]
    if back then back.places[key] = nil end
    places[key], parked[key], away[key] = nil, nil, nil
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