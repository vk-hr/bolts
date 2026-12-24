# `xkb`

Standalone Blood wrapper around `libxkbcommon` for decoding Wayland keyboard events.

## Usage

```blood
provide { xkb.Native } {
    let state = xkb.State.from_bytes(keymap_bytes)?
    defer state.close()

    // Update modifiers from wl_keyboard.modifiers:
    state.update_mask(depressed, latched, locked, group)

    // Decode a key press (Wayland evdev keycode; +8 XKB offset is applied internally):
    let ev = state.key(evdev_keycode, true)
    // ev.sym  -> u32 keysym (compare with xkb.RETURN, xkb.ESCAPE, xkb.A, etc.)
    // ev.text -> UTF-8 str produced by the key press
    // ev.mods -> xkb.Mods { shift, ctrl, alt, logo }
}
```

## Notes

- `State` is a `linear struct`; always release it with `state.close()`.
- `State.from_bytes` accepts NUL-terminated buffers as delivered by `wl_keyboard.keymap`.
- `State.key_repeats(evdev_keycode)` reports whether a key should repeat when held.
- Links `libxkbcommon` (`-lxkbcommon`) on Linux.
