# Run from the project root under direnv. See README.md for dependencies.
set -eu
export BOLTS_ROOT=$PWD BIN=$PWD/out/b2/bolts
D=$PWD/out/b2/$1
mkdir "$D"
xml=$PROTOCOLS/stable/presentation-time/presentation-time.xml
wayland-scanner client-header "$xml" "$D/presentation.h"
wayland-scanner private-code "$xml" "$D/presentation.c"
clang -shared -fPIC -I"$D" tests/curves/feedback.c tests/placement/remove.c "$D/presentation.c" -lwayland-client -ldl -o "$D/probe.so"
export XDG_RUNTIME_DIR=$(mktemp -d) XDG_CONFIG_HOME=$D/config XDG_CACHE_HOME=$D/cache XDG_STATE_HOME=$D/state XDG_DATA_HOME=$D/data
unset DISPLAY WAYLAND_DISPLAY WAYLAND_SOCKET NIRI_SOCKET DBUS_SESSION_BUS_ADDRESS SWAYSOCK HYPRLAND_INSTANCE_SIGNATURE
export VK_DRIVER_FILES=/run/opengl-driver/share/vulkan/icd.d/intel_icd.x86_64.json
mkdir -p "$XDG_CONFIG_HOME/bolts/shell"
nu -c 'open --raw examples/shell/attached/shell.blood | str replace "namespace shell.attached" "namespace shell" | save ($env.XDG_CONFIG_HOME | path join bolts shell shell.blood)'
weston --backend=headless --renderer=gl --refresh-rate=240000 --width=1440 --height=900 --socket=parent --idle-time=0 --no-config >"$D/weston.log" 2>&1 &
parent=$!
trap 'kill ${recorder:-} ${client:-} ${editor:-} ${nested:-} "$parent" 2>/dev/null || true' EXIT
sleep 1
test -S "$XDG_RUNTIME_DIR/parent"
WAYLAND_DISPLAY=parent niri -c tests/curves/config.kdl >"$D/niri.log" 2>&1 &
nested=$!
sleep 1
export WAYLAND_DISPLAY=wayland-1 NIRI_SOCKET=$XDG_RUNTIME_DIR/niri.wayland-1.$nested.sock
test -S "$NIRI_SOCKET"
niri msg outputs >"$D/output"
wayland-info >"$D/interfaces"
kitty --config NONE -o linux_display_server=wayland nvim -u NONE -i NONE --listen "$XDG_RUNTIME_DIR/editor" \
    -c 'set mouse=a' -c 'let g:clicks=0' -c 'inoremap <LeftMouse> <Cmd>let g:clicks+=1<CR>' -c startinsert >"$D/kitty.log" 2>&1 &
editor=$!
export REMOVE_OUTPUT=$XDG_RUNTIME_DIR/remove XDG_DATA_DIRS=$D/data
mkdir -p "$XDG_DATA_HOME/applications"
for number in {1..6}; do
    printf "[Desktop Entry]\nType=Application\nName=Tool %s\nExec=true\n" "$number" >"$XDG_DATA_HOME/applications/tool$number.desktop"
done
LD_PRELOAD=$D/probe.so "$BIN" run --name test >"$D/live.log" 2>&1 &
client=$!
for attempt in {1..400}; do
    if nu -c 'open --raw ($env.XDG_CACHE_HOME | path dirname | path join live.log) | lines | where $it =~ "^present," | length | if $in < 4 {exit 1}' ; then break; fi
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
function toggle { "$BIN" ctl --name test toggle launcher; sleep .35; }
set -x
check_editor i::0
grim "$D/closed.png"
wf-recorder -f "$D/focus.mp4" >"$D/record.log" 2>&1 &
recorder=$!
sleep .4
python3 tests/placement/toggle.py --first >"$D/first"
grim "$D/open.png"
key 30
check_editor i::0
grim "$D/typed.png"
key 1
key 48
check_editor i:b:0
click 640 745
check_editor i:b:1
click 130 416
check_editor i:b:2
click 26 416
sleep .3
key 30
click 640 747
niri msg layers
check_editor i:b:2
click 220 200
key 46
check_editor i:bc:2
niri msg action fullscreen-window
sleep .4
toggle
key 30
grim "$D/fullscreen.png"
check_editor i:bc:2
click 210 210
key 32
check_editor i:bcd:2
toggle
key 30
key 1
key 18
check_editor i:bcde:2
niri msg action fullscreen-window
sleep .4
kill -INT "$recorder"
wait "$recorder"
unset recorder
python3 tests/placement/toggle.py >"$D/triggers"
toggle
key 30
check_editor i:bcde:2
touch "$REMOVE_OUTPUT"
click 310 200 --move
sleep .4
niri msg layers
key 33
check_editor i:bcdef:2
click 640 745
check_editor i:bcdef:3
kill -0 "$client"
nu tests/placement/report.nu "$D"
nu tests/placement/geometry.nu "$D"
nu -c 'open --raw ($env.XDG_CACHE_HOME | path dirname | path join live.log) | lines | where $it =~ "^global_remove," | length | if $in != 1 {exit 1}'
