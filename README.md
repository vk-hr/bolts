<img src="assets/icon.svg" width="64" height="64" alt="">

# bolts

A toolkit for building status bars, widgets, lock screens and other desktop components on Wayland, written in [Blood](https://github.com/anomalyco/blood). You write your desktop in Blood, and it reloads when you save.

> **Design stage.** There is no shell to install yet, only [experiments](docs/roadmap.md#first-three-experiments) the first libraries, [`niri`](pkg/niri/README.md) and [`wayland`](pkg/wayland/README.md), and the [renderer](docs/specs/rendering.md). The first milestone is a bar on [niri](https://github.com/YaLTeR/niri).

Bolts has two goals:

1. Give people a clean, typed way to build their own desktop.
2. Exercise the Blood compiler on a real program, and publish libraries other Blood projects can use, starting with `wayland` and `dbus`.

When the two conflict, the second wins.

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
