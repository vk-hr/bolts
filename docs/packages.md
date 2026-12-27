# Packages

One repository, one Blood workspace. Folders are `pkg/<name>`, with small example programs in `examples/`. Prototypes live in `experiments/`, outside the workspace.

**The rule:** a library never depends on `bolts` or any `bolts.*` package. Others can then use it through a Git dependency with a `path`.

## Libraries we publish

| Package | Does | Depends on | Milestone |
|---|---|---|---|
| [`fdio`](../pkg/fdio/README.md) | Sends and receives file descriptors over Unix sockets. Creates shared memory. Calls libc directly, with no C source. Used by the Blood backend's examples and the copy fallback | `std` | 1 |
| [`wayland`](../pkg/wayland/README.md) | The Wayland client API, with its default backend in Blood | `std` | 1 |
| `wayland.fake` | The compositor's side of a connection, for testing clients. No I/O | `wayland`, `wayland.protocols` | 1 |
| `wayland.conformance` | Tests that both backends behave the same, with traffic recorded from niri | all of `wayland`, `fdio` | 1 |
| `wayland.libwayland` | The optional second backend for the same API. Lets a GPU driver draw to the window | `wayland`, `wayland.protocols`, C: `libwayland-client` | 1 |
| `wayland.scan` | Turns protocol XML into Blood code. `wayland.scan.cli` is its command | `xml` | 1 |
| `wayland.protocols` | Generated code for the protocols we use | `wayland` | 1 |
| [`niri`](../pkg/niri/README.md) | Typed niri requests, events and state | `std.json` | 1 |
| [`dbus`](../pkg/dbus/README.md) | D-Bus messages, authentication, calls, signals, properties and exported objects | `std` | 2 |
| [`sni`](../pkg/sni/README.md) | Tray items and their menus, as a client and as a watcher | `dbus` | 2 |
| [`xkb`](../pkg/xkb/README.md) | Keymaps and key input, over xkbcommon | C: `libxkbcommon` | 3 |
| [`xdg`](../pkg/xdg/README.md) | Icon themes, desktop entries and fuzzy app search | `std` | 2 (icons), 3 (apps) |
| [`pipewire`](../pkg/pipewire/README.md) | Devices, volume, mute and streams in pure Blood. No audio processing | `std` | 3 |
| [`pam`](../pkg/pam/README.md) | Password checks on a separate thread | C: `libpam` | 4 |
| [`sway`](../pkg/sway/README.md) | Sway/i3 IPC framing, workspaces, tree and events (`caps: []`) | `std.json` | 5 |
| [`hyprland`](../pkg/hyprland/README.md) | Hyprland IPC commands, events, workspaces and monitors (`caps: []`) | `std.json` | 5 |
| [`greetd`](../pkg/greetd/README.md) | `greetd` length-prefixed JSON login greeter protocol (`caps: []`) | `std.json` | 5 |

## Bolts itself

| Package | Does | Depends on |
|---|---|---|
| `bolts` | What configs use: `State`, `Action`, `Shell`, widgets and theme values. No I/O | `ui` |
| `bolts.glue` | Works out which files make a library of a user's config, and writes the connecting code. No I/O | None |
| `bolts.library` | Loads such a library, calls it, survives its crashes and replaces it with the next | `bolts`, `bolts.gfx`, `ui` |
| `bolts.gfx` | Draws a frame to a window, or returns its pixels | `ui`, C: see [decision 6](decisions/0006-gpu-rendering.md) |
| `bolts.pictures` | Decodes icons, covers and pixels from other programs to one format and size. No I/O | `image`, `svg`, `xml` |
| `bolts.services` | Turns protocol messages into `State`, and `Action` into requests | `bolts.pictures`, `dbus`, `niri`, `pipewire`, `sni` |
| `bolts.host` | The shell process: event loop, windows, both buses, loading pictures, the config library, and the bar that shows problems | all of the above, `bolts.windows`, `bolts.control`, `xdg` |
| `bolts.settings` | Reads `settings.toml` | `toml` |
| `bolts.windows` | Layer-shell windows, their input and when to draw them | `bolts.gfx`, `wayland.libwayland` |
| `bolts.supervisor` | Watches and builds the config, and keeps the shell running | `bolts.control` |
| `bolts.control` | The messages between the supervisor and the shell. No I/O | None |
| `bolts.cli` | The `bolts` program: `run`, `check`, `init`, `ctl` and `lock`. `run` is the supervisor, and starts the same program again as the shell; `lock` runs `bolts.lock` directly | `bolts.glue`, `bolts.host`, `bolts.lock`, `bolts.supervisor` |
| `bolts.lock` | The lock screen, with the user's own if there is one, battery, players and pictures. Does not depend on `bolts.host` or `bolts.services` | `bolts.gfx`, `bolts.pictures`, `bolts.settings`, `dbus`, `wayland.libwayland`, `xkb`, `pam` |

## Pinned copy of `ui`

