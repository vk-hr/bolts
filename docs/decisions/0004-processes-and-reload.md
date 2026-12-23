# 4. Separate processes, config as a library

**Decided 2026-12-23. Tested in [experiment 1](../../experiments/hot-reload/README.md).**

The supervisor builds and restarts. The shell loads the config as a shared library, built with `--emit cdylib`. The lock screen is its own program and loads no user code.

**Evidence:** a config using `ui` was replaced over 50 times in one window that never closed. It also survived a crash in the config and continued with the state from before it.

## Why `cdylib` and not `dylib`

| | `dylib` | `cdylib` |
|---|---|---|
| A crash in the config | Ends the shell, and all windows reopen | The shell keeps its windows and shows the error |
| State after a crash | Lost | Kept from before the crash |
| A new field in `State`, or one with another type | All state is lost | The field gets its default, the rest is kept |
| Showing an edited line | About 1.06 s | About 0.4 s, or 1.03 s if it changes `State` |
| State across reloads | Kept by `std.hot`. The user adds nothing | Written out and read back. The user adds a `derive` to `State` and the types in it |

People will crash their configs often while editing, and add fields to `State` just as often. Quickshell also keeps its windows and [copies state by name](https://github.com/quickshell-mirror/quickshell/blob/9b0f339b19057f4731bf3b48293307d7ef241671/src/core/persistentprops.cpp#L6-L26), so `dylib` would be a step back from it.

It isn't full protection. An endless loop, or a fault in C code, still stops the shell, and a crash leaks some memory. So the supervisor stays.

## Why JSON for the state

It is one of two formats that Blood can derive, and the only one of them that stores field names. Without names, a new field would make the old state unreadable. `bind.Pack` costs about a fifth as much, but has no names.

The cost hardly matters, because it is paid once per reload. The rest of the time the library only [keeps a copy](../specs/reload.md#state). JSON never leaves memory, so we can change the format later.

## Considered

Restarting the shell on every reload. Simpler and fully isolated, but windows close and the desktop jumps on every save.

**Cost:** a stable boundary between host and library, described in the [reload spec](../specs/reload.md). `State` can't hold tuples, fixed arrays, sets, or maps with keys that aren't text. The build needs a linker flag that Blood refuses in a manifest, so we wrap the C compiler.
