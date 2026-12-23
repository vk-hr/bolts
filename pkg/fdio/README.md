# fdio

Unix sockets that carry file descriptors, and shared memory, for [Blood](https://github.com/anomalyco/blood) on Linux. It calls libc directly and has no C source. It's meant to last until `std` can do this: see [#796](https://github.com/anomalyco/blood/issues/796).

Prototype quality. Tested on x86-64.

## Use

Add it with `allow_ffi: true`, and provide `fdio.Native` and `std.os.Libc` in `main`.

```blood
provide { fdio.Native, std.os.Libc } {
    let memory = fdio.SharedMemory.create(4096)?
    defer memory.close()
    memory.write(0, pixels)?

    let socket = fdio.Socket.connect("/run/user/1000/example")?
    defer socket.close()
    let file = memory.share()?
    let fds = Vec.new_linear<std.os.Fd>()
    fds.push_linear(move file)
    socket.send("here you go", move fds)?       // closes our copy once it's sent

    socket.wait(-1)?
    let fdio.Received { bytes, fds: arrived, ended } = socket.receive()?
    fdio.close_all(move arrived)
}
```

| Function | Does |
|---|---|
| `Socket.connect`, `Socket.from_fd` | Opens a socket by path, or takes over a connected one |
| `connect_wayland` | Finds the compositor through `$WAYLAND_SOCKET` or `$WAYLAND_DISPLAY`. Also needs `std.sys.Env` |
| `Socket.send`, `Socket.flush` | Sends what fits now, and keeps the rest |
| `Socket.receive` | Reads what has arrived, without waiting |
| `Socket.wait` | Waits until there is something to read, or room for what's kept |
| `SharedMemory.create`, `write`, `share`, `close` | Memory another program can map. It can't shrink |

- **Only `wait` waits.** In your own event loop, poll `raw_fd` for reading, and for writing too while `wants_write` is true. Then call `receive` or `flush`.
- **Descriptors don't leak.** The compiler makes you handle the ones you receive. The socket closes the ones it sent, and the ones it never could.
- **Descriptors arrive no later than the bytes you sent them with,** also when only part of those fit. They may arrive earlier.
- **When the other side leaves,** you can still read what it sent. After that, `ended` is true. Sending to it does nothing.
- **At most 16 MiB wait to be sent.** After that `send` fails with `ENOBUFS`.
- **Received descriptors are close-on-exec.** If the system dropped some, because too many are open, `receive` closes the rest and fails with `EMSGSIZE`.

## Tests

From the repository root, inside `nix develop`:

```sh
blood test pkg/fdio
```
