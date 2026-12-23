# 11. One repository, MIT

**Decided 2026-12-23.**

Libraries and Bolts share a repository and workspace, so a change to `wayland` is tested against its largest user at once. Blood has no package registry, but a Git dependency can name a folder.

A library moves out only if upstream adopts it or it needs its own releases.

The license is MIT, as for Blood, so upstream can take any of it. Supported targets are Linux x86-64, Wayland and niri, with NixOS as the main install path.
