# --- What only compositors know: keyboard layouts, details of windows, and what Hyprland has besides. ---

# A config that shows the keyboard layout. Its first button writes down what it knows about the windows, and so do its
# global shortcut and the button in its popup when they are used.
telling() {
  config=$here/config; "$bolts" init --config "$config" 2>> "$here/log" || fail "init"
  printf '#!/bin/sh\nout=$1; shift\nprintf "%%s\\n" "$@" > %s/$out.new; mv %s/$out.new %s/$out\n' "$here" "$here" "$here" > "$here/note.sh"
  chmod +x "$here/note.sh"
  cat > "$config/shell/shell.blood" <<K
/// Shows what the compositor tells.
namespace shell

const NOTE: str = "$here/note.sh"
K
  cat >> "$config/shell/shell.blood" <<'K'

@derive(Copy, std.Json)
pub struct State { uses: u32 = 0 }

@derive(Copy)
pub enum Msg { Nothing }

pub fn update(mut _my: State, move _msg: Msg, mut _cmds: bolts.Cmds<Msg>) {}

pub fn on_io(mut my: State, move ev: bolts.IoEvent, mut cmds: bolts.Cmds<Msg>) {
    if ev is .GlobalShortcut { id, pressed } {
        if pressed { my.uses += 1 }
        cmds.run(.Spawn { command: [NOTE, "shortcut", "$id $pressed ${my.uses}"] })
    }
}

fn number(n: Option<i32>) -> str { if n is .Some(x) { "$x" } else { "-" } }
fn length(n: Option<u32>) -> str { if n is .Some(x) { "$x" } else { "-" } }

fn about(t: bolts.Toplevel, s: bolts.State) -> str {
    let on = s.workspaces.find_index({ w => t.workspace == .Some(w.id) })
    let place = if on is .Some(i) { s.workspaces[i].name.clone() ?? "${s.workspaces[i].index}" } else { "-" }
    "${t.app}|${t.title}|on $place|${t.output ?? "-"}|focused ${t.focused}|floating ${t.floating}|pinned ${t.pinned}|full ${t.fullscreen}|max ${t.maximized}|pid ${t.pid is .Some(_)}|${number(t.x)},${number(t.y)} ${length(t.width)}x${length(t.height)}"
}

pub fn shell(s: bolts.State, _my: State, mut v: bolts.Shell<Msg>) {
    let layout = s.keyboard_layout.clone() ?? "none"
    // Sway has two, in any order.
    let out = s.outputs[s.outputs.find_index({ o => o.name != "HEADLESS-2" }) ?? 0].clone()
    v.global_shortcut(bolts.GlobalShortcut { id: "launcher", description: "Opens the launcher" })
    v.bar(out, .Top, 32) { mut b =>
        b.focus_grab(true)
        let command: Vec<str> = [NOTE, "windows", "layout $layout"]
        for w in s.workspaces { command.push("workspace ${w.name ?? "${w.index}"} ${w.active} ${w.focused}") }
        for t in s.toplevels { command.push(about(t, s)) }
        b.button("Write", .Spawn { command })
        b.popup("menu", "Menu") { mut p => p.button("In the popup", .Spawn { command: [NOTE, "popup", "used"] }) }
        b.spacer()
        b.text(layout)
    }
    // Something to see from outside, without reading text.
    if layout == "German" { v.panel("german", out, .BottomLeft, 100) { mut p => p.text("German") } }
    v.overlay("box", out, 300) { mut p =>
        p.focus_grab(true)
        p.button("Inside", .Spawn { command: [NOTE, "box", "used"] })
    }
}
K
}
# knows WHAT PATTERN: the config has it in its state
write_down() { rm -f "$here/windows"; click 25 16; until_true 2 test -e "$here/windows" && grep -qE -- "$1" "$here/windows"; }
knows() { until_true 8 write_down "$2" && ok "$1" || fail "$1: no '$2' in: $(cat "$here/windows")"; }
noted() { until_true 5 grep -qxF -- "$3" "$here/$2" 2>/dev/null && ok "$1" || fail "$1: no '$3' in $2: $(cat "$here/$2" 2>&1)"; }
# A keyboard with an English and a German layout. press KEYS holds them down together for a moment.
keyboard() {
  mkfifo "$here/keys"
  python3 -I examples/shell/keyboard.py < "$here/keys" & keyboard=$!
  exec 7> "$here/keys"
}
press() { echo "$*" >&7; }

