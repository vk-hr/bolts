# wayland

A Wayland client library for [Blood](https://github.com/anomalyco/blood). The code for each protocol is generated from its XML, and works with any connection.

| Package | What it is |
|---|---|
| `wayland` | A connection in pure Blood, `Client`. Also objects, events, errors, and the `Backend` trait that every connection implements |
| `wayland.protocols` | Generated: the core protocol, layer shell, viewporter, fractional scale and cursor shape |
| `wayland.libwayland` | A connection through the system's `libwayland-client`, for programs whose GPU driver draws to the window |
| `wayland.fake` | A compositor for tests, which does no I/O |
| `wayland.scan` | The generator. `wayland.scan.cli` is its command |
| `wayland.conformance` | Tests that both connections behave the same |

Prototype quality.

## Which connection

| | `wayland.Client` | `wayland.libwayland.Connection` |
|---|---|---|
| Links C libraries | Only libc | `libwayland-client` |
| Who reads and writes the socket | You, for example with [`fdio`](../fdio/README.md) | The connection |
| A GPU driver can draw to your window | No | Yes |

Requests and events are the same with both, so code that takes any `B: wayland.Backend` works with either.

## Use in pure Blood

Add it with `allow_ffi: true`, which `std.os.Libc` needs. `Client` turns requests into bytes, and bytes into events. You move them:

```blood
provide { fdio.Native, std.os.Libc } {
    let socket = fdio.connect_wayland()?
    defer socket.close()
    let client = wayland.Client.new()
    defer fdio.close_all(client.close())
    let display: wayland.protocols.WlDisplay = client.display()
    let registry = display.get_registry(mut client)?
    loop {
        let wayland.Output { bytes, fds, unused } = client.take_output()
        fdio.close_all(move unused)
        socket.send(bytes, move fds)?       // sends requests, or keeps what doesn't fit
        socket.wait(-1)?
        let fdio.Received { bytes: arrived, fds: with, ended } = socket.receive()?
        client.feed(arrived, move with)?
        while client.next()? is .Some(e) {
            if registry.event(e) is .Some(.Global { name, interface, version }) {
                // let seat: wayland.protocols.WlSeat = registry.bind(mut client, name, std.num.min(version, 9))?
            }
        }
        if ended { break }                  // the compositor left
    }
}
```

[`examples/shm-bar`](../../examples/shm-bar/main.blood) is a complete program: a bar that changes colour when clicked, drawn with shared memory.

- **Call `next` until it returns `.None`** before you wait. Events stay in the client until then.
- **An error from `next` or `feed` ends the connection.** Every later call fails with the same one. For a protocol error it has the interface, the code and the compositor's text.
- **Descriptors are never lost.** The client gives back the ones to close in `Output.unused`, and the rest from `close`. The compiler makes you handle both lists, but it can't make you call `close`.
- **Broken input is an error, never a crash.** At most 16 MiB may wait in each direction, and at most 1024 descriptors that came in.

## Use with `libwayland`

```blood
provide { wayland.libwayland.Native } {
    let conn = wayland.libwayland.Connection.open()?
    let registry = conn.display().get_registry(mut conn)?
    loop {
        conn.wait(-1)?                      // send requests, then wait for events
        while conn.next()? is .Some(e) {
            // the same as above
        }
    }
}
```

[`examples/wayland-bar`](../../examples/wayland-bar/main.blood) is the same bar with this connection.

- **Requests wait** until `wait` or `prepare`. If a GPU driver draws to your window, call `submit` first, so that your requests come before the driver's.
- **In your own event loop,** use `prepare`, `poll_fd` and `finish` instead of `wait`.
- **The text of a protocol error** goes to standard error, because `libwayland` doesn't pass it on. You get the interface and the code.

## With both

- **Requests are methods, and events are enums.** `surface.commit(mut conn)?` sends one. `surface.event(e)` returns the event if it is for that surface.
- **Mistakes are errors, not crashes.** A request that the object's version lacks, or one on a destroyed object, fails and sends nothing.
- **Descriptors in events** are closed at the next `next` call, unless you keep them with `take_fd`.
- **Code that handles descriptors** needs `std.os.Libc`, also in `wayland.fake`. Packages that depend on `wayland` or `wayland.fake` need `allow_ffi: true`.

## Your own protocols

```sh
blood build wayland.scan.cli.main -o wayland-scan
./wayland-scan --namespace my.protocols --out src --import wayland.protocols wayland.xml my-protocol.xml
```

`--import` names a namespace that already has the code for a file. Interfaces that no file describes appear as plain `wayland.ObjectId`s. The generator was tried on the 65 files in wayland-protocols 1.50, wlr-protocols and Wayland 1.26 that don't describe the same interface twice, and all of the output compiles.

## Test your own client

`wayland.fake.Compositor` is the other side of a connection. It checks requests like a real compositor, and answers `sync`, `get_registry` and `bind`. The rest is up to your test:

```blood
let fake = wayland.fake.Compositor.new()
let name = fake.advertise("wl_output", 4)                 // `withdraw` takes this name
fake.feed(bytes, move fds)?                               // what the client sent
while fake.next()? is .Some(request) { }                  // fails if the client broke a rule
if fake.newest("zwlr_layer_surface_v1") is .Some(layer) {
    let _ = fake.send(layer, "configure", [.Uint { value: 1 }, .Uint { value: 800 }, .Uint { value: 30 }])?
}
let output = fake.take_output()                           // for the client, like Client.take_output
```

It knows the protocols in `wayland.protocols`, and the general rules: which objects, requests and versions exist. It doesn't know rules of one protocol, such as waiting for `configure` before drawing.

## Tests

From the repository root, inside `nix develop`:

```sh
blood test pkg/wayland pkg/wayland/fake pkg/wayland/conformance pkg/wayland/scan pkg/wayland/protocols pkg/wayland/libwayland
pkg/wayland/protocols/generate.sh   # after changing the generator or an XML file
nix shell nixpkgs#cage nixpkgs#wlrctl nixpkgs#grim nixpkgs#imagemagick -c examples/shm-bar/try.sh   # a real niri, without a screen; also wayland-bar
```

`conformance/testdata/niri.txt` is what niri 26.04 without a screen sent to a small client, one read per line. `conformance/record.sh` makes it again.
