# Input, widgets and launcher

Keyboard input, IME, overlays, text fields, sliders, desktop entries and the launcher.

## `pkg/xkb`

A standalone library wrapping `libxkbcommon` ([decision 7](../decisions/0007-text-and-keyboard-libraries.md)). Never depends on `bolts`.

- Creates an `xkb_context`, parses a keymap from a string (from `wl_keyboard.keymap` shm fd), and maintains an `xkb_state`.
- `update_mask(depressed, latched, locked, group)` updates modifier state from `wl_keyboard.modifiers`.
- `key(keycode, pressed)` returns a `KeyEvent { sym: u32, text: str, mods: Mods }` (Wayland evdev keycode + 8 = XKB keycode).
- Exposes common keysym constants (`ESCAPE`, `RETURN`, `BACKSPACE`, `TAB`, `ISO_LEFT_TAB`, `DELETE`, `LEFT`, `RIGHT`, `UP`, `DOWN`, `HOME`, `END`, `PAGE_UP`, `PAGE_DOWN`, `SPACE`, `A`..`Z`).

## Keyboard and IME in `bolts.windows`

- Binds `wl_keyboard` when `wl_seat` advertises the keyboard capability.
- Handles `keymap` (maps the fd with `mmap` + `MAP_PRIVATE`, copies bytes, passes to `xkb`, closes fd), `enter`, `leave`, `key`, `modifiers`, and `repeat_info`.
- Runs a key-repeat timer on the event loop using `repeat_info` (delay & rate) while a key is held.
- Binds `zwp_text_input_manager_v3` when advertised; creates a `zwp_text_input_v3` per seat, enables it when a text field is focused, and forwards `commit_string` and `preedit_string` to the config library.
- Layer surfaces support `keyboard_interactivity`:
  - Bars and toasts/OSD: `None` (never steal focus).
  - Overlays (e.g. launcher) and panels with a text field: `OnDemand` or `Exclusive` (so typing works immediately).
- Pressing `Escape` dismisses the topmost open popup or overlay.

## Overlays, sliders and text fields

In `bolts` (and `bolts.boundary`):

- `v.overlay(id, output, width)` opens a centered overlay on the overlay layer when toggled on (via `Action.ToggleOverlay { id }` or `bolts ctl toggle <id>`), with `Exclusive` keyboard interactivity. Escape or clicking outside closes it.
- `v.osd(output, corner)` shows `s.osd` when present, as a non-interactive floating panel.
- `p.slider(id, value, max, on_change)` (or built-in `p.volume_slider(...)` / `p.brightness_slider(...)`) draws a horizontal bar that responds to click, drag and scroll.
- `p.text_field(id, placeholder, value, password, on_change, on_submit)` draws an editable text field with cursor, Backspace/Delete/Left/Right/Home/End, password masking (`•`), and IME preedit/commit.
- Keyboard navigation (`Up`/`Down`/`Enter`/`Tab`) moves selection and activates buttons in popups and overlays. The highlight belongs to a button and not to its place: see [Buttons and the keyboard](../config.md#buttons-and-the-keyboard).

## Desktop entries and launcher (`pkg/xdg`)

- `pkg/xdg` parses `.desktop` files from `$XDG_DATA_HOME/applications` and `$XDG_DATA_DIRS/applications` (first id wins when shadowed).
- Filters out `Hidden=true`, `NoDisplay=true`, `Type != Application`, and respects `OnlyShowIn`/`NotShowIn` (matching `XDG_CURRENT_DESKTOP`).
- Strips/expands freedesktop `Exec` field codes (`%f`, `%F`, `%u`, `%U`, `%i`, `%c`, `%k`, `%%`) and parses shell-like quoting into `Vec<str>` argv.
- `xdg.apps.search(apps, query)` ranks matching apps by name, keywords and comment (substring + subsequence fuzzy scoring).
- The launcher is written in the config using `v.overlay`, a text field, and `s.apps` (filtered by the query) + `.LaunchApp { id }`.

## Done when

- [x] `pkg/xkb` decodes real XKB keymaps and modifiers with tests
- [x] Typing into a text field in a headless niri works (including Backspace, arrow keys, Escape, and password masking)
- [x] A slider changes value by click and drag
- [x] `pkg/xdg` discovers `.desktop` files, expands `Exec`, and ranks fuzzy matches
- [x] Opening the launcher with `bolts ctl toggle launcher`, typing a query, and pressing Enter launches the app
- [x] The `screws` top line is rebuilt in clearly fewer than 330 lines of Blood, tray menu included
