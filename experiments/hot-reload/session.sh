# Sourced by the test scripts. Starts a niri that nobody can see, as in ../layer-shell-bar/try.sh,
# and defines the checks they use.
live_runtime=$XDG_RUNTIME_DIR
runtime=$(mktemp -d)
chmod 700 "$runtime"
cage_pid= host_pid=
cleanup() {
  # cage waits for niri to leave, so end niri first. Only processes started here are touched.
  [ -n "$host_pid" ] && kill "$host_pid" 2>/dev/null
  if [ -n "$cage_pid" ]; then
    pkill -P "$cage_pid" 2>/dev/null
    kill "$cage_pid" 2>/dev/null
    for _ in $(seq 20); do kill -0 "$cage_pid" 2>/dev/null || break; sleep 0.1; done
    kill -9 "$cage_pid" 2>/dev/null
  fi
  rm -rf "$runtime"
}
trap cleanup EXIT

unset WAYLAND_DISPLAY WAYLAND_SOCKET DISPLAY NIRI_SOCKET DBUS_SESSION_BUS_ADDRESS
export XDG_RUNTIME_DIR=$runtime
[ "$XDG_RUNTIME_DIR" != "$live_runtime" ] || exit 1
WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 \
  cage -- niri -c "$PWD/../layer-shell-bar/nested.kdl" > out/niri.log 2>&1 &
cage_pid=$!
display=
for _ in $(seq 100); do
  display=$(cd "$runtime" && ls -d wayland-[0-9] 2>/dev/null | sed -n 2p)
  [ -n "$display" ] && break
  sleep 0.1
done
[ -n "$display" ] || { echo "niri did not start"; tail -5 out/niri.log; exit 1; }
export WAYLAND_DISPLAY=$display

failed=0
# Waits until the log has a line. Usage: expect <what it proves> <pattern>
expect() {
  for _ in $(seq 100); do
    grep -aqE "$2" out/host.log && { echo "ok    $1"; return; }
    sleep 0.1
  done
  echo "FAIL  $1"; failed=1
}
alive() { kill -0 "$host_pid" 2>/dev/null && echo "ok    $1" || { echo "FAIL  $1"; failed=1; }; }
shot() { sleep 0.4; grim -g "0,0 849x40" "out/$1.png"; }
