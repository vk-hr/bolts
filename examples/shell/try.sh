#!/usr/bin/env bash
# Runs `bolts` in compositors that nobody can see, and uses it only from outside: it edits files, clicks, and looks at
# the screen. Usage, from the repository root:
#   nix shell nixpkgs#{cage,sway-unwrapped,foot,wlrctl,wtype,grim,imagemagick,python3,hyprland} -c nix develop -c examples/shell/try.sh [PART...]
#
# Parts: use, crashes, popups, popups_away, ends, monitors, controls, services, switches, layouts, hyprland (without arguments all of them, four at a time), and on an idle
# machine, one at a time: harm, speed, idle. The parts services, switches, harm and idle download programs the first time.
# Set BOLTS to a finished program to try that one, such as `result/bin/bolts`.
# Set SHOTS to a folder to keep screenshots of the popups.
set -u
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
chmod 700 "$work"
trap 'rm -rf "$work"' EXIT
if [ -n "${BOLTS:-}" ]; then
  bolts=$(realpath "$BOLTS")
else
  bolts=$work/bolts
  blood build bolts.cli.main --dev -o "$bolts" || exit 1
  export BOLTS_ROOT=$PWD
fi
unset WAYLAND_DISPLAY WAYLAND_SOCKET DISPLAY NIRI_SOCKET SWAYSOCK HYPRLAND_INSTANCE_SIGNATURE
export WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1

fail() { echo "FAIL  $1"; [ -z "${SHOTS:-}" ] || grim "$SHOTS/failed-$(basename "$here").png"; echo "bolts said:"; grep -vE '^\[ *[0-9]+\.[0-9]+\]' "$here/log" | tail -n 40; exit 1; }
ok() { echo "ok    $1"; }
# until_true SECONDS COMMAND...
until_true() {
  local end=$((SECONDS + $1 + 1)); shift
  while [ $SECONDS -lt $end ]; do "$@" && return; sleep 0.05; done
  return 1
}
socket() { WAYLAND_DISPLAY=$(cd "$here" && ls -d wayland-[0-9] 2>/dev/null | sed -n "$1p"); [ -n "$WAYLAND_DISPLAY" ]; }

# in_niri [MORE CONFIG]
in_niri() {
  cat > "$here/niri.kdl" <<'K'
hotkey-overlay { skip-at-startup; }
output "winit" { scale 1.5; }
layout { background-color "#204060"; }
gestures { hot-corners { off; }; }
animations { off; }
workspace "chat"
workspace "web"
K
  [ -z "${1:-}" ] || echo "$1" >> "$here/niri.kdl"
  cage -- niri -c "$here/niri.kdl" > "$here/compositor.log" 2>&1 &
  compositor=$!
  # cage waits for niri to leave, so end niri first.
  trap 'kill -9 ${supervisor:-} 2>/dev/null; pkill -P $compositor; sleep 0.5; kill -9 $compositor 2>/dev/null' EXIT
  until_true 10 socket 2 || { echo "FAIL  niri did not start"; exit 1; }
  export WAYLAND_DISPLAY
  NIRI_SOCKET=$(ls "$here"/niri.*.sock); export NIRI_SOCKET
}
start() {
  export XDG_CACHE_HOME=$here/cache
  : "${config:=$here/config}"
  [ -d "$config" ] || "$bolts" init --config "$config" 2>> "$here/log" || fail "init"
  WAYLAND_DEBUG=${debug:-} "$bolts" run --config "$config" >> "$here/log" 2>&1 &
  supervisor=$!
}
# A config with a state. The example has none.
remembering() {
  config=$here/config; "$bolts" init --config "$config" 2>> "$here/log" || fail "init"
  cat > "$config/shell/shell.blood" <<'K'
/// A bar on every monitor. Click the clock to see the date.
namespace shell

/// What this config remembers. Bolts keeps it when the config changes.
@derive(Copy, std.Json)
pub struct State { show_date: bool = false }

/// What a click can mean here.
@derive(Copy)
pub enum Msg { ToggleDate }

/// Handles a click.
pub fn update(mut my: State, move msg: Msg, mut _cmds: bolts.Cmds<Msg>) {
    match msg {
        .ToggleDate => my.show_date = !my.show_date
    }
}

/// Describes the desktop. It runs again whenever something changes.
pub fn shell(s: bolts.State, my: State, mut v: bolts.Shell<Msg>) {
    for out in s.outputs {
        v.bar(out, .Top, 32) { mut b =>
            b.workspaces(out)
            b.title()
            b.spacer()
            b.button("Terminal", .Spawn { command: ["foot"] })
            b.send(s.clock.format(if my.show_date { "%A %d %B" } else { "%H:%M" }), .ToggleDate)
        }
    }
}
K
}
shell_pid() { pgrep -P "$supervisor" -f ' shell --config '; }

# Only what bolts says after `mark` counts for `said`.
mark() { seen=$(wc -l < "$here/log"); }
said() { tail -n +$((${seen:-0} + 1)) "$here/log" | grep -qE -- "$1"; }
expect() { until_true "${3:-10}" said "$2" && ok "$1" || fail "$1: nothing like '$2'"; }

# picture X Y WIDTH HEIGHT, in logical pixels
picture() { grim ${output:+-o "$output"} -g "$1,$2 $3x$4" -t ppm - | cksum; }
# colour WHAT COLOUR X Y, in logical pixels
at() { [[ "$(grim -g "$2,$3 1x1" - | magick - -format '%[hex:p{0,0}]' info:)" =~ ^($1) ]]; }
colour() { until_true "${5:-10}" at "$2" "$3" "$4" && ok "$1" || fail "$1: not $2 but $(grim -g "$3,$4 1x1" - | magick - -format '%[hex:p{0,0}]' info:)"; }
different() { [ "$(picture "${@:2}")" != "$1" ]; }
same() { ! different "$@"; }
# To the corner first, because wlrctl only moves from where it is. Twice, because niri doesn't move the pointer for the
# first motion after a client closed its popup.
click() { wlrctl pointer move -5000 -5000; wlrctl pointer move -5000 -5000; wlrctl pointer move "$1" "$2"; wlrctl pointer click left; }

