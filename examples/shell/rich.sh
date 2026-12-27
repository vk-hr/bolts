# The part `rich` of try.sh: the configs in examples/widgets as they are, at scale 1.5 and at 1. `rich_rest` measures them
# without anybody at the mouse, for a finished program.

# try_widget NAME X WIDTH: puts that config in the place of the one that runs, until that part of the bar looks different
try_widget() {
  local was; rest_pointer; sleep 0.3; was=$(picture "$2" 0 "$3" 32)
  cp "examples/widgets/$1/shell.blood" "$config/shell/shell.blood"
  until_true 60 different "$was" "$2" 0 "$3" 32 && ok "a config: $1" || fail "no $1"
}
rest_pointer() { wlrctl pointer move -5000 -5000; wlrctl pointer move -5000 -5000; wlrctl pointer move 300 300; }
hover() { wlrctl pointer move -5000 -5000; wlrctl pointer move -5000 -5000; wlrctl pointer move "$1" "$2"; }
# How often the shell woke up.
wakes() { awk '/^voluntary_ctxt/ { print $2 }' "/proc/$(shell_pid)/status"; }
changes() { local was=$1 what=$2; shift 2; until_true 5 different "$was" "$@" && ok "$what" || fail "$what: nothing changed"; }
private_home() { export HOME=$here XDG_DATA_HOME=$here/data XDG_CONFIG_HOME=$here XDG_CACHE_HOME=$here/cache; }

rich() {
  local scale
  private_home; bus session; debug=1
  magick -size 300x300 "xc:#$cover" "$here/cover.png"
  in_sway_with_pointer; swaymsg -q output HEADLESS-2 disable
  trap 'kill -9 ${supervisor:-} 2>/dev/null; kill $(jobs -p) 2>/dev/null' EXIT
  config=$here/config; mkdir -p "$config/shell"; cp examples/widgets/calendar/shell.blood "$config/shell/"
  start; bar "the calendar's bar shows" 60
  stand player player demo "First song" "$here/cover.png"; sleep 1
  for scale in 1.5 1; do
    swaymsg -q output HEADLESS-1 scale $scale
    width=$(swaymsg -t get_outputs -r | python3 -I -c 'import json, sys; print(next(o["rect"]["width"] for o in json.load(sys.stdin) if o["name"] == "HEADLESS-1"))')
    echo "      at scale $scale"
    [ $scale = 1.5 ] || try_widget calendar 10 60
    a_calendar $scale; try_widget monitor $((width - 90)) 40; a_monitor $scale; try_widget media 10 60; a_media $scale
  done
  mark; edit 's/^        b.spacer()/        b.text(bolts.Label { text: "x", style: bolts.Style { font: .Some("no such font") } }); b.spacer()/'
  expect "a font that isn't there is named" 'There is no font called no such font' 60
  problem "also on the screen"; click 300 45; no_problem "until a click"
  click 40 16; sleep 1.5; no_problem "and not again"
  grep -q 'wl_display#1.error' "$here/log" && fail "a protocol error"; ok "without a protocol error"
  grep -q 'ended with' "$here/log" && fail "the shell ended"; ok "all in one shell"
}

a_calendar() {
  local before sent woke still
  still=$(wakes); sleep 4; still=$(($(wakes) - still))
  before=$(picture $((width - 90)) 38 80 16)
  hover $((width - 25)) 16
  changes "$before" "a tooltip shows below the clock" $((width - 90)) 38 80 16; shot "rich-tooltip-$1"
  # The clock wakes the shell every second, with or without a tooltip.
  sleep 0.5; sent=$(requests); woke=$(wakes); sleep 4; woke=$(($(wakes) - woke)); sent=$(($(requests) - sent))
  [ $woke -le $((still + 2)) ] && [ $sent -le 20 ] && ok "and is still for 4 s: $woke wakeups, $still without it, and $sent requests" || fail "not still: $woke wakeups, $still without it, and $sent requests"
  rest_pointer; until_true 5 same "$before" $((width - 90)) 38 80 16 && ok "it goes with the pointer" || fail "the tooltip stays"

  click $((width - 25)) 16; colour "a click opens the month" $background $((width - 276)) 60; sleep 0.3; shot "rich-calendar-$1"
  before=$(picture $((width - 200)) 40 120 20)
  click $((width - 28)) 50; changes "$before" "an arrow goes to the next" $((width - 200)) 40 120 20
  wlrctl pointer move -112 0; wlrctl pointer click left; sleep 0.6
  same "$before" $((width - 200)) 40 120 20 && fail "one click comes back"
  wlrctl pointer click left; sleep 0.05; wlrctl pointer click left
  until_true 5 same "$before" $((width - 200)) 40 120 20 && ok "a double click on its name comes back, and one click doesn't" || fail "no way back"
  click 300 300; until_true 5 at 204060 $((width - 276)) 60 || fail "the popup stays"
}

a_monitor() {
  local before
  sleep 5
  click $((width - 80)) 16; colour "a click opens its rings" $background $((width - 276)) 60; sleep 0.5; shot "rich-monitor-$1"
  # The rings change every 2 s, but not what is below the popup.
  before=$(picture $((width - 200)) 165 120 10)
  hover $((width - 140)) 60; sleep 1.2; shot "rich-ring-tooltip-$1"
  wlrctl pointer click left; changes "$before" "a click on them shows every core" $((width - 200)) 165 120 10; shot "rich-cores-$1"
  click 300 300; until_true 5 at 204060 $((width - 276)) 60 && ok "and one outside closes it, also after a tooltip" || fail "the popup stays"
}

a_media() {
  local before
  : > "$here/player"
  hover 40 16; wlrctl pointer click middle; heard "a middle click pauses" player PlayPause
  wlrctl pointer click right; heard "a right click skips" player Next
  wlrctl pointer click left; colour "a left click opens the card" $cover 60 100; rest_pointer; shot "rich-media-$1"
  before=$(picture 60 130 140 60)
  wlrctl pointer move -200 -100; changes "$before" "its controls show under the pointer" 60 130 140 60; shot "rich-controls-$1"
  : > "$here/player"; wlrctl pointer move 34 -33; sleep 0.2; wlrctl pointer click left; heard "and work" player Play
  # A corner of the cover is round.
  colour "the cover's corners are cut" $background 13 45
  click 500 500; until_true 5 at 204060 60 100 || fail "the card stays"
}

# For how long, and what each of them may use: the monitor looks at its files every 2 seconds.
rich_rest() {
  local widget shell woke used seconds=${SECONDS_OF_REST:-20}
  private_home; in_sway_with_pointer; swaymsg -q output HEADLESS-2 disable
  config=$here/config; mkdir -p "$config/shell"
  cp examples/widgets/calendar/shell.blood "$config/shell/"; start; bar "a bar" 60
  for widget in calendar monitor; do
    [ $widget = calendar ] || try_widget $widget 710 40
    rest_pointer; sleep 5
    shell=$(shell_pid); woke=$(wakes); used=$(cpu "$shell"); sleep "$seconds"
    echo "      $widget, $seconds s: $(($(cpu "$shell") - used)) ms of CPU time, $(($(wakes) - woke)) wakeups"
  done
}
