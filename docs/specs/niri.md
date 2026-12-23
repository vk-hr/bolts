# niri

Niri listens on the socket named by `$NIRI_SOCKET`. Each message is one line of JSON.

## Library

The [`niri`](../../pkg/niri/README.md) package. Pure code, `caps: []`. It splits lines, decodes events, encodes requests and keeps the state up to date.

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
| `WindowUrgencyChanged` | Mark or clear urgent |

Names, fields and rules come from niri's own `niri-ipc` crate at 26.04.

- **Ignore unknown events and unknown fields.** Niri adds them between versions. Custom builds do too: the one we recorded sends `TouchpadToggled`, which the 26.04 release doesn't have.
- Workspaces have a stable `id` and a position `idx`. Use `id` for identity and `idx` for order.
- A workspace's name may be null, and so may its output while no monitor is connected.
- Events may briefly disagree with each other, so one about an unknown workspace or window is ignored.
- Workspaces arrive in no particular order.
- Window titles are untrusted text of any length.

## State

The config sees Bolts types, not niri's, so another compositor can fill them later.

```blood
pub struct Workspace {
    id: u64
    index: u64
    name: Option<str>
    output: Option<str>
    active: bool      // shown on its output
    focused: bool     // has keyboard focus
    urgent: bool
}
```

## Requests for milestone 1

Focus a workspace by `id`. Others follow when something needs them.

## Failures

- **No socket at startup:** the bar runs with no workspaces, and says so once in the log.
- **Connection lost:** clear the state, then reconnect after 1 second, doubling up to 30. The stream sends full state again, so nothing needs merging. This only helps while the same niri runs: the socket's name contains niri's process id, and a new niri starts a new shell.
- **A line that isn't valid JSON:** log it, skip it and continue.

## Done when

Library:

- [x] A recorded stream produces the expected state, however it is cut, including unknown events
- [x] Asking niri to focus a workspace works, tested on a real niri

Bolts:

- [ ] Clicking a workspace focuses it
- [ ] After a dropped connection, the list comes back
