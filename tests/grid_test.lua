-- lua tests/grid_test.lua, from the plugin's folder
local grid = dofile("grid.lua")

local failed, passed = 0, 0
local function is(what, got, want)
  if got == want then passed = passed + 1 else failed = failed + 1 print("FAIL " .. what .. ": got " .. tostring(got) .. ", want " .. tostring(want)) end
end
local function at(r) return r and string.format("%d,%d %dx%d", r.x, r.y, r.w, r.h) or "nil" end

-- Twelve by six on a room that makes every cell 100 pixels.
local g = grid.grid(12, 6, 10, { x = 0, y = 0, w = 1210, h = 610 })

is("the lines", at(g), "5,5 1200x600")
is("least", g.least_w .. " " .. g.least_h, "2 1")
is("least cells", grid.least(120, 60, 1800, 40), 4)
is("least cells of a coarse grid", grid.least(120, 10, 1800, 6), 1)
is("box", at(grid.box(g, { x = 0, y = 0, w = 3, h = 2 })), "10,10 290x190")
is("box at the end", at(grid.box(g, { x = 9, y = 4, w = 3, h = 2 })), "910,410 290x190")
is("cells of a box", at(grid.cells(g, { x = 10, y = 10, w = 290, h = 190 })), "0,0 3x2")
is("nearest lines", at(grid.cells(g, { x = 140, y = 30, w = 330, h = 260 })), "1,0 4x3")
is("never too small", at(grid.cells(g, { x = 300, y = 300, w = 40, h = 20 })), "3,3 2x1")
is("never outside", at(grid.cells(g, { x = -400, y = -90, w = 500, h = 2000 })), "0,0 2x6")
is("too small at the end", at(grid.cells(g, { x = 1190, y = 590, w = 10, h = 10 })), "10,5 2x1")

local was = { x = 10, y = 10, w = 290, h = 190 }
is("moved keeps its size", at(grid.drop(g, was, { x = 170, y = 130, w = 290, h = 190 })), "2,1 3x2")
is("moved past the end", at(grid.drop(g, was, { x = 1100, y = 580, w = 290, h = 190 })), "9,4 3x2")
is("resized", at(grid.drop(g, was, { x = 10, y = 10, w = 420, h = 190 })), "0,0 4x2")

-- Moved to another screen: the size it has, on the grid there.
local laptop = grid.grid(12, 6, 10, { x = 1210, y = 36, w = 810, h = 610 })
is("moved to another screen", at(grid.drop(laptop, { x = 610, y = 46, w = 590, h = 390 }, { x = 1300, y = 160, w = 590, h = 390 })), "1,1 9x4")
is("too wide for the other screen", at(grid.drop(laptop, { x = 10, y = 46, w = 1190, h = 390 }, { x = 1300, y = 160, w = 1190, h = 390 })), "0,1 12x4")

