#!/usr/bin/env bash
# Runs windows-demo in compositors that nobody can see, and checks what it draws and reports. Usage, from the repository root:
#   nix shell nixpkgs#{cage,sway-unwrapped,foot,wlrctl,wlr-randr,grim,imagemagick,python3} -c nix develop -c examples/windows/try.sh
#
# niri is what we care about, but without a screen it has only one output, which it can't turn off.
# So sway checks outputs that come and go.
set -u
cd "$(dirname "$0")/../.."
here=$PWD/examples/windows
work=$(mktemp -d)
chmod 700 "$work"
trap 'rm -rf "$work"' EXIT
blood build windows_demo.main --dev -o "$work/demo" || exit 1
unset WAYLAND_DISPLAY WAYLAND_SOCKET DISPLAY NIRI_SOCKET SWAYSOCK DBUS_SESSION_BUS_ADDRESS
export WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1

fail() { echo "FAIL  $1"; echo "The demo said:"; cat "$XDG_RUNTIME_DIR/log"; exit 1; }
# Waits for the Nth Wayland socket.
socket() {
  for _ in $(seq 100); do
    WAYLAND_DISPLAY=$(cd "$XDG_RUNTIME_DIR" && ls -d wayland-[0-9] 2>/dev/null | sed -n "$1p")
    [ -n "$WAYLAND_DISPLAY" ] && export WAYLAND_DISPLAY && return
    sleep 0.1
  done
  echo "FAIL  the compositor did not start"; exit 1
}
start_demo() {
  mkfifo "$XDG_RUNTIME_DIR/commands"
  : > "$XDG_RUNTIME_DIR/log"
  WAYLAND_DEBUG=1 "$work/demo" < "$XDG_RUNTIME_DIR/commands" >> "$XDG_RUNTIME_DIR/log" 2>> "$XDG_RUNTIME_DIR/requests" &
  demo=$!
  exec 3> "$XDG_RUNTIME_DIR/commands"
  expect "describes the outputs" "$1"
}
# Sends a command, after which only new output counts.
tell() { seen=$(wc -l < "$XDG_RUNTIME_DIR/log"); echo "$1" >&3; }
mark() { seen=$(wc -l < "$XDG_RUNTIME_DIR/log"); }
fresh() { tail -n +$((seen + 1)) "$XDG_RUNTIME_DIR/log"; }
seen=0
expect() {
  for _ in $(seq "${3:-50}"); do fresh | grep -qE "$2" && { echo "ok    $1"; return; }; sleep 0.1; done
  fail "$1: nothing like '$2'"
}
# colour WHAT COLOUR X Y [OUTPUT], in real pixels
colour() {
  local got
  for _ in $(seq 30); do
    got=$(grim ${5:+-o "$5"} - | magick - -format "%[hex:p{$3,$4}]" info:)
    [[ "${got:0:6}" =~ ^($2)$ ]] && { echo "ok    $1"; return; }
    sleep 0.1
  done
  fail "$1: expected $2, got $got"
}
quit_demo() {
  echo quit >&3
  for _ in $(seq 30); do kill -0 "$demo" 2>/dev/null || break; sleep 0.1; done
  kill -0 "$demo" 2>/dev/null && fail "does not end"
  wait "$demo" && echo "ok    ends without an error" || fail "ends with an error"
}

start_niri() {
  cat > "$XDG_RUNTIME_DIR/niri.kdl" <<'K'
hotkey-overlay { skip-at-startup; }
output "winit" { scale 1.5; }
layout { background-color "#204060"; }
gestures { hot-corners { off; }; }
K
  cage -- niri -c "$XDG_RUNTIME_DIR/niri.kdl" > "$XDG_RUNTIME_DIR/compositor.log" 2>&1 &
  compositor=$!
  # cage waits for niri to leave, so end niri first.
  trap 'pkill -P $compositor; sleep 0.5; kill -9 $compositor 2>/dev/null' EXIT
  socket 2
  NIRI_SOCKET=$(ls "$XDG_RUNTIME_DIR"/niri.*.sock); export NIRI_SOCKET
  start_demo '^outputs: winit [0-9]+x[0-9]+$'
}

