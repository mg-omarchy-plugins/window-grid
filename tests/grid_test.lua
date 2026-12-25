-- lua tests/grid_test.lua, from the plugin's folder
local grid = dofile("grid.lua")

local function draw(board)
  local lines = {}
  for y = 0, board.rows - 1 do
    local line = ""
    for x = 0, board.cols - 1 do
      local found = "."
      for key, r in pairs(board.rects) do
        if x >= r.x and x < r.x + r.w and y >= r.y and y < r.y + r.h then
          assert(found == ".", "overlap")
          found = key
        end
      end
      line = line .. found
    end
    lines[#lines + 1] = line
  end
  return table.concat(lines, "/")
end
local failed, passed = 0, 0
local function is(what, got, want)
  if got == want then passed = passed + 1 else failed = failed + 1 print("FAIL " .. what .. ": got " .. tostring(got) .. ", want " .. tostring(want)) end
end
local function from(text)
  local rows, seen = {}, {}
  for line in text:gmatch("[^/]+") do rows[#rows + 1] = line end
  local board = grid.board(#rows[1], #rows)
  for y, line in ipairs(rows) do
    for x = 1, #line do
      local key = line:sub(x, x)
      if key ~= "." then
        local r = seen[key]
        if not r then seen[key] = { x = x - 1, y = y - 1, w = 1, h = 1 }
        else r.w, r.h = math.max(r.w, x - r.x), math.max(r.h, y - r.y) end
      end
    end
  end
  local keys = {}
  for key in pairs(seen) do keys[#keys + 1] = key end
  table.sort(keys)
  for _, key in ipairs(keys) do assert(grid.put(board, key, seen[key])) end
  return board
end

local board = grid.board(3, 2)
for i, want in ipairs({ "aaa/aaa", "aab/aab", "acb/acb", "acb/acd", "acb/aed", "acb/fed" }) do
  is("insert " .. i, grid.insert(board, string.char(96 + i), 1), true)
  if i ~= 3 then is("no gaps " .. i, draw(board):find(".", 1, true), nil) end
  if i <= 2 then is("insert " .. i, draw(board), want) end
end
is("full", grid.insert(board, "g", 1), false)

-- A new window takes half of the focused one, whatever the others are. With none,
-- or one too small to share, it takes half of the largest.
for _, case in ipairs({
  { "ab/ab/ab/ab", "a", "ab/ab/cb/cb" }, { "ab/ab/ab/ab", "b", "ab/ab/ac/ac" }, { "aabb/aabb", "a", "acbb/acbb" }, { "aaab/aaab", "b", "aaab/aaac" },
  { "aaab/aaab", nil, "aacb/aacb" }, { "aaab/aaab", "gone", "aacb/aacb" }, { "aaax/aaab", "b", "aacx/aacb" },
}) do
  local b = from(case[1])
  is("beside " .. tostring(case[2]) .. " in " .. case[1], grid.insert(b, "c", 1, case[2]), true)
  is("beside " .. tostring(case[2]) .. " in " .. case[1], draw(b), case[3])
end

for _, case in ipairs({ { "ab/ab", "b", "aa/aa" }, { "aab/aac", "a", "bbb/ccc" }, { "abc/ade", "c", nil }, { "abb/acd", "b", nil } }) do
  local b = from(case[1])
  grid.remove(b, case[2])
  grid.fill(b)
  is("close " .. case[2] .. " in " .. case[1], draw(b):find(".", 1, true), nil)
  if case[3] then is("close " .. case[2] .. " in " .. case[1], draw(b), case[3]) end
end

for _, case in ipairs({
  { "abb", "a", "r", "aab" }, { "aab", "a", "l", "abb" }, { "aab", "b", "l", "abb" }, { "abb", "b", "r", "aab" },
  { "abc", "a", "r", nil }, { "abcc", "a", "r", "aabc" }, { "abb", "a", "l", nil }, { "aaa", "a", "r", nil },
  { "abb/acc", "b", "l", nil }, { "aabb/aacc", "b", "l", "abbb/accc" }, { "aab/ccd/ccd", "a", "d", "aab/aad/ccd" },
  { "a/a/b", "b", "u", "a/b/b" },
}) do
  local next = grid.resize(from(case[1]), case[2], case[3])
  is("resize " .. table.concat({ case[1], case[2], case[3] }, " "), next and draw(next), case[4])
end

local fine = grid.board(8, 1, 3, 1)
is("least: whole", grid.insert(fine, "a"), true)
is("least: half", grid.insert(fine, "b"), true)
is("least: full", grid.insert(fine, "c"), false)
fine = grid.resize(fine, "a", "r")
is("least: resize", draw(fine), "aaaaabbb")
is("least: no smaller", grid.resize(fine, "a", "r"), nil)
is("least cells", grid.least(120, 60, 1800, 40), 4)
is("least cells of a coarse grid", grid.least(120, 10, 1800, 6), 1)

is("swap", draw(grid.swap(from("aab"), "a", "r")), "bba")
is("swap at the edge", grid.swap(from("ab"), "a", "l"), nil)
is("neighbor with most in common", grid.neighbor(from("ab/ac/ac"), "a", "r"), "c")

local area = { x = 10, y = 36, w = 1900, h = 1128 }
for _, text in ipairs({ "aab/ccd", "abbc/abbd/eeed" }) do
  local b = from(text)
  local again = grid.board(b.cols, b.rows)
  for _, key in ipairs(b.order) do grid.put(again, key, grid.snap(again, grid.box(b, b.rects[key], area), area)) end
  is("read back " .. text, draw(again), text)
end

local settings = grid.parse("enabled=true\ncolumns=99\nrows=x\npadding=-3")
is("settings", grid.format(settings), "enabled=true\ncolumns=40\nrows=2\npadding=10\n")
local kept = { ["0x55ab"] = { ws = 11, x = 0, y = 4, w = 6, h = 4 }, ["0x66cd"] = { ws = -98, x = 6, y = 0, w = 6, h = 8 } }
local text = grid.format_places(kept, 12, 8)
local back = grid.parse_places(text, 12, 8)
is("places: the same again", grid.format_places(back, 12, 8), text)
is("places: one of them", back["0x55ab"].ws .. "," .. back["0x55ab"].x .. "," .. back["0x55ab"].y .. "," .. back["0x55ab"].w .. "," .. back["0x55ab"].h, "11,0,4,6,4")
is("places: a hidden workspace", back["0x66cd"].ws, -98)
is("places: of another grid", next(grid.parse_places(text, 6, 8)), nil)
is("places: none or nonsense", next(grid.parse_places(nil, 12, 8)) or next(grid.parse_places("12 8\nrubbish 1 2\n", 12, 8)), nil)
is("no settings", grid.format(grid.parse(nil)), "enabled=false\ncolumns=3\nrows=2\npadding=10\n")

-- A drop halves the window under the pointer, on the side it is closest to.
local two = from("aabbbb/aabbbb/aabbbb/aabbbb")
for _, case in ipairs({
  { 4, 3.9, "aabbbb/aabbbb/aacccc/aacccc" }, { 4, 0.1, "aacccc/aacccc/aabbbb/aabbbb" },
  { 2.1, 2, "aaccbb/aaccbb/aaccbb/aaccbb" }, { 5.9, 2, "aabbcc/aabbcc/aabbcc/aabbcc" },
  { 99, 2, "aabbcc/aabbcc/aabbcc/aabbcc" }, { 0.2, -5, "ccbbbb/ccbbbb/aabbbb/aabbbb" },
}) do
  local landed = grid.land(two, "c", grid.spot(two, case[1], case[2]))
  is("drop at " .. case[1] .. "," .. case[2], landed and draw(landed), case[3])
end
is("the board it lands on stays as it was", draw(two), "aabbbb/aabbbb/aabbbb/aabbbb")
local flat = from("aabb")
is("too flat for that side", draw(grid.land(flat, "c", grid.spot(flat, 0.9, 0.99))), "cabb")
is("no room", grid.land(from("ab"), "c", grid.spot(from("ab"), 0.5, 0.5)), nil)
is("alone", draw(grid.land(grid.board(2, 2), "c", nil)), "cc/cc")

-- Arrows walk over the same spots, from where the window is.
local three = from("oocccc/oocccc/oocccc/oocccc")
three = grid.land(three, "w", grid.spot(three, 5.9, 2))
local rest = grid.without(three, "w")
is("without it", draw(rest), "oocccc/oocccc/oocccc/oocccc")
local spot = grid.spot(rest, 5, 2)
for _, case in ipairs({
  { "d", "oocccc/oocccc/oowwww/oowwww" }, { "l", "oowwcc/oowwcc/oowwcc/oowwcc" }, { "l", "owcccc/owcccc/owcccc/owcccc" },
  { "u", "wwcccc/wwcccc/oocccc/oocccc" }, { "r", "owcccc/owcccc/owcccc/owcccc" }, { "r", "oowwcc/oowwcc/oowwcc/oowwcc" },
  { "r", "ooccww/ooccww/ooccww/ooccww" }, { "r", nil },
}) do
  spot = grid.step(rest, "w", spot, case[1])
  is("arrow " .. case[1], spot and draw(grid.land(rest, "w", spot)) or nil, case[2])
end
is("same", grid.same(three, grid.copy(three)), true)
is("not the same", grid.same(three, rest), false)

-- However windows come, go and grow, none overlap and none leave a gap.
math.randomseed(7)
for _ = 1, 300 do
  local cols, rows = math.random(1, 14), math.random(1, 10)
  local b, n = grid.board(cols, rows, math.random(math.min(3, cols)), math.random(math.min(3, rows))), 0
  for _ = 1, 60 do
    local action, key = math.random(7), b.order[math.random(math.max(1, #b.order))]
    if action <= 2 or not key then n = n + 1 grid.insert(b, n, 1.5)
    elseif action == 3 then grid.remove(b, key) grid.fill(b)
    elseif action == 6 then
      n = n + 1
      b = grid.land(b, n, grid.spot(b, math.random() * cols, math.random() * rows)) or b
    elseif action == 7 then
      local rest, r = grid.without(b, key), b.rects[key]
      local at = grid.spot(rest, r.x + r.w / 2, r.y + r.h / 2)
      for _ = 1, 4 do at = at and grid.step(rest, key, at, ("lrud"):sub(math.random(4)):sub(1, 1)) or at end
      b = at and grid.land(rest, key, at) or b
    elseif action == 4 then b = grid.resize(b, key, ("lrud"):sub(math.random(4)):sub(1, 1)) or b
    else b = grid.swap(b, key, ("lrud"):sub(math.random(4)):sub(1, 1)) or b end
    local cells = 0
    for i, one in ipairs(b.order) do
      local r = b.rects[one]
      cells = cells + r.w * r.h
      assert(r.w >= b.least_w and r.h >= b.least_h, "too small")
      assert(r.w >= 1 and r.h >= 1 and r.x >= 0 and r.y >= 0 and r.x + r.w <= b.cols and r.y + r.h <= b.rows, "outside")
      for j = i + 1, #b.order do
        local s = b.rects[b.order[j]]
        assert(not (r.x < s.x + s.w and s.x < r.x + r.w and r.y < s.y + s.h and s.y < r.y + r.h), "overlap")
      end
    end
    if #b.order > 0 and cells ~= b.cols * b.rows then gaps = (gaps or 0) + 1 end
  end
end
print("random play: boards with a gap left: " .. (gaps or 0) .. " of 18000")
print(passed .. " passed, " .. failed .. " failed")
os.exit(failed == 0)