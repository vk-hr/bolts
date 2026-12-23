# Hot reload

Experiment 1 asks: can a config library give UI to its host, and be replaced while running? **Yes.** Reload time hasn't been measured yet.

It is throwaway code, kept as a reference. Nothing in Bolts may depend on it.

## Run it

You need Nix, niri and a GPU. Nothing appears on your desktop.

```sh
nix-shell --run ./try.sh       # `dylib`: edit, reload, change the state type, break it, crash it
nix-shell --run ./contain.sh   # `cdylib`: the same, and carrying on after a crash
```

The first run copies `ui` from the Blood source that the flake pins. Screenshots and logs go in `out/`.

## Results

Tested on 2026-12-23 with Blood 0.0.19. This table holds for both kinds of library.

| Check | Result |
|---|---|
| A config using `ui` draws in a window owned by another program | Works |
| Editing the config replaces it, and the window stays open | Works |
| The user's state survives | Works |
| A config that doesn't compile | The old one keeps running |
| Fifty reloads of the same library | Works. Each keeps 1.5 MB (`dylib`) or 1.7 MB (`cdylib`) |
| Time from saving to showing | Not measured |

Not tested: the `dev` compiler, text fields, images, animation and several windows.

## Two kinds of library

We [chose `cdylib`](../../docs/decisions/0004-processes-and-reload.md).

| | `dylib` | `cdylib` |
|---|---|---|
| Runtime | Shared with the host | Its own |
| State across reloads | `std.hot` keeps the value | Written as JSON when a new build arrives, and read by it |
| What the user adds | Nothing | `@derive(std.Json)` on `State` and the types in it |
| A new field in `State` | Everything starts fresh | It gets its default, the rest is kept |
| A field with another type | Everything starts fresh | Only that top-level field starts fresh |
| A crash | Ends the host with exit code 101 | The host reports it with file and line |
| After the crash is fixed | Starts fresh in a new window | Same window, with the state from before the crash |
| The kept state itself causes the crash | Ends the host too | The host tries once more without it |

### What the state can hold

| Value | `std.hot` | `std.Json` | `bind.Pack` |
|---|---|---|---|
| Numbers, text, `Option`, `Vec`, structs, enums, `Map` with text keys | Yes | Yes | Yes |
| Tuples, `Set`, `Map` with other keys | Yes | Doesn't compile | Yes |
| Fixed-size arrays, `Bytes` | Yes | Doesn't compile | Doesn't compile |
| NaN | Yes | Can't be read back, so that field starts fresh | Yes |
| `.Some(.None)` | Yes | Comes back as `.None` | Yes |
| Closures | Doesn't compile | Doesn't compile | Doesn't compile |

`bind.Pack` is Blood's binary format. It holds more, but has no field names, so it can't cope with a changed type. When a type doesn't work, the compiler names the field.

### What saving costs

Thousands of CPU instructions to save and load the state once, in a `--dev` build:

| State | Copy | `std.Json` | `bind.Pack` |
|---|---|---|---|
| Five small fields | 0.2 | 12 | 2.3 |
| The same with 100 notifications, 17 kB as JSON | 15 | 1,960 | 320 |
| With 10,000 notifications, 1.7 MB as JSON | 1,430 | 203,000 | 43,900 |

So the library only copies its state after a click, and writes JSON once per reload. A release build needs between a quarter and a half of these. Instructions aren't time, which hasn't been measured.

The last two tables came from small tests that aren't in the repository.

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
| `carry/` | The two ways to carry state. The scripts copy one next to the config |
| `host/main.blood` | Loading, switching and noticing a crash |
| `session.sh` | Running all of it without a screen |

`host/wl.blood` is the file from [layer-shell-bar](../layer-shell-bar/README.md), with the same shortcuts.