in_niri() {
  start_niri
  tell "show top winit top 32 clear"
  expect "draws at scale 1.5" '^drew top [0-9]+x32 as [0-9]+x48 '
  tell "show side winit left 40"
  expect "a second surface leaves room for the first" '^drew side 40x[0-9]+ as 60x[0-9]+ '
  local width height
  width=$(sed -nE 's/^drew top .* as ([0-9]+)x.*/\1/p' "$XDG_RUNTIME_DIR/log")
  colour "the first is there" 3366FF $((width / 3 - 20)) 15
  colour "it mixes with the background" "90A0B0|8F9FAF" $((width / 2)) 15
  colour "it is empty where nothing is drawn" 204060 $((width - 20)) 15
  colour "the second is there, and opaque" 161618 55 300
  sleep 0.5
  local before; before=$(wc -l < "$XDG_RUNTIME_DIR/requests")
  sleep 3
  [ "$(wc -l < "$XDG_RUNTIME_DIR/requests")" = "$before" ] && echo "ok    says nothing while idle" || fail "not idle"
  tell "redraw top"
  colour "draws again when asked" FF9933 $((width / 3 - 20)) 15

  mark
  # To the corner first, because wlrctl only moves from where it is.
  wlrctl pointer move -5000 -5000; wlrctl pointer move 200 15
  wlrctl pointer click left; wlrctl pointer click middle; wlrctl pointer click right
  wlrctl pointer scroll 15 0; wlrctl pointer scroll 0 7
  expect "the pointer enters" '^pointer top .* Action.Enter$'
  expect "and moves" '^pointer top 200.0 15.0 Action.Motion$'
  for button in Left Middle Right; do
    expect "$button is pressed" "^pointer top 200.0 15.0 Action.Press .*Button.$button"
    expect "$button is released" "^pointer top 200.0 15.0 Action.Release .*Button.$button"
  done
  expect "scrolls down" '^pointer .*Scroll \{ right: 0.0, down: 15.0 \}'
  expect "scrolls right" '^pointer .*Scroll \{ right: 7.0, down: 0.0 \}'
  grep -q 'wp_cursor_shape_device_v1#.*set_shape([0-9]*, 1)' "$XDG_RUNTIME_DIR/requests" && echo "ok    sets the pointer's shape" || fail "no pointer shape"
  tell "cursor hand"; sleep 0.2
  grep -q 'wp_cursor_shape_device_v1#.*set_shape([0-9]*, 4)' "$XDG_RUNTIME_DIR/requests" && echo "ok    and changes it" || fail "no other pointer shape"
  mark; wlrctl pointer move 0 200
  expect "the pointer leaves" '^pointer top .* Action.Leave$'

  tell "show top winit top 50 clear"
  expect "resizes" '^drew top [0-9]+x50 as [0-9]+x75 '
  tell "show side winit bottom 20"
  expect "moves to another edge" '^drew side [0-9]{3,}x20 as [0-9]{3,}x30 '
  mark; niri msg output winit scale 2 > "$XDG_RUNTIME_DIR/niri-msg.log"
  expect "follows the scale" '^drew top [0-9]+x50 as [0-9]+x100 '
  expect "says that the logical size changed" '^outputs: winit '
  mark; WAYLAND_DISPLAY=wayland-0 wlr-randr --output HEADLESS-1 --custom-mode 1000x700
  expect "follows the output's size" '^drew top [0-9]+x50 as 99[0-9]x100 '
  tell "hide side"; tell "hide top"

  tell "cycle 20"; expect "opens and closes 20 times" '^cycled$' 300
  tell "stats"; expect "reports" '^stats' ; local early; early=$(fresh)
  tell "cycle 100"; expect "opens and closes 100 more" '^cycled$' 600
  tell "stats"; expect "reports" '^stats'; local late; late=$(fresh)
  echo "      $early"; echo "      $late"
  set -- $(echo "$early $late" | grep -oE '[0-9]+')
  [ $(($4 - $1)) -lt 5000 ] && [ "$5" = "$2" ] && [ "$6" = "$3" ] && echo "ok    without using more" || fail "uses more"
  quit_demo
}

