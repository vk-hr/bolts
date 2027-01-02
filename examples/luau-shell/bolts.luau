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

export type PreviewTarget = { Output: { name: string }?, Toplevel: { id: string }? }

export type Preview = {
	target: PreviewTarget,
	picture: Picture,
	width: number,
	height: number,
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

export type Toplevel = {
	id: string,
	title: string,
	app: string,
	focused: boolean,
	maximized: boolean,
	minimized: boolean,
	fullscreen: boolean,
	output: string?,
	workspace: number?,
	floating: boolean,
	pinned: boolean,
	xwayland: boolean,
	pid: number?,
	x: number?,
	y: number?,
	width: number?,
	height: number?,
}

export type ChargeThreshold = {
	enabled: boolean,
	start: number?,
	["end"]: number?,
}

export type PowerDevice = {
	id: string,
	name: string,
	kind: string,
	percent: number,
	charge: Charge,
	charge_threshold: ChargeThreshold?,
}

export type PowerProfile = "PowerSaver" | "Balanced" | "Performance"

export type PowerProfiles = {
	active: PowerProfile,
	available: { PowerProfile },
	degraded: string?,
}

export type Picture = {
	id: number,
}

export type FilePicture = {
	path: string,
	picture: Picture,
}

export type Charge = "Charging" | "Discharging" | "Full" | "Waiting"

export type Battery = {
	percent: number,
	charge: Charge,
	minutes: number?,
}

export type Playback = "Playing" | "Paused" | "Stopped"

export type LoopStatus = "Off" | "Track" | "Playlist"

export type Player = {
	id: string,
	name: string,
	playback: Playback,
	title: string,
	artist: string,
	album: string,
	cover: Picture,
	can_play: boolean,
	can_next: boolean,
	can_previous: boolean,
	position: number,
	length: number?,
	can_seek: boolean,
	volume: number?,
	shuffle: boolean?,
	loop_status: LoopStatus?,
	can_raise: boolean,
	can_quit: boolean,
}

export type Urgency = "Low" | "Normal" | "Critical"

export type Notification = {
	id: number,
	app: string,
	title: string,
	body: string,
	icon: Picture,
	urgency: Urgency,
	choices: { Choice },
	clickable: boolean,
	unix: number,
	toast: boolean,
	can_reply: boolean,
	reply_placeholder: string,
	resident: boolean,
	transient: boolean,
	timeout_ms: number?,
}

export type Choice = {
	key: string,
	label: string,
}

export type TrayItem = {
	id: string,
	title: string,
	icon: Picture,
	urgent: boolean,
	only_menu: boolean,
	has_menu: boolean,
	menu: { MenuItem },
}

export type MenuItem = {
	id: number,
	label: string,
	enabled: boolean,
	separator: boolean,
	checked: boolean?,
	icon: Picture,
	children: { MenuItem },
}

export type Audio = {
	sink: AudioNode?,
	source: AudioNode?,
	sinks: { AudioNode },
	sources: { AudioNode },
	streams: { AudioStream },
	links: { AudioLink },
	devices: { AudioDevice },
}

export type AudioLink = {
	id: number,
	output_node: number,
	input_node: number,
}

export type AudioNode = {
	id: number,
	name: string,
	description: string,
	volume: number,
	muted: boolean,
	default: boolean,
	peak: number,
	channel_volumes: { number },
	balance: number,
	device_id: number?,
}

export type AudioDevice = {
	id: number,
	name: string,
	description: string,
	profiles: { AudioProfile },
	ports: { AudioPort },
}

export type AudioProfile = {
	index: number,
	name: string,
	description: string,
	available: boolean,
	active: boolean,
}

export type AudioDirection = "Output" | "Input"

export type AudioPort = {
	index: number,
	card_device: number,
	direction: AudioDirection,
	name: string,
	description: string,
	available: boolean,
	active: boolean,
}

export type AudioStream = {
	id: number,
	name: string,
	app: string,
	volume: number,
	muted: boolean,
	channel_volumes: { number },
	balance: number,
	peak: number,
}

export type NetKind = "Wifi" | "Ethernet" | "Vpn" | "Other"

export type ActiveNet = {
	id: string,
	name: string,
	kind: NetKind,
	strength: number?,
	uuid: string,
	device: string,
	ipv4: string?,
	ipv6: string?,
	gateway: string?,
	frequency: number?,
	speed_mbps: number?,
	hotspot: boolean,
	vpn_banner: string?,
}

export type WiredDevice = {
	device: string,
	carrier: boolean,
	speed_mbps: number?,
}

export type SavedNet = {
	uuid: string,
	name: string,
	kind: NetKind,
}

export type WifiNet = {
	ssid: string,
	strength: number,
	secured: boolean,
	connected: boolean,
	saved: boolean,
	frequency: number,
}

export type WifiPrompt = {
	ssid: string,
	error: string?,
}

export type Network = {
	enabled: boolean,
	wifi_enabled: boolean,
	scanning: boolean,
	active: { ActiveNet },
	wifi: { WifiNet },
	prompt: WifiPrompt?,
	wired: { WiredDevice },
	saved: { SavedNet },
	error: string?,
}

export type WifiBand = "Ghz2" | "Ghz5"

export type BtPromptKind = "Confirm" | "Pin" | "Passkey" | "Authorize"

export type BtPrompt = {
	address: string,
	name: string,
	kind: BtPromptKind,
}

export type BtDevice = {
	address: string,
	name: string,
	icon: Picture,
	connected: boolean,
	paired: boolean,
	trusted: boolean,
	battery: number?,
}

export type Bluetooth = {
	available: boolean,
	powered: boolean,
	discovering: boolean,
	devices: { BtDevice },
	prompt: BtPrompt?,
}

export type Brightness = {
	percent: number,
	max: number,
	device: string,
}

export type System = {
	cpu: CpuUsage?,
	memory: MemoryUsage?,
	disk: DiskUsage?,
	cpu_temp_c: number?,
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

export type App = {
	id: string,
	name: string,
	comment: string,
	icon: Picture,
	keywords: { string },
	terminal: boolean,
}

export type ClipboardEntry = {
	id: number,
	text: string,
}

export type OsdKind = "Volume" | "Mic" | "Brightness"

export type Osd = {
	kind: OsdKind,
	label: string,
	percent: number,
	muted: boolean,
}

export type PolkitPrompt = {
	-- Says which request this is. Pass it to respond_polkit, and use it in button IDs.
	cookie: string,
	action_id: string,
	message: string,
	icon: Picture,
	-- Who must authenticate.
	user: string,
	-- Why the last password didn't work. The request still waits for another one.
	error: string?,
	-- A password is being checked.
	checking: boolean,
}

export type Clock = {
	unix: number,
	offset: number,
}

export type State = {
	outputs: { Output },
	workspaces: { Workspace },
	window: Window?,
	battery: Battery?,
	power_devices: { PowerDevice },
	power_profiles: PowerProfiles?,
	toplevels: { Toplevel },
	players: { Player },
	-- Newest first. Filter by toast for visible popups.
	notifications: { Notification },
	notification_seq: number,
	tray: { TrayItem },
	audio: Audio,
	audio_spectrum: { number },
	network: Network,
	bluetooth: Bluetooth,
	brightness: Brightness?,
	system: System,
	apps: { App },
	clipboard: { ClipboardEntry },
	osd: Osd?,
	polkit: PolkitPrompt?,
	idle_inhibited: boolean,
	previews: { Preview },
	file_pictures: { FilePicture },
	keyboard_layout: string?,
	dnd: boolean,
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

export type Insets = { top: number?, right: number?, bottom: number?, left: number? }

export type BoxStyle = {
	pad: (number | Insets)?,
	pad_x: number?,
	pad_y: number?,
	pad_insets: Insets?,
	margin: (number | Insets)?,
	margin_x: number?,
	margin_y: number?,
	margin_insets: Insets?,
	radius: number?,
	radii: CornerRadii?,
	bg: string?,
	opacity: number?,
}

export type SeparatorStyle = BoxStyle & { width: number?, height: number?, animate_ms: number? }
export type SliderStyle = BoxStyle & { width: number?, height: number?, fg: string? }
export type ProgressStyle = SliderStyle & { animate_ms: number? }
export type DrawingStyle = BoxStyle & { fg: string?, border: string?, animate_ms: number? }
export type PictureStyle = SeparatorStyle & { hover_bg: string?, border: string?, clip: boolean? }
export type TextStyle = ProgressStyle & {
	align: string?,
	hover_bg: string?,
	border: string?,
	font: string?,
	font_size: number?,
	font_weight: string?,
}
export type FieldStyle = TextStyle & { border_width: number? }
export type StackStyle = TextStyle & { clip: boolean? }
export type Style = StackStyle & { gap: number? }

export type ActionKind =
	| "focus_workspace"
	| "spawn"
	| "play_pause"
	| "next_track"
	| "previous_track"
	| "seek"
	| "set_position"
	| "set_player_volume"
	| "set_shuffle"
	| "set_loop_status"
	| "raise_player"
	| "quit_player"
	| "close_notification"
	| "open_notification"
	| "choose_notification"
	| "reply_notification"
	| "set_dnd"
	| "toggle_dnd"
	| "activate_tray"
	| "open_menu"
	| "close_menu"
	| "choose_menu"
	| "set_volume"
	| "step_volume"
	| "toggle_mute"
	| "set_default_sink"
	| "set_default_source"
	| "set_stream_volume"
	| "toggle_stream_mute"
	| "set_channel_volumes"
	| "set_balance"
	| "set_audio_profile"
	| "set_audio_port"
	| "set_wifi_enabled"
	| "scan_wifi"
	| "connect_wifi"
	| "disconnect_net"
	| "connect_saved"
	| "forget_saved"
	| "start_hotspot"
	| "stop_hotspot"
	| "cancel_wifi_prompt"
	| "set_bluetooth_powered"
	| "scan_bluetooth"
	| "connect_bluetooth"
	| "disconnect_bluetooth"
	| "pair_bluetooth"
	| "remove_bluetooth"
	| "respond_bluetooth"
	| "respond_polkit"
	| "set_brightness"
	| "step_brightness"
	| "launch_app"
	| "copy_clipboard"
	| "clear_clipboard"
	| "toggle_overlay"
	| "lock"
	| "set_idle_inhibit"
	| "toggle_idle_inhibit"
	| "set_power_profile"
	| "set_charge_threshold"
	| "suspend"
	| "hibernate"
	| "reboot"
	| "power_off"
	| "focus_toplevel"
	| "close_toplevel"
	| "set_toplevel_minimized"
	| "set_toplevel_maximized"
	| "set_toplevel_fullscreen"
	| "move_toplevel_to_workspace"
	| "hypr_dispatch"
	| "create_audio_link"
	| "remove_audio_link"
	| "emit"
	| "launch"

export type Action = {
	kind: ActionKind,
	num_id: number?,
	command: { string }?,
	player: string?,
	seconds: number?,
	percent: number?,
	shuffle: boolean?,
	status: LoopStatus?,
	key: string?,
	text: string?,
	enabled: boolean?,
	item: string?,
	menu_id: number?,
	node: number?,
	delta: number?,
	percents: { number }?,
	balance: number?,
	device_id: number?,
	profile_index: number?,
	port: number?,
	card_device: number?,
	ssid: string?,
	id: string?,
	uuid: string?,
	band: WifiBand?,
	powered: boolean?,
	active: boolean?,
	address: string?,
	accept: boolean?,
	cookie: string?,
	profile: PowerProfile?,
	device: string?,
	minimized: boolean?,
	maximized: boolean?,
	fullscreen: boolean?,
	workspace: number?,
	dispatcher: string?,
	args: string?,
	output_node: number?,
	input_node: number?,
	target: string?,
	payload: string?,
}

export type IoCmdKind = "exec" | "after" | "every" | "cancel_timer" | "read_file" | "write_file" | "watch_file" | "unwatch_file"
export type IoCmd = {
	kind: IoCmdKind,
	id: string,
	command: { string }?,
	ms: number?,
	path: string?,
	content: string?,
}

export type ActionOrIo = Action | IoCmd
export type ActionResult = Action | IoCmd | { Action } | { IoCmd } | { ActionOrIo } | nil
export type Callback = (arg: string) -> ActionResult

export type IpcEvent = { target: string, payload: string }
export type IpcReply = { ok: boolean, data: string }
export type KeyEvent = { surface: string, sym: number, key: string, text: string, shift: boolean, ctrl: boolean, alt: boolean }
export type DismissEvent = { surface: string }
export type IoEvent = {
	kind: ("started" | "exec" | "timer" | "file_read" | "file_written" | "file_changed"),
	id: string?,
	ok: boolean?,
	code: number?,
	stdout: string?,
	stderr: string?,
	content: string?,
	path: string?,
}
-- Pass these as the second argument to run. Surface names are the native IDs
-- (for example eDP-1:overlay:launcher). Key events precede native editing and
-- navigation. Use field.on_submit for Enter to avoid handling it twice.
export type Handlers = {
	on_ipc: ((event: IpcEvent) -> ActionResult)?,
	on_ipc_call: ((event: IpcEvent) -> IpcReply)?,
	on_key: ((event: KeyEvent) -> ActionResult)?,
	on_dismiss: ((event: DismissEvent) -> ActionResult)?,
	on_io: ((event: IoEvent) -> ActionResult)?,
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
	style: (Style & { border_width: number? })?,
	events: Events?,
	children: { Node }?,
	text: string?,
	tone: string?,
	value: number?,
	max: number?,
	step: number?,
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
	submit: string?,
	slider_kind: string?,
	node_id: number?,
	ink: string?,
	cmds: { PathCmd }?,
	action: Action?,
	wave: boolean?,
	wave_amp: number?,
	stroke_width: number?,
	centered: boolean?,
	picture: Picture?,
	path: string?,
	notification: Notification?,
}

type SurfaceBase = {
	id: string,
	output: string?,
	layer: ("background" | "bottom" | "top" | "overlay")?,
	margins: Margins?,
	exclusive_zone: (string | number)?,
	inhibit_shortcuts: boolean?,
	blur: boolean?,
	opacity: number?,
	bg_alpha: number?,
	pass_through: boolean?,
	body: Node,
}
type Edge = "top" | "bottom" | "left" | "right"
type Corner = "top_left" | "top_right" | "bottom_left" | "bottom_right"
type Focus = { focus_grab: boolean?, input_regions: { Rect }? }
type Bar = SurfaceBase & Focus & {
	place: "bar",
	-- Use height on the top or bottom edge and width on the left or right edge.
	edge: Edge?, height: number?, width: number?,
	transition: { duration_ms: number }?,
	anchor: nil, corner: nil, radius: nil, border_width: nil,
}
type Sheet = SurfaceBase & {
	radius: number?, border_width: number?, height: nil, transition: nil,
}
type Anchored = Sheet & { width: number?, anchor: (Edge | Corner)? }
type Passive = Anchored & { edge: nil, corner: nil, focus_grab: false? }
export type Surface =
	Bar
	| (Sheet & Focus & { place: "background", anchor: nil, width: nil, corner: nil, edge: nil })
	| (Anchored & Focus & { place: "panel", corner: Corner?, edge: nil })
	| (Anchored & Focus & { place: "attached", edge: Edge?, corner: nil })
	| (Anchored & Focus & { place: "overlay", edge: nil, corner: nil })
	| (Passive & { place: "toasts", input_regions: { Rect }? })
	| (Passive & { place: "osd", input_regions: nil })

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

type Keys = { [any]: boolean }
type Unknown = { { path: string, key: string, kind: string } }

local function _keys(names: string): Keys
	local keys: Keys = {}
	for name in string.gmatch(names, "%S+") do keys[name] = true end
	return keys
end

local _style_keys = _keys("pad pad_x pad_y pad_insets margin margin_x margin_y margin_insets width height gap align radius radii bg hover_bg fg border border_width opacity clip font font_size font_weight animate_ms")
local _event_keys = _keys("on_click on_right on_middle on_scroll on_scroll_up on_scroll_down on_enter on_leave tooltip")
local _surface_keys = _keys("id output place edge anchor transition corner layer width height margins exclusive_zone focus_grab inhibit_shortcuts blur opacity bg_alpha radius border_width pass_through input_regions body")
local _side_keys = _keys("top right bottom left")
local _radii_keys = _keys("tl tr br bl")
local _rect_keys = _keys("x y width height")
local _cmd_keys = _keys("op x y ax ay bx by")
local _transition_keys = _keys("duration_ms")
local _interactive_keys = _keys("box row col stack grid scroll card text clock button picture picture_file")

local _options: { [string]: Keys } = {
	box = _keys("id children"),
	row = _keys("id children"),
	col = _keys("id children"),
	stack = _keys("id children"),
	grid = _keys("id children cols"),
	scroll = _keys("id children max_height"),
	card = _keys("id children tone"),
	text = _keys("id tone"),
	clock = _keys("id tone"),
	button = _keys("id tone action submit"),
	separator = _keys(""),
	progress = _keys("id tone"),
	ring = _keys("id size tone wave wave_amp stroke_width"),
	bars = _keys("id width height tone centered"),
	sparkline = _keys("id width height tone"),
	slider = _keys("id slider_kind node_id value max step"),
	field = _keys("placeholder password on_change on_submit action"),
	picture = _keys("id"),
	picture_file = _keys("id"),
	workspaces = _keys("id"),
	tray = _keys("id"),
	title = _keys("id"),
	path = _keys("id"),
	spacer = _keys(""),
	notification = _keys(""),
}
local _positional: { [string]: Keys } = {
	text = _keys("text"),
	clock = _keys("format"),
	button = _keys("text"),
	ring = _keys("value"),
	progress = _keys("value"),
	bars = _keys("points"),
	sparkline = _keys("points"),
	field = _keys("id"),
	picture = _keys("picture size"),
	picture_file = _keys("path size"),
	path = _keys("ink cmds"),
	notification = _keys("notification"),
}

local function _record(unknown: Unknown, path: string, key: any, kind: string)
	table.insert(unknown, { path = path, key = tostring(key), kind = kind })
end

-- Keep diagnostics separate from user keys, even if a config supplies a key named "unknown".
local _diagnostics = {}
local function _widget(node: any, opts: any): Node
	if opts == nil then return node end
	local options = _options[node.kind]
	local interactive = _interactive_keys[node.kind]
	local style: any = if opts.style ~= nil then table.clone(opts.style) else {}
	local events: any = if interactive and opts.events ~= nil then table.clone(opts.events) else {}
	for key, value in pairs(opts) do
		if options[key] then
			if node[key] == nil then node[key] = value end
		elseif _style_keys[key] then
			style[key] = value
		elseif interactive and _event_keys[key] then
			events[key] = value
		elseif key ~= "style" and not (interactive and key == "events") then
			if node[_diagnostics] == nil then node[_diagnostics] = {} end
			_record(node[_diagnostics], "", key, "option")
		end
	end
	if next(style) ~= nil then node.style = style end
	if next(events) ~= nil then node.events = events end
	return node
end

local function _fields(t: any, keys: Keys, unknown: Unknown, path: string, kind: string): any
	if type(t) ~= "table" then return t end
	local out: { [any]: any } = {}
	for k, value in pairs(t) do
		if keys[k] then out[k] = value else _record(unknown, path, k, kind) end
	end
	return out
end

local function _records(items: any, keys: Keys, unknown: Unknown, path: string, kind: string): any
	if items == nil then return nil end
	local out = {}
	for i, item in ipairs(items) do
		out[i] = _fields(item, keys, unknown, path .. "[" .. tostring(i - 1) .. "]", kind)
	end
	return out
end

local function _serialize_events(ev: Events?, unknown: Unknown): { [string]: any }?
	if ev == nil then
		return nil
	end
	_fields(ev, _event_keys, unknown, ".events", "event")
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

local function _merge_insets(base: Insets, extra: Insets?): Insets
	if extra == nil then
		return base
	end
	return {
		top = if extra.top ~= nil then extra.top else base.top,
		right = if extra.right ~= nil then extra.right else base.right,
		bottom = if extra.bottom ~= nil then extra.bottom else base.bottom,
		left = if extra.left ~= nil then extra.left else base.left,
	}
end

local function _serialize_style(st: any, unknown: Unknown): any
	if st == nil then return nil end
	local out = _fields(st, _style_keys, unknown, ".style", "style")
	out.radii = _fields(out.radii, _radii_keys, unknown, ".style.radii", "radii")
	for _, key in ipairs({ "pad", "margin" }) do
		local sides = key .. "_insets"
		out[sides] = _fields(out[sides], _side_keys, unknown, ".style." .. sides, "inset")
		if type(out[key]) == "table" then
			local base = _fields(out[key], _side_keys, unknown, ".style." .. key, "inset")
			out[sides] = _merge_insets(base, out[sides])
			out[key] = nil
		end
	end
	if next(out) == nil then return nil end
	return out
end

-- Preserve invalid numbers as negative values so validation can report their paths.
local function _finite(v: any): any
	if type(v) == "number" then
		return if v ~= v or math.abs(v) == math.huge then -1 else v
	end
	if type(v) ~= "table" then
		return v
	end
	local out = {}
	for key, item in pairs(v) do
		out[key] = _finite(item)
	end
	return out
end

local function _serialize_node(raw: any): { [string]: any }
	local unknown: Unknown = if raw[_diagnostics] then table.clone(raw[_diagnostics]) else {}
	local options = _options[raw.kind] or {}
	local positional = _positional[raw.kind] or {}
	local node: any = {}
	for k, value in pairs(raw) do
		if k == "kind" or k == "style" or options[k] or positional[k] or (k == "events" and _interactive_keys[raw.kind]) then
			node[k] = value
		elseif k ~= _diagnostics then
			_record(unknown, "", k, "node")
		end
	end
	node.style = _serialize_style(node.style, unknown)
	node.events = _serialize_events(node.events, unknown)
	node.cmds = _records(node.cmds, _cmd_keys, unknown, ".cmds", "path_cmd")
	-- Empty filtered tables encode as arrays. Send just the diagnostic on invalid nodes.
	if #unknown > 0 then return { kind = node.kind, unknown = unknown } end
	if node.style then
		node.style.border_width = _finite(node.style.border_width)
		if node.kind == "slider" or node.kind == "progress" then node.style = _finite(node.style) end
	end
	node.max = _finite(node.max)
	node.step = _finite(node.step)
	if node.on_change then node.on_change = _reg_cb(node.on_change) end
	if node.on_submit then node.on_submit = _reg_cb(node.on_submit) end
	if node.submit ~= nil and type(node.submit) ~= "string" then node.submit = "" end
	-- Leave invalid inputs out so schema validation can report the full node path.
	if type(node.picture) ~= "table" or type(node.picture.id) ~= "number" then node.picture = nil end
	if type(node.path) ~= "string" then node.path = nil end
	local note = node.notification
	if type(note) ~= "table" or type(note.id) ~= "number" or type(note.app) ~= "string"
		or type(note.title) ~= "string" or type(note.unix) ~= "number" then node.notification = nil end
	if node.children ~= nil then
		local kids: { { [string]: any } } = {}
		for i, child in ipairs(node.children) do
			kids[i] = _serialize_node(child)
		end
		node.children = kids
	end
	return node
end

local function _serialize_surface(raw: Surface): { [string]: any }
	local unknown: Unknown = {}
	local s = _fields(raw, _surface_keys, unknown, "", "surface")
	local margins = _fields(s.margins, _side_keys, unknown, ".margins", "margin")
	s.margins = if margins and next(margins) then margins else nil
	s.transition = _fields(s.transition, _transition_keys, unknown, ".transition", "transition")
	s.has_input_regions = s.input_regions ~= nil
	s.input_regions = _records(s.input_regions, _rect_keys, unknown, ".input_regions", "rect")
	s.body = _serialize_node(s.body)
	if #unknown > 0 then
		return { id = s.id, place = s.place, edge = s.edge, body = s.body, unknown = unknown }
	end
	if type(s.exclusive_zone) == "number" then
		s.exclusive_zone = "size:" .. tostring(math.floor(s.exclusive_zone))
	end
	if s.anchor ~= nil and type(s.anchor) ~= "string" then s.anchor = type(s.anchor) end
	return s
end

local bolts = {}

bolts.action = {
	focus_workspace = function(id: number): Action
		return { kind = "focus_workspace", num_id = id }
	end,
	spawn = function(command: { string }): Action
		return { kind = "spawn", command = command }
	end,
	play_pause = function(player: string): Action
		return { kind = "play_pause", player = player }
	end,
	next_track = function(player: string): Action
		return { kind = "next_track", player = player }
	end,
	previous_track = function(player: string): Action
		return { kind = "previous_track", player = player }
	end,
	seek = function(player: string, seconds: number): Action
		return { kind = "seek", player = player, seconds = seconds }
	end,
	set_position = function(player: string, seconds: number): Action
		return { kind = "set_position", player = player, seconds = seconds }
	end,
	set_player_volume = function(player: string, percent: number): Action
		return { kind = "set_player_volume", player = player, percent = percent }
	end,
	set_shuffle = function(player: string, shuffle: boolean): Action
		return { kind = "set_shuffle", player = player, shuffle = shuffle }
	end,
	set_loop_status = function(player: string, status: LoopStatus): Action
		return { kind = "set_loop_status", player = player, status = status }
	end,
	raise_player = function(player: string): Action
		return { kind = "raise_player", player = player }
	end,
	quit_player = function(player: string): Action
		return { kind = "quit_player", player = player }
	end,
	close_notification = function(id: number): Action
		return { kind = "close_notification", num_id = id }
	end,
	open_notification = function(id: number): Action
		return { kind = "open_notification", num_id = id }
	end,
	choose_notification = function(id: number, key: string): Action
		return { kind = "choose_notification", num_id = id, key = key }
	end,
	reply_notification = function(id: number, text: string): Action
		return { kind = "reply_notification", num_id = id, text = text }
	end,
	set_dnd = function(enabled: boolean): Action
		return { kind = "set_dnd", enabled = enabled }
	end,
	toggle_dnd = function(): Action
		return { kind = "toggle_dnd" }
	end,
	activate_tray = function(item: string): Action
		return { kind = "activate_tray", item = item }
	end,
	open_menu = function(item: string): Action
		return { kind = "open_menu", item = item }
	end,
	close_menu = function(item: string): Action
		return { kind = "close_menu", item = item }
	end,
	choose_menu = function(item: string, id: number): Action
		return { kind = "choose_menu", item = item, menu_id = id }
	end,
	set_volume = function(percent: number, node: number?): Action
		return { kind = "set_volume", percent = percent, node = node }
	end,
	step_volume = function(delta: number): Action
		return { kind = "step_volume", delta = delta }
	end,
	toggle_mute = function(node: number?): Action
		return { kind = "toggle_mute", node = node }
	end,
	set_default_sink = function(node: number): Action
		return { kind = "set_default_sink", node = node }
	end,
	set_default_source = function(node: number): Action
		return { kind = "set_default_source", node = node }
	end,
	set_stream_volume = function(id: number, percent: number): Action
		return { kind = "set_stream_volume", num_id = id, percent = percent }
	end,
	toggle_stream_mute = function(id: number): Action
		return { kind = "toggle_stream_mute", num_id = id }
	end,
	set_channel_volumes = function(node: number, percents: { number }): Action
		return { kind = "set_channel_volumes", node = node, percents = percents }
	end,
	set_balance = function(node: number, balance: number): Action
		return { kind = "set_balance", node = node, balance = balance }
	end,
	set_audio_profile = function(device: number, profile: number): Action
		return { kind = "set_audio_profile", device_id = device, profile_index = profile }
	end,
	set_audio_port = function(device: number, port: number, card_device: number): Action
		return { kind = "set_audio_port", device_id = device, port = port, card_device = card_device }
	end,
	set_wifi_enabled = function(enabled: boolean): Action
		return { kind = "set_wifi_enabled", enabled = enabled }
	end,
	scan_wifi = function(): Action
		return { kind = "scan_wifi" }
	end,
	connect_wifi = function(ssid: string): Action
		return { kind = "connect_wifi", ssid = ssid }
	end,
	disconnect_net = function(id: string): Action
		return { kind = "disconnect_net", id = id }
	end,
	connect_saved = function(uuid: string): Action
		return { kind = "connect_saved", uuid = uuid }
	end,
	forget_saved = function(uuid: string): Action
		return { kind = "forget_saved", uuid = uuid }
	end,
	start_hotspot = function(ssid: string, band: WifiBand?): Action
		return { kind = "start_hotspot", ssid = ssid, band = band }
	end,
	stop_hotspot = function(): Action
		return { kind = "stop_hotspot" }
	end,
	cancel_wifi_prompt = function(): Action
		return { kind = "cancel_wifi_prompt" }
	end,
	set_bluetooth_powered = function(powered: boolean): Action
		return { kind = "set_bluetooth_powered", powered = powered }
	end,
	scan_bluetooth = function(active: boolean): Action
		return { kind = "scan_bluetooth", active = active }
	end,
	connect_bluetooth = function(address: string): Action
		return { kind = "connect_bluetooth", address = address }
	end,
	disconnect_bluetooth = function(address: string): Action
		return { kind = "disconnect_bluetooth", address = address }
	end,
	pair_bluetooth = function(address: string): Action
		return { kind = "pair_bluetooth", address = address }
	end,
	remove_bluetooth = function(address: string): Action
		return { kind = "remove_bluetooth", address = address }
	end,
	respond_bluetooth = function(accept: boolean): Action
		return { kind = "respond_bluetooth", accept = accept }
	end,
	-- With accept = true only for a field, which adds the password. false cancels the request.
	respond_polkit = function(cookie: string, accept: boolean): Action
		return { kind = "respond_polkit", cookie = cookie, accept = accept }
	end,
	set_brightness = function(percent: number): Action
		return { kind = "set_brightness", percent = percent }
	end,
	step_brightness = function(delta: number): Action
		return { kind = "step_brightness", delta = delta }
	end,
	launch_app = function(id: string): Action
		return { kind = "launch_app", id = id }
	end,
	copy_clipboard = function(id: number): Action
		return { kind = "copy_clipboard", num_id = id }
	end,
	clear_clipboard = function(): Action
		return { kind = "clear_clipboard" }
	end,
	toggle_overlay = function(id: string): Action
		return { kind = "toggle_overlay", id = id }
	end,
	lock = function(): Action
		return { kind = "lock" }
	end,
	set_idle_inhibit = function(active: boolean): Action
		return { kind = "set_idle_inhibit", active = active }
	end,
	toggle_idle_inhibit = function(): Action
		return { kind = "toggle_idle_inhibit" }
	end,
	set_power_profile = function(profile: PowerProfile): Action
		return { kind = "set_power_profile", profile = profile }
	end,
	set_charge_threshold = function(device: string, enabled: boolean): Action
		return { kind = "set_charge_threshold", device = device, enabled = enabled }
	end,
	suspend = function(): Action
		return { kind = "suspend" }
	end,
	hibernate = function(): Action
		return { kind = "hibernate" }
	end,
	reboot = function(): Action
		return { kind = "reboot" }
	end,
	power_off = function(): Action
		return { kind = "power_off" }
	end,
	focus_toplevel = function(id: string): Action
		return { kind = "focus_toplevel", id = id }
	end,
	close_toplevel = function(id: string): Action
		return { kind = "close_toplevel", id = id }
	end,
	set_toplevel_minimized = function(id: string, minimized: boolean): Action
		return { kind = "set_toplevel_minimized", id = id, minimized = minimized }
	end,
	set_toplevel_maximized = function(id: string, maximized: boolean): Action
		return { kind = "set_toplevel_maximized", id = id, maximized = maximized }
	end,
	set_toplevel_fullscreen = function(id: string, fullscreen: boolean): Action
		return { kind = "set_toplevel_fullscreen", id = id, fullscreen = fullscreen }
	end,
	move_toplevel_to_workspace = function(id: string, workspace: number): Action
		return { kind = "move_toplevel_to_workspace", id = id, workspace = workspace }
	end,
	hypr_dispatch = function(dispatcher: string, args: string?): Action
		return { kind = "hypr_dispatch", dispatcher = dispatcher, args = args }
	end,
	create_audio_link = function(output_node: number, input_node: number): Action
		return { kind = "create_audio_link", output_node = output_node, input_node = input_node }
	end,
	remove_audio_link = function(id: number): Action
		return { kind = "remove_audio_link", num_id = id }
	end,
	emit = function(target: string, payload: string?): Action
		return { kind = "emit", target = target, payload = payload }
	end,
	launch = function(id: string): Action
		return { kind = "launch_app", id = id }
	end,
}

bolts.cmd = {
	exec = function(id: string, argv: { string }): IoCmd
		return { kind = "exec", id = id, command = argv }
	end,
	after = function(id: string, ms: number): IoCmd
		return { kind = "after", id = id, ms = ms }
	end,
	every = function(id: string, ms: number): IoCmd
		return { kind = "every", id = id, ms = ms }
	end,
	cancel_timer = function(id: string): IoCmd
		return { kind = "cancel_timer", id = id }
	end,
	read_file = function(id: string, path: string): IoCmd
		return { kind = "read_file", id = id, path = path }
	end,
	write_file = function(id: string, path: string, content: string): IoCmd
		return { kind = "write_file", id = id, path = path, content = content }
	end,
	watch_file = function(id: string, path: string): IoCmd
		return { kind = "watch_file", id = id, path = path }
	end,
	unwatch_file = function(id: string): IoCmd
		return { kind = "unwatch_file", id = id }
	end,
}

export type IdOpts = { id: string? }
type Interactive = IdOpts & Events & { events: Events? }
export type ContainerOpts = Interactive & Style & { style: Style?, children: { Node }? }
export type StackOpts = Interactive & StackStyle & { style: StackStyle?, children: { Node }? }
export type GridOpts = ContainerOpts & { cols: { string } }
export type ScrollOpts = ContainerOpts & { max_height: number? }
export type CardOpts = ContainerOpts & { tone: string? }
export type PictureOpts = Interactive & PictureStyle & { style: PictureStyle? }
export type TextOpts = Interactive & TextStyle & { style: TextStyle?, tone: string? }
export type ButtonOpts = TextOpts & { action: Action?, submit: string? }
export type SeparatorOpts = SeparatorStyle & { style: SeparatorStyle? }
export type ProgressOpts = IdOpts & ProgressStyle & { style: ProgressStyle?, tone: string? }
-- max defaults to 150 for volume and stream, and 100 for brightness.
export type SliderOpts = IdOpts & SliderStyle & {
	style: SliderStyle?,
	slider_kind: string?,
	node_id: number?,
	value: number?,
	max: number?,
	step: number?,
}
export type RingOpts = IdOpts & DrawingStyle & {
	style: DrawingStyle?,
	size: number?,
	tone: string?,
	wave: boolean?,
	wave_amp: number?,
	stroke_width: number?,
}
export type SparklineOpts = IdOpts & DrawingStyle & { style: DrawingStyle?, width: number?, height: number?, tone: string? }
export type SeriesOpts = SparklineOpts & { centered: boolean? }
-- Both callbacks receive the full committed buffer. An action keeps the text private.
export type FieldOpts = FieldStyle & {
	style: FieldStyle?,
	placeholder: string?,
	password: boolean?,
	on_change: Callback?,
	on_submit: Callback?,
	action: Action?,
}

function bolts.style(base: Style?, overrides: Style?): Style
	local out: Style = if base ~= nil then table.clone(base) else {}
	if overrides ~= nil then
		for k, v in pairs(overrides :: any) do
			(out :: any)[k] = v
		end
	end
	return out
end

function bolts.clamp(v: number, lo: number, hi: number): number
	if v < lo then return lo end
	if v > hi then return hi end
	return v
end

function bolts.truncate(text: string, max_chars: number): string
	if max_chars <= 0 then return "" end
	local count = utf8.len(text)
	if count == nil then
		if #text <= max_chars then return text end
		if max_chars == 1 then return "…" end
		return string.sub(text, 1, max_chars - 1) .. "…"
	end
	if count <= max_chars then return text end
	if max_chars == 1 then return "…" end
	local cut = utf8.offset(text, max_chars)
	if cut == nil or cut <= 1 then return "…" end
	return string.sub(text, 1, cut - 1) .. "…"
end

function bolts.surface(s: Surface): Surface
	return s
end

function bolts.box(opts: ContainerOpts?, children: { Node }?): Node
	return _widget({ kind = "box", children = children }, opts)
end

function bolts.row(opts: ContainerOpts?, children: { Node }?): Node
	return _widget({ kind = "row", children = children }, opts)
end

function bolts.col(opts: ContainerOpts?, children: { Node }?): Node
	return _widget({ kind = "col", children = children }, opts)
end

function bolts.stack(opts: StackOpts?, children: { Node }?): Node
	return _widget({ kind = "stack", children = children }, opts)
end

bolts.overlay = bolts.stack

function bolts.grid(opts: GridOpts, children: { Node }?): Node
	return _widget({ kind = "grid", children = children }, opts)
end

function bolts.scroll(opts: ScrollOpts?, children: { Node }?): Node
	return _widget({ kind = "scroll", children = children }, opts)
end

function bolts.spacer(opts: {}?): Node
	return _widget({ kind = "spacer" }, opts)
end

function bolts.text(text: string, opts: TextOpts?): Node
	return _widget({ kind = "text", text = text }, opts)
end

function bolts.button(text: string, opts: ButtonOpts?): Node
	return _widget({ kind = "button", text = text }, opts)
end

function bolts.separator(opts: SeparatorOpts?): Node
	return _widget({ kind = "separator" }, opts)
end

function bolts.progress(value: number, opts: ProgressOpts?): Node
	return _widget({ kind = "progress", value = value }, opts)
end

function bolts.ring(value: number, opts: RingOpts?): Node
	return _widget({ kind = "ring", value = value }, opts)
end

function bolts.sparkline(points: { number }, opts: SparklineOpts?): Node
	return _widget({ kind = "sparkline", points = points }, opts)
end

function bolts.bars(points: { number }, opts: SeriesOpts?): Node
	return _widget({ kind = "bars", points = points }, opts)
end

function bolts.slider(opts: SliderOpts): Node
	return _widget({ kind = "slider" }, opts)
end

function bolts.field(id: string, opts: FieldOpts?): Node
	return _widget({ kind = "field", id = id }, opts)
end

function bolts.workspaces(opts: IdOpts?): Node
	return _widget({ kind = "workspaces" }, opts)
end

function bolts.title(opts: IdOpts?): Node
	return _widget({ kind = "title" }, opts)
end

function bolts.clock(format: string?, opts: TextOpts?): Node
	return _widget({ kind = "clock", format = format }, opts)
end

function bolts.tray(opts: IdOpts?): Node
	return _widget({ kind = "tray" }, opts)
end

function bolts.path(ink: string, cmds: { PathCmd }, opts: IdOpts?): Node
	return _widget({ kind = "path", ink = ink, cmds = cmds }, opts)
end

function bolts.picture(picture: Picture, size: number, opts: PictureOpts?): Node
	return _widget({ kind = "picture", picture = picture, size = size }, opts)
end

function bolts.picture_file(path: string, size: number, opts: PictureOpts?): Node
	return _widget({ kind = "picture_file", path = path, size = size }, opts)
end

function bolts.notification(notification: Notification, opts: {}?): Node
	return _widget({ kind = "notification", notification = notification }, opts)
end

function bolts.card(opts: CardOpts?, children: { Node }?): Node
	return _widget({ kind = "card", children = children }, opts)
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
	io: IoEvent?,
}

function bolts.__dispatch(req: Request): { ActionOrIo } | IpcReply | nil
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
	elseif req.io then
		local fn = _handlers.on_io
		if fn then res = fn(req.io) end
	else
		local cb = _callbacks[req.id]
		if cb then res = cb(req.arg) end
	end
	if res == nil then
		return {}
	end
	if type((res :: any).kind) == "string" then
		return { res :: ActionOrIo }
	end
	return res :: { ActionOrIo }
end

return bolts