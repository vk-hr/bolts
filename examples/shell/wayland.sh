# Parts of try.sh for what a surface can ask of the compositor: options, previews, animations, and actions on windows.
# niri has blur but no opacity, sway has opacity but no blur, and only labwc can minimize.

# A config whose surfaces are switched on and off from outside, with `show` and `hide`.
showing() {
  config=$here/config; "$bolts" init --config "$config" 2>> "$here/log" || fail "init"
  sed "s|HERE|$here|g" > "$config/shell/shell.blood" <<'K'
namespace shell

/// The names of what is on.
@derive(std.Json)
pub struct State { on: Vec<str> = [] }
pub enum Msg { Crash }
pub fn update(mut _my: State, move _msg: Msg, mut _cmds: bolts.Cmds<Msg>) { assert false }
pub fn on_io(mut my: State, move ev: bolts.IoEvent, mut _cmds: bolts.Cmds<Msg>) {
    if ev is .Ipc { target, payload } {
        my.on.retain { o => o != payload }
        if target == "show" { my.on.push(payload.clone()) }
        if target == "crash" { assert false }
    }
}

fn on(my: State, name: str) -> bool { my.on.any({ o => o == name }) }
fn filled(red: u8, green: u8, blue: u8, animate_ms: u32) -> bolts.Style {
    bolts.Style { pad: .Some(20.0), radius: .Some(0.0), bg: .Some(bolts.settings.Color { red, green, blue }), animate_ms }
}

pub fn shell(s: bolts.State, my: State, mut v: bolts.Shell<Msg>) {
    let out = s.primary()
    // sway may list its second monitor first.
    for o in s.outputs { if o.name == "HEADLESS-1" { out = o.clone() } }
    v.bar(out, .Top, 32) { mut b =>
        b.workspaces(out)
        b.spacer()
        if on(my, "no zone") { b.exclusive_zone(.None) }
        if on(my, "wide zone") { b.exclusive_zone(.Size { pixels: 100 }) }
    }
    if on(my, "glass") {
        v.panel("glass", out, .BottomLeft, 200) { mut p =>
            p.opacity(if on(my, "clearer") { 0.25 } else { 0.5 })
            p.text("Glass")
            p.text("Glass")
        }
    }
    if on(my, "hole") {
        v.panel("hole", out, .TopLeft, 300) { mut p =>
            p.input_mask([bolts.Rect { x: 0, y: 0, width: 100, height: 40 }, bolts.Rect { x: 200, y: 0, width: 100, height: 40 }])
            p.button("Press", .Spawn { command: ["sh", "-c", "echo pressed >> HERE/pressed"] })
        }
    }
    if on(my, "through") {
        v.panel("through", out, .TopLeft, 300) { mut p =>
            p.pass_through(true)
            p.button("Press", .Spawn { command: ["sh", "-c", "echo pressed >> HERE/pressed"] })
        }
    }
    if on(my, "moved") {
        v.panel("moved", out, .TopLeft, 100) { mut p =>
            p.margins(bolts.Margins { top: 50, left: 70 })
            p.layer(if on(my, "below") { .Bottom } else { .Top })
            p.styled("red", filled(255, 0, 0, 0)) { mut q => q.text("Red") }
        }
    }
    if on(my, "stripes") {
        v.background("stripes", out) { mut p =>
            for i in 0u32..60 { p.styled("$i", bolts.Style { pad: .Some(0.0), radius: .Some(0.0), bg: .Some(if i % 2 == 0 { bolts.settings.Color { red: 255, green: 255, blue: 255 } } else { bolts.settings.Color { red: 0, green: 0, blue: 0 } }) }) { mut q => q.text(" ") } }
        }
    }
    if on(my, "frosted") {
        v.panel("frosted", out, .TopRight, 300) { mut p =>
            p.bg_alpha(0.2)
            if on(my, "blur") { p.blur(true) }
            for _ in 0u32..8 { p.text(" ") }
        }
    }
    if on(my, "keys") {
        v.overlay("keys", out, 200) { mut p =>
            p.inhibit_shortcuts(on(my, "inhibit"))
            p.text("Keys")
        }
    }
    if on(my, "previews") {
        v.panel("previews", out, .BottomRight, 260) { mut p =>
            for t in s.toplevels { if t.title == "Painted" { p.live_preview("window", .Toplevel { id: t.id.clone() }, 240, 150) } }
            for o in s.outputs { if o.name != out.name { p.live_preview("output", .Output { name: o.name.clone() }, 240, 150) } }
        }
    }
    if on(my, "named") {
        v.panel("named", out, .TopRight, 260) { mut p => p.live_preview("output", .Output { name: "HEADLESS-2" }, 240, 150) }
    }
    if on(my, "itself") {
        v.panel("itself", out, .BottomRight, 260) { mut p => p.live_preview("output", .Output { name: out.name.clone() }, 240, 150) }
    }
    if on(my, "moving") {
        v.panel("moving", out, .TopRight, 200) { mut p =>
            p.styled("box", if on(my, "blue") { filled(0, 0, 255, 1000) } else { filled(255, 0, 0, 1000) }) { mut q => q.text(" ") }
        }
    }
    if on(my, "toggles") {
        v.panel("toggles", out, .TopLeft, 200) { mut p =>
            p.layer(.Overlay)
            for t in s.toplevels {
                p.button("Minimize", .SetToplevelMinimized { id: t.id.clone(), minimized: !t.minimized })
                p.button("Maximize", .SetToplevelMaximized { id: t.id.clone(), maximized: !t.maximized })
                p.button("Fullscreen", .SetToplevelFullscreen { id: t.id.clone(), fullscreen: !t.fullscreen })
                p.button("Close", .CloseToplevel { id: t.id.clone() })
            }
        }
    }
    if on(my, "windows") {
        v.panel("windows", out, .BottomLeft, 300) { mut p =>
            for t in s.toplevels {
                p.button("Focus ${t.title}", .FocusToplevel { id: t.id.clone() })
                p.button("Close ${t.title}", .CloseToplevel { id: t.id.clone() })
            }
        }
    }
}
K
}
act() { "$bolts" ctl action "$1" || fail "ctl action $1"; }
show() { "$bolts" ctl emit show "$1" || fail "ctl emit show $1"; }
hide() { "$bolts" ctl emit hide "$1" || fail "ctl emit hide $1"; }
# painted TITLE COLOUR: a window in one colour. `repaint` gives it another.
painted() {
  [ -p "$here/$1" ] || mkfifo "$here/$1"
  foot -a "$1" -T "$1" sh -c 'printf "\033[?25l"; exec 3<>"$1"; while read -r c <&3; do printf "\033]11;#%s\007" "$c"; done' sh "$here/$1" 2>> "$here/foot.log" &
  repaint "$1" "$2"
}
repaint() { echo "$2" > "$here/$1"; }
# A window that writes down what it hears of the pointer.
listening() { : > "$here/clicks"; foot -a Listening -T Listening sh -c 'stty raw -echo; printf "\033[?1000h\033[?1006h"; exec cat > "$1"' sh "$here/clicks" 2>> "$here/foot.log" & }
clicked() { [ -s "$here/$1" ]; }
# tree TITLE FIELD...: what sway says about a window
tree() {
  swaymsg -rt get_tree | python3 -c '
import json, sys
def walk(n, ws):
    ws = n["name"] if n["type"] == "workspace" else ws
    if n.get("app_id") == sys.argv[1]: print(*[ws if f == "workspace" else eval("n" + f) for f in sys.argv[2:]])
    for c in n["nodes"] + n["floating_nodes"]: walk(c, ws)
walk(json.load(sys.stdin), "")' "$@"
}
tree_is() { [ "$(tree "${@:2}")" = "$1" ]; }
stays() { sleep "$3"; at "$2" "$4" "$5" && ok "$1" || fail "$1: not $2"; }
# `wtype` plugs in a keyboard for a moment, and niri doesn't always hear it. So press again until it works, or a few times to see that it doesn't.
press_shortcut() { wtype -M logo -k j -m logo; sleep 0.3; clicked shortcut; }
shortcut_works() { : > "$here/shortcut"; until_true 8 press_shortcut && ok "$1" || fail "$1: no shortcut"; }
shortcut_rests() { : > "$here/shortcut"; for _ in 1 2 3 4 5 6; do press_shortcut && fail "$1: it isn't inhibited"; done; ok "$1"; }
# asks NAME: how often Bolts sent such a request
asks() { grep -cE -- " -> $1" "$here/log"; }
in_sway_with_pointer() {
  in_sway; swaymsg -q focus output HEADLESS-1; swaymsg -q default_border none
  python3 examples/shell/pointer.py & pointer=$!
  trap 'kill $pointer; kill -9 ${supervisor:-} 2>/dev/null; kill $compositor' EXIT
}

