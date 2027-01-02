# Config

This is what users write, or will. Bars, popups, panels, overlays, OSD, sliders, text fields, pictures, buttons, workspaces, the window's title, the clock, battery, media, audio, brightness, network, Bluetooth, tray, notifications, apps, clipboard history, Polkit prompts, lock screen, `bolts ctl`, and your own state work: see [`examples/shell`](../examples/shell/shell.blood).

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

## Preview a Luau shell

Run these commands from the repository root to render the [Luau example](../examples/luau-shell/shell.luau) and inspect its layout.

```sh
bolts preview --config examples/luau-shell --output shell.png
bolts preview --config examples/luau-shell --width 1280 --height 720 --scale 1.5 --inspect --output layout.png
```

For your own shell, use `bolts init --luau` in a fresh config, then `bolts preview`. The default output is `preview.png` in the current directory. `--config` accepts a config root containing `shell/` or the directory containing `shell.luau` or `init.luau` directly. Bolts reads `settings.toml` from the supplied directory. Blood configs continue to use `bolts check` and `bolts run`.

The preview draws the initial surfaces onto a transparent 1920 × 1080 output named `eDP-1`. Width and height are logical pixels. Scale defaults to 1 and accepts 0.5 through 4, rounded to the nearest 1/120. The second command above produces a 1920 × 1080 PNG. Each logical and physical axis must fit in 8192 pixels, and the PNG can contain up to 16,777,216 pixels.

`--inspect` outlines painted rectangles and text runs in cyan. Green outlines mark the surface's input regions, including the whole surface when it accepts input everywhere. A red outline means input passes through.

The renderer needs fonts and a Vulkan driver. Software Vulkan works without a display server. The sample state has workspace 1 focused, a window titled "Bolts", and a fixed clock at 22:13 UTC. The preview starts no desktop services. It simulates layer placement and reserved bar space. Compositor blur, live captures and interactive changes are absent. Fonts and driver versions can affect the pixels.

Use `bolts preview --print-state > state.json` to save the sample. This needs no config and leaves out `io`. Run `bolts types` to see the Luau `State` type and the fields of each item.

You can also start with a few fields. Save this as `state.json` and put a cover named `cover.png` beside it.

```json
{
  "audio": {
    "sink": { "id": 1, "name": "main", "description": "Speakers", "volume": 42 }
  },
  "players": [
    { "id": "radio", "name": "Radio", "playback": "Playing",
      "title": "Night Train", "cover": { "file": "cover.png" } }
  ],
  "notifications": [
    { "id": 1, "app": "Timer", "title": "Tea is ready", "unix": 1700003590, "toast": true }
  ],
  "clock": { "unix": 1700003600 }
}
```

```sh
bolts preview --config examples/luau-shell --state state.json --output shell.png
```

Objects override the sample field by field. Lists replace whole lists. Each list item starts with the defaults for its type. Use `null` to clear an optional field. Leave out `outputs`, `theme` and `file_pictures`. The output size comes from `--width` and `--height`, the theme from `settings.toml`, and file pictures from requests in the config.

For an `icon`, `cover` or `picture`, use a PNG, JPEG or SVG file. Paths can be absolute or relative to the state file. A file that cannot be read stops the preview. A state can have up to 192 different pictures. Use `null` or `{ "id": 0 }` for no picture. Other picture IDs belong to a running shell.

Use `--emit panel volume` to send one IPC event to the config's `on_ipc` handler before drawing. The target is `panel` and the optional payload is `volume`. The preview applies overlay toggles from handlers, then `--open ID` if given. It ignores other actions.

### Supply answers to `on_io`

A shell often shows what a command or a file told it. Add a list named `io` to the state file to supply that content. The shell then gets `started`, and its `on_io` handler gets your answers. For example, save this as `state.json` and the shell below as `shell.luau`. Run `bolts preview --config . --state state.json` to see "Sunny".

```json
{
  "io": [
    { "kind": "exec", "id": "weather", "stdout": "Sunny" }
  ]
}
```

```luau
local b = require("bolts")
local forecast = "Loading"
b.run(function()
    return { b.surface({ id = "bar", place = "bar", body = b.text(forecast) }) }
end, {
    on_io = function(e)
        if e.kind == "started" then
            return b.cmd.exec("weather", { "forecast" })
        elseif e.kind == "exec" and e.id == "weather" then
            forecast = e.stdout
        end
    end,
})
```

The preview sends `started`, then `--emit`, then `--open`. After each one, and before the next, it answers what the shell asked for. It takes the first unused entry whose `kind` and `id` match an open request. An answer can lead to more requests, which the next entries can answer. Entries with the same `id` answer one request each, in the order of the file. A request without an entry gets no answer, so its content stays in its loading state.

One file can serve several popups. An entry that is not used doesn't stop the preview. It is named on stderr, together with the requests that are still open. An entry with a wrong field does stop it.

| `kind` | Other fields, besides `id` |
|---|---|
| `exec` | `code` (0), `stdout`, `stderr` |
| `file_read` | `ok` (true), `content` |
| `file_written` | `ok` (true) |
| `file_changed` | none, the path is the one that the shell watches |
| `timer` | none |

For `stdout`, `stderr` and `content`, use a string or `{ "file": "forecast.json" }`, with a path that is absolute or relative to the state file. As in a running shell, each output can have 65,536 bytes and a file's content 1,048,576 bytes.

A timer fires only if it has an entry. A network speed, for example, takes three: `file_read`, `timer` and `file_read` again.

