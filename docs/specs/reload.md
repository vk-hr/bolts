# Reload

## Building

1. Watch the config directory. Follow symlinks, since Home Manager installs links into the Nix store.
2. Wait until nothing has changed for 50 ms.
3. Copy the sources to `$XDG_CACHE_HOME/bolts/build/`. The original may be read-only, and Blood writes a store and a lock file beside the sources.
4. Write `glue.blood` there. It has the exported functions and connects them to the user's `shell`, `State`, `Msg` and `update`, whichever exist.
5. Run `blood build` with `--dev --emit dylib --state-type`, writing `shell-<n>.so` with a new number each time. Loading the same path twice would return the old library.
6. If the sources change during a build, stop it and start again.

Keep the last library that ran successfully. Delete other old ones when the shell starts.

## Boundary

The library exports these C functions:

| Function | Does |
|---|---|
| `bolts_abi` | Returns a hash of the boundary's version, the compiler and the `bolts` package |
| `bolts_open` | Creates the config's state from saved bytes, or from defaults |
| `bolts_state` | Receives the parts of `bolts.State` that changed |
| `bolts_input` | Receives input for one surface and returns actions |
| `bolts_draw` | Returns the list of surfaces, or the frame for one surface |
| `bolts_save` | Returns the config's state as bytes |
| `bolts_close` | Frees everything the library holds |

Rules:

- Arguments and results are encoded bytes. The library never keeps a pointer from the host, and the host copies a result before its next call.
- The host checks `bolts_abi` before calling anything else. If it differs, the library is not used, and the message says to rebuild.
- All calls happen on the main thread.
- The library starts no threads and does no I/O. It asks for work by returning actions.

Layout and widget state live in the library, because the user's message type exists only there.

## Switching

1. Load the new library and check `bolts_abi`.
2. Save the old state if the state type's hash is the same in both. Blood writes the hash to `shell-<n>.so.state-abi.json`.
3. Open the new library with that state, then send it the full `bolts.State`.
4. Draw every surface with it, without showing the result.
5. Switch all surfaces to it. Open new ones, close removed ones, and match the rest by id.
6. Close the old library.

If any step before 5 returns an error, keep the old library and show the message.

**Do not unload old libraries at first.** They register exit and fork handlers, which could be called after the code is gone. Measure how much each reload keeps in memory, and restart the shell when it passes 100 MB.

## State

- `State` is saved as JSON through `std.Json`.
- If its type changed, start from defaults and show "State was reset because its type changed".
- Saved state isn't written to disk. After a crash it starts from defaults, because it may be what caused the crash.

## Crashes

A trap in the library ends the shell process, including during step 4.

| Situation | Supervisor does |
|---|---|
| Crash before the new library drew a frame | Marks that build bad and starts the last good one |
| Crash later | Starts the same build again |
| Three crashes in 30 seconds | Starts without user code and shows the recovery surface |
| Config changes after that | Builds and tries again |

Both the log and the screen show Blood's trap message, with its file and line.

A build is good once it has drawn every surface and run for 5 seconds.

## Supervisor and shell

They talk over a socket pair with one JSON message per line.

| From supervisor | From shell |
|---|---|
| `load` with a library path | `loaded` or `failed` with a message |
| `build_failed` with the compiler's output | `ready` after the first frame |
| `settings_changed` | |

## Experiment 1

Before building all of this, test the risky part with a config that uses `ui`:

- [ ] One library returns a frame as bytes and the host draws it
- [ ] A second build replaces it and the window stays open
- [ ] State survives, and resets when its type changes
- [ ] Time from saving to showing, for the first build and for a one-line edit
- [ ] Memory kept after 50 reloads

It passes if the one-line edit takes under 1 second.
