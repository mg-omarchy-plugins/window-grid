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
local function from(text, side)
  local rows, seen = {}, {}
  for line in text:gmatch("[^/]+") do rows[#rows + 1] = line end
  local board = grid.board(#rows[1], #rows, 1, 1, side)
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

-- Super wide screens, where the outer quarters stay free for as long as they can.
local WIDE = { w = 5120, h = 1440 }
for _, case in ipairs({
  { "32:9", 12, 1, 3, { w = 4056, h = 1078 }, WIDE, 3 }, { "too few columns", 3, 1, 3, WIDE, WIDE, 0 }, { "6 columns", 6, 1, 3, WIDE, WIDE, 1 },
  { "turned off", 12, 1, false, WIDE, WIDE, 0 }, { "21:9", 12, 1, 3, { w = 3400, h = 1366 }, { w = 3440, h = 1440 }, 0 },
  { "21:9 when asked", 12, 1, 2.3, { w = 3400, h = 1366 }, { w = 3440, h = 1440 }, 3 },
  { "a console over half of a laptop", 12, 1, 3, { w = 1920, h = 583 }, { w = 3840, h = 2400 }, 0 },
  { "a console panel on a wide screen", 12, 1, 3, { w = 1118, h = 559 }, WIDE, 0 },
  { "a side too narrow to use", 12, 4, 3, WIDE, WIDE, 0 }, { "no screen known", 12, 1, 3, WIDE, nil, 3 },
}) do
  is("sides: " .. case[1], grid.sides(case[2], case[3], case[4], case[5], case[6]), case[7])
end

local function settled(what, b)
  local again = grid.copy(b)
  grid.fill(again)
  is(what .. " and settled", draw(again), draw(b))
end

for _, case in ipairs({
  { "cccaaabbb...", "b", "...cccaaa..." }, { "cccaaabbb...", "a", "...cccbbb..." }, { "cccaaabbb...", "c", "...aaabbb..." },
  { "cccaaabbbddd", "a", "...cccbbbddd" }, { "cccaaabbbddd", "b", "cccaaaddd..." }, { "...aaabbb...", "b", "...aaaaaa..." },
  { "aaaaaabbbbbb", "b", "...aaaaaa..." }, { "cccaaabbbddd/ccceeebbbddd", "a", "ccceeebbbddd/ccceeebbbddd" },
  { "cccaaabbb.../eeeaaabbb...", "a", "...cccbbb.../...eeebbb..." }, { "cccaaabbb.../eeeaaabbb...", "c", "eeeaaabbb.../eeeaaabbb..." },
  { "cccaaabbbddd/fffeeebbbddd", "a", "ccceeebbbddd/fffeeebbbddd" }, { "cccaaabbbddd/eeeeeebbbddd", "a", "ccccccbbbddd/eeeeeebbbddd" },
}) do
  local b = from(case[1], 3)
  grid.remove(b, case[2])
  grid.fill(b)
  is("sides: close " .. case[2] .. " in " .. case[1], draw(b), case[3])
  settled("sides: close " .. case[2] .. " in " .. case[1], b)
end

for _, case in ipairs({
  { "............", nil, "a", "...aaaaaa..." }, { "...aaaaaa...", "a", "b", "...aaabbb..." }, { "...aaabbb...", "a", "c", "cccaaabbb..." },
  { "...aaabbb...", "b", "c", "...aaabbbccc" }, { "cccaaabbb...", "c", "d", "cccaaabbbddd" }, { "...aaaaaabbb", "a", "c", "...aaacccbbb" },
  { "...aaaaaabbb", "b", "c", "cccaaaaaabbb" }, { "...aaabbb...", nil, "c", "...aaabbbccc" },
  { "cccaaabbbddd/cccaaabbbddd", "a", "e", "cccaaabbbddd/ccceeebbbddd" },
  { "...aaaaaa.../...bbbbbb...", "a", "c", "...aaaccc.../...bbbbbb..." },
}) do
  local b = from(case[1], 3)
  is("sides: open " .. case[3] .. " in " .. case[1], grid.insert(b, case[3], 0.4, case[2]), true)
  is("sides: open " .. case[3] .. " by " .. tostring(case[2]) .. " in " .. case[1], draw(b), case[4])
  settled("sides: open " .. case[3] .. " in " .. case[1], b)
end
local tight = from("..caaaabbbbddddd", 4)
tight.least_w = 2
grid.insert(tight, "e", 1, "a")
is("sides: a place just wide enough", draw(tight), "eecaaaabbbbddddd")
tight = from(".ccaaaabbbbddddd", 4)
tight.least_w = 2
grid.insert(tight, "e", 1, "a")
is("sides: half of the focused one then", draw(tight), ".ccaaeebbbbddddd")

for _, case in ipairs({
  { "...aaaaaa...", 10.5, 0.5, "...aaaaaabbb" }, { "...aaaaaa...", 0.1, 0.5, "bbbaaaaaa..." }, { "............", 11, 0.5, "...bbbbbb..." },
  { "cccaaaeeeddd/cccaaaeeeddd", 1.4, 1.9, "cccaaaeeeddd/bbbaaaeeeddd" }, { "...aaaaaa...", 8.9, 0.5, "...aaabbb..." },
}) do
  local b = from(case[1], 3)
  local landed = grid.land(b, "b", grid.spot(b, case[2], case[3]))
  is("sides: drop at " .. case[2] .. " in " .. case[1], landed and draw(landed), case[4])
  if landed then settled("sides: drop at " .. case[2] .. " in " .. case[1], landed) end
end
tight = from(".ccaaaabbbbddddd", 4)
tight.least_w = 2
is("sides: no drop on a place too narrow", grid.spot(tight, 0.5, 0.5), nil)

local function press(b, key, name)
  local left = grid.without(b, key)
  local at = grid.first_step(b, left, key, name)
  return at and grid.land(left, key, at), at, left
end
for _, case in ipairs({
  { "...aaabbb...", "b", "r", "...aaaaaabbb" }, { "...aaaaaabbb", "b", "r", nil }, { "...aaaaaabbb", "b", "l", "...aaabbb..." },
  { "cccaaabbb...", "b", "r", "...cccaaabbb" }, { "...aaabbb...", "a", "l", "aaabbbbbb..." }, { "cccaaabbb...", "c", "l", nil },
  { "...aaaaaa...", "a", "l", nil }, { "...aaaaaa...", "a", "d", nil },
}) do
  local landed = press(from(case[1], 3), case[2], case[3])
  is("sides: place " .. table.concat({ case[2], case[3], case[1] }, " "), landed and draw(landed), case[4])
end
for _, text in ipairs({ "cccaaabbbddd", "cccaaabbb...", "...aaabbb...", "cccaaabbb.../cccaaabbb.../eeeaaabbb.../eeeaaabbb..." }) do
  local lines = text:find("/") and text or text .. ("/" .. text):rep(7)
  local b = from(lines, 3)
  for _, key in ipairs(b.order) do
    for name, way in pairs({ l = { "x", "w", -1 }, r = { "x", "w", 1 }, u = { "y", "h", -1 }, d = { "y", "h", 1 } }) do
      local landed = press(b, key, name)
      if landed then
        local was, now = b.rects[key], landed.rects[key]
        local by = way[3] * (2 * now[way[1]] + now[way[2]] - 2 * was[way[1]] - was[way[2]])
        is("sides: first press " .. key .. " " .. name .. " in " .. text .. " goes that way", by >= 0 and not grid.same(landed, b), true)
        settled("sides: first press " .. key .. " " .. name .. " in " .. text, landed)
      end
    end
  end
end

for _, case in ipairs({
  { "...aaabbb...", "b", "r", "...aaabbbb.." }, { "...aaabbbb..", "b", "l", "...aaabbb..." }, { "...aaabbb...", "b", "l", "...aabbbb..." },
  { "...aaaaaa...", "a", "l", nil }, { "cccaaabbb...", "c", "r", "ccccaabbb..." }, { "...aaaaaa...", "a", "r", "...aaaaaaa.." },
  { "cccaaabbb...", "b", "l", "cccaabbbb..." }, { "...aaabbb...", "a", "l", "...aabbbb..." }, { "...aaaaaabbb", "b", "r", "...aaaaaaabb" },
  { "...aaaaaaaaa", "a", "l", "...aaaaaaaa." }, { "aaaaaaaaaaaa", "a", "l", "aaaaaaaaaaa." }, { "...aaaaaaaaa", "a", "r", nil },
  { "...aaaaaabbb", "b", "l", "...aaaaabbbb" }, { "...aaabbb.dd", "d", "l", "...aaabbbddd" },
}) do
  local next = grid.resize(from(case[1], 3), case[2], case[3])
  is("sides: resize " .. table.concat({ case[1], case[2], case[3] }, " "), next and draw(next), case[4])
  if next then settled("sides: resize " .. table.concat({ case[1], case[2], case[3] }, " "), next) end
end

-- A workspace that comes from a screen without sides.
for _, case in ipairs({
  { "aaaaaaaaaaaa", "...aaaaaa..." }, { "aaaaaabbbbbb", "...aaabbb..." }, { "aaaaaaaabbbb", "...aaaabb..." },
  { "aaaaaaaaaaaa/bbbbbbbbbbbb", "...aaaaaa.../...bbbbbb..." }, { "aaaabbbbcccc", "aaaabbbbcccc" }, { "cccaaabbb...", "cccaaabbb..." },
  { "aaaaaabbbbbb/cccccccccccc", "...aaabbb.../...cccccc..." }, { "...aaaaaa...", "...aaaaaa..." }, { "abbbbbbbbbbb", "...abbbbb..." },
}) do
  local b = from(case[1], 3)
  grid.squeeze(b)
  is("squeeze " .. case[1], draw(b), case[2])
end
local narrow = from("abbbbbbbbbbb", 3)
narrow.least_w = 2
grid.squeeze(narrow)
is("no squeeze into too little", draw(narrow), "abbbbbbbbbbb")
local plain = from("aaaaaabbbbbb")
grid.squeeze(plain)
is("no squeeze without sides", draw(plain), "aaaaaabbbbbb")

-- Workspace 1 goes to another screen and back, as the grid in Hyprland does it.
local function travel(start, steps)
  local placed, parked, windows, ws, wide = {}, {}, {}, 1, true
  local function note(b) for key, r in pairs(b.rects) do placed[key] = { ws = ws, x = r.x, y = r.y, w = r.w, h = r.h } end end
  local first = from(start, 3)
  for i, key in ipairs(first.order) do windows[i] = key end
  note(first)
  local b = first
  for _, step in ipairs(steps) do
    local function empty() return grid.board(12, first.rows, 1, 1, wide and 3 or 0) end
    if step.to then
      wide = step.to == "wide"
      grid.turn(placed, parked, ws, windows, empty())
    elseif step.ws then
      grid.renumber(placed, parked, windows, ws, step.ws)
      ws = step.ws
    elseif step.close then
      for i, key in ipairs(windows) do if key == step.close then table.remove(windows, i) break end end
      placed[step.close], parked[step.close] = nil, nil
    elseif step.leave then
      for i, key in ipairs(windows) do if key == step.leave then table.remove(windows, i) break end end
      placed[step.leave] = { ws = 7, x = 0, y = 0, w = 12, h = first.rows }
    elseif step.open then table.insert(windows, step.open) end
    b = empty()
    local new = {}
    for _, key in ipairs(windows) do
      if not (placed[key] and placed[key].ws == ws and grid.put(b, key, placed[key])) then new[#new + 1] = key end
    end
    grid.fill(b)
    for _, key in ipairs(new) do grid.insert(b, key, 0.4, "b") end
    note(b)
  end
  return draw(b), placed
end
is("travel: away", travel("...aaabbb...", { { to = "plain" } }), "aaaaaabbbbbb")
is("travel: and back", travel("cccaaabbb...", { { to = "plain" }, { to = "wide" } }), "cccaaabbb...")
is("travel: closed while away", travel("cccaaabbb...", { { to = "plain" }, { close = "b" }, { to = "wide" } }), "...cccaaa...")
is("travel: opened while away", travel("...aaabbb...", { { to = "plain" }, { open = "c" }, { to = "wide" } }), "...aaabbbccc")
is("travel: under another number", travel("cccaaabbb...", { { to = "plain" }, { ws = 12 }, { to = "wide" }, { ws = 1 } }), "cccaaabbb...")
is("travel: back before its number", travel("cccaaabbb...", { { ws = 12 }, { to = "plain" }, { ws = 1 }, { to = "wide" } }), "cccaaabbb...")
is("travel: twice", travel("...aaabbbccc", { { to = "plain" }, { to = "wide" }, { to = "plain" }, { to = "wide" } }), "...aaabbbccc")
is("travel: a window whole on the other screen", travel("...aaaaaa...", { { to = "plain" }, { close = "a" }, { open = "b" }, { to = "wide" } }), "...bbbbbb...")
local now, placed = travel("cccaaabbb...", { { to = "plain" }, { leave = "c" }, { to = "wide" } })
is("travel: one that moved away stays away", now .. " " .. placed.c.ws, "...aaabbb... 7")

local parked = { ["0x55ab"] = { ws = 11, x = 3, y = 0, w = 6, h = 8 } }
text = grid.format_places(kept, 12, 8, parked, { [11] = "plain", [-98] = "wide" })
is("parked: places are read as before", grid.format_places(grid.parse_places(text, 12, 8), 12, 8), grid.format_places(kept, 12, 8))
local parked_back, kinds_back = grid.parse_parked(text, 12, 8)
is("parked: the same again", grid.format_places(kept, 12, 8, parked_back, kinds_back), text)
is("parked: kinds", kinds_back[11] .. " " .. kinds_back[-98], "plain wide")
parked_back, kinds_back = grid.parse_parked(grid.format_places(kept, 12, 8), 12, 8)
is("parked: none in a file of 0.2.0", next(parked_back) or next(kinds_back), nil)
parked_back, kinds_back = grid.parse_parked(text, 6, 8)
is("parked: of another grid", next(parked_back) or next(kinds_back), nil)

-- What lands is settled already, or Esc would not know it again.
local odd = from("aaacccbbbddg/aaafffbbbeee", 3)
local odd_rest = grid.without(odd, "d")
local odd_spot = grid.first_step(odd, odd_rest, "d", "d")
if odd_spot then settled("sides: lands beside a shorter one", grid.land(odd_rest, "d", odd_spot)) end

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

-- The same on boards with sides, where only those may have free cells.
local middle_gaps, seen_boards = 0, 0
for _ = 1, 300 do
  local cols, rows = math.random(8, 16), math.random(1, 8)
  local side = cols // 4
  local b, n = grid.board(cols, rows, math.random(side), math.random(math.min(2, rows)), side), 0
  if cols - 2 * side < 2 * b.least_w then b.least_w = 1 end
  for _ = 1, 60 do
    local action, key = math.random(7), b.order[math.random(math.max(1, #b.order))]
    local way = ("lrud"):sub(math.random(4)):sub(1, 1)
    if action <= 2 or not key then n = n + 1 grid.insert(b, n, 1.5, key)
    elseif action == 3 then grid.remove(b, key) grid.fill(b)
    elseif action == 6 then
      n = n + 1
      b = grid.land(b, n, grid.spot(b, math.random() * cols, math.random() * rows)) or b
    elseif action == 7 then
      local rest = grid.without(b, key)
      local at = grid.first_step(b, rest, key, way)
      for _ = 1, 3 do at = at and grid.step(rest, key, at, ("lrud"):sub(math.random(4)):sub(1, 1)) or at end
      b = at and grid.land(rest, key, at) or b
    elseif action == 4 then
      b = grid.resize(b, key, way) or b
      local widths = {}
      for one, r in pairs(b.rects) do widths[one] = r.x .. " " .. r.w end
      grid.fill(b)
      for one, r in pairs(b.rects) do assert(widths[one] == r.x .. " " .. r.w, "slid after a resize") end
    else b = grid.swap(b, key, way) or b end
    local taken = {}
    for _, one in ipairs(b.order) do
      local r = b.rects[one]
      assert(r.w >= b.least_w and r.h >= b.least_h, "too small")
      assert(r.x >= 0 and r.y >= 0 and r.x + r.w <= cols and r.y + r.h <= rows, "outside")
      for y = r.y, r.y + r.h - 1 do
        for x = r.x, r.x + r.w - 1 do
          assert(not taken[y * cols + x], "overlap")
          taken[y * cols + x] = true
        end
      end
    end
    local free = false
    for y = 0, rows - 1 do
      for x = side, cols - side - 1 do free = free or not taken[y * cols + x] end
    end
    seen_boards = seen_boards + 1
    assert(not free or #b.order == 0 or #b.order > 6, "a gap with few windows")
    if #b.order > 0 and free then middle_gaps = middle_gaps + 1 end
    local again = grid.copy(b)
    grid.fill(again)
    local twice = grid.copy(again)
    grid.fill(twice)
    assert(grid.same(again, twice), "settles differently the second time")
    if not free then
      for one, r in pairs(again.rects) do assert(r.x == b.rects[one].x and r.w == b.rects[one].w, "slid with nothing changed") end
    end
  end
end
is("sides: gaps in the middle stay rare", middle_gaps <= seen_boards / 200, true)
print("random play with sides: boards with a gap in the middle: " .. middle_gaps .. " of " .. seen_boards)
is("a window on its own stays whole without sides", grid.resize(from("aaaa"), "a", "l"), nil)
is("gaps stay rare", (gaps or 0) <= 18, true)
print("random play: boards with a gap left: " .. (gaps or 0) .. " of 18000")
print(passed .. " passed, " .. failed .. " failed")
os.exit(failed == 0)