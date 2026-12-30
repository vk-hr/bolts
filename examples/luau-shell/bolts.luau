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
	action_id: string,
	message: string,
	icon: Picture,
	user: string,
	error: string?,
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
	tray: { TrayItem },
	audio: Audio,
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

export type ActionResult = Action | { Action } | nil
export type Callback = (arg: string) -> ActionResult

export type IpcEvent = { target: string, payload: string }
export type IpcReply = { ok: boolean, data: string }
export type KeyEvent = { surface: string, sym: number, key: string, text: string, shift: boolean, ctrl: boolean, alt: boolean }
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
	anchor: ("top" | "bottom" | "left" | "right")?,
	transition: { duration_ms: number }?,
	corner: string?,
	layer: string?,
	width: number?,
	height: number?,
	margins: Margins?,
	exclusive_zone: (string | number)?,
	focus_grab: boolean?,
	inhibit_shortcuts: boolean?,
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
		anchor = s.anchor,
		transition = s.transition,
		corner = s.corner,
		layer = s.layer,
		width = s.width,
		height = s.height,
		margins = _serialize_margins(s.margins),
		exclusive_zone = ez,
		focus_grab = s.focus_grab,
		inhibit_shortcuts = s.inhibit_shortcuts,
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

export type ContainerOpts = {
	id: string?,
	style: Style?,
	events: Events?,
	children: { Node }?,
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

export type GridOpts = {
	id: string?,
	cols: { string },
	style: Style?,
	events: Events?,
	children: { Node }?,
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

export type ScrollOpts = {
	id: string?,
	max_height: number?,
	style: Style?,
	events: Events?,
	children: { Node }?,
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

local function _merge_style(o: any): Style?
	local base: Style? = o.style
	local has_flat = o.pad ~= nil
		or o.margin ~= nil
		or o.width ~= nil
		or o.height ~= nil
		or o.gap ~= nil
		or o.align ~= nil
		or o.radius ~= nil
		or o.radii ~= nil
		or o.bg ~= nil
		or o.hover_bg ~= nil
		or o.fg ~= nil
		or o.border ~= nil
		or o.opacity ~= nil
		or o.clip ~= nil
		or o.font ~= nil
		or o.font_size ~= nil
		or o.font_weight ~= nil
		or o.animate_ms ~= nil
	if not has_flat then
		return base
	end
	local s: Style = if base ~= nil then table.clone(base) else {}
	if o.pad ~= nil then s.pad = o.pad end
	if o.margin ~= nil then s.margin = o.margin end
	if o.width ~= nil then s.width = o.width end
	if o.height ~= nil then s.height = o.height end
	if o.gap ~= nil then s.gap = o.gap end
	if o.align ~= nil then s.align = o.align end
	if o.radius ~= nil then s.radius = o.radius end
	if o.radii ~= nil then s.radii = o.radii end
	if o.bg ~= nil then s.bg = o.bg end
	if o.hover_bg ~= nil then s.hover_bg = o.hover_bg end
	if o.fg ~= nil then s.fg = o.fg end
	if o.border ~= nil then s.border = o.border end
	if o.opacity ~= nil then s.opacity = o.opacity end
	if o.clip ~= nil then s.clip = o.clip end
	if o.font ~= nil then s.font = o.font end
	if o.font_size ~= nil then s.font_size = o.font_size end
	if o.font_weight ~= nil then s.font_weight = o.font_weight end
	if o.animate_ms ~= nil then s.animate_ms = o.animate_ms end
	return s
end

local function _merge_events(o: any): Events?
	local base: Events? = o.events
	local has_flat = o.on_click ~= nil
		or o.on_right ~= nil
		or o.on_middle ~= nil
		or o.on_scroll ~= nil
		or o.on_scroll_up ~= nil
		or o.on_scroll_down ~= nil
		or o.on_enter ~= nil
		or o.on_leave ~= nil
		or o.tooltip ~= nil
	if not has_flat then
		return base
	end
	local e: Events = if base ~= nil then table.clone(base) else {}
	if o.on_click ~= nil then e.on_click = o.on_click end
	if o.on_right ~= nil then e.on_right = o.on_right end
	if o.on_middle ~= nil then e.on_middle = o.on_middle end
	if o.on_scroll ~= nil then e.on_scroll = o.on_scroll end
	if o.on_scroll_up ~= nil then e.on_scroll_up = o.on_scroll_up end
	if o.on_scroll_down ~= nil then e.on_scroll_down = o.on_scroll_down end
	if o.on_enter ~= nil then e.on_enter = o.on_enter end
	if o.on_leave ~= nil then e.on_leave = o.on_leave end
	if o.tooltip ~= nil then e.tooltip = o.tooltip end
	return e
end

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
	local o: ContainerOpts = opts or {}
	return {
		kind = "box",
		id = o.id,
		style = _merge_style(o),
		events = _merge_events(o),
		children = children or o.children,
	}
end

function bolts.row(opts: ContainerOpts?, children: { Node }?): Node
	local o: ContainerOpts = opts or {}
	return {
		kind = "row",
		id = o.id,
		style = _merge_style(o),
		events = _merge_events(o),
		children = children or o.children,
	}
end

function bolts.col(opts: ContainerOpts?, children: { Node }?): Node
	local o: ContainerOpts = opts or {}
	return {
		kind = "col",
		id = o.id,
		style = _merge_style(o),
		events = _merge_events(o),
		children = children or o.children,
	}
end

function bolts.stack(opts: ContainerOpts?, children: { Node }?): Node
	local o: ContainerOpts = opts or {}
	return {
		kind = "stack",
		id = o.id,
		style = _merge_style(o),
		events = _merge_events(o),
		children = children or o.children,
	}
end

bolts.overlay = bolts.stack

function bolts.grid(opts: GridOpts, children: { Node }?): Node
	return {
		kind = "grid",
		id = opts.id,
		cols = opts.cols,
		style = _merge_style(opts),
		events = _merge_events(opts),
		children = children or opts.children,
	}
end

function bolts.scroll(opts: ScrollOpts?, children: { Node }?): Node
	local o: ScrollOpts = opts or {}
	return {
		kind = "scroll",
		id = o.id,
		max_height = o.max_height,
		style = _merge_style(o),
		events = _merge_events(o),
		children = children or o.children,
	}
end

function bolts.spacer(): Node
	return { kind = "spacer" }
end

export type TextOpts = {
	id: string?,
	tone: string?,
	style: Style?,
	events: Events?,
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
export type ButtonOpts = {
	id: string?,
	tone: string?,
	style: Style?,
	events: Events?,
	action: Action?,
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
export type ProgressOpts = {
	id: string?,
	tone: string?,
	style: Style?,
	width: number?,
	height: number?,
	radius: number?,
	bg: string?,
	fg: string?,
	opacity: number?,
	animate_ms: number?,
}
export type RingOpts = {
	id: string?,
	size: number?,
	tone: string?,
	style: Style?,
	bg: string?,
	fg: string?,
	opacity: number?,
	animate_ms: number?,
}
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
		style = _merge_style(o),
		events = _merge_events(o),
	}
end

function bolts.button(text: string, opts: ButtonOpts?): Node
	local o: ButtonOpts = opts or {}
	return {
		kind = "button",
		id = o.id,
		text = text,
		tone = o.tone,
		style = _merge_style(o),
		events = _merge_events(o),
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
		style = _merge_style(o),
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
		style = _merge_style(o),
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
		style = _merge_style(o),
		events = _merge_events(o),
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
