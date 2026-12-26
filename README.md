# Window grid

Tiles windows on a grid you pick, for [Omarchy](https://omarchy.org). Windows
cover whole cells, stretch over the cells nobody uses, and move and grow by
cells. Drag a window onto another one to split it there. A new window takes half of the focused one. When no window can be split
any further, the next one floats in the middle. On very fine grids no window gets smaller than about 120 by 80 pixels.

On super wide screens the windows stay in the middle and use the edges last.

## Install

```sh
omarchy plugin add https://github.com/mg-omarchy-plugins/window-grid
omarchy plugin enable mg.window-grid
```

Then add this to the end of `~/.config/hypr/hyprland.lua`:

```lua
dofile(os.getenv("HOME") .. "/.config/omarchy/plugins/mg.window-grid/grid.lua").setup()
```

Nothing changes until you pick a grid.

## Keys

| Keys | |
|---|---|
| `Super+T` | Pick columns, rows and padding |
| `Super+arrows` | Go to another window (Omarchy's own) |
| `Super+Ctrl+arrows` | Trade places with the window there |
| `Super+Shift+arrows` | Move the window's right or lower edge, or the opposite one at the edge of the screen or when the middle would be left empty |
| `Super+Ctrl+Shift+arrows` | Place the window beside another one, as with the mouse |
| `Super+Alt+T` | Float or tile a window, which was `Super+T` |

`Super+Ctrl+Left/Right` no longer switches windows in a group; `Super+Alt+Tab`
does that too. Without a grid, move and resize work on Omarchy's tiling, and on
floating windows by pixels.

## Dragging

Drag a window by its title bar, or from anywhere in it with `Super` held. The
window under the pointer is split in two, and the dragged one takes the half on
the side the pointer is closest to. A highlight shows that half before you let
go. If the window cannot be split that way, it is split the other way. A window
let go of right where it was picked up stays where it was.

`Super+Ctrl+Shift+arrows` go through the same places. The windows move along
right away. `Esc` before you let go of the keys puts everything back. At the edge of the screen the window goes to the next
monitor, which is what these keys do in Omarchy.

## Super wide screens

On a screen at least three times as wide as it is high, such as 32:9, the outer
quarters are sides. They stay free for as long as they can:

```
1 window     │      │      A      │      │
2 windows    │      │  A   │  B   │      │
3 windows    │  C   │  A   │  B   │      │
4 windows    │  C   │  A   │  B   │  D   │
```

The third window takes the side closer to the focused one. From the fifth on, a
new window takes half of the focused one. When a window closes, the others slide
in toward the middle, so the sides empty first. One that is left alone gets the
whole middle.

You can put a window on a free side yourself: drag it there, or use
`Super+Ctrl+Shift+arrows`. `Super+Shift+Right` grows a window into the right one.

- The grid needs at least 4 columns to have sides. They are exact quarters when
  the columns can be divided by 4.
- When a workspace goes to another kind of screen, as when the monitor is
  unplugged, its windows cover that whole screen. Back on the wide one they are
  where they were.
- Other screens work as before.

To turn this off, or to have it on less wide screens too:

```lua
dofile(os.getenv("HOME") .. "/.config/omarchy/plugins/mg.window-grid/grid.lua").setup({
  sides = false, -- or 2.3, for screens at least that many times as wide as high
})
```

## Your own keys

Choose your own, or `false` for none:

```lua
dofile(os.getenv("HOME") .. "/.config/omarchy/plugins/mg.window-grid/grid.lua").setup({
  selector = "SUPER + G",
  move = "SUPER + CTRL",       -- held with the arrows
  resize = "SUPER + SHIFT",
  place = "SUPER + CTRL + SHIFT",
  focus = "SUPER + ALT",
  float = false,
})
```

The selector shows the whole screen and how it is split, up to 40 columns and 40
rows. Left and right change the columns, up and down the rows, `+` and `-` the
padding. `Enter` applies, `x` turns the grid off, `Esc` leaves it. The mouse
works too, with the buttons or the wheel over a number.

## Notes

- One grid for all workspaces. A workspace with an Omarchy layout of its own
  (scrolling, floating) keeps it.
- The settings are in `~/.config/omarchy/window-grid.conf`.
- A Hyprland reload keeps windows where they are.

## Tests

```sh
lua tests/grid_test.lua
lua tests/hyprland_test.lua
```

## License

[MIT](LICENSE)