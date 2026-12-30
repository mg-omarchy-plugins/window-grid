-- lua tests/hyprland_test.lua, from the plugin's folder
-- The half of grid.lua that talks to Hyprland, with a small stand-in for it.
local failed, passed = 0, 0
local function is(what, got, want)
  if got == want then passed = passed + 1 else failed = failed + 1 print("FAIL " .. what .. ": got " .. tostring(got) .. ", want " .. tostring(want)) end
end

local files, configured = {}, 0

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
  dsp = anything(), dispatch = function() end, bind = anything(), unbind = function() end,
  config = function() configured = configured + 1 end,
  timer = function() return { set_enabled = function() end } end,
  get_config = function() return 0 end,
  on = function() end,
  get_windows = function() return {} end,
}

local layouts = 0
hl.layout = { register = function() layouts = layouts + 1 end }
files["/test/omarchy/window-grid.conf"] = "enabled=true\ncolumns=12\nrows=6\npadding=10\n"
dofile("grid.lua").setup()
is("no layout", layouts, 0)
mg_window_grid.set(8, 4, 20)
is("saved", files["/test/omarchy/window-grid.conf"], "enabled=true\ncolumns=8\nrows=4\npadding=20\n")
mg_window_grid.off()
is("off", files["/test/omarchy/window-grid.conf"], "enabled=false\ncolumns=8\nrows=4\npadding=20\n")
is("leaves the layout and gaps", configured, 0)

print(passed .. " passed, " .. failed .. " failed")
os.exit(failed == 0)
