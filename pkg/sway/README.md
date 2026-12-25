# sway

Pure Sans-I/O (`caps: []`) implementation of the Sway/i3 IPC binary protocol: framing, encoders, streaming reader, and workspace/window state tracking.

It does no I/O. Open the Unix socket at `$SWAYSOCK` (or `$I3SOCK`), write encoded request frames, and feed received bytes into `sway.Reader`.

```blood
// Send sway.encode_get_workspaces(), sway.encode_get_tree(), and sway.encode_subscribe(["workspace", "window"]).
reader.feed(bytes)
while reader.next() is .Some(packet) {
    state.apply_packet(packet)?
}
// state.workspaces and state.focused_window are now up to date.
```

## Protocol coverage

- **Framing:** `"i3-ipc"` magic (6 bytes) + `u32` LE payload length (bounded `<= 4 MiB`) + `u32` LE message type + UTF-8 JSON payload.
- **Requests:** `RUN_COMMAND (0)`, `GET_WORKSPACES (1)`, `SUBSCRIBE (2)`, `GET_OUTPUTS (3)`, `GET_TREE (4)`.
- **Events (`0x8000_0000` bit):** `workspace`, `output`, `window`, `shutdown`.
- **State:** `workspaces` (`num`, `name`, `output`, `focused`, `visible`, `urgent`) and `focused_window` (`id`, `name`, `app_id`) updated from `GET_WORKSPACES`/`GET_TREE` replies and `workspace`/`window` events.

## Tests

```sh
blood test pkg/sway
```
