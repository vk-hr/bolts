--!strict
-- Every way to style a slider. To look at it:
-- bolts preview --config examples/luau-sliders --width 360 --height 420 --scale 1.5 --output sliders.png
local bolts = require("@bolts")

local function row(label: string, slider: bolts.Node): bolts.Node
	return bolts.grid({ cols = { "auto", "fill" }, gap = 8 }, { bolts.text(label, { width = 96 }), slider })
end

bolts.run(function(state: bolts.State): { bolts.Surface }
	local function hex(n: number): string
		local c = state.theme.colors[n]
		return string.format("#%02x%02x%02x", c.red, c.green, c.blue)
	end
	local function volume(value: number, fg: string): bolts.Node
		return bolts.slider({
			value = value, max = 100, step = 1, height = 16, radius = 5, pad_x = 0, bg = hex(3), fg = fg,
		})
	end
	local mauve, muted = hex(15), hex(4)
	local rows = {
		row("Default", bolts.slider({ value = 62 })),
		row("Brightness", bolts.slider({ slider_kind = "brightness", value = 62 })),
		row("max = 100", bolts.slider({ value = 62, max = 100 })),
		row("10 px high", bolts.slider({ value = 62, max = 100, height = 10, radius = 5 })),
		row("Muted", volume(62, muted)),
	}
	for _, value in { 0, 1, 2, 5, 10, 62, 99, 100, 120 } do
		table.insert(rows, row(`{value} %`, volume(value, mauve)))
	end
	return { bolts.surface({ id = "sliders", place = "panel", width = 340, body = bolts.col({ gap = 4 }, rows) }) }
end)
