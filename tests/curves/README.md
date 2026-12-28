# B1 nested resize check

Run from the checkout root on NixOS with Intel graphics. Use the project
dev shell with Weston, Niri, swaybg, grim, ImageMagick, wayland-info,
wayland-scanner and Nu on PATH. Set PROTOCOLS and WLR_PROTOCOLS to the
share/wayland-protocols and share/wlr-protocols directories. Expose the
Wayland client headers and library via C_INCLUDE_PATH and LIBRARY_PATH.
The local evidence folder has a `tools` file with the exact Nix paths.

```bash
direnv exec . bash
source out/b1-recheck/tools
export BOLTS_BIN=$PWD/out/b1-recheck/bolts
blood build bolts.cli.main -o "$BOLTS_BIN"
bash tests/curves/run.sh intel-repeat
nu tests/curves/report.nu out/b1-recheck/intel-repeat
SOFTWARE=1 bash tests/curves/run.sh software-repeat
nu tests/curves/report.nu out/b1-recheck/software-repeat
bash tests/curves/text.sh labels-repeat
```

Use fresh result names. Run sessions serially. Each starts its own
headless Weston parent at 240 Hz and nested Niri at 1280 × 800, 60 Hz.
The rectangle uses a styled group between equal spacers. Both cases keep
the same static bezel and resize a 46-point bar's center shape by three
points per side per 16 ms tick, reversing every 30 ticks. At y=26 the
vertical part of each curve is 18 points inside the nominal radius.
The rectangle matches this edge and the notch height. Both fixtures use
the candidate binary because the static bezel requires paths. Trunk
rejects the example. Use the absolute limit of two nested refresh periods.

The test-only preload library attaches wp_presentation feedback to surface
commits. It assumes one Bolts display and the libwayland array entry point.
The request timestamp is taken immediately before marshalling the commit.
Niri supplies presentation timestamps on its monotonic clock. Winit reports
zero refresh and flags in feedback, so verify the mode in the output logs.
These are nested compositor timings with no physical scanout guarantee.

Each trial saves a pre-capture log (.timing) and the entire log (.log).
The busiest surface is the animated strip. After 30 warmup presentations,
use 30 consecutive intervals, nearest-rank p95, with a second 60-interval
summary. Presentation gaps include any intervening discards. The separate
screencopy phase records 65 damage-driven samples of a two-point strip.
Check the edge positions and report both capture-ready and concurrent
presentation intervals. The text test adds a label directly over the left
notch and checks the light pixel fraction inside the opaque area.
