# niri

Niri listens on the socket named by `$NIRI_SOCKET`. Each message is one line of JSON.

## Library

Pure code, `caps: []`. It splits lines, decodes events and encodes requests.

Two connections are used: one that receives the event stream, and one for requests.

## Events for milestone 1

| Event | Effect |
|---|---|
| `WorkspacesChanged` | Replace all workspaces |
| `WorkspaceActivated` | Change the active workspace on an output, and the focused one |
| `WorkspaceActiveWindowChanged` | Change that workspace's active window |
| `WorkspaceUrgencyChanged` | Mark or clear urgent |
| `WindowsChanged` | Replace all windows |
| `WindowOpenedOrChanged` | Add or replace one window |
| `WindowClosed` | Remove one window |
| `WindowFocusChanged` | Change the focused window |

`WorkspacesChanged` and `WindowsChanged` were seen at the start of a stream from niri 26.04. The other names come from the working niri client in `screws`. Check all fields against niri's `niri-ipc` documentation when writing the types.

- **Ignore unknown events and unknown fields.** Niri adds them between versions. The 26.04 stream already sends `CastsChanged` and `TouchpadToggled`.
- Workspaces have a stable `id` and a position `idx`. Use `id` for identity and `idx` for order.
- A workspace's name may be null.
- Workspaces arrive in no particular order.
- Window titles are untrusted text of any length.

## State

The config sees Bolts types, not niri's, so another compositor can fill them later.

```blood
pub struct Workspace {
    id: u64
    index: u64
    name: Option<str>
    output: str
    active: bool      // shown on its output
    focused: bool     // has keyboard focus
    urgent: bool
}
```

## Requests for milestone 1

Focus a workspace by `id`. Others follow when something needs them.

## Failures

- **No socket at startup:** the bar runs with no workspaces, and says so once in the log.
- **Connection lost:** clear the state, then reconnect after 1 second, doubling up to 30. The stream sends full state again, so nothing needs merging.
- **A line that isn't valid JSON:** log it, skip it and continue.

## Done when

- Recorded streams produce the expected state, including a stream with an unknown event.
- Clicking a workspace focuses it.
- Restarting niri in a nested session restores the list.