wayland() {
  debug=1; in_sway_with_pointer; showing; start; bar "a bar on sway"
  # Opacity: half of 181818 and half of 204060.
  show glass; colour "a panel at half opacity" 1C2C3C 20 510; shot glass
  show clearer; colour "at a quarter" 1E364E 20 510
  hide clearer; colour "at half again" 1C2C3C 20 510; hide glass; colour "and gone" 204060 20 510

  # Margins and layers, and the zone that windows leave free.
  local opened; show moved; colour "margins move a panel" FF0000 80 95
  colour "by this much from the left" 204060 68 95; colour "and from the bar" 204060 80 80; shot margins
  painted Painted 00A000; colour "a window opens" 00A000 400 300; colour "below the panel" FF0000 80 95
  opened=$(opened); show below; colour "on the bottom layer it is behind the window" 00A000 80 95
  hide below; colour "and in front again" FF0000 80 95
  [ "$(opened)" = "$opened" ] && ok "in the same window" || fail "opened another"; hide moved
  until_true 5 tree_is 32 Painted '["rect"]["y"]' && ok "windows leave the bar free" || fail "at $(tree Painted '["rect"]')"
  show "wide zone"; until_true 5 tree_is 100 Painted '["rect"]["y"]' && ok "and as much as the config wants" || fail "at $(tree Painted '["rect"]')"
  hide "wide zone"; show "no zone"; until_true 5 tree_is 0 Painted '["rect"]["y"]' && ok "or nothing" || fail "at $(tree Painted '["rect"]')"; hide "no zone"
  swaymsg -q '[app_id="Painted"] kill'

  # Input. The panel is at 8, 40, and its hole from 100 to 200.
  listening; until_true 5 tree_is True Listening '["visible"]' || fail "no window"; sleep 0.5
  show hole; colour "a panel with a hole for the pointer" $background 158 45; shot hole
  click 158 57; until_true 5 clicked clicks && ok "a click in the hole reaches the window" || fail "no click"
  clicked pressed && fail "Bolts got it as well"; ok "and not Bolts"; : > "$here/clicks"
  click 40 57; until_true 5 clicked pressed && ok "one beside it reaches Bolts" || fail "no click"; : > "$here/pressed"
  click 280 57; until_true 5 clicked pressed && ok "and one on the other side" || fail "no click"; : > "$here/pressed"
  clicked clicks && fail "the window got them as well"; ok "and not the window"
  hide hole; show through; colour "a panel that lets all through" $background 158 45
  click 40 57; until_true 5 clicked clicks && ok "a click on it reaches the window" || fail "no click"
  clicked pressed && fail "Bolts got it as well"; hide through

  # Shortcuts.
  swaymsg -q "bindsym Mod4+j exec echo x >> $here/shortcut"
  show keys; "$bolts" ctl toggle keys; colour "an overlay" $background 400 290
  shortcut_works "a shortcut works while it is open"
  show inhibit; until_true 5 said 'inhibit_shortcuts\('; sleep 0.3
  sleep 0.3; shortcut_rests "but not while it inhibits them"
  "$bolts" ctl toggle keys; shortcut_works "and works once it is closed"

  # Actions on windows. The window is on workspace 2, because the other monitor has 1.
  painted Painted 00A000; until_true 5 tree_is True Painted '["focused"]' || fail "no second window"
  local id; id=$(tree Listening '["id"]')
  act "{\"FocusToplevel\":{\"id\":\"sway:$id\"}}"; until_true 5 tree_is True Listening '["focused"]' && ok "an action focuses a window" || fail "not focused"
  act "{\"SetToplevelFullscreen\":{\"id\":\"sway:$id\",\"fullscreen\":true}}"; until_true 5 tree_is 1 Listening '["fullscreen_mode"]' && ok "makes it fullscreen" || fail "not fullscreen"
  act "{\"SetToplevelFullscreen\":{\"id\":\"sway:$id\",\"fullscreen\":false}}"; until_true 5 tree_is 0 Listening '["fullscreen_mode"]' && ok "and takes it back" || fail "still fullscreen"
  act "{\"MoveToplevelToWorkspace\":{\"id\":\"sway:$id\",\"workspace\":1}}"; until_true 5 tree_is 1 Listening workspace && ok "moves it to another workspace" || fail "on $(tree Listening workspace)"
  act "{\"CloseToplevel\":{\"id\":\"sway:$id\"}}"; until_true 5 tree_is "" Listening '["id"]' && ok "and closes it" || fail "still open"

  # An animation of a second, from red to blue.
  swaymsg -q '[app_id="Painted"] kill'; show moving; colour "a red box" FF0000 720 60
  local c between=0; mark; show blue
  for _ in 1 2 3 4 5 6 7 8; do c=$(grim -g "720,60 1x1" - | magick - -format '%[hex:p{0,0}]' info:); [[ $c =~ ^(FF0000|0000FF) ]] || between=$((between + 1)); done
  [ $between -ge 2 ] && ok "turns blue over time ($between of 8 pictures in between)" || fail "no steps in between"
  colour "until it is blue" 0000FF 720 60; sleep 1.5
  local frames; frames=$(tail -n +$((seen + 1)) "$here/log" | grep -c -- 'Default Queue}  -> wl_surface.*frame(')
  local sent; sent=$(requests); sleep 3; [ "$(requests)" = "$sent" ] && ok "and rests after $frames frames" || fail "$(($(requests) - sent)) requests in 3 s after it"
  grep -q 'wl_display#1.error' "$here/log" && fail "a protocol error"; grep -q 'ended with' "$here/log" && fail "the shell ended"; ok "all in one shell"
}

