set -eu
export BOLTS_ROOT=$PWD
D=$PWD/out/b1-recheck
XDG_RUNTIME_DIR=$(mktemp -d)
export XDG_RUNTIME_DIR XDG_CONFIG_HOME=$D/config XDG_CACHE_HOME=$D/cache XDG_STATE_HOME=$D/state XDG_DATA_HOME=$D/data
unset DISPLAY WAYLAND_DISPLAY WAYLAND_SOCKET NIRI_SOCKET DBUS_SESSION_BUS_ADDRESS SWAYSOCK HYPRLAND_INSTANCE_SIGNATURE
renderer=gl
if [[ ${SOFTWARE:-0} == 1 ]]; then
    renderer=pixman
    export LIBGL_ALWAYS_SOFTWARE=1 VK_DRIVER_FILES=$BOLTS_TEST_DRIVER
else
    export VK_DRIVER_FILES=/run/opengl-driver/share/vulkan/icd.d/intel_icd.x86_64.json
fi
mkdir -p "$XDG_CONFIG_HOME/bolts/shell"
test -n "$XDG_RUNTIME_DIR"
weston --backend=headless --renderer="$renderer" --refresh-rate=240000 --width=1440 --height=900 --socket=parent --idle-time=0 --no-config >"$D/weston.log" 2>&1 &
parent=$!
trap 'kill ${client:-} ${bg:-} ${nested:-} "$parent" 2>/dev/null || true' EXIT
sleep 1
test -S "$XDG_RUNTIME_DIR/parent"
WAYLAND_DISPLAY=parent niri -c tests/curves/config.kdl >"$D/niri.log" 2>&1 &
nested=$!
sleep 1
export WAYLAND_DISPLAY=wayland-1 NIRI_SOCKET=$XDG_RUNTIME_DIR/niri.wayland-1.$nested.sock
wayland-info >"$D/interfaces"
swaybg -c '#b6daf0' >"$D/bg.log" 2>&1 &
bg=$!