is("shift", at(grid.shift(g, { x = 8, y = 0, w = 3, h = 2 }, "r")), "9,0 3x2")
is("shift at the edge", at(grid.shift(g, { x = 9, y = 0, w = 3, h = 2 }, "r")), "nil")
is("shift up at the top", at(grid.shift(g, { x = 9, y = 0, w = 3, h = 2 }, "u")), "nil")
-- Right and up make it larger, left and down smaller. The right and the upper
-- edge move, or the opposite one when that edge is at the end of the grid.
is("right is wider", at(grid.resize(g, { x = 0, y = 2, w = 3, h = 2 }, "r")), "0,2 4x2")
is("left is narrower", at(grid.resize(g, { x = 0, y = 2, w = 3, h = 2 }, "l")), "0,2 2x2")
is("up is higher", at(grid.resize(g, { x = 0, y = 2, w = 3, h = 2 }, "u")), "0,1 3x3")
is("down is lower", at(grid.resize(g, { x = 0, y = 2, w = 3, h = 2 }, "d")), "0,3 3x1")
is("no narrower", at(grid.resize(g, { x = 0, y = 2, w = 2, h = 2 }, "l")), "nil")
is("no lower", at(grid.resize(g, { x = 0, y = 2, w = 3, h = 1 }, "d")), "nil")
is("at the right end the left edge, out", at(grid.resize(g, { x = 9, y = 2, w = 3, h = 2 }, "r")), "8,2 4x2")
is("at the right end the left edge, in", at(grid.resize(g, { x = 9, y = 2, w = 3, h = 2 }, "l")), "10,2 2x2")
is("at the top the lower edge, out", at(grid.resize(g, { x = 0, y = 0, w = 3, h = 2 }, "u")), "0,0 3x3")
is("at the top the lower edge, in", at(grid.resize(g, { x = 0, y = 0, w = 3, h = 2 }, "d")), "0,0 3x1")
is("all the way across cannot be wider", at(grid.resize(g, { x = 0, y = 0, w = 12, h = 2 }, "r")), "nil")
is("all the way across, narrower from the right", at(grid.resize(g, { x = 0, y = 0, w = 12, h = 2 }, "l")), "0,0 11x2")
is("all the way down, lower from the top", at(grid.resize(g, { x = 0, y = 0, w = 3, h = 6 }, "d")), "0,1 3x5")

local one = { x = 2, y = 1, w = 3, h = 2 }
is("aside", at(grid.aside(g, one, { one })), "3,2 3x2")
is("aside twice", at(grid.aside(g, one, { one, { x = 3, y = 2, w = 3, h = 2 } })), "4,3 3x2")
is("aside with no room", at(grid.aside(g, { x = 9, y = 4, w = 3, h = 2 }, { { x = 9, y = 4, w = 3, h = 2 } })), "9,4 3x2")
is("not in the way", at(grid.aside(g, one, { { x = 0, y = 0, w = 3, h = 2 } })), "2,1 3x2")

-- A grid of one cell, and cells smaller than a window.
local single = grid.grid(1, 1, 10, { x = 0, y = 0, w = 1210, h = 610 })
is("one cell", at(grid.cells(single, { x = 300, y = 200, w = 50, h = 50 })), "0,0 1x1")
is("one cell cannot shift", at(grid.shift(single, { x = 0, y = 0, w = 1, h = 1 }, "l")), "nil")
is("one cell cannot grow", at(grid.resize(single, { x = 0, y = 0, w = 1, h = 1 }, "r")), "nil")
local fine = grid.grid(40, 40, 10, { x = 0, y = 0, w = 960, h = 640 })
is("fine grid least", fine.least_w .. " " .. fine.least_h, "6 6")
is("fine grid at the end", at(grid.cells(fine, { x = 950, y = 630, w = 5, h = 5 })), "34,34 6x6")

-- The nearest window, the free room, and the split.
local function named(key, x, y, w, h) return { key = key, x = x, y = y, w = w, h = h } end
local b, c, d = named("b", 0, 0, 4, 6), named("c", 8, 0, 4, 3), named("d", 8, 4, 4, 2)
local a = named("a", 5, 2, 2, 2)
local function key(found) return found and found.key or "nil" end
is("nearest right", key(grid.nearest(a, { b, c, d }, "r")), "c")
is("nearest left", key(grid.nearest(a, { b, c, d }, "l")), "b")
is("nearest up, none in its columns", key(grid.nearest(a, { b, c, d }, "u")), "c")
is("nearest down, none in its columns", key(grid.nearest(a, { b, c, d }, "d")), "d")
is("nothing that way", key(grid.nearest(b, { c, d }, "l")), "nil")
is("one on top of it is not that way", key(grid.nearest(a, { named("e", 5, 2, 2, 2) }, "r")), "nil")
is("in its rows before a closer one that is not", key(grid.nearest(named("a", 0, 0, 2, 2), { named("far", 9, 0, 2, 2), named("near", 3, 4, 2, 2) }, "r")), "far")