# The default theme.
background=181818 panel=282828 red=AB4642
bar() { colour "$1" $background 400 16 "${2:-15}"; }
problem() { colour "$1" $red 1 45; }
no_problem() { colour "$1" 204060 1 45; }
edit() { sed -i "$1" "$config/shell/shell.blood"; }
opened() { grep -c 'get_layer_surface(' "$here/log"; }
focused() { niri msg --json workspaces | tr '{' '\n' | grep '"is_focused":true' | grep -q "$1"; }

use() {
  debug=1
  in_niri; remembering; start
  bar "the config shows a bar"
  local width; width=$(grim - | magick - -format '%[fx:w/1.5]' info:); width=${width%.*}
  colour "the focused workspace is marked" 7CAFC2 12 16
  colour "the rest of the screen is free" 204060 400 200
  foot -T "A title" sleep 100 2> "$here/foot.log" &
  local before; before=$(picture 130 0 200 32)
  until_true 5 different "$before" 130 0 200 32 && ok "a window's title shows" || fail "no title"
  click 85 16
  until_true 5 focused '"web"' && ok "a click on a workspace goes there" || fail "still on another workspace"
  niri msg action focus-workspace chat; until_true 5 focused '"chat"'
  wlrctl pointer move 0 300; sleep 0.3

  local clock=$((width - 200)); before=$(picture $clock 0 80 32)
  click $((width - 25)) 16
  until_true 5 different "$before" $clock 0 80 32 && ok "a click on the clock shows the date" || fail "no date"
  wlrctl pointer move 0 300; sleep 0.3
  local date windows; date=$(picture $((width - 100)) 0 100 32); windows=$(opened)
  mark; edit 's/"Terminal"/"T"/'
  before=$(picture $clock 0 20 32)
  until_true 10 said 'attach|commit' && sleep 1.5
  same "$date" $((width - 100)) 0 100 32 && ok "an edit keeps the state" || fail "the date is gone"
  edit 's/out, .Top, 32/out, .Top, 40/'
  colour "an edit shows" $background 400 38
  [ "$(opened)" = "$windows" ] && ok "in the same window" || fail "opened a window"
  edit 's/out, .Top, 40/out, .Top, 32/'; no_problem "and back"

  echo 'pub fn oops( {' >> "$config/shell/shell.blood"
  problem "a mistake shows on screen"; bar "beside the bar"
  colour "and hides other windows only while it is there" $panel 400 45
  sed -i '$d' "$config/shell/shell.blood"
  no_problem "it goes when it is fixed"

  mark; printf '[theme]\nscheme = "colors.toml"\n' > "$config/settings.toml"
  problem "a missing scheme is reported"
  expect "with its line" "^settings.toml:2: can't read colors.toml"
  { echo 'base00 = "#336699"'; for i in 1 2 3 4 5 6 7 9 A B C D E F; do echo "base0$i = \"#ffffff\""; done; echo 'base08 = "#ff0000"'; } > "$config/colors.toml"
  colour "a scheme changes the colours" 336699 400 16
  no_problem "without a problem"
  printf '[theme]\nscheme = "colors.toml"\nfont_size = "big"\n' > "$config/settings.toml"
  colour "a wrong value is reported" FF0000 1 45
  expect "with its line" '^settings.toml:3: theme.font_size: must be'
  said 'bolts: building' && fail "built for a setting"; ok "without a build"
  "$bolts" check --config "$config" > "$here/check" 2>&1 && fail "check finds nothing"
  grep -q '^settings.toml:3: theme.font_size' "$here/check" && ok "check finds it too" || fail "check: $(cat "$here/check")"
  click 300 60; no_problem "a click hides it"
  mark; edit 's/show_date: bool = false/show_date: bool/'
  expect "a missing default is explained" 'Every field of your `State` needs a default'
}

crashes() {
  # Let the first build become a good one.
  in_niri; remembering; start; bar "the config shows a bar"; sleep 5.5
  local good; good=$(picture 0 0 200 32)
  mark; edit 's/.ToggleDate => my.show_date = !my.show_date/.ToggleDate => assert my.show_date/'
  expect "builds" 'building'; sleep 2.5
  local width; width=$(grim - | magick - -format '%[fx:w/1.5]' info:)
  click $((${width%.*} - 25)) 16
  problem "a crash on click shows"; expect "with its line" 'shell/shell.blood:15'
  wlrctl pointer move 0 300
  until_true 5 same "$good" 0 0 200 32 && ok "and the bar is still there" || fail "no bar"
  click 85 16; until_true 5 focused '"web"' && ok "and works" || fail "a dead bar"
  niri msg action focus-workspace chat; wlrctl pointer move 0 300

  mark; edit 's/^pub fn shell(.*/&\n    assert false/'
  expect "a config that always crashes is refused" 'is bad'
  problem "and reported"; until_true 5 same "$good" 0 0 200 32 && ok "and the bar stays" || fail "no bar"
  mark; edit 's/^    assert false/    while true {}/'
  expect "one that hangs is ended" "didn't answer" 20
  expect "twice" 'is bad' 20
  bar "the last good one returns"; problem "with the reason"
  until_true 5 same "$good" 0 0 200 32 && ok "as it was" || fail "another bar"
  edit '/^    while true {}/d'; no_problem "all is well once it is fixed"

  mark; edit 's/^pub fn shell(.*/&\n    if s.window is .Some(w) \&\& w.title == "Trouble" { assert false }/'
  expect "a config that can't stand one window" 'building'; sleep 2.5
  foot -T Trouble sleep 100 2> "$here/foot.log" &
  local foot=$!
  problem "stops when it opens"; sleep 3
  [ "$(tail -n +$((seen + 1)) "$here/log" | grep -c 'config crashed')" -le 2 ] && ok "says so once" || fail "repeats itself"
  # The next try is at least a second after the last one, when the clock ticks.
  kill $foot; sleep 2.5; click 85 16
  until_true 5 focused '"web"' && ok "and works again without it" || fail "a dead bar"
}

