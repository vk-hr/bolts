# Luau surface motion and placement

Return target geometry on every render. On a bar, `transition = { duration_ms = 220 }` asks Blood to interpolate path endpoints, cubic control points and input rectangles on compositor frames. For example, use the same width for the visible shape and its hit area.

```luau
local function notch(w: number): bolts.Surface
    return bolts.surface({
        id = "notch", place = "bar", edge = "top", height = 40,
        transition = { duration_ms = 220 }, bg_alpha = 0,
        input_regions = { { x = 0, y = 0, width = w, height = 40 } },
        body = bolts.path("#223344", {
            { op = "move", x = 0, y = 0 },
            { op = "line", x = w, y = 0 },
            { op = "line", x = w, y = 40 },
            { op = "line", x = 0, y = 40 },
        }, { id = "outline" }),
    })
end
```

The first render snaps to the target. A new target starts from the last frame, even during an animation. The first tick starts the clock. Blood applies smoothstep easing and caps durations at 5,000 ms. Omit the transition or set zero to snap. Coordinates are logical pixels with magnitudes capped at 16,384 during motion. Rectangle components round to whole pixels.

Keep the surface ID, bar order on the same output edge, and node IDs stable. Anonymous children use their position. Commands match by index and operation, rectangles by index. New entries appear immediately and removed entries disappear immediately. For a changing notch, keep the same command sequence and collapse unused segments to a point. Keep a fixed number of mask rows and collapse unused rows to zero height. Use `pass_through = true` for a fully click-through surface. An empty region list uses the default input area.

Keep the bar tall enough for the entire animation. Surface size, widget layout and colors change immediately. Separate bars advance on their own frame events.

## Styles and options

`bolts check` validates only the surfaces shown by the sample state. Use `bolts preview --state` or `--emit` to check surfaces that appear later.

If a new surface fails validation while the shell is running, the shell skips that surface and shows the error in the problems bar. Other surfaces keep running without a restart. The error clears when the tree is valid again.

`bolts check` and `bolts preview` report the full path to an unknown key or an option the widget cannot use. Paths count surfaces and children from zero. A typo close to a valid name gets a suggestion.

```text
surfaces[0].body.children[1].style.raduis: unknown style name, did you mean 'radius'?
```

Put style values directly on the options table or in `style`. A direct value overrides the same key in `style`. Grids and scroll containers accept layout and frame styles such as `gap`, `align`, `pad`, and `bg`.

```luau
local controls = bolts.scroll({ max_height = 240, pad = 8 }, {
	bolts.grid({ cols = { "auto", "fill" }, gap = 6, align = "center" }, {
		bolts.text("Filter"),
		bolts.field("filter", { height = 32, radius = 6, border_width = 0 }),
	}),
	bolts.separator({ height = 2, pad = 4, bg = "#586070" }),
	bolts.progress(0.6, { height = 8, radius = 4, fg = "#80c0ff" }),
})
```

A field uses the default frame unless you set `border` for its color or `border_width` for its thickness. Set `border_width = 0` to remove the frame. Only fields accept this widget style.

On a separator, `height` sets the line thickness and `pad` adds space around it. On a progress bar, `height` sets the track thickness and must be positive. Use `radius` for all corners or `radii` for individual corners. The track uses `bg` and the fill uses `fg`.

## Surface size and placement

A bar takes `height` on the top or bottom edge and `width` on the left or right edge. The default edge is top. Only bars accept `transition`. Bars reject the sheet frame options `radius` and `border_width`.

Sheets accept `width` except on a background. No sheet accepts `height`. Only panels accept `corner`, and only bars and attached sheets accept `edge`. OSDs reject `input_regions` because pointer input always passes through.

## Anchors and margins

Set `anchor` to `"top"`, `"bottom"`, `"left"`, or `"right"` to center a sheet along an edge. For a corner, use `"top_left"`, `"top_right"`, `"bottom_left"`, or `"bottom_right"`. The anchor overrides the default position. Bars and backgrounds reject `anchor`.

