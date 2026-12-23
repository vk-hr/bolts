# Popups, panels and pictures

What a config can show beside bars, from milestone 2.

## In a config

```blood
v.bar(out, .Top, 32) { mut b =>
    b.spacer()
    b.popup("clock", s.clock.format("%H:%M")) { mut p =>     // a button that opens this below itself
        p.text(s.clock.format("%A, %d %B"))
        p.row { mut r => r.text("Up since"); r.spacer(); r.text("Monday") }
        p.separator()
        p.button("Lock", .Spawn { command: ["loginctl", "lock-session"] })
    }
}
v.panel("toasts", out, .TopRight, 360) { mut p => ... }   // floats while it is described
```

- **Bolts remembers whether a popup is open**, not the config. So a menu needs no message type. The closure runs each time and only describes.
- One popup is open at a time, plus its submenus. A click outside or on its button again closes it. So does a button in it, except for what is often done again, such as the next track. `send` leaves it open. Escape follows with the keyboard in milestone 3.
- A popup with nothing in it has no window. It opens once it has something, so a menu can be asked for when it opens.
- The closures of closed popups run too. A crash in one stops the whole config.
- What doesn't fit on the monitor scrolls.
- Its identity is the bar and the id it gets, so it stays open when other widgets come and go, and after a reload if it is still there.
- A panel floats in a corner over windows, takes no room from them, and is there as long as the config describes it. Its id identifies it.
- When a popup with a tray menu closes, for whatever reason, `.CloseMenu` is done, so the program is told.
- Both hold a column of widgets, of type `bolts.Panel`. `row` puts widgets beside each other, with those of a bar. The height comes from the content, and so does a popup's width, up to what fits on the monitor. Text wraps.
- `overlay` and `background` aren't in this milestone.

## Windows

- A popup is an `xdg_popup` of the bar's layer surface, through `zwlr_layer_surface_v1.get_popup`, with a grab from the press that opened it. The compositor then reports clicks outside.
- The positioner names the button's rectangle and lets the compositor flip and slide it.
- The compositor only reports clicks outside our own surfaces. For those, Bolts closes what comes after the clicked surface.
- Popups close in the reverse of the order they opened in. One opens after its parent was drawn.
- Problems are on the overlay layer, above popups.
- A panel is a layer surface with two anchors and no exclusive zone.
- A submenu is a popup of a popup.
- The size is known before the surface opens, because the config library measures text. If it changes, a popup is repositioned.

## Pictures

App icons, covers and tray icons are pixels that the config never sees. `bolts.Picture` is a number in the state, and `b.picture(p, size)` shows it.

- The shell process keeps the pixels: 4 bytes per pixel, red, green, blue, alpha, not multiplied. Every window that shows one gets a copy.
- Numbers go from 1 to 256, which is what the renderer holds, and 0 is no picture. What a number shows never changes while the state has it. New pictures take the next free number in turn, so that one isn't used again at once.
- A picture has at most 256 pixels per side. Larger ones are made smaller first.

## Icons

The `xdg` library finds icons by name, following the [icon theme specification](https://specifications.freedesktop.org/icon-theme-spec/latest/). It reads folders, so its functions need `Fs`. `bolts.pictures` decodes what it finds: PNG, JPEG and SVG, from files or bytes, and the raw pixels that notifications and tray items send. All of it is untrusted: sizes are limited before decoding, and a picture that can't be read is no picture.

- PNG and JPEG have at most 4096 by 4096 pixels, and SVG files 512 KB.
- The `svg` package can't be interrupted, and a file made to be slow still takes seconds. So SVG is only drawn from icon folders, including a tray item's `IconThemePath`, and at the size that is shown. Files that a notification or a player names by path must be PNG or JPEG.
- It draws no clip paths, masks or filters. Of 1768 icons compared with librsvg, 30 look clearly different.
- For an app's own icon, names aren't shortened: `discord-canary` isn't `discord`.
- No standard says where the user's icon theme is set, so `settings.toml` has `theme.icons`. Without it, it is Adwaita.
- A picture whose name ends in `-symbolic` gets the theme's text color, and again when the theme changes.

## Done when

- [x] A click on a bar's button opens a popup, and a click outside closes it, on a real niri
- [x] A panel appears and goes with the state
- [x] A popup near the edge stays on the monitor, at scale 1.5 too
- [x] An icon found by name shows in a bar
