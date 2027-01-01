# Reload

## Building

1. Watch the config directory. Follow symlinks, since Home Manager installs links into the Nix store.
2. Wait until nothing has changed for 50 ms.
3. Copy the sources to `$XDG_CACHE_HOME/bolts/build/`. The original may be read-only, and Blood writes a store and a lock file beside the sources.
4. Add the sources of `bolts`, because Blood builds nothing from outside the folder. Write `glue.blood`, which has the exported functions and connects them to the user's `shell`, `State`, `Msg` and `update`. `bolts.glue` decides what goes where.
   The shell process never reads any of this. The supervisor reads Bolts' own sources once, when it starts.
5. Run `blood build` with `--dev --emit cdylib`, writing `shell-<n>.so` with a new number each time. Loading the same path twice would return the old library.
6. If the sources change during a build, stop it and start again.

Keep the last library that ran successfully, and its number on disk, so that the next start shows it while the first build runs. Delete the older ones.

## Boundary

The library exports one C function, `bolts_config`, which returns the addresses of the others. A build only contains what its entry function refers to, so this also keeps them from being dropped.

| Function | Does |
|---|---|
| `abi` | Returns a hash of the boundary's version and of the types that cross |
| `open` | Gets the host's functions. Creates the config's state from the old state, or from defaults. Also gets the ids of the popups that were open, as a JSON list, which is empty after a crash |
| `state` | Receives a new `bolts.State` |
| `input` | Receives input for one surface, or its new size |
| `draw` | Lays out one surface and hands its frame to the host |
| `save` | Returns the last good copy of the user's state as JSON |
| `close` | Frees everything the library holds |

`open`, `state` and `input` answer with the surfaces the config wants, whether each needs drawing, and the actions to do. They also name the tray menus that are open, so that the host can tell a program when its menu closes, even if the config with it is gone. `input` can also say that the compositor closed a popup.

`open` gets the addresses of these functions of the host:

| Function | Does |
|---|---|
| `bolts_host_reply` | Receives an answer or the saved state, as JSON |
| `bolts_host_frame` | Receives a frame as flat arrays: shapes, text, strokes, icons, images and clips |
| `blood_ui_measure_text`, `blood_ui_font_metrics` | Size text |

`ui` calls the last two by name. The library defines functions with those names, which call the host's. It also defines `blood_ui_field_offsets`, which returns 0 so that `ui` finds caret positions from the widths. So it links and loads like any other library.

**Never build the shell with `blood build --export-rt`.** The library would then call the host's functions of the same names instead of its own.

Rules:

- Frames are arrays of C-layout structs. Everything else is encoded bytes.
- Neither side keeps a pointer after the call returns.
- The host checks `abi` before calling anything else. If it differs, the library is not used, and the message says to rebuild.
- All calls happen on the main thread.
- The library starts no threads and does no I/O. It asks for work by returning actions.

Layout and widget state live in the library, because the user's message type exists only there.

## Switching

1. Load the new library and check `abi`.
2. Ask the old library for its state as JSON. This works after a crash too.
3. Open the new library with that state, then send it the full `bolts.State`.
4. Draw every surface with it, without showing the result.
5. Switch all surfaces to it. Open new ones, close removed ones, and match the rest by id.
6. Close the old library.

If any step before 5 returns an error, keep the old library and show the message.

**Do not unload old libraries.** They register exit and fork handlers, which could be called after the code is gone. Each reload of a small config kept about 1.7 MB. Restarting the shell when old libraries pass 100 MB, about 60 reloads, isn't done yet.

## State

- `State` and the types in it must derive `std.Json`. If one doesn't, the build fails and the compiler names the field.
- After every update that succeeds and can be shown, the library copies the state. That copy is only turned into JSON when a new library arrives.
- A new field gets its default. A removed field is dropped.
- If the first frame of a new library crashes, the shell tries once more from defaults, and then refuses the build.
- If the old state doesn't fit the new type, try each top-level field on its own and keep the ones that load. A nested struct is kept or reset as a whole. Show which fields were reset.
- Saved state isn't written to disk. When the whole shell restarts after a crash, it starts from defaults, because the state may be what caused the crash.