With `io`, even an empty list, the clock is simulated so that the same file always gives the same picture. `os.time()` and `os.date(format)` give the state's `clock.unix`. `os.clock()` starts at 0, and each timer moves it to the time when that timer is due. Without `io`, the preview sends no `started` and keeps the real clock.

The preview never runs the shell's commands, and never reads or writes the files that they name. It still loads the pictures that the shell shows with `picture_file`.

Run `bolts preview --help` for the flags. Invalid arguments exit with status 2. A config, rendering, or file error exits with status 1. To run the smoke test from the development shell, build with `blood build bolts.cli.main -o out/bolts` and run `nu tests/preview.nu`.

## A simple bar

```blood
namespace shell

pub fn shell(s: bolts.State, mut v: bolts.Shell) {
    for out in s.outputs {
        v.bar(out, .Top, 32) { mut b =>
            b.workspaces(out)
            b.spacer()
            b.tray()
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
        v.panel("calendar", s.primary(), .TopRight, 300) { mut p => p.text(s.clock.format("%A, %d %B %Y")) }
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
| `b.tray()` | The tray, with a menu for each item. From the ninth on, the last ones are in a popup |
| `v.panel(id, output, corner, width)` | A panel that floats in a corner while you describe it |
| `v.toasts(output, corner)` | Notifications, until their time is up. Many at once take turns |
| `v.overlay(id, output, width)` | A centered overlay with keyboard focus, toggled by `.ToggleOverlay` or `bolts ctl toggle <id>` |
| `v.osd(output, corner)` | An on-screen display when `s.osd` is set (after volume or brightness changes) |
| `v.background(id, output)` | A full-output layer behind normal windows (wallpaper / desktop widgets) |
| `v.window(id, title, width, height)` | A floating `xdg_toplevel` desktop window |

Inside panels, popups, overlays, windows and backgrounds, you can also use `p.volume_slider`, `p.stream_slider`, `p.brightness_slider`, `p.text_field`, `p.text_field_with`, `p.password_field`, `p.submit(label, field)` for a button that submits the field with that ID, `p.scroll`, `p.preview`, `v.field_text(id)` / `p.field_text(id)`, and `bolts.filter_apps(s.apps, query)`.

`p.volume_slider(node, percent)`, `p.stream_slider` and `p.brightness_slider` also take `max`, `step` and a `bolts.Style`. [Sliders](luau-surfaces.md#sliders) lists what of the style counts, and what happens above `max`.

## Richer widgets

Three finished configs are in [`examples/widgets`](../examples/widgets): a system monitor, a media card and a calendar. Copy one to `~/.config/bolts/shell/`, or take the parts you like.

| Call | Shows |
|---|---|
| `p.grid([.Fill, .Fill, .Auto]) { mut p => ... }` | What you put in it, in rows with these columns. `.Fill` shares the room that is left, `.Auto` is as wide as what is in it |
| `p.stack { mut p => ... }` | Everything at the same place, the last one in front |
| `p.ring(share, size, tone, wave, wave_amp, stroke_width, style)` | A circle that fills up, for a `share` from 0 to 1 |
| `p.progress(share, tone, style)` | The same as a line |
| `p.sparkline(samples, width, height, tone, style)` | A line through the last 64 of these values from 0 to 1 |
| `p.bars(samples, width, height, tone, centered, style)` | A bar for each of them |
| `p.styled(id, style) { mut p => ... }` | What you put in it, with this look |
| `p.on(id, reactions) { mut p => ... }` | What you put in it, which reacts to the pointer |

Bars have `b.ring`, `b.sparkline`, `b.bars`, `b.styled` and `b.on`.

All arguments after `tone` are optional. Set `wave` to ripple the filled arc or `centered` to grow bars from the middle.

On these drawings, the widget's own `bolts.Style.fg` overrides `tone`. A parent's `fg` has no effect. Use `bg` for the track of a ring, bars, or progress. The default track is `base02`. On a sparkline, `bg` fills the box. `opacity` fades the whole widget. Drawings ignore `width` and `height` in the style. Use the drawing's size arguments. Progress fills the available width.

A `bolts.Style` can have `pad`, `margin`, `width`, `height`, `gap`, `align`, `radius`, `bg`, `hover_bg`, `fg`, `border`, `opacity`, `font`, `font_size`, `font_weight`, and `clip: true` to cut off what goes over its edge, also at round corners. A label can have one too:

```blood
p.styled("cover", bolts.Style { width: .Some(240.0), radius: .Some(12.0), clip: true }) { mut p => p.picture(t.cover, 240) }
p.text(bolts.Label { text: t.title.clone(), style: bolts.Style { font_weight: .Some(.Bold) } })
```

`font` is the name of a font, or the path of a file. A name has all its weights, and a file only its own. If there is no such font, Bolts says so once and takes the theme's. A config can use 16, counting each weight. Fonts and sizes also count for what is inside of a `styled`.

`bolts.On` says what happens. Each is `.Run(action)` or `.Send(msg)`:

```blood
b.on("player", bolts.On { middle: .Run(.PlayPause { player: t.id.clone() }), tooltip: "Middle click pauses" }) { mut b => b.text(t.title) }
```

- `click`, `middle` and `right` are the mouse buttons. `double` is a second click within 0.4 seconds, and the first one still counts for `click`.
- `enter` and `leave` say that the pointer came or went. To change only the background, `hover_bg` in the style is enough, if a click does something there.
- `tooltip` shows after half a second. A label has one too: `bolts.Label { text: "13:05", tooltip: "Sunday" }`.
- A button inside of an `on` gets the clicks on it first.

Rather than hang, a config shows at most 10 000 widgets, 24 deep. If there are more, the rest is left out and the screen says so. A function that calls itself inside of `{ mut p => ... }` can't be built yet, because of a mistake in the compiler.

## Buttons and the keyboard

In a popup, panel or overlay, Tab and the arrow keys choose a button and Enter presses it. The choice belongs to that button. If the button moves, the highlight moves with it. If it goes away or becomes another one, the highlight goes away too, and Enter does nothing until the user chooses again. The next Tab or arrow key goes on from the same place. A click into a text field also ends the choice.

Bolts recognizes a button by its ID and by what it does:

- `p.button(label, action)` needs no ID, because the action tells what it does.
- `p.send(label, msg)` needs one if anything on the surface can change. Bolts can't look into your message, so without an ID it only keeps the highlight while every text and picture on the surface stays as it is.
- The ID is in the label: `p.send(bolts.Label { text: "Accept", id: "accept-${prompt.address}" }, .Accept)`. `p.on`, `p.card` and `p.popup` have one already.

**An ID must say what the button is for**, and not only what it is called. Put the device, network or notification in it. If the ID is `"accept"` for every device, Bolts takes the button for the same one when another device asks. An ID also counts with those of the containers around it, so a button that moves to a container with another ID is another button. Two buttons with the same ID on one surface count as having none.

When a Bluetooth pairing request arrives or replaces another, Bolts drops the highlight from every `send`, whatever its ID, and from every `.RespondBluetooth`. On a surface with a field for the code it drops any highlight and empties the field. That also covers the same device asking again with another code. A new Polkit request, which is one with another `cookie`, does the same to `.RespondPolkit` and the password. A wrong password doesn't, because the request stays the same.

As long as nobody chose a button, Enter presses the first one. It no longer does after another button became the first, after the private field that Enter would have submitted went away, or after a pairing or Polkit request arrived that the first button may answer. Neither does it in a popup that opens while such a request waits. It never presses a `.RespondBluetooth` or `.RespondPolkit` that nobody chose, and sends a code or password only from its own field. On a surface with such a field it never presses an unchosen `.Send` either. Where there is a text field that isn't private, as in a launcher, the first button is the best match for what is typed, and Enter presses it whichever it is.

A click only counts if the button is still the same when the mouse button goes up. A button with a `.Send` and no ID counts as the same if it is at the same place, so give those an ID too.

## What a surface asks of the compositor

Call these on a bar, panel, popup or overlay. Each also works in `p.options(bolts.SurfaceOptions { ... })`, which sets all of them at once.

| Call | Does |
|---|---|
| `p.opacity(0.8)` | Makes the whole surface see-through, with its text. Needs `wp_alpha_modifier_v1`: sway and labwc have it, niri 26.04 doesn't, and there nothing happens |
| `p.bg_alpha(0.6)` | Makes only its background see-through. Works everywhere |
| `p.blur(true)`, `p.blur_region([...])` | Blurs what is behind it, or behind parts of it. Needs `ext_background_effect_v1`, as in niri 26.04, or KDE's. The background becomes 75 % opaque unless you set `bg_alpha` |
| `p.pass_through(true)` | Lets every click through to what is behind it |
| `p.input_mask([bolts.Rect { x, y, width, height }])` | Takes clicks only in these areas, at most 64, and lets the others through |
| `p.layer(.Bottom)` | `.Background`, `.Bottom` (behind windows), `.Top` or `.Overlay` (over fullscreen windows) |
| `p.margins(bolts.Margins { top: 8, left: 8 })` | Room around it. There are also `bolts.Margins.all(8)` and `.xy(8, 4)` |
| `p.exclusive_zone(.None)` | How much room windows leave: `.Auto`, `.None`, `.Size { pixels }`, or `.Ignore` to not leave room for other bars either |
| `p.inhibit_shortcuts(true)` | Has the compositor's own shortcuts reach the surface while it has the keyboard, as an overlay does |

```blood
v.bar(out, .Top, 32) { mut b =>
    b.margins(bolts.Margins.xy(8, 4))
    b.bg_alpha(0.6)
    b.blur(true)
    b.text("Floating")
}
```

## Live previews

`p.live_preview(id, target, width, height)` shows a window or a monitor as it is now, as large as fits in that box without changing its shape. Bolts takes pictures only while the preview is described, only when something changed, and at most 15 times a second. `p.live_preview_fps` takes another limit, up to 30. Up to 8 targets have a preview at the same time, and their pictures have at most 512 pixels per side.

```blood
b.popup("windows", "${s.toplevels.len()} windows") { mut p =>
    for t in s.toplevels {
        p.live_preview(t.id, .Toplevel { id: t.id.clone() }, 240, 150)
        p.button(bolts.short(t.title, 30), .FocusToplevel { id: t.id.clone() })
    }
}
```

A preview of the monitor that it is on, `.Output { name: out.name.clone() }`, changes itself with every picture, so it never rests. Two windows of one program with the same title can get each other's picture, because niri and sway don't say which is which.

## Animations

With `animate_ms`, a change of what `p.styled` sets happens over time instead of at once, for at most 5 seconds. Nothing is drawn once it is over.

```blood
let bg = if my.recording { s.theme.urgent() } else { s.theme.bg() }
p.styled("state", bolts.Style { bg: .Some(bg), pad: .Some(8.0), animate_ms: 200 }) { mut q => q.text("Recording") }
```

## The keyboard layout

`s.keyboard_layout` is the full name of the active layout, such as `English (US)` or `German`, the same on every compositor. niri, sway and Hyprland tell it whichever window has the focus. On other compositors Bolts only sees it while one of its own surfaces has the keyboard: until then it is `.None`, and afterwards it is the last one seen. With several keyboards it is that of the one that changed last, or on Hyprland the main one.

There is no short name, because the compositors don't tell one. Choose your own:

```blood
if s.keyboard_layout is .Some(layout) {
    b.text(match layout { "English (US)" => "us", "German" => "de", _ => layout })
}
```

## Windows

`s.toplevels` has every window, as far as the compositor tells. What it doesn't tell is `.None` or `false`:

| | niri | sway | Hyprland | Others |
|---|---|---|---|---|
| `workspace`, `output`, `pid`, `floating` | Yes | Yes | Yes | No |
| `width`, `height` | Yes | Yes | Yes | No |
| `x`, `y` | No | Yes | Yes | No |
| `pinned`, `xwayland` | No | Yes | Yes | No |
| `fullscreen`, `maximized` | Yes | Only `fullscreen` | Yes | Yes |

Sway and Hyprland don't say when a window is only moved or resized, so the place and size are those from the last time something else happened to a window. Hyprland's special workspaces are not in `s.workspaces`, and a window on one has no `workspace`.

## Only on Hyprland

**Keys that work while another program has the focus.** The config describes them, `on_io` hears them, and Hyprland's own config chooses the keys:

```blood
pub fn on_io(mut my: State, move ev: bolts.IoEvent, mut cmds: bolts.Cmds<Msg>) {
    if ev is .GlobalShortcut { id, pressed } && id == "launcher" && pressed { cmds.run(.ToggleOverlay { id: "launcher" }) }
}
// In `shell`:
v.global_shortcut(bolts.GlobalShortcut { id: "launcher", description: "Opens the launcher" })
```

```lua
hl.bind("SUPER + D", hl.dsp.global("bolts:launcher"))  -- in hyprland.lua
```

In the older `hyprland.conf` that is `bind = SUPER, D, global, bolts:launcher`. An `id` has at most 128 bytes, without spaces or colons. A reload keeps the shortcuts that are still described. Other compositors have no such thing: bind `bolts ctl toggle launcher` or `bolts ctl emit` to a key there.

**`focus_grab(true)`** on an overlay keeps the keyboard on it, and a click outside closes it. A bar holds the keyboard this way only while one of its popups is open. A panel that you always describe only loses the keyboard. Elsewhere it does nothing: popups still close when you click outside, and overlays stay until they are toggled.

**`.HyprDispatch { dispatcher, args }`** runs a dispatcher. With `hyprland.lua` it is one from `hl.dsp`, with its arguments as Lua values; with `hyprland.conf`, a word and the rest of the line:

```blood
b.button("Float", .HyprDispatch { dispatcher: "window.float", args: "{ action = 'toggle' }" })  // hyprland.lua
b.button("Float", .HyprDispatch { dispatcher: "togglefloating" })                               // hyprland.conf
```

The arguments can only be texts, numbers, `true`, `false`, `nil` and tables of those. Anything else is refused and logged, so a text from elsewhere in them can't add a second command. What Hyprland itself refuses is logged too.

## User-defined I/O (`Cmds` & `on_io`)

Configs with `State`/`Msg`/`update` can also define `on_io`. It hears what programs, files, timers and sockets have to say:

```blood
pub fn on_io(mut my: State, move ev: bolts.IoEvent, mut cmds: bolts.Cmds<Msg>) {
    match ev {
        .Started => cmds.stream("notes", ["my-program", "--follow"])
        .StreamLine { id: "notes", line, .. } => my.note = line
        .IpcCall { id, target: "note", .. } => cmds.reply_ipc(id, std.json.encode(my.note))
        .IpcCall { id, target, .. } => cmds.fail_ipc(id, "nobody knows $target")
        _ => ()
    }
}
```

`update` and `on_io` ask for things with `cmds`. The `id` is yours, and comes back in the events:

| Call | Then `on_io` gets |
|---|---|
| `exec(id, command)` | `.ExecDone` with the output and the exit code |
| `stream(id, command)` | `.StreamLine` for each line, then `.StreamEnded` |
| `write_stdin(id, data)`, `close_stdin(id)` | Nothing. They write to a running `stream`, and end its input |
| `kill(id)` | Nothing |
| `read_file(id, path)`, `write_file(id, path, content)` | `.FileRead`, `.FileWritten` |
| `watch_file(id, path)`, `unwatch_file(id)` | `.FileChanged` each time |
| `after(id, ms)`, `every(id, ms)`, `cancel_timer(id)` | `.Timer` |
| `connect_socket(id, path)`, `send_socket(id, data)`, `close_socket(id)` | `.SocketLine` for each line, then `.SocketClosed` |
| `listen_socket(id, path)`, `close_listener(id)` | `.SocketListening`, then `.SocketAccepted`, `.SocketClientLine` and `.SocketClientClosed` with the number of the client |
| `send_socket_client(id, client, data)`, `close_socket_client(id, client)` | Nothing |
| `reply_ipc(id, json)`, `fail_ipc(id, message)` | Nothing. They answer an `.IpcCall` |

- Everything ends when the config reloads or crashes. `.Started` comes after every start, so ask for what you always need there.
- `data` goes out as it is, so end lines with `\n`.
- The input of a `stream` stays open until `close_stdin`. A program that would wait for its end needs that call.
- Nothing waits for a slow reader. If more than 1 MiB waits for one, Bolts gives up on it: a client or socket is disconnected, and a program is ended with the code -1.
- `listen_socket` makes a socket that only your user can use. A path that isn't absolute starts in `$XDG_RUNTIME_DIR/bolts`, and `.SocketListening` says where it is. A path where another program listens, or that isn't a socket, is left alone, and `ok` is false. A config can have 8 listeners, and 64 clients in all of them.

### Asking a config from scripts

`bolts ctl emit TARGET [PAYLOAD]` sends an event and doesn't wait. `bolts ctl call [--timeout MS] TARGET [PAYLOAD]` waits for `reply_ipc` and prints the JSON:

```console
$ bolts ctl call note
"buy milk"
```

It waits up to 2000 ms, or from 100 to 10000 with `--timeout`. Errors go to standard error, and the exit code says what happened:

| Code | Means |
|---|---|
| 0 | The config answered. An empty answer prints nothing |
| 2 | Wrong arguments |
| 3 | The config answered with `fail_ipc`, or with something that isn't JSON |
| 4 | No answer: too late, a reload or crash in between, or no shell |

## Several shells at once

`bolts run --name NAME` runs a shell beside others. Each has its own config if you name one with `--config`, its own state, socket and cache. The name has up to 64 letters, digits, `-` and `_`. `bolts check` takes it too, and `bolts ctl` before the subcommand:

```console
$ bolts run --name left --config ~/.config/bolts-left
$ bolts ctl --name left toggle launcher
```

- A second shell with the same name is refused, and so is a second one without a name.
- Its surfaces have the namespace `bolts-NAME` instead of `bolts`, for rules in the compositor's config.
- A button in a shell with a name that starts `bolts ctl` has to pass `--name` as well.
- Only one program can show notifications and own the tray. If two shells have them turned on, the second waits until the first ends. Turn on `[services]` and `[idle]` in only one: two shells that dim the screen can bring back the wrong brightness, and both would start the lock screen.

## Custom lock screen (`lock/lock.blood`)

`bolts lock` has a screen of its own. To design another one, put a `lock/lock.blood` into the config folder:

```blood
namespace lock

