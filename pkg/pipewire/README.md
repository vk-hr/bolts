# pipewire

A [PipeWire](https://pipewire.org/) native binary protocol client in pure Blood with no dependencies: SPA POD codec, `Core`, `Client`, `Registry`, `Node` (`SPA_PARAM_Props` volume and mute), and `Metadata` (`default.audio.sink` / `default.audio.source`).

It does no I/O and has no clock (`caps: []`). You connect the Unix socket, feed bytes in, and write `output()` back out, so it fits any event loop. [`examples/pw-list`](../../examples/pw-list/main.blood) is a complete program.

This is a prototype: tested against PipeWire + WirePlumber + `wpctl`, and its API can still change.

## Use

```blood
pub fn main() -> u8 needs { std.sys.Env, std.sys.Net, std.sys.Stdio, std.sys.Unix } fails { std.sys.IoError, pipewire.Invalid } {
    let .Some(path) = pipewire.socket_path(
        std.sys.Env.var("XDG_RUNTIME_DIR")
        std.sys.Env.var("PIPEWIRE_RUNTIME_DIR")
        std.sys.Env.var("PIPEWIRE_REMOTE")
    ) else { return 1 }
    let socket = std.sys.Unix.connect(path)?
    defer std.sys.Net.close_quiet(move socket)

    let conn = pipewire.Connection.new("my-app")
    loop {
        while !conn.output().is_empty() {
            conn.sent(std.sys.Net.send_from(socket, conn.output(), 0)?)
        }
        let bytes = std.bytes.Bytes.new()
        if std.sys.Net.recv_upto(socket, mut bytes, 65536)? == 0 { return 0 }
        conn.feed(bytes.view_of())
        while conn.next()? is .Some(event) {
            if event is .NodeChanged { .. } | .NodeRemoved { .. } | .DefaultChanged {
                for s in conn.sinks() {
                    std.sys.Stdio.write_out("sink ${s.id}: ${s.description} (${s.volume}%)\n")?
                }
            }
        }
    }
}
```

### Controls

- **Volume and mute:** `conn.set_volume(id, percent)` (0..=150 on the cubic scale matching `wpctl`: `linear = (percent / 100)^3`) and `conn.set_mute(id, muted)`.
- **Default output/input:** `conn.set_default_sink(id)` and `conn.set_default_source(id)` write `default.configured.audio.sink` / `default.configured.audio.source` on the `default` `Metadata` object.
- **Queries:** `conn.sinks()`, `conn.sources()`, `conn.streams()`, `conn.default_sink()`, `conn.default_source()`, `conn.node(id)`.
- **Flush `conn.output()`** after every call that queues protocol requests.

## Limits

- **Untrusted input:** POD depth (32), POD body size (1 MiB), container item count (4096), and frame size (`conn.set_max_frame`, default 4 MiB) are bounded; malformed frames fail with `pipewire.Invalid`.
- **Reconnection:** when the socket closes or `next()` fails, create a new `Connection` on a fresh socket.
- **Scope:** covers audio controls (sinks, sources, playback streams, volume, mute, default devices). Does not transfer audio buffers or pass file descriptors (`SCM_RIGHTS`).

## Tests

From the repository root:

```sh
direnv exec . blood test pkg/pipewire
direnv exec . examples/pw-list/try.sh
```
