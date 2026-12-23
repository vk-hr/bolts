#!/usr/bin/env bash
# Records testdata/ again, in a niri that nobody can see. Usage, from the repository root:
#   nix shell nixpkgs#cage nixpkgs#wlrctl -c nix develop -c pkg/wayland/conformance/record.sh
set -u
cd "$(dirname "$0")/../../.."
runtime=$(mktemp -d)
chmod 700 "$runtime"
cage_pid=
cleanup() {
  # cage waits for niri to leave, so end niri first.
  [ -n "$cage_pid" ] && pkill -P "$cage_pid" 2>/dev/null
  sleep 0.5
  [ -n "$cage_pid" ] && kill -9 "$cage_pid" 2>/dev/null
  rm -rf "$runtime"
}
trap cleanup EXIT
blood build wayland.conformance.main --dev -o "$runtime/record" || exit 1

unset WAYLAND_DISPLAY WAYLAND_SOCKET DISPLAY NIRI_SOCKET DBUS_SESSION_BUS_ADDRESS
export XDG_RUNTIME_DIR=$runtime
echo 'gestures { hot-corners { off; }; }' > "$runtime/niri.kdl"
WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 cage -- niri -c "$runtime/niri.kdl" > "$runtime/niri.log" 2>&1 &
cage_pid=$!
for _ in $(seq 100); do
  WAYLAND_DISPLAY=$(cd "$runtime" && ls -d wayland-[0-9] 2>/dev/null | sed -n 2p)
  [ -n "$WAYLAND_DISPLAY" ] && break
  sleep 0.1
done
[ -n "$WAYLAND_DISPLAY" ] || { echo "niri did not start"; exit 1; }
export WAYLAND_DISPLAY

"$runtime/record" > "$runtime/recording" &
record_pid=$!
sleep 2
# Move to the corner first, because wlrctl only moves relative to the current position.
wlrctl pointer move -5000 -5000; sleep 0.2; wlrctl pointer move 16 16; sleep 0.2
wlrctl pointer click left; sleep 0.5; wlrctl pointer click left
for _ in $(seq 50); do kill -0 "$record_pid" 2>/dev/null || break; sleep 0.1; done
kill "$record_pid" 2>/dev/null && { echo "the recording didn't end"; exit 1; }
wait "$record_pid" || exit 1
cp "$runtime/recording" pkg/wayland/conformance/testdata/niri.txt
