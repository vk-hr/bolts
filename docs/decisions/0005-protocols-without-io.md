# 5. Protocol libraries do no I/O

**Decided 2026-12-23.**

`wayland`, `dbus`, `niri` and similar libraries accept bytes and return messages, and accept messages and return bytes. They never open sockets, block, start threads or read the clock.

**Why:** tests run on recorded bytes with nothing else present. Any program can use them with its own event loop. Their manifests can declare `caps: []`, which shows users they touch nothing.

`wayland` also declares `ffi: Ffi {}`, because Blood 0.0.29 wants `std.os.Libc` wherever a number becomes an owned descriptor again; it still declares no C function of its own.

**Cost:** each user writes a small amount of socket code. Every library ships an example of it.

## Exception: the `libwayland` backend

The optional [`libwayland` backend](0006-gpu-rendering.md) owns its own socket. `libwayland` opens the connection and does all reading and writing on it, and the GPU driver shares that connection.

- Our event loop only polls the descriptor and tells the backend when to read and flush. It must never read or write the socket itself.
- The backend still starts no threads and never blocks on its own. Drawing can block, because the driver may wait for the compositor. The [rendering rules](../specs/rendering.md#when-to-draw) avoid that.
- It is a separate package, so the default `wayland` package keeps `caps: []`.
