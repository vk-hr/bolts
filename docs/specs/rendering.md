# Rendering

Implements [decision 6](../decisions/0006-gpu-rendering.md).

## `bolts.gfx`

One renderer per surface. The interface doesn't mention wgpu, so what is behind it can change.

```blood
pub fn Renderer.open(target: Target, size: Size, scale: Scale, transparent: bool) -> Renderer fails { Error }
pub fn Renderer.resize(mut r: Renderer, size: Size, scale: Scale)
pub fn Renderer.draw(mut r: Renderer, frame: ui.engine.FrameBuffers, text: [u8]) fails { Error }
pub fn Renderer.use_font(mut r: Renderer, face: u8, name: str, weight: u8) -> bool
pub fn Renderer.put_image(mut r: Renderer, image: ui.ImageId, size: Size, rgba: [u8]) fails { Error }   // the caller chooses a number from 1 to 256
pub fn Renderer.remove_image(mut r: Renderer, image: ui.ImageId)
pub fn Renderer.read_pixels(mut r: Renderer, mut into: [u8]) fails { Error }   // offscreen only
pub fn Renderer.close(move r: Renderer)
```

All of them need `bolts.gfx.Native`. The compiler rejects a program that forgets to close a renderer, or uses it afterwards.

`Target` is either a window, given as the raw display and surface from the `libwayland` backend, or offscreen. Tests and the fallback use offscreen.

A frame is what `ui` encodes: shapes, strokes, text runs, images and clips. Icons are drawn as characters of the system font, as upstream does on Linux. Arrows and a few others look fine, but a bell is `!` and a clock is `o`, so real bars should use an icon font or images.

Layout has to know how wide text is before anything is drawn. `bolts.gfx.Fonts` measures it without a window or a GPU, and gives the widths that the renderer draws. A theme's font has to be set in both.

The copied renderer provides this through `ui_gpu_create`, `ui_gpu_render` or `ui_gpu_render_scene`, and `ui_gpu_read_pixels`.

## Presenting to a window

- Drawing attaches the buffer and commits the surface. The GPU driver does this, not our code.
- Request the frame callback before drawing, so it belongs to that commit.
- Set the viewport before drawing, for the same reason.
- The driver creates, reuses and frees the buffers.
- Windows with rounded corners or translucent colours must open the renderer with `transparent`. Others are opaque, and dark grey where nothing is drawn.
- Close the renderer before the connection.

[`examples/gpu-bar`](../../examples/gpu-bar/main.blood) does all of this in the right order.

## Fallback: copying

Used only if presenting fails. Draw offscreen, read the pixels and copy them into a shared-memory buffer.

- Pixels come back as 4 bytes in blue, green, red, alpha order, which is `ARGB8888` in Wayland on x86-64.
- Each surface has two shared-memory buffers, and a third only if both are busy.
- Never write to a buffer until the compositor sends `release`.
- Resizing makes new buffers and frees the old ones after their release.

## Scale

Sizes in configs are logical. With fractional scaling, the compositor sends the scale in 120ths:

- buffer size = logical size × scale, rounded half up
- the viewport's destination is the logical size
- the renderer computes in 32-bit floats and comes out one pixel short in some cases that round up from a half. `bolts.gfx` gives it the scale rounded up instead of to nearest, and a test compares all widths to 8192
- text is shaped at the real scale, never resized afterwards

On the test laptop a bar of 1920×32 at scale 1.5 is 2880×48 pixels.

## When to draw

- Draw only when state or animation changed something on that surface.
- After a commit, wait for its frame callback before drawing again. A hidden surface gets no callbacks, so it stops drawing. This rule matters more when presenting directly: the driver waits for the compositor, so drawing early can block the whole event loop.
- An idle bar draws nothing between clock changes.

## To find out

| Question | Why |
|---|---|
| Can renderers share one GPU device? | Opening one took 40 to 80 ms, and each uses about 43 MB of GPU memory. Both add up over many surfaces |

Answered, on one Intel GPU:

- **Closing a monitor during a draw doesn't block the event loop.** Tried in sway, 20 times per run while drawing all the time. The slowest draw took 67 to 221 ms, including opening renderers again.
- **Three surfaces use about 129 MB of GPU memory**, 42 to 43 MB each, because each renderer has its own device.

## Failures

- **Presenting fails:** use the copy fallback and log why.
- **No usable GPU:** Mesa's software Vulkan works through the same path. If that is missing too, exit with a message.
- **Lost GPU device:** close all renderers, open them again and redraw. After three failures, exit and let the supervisor restart.

## Building on NixOS

The renderer includes `hb.h` and `ft2build.h` by their short names. Nix keeps them in subfolders, and Blood removes `CPATH` and similar variables before running the C compiler. So the setup hook of `blood-ui`, from `blood-nix`, adds the two folders through `NIX_CFLAGS_COMPILE`.

The hook also defines `UI_LINUX_HAS_WGPU=1` and `UI_LINUX_HAS_TEXT=1`. Without them a missing header isn't a build error. The program builds, then fails when it starts with only "could not build the renderer".

At run time the Vulkan loader must be on the library path.

## Tests

`blood test bolts.gfx` renders fixed scenes and compares them with [stored images](../../pkg/bolts/gfx/images/). It uses the software driver and one font, both set by the Nix shell, so results don't depend on the machine. A small difference per pixel is allowed, and a picture that differs is saved in `out/gfx/`.

The scenes cover text, clipping, rounded corners, transparency, images, and scales 1, 1.5 and 2.

`examples/gpu-bar/try.sh` draws in a real niri without a screen, at scale 1.5, and checks colours, transparency, a click and a resize.

## Done when

- [x] The simple bar matches its stored image.
- [ ] A bar frame takes under 2 ms at the 95th percentile on the test laptop, from layout to commit. Drawing alone does. Layout comes with `bolts.host`.
- [x] Resizing 1,000 times doesn't grow memory.

## Measured

On 2026-12-23, on an Intel Arc B390, offscreen. A bar of 1920×32 at scale 1.5, with 5 shapes and 6 pieces of text.

| | Opaque | Transparent |
|---|---|---|
| Drawing one frame, median of 580 | 0.15 ms | 0.18 ms |
| The same, 95th percentile | 0.25 ms | 0.20 ms |
| GPU memory | 37 MB | 41 MB |
| Resident memory | 82 MB | 83 MB |

GPU memory is with the smaller setting in our flake. It stayed the same through 1,500 resizes, both opaque and transparent.

With Mesa's software driver, transparent renderers keep about one texture for each resize. Opaque ones don't. The cause isn't known, so the memory test is opaque.
