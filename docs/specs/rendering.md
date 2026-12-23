# Rendering

Implements [decision 6](../decisions/0006-gpu-rendering.md).

## `bolts.gfx`

One renderer per surface. The interface doesn't mention wgpu, so what is behind it can change.

```blood
pub fn Renderer.open(target: Target, size: Size, scale: Scale) -> Renderer fails { Error }
pub fn Renderer.resize(mut r: Renderer, size: Size, scale: Scale)
pub fn Renderer.draw(mut r: Renderer, frame: Frame) fails { Error }
pub fn Renderer.read_pixels(mut r: Renderer, mut into: [u8]) fails { Error }   // offscreen only
```

`Target` is either a window, given as the raw display and surface from the `libwayland` backend, or offscreen. Tests and the fallback use offscreen.

`Frame` holds the shapes, strokes, text runs, images and clips that `ui` produces.

The copied renderer provides this through `ui_gpu_create`, `ui_gpu_render` or `ui_gpu_render_scene`, and `ui_gpu_read_pixels`.

## Presenting to a window

- Drawing attaches the buffer and commits the surface. The GPU driver does this, not our code.
- Request the frame callback before drawing, so it belongs to that commit.
- Set the viewport before drawing, for the same reason.
- The driver creates, reuses and frees the buffers.
- The renderer picks an opaque surface unless asked otherwise. Windows with rounded corners or transparency must call `ui_gpu_enable_transparency` before the first draw.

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
- text is shaped at the real scale, never resized afterwards

On the test laptop a bar of 1920×32 at scale 1.5 is 2880×48 pixels.

## When to draw

- Draw only when state or animation changed something on that surface.
- After a commit, wait for its frame callback before drawing again. A hidden surface gets no callbacks, so it stops drawing. This rule matters more when presenting directly: the driver waits for the compositor, so drawing early can block the whole event loop.
- An idle bar draws nothing between clock changes.

## To find out

| Question | Why |
|---|---|
| Do transparent edges look right in a window? | The prototype was opaque |
| Does closing a monitor during a draw block the event loop? | The driver may be waiting for a window that is gone |
| Can renderers share one GPU device? | Opening one took 40 to 80 ms, which adds up over many surfaces |
| How much GPU memory do three surfaces use with the smaller setting? | Decides how urgent the memory problem in decision 6 is |

## Failures

- **Presenting fails:** use the copy fallback and log why.
- **No usable GPU:** Mesa's software Vulkan works through the same path. If that is missing too, exit with a message.
- **Lost GPU device:** close all renderers, open them again and redraw. After three failures, exit and let the supervisor restart.

## Building on NixOS

The renderer includes `hb.h` and `ft2build.h` by their short names. Nix keeps them in subfolders, and Blood removes `CPATH` and similar variables before running the C compiler. So the flake sets `BLOOD_CC` to a small wrapper that adds the two folders.

The wrapper also defines `UI_LINUX_HAS_WGPU=1` and `UI_LINUX_HAS_TEXT=1`. Without them a missing header isn't a build error. The program builds, then fails when it starts with only "could not build the renderer".

At run time the Vulkan loader must be on the library path.

## Tests

Render fixed scenes and compare them with stored images. Use the software driver, so results don't depend on the machine's GPU. Allow a small difference per pixel, and save the result when a test fails.

Cover text, clipping, rounded corners, transparency, images, and scales 1, 1.5 and 2.

## Done when

- The simple bar matches its stored image.
- A bar frame takes under 2 ms at the 95th percentile on the test laptop, from layout to commit.
- Resizing 1,000 times doesn't grow memory.