pub fn draw(state: bolts.lock.kit.LockState, mut v: bolts.lock.kit.LockView) {
    let screen = bolts.lock.kit.LockRect.screen(state)
    v.fill(20, 20, 30, 255)
    if state.background_image != 0 { v.image(screen, state.background_image) }
    let style = bolts.lock.kit.TextStyle { size: 64.0, color: state.theme.fg() }
    let (clock, rest) = screen.center(400.0, 200.0).split_top(120.0)
    v.text_styled(clock, state.clock_hm, style)
    v.text_styled(rest, std.text.repeat("•", state.entered_dots.to_u64()), style)
}
```

[`tests/lock/lock.blood`](../tests/lock/lock.blood) is a complete one, with a wallpaper, a picture of the user, the battery, the keyboard's layout, and a player with its cover and buttons.

`draw` gets what may be shown, and answers with what to draw. It never sees the password, only how many dots to show.

| `state.` | |
|---|---|
| `user`, `clock_hm`, `theme` | |
| `width`, `height`, `output` | The monitor, in logical pixels. `draw` is called for each one |
| `entered_dots`, `auth`, `status` | At most 32 dots. `auth` is `.Idle`, `.Checking`, `.Denied` or `.Error`, and `status` says that in words |
| `keyboard_layout`, `keyboard_layout_index`, `keyboard_layout_count`, `caps_lock` | Show them: they are why the right password can be wrong |
| `battery` | `.None` without one, or `percent`, `charge` and `minutes` |
| `players` | At most 8, those that play first: `id`, `title`, `artist`, `album`, `playback`, `cover_image` and what they can do |
| `media_controls`, `hover` | Whether buttons may do anything, and which one is below the pointer |
| `background_image`, `avatar_image`, `images` | The pictures of the settings, see [below](#settings) |

Pictures are numbers of slots, for `v.image(place, slot)`. **A slot is 0 while there is no picture**, because it is still loading, is broken, or because the monitor has no room for it. Check for that before you draw it.

`v.media_zone(place, player.id, .PlayPause)` makes a place a button. That can only ever control a player. Media keys work without one, and reach the first player.

The lock screen doesn't trust this code, and runs it in a process of its own. If it doesn't compile, crashes, takes longer than 500 ms for a frame, needs more than 1 GiB of memory, shows an empty slot, names a player that isn't there, or draws a picture, icon, clip or button without a size, the built-in screen takes over until you unlock. What you typed stays. `bolts lock` says why on stderr. The first time after a change, and after an update of Bolts, the built-in screen is there until yours is compiled.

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
| `bolts.Label { text, id, tone, picture, size, enabled, checked }` | More than plain text on a button |
| `bolts.short(text, most)` | The start of a text that may be long |

A tray menu needs `b.menu` with `.OpenMenu`: programs only send a menu when it opens. When it closes, Bolts tells the program.

### A player's position, and sound

```blood
for p in s.players {
    b.text("${p.title} ${p.position}/${p.length ?? 0} s")
    if p.can_seek { b.button("-10 s", .Seek { player: p.id.clone(), seconds: -10 }) }
    if p.shuffle is .Some(on) { b.button("Shuffle", .SetShuffle { player: p.id.clone(), shuffle: !on }) }
}
if s.audio.sink is .Some(out) { b.text("${(out.peak * 100.0).to_u32()}%") }
for d in s.audio.devices {
    for p in d.ports { b.button(p.description, .SetAudioPort { device: d.id, port: p.index, card_device: p.card_device }) }
}
```

- `length`, `volume`, `shuffle` and `loop_status` are `None` if the player doesn't have that. `position` counts on once a second while it plays. A bar that doesn't show it isn't drawn again for that.
- `n.channel_volumes` and `n.balance` are there for outputs, inputs and programs. `.SetChannelVolumes` needs as many volumes as there are.
- `s.audio.devices` are the sound cards. Another profile can bring other outputs and inputs, with other ids. `ports` only has those that the active profile can use.
- `n.peak` is how loud something is, before its volume counts. It is only measured for the default output and input with `audio_peaks = true` in the [settings](#settings), and for others after `cmds.watch_audio_peak(id)`, at most 8 together. Otherwise it is 0.
- The setting alone doesn't switch a microphone on: its level stays 0 until a program records. `cmds.watch_audio_peak(id)` does switch it on, until `cmds.unwatch_audio_peak(id)`.
- A reload, a crash, or the end of the node or of PipeWire also ends `watch_audio_peak`, so ask again then.
- Levels change up to 25 times a second, and the config runs each time. That took about 3 % of one CPU core with 200 installed programs, and 5 % with a bar that shows the level. In silence it takes nothing.

## Do not disturb and answers

`s.dnd` is on after `.SetDnd { enabled: true }`, `.ToggleDnd` or `bolts ctl dnd on`. Then no notification becomes a toast, not even a critical one, and the toasts on screen go. The notifications stay in `s.notifications`, so a list still shows them, and nothing pops up late when you turn it off. Notifications that ask not to be kept (`n.transient`) close at once, unless they have no end. It stays on when the config reloads, and is off when Bolts starts.

```blood
b.button(if s.dnd { "Quiet" } else { "Loud" }, .ToggleDnd)
// Critical ones even so
if s.dnd {
    v.panel("critical", s.primary(), .TopRight, 360) { mut p =>
        for n in s.notifications { if n.urgency == .Critical { p.notification(n) } }
    }
}
```

`p.notification(n)` has a field for the answer if the program takes one (`n.can_reply`), as programs with KDE's `inline-reply` do. Your own field sends `.ReplyNotification { id, text }`. Only the program that sent the notification gets the text, and Bolts doesn't log it. `n.resident` ones stay after an answer.

## Network

`s.network` comes from NetworkManager, and is empty without it.

| Field | Has |
|---|---|
| `active` | What is connected: `name`, `kind`, `device`, `ipv4`, `ipv6`, `gateway`, for Wi-Fi `strength` and `frequency` in MHz, for a cable `speed_mbps`, for a VPN `vpn_banner`, what its server says. `hotspot` is true for your own |
| `wired` | The sockets for a cable that NetworkManager manages: `device`, `carrier` (whether a cable is in it) and `speed_mbps` |
| `wifi` | The networks in reach, from at most 128 access points |
| `saved` | The 256 saved connections used last: `uuid`, `name` and `kind`. VPNs are here |

```blood
b.popup("net", if s.network.active.is_empty() { "Offline" } else { bolts.short(s.network.active[0].name, 20) }) { mut p =>
    for a in s.network.active { p.text("${bolts.short(a.name, 30)}  ${a.ipv4 ?? ""}") }
    for c in s.network.saved {
        if c.kind == .Vpn { p.button(bolts.short(c.name, 30), .ConnectSaved { uuid: c.uuid.clone() }) }
    }
    if s.network.error is .Some(e) { p.text(e, .Urgent) }
    // Enter starts it. An empty field means the saved password.
    p.password_field("hotspot", "Password for a hotspot", .StartHotspot { ssid: "Mine" })
    p.button("Stop hotspot", .StopHotspot)
}
```

A hotspot uses WPA2, and its password has 8 to 63 letters, digits and signs of ASCII. NetworkManager saves it, so later `.StartHotspot { ssid: "Mine" }` is enough. Another password or band changes the saved one. Bolts never starts a hotspot without a password, not even a saved one. It never reads a password that NetworkManager has. If a hotspot or a saved connection can't be started, `s.network.error` says why, until something else is. One that starts and fails later isn't there: look at `journalctl -u NetworkManager`.

## Actions

What Bolts can do when a button is clicked, or when `update` calls `cmds.run`:

| Action | Does |
|---|---|
| `.FocusWorkspace { id }` | Goes to a workspace |
| `.FocusToplevel { id }`, `.CloseToplevel { id }`, `.MoveToplevelToWorkspace { id, workspace }` | Focuses, closes or moves one of `s.toplevels`. Moving needs niri, sway or Hyprland |
| `.SetToplevelFullscreen { id, fullscreen }`, `.SetToplevelMaximized { id, maximized }`, `.SetToplevelMinimized { id, minimized }` | Changes one of `s.toplevels`, which say what they are: `t.fullscreen`, `t.maximized`, `t.minimized`. niri, sway and Hyprland can't minimize, and sway can't maximize |
| `.HyprDispatch { dispatcher, args }` | Runs one of Hyprland's dispatchers. See [Only on Hyprland](#only-on-hyprland) |
| `.Spawn { command: ["foot", "--hold"] }` | Starts a program |
| `.PlayPause { player }`, `.NextTrack { player }`, `.PreviousTrack { player }` | Controls the player with this `id` |
| `.Seek { player, seconds }`, `.SetPosition { player, seconds }`, `.SetPlayerVolume { player, percent }`, `.SetShuffle { player, shuffle }`, `.SetLoopStatus { player, status }`, `.RaisePlayer { player }`, `.QuitPlayer { player }` | The same, for a player that can: see `p.can_seek`, `p.volume`, `p.shuffle`, `p.loop_status`, `p.can_raise` and `p.can_quit` |
| `.OpenNotification { id }`, `.ChooseNotification { id, key }`, `.CloseNotification { id }` | Clicks a notification or one of its buttons, or removes it |
| `.ReplyNotification { id, text }` | Answers a notification that has `can_reply` |
| `.SetDnd { enabled }`, `.ToggleDnd` | [Do not disturb](#do-not-disturb-and-answers) |
| `.ActivateTray { item }`, `.OpenMenu { item }`, `.ChooseMenu { item, id }`, `.CloseMenu { item }` | Clicks a tray item, or uses its menu |
| `.SetVolume { node, percent }`, `.StepVolume { delta }`, `.ToggleMute { node }`, `.SetDefaultSink { node }`, `.SetDefaultSource { node }`, `.SetStreamVolume { id, percent }`, `.ToggleStreamMute { id }` | Controls PipeWire audio outputs, inputs and streams (`node: 0` is the default sink) |
| `.SetChannelVolumes { node, percents }`, `.SetBalance { node, balance }` | Volumes of the channels of an output, input or program |
| `.SetAudioProfile { device, profile }`, `.SetAudioPort { device, port, card_device }` | Uses a sound card in another way, or another port of it |
| `.SetWifiEnabled { enabled }`, `.ScanWifi`, `.ConnectWifi { ssid, password }`, `.DisconnectNet { id }`, `.CancelWifiPrompt` | Controls NetworkManager and Wi-Fi password prompts |
| `.ConnectSaved { uuid }`, `.ForgetSaved { uuid }` | Starts one of `s.network.saved`, or deletes it with its password |
| `.StartHotspot { ssid, password, band }`, `.StopHotspot` | Makes this machine an access point. The last two can be left out. See [Network](#network) |
| `.SetBluetoothPowered { powered }`, `.ScanBluetooth { active }`, `.ConnectBluetooth { address }`, `.DisconnectBluetooth { address }`, `.PairBluetooth { address }`, `.RemoveBluetooth { address }`, `.RespondBluetooth { accept, text }` | Controls BlueZ and pairing prompts |
| `.SetBrightness { percent }`, `.StepBrightness { delta }` | Controls screen brightness |
| `.LaunchApp { id }` | Launches a `.desktop` application by id |
| `.CopyClipboard { id }`, `.ClearClipboard` | Copies a clipboard history entry or clears history |
| `.ToggleOverlay { id }` | Opens or closes a `v.overlay` by id |
| `.Lock` | Launches `bolts lock` to lock the session |
| `.RespondPolkit { cookie, accept, password }` | Submits a password for the Polkit request with that cookie, or cancels it |
| `.SetIdleInhibit { active }`, `.ToggleIdleInhibit` | Sets or toggles manual idle inhibition. The combined result holds all five idle stages and is shown in `s.idle_inhibited` |
| `.SetPowerProfile { profile }` | Switches `power-profiles-daemon` profile (`power-saver`, `balanced`, `performance`) |
| `.Suspend`, `.Hibernate`, `.Reboot`, `.PowerOff` | Triggers `logind` session power actions |
| `.Emit { target, payload }` | Sends a custom IPC event to the config's `on_io` handler |

`bolts ctl` sends actions on this same path from the command line (`bolts ctl volume +5%`, `bolts ctl mute`, `bolts ctl brightness -10%`, `bolts ctl toggle launcher`, `bolts ctl inhibit [on|off|toggle]`, `bolts ctl dnd [on|off|toggle]`, `bolts ctl lock`, `bolts ctl emit <target> [payload]`, `bolts ctl action '<json>'`). `bolts ctl inhibit` with no argument toggles manual idle inhibition, and `on` or `off` sets it. There is no `unlock` action or subcommand, and `ctl.sock` rejects credential-bearing actions.

An action keeps what you give it, so copy text out of the state with `.clone()`: `.PlayPause { player: p.id.clone() }`. Without that, the compiler says something about `BorrowedWrite`.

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
audio_peaks = false           # measure how loud the default output and input are

[lock]
background = "wallpaper.png"  # PNG or JPEG, at most 64 MB and 8192 pixels wide and high, 33.2 million in all
avatar = "me.png"             # for a custom lock screen
pam_service = "bolts"
show_battery = true
show_media = true             # title, artist and cover of what plays, for a custom lock screen
media_controls = true         # false: nobody can pause or skip while the screen is locked

[lock.images]                 # at most 8 more pictures for a custom lock screen
logo = "logo.png"

[idle]
dim_seconds = 0               # 0 disables dimming
lock_seconds = 0              # 0 disables idle locking
dpms_seconds = 0              # 0 disables turning monitors off on idle (niri only)
suspend_seconds = 0           # 0 disables suspend on idle
hibernate_seconds = 0         # 0 disables hibernate on idle
lock_on_sleep = true          # hold a logind sleep delay inhibitor and lock before suspend
lock_on_lid = false           # lock when UPower reports the laptop lid closed
mpris_inhibit = false         # also hold idle timers while an MPRIS player is playing
```

