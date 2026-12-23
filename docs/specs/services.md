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
- `fill` asks `Pictures.number` for each picture it shows, by name, path or pixels, and gets a `bolts.Picture`. The host loads what is new before anyone sees the state.
- Everything that other programs send is untrusted. Text is cut to 1024 bytes, lists have a limit, and markup is removed.
- A missing service leaves its part empty and is no problem. When it comes back, so does its part.
- A call that isn't answered within 5 seconds is forgotten.

## Battery

UPower's display device on the system bus, `/org/freedesktop/UPower/devices/DisplayDevice`, which joins all batteries. Without `IsPresent` there is none.

## Media

Every name that starts with `org.mpris.MediaPlayer2.` on the session bus is a player. The one that last started playing is first. Covers come from `mpris:artUrl`, only for `file:` addresses, since Bolts doesn't use the network.

## Tray

Off unless `services.tray_watcher` is on. The library is `sni`, which doesn't depend on Bolts.

- Bolts is a host, `org.kde.StatusNotifierHost-<pid>`, and the watcher, `org.kde.StatusNotifierWatcher`. If another program is the watcher, it is only a host of that one, and waits in the queue for the name.
- Some programs register a path and others a bus name. Both work.
- An item goes when its owner leaves the bus.
- Icons: pixels if there are any, else the name, first in `IconThemePath`.
- A menu is `com.canonical.dbusmenu`. The layout is read when the menu opens, after `AboutToShow`, and follows `LayoutUpdated` and `ItemsPropertiesUpdated` while it is open. At most 8 levels and 1000 entries.
- `ItemIsMenu`, or no `Activate` method, opens the menu on a left click too.

## Notifications

Off unless `services.notifications` is on. Bolts is then `org.freedesktop.Notifications`, version 1.2 of the [specification](https://specifications.freedesktop.org/notification-spec/latest/).

- It never takes the name from another program. If the name is taken, it says so on screen once and waits for it in the queue.
- Capabilities: `actions`, `body`, `icon-static`, `persistence`. Not `body-markup`: tags are removed and entities decoded.
- `toast` is true until the time is up, 5 seconds unless the sender says otherwise. A critical one stays until it is closed. After that the notification stays in the state, unless it is `transient`.
- The state holds 100. The oldest go first.
- `replaces_id` changes the notification in place. Numbers are never used twice and never 0.
- `NotificationClosed` and `ActionInvoked` go only to the program that sent the notification.
- They are lost when the shell process ends. Writing them to disk follows if someone misses it.

## Failures

- **A bus closes or isn't there:** empty the state, connect again after 1 second, doubling up to 30.
- **A name is lost:** what we served is empty until it returns.

## Done when

- [ ] Each works with a real `dbus-daemon` and a stand-in program, and comes back after that program or the bus restarts
- [ ] Bolts takes no name unless the settings say so
- [ ] A tray menu of a real program opens and works
- [ ] `notify-send` shows a toast, its action comes back, and it goes in time
- [ ] The example bar shows all four
