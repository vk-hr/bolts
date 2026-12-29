--!strict
local bolts = require("./bolts")

local widgets = {}

function widgets.volume_pill(state: bolts.State): bolts.Node
	local label = "Vol —"
	local tone: string = "muted"
	local level = 0
	if state.audio.sink ~= nil then
		if state.audio.sink.muted then
			label = "Muted"
			tone = "muted"
		else
			label = "Vol " .. tostring(state.audio.sink.volume) .. "%"
			tone = "normal"
			level = math.clamp(state.audio.sink.volume / 100, 0, 1)
		end
	end

	return bolts.box({
		id = "vol-pill",
		style = { bg = "#313244", radius = 10, pad = 4, gap = 6 },
		events = {
			on_scroll = function(dir: string): bolts.ActionResult
				return bolts.action.step_volume(if dir == "up" then 5 else -5)
			end,
			tooltip = "Click to mute, scroll to adjust volume",
		},
		children = {
			bolts.ring(level, { id = "vol-ring", size = 16, tone = "accent" }),
			bolts.button(label, {
				id = "vol-btn",
				tone = tone,
				on_click = function(_arg: string): bolts.ActionResult
					return bolts.action.toggle_mute()
				end,
			}),
		},
	})
end

function widgets.quick_panel(state: bolts.State, clicks: number, on_bump: () -> (), on_close: () -> ()): bolts.Surface
	local battery_row: bolts.Node = if state.battery ~= nil
		then bolts.row({
			style = { gap = 8 },
			children = {
				bolts.text("Battery " .. tostring(state.battery.percent) .. "%"),
				bolts.progress(math.clamp(state.battery.percent / 100, 0, 1), { tone = "accent" }),
			},
		})
		else bolts.text("On AC power", { tone = "muted" })

	return bolts.surface({
		id = "quick-panel",
		place = "panel",
		corner = "top_right",
		width = 300,
		blur = true,
		radius = 14,
		border_width = 1,
		body = bolts.col({
			id = "panel-body",
			style = { gap = 10, pad = 12 },
			children = {
				bolts.row({
					children = {
						bolts.text("Quick Controls", { tone = "accent" }),
						bolts.spacer(),
						bolts.button("Close", {
							id = "panel-close",
							on_click = function(_arg: string): bolts.ActionResult
								on_close()
								return nil
							end,
						}),
					},
				}),
				bolts.separator(),
				battery_row,
				bolts.row({
					style = { gap = 8 },
					children = {
						bolts.button(if state.dnd then "DND: On" else "DND: Off", {
							id = "dnd-toggle",
							on_click = function(_arg: string): bolts.ActionResult
								return bolts.action.toggle_dnd()
							end,
						}),
						bolts.button("Clicks: " .. tostring(clicks), {
							id = "click-counter",
							on_click = function(_arg: string): bolts.ActionResult
								on_bump()
								return bolts.action.emit("counter", tostring(clicks + 1))
							end,
						}),
					},
				}),
			},
		}),
	})
end

return widgets
