# Decisions

One file per major choice. Add a new file to change a decision, and link the old one to it.

| # | Decision | Status |
|---|---|---|
| [1](0001-blood-first.md) | Write it in Blood unless there is a recorded reason not to | Accepted |
| [2](0002-ui-foundation.md) | Build on the Blood part of `ui`, hidden behind our own API | Accepted |
| [3](0003-config-in-blood.md) | Configs are Blood, settings are TOML | Accepted |
| [4](0004-processes-and-reload.md) | Supervisor, shell and lock screen are separate processes | Accepted, experiment passed |
| [5](0005-protocols-without-io.md) | Protocol libraries do no I/O | Accepted, with one exception |
| [6](0006-gpu-rendering.md) | Draw on the GPU from the start | Accepted, prototype passed |
| [7](0007-text-and-keyboard-libraries.md) | C for text and keyboard | Accepted |
| [8](0008-pam.md) | C for PAM | Accepted |
| [9](0009-pipewire.md) | Try PipeWire in Blood first | Accepted, trial pending |
| [10](0010-blood-versions.md) | Pin the release and also test `dev` | Accepted |
| [11](0011-repository.md) | One repository, MIT | Accepted |
| [12](0012-pipewire-meter.md) | C shim for PipeWire audio peak metering | Accepted |

## C we allow

| C code | Used by | Decision |
|---|---|---|
| `wgpu-native`, and the GPU driver under it | `bolts.gfx` | [6](0006-gpu-rendering.md) |
| `libwayland-client` | `wayland.libwayland`, used by `bolts.host` and `bolts.lock` | [6](0006-gpu-rendering.md) |
| Upstream's `wgpu_linux.c` and `text_linux.c` | `bolts.gfx` | [6](0006-gpu-rendering.md) |
| HarfBuzz, FreeType, Fontconfig, FriBidi | `bolts.gfx` | [7](0007-text-and-keyboard-libraries.md) |
| `libxkbcommon` | `xkb` | [7](0007-text-and-keyboard-libraries.md) |
| `libpam` | `pam` | [8](0008-pam.md) |
| `libpipewire-0.3` | `pwmeter` | [12](0012-pipewire-meter.md) |

Calling libc functions from Blood, with no C source of our own, needs no entry.
