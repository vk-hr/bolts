# hyprland

Pure Sans-I/O (`caps: []`) parser and state tracker for Hyprland's IPC: socket2 event stream (`event>>data\n`) and socket1 commands/JSON queries.

It does no I/O. Open `$XDG_RUNTIME_DIR/hypr/$HYPRLAND_INSTANCE_SIGNATURE/.socket2.sock` for events and `.socket.sock` for commands/queries, and feed bytes into `hyprland.Reader` and `hyprland.State`.

```blood
reader.feed(bytes)
while reader.next() is .Some(msg) {
    if msg is .Event { event } { state.apply(move event) }
}
// state.workspaces and state.active_window are now up to date.
```

## Protocol coverage

- **Events** (at most 64 KiB per line): workspaces, monitors, windows, urgency, `activelayout` and `configreloaded`. The versions that name things by address or id are used where there are two. `Event.leaves_stale()` tells which questions to ask again, because an event says that something changed but not all about it.
- **Questions:** `j/workspaces`, `j/monitors`, `j/clients`, `j/activewindow`, `j/devices` and `j/status`, each with a decoder.
- **State:** `workspaces`, `clients` with all their details, `active_window`, `focused_monitor` and `active_layout`. A workspace without a number, and a special one, is known by its address.
- **Dispatchers:** Hyprland takes Lua (`hl.dsp`) or, with `hyprland.conf`, words. `decode_syntax` reads which from the answer to `encode_status()`, and each `encode_…` takes that. `encode_dispatch` returns `.None` for anything but one dispatcher with plain values, so it can't carry a second command.

Checked against recorded data from Hyprland 0.57.2, in `testdata`.

## Tests

```sh
blood test pkg/hyprland
```