# How often Bolts opened and closed what captures need. They have to be the same once nothing is captured.
sessions() { echo "$(asks 'ext_image_copy_capture_manager_v1.*create_session\(') $(asks 'ext_image_copy_capture_session_v1.*destroy\(')"; }
frames() { asks 'ext_image_copy_capture_frame_v1.*[.]capture\('; }
nothing_captured() { local made gone; read -r made gone < <(sessions); [ "$made" -gt "${1:-0}" ] && [ "$made" = "$gone" ]; }
captured() { local made gone; read -r made gone < <(sessions); [ $((made - gone)) = "$1" ]; }
# rests WHAT SECONDS: no picture is taken meanwhile
rests() { local a; a=$(frames); sleep "$2"; [ $(($(frames) - a)) -le "${3:-0}" ] && ok "$1" || fail "$1: $(($(frames) - a)) in $2 s"; }

previews() {
  debug=1; in_sway_with_pointer; showing; start; bar "a bar on sway"
  painted Painted 00A000; colour "a window" 00A000 400 300
  asks 'create_session' | grep -qx 0 && ok "nothing is captured without a preview" || fail "a session"
  # The panel ends 8 before the corner at 800, 533. The other monitor is as wide as 240 allows: 240 by 144.
  local x=660
  show previews; colour "a preview of it" 00A000 $x 300; colour "and one of the other monitor" 204060 $x 450; shot previews
  captured 2 && ok "with a session for each" || fail "sessions: $(sessions)"
  sleep 1; rests "a still window costs no pictures" 3 1
  repaint Painted A000A0; colour "it follows the window" A000A0 $x 300; shot previews-changed
  swaymsg -q output HEADLESS-2 bg '#C08000' solid_color; colour "and the monitor" C08000 $x 450
  local a; a=$(frames); for _ in $(seq 40); do repaint Painted 0000A0; sleep 0.02; repaint Painted 00A0A0; sleep 0.02; done
  a=$(($(frames) - a)); [ $a -le 40 ] && [ $a -ge 5 ] && ok "a busy window doesn't cost more than 15 a second ($a in about 2 s)" || fail "$a pictures"
  repaint Painted 00A000; colour "the last picture counts" 00A000 $x 300

  swaymsg -q '[app_id="Painted"] floating enable, resize set 200 400, move position 100 60'
  colour "a tall window keeps its shape: there is room beside it" $background 600 300; colour "and none above it" 00A000 $x 222; shot previews-tall
  swaymsg -q '[app_id="Painted"] floating disable'; colour "a wide one has its width again" 00A000 600 300

  # Everything that ends a preview.
  hide previews; until_true 5 nothing_captured && ok "without the panel nothing is captured" || fail "sessions: $(sessions)"
  show previews; colour "a panel that comes back" 00A000 $x 300; colour "shows both" C08000 $x 450
  local before; before=$(sessions); mark; edit 's/"Glass"/"Glas"/'; expect "a reload" building
  until_true 10 eval '[ "$(sessions)" != "'"$before"'" ]' && sleep 1; captured 2 && ok "closes its sessions and opens new ones" || fail "sessions: $before, then $(sessions)"
  repaint Painted A000A0; colour "which work" A000A0 $x 300
  before=$(sessions); mark; "$bolts" ctl emit crash; expect "a crash" 'config crashed'; sleep 1
  [ "$(sessions)" != "$before" ] && captured 2 && ok "closes them too" || fail "sessions: $before, then $(sessions)"
  repaint Painted 00A000; colour "and they work again" 00A000 $x 300; click 300 60
  swaymsg -q output HEADLESS-2 disable; until_true 5 captured 1 && ok "a monitor that leaves takes its session along" || fail "sessions: $(sessions)"
  swaymsg -q output HEADLESS-2 enable; colour "and has one again when it returns" C08000 $x 450
  hide previews; show named; colour "one that the config names" C08000 $x 110
  swaymsg -q output HEADLESS-2 disable; sleep 1; swaymsg -q output HEADLESS-2 bg '#00C0C0' solid_color; swaymsg -q output HEADLESS-2 enable
  colour "goes on after its monitor was away" 00C0C0 $x 110; hide named; swaymsg -q output HEADLESS-2 bg '#C08000' solid_color
  show previews; colour "the others are back" C08000 $x 450
  swaymsg -q '[app_id="Painted"] kill'; until_true 5 captured 1 && ok "so does a window that closes" || fail "sessions: $(sessions)"
  painted Painted 0000A0; colour "and one that opens" 0000A0 $x 300
  kill -9 "$(shell_pid)"; mark; expect "a shell that dies" 'ended with signal 9'; colour "comes back with its previews" 0000A0 $x 300 20
  kill -TERM "$supervisor"; wait "$supervisor"; grep -qE 'error|Error' <(grep 'wl_display#1' "$here/log") && fail "a protocol error"; ok "without a protocol error"
}

