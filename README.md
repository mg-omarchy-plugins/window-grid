# Window grid

[![Version](https://img.shields.io/github/v/release/mg-omarchy-plugins/window-grid?label=version)](https://github.com/mg-omarchy-plugins/window-grid/releases)

A grid for floating windows, for [Omarchy](https://omarchy.org). You place and
size windows yourself, with the mouse or the keys, and each one lands on the
lines of a grid you pick. Nothing moves a window but you: one that opens, closes
or moves changes no other.

## Install

```sh
omarchy plugin add https://github.com/mg-omarchy-plugins/window-grid
omarchy plugin enable mg.window-grid
```

Then add this to the end of `~/.config/hypr/hyprland.lua`:

```lua
dofile(os.getenv("HOME") .. "/.config/omarchy/plugins/mg.window-grid/grid.lua").setup()
```

The grid is for floating windows, so make workspaces float:

```sh
omarchy hyprland workspace layout default floating
```

That leaves a workspace with windows on it as it is, and saves the layout it has
as its own. `Super+L` switches the one in front.

Nothing snaps until you pick a grid with `Super+T`.

## With the mouse

Drag or resize a window as on any floating desktop: by its title bar or border,
or from anywhere in it with `Super` held (left button to move, right to resize).
It is free while you hold it, and a highlight shows where it will land. When you
let go, each edge goes to the nearest line. A window that was only moved keeps
its size, on another screen too.

The plugin sees the mouse button go down and come up. Where a press does not
reach it, which may be so for a drag by a title bar, the window lands once it
has rested for a quarter of a second, and is picked up again when you move on.

## Keys

| Keys | | In Omarchy these |
|---|---|---|
| `Super+T` | Pick columns, rows and padding | floated or tiled a window |
| `Super+Alt+T` | Float or tile a window | |
| `Super+Ctrl+arrows` | Move the window one cell | switched windows in a group (left and right) |
| `Super+Shift+arrows` | Right and up make it one cell larger, left and down smaller | swapped tiled windows |
| `Super+Alt+arrows` | Switch places with the nearest window that way | moved a window into a group |
| `Super+Shift+Return` | Fill the room that no other window is on | opened the browser |
| `Super+Ctrl+Shift+arrows` | Go beside another window, which is cut in two | moved the window to another monitor |

`Super+arrows` go to another window, as in Omarchy.

**Resize.** The right edge moves for left and right, the upper edge for up and
down. When that edge is at the edge of the screen the opposite one moves, so a
window at the edge stays there.

**Fill.** A window with room around it grows into that room. One that lies on
top of others goes to the largest hole they leave.

**Split.** The first press takes the near half of the nearest window that way.
The next press takes its far half. The one after that gives that window its
whole place back and goes on to the next window. Past the last one the window
goes to the next monitor, which is what these keys do in Omarchy. `Esc` before
you let go of the keys puts both windows back. A window too small to be cut that
way is cut the other way. The place a window leaves stays empty.

On a window that is not on the grid, and with the grid turned off, each key does
what it did before: move and resize go by 80 pixels, the others are Omarchy's.

## Your own keys

Choose your own, or `false` for none:

```lua
dofile(os.getenv("HOME") .. "/.config/omarchy/plugins/mg.window-grid/grid.lua").setup({
  selector = "SUPER + G",
  move = "SUPER + CTRL",       -- held with the arrows
  resize = "SUPER + SHIFT",
  swap = "SUPER + ALT",
  place = "SUPER + CTRL + SHIFT",
  fill = false,                -- Super+Shift+Return opens the browser again
  focus = false,
  float = "SUPER + ALT + T",
})
```

The selector shows the whole screen and how it is divided, up to 40 columns and
40 rows. Left and right change the columns, up and down the rows, `+` and `-`
the padding. `Enter` applies and puts every window on the new lines, `x` turns
the grid off, `Esc` leaves it. The mouse works too, with the buttons or the
wheel over a number.

## Notes

- Only ordinary windows that Omarchy's floating mode floated are on the grid.
  Dialogs, apps that float by a rule of their own, pinned and full screen
  windows, tiled windows and the scratchpad are left alone.
- A new window opens in the middle, on the lines. If that is exactly where
  another one is, it goes one cell right and down.
- Windows may overlap. On very fine grids no window gets smaller than about 120
  by 80 pixels.
- One grid for all workspaces and screens. A window that comes to another screen
  goes onto the lines there. A workspace that comes to another screen keeps its
  windows on the cells they had.
- When a screen is unplugged, or drops out for a moment as it wakes from sleep,
  its windows wait on another screen, on the same cells. When it is back they
  go exactly where they were on it, unless you took them to another workspace
  or picked a new grid in between.
- Turning the grid off leaves every window where it is.
- The settings are in `~/.config/omarchy/window-grid.conf`.
- The title bars that the `mg.named-workspaces` plugin gives named windows stay
  inside the cell. Omarchy's own title bars on floating windows are not
  counted: they sit above the cell of their window, over the padding and
  whatever is there.
- An app that sizes itself in steps, such as a terminal, ends a little short of
  its lines.

## Coming from 0.3

Up to 0.3 this was a tiling layout. It no longer tiles: windows stay where you
put them, and the sides of super wide screens and dropping a window on another
one to split it are gone.

- `sides` in `setup()` is ignored.
- A key you gave in `setup()` wins over the usual key of another. With
  `focus = "SUPER + ALT"`, as the README once had it, swap has no keys until you
  give it some.
- A workspace that was saved with the old layout tiles the usual way. Delete its
  file in `~/.local/state/omarchy/workspace-layouts/`, or switch it with
  `Super+L`.

## Tests

```sh
lua tests/grid_test.lua
lua tests/hyprland_test.lua
```

## Versions

The [releases page](https://github.com/mg-omarchy-plugins/window-grid/releases) says what changed in each version. The first number goes up when the plugin stops working the way it did, the middle one for new features, the last one for fixes. `omarchy plugin update mg.window-grid` brings the newest.

## License

[MIT](LICENSE)
