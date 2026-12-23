# 6. Draw on the GPU from the start

**Decided 2026-12-23.** The way frames reach the window was changed the same day, after review, and then tested with a prototype.

## The problem

Vulkan and wgpu draw to a Wayland window through the C library `libwayland`. They need its connection and surface objects. A Wayland client written purely in Blood has neither to give them.

## The decision

The `wayland` package has **one API and two backends**, like Rust's `wayland-client`:

| Backend | Package | C | Use it when |
|---|---|---|---|
| Blood (default) | `wayland` | None | You draw your own pixels, or don't want C |
| `libwayland` (optional) | `wayland.libwayland` | `libwayland-client` | A GPU driver must draw to the window |

**Bolts uses the `libwayland` backend for its windows.** The renderer from `ui` then presents straight to the surface, with no pixel copy.

The renderer is upstream's own `wgpu_linux.c` (2,254 lines) and `text_linux.c` (852 lines), from the pinned copy of `ui`. Upstream's fixes to them reach us when we update.

## The prototype

Tested on 2026-12-23 with Blood 0.0.19, in a nested niri window at scale 1.5, on an Intel Arc B390. About 290 lines of Blood and no C source of our own. It opened a layer-shell bar, drew a frame with text, received a click and drew a second frame. Every run passed. The code is in [`experiments/layer-shell-bar`](../../experiments/layer-shell-bar/README.md).

Twelve starts on an otherwise idle machine:

| Measured | Median | Range |
|---|---|---|
| Opening the renderer | 67.5 ms | 63–80 ms |
| Program start to first frame shown | 72.5 ms | 69–86 ms |
| Drawing and submitting the first frame | 0.93 ms | 0.89–0.99 ms |
| The same for the second frame | 0.58 ms | 0.53–0.69 ms |
| Resident memory with one bar | 81 MB | 81–82 MB |

With other programs using most of the CPU, opening the renderer took 135–556 ms and the first frame 163–609 ms. The lock screen will need to be quick in that case too.

The traced run shows the driver sending GPU buffers (`zwp_linux_dmabuf_v1`) and never creating a shared-memory pool.

**Not tested yet:** several surfaces at once, monitors coming and going, hidden surfaces, other GPUs and long runs. The prototype drew shapes and text directly, without `ui`'s layout. Resizing and transparency were tested later, with [`bolts.gfx`](../specs/rendering.md).

## The fallback

If presenting directly fails, draw offscreen, read the pixels back and copy them into a shared-memory buffer. It works with either backend. The same renderer supports it through its headless mode.

Measured with upstream's code at `464a2ad`, compiled with Clang, on the same GPU. One line of text, 120 frames each, two runs. Each time covers drawing and reading back, but not the final copy or the compositor.

| Surface at scale 1.5 | Pixels | Median | 95th percentile |
|---|---|---|---|
| Bar | 2880×48 | 0.34–0.46 ms | 0.50–0.59 ms |
| Panel | 600×900 | 0.40–0.41 ms | 0.50–0.57 ms |
| Full screen | 2880×1800 | 1.98–2.14 ms | 2.20–2.49 ms |

These times and the prototype's cover different work, so don't compare them.

## Cost

- One more C library, and Bolts' own windows don't exercise the Blood backend. The Blood backend needs its own tests and example to stay honest.
- The `libwayland` backend [owns its socket](0005-protocols-without-io.md), so it is an exception to decision 5.

## Considered

- **Only a Blood client, copying every frame.** Our first plan. It keeps `libwayland` out, but does extra work on each frame to avoid a library that every Wayland desktop already has. Now the fallback.
- **CPU drawing in Blood.** Least memory and no C, but rules out blur and large animations, and would later be replaced.
- **Vulkan in Blood, exporting GPU buffers ourselves.** Would remove both `wgpu-native` and `libwayland`. Weeks of work before the first bar appears. Still possible later.

## Known problems

- `wgpu-native` reserves about 200 MB of GPU memory for a small window ([#812](https://github.com/anomalyco/blood/issues/812)). Our flake builds it with a one-line change, and one bar then uses [about 40 MB](../specs/rendering.md#measured).
- Startup is slower than drawing on the CPU ([#783](https://github.com/anomalyco/blood/issues/783)). The shell starts once per session, so this matters mainly for the lock screen.
