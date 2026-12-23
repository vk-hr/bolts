# Architecture

Bolts runs a desktop that the user wrote in Blood. This page says which process does what, how data moves, and what happens on reload or failure.

Statements marked **Unproven** have not been tested yet. The [roadmap](roadmap.md#first-three-experiments) says which experiment settles each one.

## Processes

| Process | Command | Runs user code | Job |
|---|---|---|---|
| Supervisor | `bolts run` | No | Watches the config, builds it, starts the shell and restarts it after a crash |
| Shell | started by the supervisor | Yes, loaded as a library | Owns windows, service connections, input and drawing |
| Lock screen | `bolts lock` | No | Locks the session and checks the password |

The user's config can crash. In a test on Blood 0.0.19, an out-of-bounds index inside a loaded library ended the whole host process with exit code 101. So the process that runs user code is never the one that recovers from it, and never the one guarding the session.

```text
 config dir ──watch──> supervisor ──build──> shell-<n>.so
                          │  ▲                    │
                   start, │  │ exit status,       │ load
                   reload │  │ "loaded", "failed" │
                          ▼  │                    ▼
 niri IPC ──────────┐   ┌─────────── shell process ───────────┐
 D-Bus ─────────────┼──>│ event loop ─> State ─> config.draw  │
 Wayland input ─────┘   │     ▲                      │        │
                        │     └── Action <── click   ▼        │
                        │              renderer ─> window     │──> Wayland
                        └─────────────────────────────────────┘
 bolts ctl ──socket──> Action, on the same path as a click
```

## Data flow

1. **Services produce facts.** Each service (audio, battery, workspaces) owns one part of `bolts.State` and replaces that part when something changes.
2. **The config turns state into UI.** `shell` declares windows and their contents. It has no side effects.
3. **Input produces messages.** A click sends either a built-in `bolts.Action`, such as `.ToggleMute`, or one of the user's own messages.
4. **Actions go to services.** The result comes back as new state. `bolts ctl` uses this same path, so there is only one way to change anything.

A surface redraws only when something it shows has changed.

## Event loop

The shell has one event loop on its main thread, built on `std.sys.Poll`. It waits on Wayland, both D-Bus connections, the niri socket, timers, the supervisor and the control socket.

Protocol libraries never open sockets, block or start threads. They turn bytes into messages and messages into bytes, and the loop does the I/O. See [decision 5](decisions/0005-protocols-without-io.md).

The Wayland connection for our windows is the exception. `libwayland` owns that socket, because the GPU driver needs to share it. The loop polls it and tells `libwayland` when to read and flush.

Blocking work gets its own thread and reports back through a channel. PAM is the known case.

## Drawing

The GPU draws from the first milestone. See [decision 6](decisions/0006-gpu-rendering.md).

1. `ui` lays out the tree and produces lists of shapes, text runs and images.
2. The renderer draws them on the GPU, into an image that belongs to the window.
3. The GPU driver hands that image to the compositor. No pixels are copied.

This needs `libwayland`, so Bolts uses that backend of our `wayland` package. The fallback draws offscreen and copies the pixels into a shared-memory buffer. Nothing above the renderer changes if we use it.

## Config library boundary

The supervisor compiles the config, together with `bolts` and `ui`, into a shared library. The shell loads it and calls a small set of C functions. Everything crossing the boundary is encoded bytes. No Blood pointers or types cross, because two builds may lay them out differently.

**Unproven:** a test has passed integers between a host and two versions of a library in one process. Passing UI has not been tried. The full contract is in the [reload spec](specs/reload.md).

## Reload

1. The supervisor sees a change, waits for writes to settle and copies the config into its build directory. The config itself may be a read-only Nix store path.
2. It builds the library under a new file name. The old config keeps running.
3. **If the build fails**, the shell shows the error on screen and nothing else changes.
4. **If it succeeds**, the shell loads the library, draws every surface once with it, and only then switches over.

| What | After a reload |
|---|---|
| Windows | Stay open, matched by id. New ones open and removed ones close |
| Service connections and data | Untouched |
| The user's own state | Kept if its type has not changed. Otherwise reset, with a notice |
| Scroll position, focus, running animations | Reset |
| `settings.toml` | Reloads on its own, without compiling |

If experiment 1 fails, the fallback is to restart the shell process on each reload. Windows would then close and reopen briefly.

## Crashes

- The supervisor restarts the shell with the last build that ran successfully.
- After three crashes in 30 seconds it stops loading user code and shows a built-in recovery surface with the error.
- Notification history and other provider data that must survive a crash is written to disk by the shell.
- If the supervisor dies, the shell notices its socket close and exits. systemd restarts the supervisor, which starts a new shell.

## Lock screen

The lock screen is a separate program that uses `ext_session_lock_v1`. It reads `settings.toml` for colors and fonts, and loads no config code.

- Under the protocol, the session stays locked if the lock client dies. The supervisor starts it again.
- It runs in its own systemd unit, so restarting the supervisor or shell never stops it.
- Only a PAM success for the current lock unlocks it. No action or `bolts ctl` command can.
- Passwords stay in memory that is cleared after use, and never enter `bolts.State`.
- `bolts lock` refuses to lock if no PAM service is configured.

## Trust

| Input | Treated as |
|---|---|
| The config | Fully trusted. It is native code running as the user |
| `settings.toml` | Trusted for appearance. Invalid values are reported and ignored |
| D-Bus messages, notifications, tray items, window titles | Untrusted. Sizes are limited and text is never interpreted as markup without filtering |
| `bolts ctl` | Same user only. The socket has mode 0600 and the peer's user ID is checked |

Services that replace something else on the desktop are off by default: the notification server, the tray watcher, clipboard history and the Polkit agent. A plain bar must work beside the user's existing tools.

## Who owns a feature

- **Bolts** owns windows, input, drawing, system facts, authentication and protocols.
- **The config** owns layout, wording, formats, routes and which panels exist.
- **The compositor** keeps its own switcher and overview.

Before adding something to Bolts, describe how a second, unrelated config would use it. If you can't, it belongs in the config.
