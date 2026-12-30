# Services over D-Bus

Battery, media, tray and notifications: what each does and which part of `bolts.State` it fills. The types are in [`state.blood`](../../pkg/bolts/state.blood). [D-Bus](dbus.md) has the library.

## Shape

Each service is a struct in `bolts.services` without I/O. They all have the same functions, so that the host treats them alike. `now` is `std.sys.Clock.now()`, in nanoseconds.

```blood
pub fn Battery.new(mut bus: dbus.Connection, ...) -> Battery fails { dbus.Invalid }   // on every new connection
pub fn Battery.handle(mut b: Battery, mut bus: dbus.Connection, event: dbus.Event, now: u64) -> bool   // whether `fill` gives something else now
pub fn Battery.fill(b: Battery, mut pictures: Pictures, mut state: bolts.State)       // replaces its part of the state
pub fn Battery.act(mut b: Battery, mut bus: dbus.Connection, action: bolts.Action, now: u64) -> bool   // whether `fill` gives something else now
pub fn Battery.wake_at(b: Battery) -> Option<u64>
pub fn Battery.wake(mut b: Battery, mut bus: dbus.Connection, now: u64) -> bool       // when that time has come
```

A service leaves out what it doesn't need.

- Each fills only its own part, and says whether that changed.
- `fill` asks `Pictures.number` for each picture it shows, by name, path or pixels, and gets a `bolts.Picture`. See [pictures](#pictures).
- Notifications and the tray also have `close`, for when a setting switches them off. It gives their names back.
- Everything that other programs send is untrusted. Text is cut to 1024 bytes, and lists have a limit.
- A missing service leaves its part empty and is no problem. When it comes back, so does its part.
- A call that isn't answered within 5 seconds is forgotten. `dbus.Remote` can't do that yet, so what doesn't tell its properties stays hidden until it restarts.

## Pictures

The host does a round whenever a service says that its part changed.

1. `Pictures.begin()`, then every service's `fill`, then `end()`, which returns the numbers of pictures that nobody asked for. Those are freed.
2. `next()` gives what is still to load. The host finds, reads and decodes it, and `done(id, pixels)` takes the result. A picture that can't be shown isn't tried again until icons on disk change.
3. **Until a picture is loaded its number is 0,** so a widget shows its text instead. The next round shows it.

| Limit | Is |
|---|---|
| Size | What is shown, times the largest scale of a monitor in use, at most 256 pixels. Menu icons are 16, tray icons 20, notifications 48 and covers 128 logical pixels |
| Files | Only regular ones, at most 16 MB. Opening one never waits for a pipe or a device |
| Time | Decoding happens on the loop. After 15 ms of it, and always between two pictures, the rest of the shell gets its turn, for 4 times as long as decoding took. The slowest pictures allowed took 60 to 80 ms |
| SVG | Only from icon folders, and at most 32 KB from a folder that a program named |
| Looking for new icons on disk | At most every 5 seconds |

A file that changes while its path stays the same isn't read again. A path on a network mount that hangs can still stop the shell.

## Battery

UPower's display device on the system bus, `/org/freedesktop/UPower/devices/DisplayDevice`, which joins all batteries. Without `IsPresent` there is none. The bus is asked to start UPower once for each connection.

| UPower says | `Charge` |
|---|---|
| Charging | `Charging` |
| Discharging, empty | `Discharging` |
| Fully charged | `Full` |
| Waiting to charge or to discharge, unknown | `Waiting` |

## Media

Every name that starts with `org.mpris.MediaPlayer2.` on the session bus is a player. The one that last started playing is first. Covers come from `mpris:artUrl`, only for `file:` addresses, since Bolts doesn't use the network.

- A player's `id` is its bus name without that prefix. Some players put a different number in it each time.
- `playerctld` is left out, because it only repeats another player. A program with several names for its player shows once. Another program that mirrors a player, such as the one of Plasma's browser extension, shows as a second one.
- `can_play` says whether the button does something now. A player that can't pause is told `Play`.
- At most 32 players. Position and seeking aren't covered.
- A cover's path can lead to anything, so the host only reads regular files, up to 16 MB.

## Tray

Off unless `services.tray_watcher` is on. The library is `sni`, which doesn't depend on Bolts.

- Bolts is a host, `org.kde.StatusNotifierHost-<pid>`, and the watcher, `org.kde.StatusNotifierWatcher`. If another program is the watcher, it is only a host of that one, and asks for the name once it is free. It doesn't wait in the queue, because Qt programs only register again if the name had no owner in between.
- Some programs register a path and others a bus name. Both work.
- An item goes when its owner leaves the bus.
- Icons: pixels if there are any, else the name, first in `IconThemePath`.
- A menu is `com.canonical.dbusmenu`. The layout is read when the menu opens, by `.OpenMenu`, after `AboutToShow`, and follows `LayoutUpdated` and `ItemsPropertiesUpdated` while it is open. `.CloseMenu` tells the program that it closed. At most 8 levels and 1000 entries.
- `ItemIsMenu`, or no `Activate` method, opens the menu on a left click too. Some programs don't say that the method is missing, so the first click may only find that out.
- 64 items and 64 icons in a menu are shown. Overlay icons aren't. `b.tray()` puts 8 in the bar at most. If there are more, it shows 7 and a popup with the rest.

## Notifications

Off unless `services.notifications` is on. Bolts is then `org.freedesktop.Notifications`, version 1.2 of the [specification](https://specifications.freedesktop.org/notification-spec/latest/).

- It never takes the name from another program. If the name is taken, it says so on screen once and waits for it in the queue. The message goes when the name is ours, when the setting is off, or with a click.
- Capabilities: `actions`, `body`, `icon-static`, `inline-reply` (KDE's addition, for written answers), `persistence`. Not `body-markup`: tags are removed and entities decoded.
- `toast` is true while the notification should be on screen: 5 seconds, unless the sender says otherwise. Five show at once. The others wait, and their time starts when they show. After a flood only the last ten wait. Critical ones, and those without an end, stay until they are closed. They don't count among the five, and there are at most five of them on screen too. After that the notification stays in the state, unless it is `transient`.
- Do not disturb ends every toast at once, critical ones too, and lets no new one come. All stay in the list, except transient ones with a time. When it goes off, only new ones become toasts.
- The state holds 100. The oldest go first.
- `replaces_id` changes the notification in place. Numbers are never used twice and never 0.
- Anyone may replace or close a notification, because `notify-send -r` does so from a new connection. Signals go to the one that sent it last. A sender may choose its number, and ours go on after it.
- The end of a toast sends no signal, since the notification is still there. `CloseNotification` for one that is gone is no error.
- Only known, well-formed tags with both halves are removed from the body. Titles and labels are plain text. At most 8 choices.
- Changes from programs that send notifications count at most 20 times a second, and all services together redraw at most 25 times.
- Raising a program's window after a click needs `xdg_activation_v1`, which isn't there yet.
- They are lost when the shell process ends. Writing them to disk follows if someone misses it.

## System

Native read-only host usage in `bolts.services.System`, filling `state.system` (`cpu`, `memory`, `disk`) on a bounded 2-second cadence without spawning subprocesses.

- **CPU:** aggregate `cpu` line from `/proc/stat` (bounded to 64 KiB). The first reading establishes a tick baseline and leaves `state.system.cpu` as `None` (`nil` in Luau) until a subsequent sample yields a positive tick delta.
- **Memory:** `/proc/meminfo` (bounded to 64 KiB), using `MemAvailable` when present and falling back to `MemFree + Buffers + Cached` when only `MemFree` is present.
- **Disk:** root filesystem (`/`) block counts via `statvfs(2)`.
- **Missing or malformed sources:** each metric independently becomes `None` (`nil` in Luau) rather than fabricating zeroes, and a `/proc/stat` gap resets the CPU baseline.

## Failures

- **An address without `unix:path=`:** say so in the log. Blood can't connect to other kinds.
- **A bus closes or isn't there:** empty the state, connect again after 1 second, doubling up to 30.
- **A name is lost:** what we served is empty until it returns.
- **A bus is slow to read:** what we send waits in memory, up to 128 MB. Then the connection ends.
- **A message is too long, 16 MiB, or has too many values, 100,000:** it is skipped, and the sender gets no answer.

## Done when

- [x] Each works with a real `dbus-daemon` and a stand-in program, and comes back after that program or the bus restarts
- [x] Bolts takes no name unless the settings say so
- [x] A tray menu of a real program opens and works
- [x] `notify-send` shows a toast, its action comes back, and it goes in time
- [x] The example bar shows all four
