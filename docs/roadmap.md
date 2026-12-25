# Roadmap

Milestones 1 to 3 are prototype quality. Milestone 4 must be production grade before anyone uses it on a real session.

## Now

| Work | Status |
|---|---|
| Design and documents | Written |
| Experiments 1, 2 and 3 | Passed. Editing `State` takes 1.03 s, just over the target |
| Which kind of config library | [`cdylib`](decisions/0004-processes-and-reload.md) |

## First three experiments

Each answers a question the rest depends on. Each is small. The code stays in `experiments/` for reference, and nothing in Bolts may depend on it.

| # | Question | Passes when | If it fails |
|---|---|---|---|
| 1, **passed** | Can a config library give UI to its host, and be replaced while running? | A one-line edit to a config using `ui` shows on screen within 1 second of saving, with the window still open and state kept | Restart the shell process on each reload |
| 2, **passed** | Can Blood open a layer-shell bar through `libwayland` and let the renderer present to it? | A bar with text shows on niri at scale 1.5 and receives a click | Copy pixels into a shared-memory buffer |
| 3, **passed** | Does the copied renderer build through Blood on NixOS? | `blood build` links it and the test image has text in it | Build it as a separate library in the flake and link that |

Already known, from tests on 2026-12-23:

- Hot reload works with a real `ui` config, and a changed line shows in about 0.4 seconds. Results are in [the experiment](../experiments/hot-reload/README.md#results).
- One prototype passed experiments 2 and 3, on Blood 0.0.19 only. Results, and what it didn't cover, are in [decision 6](decisions/0006-gpu-rendering.md#the-prototype).
- The renderer builds through Blood on NixOS when its C files are in our own package. A plain debug build took under 1 second. The compiler needs help to find two headers, described in the [rendering spec](specs/rendering.md#building-on-nixos).
- The copy fallback works offscreen and presents via double/triple-buffered `wl_shm` pools in `bolts.windows` (`BOLTS_COPY_FALLBACK=1` forces it for testing).

## Milestone 1: Bar

A bar on niri with workspaces, the focused window's title and a clock, from a hot-reloaded config.

- [x] Workspace, tests and two Nix shells: pinned release and pinned `dev` commit
- [x] [`wayland`](../pkg/wayland/README.md) API, generator and `libwayland` backend
- [x] The Blood backend and [`fdio`](../pkg/fdio/README.md), with a fake compositor for tests
- [x] [`niri`](specs/niri.md) library
- [x] [`bolts.gfx`](specs/rendering.md). Frame times with layout aren't measured yet
- [x] `bolts.windows`: bars, panels, popups, overlays, background layer, scale, pointer, keyboard/IME, idle notifications/inhibitor, and `wl_shm` [copy fallback](specs/rendering.md#fallback-copying)
- [x] [Supervisor](specs/reload.md#crashes): building, crashes and configs that hang
- [x] [Library boundary](specs/reload.md#boundary) and switching between libraries
- [x] [`bolts` API](config.md) for bars, text, buttons and workspaces
- [x] `bolts.host` and `bolts.cli`, which join it all into a running shell. [`examples/shell/try.sh`](../examples/shell/try.sh) uses it from outside
- [x] `settings.toml` with theme colors, in `bolts.settings`
- [x] niri, reconnecting and the clock, in `bolts.services`

**Done when:**

- [x] The simple bar in [config.md](config.md) runs, adjusted for whatever syntax we learn is needed.
- [x] Editing it updates the bar without the window closing. A syntax error shows on screen and the old bar stays.
- [x] Making the config crash brings back the last working bar.
- [ ] Unplugging and replugging a monitor works. It does in sway without a screen, but a real one is untested.
- [ ] It runs for a full day beside the existing desktop.
- [x] It uses no CPU between clock ticks when nothing changes.
- [x] The same small `wayland` example opens a window with each backend.

## Milestone 2: D-Bus

- [x] `dbus`, with a private bus for tests
- [x] Battery and media
- [x] Popups, then `sni` and the tray menu
- [x] Notification server and toasts
- [x] Recovery when a service restarts

**Done when:** all four work in the author's bar for a week, and `dbus` has a README and an example that doesn't use Bolts.

## Milestone 3: Controls

- [x] [PipeWire trial](decisions/0009-pipewire.md), then audio
- [x] Network and Bluetooth, including password and pairing prompts
- [x] Brightness and on-screen display
- [x] Keyboard input, text fields and a launcher
- [x] Optional clipboard history

**Done when:** the `screws` top line is rebuilt in clearly fewer than 330 lines, tray menu included ([`examples/shell/shell.blood`](../examples/shell/shell.blood) is 225 lines). This decides whether the config design succeeded.

## Milestone 4: Security

- [x] Lock screen (`bolts.lock`, `pam`, `bolts lock`, `bolts ctl lock`)
- [x] Polkit agent (`bolts.services.Polkit`, `polkit-agent-helper-1` runner)
- [x] Idle, sleep and lid handling (`bolts.services.Session`, `ext_idle_notifier_v1`, `logind` sleep delay inhibitor)

**Done when:**

- [x] Virtual machine tests ([`tests/vm-lock.nix`](../tests/vm-lock.nix)) cover a wrong password, a right password, a crash while locked, a monitor added while locked, `bolts ctl lock`, `loginctl lock-session`, `--ready-fd` readiness, and the `logind` sleep delay inhibitor.
- [x] Killing any Bolts process while locked never shows the desktop.
- [x] A review has looked at only this milestone's code (and all 14 findings were fixed).
- [ ] It has been used in a nested session before a real one.

## Not planned

X11, other architectures, other compositors, portal backends and a graphical settings app. Other compositors are possible later through the standard protocols in [packages.md](packages.md).

## Testing

| When | What |
|---|---|
| Every change | Protocol tests on recorded bytes. UI tests that compare rendered images. No GPU or display needed for protocol tests |
| Before merging | The real shell in a niri without a screen, with a private D-Bus |
| Milestone 4 | Lock and Polkit in a NixOS virtual machine |

`nix flake check` checks, tests and lints everything with both compilers. A failure only on `dev` is a possible Blood regression and gets a draft in [upstream](upstream/README.md).

Tests never open windows on the live desktop or move its pointer. They run niri inside `cage` with `WLR_BACKENDS=headless`, in a private `XDG_RUNTIME_DIR`, so the live session can't be reached by accident. [`try.sh`](../experiments/layer-shell-bar/try.sh) shows how. It still draws on the real GPU.

Measure times only on an otherwise idle machine.

This isolates windows and input only. Audio, network, Bluetooth and brightness are still the real ones, so tests must not change them.
