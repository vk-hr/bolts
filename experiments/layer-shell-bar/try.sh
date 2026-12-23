#!/usr/bin/env bash
# Builds the bar, runs it in a niri that nobody can see, clicks it and saves two screenshots in
# out/. Exits 0 only if the bar drew both frames.
#
# cage runs without a screen and shows niri, and niri shows the bar. The private runtime folder
# keeps all of it away from the live session: no windows, focus changes or pointer movement there.
set -u
cd "$(dirname "$0")"
mkdir -p out
blood build --dev -o out/layerbar || exit 1

live_runtime=$XDG_RUNTIME_DIR
runtime=$(mktemp -d)
chmod 700 "$runtime"
cage_pid=
cleanup() {
  # cage waits for niri to leave, so end niri first.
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
  cage -- niri -c "$PWD/nested.kdl" > out/niri.log 2>&1 &
cage_pid=$!

# cage takes the first socket and niri the second.
display=
for _ in $(seq 100); do
  display=$(cd "$runtime" && ls -d wayland-[0-9] 2>/dev/null | sed -n 2p)
  [ -n "$display" ] && break
  sleep 0.1
done
[ -n "$display" ] || { echo "niri did not start"; tail -5 out/niri.log; exit 1; }
export WAYLAND_DISPLAY=$display
sleep 1

# WIRE=1 also logs every Wayland message.
WAYLAND_DEBUG=${WIRE:-0} out/layerbar > out/bar.log 2>&1 &
bar_pid=$!
sleep 1.5
grim out/before.png
# Move to the corner first, because wlrctl only moves relative to the current position.
wlrctl pointer move -5000 -5000; sleep 0.1
wlrctl pointer move 200 15; sleep 0.2
wlrctl pointer click left; sleep 0.7
grim out/after.png

wait "$bar_pid"; code=$?
grep -av '^\[' out/bar.log
echo "exit $code"
exit "$code"