is("fills where it is", at(grid.fill(g, a, { b, c })), "4,0 4x6")
is("fills the room it touches", at(grid.fill(g, named("a", 9, 4, 2, 1), { b, c })), "4,3 8x3")
is("on top of another, the largest", at(grid.fill(g, named("a", 0, 0, 4, 6), { b, c })), "4,0 4x6")
is("alone, the whole grid", at(grid.fill(g, a, {})), "0,0 12x6")
is("no room", at(grid.fill(g, a, { named("f", 0, 0, 12, 6) })), "nil")
is("room too narrow", at(grid.fill(g, a, { named("f", 0, 0, 11, 6) })), "nil")
is("fills it already", at(grid.fill(g, named("a", 4, 0, 4, 6), { b, named("f", 8, 0, 4, 6) })), "nil")

local mine, theirs, taken = grid.split(g, named("b", 4, 0, 4, 6), "l")
is("split near half", at(mine) .. " " .. at(theirs) .. " " .. taken, "4,0 2x6 6,0 2x6 l")
mine, theirs, taken = grid.split(g, named("b", 4, 0, 5, 6), "r")
is("split odd", at(mine) .. " " .. at(theirs) .. " " .. taken, "7,0 2x6 4,0 3x6 r")
mine, theirs, taken = grid.split(g, named("c", 9, 0, 3, 6), "l")
is("split the other way", at(mine) .. " " .. at(theirs) .. " " .. taken, "9,0 3x3 9,3 3x3 u")
is("too small to split", at((grid.split(g, named("c", 9, 0, 3, 1), "l"))), "nil")

local row = { named("a", 0, 0, 2, 6), named("b", 4, 0, 4, 6), named("c", 9, 0, 3, 6) }
local function spot(s) return s and s.beside .. s.side or "nil" end
local first = grid.next_spot(g, row, "a", nil, "r")
is("first press", spot(first), "bl")
local second = grid.next_spot(g, row, "a", first, "r")
is("second press", spot(second), "br")
local third = grid.next_spot(g, row, "a", second, "r")
is("third press", spot(third), "cl")
is("past the last", spot(grid.next_spot(g, row, "a", third, "r")), "nil")
is("back again", spot(grid.next_spot(g, row, "a", second, "l")), "bl")
is("skips one too small", spot(grid.next_spot(g, { row[1], named("b", 4, 0, 3, 1), row[3] }, "a", nil, "r")), "cl")
is("nothing that way", spot(grid.next_spot(g, row, "a", nil, "u")), "nil")

is("one cell has no room to fill", at(grid.fill(single, named("a", 0, 0, 1, 1), { named("b", 0, 0, 1, 1) })), "nil")
is("one cell cannot be split", at((grid.split(single, named("b", 0, 0, 1, 1), "l"))), "nil")

