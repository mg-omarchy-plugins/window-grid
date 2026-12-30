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

local settings = grid.parse("enabled=true\ncolumns=99\nrows=x\npadding=-3")
is("settings", grid.format(settings), "enabled=true\ncolumns=40\nrows=2\npadding=10\n")
is("no settings", grid.format(grid.parse(nil)), "enabled=false\ncolumns=3\nrows=2\npadding=10\n")

print(passed .. " passed, " .. failed .. " failed")
os.exit(failed == 0)
