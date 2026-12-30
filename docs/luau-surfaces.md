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

## Attached sheets and dismissal

Set `anchor` to `"left"`, `"right"`, `"top"` or `"bottom"` on a panel, attached surface or overlay. This centers the sheet along the selected edge, overriding corner placement. For `place = "attached"`, the fallback is `edge`, then `"top"`. Margins and `exclusive_zone` still apply.

```luau
bolts.surface({
    id = "dashboard", place = "panel", anchor = "left", width = 360,
    margins = { top = 40, left = 4, bottom = 8 }, exclusive_zone = "ignore",
    radius = 16, border_width = 0, body = bolts.text("Dashboard"),
})
```

Panels remain visible while returned by the render function. Remove a panel in your own close handler. For host-managed dismissal, always declare a `place = "overlay"` surface, then return `bolts.action.toggle_overlay(id)` from a callback. Escape closes the overlay after any popup. With `focus_grab = true` and pointer input enabled, an outside press is consumed and closes the overlay. A grab on a panel depends on compositor support and leaves visibility under config control. `inhibit_shortcuts = true` separately requests compositor shortcut inhibition.