# Busy for a while, and not only starting.
hangs() { for _ in 1 2 3 4 5 6 7 8; do [ "$(ps -o stat= -p "$(shell_pid)" | cut -c1)" = R ] || return 1; sleep 0.1; done; }
ends() {
  in_niri
  config=$here/config; "$bolts" init --config "$config" 2>> "$here/log"
  # It dies of SIGPIPE if it has our pipe.
  printf '#!/bin/sh\necho $$ > %s/program\nwhile sleep 0.2; do echo alive; echo alive >&2; done\n' "$here" > "$here/program.sh"
  chmod +x "$here/program.sh"; edit "s|\"foot\"|\"$here/program.sh\"|"
  start; bar "the bar shows"
  local width; width=$(grim - | magick - -format '%[fx:w/1.5]' info:)
  click $((${width%.*} - 110)) 16
  until_true 5 test -s "$here/program" && ok "a button starts a program" || fail "no program"
  local program; program=$(cat "$here/program")
  mark; edit 's/"Terminal"/"T"/'; expect "a reload" building; sleep 3
  kill -0 "$program" && ok "the program survives a reload" || fail "the program ended"
  local shell; shell=$(shell_pid); mark
  kill -SEGV "$shell"
  expect "a shell that ends" 'ended with signal 11'
  problem "is reported"; bar "and replaced"
  sleep 0.5; kill -0 "$program" && ok "the program survives that too" || fail "the program ended"
  [ "$(ps -o stat= -p "$program")" != Z ] || fail "a zombie"

  shell=$(shell_pid); kill -9 "$supervisor"
  until_true 2 eval '! kill -0 '"$shell"' 2>/dev/null' && ok "no shell without a supervisor" || fail "a shell is left"
  mark; edit 's/^pub fn shell(.*/&\n    while true {}/'; start
  expect "with a config" 'building'
  until_true 8 hangs && ok "that hangs" || fail "doesn't hang"
  shell=$(shell_pid); kill -9 "$supervisor"
  until_true 2 eval '! kill -0 '"$shell"' 2>/dev/null' && ok "none is left either" || fail "a shell is left"
  edit '/^    while true {}/d'; mark; start; bar "it starts again"
  shell=$(shell_pid); mark; edit 's/"T"/"Terminal"/'
  # In the middle of a build.
  until_true 5 said building; kill -TERM "$supervisor"
  wait "$supervisor" && ok "SIGTERM ends it without an error" || fail "ends with an error"
  kill -0 "$shell" 2>/dev/null && fail "a shell is left"
  pgrep -f "$here/cache" > "$here/left" && fail "still running: $(cat "$here/left")"; ok "with everything it started"
  kill -0 "$program" && ok "except the program" || fail "the program ended"
  kill "$program"
}

# The clock's popup is below the bar, at the right edge. `width` is that of the monitor.
open_clock() { click $((width - 25)) 16; colour "$1" $background $((width - 60)) 40; }
closed() { colour "$1" 204060 $((width - 60)) 40; }
popups() {
  debug=1
  in_niri
  config=$here/config; "$bolts" init --config "$config" 2>> "$here/log"
  printf '#!/bin/sh\necho started > %s/program\n' "$here" > "$here/program.sh"
  chmod +x "$here/program.sh"; edit "s|\"foot\", \"--hold\", \"cal\", \"--year\"|\"$here/program.sh\"|"
  start; bar "the example shows a bar"
  local width; width=$(grim - | magick - -format '%[fx:w/1.5]' info:); width=${width%.*}
  closed "without a popup"
  open_clock "a click on the clock opens a popup"
  grep -q 'xdg_popup#.*grab(' "$here/log" && ok "with a grab" || fail "no grab"
  sleep 0.3; [ -n "${SHOTS:-}" ] && grim "$SHOTS/popup.png"
  colour "it ends inside the monitor" 212121 $((width - 1)) 70
  mark; click 200 300; closed "a click outside closes it"; expect "because niri says so" 'xdg_popup#.*popup_done' 1
  open_clock "it opens again"
  wtype -k Escape; closed "Escape closes it"
  open_clock "it opens again"
  click $((width - 25)) 16; closed "a click on its button closes it"; sleep 0.5; closed "for good"
  open_clock "it opens again"
  click 400 16; closed "a click on the bar closes it"
  open_clock "it opens again"

  local before; before=$(picture $((width - 100)) 40 90 20)
  local windows; windows=$(grep -c 'layer_surface_v1#.*get_popup(' "$here/log")
  edit 's/%A, %d %B %Y/%Y %Y %Y %Y %Y %Y/'
  until_true 10 different "$before" $((width - 100)) 40 90 20 && ok "a reload changes it" || fail "no change"
  colour "while it is open" $background $((width - 60)) 40
  [ "$(grep -c 'layer_surface_v1#.*get_popup(' "$here/log")" = "$windows" ] && ok "in the same window" || fail "opened another"
  mark; click 200 300; closed "a click outside still closes it"

  open_clock "it opens again"
  echo 'pub fn oops( {' >> "$config/shell/shell.blood"
  problem "a mistake shows"; colour "above the popup" $panel $((width - 60)) 38
  sleep 0.3; [ -n "${SHOTS:-}" ] && grim "$SHOTS/problem.png"
  sed -i '$d' "$config/shell/shell.blood"; no_problem "until it is fixed"
  colour "which is still open" $background $((width - 60)) 40
  # The entry is the last thing in it.
  click $((width - 60)) 84
  until_true 5 test -s "$here/program" && ok "an entry starts a program" || fail "no program"
  closed "and closes the popup"

  mark; cat > "$config/shell/shell.blood" <<'K'
namespace shell
@derive(Copy, std.Json)
pub struct State {}
@derive(Copy)
pub enum Msg { Crash }
pub fn update(mut _my: State, move _msg: Msg, mut _cmds: bolts.Cmds<Msg>) { assert false }
pub fn shell(s: bolts.State, _my: State, mut v: bolts.Shell<Msg>) {
    v.bar(s.primary(), .Top, 32) { mut b =>
        b.spacer()
        b.popup("trouble", "Trouble") { mut p =>
            p.send("Crash, and some more words", .Crash)
            p.popup("below", "Below") { mut q => q.text("Deep") }
        }
    }
    v.panel("note", s.primary(), .BottomLeft, 200) { mut p => p.text("A panel") }
}
K
  expect "another config" building; colour "with a panel" $background 60 $(($(grim - | magick - -format '%[fx:floor(h/1.5)]' info:) - 14))
  open_clock "it has a popup"
  click $((width - 60)) 76; colour "a submenu opens to the side" $background $((width - 280)) 74
  sleep 0.3; [ -n "${SHOTS:-}" ] && grim "$SHOTS/submenu.png"
  mark; click $((width - 100)) 52
  expect "a crash in the popup" 'config crashed'; problem "is reported"
  colour "beside the bar" $background 400 16
  click 300 45; no_problem "a click hides that"; closed "the popup is gone"
  open_clock "and opens again"
  grep -q 'wl_display#1.error' "$here/log" && fail "a protocol error"; ok "without a protocol error"
}