# The same with a compositor that only has the older protocol, for monitors.
previews_old() {
  debug=1; in_sway_with_pointer
  python3 examples/windows/without.py ext_image_copy_capture_manager_v1 old & pointer="$pointer $!"
  trap 'kill $pointer; kill -9 ${supervisor:-} 2>/dev/null; kill $compositor' EXIT
  until_true 5 test -S "$here/old" || fail "no proxy"
  showing; WAYLAND_DISPLAY=old start; bar "a bar on a poorer sway"
  local x=660 a; show named; colour "a preview of a monitor" 204060 $x 110
  a=$(asks 'zwlr_screencopy_manager_v1.*capture_output\('); [ "$a" -ge 1 ] && ok "with the older protocol" || fail "without it"
  swaymsg -q output HEADLESS-2 bg '#C08000' solid_color; colour "it follows it" C08000 $x 110; shot previews-old
  sleep 1; a=$(requests); sleep 3; [ $(($(requests) - a)) -le 0 ] && ok "and rests" || fail "$(($(requests) - a)) requests in 3 s"
  swaymsg -q output HEADLESS-2 disable; sleep 1; swaymsg -q output HEADLESS-2 bg '#00C0C0' solid_color; swaymsg -q output HEADLESS-2 enable
  colour "and goes on after its monitor was away" 00C0C0 $x 110
  hide named; colour "without the panel" 204060 $x 110; sleep 0.5
  [ "$(asks 'zwlr_screencopy_manager_v1.*capture_output\(')" = "$(asks 'zwlr_screencopy_frame_v1.*destroy\(')" ] && ok "nothing is captured" || fail "a picture is still asked for"
  grep -q 'wl_display#1.error' "$here/log" && fail "a protocol error"; grep -q 'ended with' "$here/log" && fail "the shell ended"; ok "all in one shell"
}

