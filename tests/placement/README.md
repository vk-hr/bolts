# Attached panels on Niri

Use examples/shell/attached/shell.blood as a standalone config by changing
its namespace from `shell.attached` to `shell`. The separate namespace lets
Blood check it alongside the existing example. The bar and left panel
open a launcher that filters the installed apps. Escape, selecting a
result, an outside press or another `bolts ctl toggle launcher` closes it.

`p.anchor(.Bottom)` centers an overlay along the bottom edge. On a panel,
the same call supersedes the corner argument. The compositor accounts for
reserved bars. Use an explicit margin for a gap or `p.exclusive_zone(.Ignore)`
to cover reserved space. Input masks remain surface-local. On Niri,
`p.focus_grab(true)` on an overlay consumes outside presses on that output
while open. Leave it off for nonmodal pointer interactions. Overlays still
take exclusive keyboard focus. Ordinary panels default to no keyboard
focus unless they have a text field.

## Replay

Use the Intel environment in tests/curves/README.md plus Kitty, Neovim,
Python 3 and wf-recorder. From the repository root in `direnv exec . bash`,
with PROTOCOLS, C_INCLUDE_PATH and LIBRARY_PATH set as in that guide, run

```bash
mkdir -p out/b2
blood build bolts.cli.main -o out/b2/bolts
bash tests/placement/run.sh repeat >out/b2/repeat.log 2>&1
```

Use a fresh name each time. The script starts private Weston and Niri
instances, sets up six inert app entries and sends virtual input only
inside that session. It checks Neovim insert mode, text and left presses.
The left panel accepts its button and passes a click in the masked area
to Neovim. Tiled and fullscreen cases exercise Escape and outside press.
Winit ignores output off. The test probe injects one wl_registry.global_remove
for the actual output into Bolts on pointer motion. This tests client
cleanup and real keyboard restoration. It cannot exercise hardware hotplug
or the compositor moving windows. A library test switches primaries.

The video covers focus and dismissal before timing. The first opening is
reported separately. Three batches of 30 toggles measure CLOCK_MONOTONIC
from just before spawning the CLI to Niri's first wp_presentation timestamp
for the drawer. The transparent input target is created first and excluded.
See tests/curves/README.md for the feedback probe's assumptions. Use the
29th sorted sample in each batch. A p95 over 100 ms fails the run.