layouts() {
  if [ -z "${1:-}" ]; then
    # Compositors that have nothing to do with each other, each with its own bolts. The last is a sway that bolts
    # doesn't recognize.
    local c status=0
    for c in niri sway unknown; do
      mkdir -m 700 "$here/$c"
      (here=$here/$c; export XDG_RUNTIME_DIR=$here; : > "$here/log"; layouts "$c") > "$here/$c.out" 2>&1 & pids[${#pids[@]}]=$!
    done
    for c in "${pids[@]: -3}"; do wait "$c" || status=1; done
    cat "$here"/{niri,sway,unknown}.out
    return $status
  fi
  local on=$1 bottom=440 next first
  telling
  if [ "$on" = niri ]; then
    in_niri 'input { keyboard { xkb { layout "us,de"; }; }; }'
    next='niri msg action switch-layout next' first='niri msg action switch-layout 0'
  else
    in_sway; keyboard; python3 -I examples/shell/pointer.py & pointer=$!
    trap 'kill $keyboard $pointer; kill -9 ${supervisor:-} 2>/dev/null; kill $compositor' EXIT
    until_true 5 eval 'swaymsg -r -t get_inputs | grep -q German' || fail "no keyboard on sway"
    bottom=515 next='swaymsg -q input type:keyboard xkb_switch_layout next' first='swaymsg -q input type:keyboard xkb_switch_layout 0'
  fi
  if [ "$on" = unknown ]; then
    (unset SWAYSOCK; start; echo "$supervisor" > "$here/supervisor"); supervisor=$(cat "$here/supervisor")
    bar "$on: a bar" 60
    knows "$on: nobody tells the layout" '^layout none$'
    "$bolts" ctl toggle box; knows "$on: until a surface of bolts has the focus" '^layout English \(US\)$'
    $next; knows "$on: and while it has" '^layout German$'
    "$bolts" ctl toggle box; sleep 0.5; knows "$on: later it is the last one known" '^layout German$'
    return
  fi
  start; bar "$on: a bar" 60
  knows "$on: the first layout" '^layout English \(US\)$'
  # The focus is on another program, so nobody tells bolts about its keys.
  foot -a term-a -T First sleep 100 2>> "$here/foot.log" & local foot=$!
  knows "$on: a window has the focus" '^term-a\|First\|.*focused true'
  local before corner; before=$(picture 600 0 180 32); corner=$(picture 0 $bottom 60 20)
  $next
  until_true 3 different "$corner" 0 $bottom 60 20 && ok "$on: the config opens a panel for another layout" || fail "no panel"
  until_true 3 different "$before" 600 0 180 32 && ok "$on: and the bar shows it" || fail "the same bar"
  knows "$on: by its name" '^layout German$'
  $first; until_true 3 same "$corner" 0 $bottom 60 20 && ok "$on: and back" || fail "still a panel"
  $next; mark; edit 's/"In the popup"/"Popup"/'; expect "$on: a reload" 'building'; sleep 2
  knows "$on: keeps the layout" '^layout German$'
  if [ "$on" = niri ]; then
    knows "niri: tells a window's size" '^term-a\|First\|on [^|]+\|winit\|focused true\|floating false\|pinned false\|full false\|max false\|pid true\|-,- [0-9]+x[0-9]+$'
    niri msg action toggle-window-floating; knows "niri: and that it floats" '^term-a.*floating true'
  else
    # Sway says nothing about most of this, so the last one is what makes bolts ask.
    swaymsg -q '[app_id=term-a] sticky enable, floating enable, resize set 300 200, move absolute position 100 90, fullscreen enable, fullscreen disable'
    knows "sway: tells all about a window" '^term-a\|First\|on [^|]+\|HEADLESS-1\|focused true\|floating true\|pinned true\|full false\|max false\|pid true\|100,[0-9]+ 300x[0-9]+$'
  fi
  "$bolts" ctl action '{"HyprDispatch":{"dispatcher":"exit","args":""}}'; sleep 0.3
  knows "$on: a dispatcher for Hyprland does nothing" '^term-a'
  kill $foot
  grep -q 'ended with' "$here/log" && fail "the shell ended"; ok "$on: all in one shell"
}

# Hyprland can't start without a screen, and it needs a newer one than cage and sway have. Niri's will do.
in_hyprland() {
  cat > "$here/hyprland.lua" <<'K'
hl.monitor({ output = "", mode = "preferred", position = "auto", scale = "1" })
hl.config({
  animations = { enabled = false }, input = { kb_layout = "us,de" }, general = { gaps_in = 0, gaps_out = 0, border_size = 0 },
  misc = { disable_hyprland_logo = true, disable_splash_rendering = true, background_color = 0xff204060 },
})
hl.bind("SUPER + D", hl.dsp.global("bolts:launcher"))
K
  # Never the user's seat, or their systemd.
  export HOME=$here LIBSEAT_BACKEND=none HYPRLAND_NO_SD_VARS=1 HYPRLAND_NO_SD_NOTIFY=1 HYPRLAND_NO_SD_TARGET=1 HYPRLAND_NO_CRASHREPORTER=1
  in_niri "prefer-no-csd
window-rule { open-fullscreen true; }
spawn-at-startup \"Hyprland\" \"-c\" \"$here/hyprland.lua\""
  until_true 15 socket 3 || { echo "FAIL  Hyprland did not start"; exit 1; }
  HYPRLAND_INSTANCE_SIGNATURE=$(ls "$here/hypr"); export WAYLAND_DISPLAY HYPRLAND_INSTANCE_SIGNATURE
  unset NIRI_SOCKET
  until_true 5 test -s "$here/hypr/$HYPRLAND_INSTANCE_SIGNATURE/hyprland.lock"
  hyprland_pid=$(head -n 1 "$here/hypr/$HYPRLAND_INSTANCE_SIGNATURE/hyprland.lock")
  # It hangs without its screen.
  trap 'kill ${keyboard:-} ${pointer:-} 2>/dev/null; kill -9 ${supervisor:-} $hyprland_pid 2>/dev/null; pkill -P $compositor; sleep 0.5; kill -9 $compositor 2>/dev/null' EXIT
  until_true 5 eval 'hyprctl -j monitors | grep -q WAYLAND-1' || fail "Hyprland has no monitor"
}
act() { "$bolts" ctl action "$1" || fail "bolts ctl action $1"; }
hyprland() {
  # The path of its socket is so long that it only just fits.
  mkdir -m 700 "$work/h"; here=$work/h; export XDG_RUNTIME_DIR=$here; : > "$here/log"
  telling; in_hyprland; keyboard; python3 -I examples/shell/pointer.py & pointer=$!
  start; bar "a bar on Hyprland" 60
  knows "the first layout" '^layout English \(US\)$'
  foot -a term-a -T First sleep 100 2>> "$here/foot.log" &
  knows "all about a window" '^term-a\|First\|on 1\|WAYLAND-1\|focused true\|floating false\|pinned false\|full false\|max false\|pid true\|0,32 [0-9]+x[0-9]+$'
  local window; window=$(hyprctl -j activewindow | grep -o '0x[0-9a-f]*' | head -n 1)
  hyprctl switchxkblayout all next > "$here/said"; knows "another layout" '^layout German$'
  hyprctl switchxkblayout all 0 > "$here/said"; knows "and back" '^layout English'

  # What a config can do to windows, here by way of `bolts ctl`.
  act '{"HyprDispatch":{"dispatcher":"window.float","args":"{ action = '"'on'"' }"}}'; knows "a dispatcher makes it float" '^term-a.*floating true'
  act '{"HyprDispatch":{"dispatcher":"window.pin","args":""}}'; knows "and pins it" '^term-a.*pinned true'
  act '{"HyprDispatch":{"dispatcher":"window.pin","args":""}}'; knows "and not" '^term-a.*pinned false'
  act '{"HyprDispatch":{"dispatcher":"window.float","args":"{ action = '"'off'"' }"}}'; knows "nor floating" '^term-a.*floating false'
  act '{"SetToplevelMaximized":{"id":"hypr:'"$window"'","maximized":true}}'; knows "it can be maximized" '^term-a.*full false\|max true'
  act '{"SetToplevelMaximized":{"id":"hypr:'"$window"'","maximized":false}}'; knows "and not" '^term-a.*full false\|max false'
  full() { [ "$(hyprctl -j activewindow | grep -c '"fullscreen": 2')" = "$1" ]; }
  act '{"SetToplevelFullscreen":{"id":"hypr:'"$window"'","fullscreen":true}}'; until_true 5 full 1 && ok "or fullscreen" || fail "not fullscreen"
  act '{"SetToplevelFullscreen":{"id":"hypr:'"$window"'","fullscreen":false}}'; until_true 5 full 0 || fail "still fullscreen"
  knows "and then smaller again" '^term-a.*full false\|max false'
  mark; act '{"HyprDispatch":{"dispatcher":"window.close","args":") hl.exec_cmd('"'touch $here/pwned'"'"}}'
  expect "a second command in the arguments is refused" '^not a dispatcher'
  mark; act '{"HyprDispatch":{"dispatcher":"nothing","args":""}}'; expect "and what Hyprland refuses is logged" '^hyprland refused a request: error'
  [ ! -e "$here/pwned" ] || fail "it ran"
  act '{"HyprDispatch":{"dispatcher":"focus","args":"{ workspace = '"'name:mail, etc'"' }"}}'
  knows "a workspace with only a name" '^workspace mail, etc true true$'
  act '{"FocusWorkspace":{"id":1}}'; knows "and back to one with a number" '^workspace 1 true true$'
  act '{"MoveToplevelToWorkspace":{"id":"hypr:'"$window"'","workspace":3}}'; knows "a window moves" '^term-a\|First\|on 3\|'
  act '{"FocusToplevel":{"id":"hypr:'"$window"'"}}'; knows "and is focused there" '^term-a.*\|on 3\|.*focused true'

  press 125 32; noted "keys that are for a global shortcut reach the config" shortcut "launcher false 1"
  mark; edit 's/"In the popup"/"Popup"/'; expect "a reload" building; sleep 2.5
  press 125 32; noted "keeps the shortcut" shortcut "launcher false 2"
  mark; edit 's/^    v.global_shortcut/    \/\/&/'; expect "a config without it" building
  until_true 10 eval '! hyprctl globalshortcuts | grep -q launcher' && ok "takes it away" || fail "still there"

  local free; free=$(picture 60 34 160 60)
  menu_open() { different "$free" 60 34 160 60; }
  click 98 16; until_true 3 menu_open && ok "a popup opens" || fail "no popup"
  press 28; noted "its bar has the keyboard" popup used; until_true 3 eval '! menu_open' || fail "it stays"
  click 98 16; until_true 3 menu_open || fail "no popup"
  click 400 300; until_true 3 eval '! menu_open' && ok "a click outside closes it" || fail "it stays"
  click 98 16; until_true 3 menu_open && ok "and it opens again" || fail "no popup"
  click 98 16; until_true 3 eval '! menu_open' && ok "and its button closes it" || fail "it stays"

  layers() { [ "$(hyprctl layers | grep -c 'namespace: bolts')" = "$1" ]; }
  "$bolts" ctl toggle box; until_true 3 layers 2 && ok "an overlay opens" || fail "no overlay"
  sleep 0.3; click 424 246; noted "a click inside counts" box used
  "$bolts" ctl toggle box; until_true 3 layers 1 || "$bolts" ctl toggle box; until_true 3 layers 2 || fail "no overlay"
  sleep 0.3; click 100 400; until_true 3 layers 1 && ok "and one outside closes it" || fail "it stays"
  knows "the window has the focus again" '^term-a.*focused true'
  mark; edit 's/focus_grab(true)/focus_grab(false)/'; expect "without focus_grab" building; sleep 2.5
  "$bolts" ctl toggle box; until_true 3 layers 2 || fail "no overlay"
  sleep 0.3; click 100 400; sleep 0.5; layers 2 && ok "an overlay stays" || fail "it closed"
  act '{"CloseToplevel":{"id":"hypr:'"$window"'"}}'; until_true 5 eval '! hyprctl clients | grep -q term-a' && ok "a window can be closed" || fail "it is still there"
  grep -q 'ended with' "$here/log" && fail "the shell ended"; ok "all in one shell"
}