-- Telling a drag from other changes. A step is the box, the pointer, and what
-- is known of the button.
local function run(down, steps)
  local state, what, seen = nil, nil, {}
  for _, s in ipairs(steps) do
    local button = down
    if s.down ~= nil then button = s.down end
    state, what = grid.watch(state, { x = s[1], y = s[2], w = s[3], h = s[4] }, { x = s[5], y = s[6] }, button, s.ms or 25)
    seen[#seen + 1] = what or "-"
  end
  return table.concat(seen, " "), state
end
local seen, state = run(true, { { 10, 10, 290, 190, 50, 50 }, { 10, 10, 290, 190, 50, 50 }, { 40, 20, 290, 190, 80, 60 }, { 70, 30, 290, 190, 110, 70 } })
is("dragged", seen, "- - hold hold")
is("from where it rested", at(state.before), "10,10 290x190")
is("where it is", at(state.box), "70,30 290x190")
is("let go", (run(true, { { 10, 10, 290, 190, 50, 50 }, { 10, 10, 290, 190, 50, 50 }, { 40, 20, 290, 190, 80, 60 }, { 40, 20, 290, 190, 80, 60, down = false } })), "- - hold drop")
is("resized by a corner", (run(true, { { 10, 10, 290, 190, 300, 200 }, { 10, 10, 290, 190, 300, 200 }, { 10, 10, 310, 205, 320, 215 } })), "- - hold")
is("changed on its own", (run(true, { { 10, 10, 290, 190, 50, 50 }, { 10, 10, 290, 190, 50, 50 }, { 110, 10, 290, 190, 50, 50 } })), "- - -")
is("changed while the pointer went elsewhere", (run(true, { { 10, 10, 290, 190, 50, 50 }, { 10, 10, 290, 190, 50, 50 }, { 110, 10, 290, 190, 20, 90 } })), "- - -")
is("button up, not a drag", (run(false, { { 10, 10, 290, 190, 50, 50 }, { 10, 10, 290, 190, 50, 50 }, { 40, 20, 290, 190, 80, 60 } })), "- - -")
is("held still stays held", (run(true, { { 10, 10, 290, 190, 50, 50 }, { 10, 10, 290, 190, 50, 50 }, { 40, 20, 290, 190, 80, 60 }, { 40, 20, 290, 190, 80, 60, ms = 2000 } })), "- - hold hold")

local rest = { 40, 20, 290, 190, 80, 60, ms = 100 }
is("unknown button, came to rest", (run(nil, { { 10, 10, 290, 190, 50, 50 }, { 10, 10, 290, 190, 50, 50 }, { 40, 20, 290, 190, 80, 60 }, rest, rest, rest })), "- - hold hold hold drop")
is("unknown button, the pointer left", (run(nil, { { 10, 10, 290, 190, 50, 50 }, { 10, 10, 290, 190, 50, 50 }, { 40, 20, 290, 190, 80, 60 },
  { 40, 20, 290, 190, 90, 60 }, { 40, 20, 290, 190, 100, 60 }, { 40, 20, 290, 190, 110, 60 }, { 40, 20, 290, 190, 120, 60 } })), "- - hold hold hold hold drop")
seen, state = run(nil, { { 10, 10, 290, 190, 50, 50 }, { 10, 10, 290, 190, 50, 50 }, { 40, 20, 290, 190, 80, 60 }, rest, rest, rest, rest, { 70, 30, 290, 190, 110, 70 } })
is("picked up again after an early drop", seen, "- - hold hold hold drop - hold")
is("picked up from where it was dropped", at(state.before), "40,20 290x190")

local settings = grid.parse("enabled=true\ncolumns=99\nrows=x\npadding=-3")
is("settings", grid.format(settings), "enabled=true\ncolumns=40\nrows=2\npadding=10\n")
is("no settings", grid.format(grid.parse(nil)), "enabled=false\ncolumns=3\nrows=2\npadding=10\n")

-- The same cells on another screen, where a window may need more of them.
local small = grid.grid(12, 6, 10, { x = 0, y = 0, w = 610, h = 310 })
is("least on a small screen", small.least_w .. " " .. small.least_h, "3 2")
is("the same cells", at(grid.fit(small, { x = 2, y = 1, w = 5, h = 3 })), "2,1 5x3")
is("no fewer than a window gets", at(grid.fit(small, { x = 2, y = 1, w = 2, h = 1 })), "2,1 3x2")
is("and wholly on the grid", at(grid.fit(small, { x = 10, y = 5, w = 2, h = 1 })), "9,4 3x2")

-- The places of windows whose screen went away.
local kept = grid.parse_kept("0x1 HDMI-A-1 5120 1440 20 51 1680 1369\n0x2 DP-3 960 640 -30 0 400 300\nnonsense\n0x3 eDP-1 1 2 3\n")
is("kept places", grid.format_kept(kept), "0x1 HDMI-A-1 5120 1440 20 51 1680 1369\n0x2 DP-3 960 640 -30 0 400 300\n")
is("a kept place", at(kept["0x2"]) .. " on " .. kept["0x2"].screen, "-30,0 400x300 on DP-3")
is("none kept", grid.format_kept(grid.parse_kept(nil)), "")

print(passed .. " passed, " .. failed .. " failed")
os.exit(failed == 0)
