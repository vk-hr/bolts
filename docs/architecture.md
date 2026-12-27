# Architecture

Bolts runs a desktop that the user wrote in Blood. This page says which process does what, how data moves, and what happens on reload or failure.

## Processes

| Process | Command | Runs user code | Job |
|---|---|---|---|
| Supervisor | `bolts run` | No | Watches the config, builds it, starts the shell and restarts it after a crash |
| Shell | started by the supervisor | Yes, loaded as a library | Owns windows, service connections, input and drawing |
| Lock screen | `bolts lock` | No | Locks the session and checks the password |

The user's config can crash or hang. The shell [survives most crashes](decisions/0004-processes-and-reload.md), but not a hang or a fault in C code. So the process that runs user code is never the one that recovers from it, and never the one guarding the session.

```mermaid
flowchart LR
    cfg["Config Dir (~/.config/bolts)"] -->|inotify watch| sup["Supervisor (bolts run)"]
    sup -->|blood build --emit cdylib| lib["shell-N.so"]
    sup <-->|"start, reload, settings / loaded, failed"| loop

    subgraph shell["Shell Process (bolts.host)"]
        direction TB
        loop["Main Event Loop (poll)"]
        state["bolts.State"]
        config["Config Library (shell / update)"]
        gfx["Renderer (wgpu / wl_shm fallback)"]

        loop --> state
        state -->|JSON over C ABI| config
        config -->|FrameBuffers| gfx
        config -->|bolts.Action| loop
    end

    lib -.->|dlopen| config

    niri["niri IPC"] --> loop
    dbus["System & Session D-Bus (UPower, MPRIS, SNI, Notifications, NM, BlueZ, Polkit, logind)"] <--> loop
    pw["PipeWire"] <--> loop
    ctl["bolts ctl (ctl.sock, 0600, SO_PEERCRED)"] -->|bolts.Action| loop
    wl["Wayland Compositor"] -->|pointer, keyboard, IME, clipboard, idle| loop
    gfx -->|layer-shell / xdg-popup| wl

    subgraph lock["Standalone Lock Process (bolts lock, never loads the bar)"]
        direction TB
        lockmain["bolts.lock (settings.toml, and lock/lock.blood if there is one)"]
        pictures["bolts-pictures helper: one child per picture, with seccomp"]
        pam["PAM Worker Thread (explicit_bzero)"]
        lockmain <-->|"auth request / pipe fd"| pam
        lockmain <-->|"paths / pixels in shared memory"| pictures
    end

    loop -.->|"spawn on Lock / idle / sleep / lid"| lockmain
    lockmain <-->|"ext_session_lock_v1 (unlock only on PAM Ok)"| wl
```

## Data flow

1. **Services produce facts.** Each service (audio, battery, workspaces) owns one part of `bolts.State` and replaces that part when something changes.
2. **The config turns state into UI.** `shell` declares windows and their contents. It has no side effects.
3. **Input produces messages.** A click sends either a built-in `bolts.Action`, such as `.FocusWorkspace`, or one of the user's own messages.
4. **Actions go to services.** The result comes back as new state. `bolts ctl` uses this same path, so there is only one way to change anything.

A surface redraws only when something it shows has changed.

## Event loop

The shell has one event loop on its main thread (`poll`). It waits on Wayland (windows, keyboard/IME, clipboard, `ext_idle_notifier_v1`), both D-Bus connections, PipeWire, the niri socket, `polkit-agent-helper-1` / sleep-readiness pipes, timers, the supervisor and the control socket.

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

The supervisor compiles the config, together with `bolts` and `ui`, into a shared library. The shell loads it and calls a small set of C functions.

- A frame crosses as flat arrays with a fixed C layout, which the renderer reads directly.
- To size text, the library calls back into the shell. So it contains no font, window or drawing code.
- No other Blood types cross, because two builds may lay them out differently.

[Experiment 1](../experiments/hot-reload/README.md) showed this working with `ui`. The full contract is in the [reload spec](specs/reload.md).

## Reload

```mermaid
flowchart LR
    edit["Config Saved"] --> copy["Settle & Copy to Build Dir"]
    copy --> build["Build shell-N.so"]
    build -->|compile error| err["Show Error Overlay (Old Config Stays)"]
    build -->|success| load["Load & Draw Every Surface Once"]
    load -->|crash| err
    load -->|ready| swap["Switch In Place (Windows & State Kept)"]
```

1. The supervisor sees a change, waits for writes to settle and copies the config into its build directory. The config itself may be a read-only Nix store path.
2. It builds the library under a new file name. The old config keeps running.
3. **If the build fails**, the shell shows the error on screen and nothing else changes.
4. **If it succeeds**, the shell loads the library, draws every surface once with it, and only then switches over.

| What | After a reload |
|---|---|
| Windows | Stay open, matched by id. New ones open and removed ones close |
| Service connections and data | Untouched |
| The user's own state | Kept. Fields whose type changed are reset, with a notice |
| Scroll position, focus, running animations | Reset |
| `settings.toml` | Reloads on its own, without compiling |

## Crashes

- The supervisor restarts the shell with the last build that ran successfully.
- After three crashes in 30 seconds it stops loading user code and shows a built-in recovery surface with the error.
- Notification history and other provider data that must survive a crash is written to disk by the shell.
- If the supervisor dies, the shell notices its socket close and exits. systemd restarts the supervisor, which starts a new shell.

## Lock screen

The lock screen is a separate program that uses `ext_session_lock_v1`. It reads `settings.toml` and never loads the bar. A [lock screen of your own](config.md#custom-lock-screen-locklockblood) in `lock/lock.blood` is the only code of yours that it runs. That code has a process of its own, and gets facts to draw, never the password or a way to unlock, and the built-in screen takes over if it crashes, hangs or draws something wrong.

- Battery and players come from D-Bus straight into the lock process, with limits. A helper without any secret decodes pictures, one child each. See [security](specs/security.md).
- Under the protocol, the session stays locked if the lock client dies. Running it via [`bolts-lock.service`](systemd/bolts-lock.service) lets systemd restart it cleanly if needed.
- It runs in its own systemd unit (or detached process), so restarting the supervisor or shell never stops it.
- Only a PAM success for the current lock unlocks it. No action or `bolts ctl` command can.
- Passwords stay in memory that is cleared after use (`explicit_bzero`), and never enter `bolts.State`.
- `bolts lock` refuses to lock if no readable PAM service file is configured.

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