- A service that is switched off gives its name on the bus back at once, so another program can take over. If another program has the name of the notifications, Bolts says so on screen and waits for it.
- Settings reload without compiling. Bolts notices changes of files that are directly in the config folder.
- A scheme's path starts at the config folder.
- A wrong value is reported on screen, and the previous value stays in use.
- For `[idle]`, Bolts keeps the previous values if it can't read or parse `settings.toml` or if `[idle]` isn't a table. A link to a missing file counts as unreadable. Removing a setting or deleting the file restores the defaults. A misspelled key counts as a removed setting. Set a timer to 0 to turn it off.
- Bolts saves the last working idle settings in `$XDG_STATE_HOME/bolts/idle.json`. Each named shell has its own `idle-NAME.json`. If `XDG_STATE_HOME` is unset or relative, Bolts uses `$HOME/.local/state`. The copy follows changes whenever Bolts can read all idle settings, including a reset to defaults. On startup, Bolts uses the copy for settings it can't read and says so on screen. If it can't read `lock_seconds` and idle locking is off, the first line says so.
- The lock screen has no previous value. It reports a wrong one on stderr and uses the default, but shows no media if `show_media` or the whole file can't be read. Names have to be exact: `[Lock]` is only an unknown setting, and leaves media on.
- `lock_on_sleep` can delay suspend for a few seconds, but not prevent it. If the screen can't be locked, the computer sleeps anyway, and Bolts shows on screen what went wrong.
- The five idle timers (`dim_seconds`, `lock_seconds`, `dpms_seconds`, `suspend_seconds`, `hibernate_seconds`) are whole seconds from 0 to 86400, default 0. 0 turns that stage off. All five use `ext_idle_notifier_v1`: on a compositor without it, none of them fire.
- Each timer counts separately from the last input activity, not from another stage. The order is whatever the numbers say, so with `suspend_seconds` smaller than `lock_seconds` the suspend stage comes before the lock stage.
- Dimming saves the current brightness and sets it to 20%, or half of it when it is already 40% or less. If brightness is unknown, it does nothing. The saved brightness comes back on input, on a DPMS resume, or when dimming is undone by a timeout change or by idle inhibition.
- Idle locking starts `bolts lock`, like `.Lock` and `bolts ctl lock`. Input after it fires does not unlock the screen.
- `dpms_seconds` turns the monitors off and input turns them back on. Bolts only sends monitor power requests to niri, so on other compositors this stage has no monitor effect. A DPMS resume also restores brightness saved by dimming.
- `suspend_seconds` calls logind `Suspend` and `hibernate_seconds` calls logind `Hibernate`. Neither locks first by itself. With `lock_on_sleep = true` (the default), Bolts still locks on logind's `PrepareForSleep` and holds the sleep inhibitor until locked or timed out. Nothing counts while the computer sleeps, so a suspended computer does not hibernate later because of `hibernate_seconds`. Activity after waking starts the timers again.
- Idle inhibition holds all five idle stages, including Bolts' own timers, and also registers a `zwp_idle_inhibit_manager_v1` inhibitor when the compositor has one. It does not turn off `lock_on_sleep` or `lock_on_lid`. Inhibition is on when the manual setting is on, or when `mpris_inhibit = true` and at least one followed MPRIS player reports `Playing` (`playerctld` is not followed). `mpris_inhibit` defaults to `false`.
- When inhibition starts, dimming already done is undone and monitors turned off by DPMS are turned back on (on niri). A screen already locked stays locked, and a suspend or hibernate already sent is not cancelled. When inhibition ends, the timers are registered again with their configured timeouts and count from then.
- `bolts ctl inhibit on|off|toggle`, `.SetIdleInhibit { active }` and `.ToggleIdleInhibit` change only the manual setting. The manual setting starts off when Bolts starts and stays across settings reloads. With `mpris_inhibit = true`, `inhibit off` does not override playing media. To stop playback from holding idle timers, pause or stop the player, or set `mpris_inhibit = false`. `s.idle_inhibited` shows the combined result, `true` while inhibited.
- Colors use Base16 names: `base00` to `base0F`. Configs read roles, which map to them: `s.theme.fg()`, `bg()`, `muted()`, `accent()` and `urgent()`.
- The lock screen (`bolts lock`) is a program of its own. It reads `settings.toml` once, when it starts, and never loads your bar. Only a [custom lock screen](#custom-lock-screen-locklockblood) is code of yours that it runs.
- The lock screen shows its color first, and the wallpaper as soon as that is loaded. Its pictures can't be SVG. All but the wallpaper are shown with at most 256 pixels on their longer side.
- Whoever stands at the locked screen can read what plays and see its cover. `show_media = false` prevents that.

## Errors

A broken config never leaves an empty screen. The last working version keeps running and shows the compiler's message with its file and line. A click hides the message. `bolts check` prints the same message in a terminal, and what is wrong in `settings.toml` except for a font that doesn't exist.

A config can also crash while it runs, for example with `s.outputs[0]` while no monitor is on. Bolts starts it again, and if that doesn't help, tries again when something on the desktop changes.

## Cost to users

Everyone who writes a config needs the Blood compiler and Clang. The Nix package supplies both, and is 2.4 GB with everything it needs, most of it Clang. Configs are native code with the user's full permissions, so only run ones you trust.
