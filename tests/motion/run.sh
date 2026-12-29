# Run from the project root under direnv. See README.md for dependencies.
set -eu
export BOLTS_ROOT=$PWD BIN=$PWD/out/b3/bolts
D=$PWD/out/b3/$1
mkdir "$D"
xml=$PROTOCOLS/stable/presentation-time/presentation-time.xml
wayland-scanner client-header "$xml" "$D/presentation.h"
wayland-scanner private-code "$xml" "$D/presentation.c"
clang -DTRACE_MOTION -shared -fPIC -I"$D" tests/curves/feedback.c "$D/presentation.c" -lwayland-client -ldl -o "$D/probe.so"
bus=$XDG_RUNTIME_DIR
export XDG_RUNTIME_DIR=$(mktemp -d) XDG_CONFIG_HOME=$D/config XDG_CACHE_HOME=$D/cache XDG_STATE_HOME=$D/state XDG_DATA_HOME=$D/data
unset DISPLAY WAYLAND_DISPLAY WAYLAND_SOCKET NIRI_SOCKET DBUS_SESSION_BUS_ADDRESS SWAYSOCK HYPRLAND_INSTANCE_SIGNATURE
export VK_DRIVER_FILES=/run/opengl-driver/share/vulkan/icd.d/intel_icd.x86_64.json
mkdir -p "$XDG_CONFIG_HOME/bolts/shell"
cp examples/widgets/motion/shell.blood "$XDG_CONFIG_HOME/bolts/shell/"
weston --backend=headless --renderer=gl --refresh-rate="${PARENT_MHZ:-60000}" --width=1440 --height=900 --socket=parent --idle-time=0 --no-config >"$D/weston.log" 2>&1 &
parent=$!
trap 'kill ${recorder:-} ${client:-} ${editor:-} ${nested:-} "$parent" 2>/dev/null || true' EXIT
sleep 1
test -S "$XDG_RUNTIME_DIR/parent"
WAYLAND_DISPLAY=parent wayland-info >"$D/parent"
WAYLAND_DISPLAY=parent niri -c tests/curves/config.kdl >"$D/niri.log" 2>&1 &
nested=$!
sleep 1
export WAYLAND_DISPLAY=wayland-1 NIRI_SOCKET=$XDG_RUNTIME_DIR/niri.wayland-1.$nested.sock
test -S "$NIRI_SOCKET"
niri msg outputs >"$D/output"
wayland-info >"$D/interfaces"
if [[ ${2:-} == idle ]]; then
    unit=bolts-motion-$$
    XDG_RUNTIME_DIR=$bus systemd-run --user --scope --unit="$unit" env XDG_RUNTIME_DIR="$XDG_RUNTIME_DIR" "$BIN" run --name test >"$D/live.log" 2>&1 &
    client=$!
    for attempt in {1..120}; do
        if "$BIN" ctl --name test call center 2>/dev/null; then break; fi
        kill -0 "$client"
        sleep .5
    done
    "$BIN" ctl --name test emit center volume
    sleep .09
    "$BIN" ctl --name test emit center music
    sleep 1
    test "$("$BIN" ctl --name test call center)" = "\"Music\""
    function sample {
        date -Ins
        XDG_RUNTIME_DIR=$bus systemctl --user show "$unit.scope" -p CPUUsageNSec -p MemoryCurrent
    }
    sample
    sleep 300
    sample
    XDG_RUNTIME_DIR=$bus systemctl --user stop "$unit.scope"
    exit 0
fi
kitty --config NONE -o hide_window_decorations=yes -o linux_display_server=wayland nvim -u NONE -i NONE --listen "$XDG_RUNTIME_DIR/editor" \
    -c 'set mouse=a' -c 'let g:clicks=0' -c 'inoremap <LeftMouse> <Cmd>let g:clicks+=1<CR>' -c startinsert >"$D/kitty.log" 2>&1 &
editor=$!
export XDG_DATA_DIRS=$D/data
LD_PRELOAD=$D/probe.so "$BIN" run --name test >"$D/live.log" 2>&1 &
client=$!
for attempt in {1..400}; do
    if nu -c 'open --raw ($env.XDG_CACHE_HOME | path dirname | path join live.log) | lines | where $it =~ "^present," | length | if $in < 1 {exit 1}' ; then break; fi
    kill -0 "$client"
    sleep .15
done
niri msg action maximize-column
sleep .5
function key { echo "$1" | python3 examples/shell/keyboard.py; sleep .15; }
function click { python3 tests/placement/click.py "$@"; }
function check_editor {
    actual=$(nvim --headless --server "$XDG_RUNTIME_DIR/editor" --remote-expr 'mode() .. ":" .. getline(1) .. ":" .. g:clicks' 2>&1)
    echo "editor $actual expected $1"
    test "$actual" = "$1"
}
function ctl { "$BIN" ctl --name test "$@"; }
function page { test "$(ctl call center)" = "\"$1\""; }
set -x
check_editor i::0
wf-recorder -f "$D/motion.mp4" >"$D/record.log" 2>&1 &
recorder=$!
sleep .4
grim "$D/calendar.png"
page Calendar
click 640 24 --down
sleep .4
page Music
grim "$D/music.png"
click 640 24 --up
sleep .4
page Calendar
click 640 24
sleep .4
grim "$D/chooser.png"
key 15
key 108
key 28
sleep .5
page Volume
grim "$D/volume.png"
key 30
check_editor i:a:0
click 490 28
check_editor i:a:1
ctl emit center notification
sleep .5
grim "$D/notification.png"
click 490 28
sleep .2
key 48
check_editor i:a:1
key 1
key 46
check_editor i:ac:1
click 640 24
sleep .25
click 410 240
key 32
check_editor i:acd:1
click 640 24
sleep .25
key '42 15'
key 28
sleep .4
page Music
for mode in notification volume calendar music notification volume; do
    ctl emit center "$mode"
    sleep .085
done
sleep .5
kill -INT "$recorder"
sleep .15
click 330 300 --move
wait "$recorder"
unset recorder
click 340 400 --move
CLIENT=$client python3 tests/motion/cycle.py >"$D/triggers"
nu tests/motion/report.nu "$D"
