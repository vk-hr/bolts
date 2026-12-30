--!strict

export type Color = {
	red: number,
	green: number,
	blue: number,
}

export type Theme = {
	colors: { Color },
	font: string?,
	font_size: number,
	icons: string?,
}

export type Output = {
	name: string,
	width: number,
	height: number,
}

export type Workspace = {
	id: number,
	index: number,
	name: string?,
	output: string?,
	active: boolean,
	focused: boolean,
	urgent: boolean,
}

export type Window = {
	title: string,
	app: string,
}

export type Clock = {
	unix: number,
	offset: number,
}

export type Battery = {
	percent: number,
	charge: string,
	minutes: number?,
}

export type AudioNode = {
	id: number,
	name: string,
	description: string,
	volume: number,
	muted: boolean,
	default: boolean,
	peak: number,
}

export type Audio = {
	sink: AudioNode?,
	source: AudioNode?,
	sinks: { AudioNode },
	sources: { AudioNode },
}

export type Brightness = {
	percent: number,
	max: number,
	device: string,
}

export type CpuUsage = {
	percent: number,
}

export type MemoryUsage = {
	percent: number,
	used_bytes: number,
	total_bytes: number,
	available_bytes: number,
}

export type DiskUsage = {
	percent: number,
	used_bytes: number,
	total_bytes: number,
	available_bytes: number,
}

export type System = {
	cpu: CpuUsage?,
	memory: MemoryUsage?,
	disk: DiskUsage?,
}

export type State = {
	outputs: { Output },
	workspaces: { Workspace },
	window: Window?,
	battery: Battery?,
	audio: Audio,
	brightness: Brightness?,
	system: System,
	dnd: boolean,
	idle_inhibited: boolean,
	clock: Clock,
	theme: Theme,
}

export type Margins = {
	top: number?,
	right: number?,
	bottom: number?,
	left: number?,
}

export type Rect = {
	x: number,
	y: number,
	width: number,
	height: number,
}

export type CornerRadii = { tl: number?, tr: number?, br: number?, bl: number? }

export type Style = {
	pad: number?,
	margin: number?,
	width: number?,
	height: number?,
	gap: number?,
	align: string?,
	radius: number?,
	radii: CornerRadii?,
	bg: string?,
	hover_bg: string?,
	fg: string?,
	border: string?,
	opacity: number?,
	clip: boolean?,
	font: string?,
	font_size: number?,
	font_weight: string?,
	animate_ms: number?,
}

export type Action = {
	kind: string,
	id: string?,
	num_id: number?,
	node: number?,
	percent: number?,
	delta: number?,
	enabled: boolean?,
	command: { string }?,
	target: string?,
	payload: string?,
	item: string?,
	player: string?,
	seconds: number?,
	dispatcher: string?,
	args: string?,
}

export type ActionResult = Action | { Action } | nil
export type Callback = (arg: string) -> ActionResult

export type IpcEvent = { target: string, payload: string }
export type IpcReply = { ok: boolean, data: string }
export type KeyEvent = { surface: string, sym: number, text: string, shift: boolean, ctrl: boolean, alt: boolean }
export type DismissEvent = { surface: string }
-- Pass these as the second argument to run. Surface names are the native IDs
-- (for example eDP-1:overlay:launcher). Key events precede native editing and
-- navigation. Use field.on_submit for Enter to avoid handling it twice.
export type Handlers = {
	on_ipc: ((event: IpcEvent) -> ActionResult)?,
	on_ipc_call: ((event: IpcEvent) -> IpcReply)?,
	on_key: ((event: KeyEvent) -> ActionResult)?,
	on_dismiss: ((event: DismissEvent) -> ActionResult)?,
}

export type Events = {
	on_click: Callback?,
	on_right: Callback?,
	on_middle: Callback?,
	on_scroll: Callback?,
	on_scroll_up: Callback?,
	on_scroll_down: Callback?,
	on_enter: Callback?,
	on_leave: Callback?,
	tooltip: string?,
}

export type PathCmd = {
	op: string,
	x: number?,
	y: number?,
	ax: number?,
	ay: number?,
	bx: number?,
	by: number?,
}

export type Node = {
	kind: string,
	id: string?,
	style: Style?,
	events: Events?,
	children: { Node }?,
	text: string?,
	tone: string?,
	value: number?,
	max: number?,
	size: number?,
	cols: { string }?,
	width: number?,
	height: number?,
	max_height: number?,
	points: { number }?,
	format: string?,
	placeholder: string?,
	password: boolean?,
	on_change: Callback?,
	on_submit: Callback?,
	slider_kind: string?,
	node_id: number?,
	ink: string?,
	cmds: { PathCmd }?,
	action: Action?,
}

