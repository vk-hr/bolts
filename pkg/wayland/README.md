# wayland

A Wayland client library for [Blood](https://github.com/anomalyco/blood). The code for each protocol is generated from its XML, and works with any connection.

| Package | What it is |
|---|---|
| `wayland` | Objects, events, errors, and the `Backend` trait that a connection implements |
| `wayland.protocols` | Generated: the core protocol, layer shell, viewporter, fractional scale and cursor shape |
| `wayland.libwayland` | A connection through the system's `libwayland-client`, for programs whose GPU driver draws to the window |
| `wayland.scan` | The generator. `wayland.scan.cli` is its command |

Prototype quality. A connection in pure Blood, without `libwayland`, comes next.

## Use

```blood
provide { wayland.libwayland.Native } {
    let conn = wayland.libwayland.Connection.open()?
    let registry = conn.display().get_registry(mut conn)?
    loop {
        conn.wait(-1)?                      // send requests, then wait for events
        while conn.next()? is .Some(e) {
            if registry.event(e) is .Some(.Global { name, interface, version }) {
                // let seat: wayland.protocols.WlSeat = registry.bind(mut conn, name, std.num.min(version, 9))?
            }
        }
    }
}
```

[`examples/wayland-bar`](../../examples/wayland-bar/bar.blood) is a complete program: a bar that changes colour when clicked.

- **Requests are methods, and events are enums.** `surface.commit(mut conn)?` sends one. `surface.event(e)` returns the event if it is for that surface.
- **Requests wait** until `wait` or `prepare`. If a GPU driver draws to your window, call `submit` first, so that your requests come before the driver's.
- **Mistakes are errors, not crashes.** A request that the object's version lacks, or one on a destroyed object, fails and sends nothing.
- **Descriptors in events** are closed at the next `next` call, unless you keep them with `take_fd`.
- **In your own event loop,** use `prepare`, `poll_fd` and `finish` instead of `wait`.
- **The text of a protocol error** goes to standard error, because `libwayland` doesn't pass it on. You get the interface and the code.

## Your own protocols

```sh
blood build wayland.scan.cli.main -o wayland-scan
./wayland-scan --namespace my.protocols --out src --import wayland.protocols wayland.xml my-protocol.xml
```

`--import` names a namespace that already has the code for a file. Interfaces that no file describes appear as plain `wayland.ObjectId`s. The generator was tried on the 65 files in wayland-protocols 1.50, wlr-protocols and Wayland 1.26 that don't describe the same interface twice, and all of the output compiles.

## Tests

From the repository root, inside `nix develop`:

```sh
blood test pkg/wayland pkg/wayland/scan pkg/wayland/protocols pkg/wayland/libwayland
pkg/wayland/protocols/generate.sh   # after changing the generator or an XML file
nix shell nixpkgs#cage nixpkgs#wlrctl nixpkgs#grim nixpkgs#imagemagick -c examples/wayland-bar/try.sh   # a real niri, without a screen
```
