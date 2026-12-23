# Hot reload

Experiment 1 asks: can a config library give UI to its host, and be replaced while running? **Yes.** Reload time hasn't been measured yet.

It is throwaway code, kept as a reference. Nothing in Bolts may depend on it.

## Run it

You need Nix, niri and a GPU. Nothing appears on your desktop.

```sh
nix-shell --run ./try.sh       # edit, reload, change the state type, break it, crash it
nix-shell --run ./contain.sh   # the same crash with the other kind of library
```

The first run copies `ui` from the Blood source that the flake pins. Screenshots and logs go in `out/`.

## Results

Tested on 2026-12-23 with Blood 0.0.19.

| Check | Result |
|---|---|
| A config using `ui` draws in a window owned by another program | Works |
| Editing the config replaces it, and the window stays open | Works |
| The user's state survives | Works |
| Changing the layout of the state type starts it fresh | Works |
| A config that doesn't compile | The old one keeps running |
| Fifty reloads of the same library | Works. Memory grew by about 74 MB, so 1.5 MB each |
| A crash in the config, `--emit dylib` | Ends the host with exit code 101 |
| A crash in the config, `--emit cdylib` | The host survives, gets the message with file and line, and loads the fixed config into the same window |
| Time from saving to showing | Not measured |

Not tested: the `dev` compiler, text fields, images, animation, several windows, and carrying state between two `cdylib` builds.

## Two kinds of library

| | `dylib` | `cdylib` |
|---|---|---|
| Runtime | Shared with the host | Its own |
| State across reloads | `std.hot` keeps the value and refuses it if its type changed | Must cross as bytes |
| A crash | Ends the host | Becomes an error the host can read |

## What we learned

- **`std.hot` already does what we planned to write.** It holds a value that outlives the library that made it.
- **`ui` works unmodified** with our own backend and `encode_gpu`. Only its manifest changes, to drop the C sources.
- **The library must call the host to measure text.** `ui` does this by name, through `blood_ui_measure_text` and `blood_ui_font_metrics`. The host exports them.
- **An exported function can't call through a function pointer.** So the library finds the host's functions by name.
- **A build contains only what its entry refers to.** Other exported functions vanish without a warning. Here one entry function hands out the rest.
- **A `cdylib` has to link completely.** `shell.nix` works around this with a linker flag, because Blood doesn't allow that flag in a manifest.

## What to read

| File | Shows |
|---|---|
| `config/shell.blood` | What a user would write |
| `config/glue.blood` | What Bolts would generate |
| `host/main.blood` | Loading, switching and noticing a crash |
| `session.sh` | Running all of it without a screen |

`host/wl.blood` is the file from [layer-shell-bar](../layer-shell-bar/README.md), with the same shortcuts.