export type Surface = {
	id: string,
	output: string?,
	place: string,
	edge: string?,
	corner: string?,
	layer: string?,
	width: number?,
	height: number?,
	margins: Margins?,
	exclusive_zone: (string | number)?,
	focus_grab: boolean?,
	blur: boolean?,
	opacity: number?,
	bg_alpha: number?,
	radius: number?,
	border_width: number?,
	pass_through: boolean?,
	input_regions: { Rect }?,
	body: Node,
}

export type RenderFn = (state: State) -> { Surface }

local _handlers: Handlers = {}
local _render_fn: RenderFn? = nil
local _callbacks: { [number]: Callback } = {}
local _next_cb_id = 0

local function _reg_cb(fn: Callback): number
	_next_cb_id += 1
	_callbacks[_next_cb_id] = fn
	return _next_cb_id
end

local function _is_empty_table(t: { [any]: any }): boolean
	return next(t) == nil
end

local function _serialize_events(ev: Events?): { [string]: any }?
	if ev == nil then
		return nil
	end
	local out: { [string]: any } = {}
	if ev.on_click ~= nil then
		out.on_click = _reg_cb(ev.on_click)
	end
	if ev.on_right ~= nil then
		out.on_right = _reg_cb(ev.on_right)
	end
	if ev.on_middle ~= nil then
		out.on_middle = _reg_cb(ev.on_middle)
	end
	if ev.on_scroll ~= nil then
		local scroll_fn = ev.on_scroll
		out.on_scroll = _reg_cb(scroll_fn)
		if ev.on_scroll_up == nil then
			out.on_scroll_up = _reg_cb(function(_arg: string): ActionResult
				return scroll_fn("up")
			end)
		end
		if ev.on_scroll_down == nil then
			out.on_scroll_down = _reg_cb(function(_arg: string): ActionResult
				return scroll_fn("down")
			end)
		end
	end
	if ev.on_scroll_up ~= nil then
		out.on_scroll_up = _reg_cb(ev.on_scroll_up)
	end
	if ev.on_scroll_down ~= nil then
		out.on_scroll_down = _reg_cb(ev.on_scroll_down)
	end
	if ev.on_enter ~= nil then
		out.on_enter = _reg_cb(ev.on_enter)
	end
	if ev.on_leave ~= nil then
		out.on_leave = _reg_cb(ev.on_leave)
	end
	if ev.tooltip ~= nil then
		out.tooltip = ev.tooltip
	end
	if _is_empty_table(out) then
		return nil
	end
	return out
end

local function _serialize_style(st: Style?): Style?
	if st == nil or _is_empty_table(st :: any) then
		return nil
	end
	return st
end

local function _serialize_margins(m: Margins?): Margins?
	if m == nil or _is_empty_table(m :: any) then
		return nil
	end
	return m
end

local function _serialize_node(node: Node): { [string]: any }
	local out: { [string]: any } = {
		kind = node.kind,
		id = node.id,
		style = _serialize_style(node.style),
		events = _serialize_events(node.events),
		text = node.text,
		tone = node.tone,
		value = node.value,
		max = node.max,
		size = node.size,
		cols = node.cols,
		width = node.width,
		height = node.height,
		max_height = node.max_height,
		points = node.points,
		format = node.format,
		placeholder = node.placeholder,
		password = node.password,
		on_change = if node.on_change then _reg_cb(node.on_change) else nil,
		on_submit = if node.on_submit then _reg_cb(node.on_submit) else nil,
		slider_kind = node.slider_kind,
		node_id = node.node_id,
		ink = node.ink,
		cmds = node.cmds,
		action = node.action,
	}
	if node.children ~= nil then
		local kids: { { [string]: any } } = {}
		for i, child in ipairs(node.children) do
			kids[i] = _serialize_node(child)
		end
		out.children = kids
	end
	return out
end

local function _serialize_surface(s: Surface): { [string]: any }
	local ez: string? = nil
	if type(s.exclusive_zone) == "number" then
		ez = "size:" .. tostring(math.floor(s.exclusive_zone :: number))
	elseif type(s.exclusive_zone) == "string" then
		ez = s.exclusive_zone :: string
	end
	return {
		id = s.id,
		output = s.output,
		place = s.place,
		edge = s.edge,
		corner = s.corner,
		layer = s.layer,
		width = s.width,
		height = s.height,
		margins = _serialize_margins(s.margins),
		exclusive_zone = ez,
		focus_grab = s.focus_grab,
		blur = s.blur,
		opacity = s.opacity,
		bg_alpha = s.bg_alpha,
		radius = s.radius,
		border_width = s.border_width,
		pass_through = s.pass_through,
		input_regions = s.input_regions,
		body = _serialize_node(s.body),
	}
