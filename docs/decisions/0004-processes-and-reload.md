# 4. Separate processes, config as a library

**Decided 2026-12-23. Depends on [experiment 1](../roadmap.md#first-three-experiments).**

The supervisor builds and restarts. The shell loads the config as a shared library. The lock screen is its own program and loads no user code.

**Evidence:** two library versions ran in one process, one after the other. An out-of-bounds index in the library ended the process with exit code 101, so a config crash can't be caught in place.

**Considered:** restarting the shell on every reload. Simpler and fully isolated, but windows close and the desktop jumps on every save. It remains the fallback.

**Cost:** a stable boundary between host and library, described in the [reload spec](../specs/reload.md).
