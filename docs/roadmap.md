# Roadmap

Milestones 1 to 3, 5 to 7, and 9 to 11 are prototype quality (with security-sensitive paths hardened). Milestones 4, 8, and 12 (Security / Lock Screen) must be production grade before anyone uses them on a real session.

## Now

| Work | Status |
|---|---|
| Toolchain & packaging | Blood `0.0.30` (via [`blood-nix`](https://github.com/grisetio/blood-nix) `v0.11.0`), NixOS & Home Manager modules (`nixosModules.default`, `homeManagerModules.default`) |
| Milestones 1–3 (Bar, D-Bus, Controls) | Implemented and verified (prototype quality). [`examples/shell/shell.blood`](../examples/shell/shell.blood) is 238 lines (target: < 330) |
| Milestone 4 (Security) | Implemented, independently security-audited (all 14 findings fixed), and verified in KVM NixOS VM (`nix build .#vm-lock-test`) — **production grade** |
| Polish & remaining features | Completed: `wl_shm` copy fallback, `v.background` layer, `zwp_idle_inhibit_manager_v1` (`bolts ctl inhibit`), systemd session-ID fallback, architecture Mermaid diagrams |
| Milestones 5–7 (Compositors, User I/O, Wayland Extras & Rich UI) | Implemented and verified (prototype quality): generic `ext_workspace_v1`/`ext_foreign_toplevel_list_v1`, Sway/i3 & Hyprland & `greetd` IPC, `PowerProfiles`, per-device UPower, `logind` power actions, PipeWire links, D-Bus `SCM_RIGHTS` FD passing, `bolts.io` (`Cmds` + `on_io` + `bolts ctl emit`), `v.window`, `wl_region` pass-through, `wp_alpha_modifier_v1`, shortcut inhibit, `ext_image_copy_capture_v1`, `Panel.scroll`/`styled`/`preview` |
| Milestone 8 (Custom Lock Screen UI) | Implemented, independently security-audited (all findings fixed), and verified in KVM NixOS VM (`nix build .#vm-lock-test` Session 3: custom UI, crash fallback, 500 ms watchdog fallback) — **production grade** |
| Milestones 9–11 (Wiring, service depth, rich UI, named shells, greeter) | Implemented and verified (prototype quality). The rich widgets are tested on Sway only, and the `org_kde_kwin_blur_manager` fallback only in unit tests |
| Milestone 12 (Rich Custom Lock Screen UI) | Implemented, reviewed for security twice (all findings fixed), and verified in KVM NixOS VMs (`nix build .#vm-lock-test`) — **production grade**. Not tested: a real suspend, a monitor that is off, and a 4K monitor on a real GPU |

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

**Done when:** the `screws` top line is rebuilt in clearly fewer than 330 lines, tray menu included ([`examples/shell/shell.blood`](../examples/shell/shell.blood) is 238 lines, including Polkit prompt and lock button). This decides whether the config design succeeded.

## Milestone 4: Security

- [x] Lock screen (`bolts.lock`, `pam`, `bolts lock`, `bolts ctl lock`)
- [x] Polkit agent (`bolts.services.Polkit`, `polkit-agent-helper-1` runner)
- [x] Idle, sleep and lid handling (`bolts.services.Session`, `ext_idle_notifier_v1`, `zwp_idle_inhibit_manager_v1`, `logind` sleep delay inhibitor)
- [x] Packaging & deployment ([`nix/nixos-module.nix`](../nix/nixos-module.nix), [`nix/hm-module.nix`](../nix/hm-module.nix), [`docs/systemd/bolts-lock.service`](systemd/bolts-lock.service))

**Done when:**

- [x] Virtual machine tests ([`tests/vm-lock.nix`](../tests/vm-lock.nix)) cover a wrong password, a right password, a crash while locked, a monitor added while locked, `bolts ctl lock`, `bolts ctl inhibit`, `loginctl lock-session`, `--ready-fd` readiness, `logind` sleep delay inhibitor, `polkitd` agent registration, `BOLTS_COPY_FALLBACK=1`, and `nixosModules.default`.
- [x] Killing any Bolts process while locked never shows the desktop.
- [x] A review has looked at only this milestone's code (and all 14 findings were fixed).
- [ ] It has been used in a nested session before a real one.

## Milestone 5: Compositors & Extra Services

Multi-WM support, additional system services, and Sans-I/O transport upgrades.

- [x] Generic Wayland WM backend: `ext_workspace_v1` + `ext_foreign_toplevel_list_v1` (covers Niri, Sway, Hyprland, River, and other wlroots/Smithay compositors without per-WM IPC)
- [x] Dedicated WM IPC libraries (`caps: []`) behind a unified `WmLink` in `bolts.host`: Sway/i3 (`$SWAYSOCK`) and Hyprland (`$HYPRLAND_INSTANCE_SIGNATURE`, including workspaces, active window, monitors, and global shortcuts), auto-detected at startup alongside Niri
- [x] Extra system services: `PowerProfiles` (`power-profiles-daemon`), per-device `UPower` devices (mice, keyboards, headsets), `logind` power actions (`Suspend`, `Hibernate`, `Reboot`, `PowerOff`), PipeWire graph links & audio peak/level monitoring, and standalone `pkg/greetd` (`caps: []`) client for Wayland login greeters
- [x] D-Bus FD passing (`SCM_RIGHTS` via `fdio` -> `dbus.Value.Fd`) so `SleepInhibitor` calls `org.freedesktop.login1.Manager.Inhibit()` directly over D-Bus instead of spawning `systemd-inhibit`
- [x] Shared non-blocking Unix-socket + exponential-backoff transport helper in `bolts.host` (while keeping all protocol packages `caps: []`)

**Done when:**

- [x] The same `examples/shell/shell.blood` config shows workspaces and focused windows unmodified on both headless niri and headless sway.
- [x] `PowerProfiles`, per-device `UPower`, and `logind` sleep inhibitor over native D-Bus FDs pass private-bus and VM tests.

## Milestone 6: User-Defined I/O (`bolts.io`)

Host-managed I/O and custom IPC for user configs (matching `Quickshell.Io`), without breaking hot reload or crash isolation.

- [x] Managed child processes (`Cmds.exec` / `Cmds.stream`): run commands and deliver stdout/stderr lines and exit status back to `update` as `Msg`, with output-size and concurrency bounds
- [x] Managed file access (`Cmds.read_file`, `Cmds.watch_file`, `Cmds.write_file`): bounded reads, atomic writes, and `inotify`-backed change notifications routed to `Msg`
- [x] Timers and Unix sockets (`Cmds.after`, `Cmds.every`, `Cmds.socket`): periodic polling and streaming Unix socket clients owned by the host event loop
- [x] Custom IPC (`bolts ctl emit <target> <json>`): routes arbitrary user-defined commands from scripts/keybinds directly into the config's `update` handler (still `0600` + `SO_PEERCRED`)
- [x] Clean reload teardown: every user-started process, watcher, timer, and socket is tracked per config generation and torn down cleanly on reload or crash

**Done when:**

- [x] An example config builds a custom live widget (e.g. command output + watched file + `bolts ctl emit` toggle) with zero changes to Bolts itself, and hot-reloading it 20 times leaks zero processes, timers, or file descriptors.

## Milestone 7: Windowing, Wayland Extras & Rich UI

Additional Wayland surface roles, live previews, and richer layout primitives.

- [x] Floating windows (`v.window`, `xdg_toplevel`): movable, resizable top-level desktop windows alongside layer-shell surfaces
- [x] Live window and output previews (`ext_image_copy_capture_v1` / `zwlr_screencopy_manager_v1`) rendered via `v.preview(...)`
- [x] Wayland extras: `wl_region` custom input masks (click-through areas), `zwp_keyboard_shortcuts_inhibit_manager_v1`, `wp_alpha_modifier_v1`, and compositor background blur where advertised
- [x] Richer UI primitives: scrollable containers (`p.scroll`), per-widget style/padding/radius/color overrides, and opt-in smooth transitions that preserve zero CPU usage when idle

**Done when:**

- [x] Headless compositor tests verify a floating `xdg_toplevel` window, a click-through input region, a scrollable panel, and a live monitor/window preview frame.

## Milestone 8: Custom Lock Screen UI (Production Grade)

User-customizable lock screen layouts with fail-safe security guarantees.

- [x] Optional `~/.config/bolts/lock/lock.blood` compiled into a dedicated `lock-<sha256>.so`, loaded only by the standalone `bolts lock` process
- [x] Strict security boundary: user lock code receives read-only, password-free `LockState` (`clock_hm`, `user`, `output`, `width`, `height`, `theme`, `auth: Idle | Checking | Denied | Error`, `entered_dots: u32`) — never password bytes, never PAM handles, and never `unlock_and_destroy`
- [x] Automatic fail-safe fallback: if `lock.blood` fails to build, crashes, stack-overflows, traps, or stalls a frame (> 500 ms; Milestone 12 moved it from a watchdog thread to a process of its own), `bolts lock` immediately disables it and falls back to the built-in lock screen UI so the user can never be locked out

**Done when:**

- [x] A dedicated security review audits all Milestone 8 code (all findings fixed).
- [x] NixOS KVM VM tests (`tests/vm-lock.nix`) verify a custom `lock.blood` layout unlocks on the right password, rejects wrong passwords, covers hot-plugged monitors, and automatically falls back to the built-in lock UI (and still unlocks) when `lock.blood` deliberately crashes or hangs.

## Milestone 9: Complete M5–M7 Wiring & Wayland Polish

Finish end-to-end host/DSL plumbing for M5–M7 capabilities and close Wayland protocol gaps.

- [x] Expose surface options in the config DSL (`Shell` / surface modifiers): `opacity`, boolean `pass_through`, shaped multi-rect `wl_region` input masks, `inhibit_shortcuts`, explicit layer-shell layer (`Background`/`Bottom`/`Top`/`Overlay`), margins, and exclusive-zone control
- [x] Wire live previews end-to-end in `bolts.host`: `ext_image_copy_capture_v1` (outputs + `ext_foreign_toplevel_image_capture_source_manager_v1` toplevels) and `zwlr_screencopy_manager_v1` fallback into `Pictures` and `Panel.preview(...)`, with frame-rate throttling and zero idle capture cost
- [x] Wire compositor background blur (`ext_background_effect_v1`) where advertised
- [ ] Prove the `org_kde_kwin_blur_manager` fallback on a compositor that has only that (only unit tested so far)
- [x] Wire a `wl_surface.frame`-driven animation ticker in `bolts.host` so opt-in `Style.animate_ms > 0` transitions animate smoothly to completion and return to 0% idle CPU once settled
- [x] Wire `Action.FocusToplevel` and full window management actions (activate, close, minimize, maximize, fullscreen, move-to-workspace) via `zwlr_foreign_toplevel_management_v1` and WM IPC
- [x] Prove the same actions on Hyprland, which can't minimize

**Done when:**

- [x] Headless compositor tests verify config-set opacity, shaped multi-rect click-through regions, live output/toplevel preview rendering via `Panel.preview`, smooth spring transitions settling back to idle, and activating/closing a real toplevel window.

## Milestone 10: Service, Compositor & I/O Depth

Match Quickshell's depth across compositors, system services, and `bolts.io`.

- [x] Compositor depth: Hyprland `GlobalShortcut` (`hyprland_global_shortcuts_v1`), `HyprlandFocusGrab` (`hyprland_focus_grab_v1`), full `HyprlandToplevel` metadata & arbitrary dispatchers; active XKB keyboard layout (`s.keyboard_layout`) across compositors
- [x] MPRIS depth: track `position`/`length`, `Seek`/`SetPosition`, player `volume`, `Shuffle`, `LoopStatus`, `Raise`/`Quit`
- [x] PipeWire depth: real-time audio peak/level monitoring (`AudioNode.peak`), per-channel volume/balance, and card/device profile & port switching (e.g., Bluetooth A2DP vs HFP)
- [x] Notifications & Network depth: Do-Not-Disturb (`s.dnd` + `SetDnd`/`ToggleDnd`), inline reply, `resident`/`transient`/`expireTimeout` metadata; wired/VPN/IP/frequency details and saved-profile/hotspot controls in NetworkManager
- [x] `bolts.io` depth: listening Unix socket servers (`Cmds.listen_socket`), writing to running `Cmds.stream` child stdin (`Cmds.write_stdin`), and synchronous request/reply IPC (`bolts ctl call <target> [payload]` returning JSON from the config)

**Done when:**

- [x] Private-bus, PipeWire, and headless compositor tests verify MPRIS seek/shuffle/loop, real non-zero `AudioNode.peak` updates, PipeWire profile switching, Notification DND + inline reply, `Cmds.listen_socket` + `Cmds.write_stdin`, and synchronous `bolts ctl call` responses with zero reload leaks.

## Milestone 11: Rich UI Primitives, Multi-Instance & Greeter

Close remaining UI expressiveness, multi-instance, and login greeter gaps.

- [x] Richer UI primitives: `grid` and `stack` (overlay) layout containers, `clip` (rounded clipping container), explicit sizing/margins/alignment, per-widget interaction handlers (hover state, middle/right click, double-click, tooltips), per-widget font family/weight, and lightweight vector/canvas primitives (progress rings, bar/sparkline meters for audio visualizers and system stats)
- [x] Multi-instance shells: named concurrent shell instances (`bolts run --name <id>`, `bolts ctl --name <id> ...`, per-instance `ctl-<name>.sock` with `0600` + `SO_PEERCRED`)
- [x] Standalone `bolts greeter` mode backed by `pkg/greetd` (isolated from `bolts.host`, sharing the same fail-safe boundary principles as `bolts lock`)

**Done when:**

- [x] Headless tests verify grid/stack/clip/tooltip/bar-meter rendering, two concurrent named `bolts run --name` instances communicating over separate `ctl` sockets, and a mock-`greetd` integration test authenticating a session via `bolts greeter`.

## Milestone 12: Rich Custom Lock Screen UI (Production Grade)

Expand custom `lock/lock.blood` capabilities without weakening any Milestone 4/8 security invariant.

- [x] Extend password-free `bolts.lock.kit.LockState` with read-only session context: `battery`, `players` (MPRIS metadata + safe transport actions only), and `keyboard_layout` — sourced directly inside `bolts lock` with zero shell/host dependencies
- [x] Extend `bolts.lock.kit.LockView` with bounded image/icon commands (`Cmd.Image` referencing pre-decoded background/cover/icon slots) and richer layout/clipping/border primitives under strict per-frame resource caps
- [x] Keep every Milestone 4/8 invariant intact: zero password/PAM/unlock exposure to custom code, user code in a process of its own that is killed after 500 ms, automatic built-in fallback

**Done when:**

- [x] A dedicated security review audits all Milestone 12 code (including `bolts lock`'s read-only D-Bus/MPRIS/UPower intake).
- [x] NixOS KVM VM tests (`tests/vm-lock.nix`) verify a custom `lock.blood` displaying battery, keyboard layout, and images unlocks cleanly and falls back to the built-in screen on crash/hang or malformed image commands.

## Not planned

X11, other CPU architectures (beyond x86-64 Linux until Blood stabilizes others), portal backends, and a built-in graphical settings app.

## Testing

| When | What |
|---|---|
| Every change | Protocol tests on recorded bytes. UI tests that compare rendered images. No GPU or display needed for protocol tests |
| Before merging | The real shell in a niri without a screen, with a private D-Bus |
| Milestone 4 | Lock, Polkit, sleep inhibitor, copy fallback, and NixOS module in a NixOS KVM VM (`nix build .#vm-lock-test`) |

`nix flake check` builds `bolts` and runs `blood check`, `blood test`, and `blood lint` offline against the pinned Blood release from `blood-nix` ([decision 10](decisions/0010-blood-versions.md)). Compiler regressions get a draft in [upstream](upstream/README.md).

Tests never open windows on the live desktop or move its pointer. They run niri inside `cage` with `WLR_BACKENDS=headless`, in a private `XDG_RUNTIME_DIR`, so the live session can't be reached by accident. [`try.sh`](../experiments/layer-shell-bar/try.sh) shows how. It still draws on the real GPU.

Measure times only on an otherwise idle machine.

This isolates windows and input only. Audio, network, Bluetooth and brightness are still the real ones, so tests must not change them.