end

local bolts = {}

bolts.action = {
	focus_workspace = function(id: number): Action
		return { kind = "focus_workspace", num_id = id }
	end,
	step_volume = function(delta: number): Action
		return { kind = "step_volume", delta = delta }
	end,
	set_volume = function(percent: number, node: number?): Action
		return { kind = "set_volume", percent = percent, node = node }
	end,
	toggle_mute = function(node: number?): Action
		return { kind = "toggle_mute", node = node }
	end,
	step_brightness = function(delta: number): Action
		return { kind = "step_brightness", delta = delta }
	end,
	set_brightness = function(percent: number): Action
		return { kind = "set_brightness", percent = percent }
	end,
	toggle_overlay = function(id: string): Action
		return { kind = "toggle_overlay", id = id }
	end,
	set_dnd = function(enabled: boolean): Action
		return { kind = "set_dnd", enabled = enabled }
	end,
	toggle_dnd = function(): Action
		return { kind = "toggle_dnd" }
	end,
	lock = function(): Action
		return { kind = "lock" }
	end,
	launch = function(id: string): Action
		return { kind = "launch", id = id }
	end,
	spawn = function(command: { string }): Action
		return { kind = "spawn", command = command }
	end,
	clear_clipboard = function(): Action
		return { kind = "clear_clipboard" }
	end,
	activate_tray = function(item: string): Action
		return { kind = "activate_tray", item = item }
	end,
	emit = function(target: string, payload: string?): Action
		return { kind = "emit", target = target, payload = payload }
	end,
}

function bolts.surface(s: Surface): Surface
	return s
end

function bolts.box(opts: { id: string?, style: Style?, events: Events?, children: { Node }? }): Node
	return {
		kind = "box",
		id = opts.id,
		style = opts.style,
		events = opts.events,
		children = opts.children,
	}
end

function bolts.row(opts: { id: string?, style: Style?, events: Events?, children: { Node }? }): Node
	return {
		kind = "row",
		id = opts.id,
		style = opts.style,
		events = opts.events,
		children = opts.children,
	}
end

function bolts.col(opts: { id: string?, style: Style?, events: Events?, children: { Node }? }): Node
	return {
		kind = "col",
		id = opts.id,
		style = opts.style,
		events = opts.events,
		children = opts.children,
	}
end

function bolts.stack(opts: { id: string?, style: Style?, events: Events?, children: { Node }? }): Node
	return {
		kind = "stack",
		id = opts.id,
		style = opts.style,
		events = opts.events,
		children = opts.children,
	}
end

bolts.overlay = bolts.stack

function bolts.grid(opts: { id: string?, cols: { string }, style: Style?, events: Events?, children: { Node }? }): Node
	return {
		kind = "grid",
		id = opts.id,
		cols = opts.cols,
		style = opts.style,
		events = opts.events,
		children = opts.children,
	}
end

function bolts.scroll(opts: { id: string?, max_height: number?, style: Style?, events: Events?, children: { Node }? }): Node
	return {
		kind = "scroll",
		id = opts.id,
		max_height = opts.max_height,
		style = opts.style,
		events = opts.events,
		children = opts.children,
	}
end

function bolts.spacer(): Node
	return { kind = "spacer" }
end

export type TextOpts = { id: string?, tone: string?, style: Style?, events: Events? }
export type ButtonOpts = { id: string?, tone: string?, style: Style?, events: Events?, action: Action?, on_click: Callback? }
export type ProgressOpts = { id: string?, tone: string?, style: Style? }
export type RingOpts = { id: string?, size: number?, tone: string?, style: Style? }
export type SeriesOpts = { id: string?, width: number?, height: number?, tone: string? }
-- Both callbacks receive the full committed buffer. Enter with on_submit
-- skips the default button activation. IME preedit does not trigger on_change.
export type FieldOpts = { placeholder: string?, password: boolean?, on_change: Callback?, on_submit: Callback? }
export type IdOpts = { id: string? }

function bolts.text(text: string, opts: TextOpts?): Node
	local o: TextOpts = opts or {}
	return {
		kind = "text",
		id = o.id,
		text = text,
		tone = o.tone,
		style = o.style,
		events = o.events,
	}
end