# --- niri ---

# window TITLE FIELD: what niri says about a window
window() { niri msg --json windows | python3 -c 'import json, sys; [print(eval("w" + sys.argv[2])) for w in json.load(sys.stdin) if w["title"] == sys.argv[1]]' "$@"; }
window_is() { [ "$(window "$2" "$3")" = "$1" ]; }

wayland_niri() {
  local width height; debug=1
  in_niri "binds { Super+J { spawn \"sh\" \"-c\" \"echo x >> $here/shortcut\"; }; }"
  showing; start; bar "a bar on niri"
  read -r width height < <(niri msg --json outputs | python3 -c 'import json, sys; [print(o["logical"]["width"], o["logical"]["height"]) for o in json.load(sys.stdin).values()]')

  show moved; colour "margins move a panel" FF0000 80 95; colour "by this much" 204060 68 95
  painted Painted 00A000; until_true 5 window_is True Painted '["is_focused"]' || fail "no window"
  niri msg action maximize-column; colour "a window opens" 00A000 80 $((height - 60)); colour "below the panel" FF0000 80 95
  show below; colour "on the bottom layer it is behind the window" 00A000 80 95; hide moved; hide below

  # The compositor blurs what is behind the panel, here stripes.
  niri msg action focus-workspace web; show stripes; show frosted; sleep 1; shot sharp
  # The largest step between two pixels of a column.
  contrast() { grim -g "$((width - 100)),50 1x60" - | magick - -colorspace gray -format '%[fx:round(255*(maxima-minima))]' info:; }
  local corner sharp; corner=$(picture $((width - 308)) 40 2 2); sharp=$(contrast); show blur; sleep 1; shot blurred
  [ "$sharp" -gt 150 ] && [ "$(contrast)" -lt $((sharp / 2)) ] && ok "blur softens what is behind (contrast $sharp, then $(contrast))" || fail "contrast $sharp, then $(contrast)"
  same "$corner" $((width - 308)) 40 2 2 && ok "but not outside of the round corners" || fail "square corners"
  hide blur; until_true 5 eval '[ "$(contrast)" = '"$sharp"' ]' && ok "and leaves when it is switched off" || fail "contrast $(contrast)"
  hide frosted; hide stripes; niri msg action focus-workspace chat

  show keys; "$bolts" ctl toggle keys; shortcut_works "a shortcut works while an overlay is open"
  show inhibit; sleep 0.3; shortcut_rests "but not while it inhibits them"
  "$bolts" ctl toggle keys; shortcut_works "and works once it is closed"

  # Previews. The window is on the left.
  show previews; colour "a preview of a window" 00A000 $((width - 130)) $((height - 80)); shot previews-niri
  repaint Painted A000A0; colour "follows it" A000A0 $((width - 130)) $((height - 80)); sleep 1; rests "and rests" 3 1
  hide previews; until_true 5 nothing_captured && ok "without the panel nothing is captured" || fail "sessions: $(sessions)"

  # Actions on windows.
  painted Other 808000; until_true 5 window_is True Other '["is_focused"]' || fail "no other window"
  show windows; colour "a panel with a button for each window" $background 100 $((height - 14)); shot windows
  local id; id=$(window Painted '["id"]')
  click 60 $((height - 98)); until_true 5 window_is True Painted '["is_focused"]' && ok "a click focuses a window" || fail "not focused"
  click 60 $((height - 26)); until_true 5 window_is "" Other '["id"]' && ok "a click closes the other" || fail "still open"
  hide windows; act "{\"MoveToplevelToWorkspace\":{\"id\":\"niri:$id\",\"workspace\":$(niri msg --json workspaces | python3 -c 'import json,sys; print([w["id"] for w in json.load(sys.stdin) if w["name"]=="web"][0])')}}"
  web() { [ "$(window Painted '["workspace_id"]')" = "$(niri msg --json workspaces | python3 -c 'import json,sys; print([w["id"] for w in json.load(sys.stdin) if w["name"]=="web"][0])')" ]; }
  until_true 5 web && ok "an action moves it to another workspace" || fail "still there"
  act "{\"FocusToplevel\":{\"id\":\"niri:$id\"}}"; until_true 5 focused '"web"' && ok "focus follows it there" || fail "not focused"
  size() { window Painted '["layout"]["window_size"]'; }
  # niri rounds a window's size up and the monitor's down.
  high() { [[ "$(size)" == "[$width, $1]" || "$(size)" == "[$width, $(($1 + 1))]" ]]; }
  local small; small=$(size)
  act "{\"SetToplevelFullscreen\":{\"id\":\"niri:$id\",\"fullscreen\":true}}"
  until_true 5 high "$height" && ok "fullscreen" || fail "size $(size), was $small"
  act "{\"SetToplevelFullscreen\":{\"id\":\"niri:$id\",\"fullscreen\":true}}"; sleep 1
  high "$height" && ok "asking twice changes nothing" || fail "size $(size)"
  # The button does the opposite of what the state says.
  show toggles; colour "a button knows that it is" $background 180 60; sleep 0.5; click 60 115; until_true 5 eval '[ "$(size)" = "'"$small"'" ]' && ok "and takes it back" || fail "size $(size), was $small"; hide toggles
  act "{\"SetToplevelMaximized\":{\"id\":\"niri:$id\",\"maximized\":true}}"; until_true 5 high $((height - 32)) && ok "maximized" || fail "size $(size)"
  act "{\"SetToplevelMaximized\":{\"id\":\"niri:$id\",\"maximized\":false}}"; until_true 5 eval '[ "$(size)" = "'"$small"'" ]' && ok "and back" || fail "size $(size), was $small"
  act "{\"CloseToplevel\":{\"id\":\"niri:$id\"}}"; until_true 5 window_is "" Painted '["id"]' && ok "closed" || fail "still open"
  grep -q 'wl_display#1.error' "$here/log" && fail "a protocol error"; grep -q 'ended with' "$here/log" && fail "the shell ended"; ok "all in one shell"
}

