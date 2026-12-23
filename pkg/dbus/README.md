# dbus

A [D-Bus](https://dbus.freedesktop.org/doc/dbus-specification.html) client in pure Blood with no dependencies: calls, signals, properties, names, and objects that others can call.

It does no I/O and has no clock. You connect the socket, pass in what arrives and send what it gives you, so it fits any event loop. [`examples/dbus-watch`](../../examples/dbus-watch/main.blood) is a complete program.

This is a prototype: tested, but young, and its API can still change.

## Add it

```sh
blood pkg add https://github.com/vk-hr/bolts.git --path=pkg/dbus --rev=<commit>
```

## Use

This follows a battery and prints its charge, also after the service restarts.

```blood
pub fn main() -> u8 needs { std.sys.Env, std.sys.Net, std.sys.Stdio, std.sys.Unix } fails { std.sys.IoError, dbus.Invalid, dbus.Ended } {
    let paths = dbus.socket_paths(std.sys.Env.var("DBUS_SYSTEM_BUS_ADDRESS") ?? dbus.SYSTEM_BUS)?
    let socket = std.sys.Unix.connect(paths[0])?
    defer std.sys.Net.close_quiet(move socket)
    follow_battery(socket)?
    0
}

fn follow_battery(socket: std.os.Fd) needs { std.sys.Net, std.sys.Stdio } fails { std.sys.IoError, dbus.Invalid, dbus.Ended } {
    let bus = dbus.Connection.new()
    let battery = dbus.Remote.new(mut bus, "org.freedesktop.UPower", "/org/freedesktop/UPower/devices/DisplayDevice", "org.freedesktop.UPower.Device")?
    loop {
        while !bus.output().is_empty() { bus.sent(std.sys.Net.send_from(socket, bus.output(), 0)?) }
        let bytes = std.bytes.Bytes.new()
        if std.sys.Net.recv_upto(socket, mut bytes, 65536)? == 0 { return }
        bus.feed(bytes.view_of())
        while bus.next()? is .Some(event) {
            if battery.handle(mut bus, event) {
                if battery.get("Percentage") is .Some(v) && v.f64() is .Some(charge) { std.sys.Stdio.write_out("$charge%\n")? }
                else { std.sys.Stdio.write_out("no battery\n")? }
            }
        }
    }
}
```

This needs `caps: [.Env, .Net, .Stdio]` in your package. Get the socket's path from `dbus.socket_paths($DBUS_SESSION_BUS_ADDRESS)`, or for the system bus from `$DBUS_SYSTEM_BUS_ADDRESS` or else `dbus.SYSTEM_BUS`. Connect to the first one that works, with `std.sys.Unix.connect`.

**After everything that you do with the connection, send its `output()`.** Calls, replies and `Remote`s only add to it.

### Values

`dbus.Value` has a variant for each type. The methods that read look through D-Bus variants and return `.None` if the value is something else:

```blood
v.str()  v.bool()  v.i32()  v.u32()  v.i64()  v.u64()  v.f64()    // integers convert if they fit
v.get("urgency")                                                 // a key of an a{sv}
v.items()  v.at(0)  v.strs()  v.entries()                        // arrays, structs and dicts
v.bytes()                                                        // an ay, in one piece
```

To build them: `.Str("text")`, `.Uint32(5)`, `dbus.strs(["a", "b"])`, `dbus.dict([("urgency", .Byte(1))])` for an `a{sv}`, and `dbus.variant(value)`. An array says what its items are, because it can be empty: `.Array { of: "(iiay)", items }`.

### Calls and signals

```blood
let serial = bus.call(dbus.Call { to, path, interface, member, body: [.Str("text")] })?
// later: Event.Reply { serial, result }, where the result is .Ok(values) or .Err(failure)
bus.add_match(dbus.Match { sender, path, interface, member })?
// later: Event.Signal { message }, with message.named(interface, member) and message.arg(0)
```

- **Timeouts are yours.** A program that hangs never answers. When you have waited long enough, call `bus.forget(serial)`.
- **Check signals.** An `Event.Signal` can come from any of your rules, or from a program that sent it only to you. Compare `message.sender`, which the bus fills in, or use `Remote.sent`.

### Another program's object

`Remote` follows one interface. Pass every event to `handle`, which returns whether something changed. `is_ready()` is false while the program isn't there, and its properties are gone then.

- **Its own signals** arrive as `Event.Signal` without a rule. `remote.sent(message)` says whether it is from this object.
- **Changes that it doesn't announce as properties:** call `remote.refresh(mut bus)`. Tray items need this after `NewIcon` and similar signals.
- **It doesn't start the program.** To let the bus start it, call `StartServiceByName` of `org.freedesktop.DBus` with the name and `.Uint32(0)`.
- **When you don't need it any more,** call `remote.close(mut bus)`, or the bus keeps sending its signals.

`Names.new(mut bus, "org.mpris.MediaPlayer2")` follows all names with a prefix. Its `handle` returns which came and went, for example to make a `Remote` for each.

### Your own objects

```blood
bus.export("/org/example/Thing", dbus.Interface {
    name: "org.example.Thing"
    methods: [dbus.Method { name: "Add", takes: [("a", "i"), ("b", "i")], returns: [("sum", "i")] }]
    properties: [dbus.Property { name: "Total", value: .Int32(0) }]
})?
bus.request_name("org.example.Thing", dbus.NameOptions {})?
// later: Event.Call { message }. Answer with bus.reply(message, values) or bus.reply_error(...).
bus.set_property("/org/example/Thing", "org.example.Thing", "Total", .Int32(3))?     // tells everyone
```

`Event.Call` only brings methods that you declared, with the types that you declared. The library answers `Introspect`, `Properties`, `Peer.Ping` and every wrong call, also if you export nothing.

`NameAcquired`, `NameLost`, `NameTaken` and `NameRefused` say what became of a name. By default you wait in the queue, and never take it from another program.

## Limits

- **When `next()` fails,** the connection is over. Make a new one, and new `Remote`s, `Names` and exports. It can't see that the socket closed, so handle that the same way.
- **Everything from other programs is untrusted.** The library checks the format, never the meaning. Text can be long or contain line breaks.
- **Memory:** a message can be 128 MiB, and many small values take up to 40 times their size. Set `bus.max_message` to less if you can. Longer messages are skipped, and an answer that is too long never comes.
- **Not covered:** passing file descriptors, sockets that aren't files (TCP and abstract ones, since `std` can't connect to them), other authentication than `EXTERNAL`, properties that others may set, `ObjectManager`, and `GetMachineId`.

## Tests

From the repository root:

```sh
nix develop -c blood test pkg/dbus               # starts private buses, and needs $BOLTS_TEST_BUS from the shell
nix develop -c blood bench pkg/dbus              # decoding a 1 MB picture
nix develop -c examples/dbus-watch/try.sh        # the example, restarts and dbus-send
```

`testdata/dbus-1.16.bin` was recorded on a private bus by `testdata/record.sh`. Nothing here connects to your own buses.