[`vendor/`](../vendor/README.md) has a copy of `pkg/ui` and the packages it needs (`abi`, `color`, `gpu`, `motion`), at a recorded upstream commit. Its C renderer is a package of its own, `ui_renderer`, so only what draws has to link it.

- It is copied because `ui` cannot be built as an external package on NixOS. See [#1775](https://github.com/anomalyco/blood/issues/1775).
- What it needs is copied too, because configs are built without the network. So is `svg`: it needs `color`, and Blood doesn't let a locked package use one from the workspace.
- Our changes are kept as patch files in `vendor/patches/`, one per change, so an update is copy, reapply, test.
- Only `bolts`, `bolts.gfx`, `bolts.host`, `bolts.library`, `bolts.windows` and `bolts.lock` may import it. No `ui` type appears in the public config API.
- Upstream's license and third-party notices are copied with it.

## Used from upstream as they are

| Need | Package |
|---|---|
| Settings file | `toml` |
| Protocol XML | `xml` |
| Images | `image` |
| Launcher search | `fuzzy` |
| JSON, polling, Unix sockets, tasks | `std` |

Not `watch`: it contains another package, and Blood 0.0.19 and `dev` at `bfc2f66` compute different lock hashes for those, so one `package.lock` can't serve both. The supervisor uses `inotify` directly.

None of these list C sources in their manifests at upstream commit `464a2ad`. Check that again before adding another, since external packages with C sources don't build on NixOS.

## Protocols we need

Every protocol below was advertised by niri 26.04 on 2026-12-23.

| Protocol | For | Milestone |
|---|---|---|
| `wl_compositor`, `wl_output`, `wl_seat` | Windows, monitors, pointer | 1 |
| `wl_shm` | Buffers for the Blood backend and the copy fallback | 1 |
| `zwlr_layer_shell_v1` | Bars and panels | 1 |
| `wp_fractional_scale_v1`, `wp_viewporter` | Sharp output at scales such as 1.5 | 1 |
| `xdg_output_unstable_v1` | The logical size of a monitor at such scales. `wl_output` only has whole-number scales | 1 |
| `wp_cursor_shape_v1` | Pointer shape | 1 |
| `xdg_wm_base` | Popups. Generated into `wayland.protocols` | 2 |
| `xdg_activation_v1` | Raising an app from a notification | 2 |
| `zwp_text_input_v3` | Input methods in text fields | 3 |
| `ext_data_control_v1` | Clipboard history | 3 |
| `ext_session_lock_v1`, `ext_idle_notifier_v1`, `zwp_idle_inhibit_manager_v1` | Lock and idle | 4 |
| `ext_workspace_v1`, `ext_foreign_toplevel_list_v1` | Generic compositor workspaces and windows | 5 |
| `wp_alpha_modifier_v1`, `zwp_keyboard_shortcuts_inhibit_manager_v1`, `ext_image_copy_capture_v1` | Opacity, shortcut inhibit, and live surface/output previews | 7 |
| `zwp_linux_dmabuf_v1` | GPU buffers. The GPU driver speaks this itself, so we don't generate code for it | None |

Workspaces and windows come from niri's own IPC. `ext_workspace_v1` and `ext_foreign_toplevel_list_v1` are the route to other compositors.

## System services

| Service | Through | Milestone |
|---|---|---|
| Battery | UPower, D-Bus | 2 |
| Media | MPRIS, D-Bus | 2 |
| Notifications (opt-in server) | `org.freedesktop.Notifications`, D-Bus | 2 |
| Tray (opt-in watcher) | StatusNotifierItem, D-Bus | 2 |
| Audio | PipeWire | 3 |
| Network | NetworkManager, D-Bus | 3 |
| Bluetooth | BlueZ, D-Bus | 3 |
| Brightness | sysfs and logind | 3 |
| Session, sleep, lid | logind, D-Bus | 4 |
| Authorization prompts (opt-in agent) | Polkit, D-Bus | 4 |

## Gaps

| Gap | Effect | Plan |
|---|---|---|
| No Wayland client in Blood ([#797](https://github.com/anomalyco/blood/issues/797)) | Nothing can open a window without C | We write `wayland`. Our own windows use its `libwayland` backend |
| No D-Bus client ([#170](https://github.com/anomalyco/blood/issues/170)) | No tray, media, battery or network | We write `dbus` |
| `std` can't pass file descriptors ([#796](https://github.com/anomalyco/blood/issues/796)) | No shared-memory buffers in pure Blood | `fdio` calls libc. Remove it when `std` can |
| External packages with C sources fail on Nix | `ui` and similar can't be ordinary dependencies | Pinned copy. Reported as [#1775](https://github.com/anomalyco/blood/issues/1775) |
| Closures can't be stored in variables or fields | No signals or stored callbacks in configs | State, draw and messages. See [config](config.md) |
| `wgpu-native` reserves about 200 MB of GPU memory by default ([#812](https://github.com/anomalyco/blood/issues/812)) | Too much for a bar | Our flake builds it with smaller blocks: about 40 MB |
| Upstream takes no outside pull requests | We can't land fixes ourselves | Issues with reproductions and patches |
