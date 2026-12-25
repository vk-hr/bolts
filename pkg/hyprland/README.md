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

- **Socket2 events (bounded `<= 64 KiB` per line):** `workspace`, `workspacev2`, `focusedmon`, `focusedmonv2`, `activewindow`, `activewindowv2`, `createworkspace`, `createworkspacev2`, `destroyworkspace`, `destroyworkspacev2`, `urgent`, `monitoradded`, `monitorremoved`.
- **Socket1 encoders & JSON decoders:** `j/workspaces`, `j/activewindow`, `j/monitors`, `dispatch workspace <id>`.
- **State:** `workspaces` (`id`, `name`, `monitor`, `focused`, `urgent`), `active_window` (`address`, `title`, `class`), `focused_monitor`, `urgent_window`.

## Tests

```sh
blood test pkg/hyprland
```