in_sway() {
  cat > "$here/sway.conf" <<'K'
output HEADLESS-1 resolution 1200x800 position 0,0 scale 1.5
output HEADLESS-2 resolution 1000x600 position 2000,0
output * bg #204060 solid_color
xwayland disable
K
  export SWAYSOCK=$here/sway.sock
  WLR_HEADLESS_OUTPUTS=2 sway -c "$here/sway.conf" > "$here/compositor.log" 2>&1 &
  compositor=$!
  trap 'kill -9 ${supervisor:-} 2>/dev/null; kill $compositor' EXIT
  until_true 10 socket 1 || { echo "FAIL  sway did not start"; exit 1; }
  export WAYLAND_DISPLAY
}

popups_away() {
  local width=800
  in_sway
  python3 examples/shell/pointer.py &
  pointer=$!
  trap 'kill $pointer; kill -9 ${supervisor:-} 2>/dev/null; kill $compositor' EXIT
  start; bar "a bar"; open_clock "a popup opens on sway"
  for i in 1 2 3; do
    swaymsg -q output HEADLESS-1 disable; sleep 0.5
    colour "its monitor leaves ($i)" $background 2400 16
    swaymsg -q output HEADLESS-1 enable; bar "and returns ($i)"
    closed "without the popup"; open_clock "which opens again"
  done
  click 200 300; closed "a click outside closes it"
  grep -q 'ended with' "$here/log" && fail "the shell ended"; ok "all in one shell"
}

monitors() {
  in_sway; start
  bar "a bar without niri"; colour "and one on the other monitor" $background 2400 16
  for i in 1 2 3; do
    swaymsg -q output HEADLESS-1 disable; sleep 0.5
    colour "a monitor leaves ($i)" $background 2400 16
    swaymsg -q output HEADLESS-1 enable
    bar "and returns ($i)"
  done
  echo 'pub fn oops( {' >> "$config/shell/shell.blood"
  problem "a mistake shows on one monitor"; colour "and on the other" $red 2001 45
  swaymsg -q output HEADLESS-1 disable; sleep 0.5; swaymsg -q output HEADLESS-1 enable
  problem "also after it was away"
  sed -i '$d' "$config/shell/shell.blood"; no_problem "until it is fixed"
  mark; edit 's/^pub fn shell(.*/&\n    let _first = s.outputs[0]/'; expect "a config that needs a monitor" 'building'; sleep 2.5
  swaymsg -q output HEADLESS-1 disable; swaymsg -q output HEADLESS-2 disable
  expect "stops without one" 'config crashed'
  swaymsg -q output HEADLESS-1 enable; swaymsg -q output HEADLESS-2 enable
  bar "and works again with one"; colour "on both" $background 2400 16
  # Long enough to become a good build, which another config must not start with.
  sleep 3; until_true 5 grep -q . "$here/cache/bolts/good" || fail "no good build"
  kill -TERM "$supervisor"; wait "$supervisor"
  mark; config=$here/other; cp -r "$here/config" "$config"; echo 'pub fn oops( {' >> "$config/shell/shell.blood"
  start; expect "with no config that works" 'the build failed'
  problem "the problem still shows"; colour "on both" $red 2001 45
  at $background 400 16 && fail "the bar of another config"; ok "and nothing of another config"
}

# --- Services. The buses are private, and the programs on them are real where that is possible: see programs.nix. ---