# In logical pixels.
# To the corner first, because wlrctl only moves from where it is. Twice, because niri doesn't move the pointer for the
# first motion after a client closed its popup.
click() { wlrctl pointer move -5000 -5000; wlrctl pointer move -5000 -5000; wlrctl pointer move "$1" "$2"; wlrctl pointer click left; }
silent() { sleep 0.4; fresh | grep -qE "$2" && fail "$1: $2"; echo "ok    $1"; }
popups() {
  start_niri
  tell "show top winit top 32"; expect "a bar" '^drew top '
  local width; width=$(sed -nE 's/^drew top ([0-9]+)x.*/\1/p' "$XDG_RUNTIME_DIR/log" | head -1)
  tell "popup menu top 100 0 40 32 bottom 201 121"
  expect "a popup opens without a press" '^drew menu 201x121 as (301|302)x(181|182) '
  tell "hide menu"; tell "popup menu nothing 100 0 40 32 bottom 200 120"
  silent "one without a parent doesn't" '^drew menu'
  tell "hide menu"; click 110 16; expect "a press" 'Action.Release'
  tell "popup menu top 100 0 40 32 bottom 200 120"
  expect "a popup opens" '^drew menu 200x120 as 300x180 '
  grep -q 'xdg_popup#.*grab(' "$XDG_RUNTIME_DIR/requests" && echo "ok    with a grab" || fail "no grab"
  colour "below its button" 3366FF 155 100
  colour "with a gap" 204060 155 51
  tell "popup sub menu 0 40 200 20 right 90 60"; expect "a submenu opens" '^drew sub 90x60 '
  colour "beside its entry" 3366FF 460 120
  tell "popup menu top 100 0 40 32 bottom 200 160"; expect "a popup changes its size" '^drew menu 200x160 '
  colour "on screen" 3366FF 155 280
  mark; click 300 16; expect "a click on our bar" 'pointer top .*Action.Release'
  silent "closes nothing" dismissed
  mark; click 600 400; expect "a click outside closes the popup" '^dismissed menu'
  [ "$(fresh | grep dismissed | tr '\n' ' ')" = "dismissed sub dismissed menu " ] && echo "ok    after its submenu" || fail "another order"
  colour "both are gone" 204060 155 100

  click $((width - 20)) 16
  tell "popup menu top $((width - 30)) 0 20 32 bottom 200 120"; expect "at the edge" '^drew menu '
  colour "a popup stays on the monitor" 3366FF $(((width - 190) * 3 / 2)) 100
  tell "popup sub menu 0 40 200 20 right 90 60"; expect "and its submenu" '^drew sub '
  colour "goes to the other side" 3366FF $(((width - 290) * 3 / 2)) 120
  tell "hide top"; tell "hide sub"; tell "redraw top"; colour "they go with the bar" 204060 $(((width - 190) * 3 / 2)) 100

  tell "show top winit top 32"; tell "corner toast winit top-right 200 60"
  expect "a panel opens" '^drew toast 200x60 '
  colour "in its corner" 3366FF $(((width - 200) * 3 / 2)) 130
  colour "with a margin" 204060 $(((width - 4) * 3 / 2)) 80
  tell "picture 256 red"; tell "image toast 256"
  colour "a picture shows" FF0000 $(((width - 200) * 3 / 2)) 62
  tell "image top 256"; colour "on another surface too" FF0000 6 4
  tell "picture 256 green"; tell "redraw toast"; colour "it is replaced" 00FF00 $(((width - 200) * 3 / 2)) 62
  tell "corner new winit bottom-left 100 50"; tell "image new 256"; expect "a surface that opens later" '^drew new '
  local height; height=$(sed -nE 's/^outputs: winit [0-9]+x([0-9]+)$/\1/p' "$XDG_RUNTIME_DIR/log" | head -1)
  colour "has it as well" 00FF00 18 $(((height - 56) * 3 / 2))
  tell "picture 256 none"; tell "redraw top"; colour "it is forgotten" 3366FF 6 4
  tell "picture 257 red"; expect "a wrong number" 'BadImage|refused'
  quit_demo
}