## Crashes

Most crashes only stop the config. The shell keeps its windows, shows the message, and starts the same library again with the user's state from before the crash. If it crashes again at once, or for the third time in 30 seconds, its bars stay as they were last drawn and don't react. The shell then tries it again when something on the desktop changes, at most once a second, because what it crashed on may be gone. While only the clock changes, it waits twice as long after each try, up to 64 seconds. The table is for crashes that end the shell.

| Situation | Supervisor does |
|---|---|
| Crash before the new library drew a frame | Marks that build bad and starts the last good one |
| Crash later | Starts the same build again |
| No answer 10 seconds after `Load` | Ends the shell and marks the build bad. If another build was shown, that one may be what hangs, so the new one is first tried in a shell of its own |
| Three crashes in 30 seconds | Starts without user code and shows the recovery surface |
| Three crashes in 30 seconds, the last one without user code | Gives up with an error, and systemd starts it again |
| Config changes after that | Builds and tries again |

Both the log and the screen show Blood's trap message, with its file and line. For a stack overflow, Blood only gives addresses.

The cache folder belongs to one config at a time. The last good build is only used again for the config folder that it came from.

A build is good once it has drawn every surface and run for 5 seconds.

## Supervisor and shell

They talk over a socket pair with one JSON message per line, in the package `bolts.control`. The shell's end is its standard input. When it closes, the supervisor is gone and the shell exits.

| From supervisor | Meaning |
|---|---|
| `Load` with a build's number and library | Switch to it. The next one is only sent after the answer |
| `BuildFailed` with the compiler's output | Show it |
| `Crashed` with a reason | The shell before this one ended. Show why |
| `SettingsChanged` | A file beside the code changed, such as `settings.toml` |

| From shell | Meaning |
|---|---|
| `Loaded` with the number | The library is open and has its state |
| `Failed` with the number and a message | It can't be used, and the old one stays |
| `Ready` with the number | It made a frame for every surface |

The shell shows problems in a bar of their own on every monitor, below the config's bars and over other windows. It is drawn without any config, so without a library it is all there is. That is the recovery surface. It shows the first lines of what the compiler said, or the last ones of a crash. It goes with the next build that works, when the settings are right again, or when clicked.

The kernel ends the shell when the supervisor dies (`PR_SET_PDEATHSIG`), because a config that hangs can't notice the closed socket.

Programs that a config starts get a session of their own and none of the shell's descriptors, so they survive reloads and crashes. A systemd service for `bolts run` has to use `KillMode=process`, or stopping it ends them too.

If a config hangs while nothing new is being loaded, nobody notices until the next change. Then the 10 seconds apply.

## Experiment 1

Done in [`experiments/hot-reload`](../../experiments/hot-reload/README.md):

- [x] A library hands a frame to the host, which draws it
- [x] A second build replaces it and the window stays open
- [x] State survives, and fields whose type changed are reset
- [x] Memory kept after 50 reloads
- [x] A one-line edit shows within 1 second: 0.4 s
- [ ] The same for an edit that changes `State`: 1.03 s, because the compiler starts over

The first build took 1.6 s. See [all times](../../experiments/hot-reload/README.md#reload-time).

## Measured

On 2026-12-23 with [`examples/shell/try.sh`](../../examples/shell/try.sh), in a niri without a screen, on an Intel Arc B390. The machine was nearly idle, with a load of 0.5 to 1.6.

| | |
|---|---|
| From saving a one-line edit to the screen, 9 times | Median 0.70 s, at most 0.75 s |
| CPU time in 60 s with a clock that shows minutes | Shell 20 ms, supervisor under 10 ms |
| Requests to the compositor between two minutes | None |
| Resident memory | Shell 103 MB, 61 MB of it not shared. Supervisor 13 MB |
| GPU memory with one bar | 41 MB |
| Resident memory of the shell after 10 builds | 125 MB, in a build without optimisation |
