# sni

Tray items and their menus for any program, in pure Blood on top of [`dbus`](../dbus/README.md). It is both halves of a tray in the [StatusNotifierItem](https://www.freedesktop.org/wiki/Specifications/StatusNotifierItem/) protocol: the watcher, where programs register their items, and the host, which follows them. Menus are `com.canonical.dbusmenu`.

It does no I/O, has no clock and draws nothing. [`examples/tray-list`](../../examples/tray-list/main.blood) is a complete program.

This is a prototype: tested, but young, and its API can still change.

## Add it

```sh
blood pkg add https://github.com/vk-hr/bolts.git --path=pkg/sni --rev=<commit>
```

It brings `dbus` along, but add that too, since you make the connection.

## Use

This prints the tray whenever it changes. Connect the socket as in [`dbus`](../dbus/README.md#use).

```blood
fn show_tray(socket: std.os.Fd) needs { std.sys.Clock, std.sys.Net, std.sys.Stdio } fails { std.sys.IoError, dbus.Invalid, dbus.Ended } {
    let pid = std.os.current_pid()
    let bus = dbus.Connection.new()
    let watcher = sni.Watcher.new(mut bus, sni.host_name(pid))?
    let host = sni.Host.new(mut bus, pid)?
    loop {
        while !bus.output().is_empty() { bus.sent(std.sys.Net.send_from(socket, bus.output(), 0)?) }
        let bytes = std.bytes.Bytes.new()
        if std.sys.Net.recv_upto(socket, mut bytes, 65536)? == 0 { return }
        bus.feed(bytes.view_of())
        let changes: Vec<sni.Change> = []
        while bus.next()? is .Some(event) {
            watcher.handle(mut bus, event)
            changes.append_move(host.handle(mut bus, event, std.sys.Clock.now()))
        }
        if changes.is_empty() { continue }
        for id in host.ids() {
            if host.item(id) is .Some(item) { std.sys.Stdio.write_out("${item.label()}\n")? }
        }
    }
}
```

- **Pass every event to the watcher first,** then to the host.
- **After every call, send the connection's `output()`.** Nothing here waits for an answer. What programs answer comes later as a `Change`.
- **Also wait for `host.wake_at()`,** and call `host.wake(mut bus, now)` then. Programs that never answer are given up there, after 5 seconds. The example above leaves this out.
- **To stop while the connection goes on,** call `watcher.close(mut bus)` and `host.close(mut bus)`. Another program can then have the watcher's name.
- **When the connection ends,** make a new `Watcher` and `Host` on the next one.

**Only make a `Watcher` if the user wants your tray.** It takes a name that another desktop may look for. It never takes it from another program. The host works without it, with whichever watcher there is, and changes over when that one goes.

## Items

`host.ids()` are the items in the order in which they came, and `host.item(id)` is one of them. `Change.Item` says that it came, changed or went.

- `label()` is the best text there is: the title, else the tooltip, else the name.
- `icon` has a name, pixels, or both. Pixels are ARGB, and `Icon.pixmaps` has all sizes that were sent. Look for names in `icon_folder` first. Use `attention` instead while the status is `.NeedsAttention`, if it has something.
- Don't show items that are `.Passive`.

A left click calls `host.activate`. With `only_menu`, open the menu instead. Some programs don't say that they can't be activated. That shows on the first click, and `only_menu` is then true. The others are `secondary_activate` (middle click), `scroll`, and `context_menu`, for programs that draw their own menu (`has_menu` is false).

## Menus

```blood
host.open_menu(mut bus, id, now)       // then Change.Menu { id }, and host.menu(id) has the entries
host.choose(mut bus, id, entry.id)     // false if it isn't there, is off or is hidden
host.close_menu(mut bus, id)           // also after choosing
```

A menu is read when it opens, and followed until it closes. The entries of the last time stay until then, so there is something to show at once. Submenus that programs only fill when they open are asked for right away, so the whole tree arrives without more calls.

Leave out entries that aren't `visible`. `png` is an icon as a PNG file, else `icon` is a name to look for in `Menu.icon_folders` and then in the item's `icon_folder`.

## Limits

- **Everything is untrusted.** Texts can be long and contain line breaks, icon names can be paths, and a `png` can be anything. Pixmaps have not been checked against their size.
- **At most** 256 items, 16 pixmaps in an icon, and 1000 entries in 8 levels of a menu. The rest is left out.
- **An item whose program doesn't answer at all** isn't in `ids()` until it does.
- **Not covered:** overlay icons are passed on but not combined, animated attention icons (`AttentionMovieName`), activation tokens, and shortcuts in menus. Mnemonics are removed from labels.

## Tests

From the repository root:

```sh
nix develop -c blood test pkg/sni                # starts private buses, and needs $BOLTS_TEST_BUS from the shell
nix develop -c examples/tray-list/try.sh         # with a GTK and a Qt program, in a compositor that nobody sees
```

Nothing here connects to your own buses.