in_sway() {
  cat > "$XDG_RUNTIME_DIR/sway.conf" <<'K'
output HEADLESS-1 resolution 1200x800 position 0,0 scale 1.5
output HEADLESS-2 resolution 1000x600 position 2000,0
output * bg #204060 solid_color
xwayland disable
K
  export SWAYSOCK=$XDG_RUNTIME_DIR/sway.sock
  WLR_HEADLESS_OUTPUTS=2 sway -c "$XDG_RUNTIME_DIR/sway.conf" > "$XDG_RUNTIME_DIR/compositor.log" 2>&1 &
  compositor=$!
  trap 'kill $compositor' EXIT
  socket 1
  for _ in $(seq 50); do [ "$(swaymsg -t get_outputs -r 2>/dev/null | grep -c '"scale": 1.5')" = 1 ] && break; sleep 0.1; done
  start_demo '^outputs:.* HEADLESS-1 800x533'

  tell "show one HEADLESS-1 top 32"; expect "draws on one output" '^drew one 800x32 as 1200x48 '
  tell "show two HEADLESS-2 right 40"; expect "and on the other" '^drew two 40x600 as 40x600 '
  tell "show three HEADLESS-1 bottom 20"; expect "a third surface" '^drew three 800x20 as 1200x30 '
  colour "one is there" 3366FF 300 15 HEADLESS-1
  colour "two is there" 3366FF 965 300 HEADLESS-2
  tell "stats"; expect "reports" '^stats'; echo "      with three surfaces: $(fresh)"

  mark; swaymsg -q output HEADLESS-1 disable
  expect "an output leaves" '^outputs: HEADLESS-2 1000x600$'
  tell "redraw one"; tell "redraw two"; expect "the other surface carries on" '^drew two '
  fresh | grep -q "drew one" && fail "drew a surface that is gone"
  mark; swaymsg -q output HEADLESS-1 enable
  expect "the output returns" '^outputs:.* HEADLESS-1 800x533'
  expect "and its surfaces" '^drew one 800x32 '
  expect "both of them" '^drew three 800x20 '
  colour "in the new colour" FF9933 300 15 HEADLESS-1

  # What is hidden isn't drawn.
  swaymsg -q focus output HEADLESS-1
  foot -o colors.alpha=1 sleep 60 2> "$XDG_RUNTIME_DIR/foot.log" &
  for _ in $(seq 50); do swaymsg -q '[app_id="foot"] fullscreen enable' 2>/dev/null && break; sleep 0.1; done
  sleep 0.5
  # The first may still get through.
  tell "redraw one"; sleep 0.3; mark
  for _ in 1 2 3 4 5; do echo "redraw one" >&3; sleep 0.1; done
  fresh | grep -q "drew one" && fail "draws while hidden"; echo "ok    a hidden surface isn't drawn"
  swaymsg -q '[app_id="foot"] kill'
  expect "until it is shown" '^drew one '

  mark
  while sleep 0.004; do echo "redraw one"; echo "redraw two"; done >&3 &
  local drawing=$!
  for i in $(seq 20); do
    swaymsg -q output HEADLESS-1 disable; sleep 0.0$((i % 7))
    swaymsg -q output HEADLESS-1 enable; sleep 0.$((i % 3 + 1))
  done
  kill $drawing
  kill -0 "$demo" 2>/dev/null || fail "ended"
  local slowest; slowest=$(fresh | sed -nE 's/^drew .* in ([0-9]+) ms$/\1/p' | sort -n | tail -1)
  # Longer than opening a renderer takes, and shorter than any wait for something that is gone.
  [ "$slowest" -lt 800 ] && echo "ok    outputs that leave while drawing block nothing: at most $slowest ms" || fail "blocked for $slowest ms"
  tell "redraw one"; expect "and all still works" '^drew one '
  quit_demo
}

without() {
  python3 "$here/without.py" "$1" "$1" &
  proxies+=($!)
  for _ in $(seq 100); do [ -S "$XDG_RUNTIME_DIR/$1" ] && break; sleep 0.05; done
  : > "$XDG_RUNTIME_DIR/log"
  { sleep 0.2; echo "show one HEADLESS-1 top 32"; sleep 1; echo quit; } | WAYLAND_DISPLAY=$1 timeout 10 "$work/demo" > "$XDG_RUNTIME_DIR/log" 2>&1
  mark; seen=0
}
in_poorer_sway() {
  printf 'output HEADLESS-1 resolution 1200x800 scale 1.5\nxwayland disable\n' > "$XDG_RUNTIME_DIR/sway.conf"
  export SWAYSOCK=$XDG_RUNTIME_DIR/sway.sock
  proxies=()
  sway -c "$XDG_RUNTIME_DIR/sway.conf" > "$XDG_RUNTIME_DIR/compositor.log" 2>&1 &
  compositor=$!
  trap 'kill $compositor "${proxies[@]}"' EXIT
  socket 1
  for _ in $(seq 50); do [ "$(swaymsg -t get_outputs -r 2>/dev/null | grep -c '"scale": 1.5')" = 1 ] && break; sleep 0.1; done
  without wp_fractional_scale_manager_v1; expect "whole scales without fractional ones" '^drew one 800x32 as 1600x64 ' 1
  without zxdg_output_manager_v1; expect "sizes from wl_output alone" '^outputs: HEADLESS-1 600x400$' 1
  without wp_cursor_shape_manager_v1; expect "no pointer shapes" '^drew one 800x32 as 1200x48 ' 1
  without zwlr_layer_shell_v1; expect "names what is missing" 'zwlr_layer_shell_v1' 1
}

# At the same time, because they mostly wait.
parts=(in_niri popups in_sway in_poorer_sway)
pids=()
for part in "${parts[@]}"; do
  mkdir -m 700 "$work/$part"
  (export XDG_RUNTIME_DIR=$work/$part; "$part") > "$work/$part.out" 2>&1 &
  pids+=($!)
done
status=0
for i in "${!parts[@]}"; do
  wait "${pids[$i]}" || status=1
  echo "== ${parts[$i]}"; cat "$work/${parts[$i]}.out"
done
[ "$(cat "$work"/*.out | grep -c '^FAIL')" = 0 ] || status=1
exit $status