# --- labwc, which Bolts only knows over Wayland ---

wayland_labwc() {
  debug=1; mkdir -p "$here/labwc"; echo '<labwc_config/>' > "$here/labwc/rc.xml"
  labwc -C "$here/labwc" > "$here/compositor.log" 2>&1 & compositor=$!
  trap 'kill ${pointer:-}; kill -9 ${supervisor:-} 2>/dev/null; kill $compositor' EXIT
  until_true 10 socket 1 || { echo "FAIL  labwc did not start"; exit 1; }; export WAYLAND_DISPLAY
  python3 examples/shell/pointer.py & pointer=$!
  showing; start; bar "a bar on labwc"
  painted Painted 00A000; state() { wlrctl toplevel find app_id:Painted "$@"; }
  until_true 5 state && ok "a window" || fail "no window"
  show toggles; colour "a panel with what can be done to it" $background 180 60; sleep 0.5; shot toggles
  click 60 59; until_true 5 state state:minimized && ok "a click minimizes it" || fail "not minimized"
  sleep 0.3; click 60 59; until_true 5 state state:unminimized && ok "the next brings it back" || fail "still minimized"
  sleep 0.3; click 60 87; colour "another maximizes it" 00A000 1270 600; colour "up to the bar" $background 640 5
  sleep 0.3; click 60 87; colour "and back" 000000 1270 600
  sleep 0.3; click 60 115; colour "another makes it fullscreen, over the bar" 00A000 640 5
  sleep 0.3; click 60 115; colour "and back" $background 640 5
  show previews; colour "it has a preview" 00A000 1130 640; shot previews-labwc
  sleep 0.3; click 60 143; until_true 5 eval '! state' && ok "the last one closes it" || fail "still open"
  hide previews; until_true 5 nothing_captured && ok "nothing is captured any more" || fail "sessions: $(sessions)"
  grep -q 'wl_display#1.error' "$here/log" && fail "a protocol error"; grep -q 'ended with' "$here/log" && fail "the shell ended"; ok "all in one shell"
}