| `place` | Position without `anchor` | Default width | Default layer |
| --- | --- | ---: | --- |
| `"panel"` | `corner` or top right | 320 | Top |
| `"attached"` | `edge` or top | 320 | Top |
| `"overlay"` | Center | 480 | Overlay |
| `"toasts"` | Top | 360 | Top |
| `"osd"` | Bottom | 260 | Overlay |

Set `layer` to override the default. Margins start at the edges of the area that reserving bars leave. Use `exclusive_zone = "ignore"` to measure from the output edges instead. If you supply `margins`, omitted sides are zero. Otherwise, corners, toasts, and OSDs have 8 logical pixels on each side. Other sheets have zero.

```luau
bolts.surface({
    id = "drawer", place = "overlay", anchor = "top_right",
    margins = { top = 12, right = 16 }, focus_grab = true,
    body = bolts.text("Quick settings"),
})
```

## Toasts and OSDs

Supply the `body` and return the sheet for as long as it should stay visible. Toasts take pointer input only on their sheet. Gaps between cards inside the sheet also catch clicks. The OSD always passes pointer input through and never takes keyboard focus, even with `pass_through = false`.

Both places reject `edge`, `corner`, and `focus_grab = true`. Use `anchor` for placement and an overlay for a focus grab.

## Dismissal and preview

Panels remain visible while returned by the render function. Remove a panel in your own close handler. For host-managed dismissal, always declare a `place = "overlay"` surface, then return `bolts.action.toggle_overlay(id)` from a callback. Escape closes the overlay after any popup. With `focus_grab = true` and pointer input enabled, an outside press is consumed and closes the overlay. A grab on a panel depends on compositor support and leaves visibility under config control. `inhibit_shortcuts = true` separately requests compositor shortcut inhibition.

Run `bolts preview --open drawer --inspect` to show the drawer and outline input regions. Without `--open`, overlays stay closed. An unknown overlay ID exits with status 1. A missing ID or a repeated `--open` exits with status 2.

## Button IDs

Give every button and every container with `on_click` an ID that says what it is for, such as the device or the network:

```luau
local prompt = state.bluetooth.prompt
if prompt then
    table.insert(rows, bolts.button("Accept", {
        id = `bt-accept-{prompt.address}`,
        on_click = function() return bolts.action.respond_bluetooth(true) end,
    }))
end
```

When the popup changes, Bolts uses the ID to keep the keyboard highlight on the same button, or to drop it if that button is gone. Bolts can't tell what a callback does. With an ID such as `"bt-accept"`, the button for the next device looks like the same one. Without an ID, the highlight stays only while all texts and pictures on the surface stay the same, so a clock in the popup drops it every time it changes.

