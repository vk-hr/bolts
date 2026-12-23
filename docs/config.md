# Config

This is what users write, or will. Bars, popups, panels, pictures, buttons, workspaces, the window's title, the clock, battery, media, the tray, notifications and your own state work: see [`examples/shell`](../examples/shell/shell.blood). **Audio, `overlay`, `background` and a calendar don't exist yet**, so examples that use them don't compile.

## Goals

1. A useful bar fits on one screen.
2. A simple config needs no message type, no update function and no setup code.
3. More power costs more code only where it is used.
4. Nothing from `ui` or any other library shows through.

**The test:** rebuild the top line from the author's `screws` desktop in clearly less code than its 330 lines of TSX, including the tray menu.

## Files

```text
~/.config/bolts/
├── settings.toml     colors, fonts, sizes, which services run
└── shell/
    ├── package.blood
    └── shell.blood
```

`bolts init` creates a working example. The directory may be read-only, for example when Home Manager installs it.

## A simple bar

```blood
namespace shell

pub fn shell(s: bolts.State, mut v: bolts.Shell) {
    for out in s.outputs {
        v.bar(out, .Top, 32) { mut b =>
            b.workspaces(out)
            b.spacer()
            b.button(s.audio.label(), .ToggleMute)
            b.text(s.clock.format("%H:%M"))
        }
    }
}
```

`shell` runs again whenever something it reads changes. It describes the whole desktop each time, and Bolts works out what to open, move or redraw.

## Your own state

Add this only when a widget has to remember something. The names `State`, `Msg` and `update` are fixed, and Bolts finds them by name. Have all three or none. Every field of `State` needs a default.

```blood
namespace shell

@derive(std.Json)
pub struct State { calendar_open: bool = false }

pub enum Msg { ToggleCalendar }

pub fn update(mut my: State, move msg: Msg, mut cmds: bolts.Cmds<Msg>) {
    match msg {
        .ToggleCalendar => my.calendar_open = !my.calendar_open
    }
}

pub fn shell(s: bolts.State, my: State, mut v: bolts.Shell<Msg>) {
    v.bar(s.primary(), .Top, 32) { mut b =>
        b.spacer()
        b.send(s.clock.format("%H:%M"), .ToggleCalendar)
    }
    if my.calendar_open {
        v.panel("calendar", s.primary(), .TopRight, 300) { mut p => p.calendar(s.clock.today) }
    }
}
```

`State` derives `std.Json` so that Bolts can carry it across a reload.

## Why not signals

Blood closures can only be passed directly to a call. They can't be kept in a variable or a struct field, so signals and stored callbacks aren't possible. Functions from state to UI are the natural fit, and they keep every change in one place.

## Surfaces

| Call | Opens |
|---|---|
| `v.bar(output, edge, size)` | A bar that reserves space |
| `b.popup(id, label)` | A button, and the popup it opens. In a popup, a submenu. See [popups](specs/popups.md) |
| `b.menu(label, click, opened)` | The same for the right button, with an action done each time it opens |
| `b.tray()` | The tray, with a menu for each item |
| `v.panel(id, output, corner, width)` | A panel that floats in a corner while you describe it |
| `v.toasts(output, corner)` | The newest notifications, until their time is up |
| `v.overlay(id, output)` | A full-output layer, for an on-screen display |
| `v.background(output)` | A layer behind windows |

A surface's id is its identity. Keep it stable across redraws and reloads.

## Battery, media, tray and notifications

Each is a part of the state, and is empty while there is nothing to show: `s.battery`, `s.players`, `s.tray` and `s.notifications`. The last two also need a [setting](#settings).

```blood
if s.battery is .Some(power) { b.text("${power.percent}%") }
b.tray()
b.popup("news", "✉ ${s.notifications.len()}") { mut p =>
    for n in s.notifications { p.notification(n) }
}
```

`b.tray()` and `v.toasts()` are made from parts that you can use too, to get something else:

| Call | Shows |
|---|---|
| `b.menu(...) { mut p => p.entries(item.id, item.menu) }` | One tray item's menu, with its submenus and check marks |
| `p.notification(n)` | One notification: a card with its picture, text and buttons |
| `p.card(id, tone, click)` | A frame with an edge in the color of `tone`, and what you put in it |
| `s.toasts()` | The notifications whose time isn't up |
| `bolts.Label { text, tone, picture, size, enabled, checked }` | More than plain text on a button |
| `bolts.short(text, most)` | The start of a text that may be long |

A tray menu needs `b.menu` with `.OpenMenu`: programs only send a menu when it opens. When it closes, Bolts tells the program.

## Actions

Built-in actions cover what Bolts already knows how to do: `.ToggleMute`, `.SetVolume`, `.FocusWorkspace`, `.MediaPlayPause`, `.ToggleSurface`, `.Lock`, `.Spawn`. The same list is available from the command line:

```sh
bolts ctl toggle-mute
bolts ctl toggle-surface calendar
```

There is no unlock action.

## Settings

```toml
[theme]
scheme = "colors.toml"       # any Base16 file, for example from Stylix or plywood
font = "Ioskeley Mono"
font_size = 14
icons = "Papirus-Dark"        # the icon theme. Adwaita if it isn't set

[services]                    # opt-in: these replace other programs
notifications = true          # instead of mako, dunst or swaync
tray_watcher = true           # instead of the tray of waybar or another bar
polkit_agent = false
clipboard_history = false

[lock]
background = "/path/to/image.png"
```

- `polkit_agent`, `clipboard_history` and `[lock]` don't work yet.
- A service that is switched off gives its name on the bus back at once, so another program can take over. If another program has the name of the notifications, Bolts says so on screen and waits for it.
- Settings reload without compiling. Bolts notices changes of files that are directly in the config folder.
- A scheme's path starts at the config folder.
- A wrong value is reported on screen, and the previous value stays in use.
- Colors use Base16 names: `base00` to `base0F`. Configs read roles, which map to them: `s.theme.fg()`, `bg()`, `muted()`, `accent()` and `urgent()`.
- The lock screen reads only this file.

## Errors

A broken config never leaves an empty screen. The last working version keeps running and shows the compiler's message with its file and line. A click hides the message. `bolts check` prints the same message in a terminal, and what is wrong in `settings.toml` except for a font that doesn't exist.

A config can also crash while it runs, for example with `s.outputs[0]` while no monitor is on. Bolts starts it again, and if that doesn't help, tries again when something on the desktop changes.

## Cost to users

Everyone who writes a config needs the Blood compiler and Clang. The Nix package supplies both, and is 2.4 GB with everything it needs, most of it Clang. Configs are native code with the user's full permissions, so only run ones you trust.
