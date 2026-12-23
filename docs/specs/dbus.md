# D-Bus

The `dbus` library, and what Bolts expects from it. The wire format, authentication and message bus come from the [D-Bus specification](https://dbus.freedesktop.org/doc/dbus-specification.html).

## Library

Pure Blood, `caps: []`, no I/O, no clock. It never depends on Bolts. You connect the socket, pass in what you read and send what it gives you.

```blood
let bus = dbus.Connection.new()               // authenticates and says Hello by itself
bus.feed(bytes)                               // what the socket sent
let out = bus.output()                        // what to send, until bus.sent(n)
while bus.next()? is .Some(event) { ... }      // Connected, Reply, Signal, Call, NameLost ...
let serial = bus.call(dbus.Call { to: "org.freedesktop.UPower", path, interface, member, body })
```

| Part | Does |
|---|---|
| Values | Every D-Bus type. Reads and writes both byte orders, and checks signatures |
| `Connection` | Authentication, `Hello`, serials, matching replies to calls, match rules |
| `Remote` | One interface of an object in another program: its properties, kept up to date, also when that program restarts |
| Exporting | Answers calls to our objects, including `Introspect`, `Properties` and `Peer` |
| Addresses | Reads `$DBUS_SESSION_BUS_ADDRESS` and finds the system bus's socket |

- **Authentication** is `EXTERNAL`. We don't ask to pass descriptors. The login manager's inhibitors need that in milestone 4, so leave room for it.
- **Limits.** The specification's limits hold: 128 MiB for a message, 64 MiB for an array, 32 levels of arrays and of structs in a signature, and 64 levels of anything in a message. The caller can set a lower limit for a message. Bolts uses 16 MiB. A longer one is skipped, or any program could cut us off from the bus.
- **Memory.** A decoded value takes some 400 bytes, and in a message only one or two. So a message also has a limit of values, a million unless the caller sets another. Bolts uses 100,000. The bytes of an `ay` count as one. One with more is skipped too.
- **A message that breaks the format ends the connection**, as the specification demands, and is an error. One that is only unexpected is skipped. Input never traps.
- **A call without an answer** is the caller's to time out, because the library has no clock. A reply after that is ignored.

### `Remote`

This is what makes a service that restarts come back, so every service uses it.

1. Match `NameOwnerChanged` for the name and all signals of the object, then ask `GetNameOwner`. In that order, or a change in between gets lost. The bus keeps both rules when the owner changes.
2. When there is an owner, ask `GetAll`.
3. Apply `PropertiesChanged`. If properties are only named as invalidated, ask `GetAll` again.
4. When the owner goes, the properties are empty. When it returns, start at 2.

Changes from an earlier owner are ignored.

## Tests

- Recorded and hand-made bytes in both byte orders, cut at every place, and random input.
- **A private bus:** the Nix shells and checks have `dbus-daemon`, and `$BOLTS_TEST_BUS` names a config for one that starts nothing by itself. Start it with `dbus-daemon --config-file=$BOLTS_TEST_BUS --nofork --print-address --address=unix:path=<private folder>/bus`.
- **Never the real session or system bus.** Tests remove `DBUS_SESSION_BUS_ADDRESS` and `DBUS_SYSTEM_BUS_ADDRESS`, and don't fall back to the usual sockets.

## Done when

- [x] An example without Bolts shows a service's properties and follows changes
- [x] It exports an object that another D-Bus program can call and introspect
- [x] A service that restarts is followed
- [x] `dbus` has a README
