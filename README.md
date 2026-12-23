<img src="assets/icon.svg" width="64" height="64" alt="">

# bolts

A toolkit for building status bars, widgets, lock screens and other desktop components on Wayland, written in [Blood](https://github.com/anomalyco/blood). You write your desktop in Blood, and it reloads when you save.

> **Prototype.** A bar with workspaces, the window's title, a clock, popups, battery, media, the tray and notifications works on [niri](https://github.com/YaLTeR/niri). It has only been tested without a screen, and nobody has used it for a full day yet. Everything else is [planned](docs/roadmap.md).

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
```

Then edit `~/.config/bolts/shell/shell.blood` and save. The bar changes within a second. If there is a mistake, the bar stays and the message shows below it. `result/bin/bolts check` prints the same message. [Config](docs/config.md) says what works already.

The download is large, because configs are compiled and that needs Clang.

## Documents

| Read | For |
|---|---|
| [Architecture](docs/architecture.md) | Processes, data flow, reload and crash handling |
| [Packages](docs/packages.md) | Every package, what it depends on and what is missing |
| [Config](docs/config.md) | What users write, with target examples |
| [Roadmap](docs/roadmap.md) | Four milestones and how each one is finished |
| [Decisions](docs/decisions/README.md) | Why things are the way they are |
| [Specs](docs/specs/README.md) | Detailed specs for the current milestone |
| [Upstream](docs/upstream/README.md) | Blood issues we filed or follow, and the rules for filing them |

## Development

NixOS or Nix on x86-64 Linux:

```sh
direnv allow   # or: nix develop
blood test      # quick, while working
nix flake check # everything, with the Blood release and a `dev` commit
```

## License

[MIT](LICENSE). [`vendor/`](vendor/README.md) is copied from Blood and has its own license and notices.
