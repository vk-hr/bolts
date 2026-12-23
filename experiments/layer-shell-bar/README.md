# Layer-shell bar

A prototype that answers one question: can Blood open a bar on niri and let `ui`'s GPU renderer draw straight to it? **Yes.** The results are in [decision 6](../../docs/decisions/0006-gpu-rendering.md#the-prototype).

It is throwaway code, kept as a reference for the real `libwayland` backend. Nothing in Bolts may depend on it.

## Run it

You need Nix, niri and a GPU.

```sh
nix-shell --run ./try.sh
```

It builds the bar, opens it in a niri that runs without a screen, clicks it and closes everything again. Nothing appears on your desktop, and your pointer and focus stay where they are. Two screenshots and the logs go in `out/`. The bar turns from teal to orange when clicked. Set `WIRE=1` to log every Wayland message.

## What to read

| File | Shows |
|---|---|
| `wl.blood` | Calling `libwayland` from Blood: requests, one function for all events, and an event loop we control |
| `main.blood` | Opening the bar, drawing and handling the click |
| `shell.nix` | The compiler wrapper that finds the HarfBuzz and FreeType headers |

## Don't copy these shortcuts

- Memory from `calloc` is never freed.
- The event queue has a fixed size and drops events when full.
- Protocol tables are written by hand and leave out argument types.
- Handles are plain integers, so nothing stops you from mixing them up.
- It handles one monitor and one window, and never resizes.

## `gfx/`

Unmodified files from [Blood](https://github.com/anomalyco/blood) at commit `464a2ad`, under the MIT license in `gfx/LICENSE`. The real renderer will use the pinned copy in `vendor/ui` instead.
