<img src="assets/icon.svg" width="64" height="64" alt="">

# bolts

A toolkit for building status bars, widgets, lock screens and other desktop components on Wayland, written in [Blood](https://github.com/anomalyco/blood). You write your desktop in Blood, and it reloads when you save.

> **Status.** All 12 roadmap milestones are implemented (bars, popups, panels, overlays, background layers, battery, media, tray, notifications, PipeWire audio, NetworkManager, BlueZ, brightness/OSD, keyboard/IME, app launcher, clipboard history, `bolts ctl`, standalone PAM/`ext_session_lock_v1` lock screen, Polkit agent, and `logind`/idle handling). The lock screen (Milestones 4, 8 and 12) is production grade and verified in NixOS VM tests; the rest is prototype quality. See the [roadmap](docs/roadmap.md).

Bolts has two goals:

1. Give people a clean, typed way to build their own desktop.
2. Exercise the Blood compiler on a real program, and publish libraries other Blood projects can use, starting with `wayland` and `dbus`.

When the two conflict, the second wins.

## Try it

With Nix on x86-64 Linux, inside niri:

```sh
nix build
result/bin/bolts init     # writes an example to ~/.config/bolts, unless there is one
result/bin/bolts run      # shows it, until Ctrl+C
result/bin/bolts lock     # standalone ext_session_lock_v1 lock screen (needs PAM service `bolts`)
```

On NixOS / Home Manager, the flake also exports `nixosModules.default` (`programs.bolts.enable = true;` configures PAM and installs `bolts`) and `homeManagerModules.default` (`programs.bolts` with `settings` and systemd user units).

Then edit `~/.config/bolts/shell/shell.blood` and save. The bar changes within a second. If there is a mistake, the bar stays and the message shows below it. `result/bin/bolts check` prints the same message. [Config](docs/config.md) says what works already.

The download is large, because configs are compiled and that needs Clang.

## Documents

| Read | For |
|---|---|
| [Architecture](docs/architecture.md) | Processes, data flow, reload and crash handling |
| [Packages](docs/packages.md) | Every package, what it depends on and what is missing |
| [Config](docs/config.md) | What users write, with target examples |
| [Roadmap](docs/roadmap.md) | The milestones and how each one is finished |
| [Decisions](docs/decisions/README.md) | Why things are the way they are |
| [Specs](docs/specs/README.md) | Detailed specs for the current milestone |
| [Upstream](docs/upstream/README.md) | Blood issues we filed or follow, and the rules for filing them |

## Development

NixOS or Nix on x86-64 Linux:

```sh
direnv allow   # or: nix develop
blood test      # quick, while working
nix flake check # build, test, and lint everything offline against the pinned Blood release
```

## License

[MIT](LICENSE). [`vendor/`](vendor/README.md) is copied from Blood and has its own license and notices.
