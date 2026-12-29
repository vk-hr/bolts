# Interrupting the center notch

Use examples/widgets/motion/shell.blood as the sole file in a Bolts
config's shell directory. The example uses the primary output and needs
840 logical pixels across. Scroll the center or click it and use Tab,
Shift-Tab, Up, Down and Enter. Escape or an outside press dismisses the
chooser. Try `bolts ctl emit center notification`, then volume, calendar
or music. `bolts ctl call center` returns the selected page.

## Integrating with a shell

* Choose the target dimensions from shell state. Call
  `b.transition("width", goal, 210)` once per dimension in the bar body.
  Give each a stable, distinct id on that surface. The first value snaps.
  A change starts a smoothstep curve on the first compositor frame.
  Interrupting it keeps position and resets velocity. Omitted dimensions
  lose their history. Use zero ms to disable motion.
* Round once and use the same value for the path, styled content and
  surface-local mask. Each active bar frame reruns the shell description.
  Keep that function pure and cheap. Style.animate_ms alone cannot update
  a config-generated path or mask. The example animates width on a fixed
  48-point surface. The lower corners use one input rectangle per row.
* Use a column with grid tracks [.Fill, .Auto, .Fill] to keep the middle
  centered. Two ordinary spacers split leftover space between siblings,
  which shifts the center by half the difference between side widths.
* On.scroll_up and On.scroll_down take .Run or .Send. The deepest
  matching handler consumes a vertical event, including a trackpad delta.
  Sliders retain their own steps. A wheel-only handler adds no Tab stop.
  Use an overlay with focus_grab for the modal keyboard chooser.

## Replay in isolation

Use the Intel setup from tests/curves/README.md and the additional tools
from tests/placement/README.md. Run from the repository root with fresh
result names in the project dev shell.

```bash
mkdir -p out/b3
blood build bolts.cli.main -o out/b3/bolts
bash tests/motion/run.sh repeat >out/b3/repeat.log 2>&1
nu tests/motion/report.nu out/b3/repeat
nu tests/motion/metrics.nu out/b3/repeat
bash tests/motion/run.sh quiet idle >out/b3/quiet.log 2>&1
```

The first run starts private Weston, Niri and Neovim. It records input
and dismissal before timing. The same press at (490,28) reaches Neovim
on Volume and opens the chooser on Notification. Check the PNGs, video,
editor assertions and report. The feedback probe logs the main rectangle
of each mask and frame requests. After initial configure each new mask
must precede a frame request on that surface. The library test drives
the real example at half duration and probes both sides of its moving edge.

Each batch sends 30 changes about 100 ms apart during 210 ms transitions.
Use nearest-rank p95 of consecutive bar presentation intervals between
the first trigger and the end marker. Include intervening discards.
Weston and Niri both default to 60 Hz here, so the limit is 33.33 ms.
Check the parent and output logs. Set PARENT_MHZ=240000 for a diagnostic
run with a faster parent. Niri can deliver callbacks faster than its
advertised mode. This measures nested presentation,
without a physical scanout guarantee. The one-second idle checks allow
one clock update. The separate idle run uses a transient user scope and
samples CPUUsageNSec and MemoryCurrent five minutes apart without a probe.

The metrics script sums /proc user and system ticks for the supervisor
and shell during each batch, excluding the CLI, recording and compositor.
CPU percentages are relative to one core. After timing, twelve separate
changes spaced 500 ms apart measure first to last presentation and CLI
trigger to last presentation. The first frame establishes the animation
clock. Expect some overhead from that frame and rounding to frame boundaries.
A minute change can cause a separate clock redraw in the sample window.
