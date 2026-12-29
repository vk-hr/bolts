--!strict
local bolts = require("./bolts")
local widgets = require("./widgets")

local panel_open = false
local clicks = 0

bolts.run(function(state: bolts.State): { bolts.Surface }
	local title_text = if state.window ~= nil then state.window.title else "Desktop"

	local surfaces: { bolts.Surface } = {
		bolts.surface({
			id = "top-bar",
			place = "bar",
			edge = "top",
			height = 34,
			exclusive_zone = 34,
			margins = { top = 4, right = 8, bottom = 0, left = 8 },
			radius = 12,
			blur = true,
			bg_alpha = 0.85,
			body = bolts.row({
				id = "bar-root",
				style = { gap = 8, pad = 4 },
				children = {
					bolts.workspaces({ id = "ws" }),
					bolts.text(title_text, { id = "title", style = { pad = 4 } }),
					bolts.spacer(),
					widgets.volume_pill(state),
					bolts.button(if panel_open then "Hide Panel" else "Panel", {
						id = "panel-toggle",
						on_click = function(_arg: string): bolts.ActionResult
							panel_open = not panel_open
							return nil
						end,
					}),
					bolts.clock("%H:%M", { id = "clock", tone = "accent" }),
					bolts.tray({ id = "tray" }),
				},
			}),
		}),
	}

	if panel_open then
		table.insert(
			surfaces,
			widgets.quick_panel(
				state,
				clicks,
				function()
					clicks += 1
				end,
				function()
					panel_open = false
				end
			)
		)
	end

	return surfaces
end)