function bolts.button(text: string, opts: ButtonOpts?): Node
	local o: ButtonOpts = opts or {}
	local ev: Events? = o.events
	local click_cb = o.on_click
	if click_cb ~= nil then
		local merged: Events = if ev ~= nil then table.clone(ev) else {}
		merged.on_click = click_cb
		ev = merged
	end
	return {
		kind = "button",
		id = o.id,
		text = text,
		tone = o.tone,
		style = o.style,
		events = ev,
		action = o.action,
	}
end

function bolts.separator(): Node
	return { kind = "separator" }
end

function bolts.progress(value: number, opts: ProgressOpts?): Node
	local o: ProgressOpts = opts or {}
	return {
		kind = "progress",
		id = o.id,
		value = value,
		tone = o.tone,
		style = o.style,
	}
end

function bolts.ring(value: number, opts: RingOpts?): Node
	local o: RingOpts = opts or {}
	return {
		kind = "ring",
		id = o.id,
		value = value,
		size = o.size,
		tone = o.tone,
		style = o.style,
	}
end

function bolts.sparkline(points: { number }, opts: SeriesOpts?): Node
	local o: SeriesOpts = opts or {}
	return {
		kind = "sparkline",
		id = o.id,
		points = points,
		width = o.width,
		height = o.height,
		tone = o.tone,
	}
end

function bolts.bars(points: { number }, opts: SeriesOpts?): Node
	local o: SeriesOpts = opts or {}
	return {
		kind = "bars",
		id = o.id,
		points = points,
		width = o.width,
		height = o.height,
		tone = o.tone,
	}
end

function bolts.slider(opts: { id: string?, slider_kind: string?, node_id: number?, value: number?, max: number? }): Node
	return {
		kind = "slider",
		id = opts.id,
		slider_kind = opts.slider_kind,
		node_id = opts.node_id,
		value = opts.value,
		max = opts.max,
	}
end

function bolts.field(id: string, opts: FieldOpts?): Node
	local o: FieldOpts = opts or {}
	return {
		kind = "field",
		id = id,
		placeholder = o.placeholder,
		password = o.password,
		on_change = o.on_change,
		on_submit = o.on_submit,
	}
end

function bolts.workspaces(opts: IdOpts?): Node
	local o: IdOpts = opts or {}
	return { kind = "workspaces", id = o.id }
end

function bolts.title(opts: IdOpts?): Node
	local o: IdOpts = opts or {}
	return { kind = "title", id = o.id }
end

function bolts.clock(format: string?, opts: TextOpts?): Node
	local o: TextOpts = opts or {}
	return {
		kind = "clock",
		id = o.id,
		format = format,
		tone = o.tone,
		style = o.style,
		events = o.events,
	}
end

function bolts.tray(opts: IdOpts?): Node
	local o: IdOpts = opts or {}
	return { kind = "tray", id = o.id }
end

function bolts.path(ink: string, cmds: { PathCmd }, opts: IdOpts?): Node
	local o: IdOpts = opts or {}
	return { kind = "path", id = o.id, ink = ink, cmds = cmds }
end

function bolts.run(fn: RenderFn, handlers: Handlers?)
	_handlers = handlers or {}
	_render_fn = fn
end

function bolts.__render(state: State): { { [string]: any } }
	table.clear(_callbacks)
	_next_cb_id = 0
	if _render_fn == nil then
		return {}
	end
	local surfaces = _render_fn(state)
	local out: { { [string]: any } } = {}
	for i, s in ipairs(surfaces) do
		out[i] = _serialize_surface(s)
	end
	return out
end

type Request = {
	id: number,
	arg: string,
	ipc: IpcEvent?,
	call: IpcEvent?,
	key: KeyEvent?,
	dismiss: DismissEvent?,
}

function bolts.__dispatch(req: Request): { Action } | IpcReply | nil
	local res: ActionResult = nil
	if req.call then
		local fn = _handlers.on_ipc_call
		if fn then return fn(req.call) end
		return { ok = false, data = "Unhandled IPC call: " .. req.call.target }
	elseif req.ipc then
		local fn = _handlers.on_ipc
		if fn then res = fn(req.ipc) end
	elseif req.key then
		local fn = _handlers.on_key
		if not fn then return nil end
		res = fn(req.key)
	elseif req.dismiss then
		local fn = _handlers.on_dismiss
		if not fn then return nil end
		res = fn(req.dismiss)
	else
		local cb = _callbacks[req.id]
		if cb then res = cb(req.arg) end
	end
	if res == nil then
		return {}
	end
	if type((res :: any).kind) == "string" then
		return { res :: Action }
	end
	return res :: { Action }
end

return bolts
