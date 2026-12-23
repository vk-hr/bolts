# 4. Separate processes, config as a library

**Decided 2026-12-23. [Experiment 1](../../experiments/hot-reload/README.md) showed that it works. One question is open.**

The supervisor builds and restarts. The shell loads the config as a shared library. The lock screen is its own program and loads no user code.

**Evidence:** a config using `ui` was replaced 53 times in one window that never closed. Its state was kept, and reset when its type changed.

## Open: which kind of library

Blood can build two kinds, and they treat a crash differently.

| | `dylib` | `cdylib` |
|---|---|---|
| A crash in the config | Ends the shell. The supervisor restarts it and all windows reopen | The shell survives, keeps its windows and shows the error |
| State across reloads | Kept by `std.hot`, with no work from us | We turn it into bytes, so `State` must derive `std.Json` |

**Recommendation: `cdylib`.** People will crash their configs often while editing. Keeping the desktop in place matters more than saving some code. Carrying state between two of them is untested.

It isn't full protection. An endless loop, or a fault in C code, still stops the shell, and a crash leaks some memory. So the supervisor stays either way.

## Considered

Restarting the shell on every reload. Simpler and fully isolated, but windows close and the desktop jumps on every save.

**Cost:** a stable boundary between host and library, described in the [reload spec](../specs/reload.md).
