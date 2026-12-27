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

Inside panels, popups, overlays, windows and backgrounds, you can also use `p.volume_slider`, `p.stream_slider`, `p.brightness_slider`, `p.text_field`, `p.text_field_with`, `p.password_field`, `p.scroll`, `p.styled`, `p.preview`, `v.field_text(id)` / `p.field_text(id)`, and `bolts.filter_apps(s.apps, query)`.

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

## User-defined I/O (`Cmds` & `on_io`)

Configs with `State`/`Msg`/`update` can also define `on_io`. It hears what programs, files, timers and sockets have to say:

```blood
pub fn on_io(mut my: State, move ev: bolts.IoEvent, mut cmds: bolts.Cmds<Msg>) {
    match ev {
        .Ipc { target: "setup", .. } => cmds.stream("notes", ["my-program", "--follow"])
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

- Everything ends when the config reloads or crashes, and nothing starts it again by itself. There is no event for a config that has just started yet. A script or your compositor's startup can send one: `bolts ctl emit setup`.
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

Optionally place a `~/.config/bolts/lock/lock.blood` defining `pub fn draw(state: bolts.lock.kit.LockState, mut v: bolts.lock.kit.LockView)` to customize `bolts lock`. User lock code receives only read-only, password-free `LockState` and runs under a 500 ms watchdog and signal guard; any build error, crash, stack overflow, or hang falls back permanently to the built-in lock screen for that session.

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

## Actions

What Bolts can do when a button is clicked, or when `update` calls `cmds.run`:

| Action | Does |
|---|---|
| `.FocusWorkspace { id }` | Goes to a workspace |
| `.FocusToplevel { id }`, `.CloseToplevel { id }`, `.MoveToplevelToWorkspace { id, workspace }` | Focuses, closes or moves one of `s.toplevels`. Moving needs niri, sway or Hyprland |
| `.SetToplevelFullscreen { id, fullscreen }`, `.SetToplevelMaximized { id, maximized }`, `.SetToplevelMinimized { id, minimized }` | Changes one of `s.toplevels`, which say what they are: `t.fullscreen`, `t.maximized`, `t.minimized`. niri and sway can't minimize, and sway can't maximize |
| `.Spawn { command: ["foot", "--hold"] }` | Starts a program |
| `.PlayPause { player }`, `.NextTrack { player }`, `.PreviousTrack { player }` | Controls the player with this `id` |
| `.Seek { player, seconds }`, `.SetPosition { player, seconds }`, `.SetPlayerVolume { player, percent }`, `.SetShuffle { player, shuffle }`, `.SetLoopStatus { player, status }`, `.RaisePlayer { player }`, `.QuitPlayer { player }` | The same, for a player that can: see `p.can_seek`, `p.volume`, `p.shuffle`, `p.loop_status`, `p.can_raise` and `p.can_quit` |
| `.OpenNotification { id }`, `.ChooseNotification { id, key }`, `.CloseNotification { id }` | Clicks a notification or one of its buttons, or removes it |
| `.ActivateTray { item }`, `.OpenMenu { item }`, `.ChooseMenu { item, id }`, `.CloseMenu { item }` | Clicks a tray item, or uses its menu |
| `.SetVolume { node, percent }`, `.StepVolume { delta }`, `.ToggleMute { node }`, `.SetDefaultSink { node }`, `.SetDefaultSource { node }`, `.SetStreamVolume { id, percent }`, `.ToggleStreamMute { id }` | Controls PipeWire audio outputs, inputs and streams (`node: 0` is the default sink) |
| `.SetChannelVolumes { node, percents }`, `.SetBalance { node, balance }` | Volumes of the channels of an output, input or program |
| `.SetAudioProfile { device, profile }`, `.SetAudioPort { device, port, card_device }` | Uses a sound card in another way, or another port of it |
| `.SetWifiEnabled { enabled }`, `.ScanWifi`, `.ConnectWifi { ssid, password }`, `.DisconnectNet { id }`, `.CancelWifiPrompt` | Controls NetworkManager and Wi-Fi password prompts |
| `.SetBluetoothPowered { powered }`, `.ScanBluetooth { active }`, `.ConnectBluetooth { address }`, `.DisconnectBluetooth { address }`, `.PairBluetooth { address }`, `.RemoveBluetooth { address }`, `.RespondBluetooth { accept, text }` | Controls BlueZ and pairing prompts |
| `.SetBrightness { percent }`, `.StepBrightness { delta }` | Controls screen brightness |
| `.LaunchApp { id }` | Launches a `.desktop` application by id |
| `.CopyClipboard { id }`, `.ClearClipboard` | Copies a clipboard history entry or clears history |
| `.ToggleOverlay { id }` | Opens or closes a `v.overlay` by id |
| `.Lock` | Launches `bolts lock` to lock the session |
| `.RespondPolkit { cookie, accept, password }` | Submits or cancels an active Polkit authorization prompt |
| `.SetIdleInhibit { active }`, `.ToggleIdleInhibit` | Inhibits or allows compositor idle timers (`zwp_idle_inhibit_manager_v1`), reflected in `s.idle_inhibited` |
| `.SetPowerProfile { profile }` | Switches `power-profiles-daemon` profile (`power-saver`, `balanced`, `performance`) |
| `.Suspend`, `.Hibernate`, `.Reboot`, `.PowerOff` | Triggers `logind` session power actions |
| `.Emit { target, payload }` | Sends a custom IPC event to the config's `on_io` handler |

`bolts ctl` sends actions on this same path from the command line (`bolts ctl volume +5%`, `bolts ctl mute`, `bolts ctl brightness -10%`, `bolts ctl toggle launcher`, `bolts ctl inhibit [on|off|toggle]`, `bolts ctl lock`, `bolts ctl emit <target> [payload]`, `bolts ctl action '<json>'`). There is no `unlock` action or subcommand, and `ctl.sock` rejects credential-bearing actions.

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
background = "/path/to/image.png"
pam_service = "bolts"         # default: "bolts" (falls back to "login" if unset)

[idle]
dim_seconds = 0               # 0 disables dimming
lock_seconds = 0              # 0 disables idle locking
lock_on_sleep = true          # hold a logind sleep delay inhibitor and lock before suspend
lock_on_lid = false           # lock when UPower reports the laptop lid closed
```

- A service that is switched off gives its name on the bus back at once, so another program can take over. If another program has the name of the notifications, Bolts says so on screen and waits for it.
- Settings reload without compiling. Bolts notices changes of files that are directly in the config folder.
- A scheme's path starts at the config folder.
- A wrong value is reported on screen, and the previous value stays in use.
- Colors use Base16 names: `base00` to `base0F`. Configs read roles, which map to them: `s.theme.fg()`, `bg()`, `muted()`, `accent()` and `urgent()`.
- The lock screen (`bolts lock`) is a standalone process that reads only `settings.toml` (and its scheme/background) and never loads user config code.

## Errors

A broken config never leaves an empty screen. The last working version keeps running and shows the compiler's message with its file and line. A click hides the message. `bolts check` prints the same message in a terminal, and what is wrong in `settings.toml` except for a font that doesn't exist.

A config can also crash while it runs, for example with `s.outputs[0]` while no monitor is on. Bolts starts it again, and if that doesn't help, tries again when something on the desktop changes.

## Cost to users

Everyone who writes a config needs the Blood compiler and Clang. The Nix package supplies both, and is 2.4 GB with everything it needs, most of it Clang. Configs are native code with the user's full permissions, so only run ones you trust.