A button with `action` or `submit` works without an ID. The rules are in [Buttons and the keyboard](config.md#buttons-and-the-keyboard).

## Passwords and pairing codes

Give a field an `action` to send what is typed to NetworkManager or BlueZ. Bolts adds the text to the action itself, so your config never gets it. Enter submits the field, unless the arrow keys or Tab chose a button. A button with `submit` set to the field's ID does the same.

```luau
local net = state.network
local prompt = if net then net.prompt else nil
if prompt then
    table.insert(rows, bolts.text(prompt.error or `Password for {prompt.ssid}`))
    table.insert(rows, bolts.row({}, {
        bolts.field("wifi-password", { password = true, action = bolts.action.connect_wifi(prompt.ssid) }),
        bolts.button("Connect", { submit = "wifi-password" }),
        bolts.button("Cancel", { action = bolts.action.cancel_wifi_prompt() }),
    }))
end
```

For a Bluetooth PIN or passkey, use `action = bolts.action.respond_bluetooth(true)` while `state.bluetooth.prompt.kind` is `"Pin"` or `"Passkey"`.

- A field takes only these actions and `respond_polkit`, which the next section is about. It can't have `on_change` or `on_submit` as well, because those would get the text.
- The button and its field must be on the same surface. The button can't have `action` or `on_click`.
- A field with an action needs an ID. In a list of networks, give each field its own.
- Fields with the same ID share their text, on all surfaces and monitors. If one of them has an action, the others need the same action. This also counts for the ID that Bolts gives a field without one, such as `root.1`, and for the reply field of `bolts.notification(n)`, which is `reply` and the notification's ID.
- While such a field takes the typing, `on_key` doesn't hear of keys that type something. Shortcuts and named keys such as Escape and Left still arrive. If the field goes away or the config is loaded again while someone types, the keys after that can go to `on_key` and to another field.
- The field is emptied when it is submitted, when it or its surface goes away, when the config is loaded again, and when its action changes, for example to another network. That includes getting an action or losing it. A pairing code is also emptied when another device asks, and a password when another Polkit request comes. The field keeps the focus, so what is typed after that is for the new one.
- An empty field isn't submitted. For an open or saved network, use a button with `connect_wifi(ssid)`.
- Without `password = true` the text can be read on screen.

`connect_wifi(ssid)` from a button sets `state.network.prompt` if the network needs a password. The prompt goes away when a password is submitted, and comes back with an `error` if NetworkManager refuses the connection at once. A wrong password often shows only later: the network doesn't connect, and no error comes. `state.bluetooth.prompt` goes away once it is answered. A code that isn't a number up to 999999 rejects a passkey request.

### Polkit

`state.polkit` is set while a program waits for the user to allow something, such as `pkexec`. Return a panel for it, since only a panel can show up by itself.

```luau
-- Above `bolts.run`.
local cookie: string? = nil

-- In the view.
local p = state.polkit
cookie = if p then p.cookie else nil
if p then
    table.insert(surfaces, bolts.surface({
        id = "polkit",
        place = "panel",
        width = 360,
        body = bolts.col({ gap = 8, pad = 16 }, {
            bolts.text(p.message),
            bolts.text(if p.checking then "Checking" else p.error or `Password for {p.user}`),
            bolts.field("polkit-password", { password = true, action = bolts.action.respond_polkit(p.cookie, true) }),
            bolts.row({ gap = 8 }, {
                bolts.button("Authenticate", { submit = "polkit-password" }),
                bolts.button("Cancel", { action = bolts.action.respond_polkit(p.cookie, false) }),
            }),
        }),
    }))
end

-- In the events of `bolts.run`.
on_key = function(e: bolts.KeyEvent): bolts.ActionResult
    return if e.key == "Escape" and cookie then bolts.action.respond_polkit(cookie, false) else nil
end,
```

- `user` is the login name whose password is asked for. That is the user who is logged in if they may allow it, or else the first user who may.
- `checking` is true while Polkit checks a password. Another one doesn't count until that is done.
- After a wrong password `error` is set, and the same request goes on with the same `cookie`. What was typed meanwhile stays. After the right one `state.polkit` goes away.
- `respond_polkit(cookie, true)` only works on a field. From a button or a callback it is an error, because there is no password. `respond_polkit(cookie, false)` cancels from anywhere, such as `on_dismiss` if you show the request in an overlay. It also works during a check, and the program is told at once.
- An answer with the `cookie` of a request that is over or was replaced does nothing.
- Enter sends the password from its field. It never presses a button for the request that nobody chose.

Requests only come with `services.polkit_agent = true` in `settings.toml`. **Turn that on only if your config shows `state.polkit`.** Bolts can't tell whether a prompt is on the screen. A request that gets no answer for 60 seconds is cancelled, the program is told so, and Bolts writes a line to stderr. Each password that is sent gives it 60 seconds more.

## Pictures and cards

`bolts.picture(picture, size, opts?)` shows a host picture, such as a notification's
`icon`. An ID of zero takes no room unless the style sets dimensions.
`bolts.picture_file(path, size, opts?)` requests a local PNG or JPEG by absolute
path. It reserves a square even before the file loads, and padding adds to it.
Set `width` or `height` to override either outer dimension. Both widgets take an
`id`, `style` and `events`, or the usual flat style and event options.

Use `bg` as a fallback and keep requesting the file while its ID is zero.
`state.file_pictures` lists each requested path once. Its `picture.id` is zero
both while loading and if the file is missing or cannot be decoded. Only the
first 64 distinct absolute paths of at most 4096 bytes count. Relative paths,
paths containing NUL and paths outside those limits leave an empty slot and
have no entry. Preview loads the requested files and renders again with the
result in `state.file_pictures`.

```luau
bolts.card({ tone = "accent", radius = 12, pad = 8, tooltip = "Album" }, {
    bolts.picture_file("/home/ada/cover.jpg", 64, { bg = "#334455" }),
    bolts.text("Now playing"),
})
```

A card accepts container options and a `tone` for its edge. Style applies to
the frame. Children can go in `opts.children` or the second argument.

## Sliders

`bolts.slider` takes `max`, `step` and a style. Without them it looks and works as it always did.

```luau
local function hex(n: number): string
    local c = state.theme.colors[n]
    return string.format("#%02x%02x%02x", c.red, c.green, c.blue)
end
local sink = state.audio.sink
if sink then
    table.insert(rows, bolts.slider({
        node_id = sink.id, value = sink.volume, max = 100, step = 1,
        height = 16, radius = 5, pad_x = 0,
        bg = hex(3), fg = if sink.muted then hex(4) else hex(15),
    }))
end
```

| Option | Without it | |
| --- | --- | --- |
| `max` | 150, or 100 for brightness | Where the slider is full. A whole number from 1 to the default |
| `step` | 5 | What one turn of the wheel changes, up to `max`. A whole number from 1 to `max`. Presses and drags give whole percents |
| `height` | 6 | Of the track. The pointer hits at least 18 pixels |
| `radius`, `radii` | 3 | Of the track and of both ends of the fill |
| `fg`, `bg` | The accent and `base02` | The fill and the track. A parent's `fg` has no effect |
| `pad_x` | 8 | Room on each side of the track. With 0, the ends of the widget are 0 and `max` |
| `width` | All the room there is | With the padding |

`pad`, `margin` and `opacity` work as elsewhere. You can also put these options in `style`. What else a style has doesn't count. A wrong number is an error with the path of the widget.

A volume can be above `max`, for example after another program set it. The slider is then full, and Bolts leaves the volume alone until someone uses the slider. Scrolling up does nothing. Scrolling down goes from the real volume, so 120 % becomes 119 % with a step of 1. Bolts sees no more than 150 %, so a volume above that goes down from 150 %. A press or a drag sets what is under the pointer, `max` at most.

In a `row` with a style, a slider needs a `width`, because such a row is only as wide as what is in it. [`examples/luau-sliders`](../examples/luau-sliders/shell.luau) shows several looks.

## Notifications

With `services.notifications` enabled, pass an entry from `state.notifications`
to `bolts.notification(n)` to show its native card, choices and reply field.
For a custom title, clone the entry with `table.clone(n)` and change `title`
before passing it in.

Use the first `state.notification_seq` you see as your baseline. Its increase
since the previous render counts new arrivals, including replacements and
bursts between renders. During do not disturb only critical arrivals count.
Closing, expiry, actions, replies and toggling do not disturb leave the count
unchanged. It survives config reloads and session bus reconnects and starts
at zero when the shell starts.

## Drawing colors

On `bars`, `ring`, `sparkline`, and panel `progress`, set `fg` to override `tone`.
A parent's `fg` has no effect. Set `bg` to change the track from `base02`.
On a sparkline, `bg` fills the box. Use `opacity` to fade both colors.

You can also put these fields in `style`. Set `size` on a ring and `width` and `height` directly on bars or a sparkline.
Drawings ignore dimensions inside `style`. Progress fills the available width.

Luau counts from 1, so `base0E` is the fifteenth color. Read it on each render to follow theme changes.

```luau
local c = state.theme.colors[15]
local mauve = string.format("#%02x%02x%02x", c.red, c.green, c.blue)
local visualizer = bolts.bars(samples, { width = 96, height = 24, centered = true, fg = mauve })
```