# bus NAME: starts `session` or `system`
bus() {
  rm -f "$here/$1"
  dbus-daemon --config-file="$BOLTS_TEST_BUS" --nofork --address="unix:path=$here/$1" 2>> "$here/bus.log" &
  eval "$1_bus=$!"
  until_true 5 test -S "$here/$1" || fail "no $1 bus"
}
# Every name on the session bus.
names() { dbus-send --session --print-reply --dest=org.freedesktop.DBus / org.freedesktop.DBus.ListNames; }
owned() { names | grep -q "\"$1"; }
not_owned() { ! owned "$1"; }
stand() { local out=$1; shift; sleep 1000 | "$programs/bin/stand" "$@" > "$here/$out" 2>&1 & }
heard() { until_true 5 grep -qE -- "$3" "$here/$2" && ok "$1" || fail "$1: no '$3' in: $(tail -n 5 "$here/$2")"; }
# Icons of one color each, which can be found on the screen.
green=00C000 purple=C000C0 orange=FF8000 cyan=00C0C0 cover=F000A0 blue=0000FF accent=7CAFC2
icon() { mkdir -p "$here/data/icons/hicolor/$2x$2/$3"; magick -size "$2x$2" "xc:#$4" "$here/data/icons/hicolor/$2x$2/$3/$1.png"; }
# find COLOUR [X Y WIDTH HEIGHT]: the middle of what has it, as `fx` and `fy`
find() {
  local area=() at
  [ $# -gt 1 ] && area=(-g "$2,$3 $4x$5")
  at=$(grim "${area[@]}" -t ppm - | magick - -alpha off -fuzz 2% -fill black +opaque "#$1" -trim -format '%[fx:page.x<0?-1:round((page.x+w/2)/1.5)] %[fx:round((page.y+h/2)/1.5)]' info: 2>/dev/null)
  fx=$((${at% *} + ${2:-0})); fy=$((${at#* } + ${3:-0}))
  [ -n "$at" ] && [ "${at% *}" != -1 ]
}
shows() { until_true "${2:-5}" find "${@:3}" && ok "$1" || fail "$1: no ${*:3}"; }
hides() { until_true "${2:-5}" eval '! find '"${*:3}" && ok "$1" || fail "$1: ${*:3} is there"; }
right_click() { wlrctl pointer move -5000 -5000; wlrctl pointer move -5000 -5000; wlrctl pointer move "$1" "$2"; wlrctl pointer click right; }
shot() { sleep 0.3; [ -z "${SHOTS:-}" ] || grim "$SHOTS/$1.png"; }
# What is right of the clock's left edge has the same place always, and what is left of it moves.
in_bar() { echo 300 0 $((width - 360)) 32; }
below() { echo 0 33 "$width" 420; }
in_services() {
  bus session; bus system
  export HOME=$here XDG_DATA_HOME=$here/data XDG_DATA_DIRS=$here/none XDG_CONFIG_HOME=$here GSETTINGS_BACKEND=memory NO_AT_BRIDGE=1 QT_QPA_PLATFORM=wayland GDK_BACKEND=wayland
  icon mail-read 22 apps $green; icon mail-unread 22 apps $purple; icon application-exit 16 actions $orange; icon dialog-error 22 status $cyan
  magick -size 300x300 "xc:#$cover" "$here/cover.png"
  in_niri; config=$here/config
  "$bolts" init --config "$config" 2>> "$here/log" || fail "init"
  width=$(grim - | magick - -format '%[fx:w/1.5]' info:); width=${width%.*}
  # The programs leave when their bus does.
  trap 'kill -9 ${supervisor:-} 2>/dev/null; pkill -P $compositor; sleep 0.5; kill $(jobs -p) 2>/dev/null' EXIT
}
# The value of notifications, then of tray_watcher
switch() { printf '[theme]\n[services]\nnotifications = %s\ntray_watcher = %s\n' "$1" "$2" > "$config/settings.toml"; }
tray_menu() { shows "$1" 5 "$2" $(in_bar); right_click "$fx" 16; }

services() {
  local width fx fy before; in_services
  switch true true; start; bar "the example shows a bar"
  until_true 5 owned org.freedesktop.Notifications && until_true 5 owned org.kde.StatusNotifierWatcher && ok "it has both names" || fail "names: $(names)"

  before=$(picture $(in_bar)); stand upower upower
  until_true 5 different "$before" $(in_bar) && ok "a battery shows" || fail "no battery"

  # The tray, with real programs.
  "$programs/bin/tray-gtk" > "$here/gtk" 2>&1 & local gtk=$!
  "$programs/bin/tray-qt" > "$here/qt" 2>&1 & local qt=$!
  until_true 15 find $green $(in_bar) || fail "no GTK program"
  shows "a Qt program's icon, from pixels" 15 $blue $(in_bar)
  click "$fx" 16; heard "a click activates it" qt 'activated Trigger'
  tray_menu "a GTK program's icon, by its name" $green
  shows "a right click opens its menu, with an icon" 5 $orange $(below); shot menu
  local x=$((fx + 20)) y=$fy
  click $x $((y - 56)); heard "a check in it works" gtk 'chose Notify'
  hides "and closes it" 5 $orange $(below)
  tray_menu "again" $green; shows "the menu" 5 $orange $(below)
  before=$(picture 0 40 "$width" 300); click $x $((y - 28))
  until_true 5 different "$before" 0 40 "$width" 300 && ok "a submenu opens" || fail "no submenu"; shot submenu
  # It is right of the menu, and its first entry is beside its button.
  click $((x + 130)) $y; heard "a choice in it works" gtk 'chose Work'
  tray_menu "again" $green; shows "the menu" 5 $orange $(below)
  click $x $((y - 126)); heard "an entry works" gtk 'chose Receive'
  shows "and the program's icon wants attention" 5 $purple $(in_bar)
  tray_menu "the menu of the other one" $blue; shows "has its own pixels" 5 FF0000 $(below)
  click "$fx" "$fy"; heard "and works" qt 'chose Play'
  shows "its icon changes" 5 008000 $(in_bar)
  stand item item Item dialog-error
  tray_menu "a third one" $cyan; heard "hears that its menu opens" item '^Event 0 opened'
  sleep 0.5; click 100 300; heard "and that a click elsewhere closed it" item '^Event 0 closed'
  tray_menu "the menu" $purple; shows "again" 5 $orange $(below); click "$fx" "$fy"
  hides "a program that ends takes its icon along" 5 $purple $(in_bar)
  "$programs/bin/tray-gtk" > "$here/gtk" 2>&1 & gtk=$!
  shows "and brings it back" 15 $green $(in_bar)

  # Notifications.
  "$programs/bin/notify-send" -t 60000 -A yes=Yes "A question" "With a <b>body</b> &amp; more" > "$here/answer" &
  shows "a toast shows" 5 $accent $(below); shot toasts
  # Its edge and its button have this color. The button is what is inside.
  until_true 2 find $accent $((width - 340)) 85 200 30 || fail "no button"
  click "$fx" "$fy"; heard "a choice reaches the program" answer '^yes$'
  hides "and closes it" 5 $accent $(below)
  "$programs/bin/notify-send" -u critical -t 1 -i "$here/cover.png" "Critical" "It stays"
  shows "a critical one has another edge" 5 $red $(below); shows "and its picture" 5 $cover $(below)
  "$programs/bin/notify-send" -t 1500 "Short"
  shows "another one" 5 $accent $(below); hides "goes in time" 5 $accent $(below)
  shows "and the critical one stays" 1 $red $(below)
  find $cover $(below); click $((fx + 100)) "$fy"; hides "until a click" 5 $red $(below)
  click $((width - 188)) 16; shows "the list has the one that went in time" 5 $accent $(below); shot news
  click 100 300; hides "closes" 5 $accent $(below)

  # Media.
  stand player player demo "First song" "$here/cover.png"
  until_true 5 owned org.mpris.MediaPlayer2.demo || fail "no player"
  before=$(picture $(in_bar)); sleep 0.5
  find $blue $(in_bar) || find 008000 $(in_bar); local title=$((fx - 60))
  click $title 16; shows "a player's title opens its cover" 5 $cover $(below); shot media
  x=$fx y=$fy; click $((x + 145)) $((y + 24)); heard "with a button for the next song" player '^Next'
  click $((x + 90)) $((y + 24)); heard "and the previous one" player '^Previous'
  shows "while it stays open" 1 $cover $(below); click 100 300; hides "a click elsewhere closes it" 5 $cover $(below)
  # Left of a title that is as long as `First song`.
  click $((title - 101)) 16; heard "a click on the button pauses" player '^PlayPause'
  "$programs/bin/mpv" --no-config --ao=null --vo=null --loop --force-media-title="mpv" "$here/cover.png" --image-display-duration=inf > "$here/mpv" 2>&1 & local mpv=$!
  until_true 10 owned org.mpris.MediaPlayer2.mpv && ok "mpv plays too" || fail "no mpv: $(cat "$here/mpv")"
  # It puts its number in the name.
  local name; name=$(names | grep -o 'org.mpris.MediaPlayer2.mpv[^"]*')
  playback() { dbus-send --session --print-reply --dest="$name" /org/mpris/MediaPlayer2 org.freedesktop.DBus.Properties.Get string:org.mpris.MediaPlayer2.Player string:PlaybackStatus | grep -q "$1"; }
  sleep 0.5; find 008000 $(in_bar); click $((fx - 105)) 16
  until_true 5 playback Paused && ok "and a click on the button pauses it" || fail "mpv still plays"
  kill $mpv

  # A reload.
  mark; edit 's/"Terminal"/"T"/'; expect "after a reload" building; sleep 3
  shows "the tray is there" 1 $green $(in_bar)
  click $((width - 150)) 16; shows "and the notifications" 5 $accent $(below); click 100 300
  edit 's/"T"/"Terminal"/'; sleep 3

  # The bus.
  kill $session_bus $qt; hides "without its bus the tray is empty" 5 $green $(in_bar)
  expect "it says so once" 'no connection to the session bus'; sleep 4
  [ "$(grep -c 'connection to the session bus' "$here/log")" = 1 ] || fail "more than once"
  bus session
  until_true 35 owned org.freedesktop.Notifications && ok "when the bus is back, so are the names" || fail "no names"
  "$programs/bin/tray-gtk" > "$here/gtk" 2>&1 &
  shows "the tray" 15 $green $(in_bar); "$programs/bin/notify-send" "Again"; shows "and toasts" 5 $accent $(below)
  before=$(picture $(in_bar)); kill $system_bus
  until_true 5 different "$before" $(in_bar) && ok "without the other bus there is no battery" || fail "still a battery"
  bus system; stand upower upower
  until_true 10 same "$before" $(in_bar) && ok "and it returns" || fail "no battery"
  grep -q 'ended with' "$here/log" && fail "the shell ended"; ok "all in one shell"
}

# Switching them on and off, and other programs that want the same names.
switches() {
  local width fx fy; in_services
  start; bar "the example shows a bar"; sleep 1
  until_true 5 owned :1.0 && not_owned org.freedesktop.Notifications && not_owned org.kde.StatusNotifier && ok "it takes no name by default" || fail "names: $(names)"
  switch true true
  until_true 5 owned org.freedesktop.Notifications && until_true 5 owned org.kde.StatusNotifierWatcher && ok "switched on, it has both" || fail "names: $(names)"
  "$programs/bin/tray-gtk" > "$here/gtk" 2>&1 &
  shows "the tray shows" 15 $green $(in_bar)
  "$programs/bin/notify-send" "One"; shows "and a toast" 5 $accent $(below)
  switch false true
  until_true 5 not_owned org.freedesktop.Notifications && ok "notifications are switched off" || fail "names: $(names)"
  hides "without the toast" 5 $accent $(below); shows "and with the tray" 1 $green $(in_bar)
  stand other notifications; local other=$!; heard "another server gets the name" other '^owns'
  switch true false
  hides "without the tray" 5 $green $(in_bar); until_true 5 not_owned org.kde.StatusNotifier && ok "its names are free" || fail "names: $(names)"
  problem "the other server is a problem"; shot taken
  "$programs/bin/notify-send" "Two"; heard "which still gets them" other '^Notify'
  click 300 45; no_problem "a click hides it"
  mark; edit 's/"Terminal"/"T"/'; expect "after a reload" building; sleep 3; no_problem "it isn't there again"
  switch false false; sleep 1; switch true true; problem "but it is after switching it off and on"
  kill $other
  no_problem "it goes with the other server"
  "$programs/bin/notify-send" "Three"; shows "and Bolts has the next one" 5 $accent $(below)
  shows "and the tray again" 5 $green $(in_bar)
  printf '[theme]\nicons = "No such theme"\n' > "$config/settings.toml"
  mark; problem "an icon theme that isn't there is reported"; expect "with its line" '^settings.toml:2: there is no icon theme called No such theme' 1
  "$bolts" check --config "$config" > "$here/check" 2>&1; grep -q '^settings.toml:2: there is no icon theme' "$here/check" && ok "check finds it too" || fail "check: $(cat "$here/check")"
}

# during WHAT SECONDS PROGRAM...: how long the shell takes to answer while a program does this. It isn't a limit for
# slow machines, but nobody should have to wait a second.
during() {
  local what=$1 seconds=$2 worst rest before; shift 2; before=$(cpu "$shell")
  "$programs/bin/stand" ping "$seconds" > "$here/ping" 2>&1 & local ping=$!
  sleep 0.3; sleep 1000 | "$programs/bin/stand" "$@" > "$here/harm" 2>&1 & local harm=$!
  wait $ping; kill $harm 2>/dev/null
  read -r worst rest < "$here/ping"
  [ "${worst%%[!0-9]*}" -lt 1000 ] || fail "$what: $(cat "$here/ping")"
  ok "$what: longest $worst ms, 99 % within ${rest% *} ms, mean ${rest#* } ms, $((($(cpu "$shell") - before) / seconds / 10)) % CPU, $(awk '/VmRSS/ { print int($2 / 1024) }' "/proc/$shell/status") MB"
}
harm() {
  local width fx fy shell p; in_services; p=$here/pictures; mkdir "$p" "$here/svg"
  # All of them decode to 64 MB, and the PNG are small files.
  magick -size 4096x4096 xc:red "$p/flat.png"; magick -size 4096x4096 xc:'rgba(9,9,9,0.5)' "PNG32:$p/clear.png"
  magick -size 4096x4096 plasma: -interlace JPEG -quality 80 "$p/large.jpg"
  # These never end, are too large, or aren't pictures.
  mkfifo "$p/pipe.png"; ln -s /dev/zero "$p/zero.png"; truncate -s 20M "$p/huge.png"; head -c 100000 "$p/large.jpg" > "$p/cut.jpg"
  # As much as fits in the 32 KB that an SVG from a program's own folder may have.
  { echo '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">'; for _ in $(seq 650); do echo '<circle r="99" stroke="red" stroke-width="9e3"/>'; done; echo '</svg>'; } > "$here/svg/slow.svg"
  switch true true; start; bar "the example shows a bar"; until_true 5 owned org.freedesktop.Notifications; sleep 1; shell=$(shell_pid)
  echo "      load average: $(cut -d' ' -f1-3 /proc/loadavg)"
  during "nothing" 2 item Quiet none
  for f in "$p"/*; do during "a picture, ${f##*/}" 2 flood 1 "$f"; done
  during "a slow icon" 2 item Slow slow "$here/svg"
  during "a flood of text" 5 flood 1000000
  during "a flood of pictures" 6 flood 1000000 "$p"/*
  during "an icon that never stands still" 4 busy
  during "a message of 15 MB" 2 big 15000000; during "one of 40 MB" 2 big 40000000
  during "a message of 1.8 million structs" 5 many 1800000
  stand hanging hanging; tray_menu "a program that hangs" $cyan; heard "is asked for its menu" hanging '^AboutToShow'
  during "nothing, after all that" 2 item Quiet none
  click 85 16; until_true 5 focused '"web"' && ok "clicks still work" || fail "a dead bar"
  [ "$(shell_pid)" = "$shell" ] && ok "in the same shell" || fail "another shell"
}

speed() {
  in_niri; start; bar "the example shows a bar"; sleep 5.5
  local width times=() start took before; width=$(grim - | magick - -format '%[fx:w/1.5]' info:); width=${width%.*}
  for i in 1 2 3 4 5 6 7 8 9; do
    before=$(picture $((width - 160)) 8 90 16)
    start=$(date +%s%N)
    edit "s/b.button(\"[A-Za-z0-9]*\"/b.button(\"Try$i\"/"
    until_true 10 different "$before" $((width - 160)) 8 90 16 || fail "no change"
    took=$((($(date +%s%N) - start) / 1000000)); times+=("$took"); sleep 0.7
  done
  local sorted; sorted=$(printf '%s\n' "${times[@]}" | sort -n | tr '\n' ' ')
  echo "      from saving to the screen, in ms: $sorted"
  echo "      load average: $(cut -d' ' -f1-3 /proc/loadavg)"
  [ "$(echo "$sorted" | cut -d' ' -f5)" -lt 1000 ] && ok "half of them take less than a second" || fail "too slow"
  echo "      shell's memory after 10 builds: $(awk '/VmRSS/ { print $2 }' "/proc/$(shell_pid)/status") kB"
}

# CPU time in ms.
cpu() { awk -v hz="$(getconf CLK_TCK)" '{ print ($14 + $15) * 1000 / hz }' "/proc/$1/stat"; }
memory() { awk '/^(Rss|Pss):/ { printf "%s %s kB, ", $1, $2 }' "/proc/$1/smaps_rollup"; }
# One client of the GPU can have several descriptors, which all report the same.
gpu() { cat "/proc/$1"/fdinfo/* 2>/dev/null | awk '/^drm-client-id:/ { id = $2 } /^drm-total-/ && !/cycles/ { t[id "/" $1] = $2 } END { for (k in t) s += t[k]; print s }'; }
requests() { grep -c -- ' -> ' "$here/log"; }
idle() {
  local width fx fy shell sent a b
  debug=1
  in_services; switch true true; start; bar "the example shows a bar"; sleep 2
  shell=$(shell_pid); echo "      memory without programs: shell $(memory "$shell")GPU $(gpu "$shell") kB"
  # A battery, a player, a tray icon and 20 notifications, each with its own picture.
  stand upower upower; stand player player demo "First song" "$here/cover.png"; stand item item Item dialog-error
  for i in $(seq 20); do
    magick -size 200x200 "gradient:#$(printf %02x $((i * 12)))4080-#80FF40" "$here/$i.png"
    "$programs/bin/notify-send" -t 1 -i "$here/$i.png" "Number $i" "With a picture"
  done
  shows "with all services" 5 $cyan $(in_bar); click $((width - 188)) 16; shot many; click 100 300
  # From just after a new minute, so that the next one is at the end.
  sleep $(((62 - 10#$(date +%S)) % 60))
  sent=$(requests); a=$(cpu "$shell"); b=$(cpu "$supervisor")
  sleep 56
  [ "$(requests)" = "$sent" ] && ok "says nothing to the compositor within a minute" || fail "not idle: $(tail -n 5 "$here/log")"
  sleep 4
  [ "$(requests)" -gt "$sent" ] && ok "but draws the next one" || fail "a clock that stands still"
  echo "      load average: $(cut -d' ' -f1-3 /proc/loadavg)"
  echo "      CPU time in 60 s: shell $(($(cpu "$shell") - a)) ms, supervisor $(($(cpu "$supervisor") - b)) ms"
  echo "      memory: shell $(memory "$shell")supervisor $(memory "$supervisor")GPU $(gpu "$shell") kB"
}

controls() {
  local width height
  mkdir -p "$here/backlight/intel_backlight" "$here/data/applications"
  echo 1000 > "$here/backlight/intel_backlight/max_brightness"
  echo 500 > "$here/backlight/intel_backlight/brightness"
  printf '#!/bin/sh\necho launched > %s/launched\n' "$here" > "$here/demo.sh"
  chmod +x "$here/demo.sh"
  cat > "$here/data/applications/demo.desktop" <<K
[Desktop Entry]
Type=Application
Name=DemoApp
Exec=$here/demo.sh
K
  export BOLTS_BACKLIGHT_DIR=$here/backlight XDG_DATA_HOME=$here/data XDG_DATA_DIRS=$here/none
  in_niri
  config=$here/config; "$bolts" init --config "$config" 2>> "$here/log" || fail "init"
  start; bar "the M3 example shell shows a bar"
  width=$(grim - | magick - -format '%[fx:floor(w/1.5)]' info:)
  height=$(grim - | magick - -format '%[fx:floor(h/1.5)]' info:)

  until_true 5 test -S "$here/bolts/ctl.sock" && ok "ctl.sock is listening" || fail "no ctl.sock"
  local mode; mode=$(stat -c '%a' "$here/bolts/ctl.sock")
  [ "$mode" = "600" ] && ok "ctl.sock has mode 0600" || fail "ctl.sock mode is $mode, expected 600"

  "$bolts" ctl brightness +10% || fail "ctl brightness +10%"
  until_true 5 grep -qx '600' "$here/backlight/intel_backlight/brightness" && ok "ctl brightness +10% updates fake backlight" || fail "backlight is $(cat "$here/backlight/intel_backlight/brightness")"
  colour "brightness OSD shows" $background $((width - 80)) $((height - 30)) 5
  colour "brightness OSD clears after 1.5s" 204060 $((width - 80)) $((height - 30)) 5

  "$bolts" ctl brightness 80% || fail "ctl brightness 80%"
  until_true 5 grep -qx '800' "$here/backlight/intel_backlight/brightness" && ok "ctl brightness 80% sets fake backlight" || fail "backlight is $(cat "$here/backlight/intel_backlight/brightness")"

  colour "no launcher overlay initially" 204060 $((width / 2)) $((height / 2))
  "$bolts" ctl toggle launcher || fail "ctl toggle launcher open"
  colour "ctl toggle launcher opens overlay" "$background|$panel" $((width / 2)) $((height / 2)) 5
  "$bolts" ctl toggle launcher || fail "ctl toggle launcher close"
  colour "ctl toggle launcher closes overlay" 204060 $((width / 2)) $((height / 2)) 5

  "$bolts" ctl action '{"Invalid":true}' 2>/dev/null && fail "invalid ctl action succeeded" || ok "invalid ctl action exits non-zero"
  grep -q 'ended with' "$here/log" && fail "the shell ended"; ok "all in one shell"
}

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
  grep -q 'ended with' "$here/log" && fail "the shell ended"; ok "all in one shell"
}

parts=("$@")
[ $# = 0 ] && parts=(use crashes popups popups_away ends monitors controls services switches layouts hyprland)
if [[ " ${parts[*]} " =~ \ (services|switches|harm|idle)\  ]]; then
  programs=$(nix build --no-link --print-out-paths --impure --expr "import $PWD/examples/shell/programs.nix") || exit 1
fi
pids=()
for part in "${parts[@]}"; do
  # More at once would make their first builds slow, and the results less certain.
  while [ "$(jobs -rp | wc -l)" -ge 4 ]; do sleep 0.2; done
  mkdir -m 700 "$work/$part"
  (here=$work/$part; export XDG_RUNTIME_DIR=$here
  # Never the user's own buses or real backlight. Only `services` starts buses, and only `controls` creates a fake backlight.
  export DBUS_SESSION_BUS_ADDRESS=unix:path=$here/session DBUS_SYSTEM_BUS_ADDRESS=unix:path=$here/system BOLTS_BACKLIGHT_DIR=$here/no-backlight
  : > "$here/log"; "$part") > "$work/$part.out" 2>&1 &
  pids+=($!)
done
status=0
for i in "${!parts[@]}"; do
  wait "${pids[$i]}" || status=1
  echo "== ${parts[$i]}"; cat "$work/${parts[$i]}.out"
done
grep -q '^FAIL' "$work"/*.out && status=1
exit $status