# --- What it costs to rest. Each is a shell of its own, so they can run at the same time. ---

# rest PREPARE...: CPU time in 60 s, once that has been done
rest() {
  local shell a b sent; debug=1; in_sway_with_pointer; showing; start; bar "a bar on sway"
  painted Painted 00A000; colour "a window" 00A000 400 300; "$@"; sleep 8
  shell=$(shell_pid); sent=$(requests); a=$(cpu "$shell"); b=$(cpu "$supervisor"); sleep 60
  a=$(($(cpu "$shell") - a)); [ $a -le 300 ] && ok "rests" || fail "$a ms of CPU time in 60 s"
  echo "      in 60 s: shell $a ms, supervisor $(($(cpu "$supervisor") - b)) ms, $(($(requests) - sent)) requests; load $(cut -d' ' -f1-3 /proc/loadavg)"
  echo "      memory: shell $(memory "$shell")GPU $(gpu "$shell") kB"
}
rest_bare() { rest true; }
rest_moved() { moved() { show moving; colour "a red box" FF0000 720 60; show blue; colour "turns blue" 0000FF 720 60; }; rest moved; }
rest_still() { still() { show previews; colour "a preview" 00A000 660 300; colour "and another" 204060 660 450; }; rest still; }
rest_hidden() { hidden() { show previews; colour "a preview" 00A000 660 300; hide previews; colour "is hidden" 00A000 660 450; }; rest hidden; }
# A preview of a window that never rests, which costs most.
rest_busy() {
  local shell a before; in_sway_with_pointer; showing; start; bar "a bar on sway"
  painted Painted 00A000; show previews; colour "a preview" 00A000 660 300; shell=$(shell_pid)
  (while :; do repaint Painted 00A000; sleep 0.03; repaint Painted 0000A0; sleep 0.03; done) & local busy=$!
  sleep 5; before=$(awk '/VmRSS/ { print $2 }' "/proc/$shell/status"); a=$(cpu "$shell"); sleep 40; kill $busy
  local after; after=$(awk '/VmRSS/ { print $2 }' "/proc/$shell/status")
  echo "      a preview of 1200 by 750 pixels, 15 times a second: $((($(cpu "$shell") - a) / 400)) % CPU; load $(cut -d' ' -f1-3 /proc/loadavg)"
  echo "      memory: $before kB, 40 s later $after kB, GPU $(gpu "$shell") kB"
  [ $((after - before)) -lt 4000 ] && ok "without using more and more" || fail "uses more and more"
}
