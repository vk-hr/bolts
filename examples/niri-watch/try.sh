#!/usr/bin/env bash
# Runs niri-watch against a real niri that nobody can see. Usage, from the repository root:
#   nix shell nixpkgs#cage nixpkgs#foot -c nix develop -c examples/niri-watch/try.sh
set -u
cd "$(dirname "$0")/../.."
runtime=$(mktemp -d)
chmod 700 "$runtime"
cage_pid=
cleanup() {
  # cage waits for niri to leave, so end niri first.
  kill $(jobs -p) 2>/dev/null
  [ -n "$cage_pid" ] && pkill -P "$cage_pid" 2>/dev/null
  sleep 0.5
  [ -n "$cage_pid" ] && kill -9 "$cage_pid" 2>/dev/null
  rm -rf "$runtime"
}
trap cleanup EXIT
blood build niri_watch.main --dev -o "$runtime/niri-watch" || exit 1

unset WAYLAND_DISPLAY WAYLAND_SOCKET DISPLAY NIRI_SOCKET DBUS_SESSION_BUS_ADDRESS
export XDG_RUNTIME_DIR=$runtime
cat > "$runtime/niri.kdl" <<'K'
hotkey-overlay { skip-at-startup; }
gestures { hot-corners { off; }; }
workspace "web"
workspace "chat"
K
WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 cage -- niri -c "$runtime/niri.kdl" > "$runtime/niri.log" 2>&1 &
cage_pid=$!
for _ in $(seq 100); do
  WAYLAND_DISPLAY=$(cd "$runtime" && ls -d wayland-[0-9] 2>/dev/null | sed -n 2p)
  NIRI_SOCKET=$(ls "$runtime"/niri.*.sock 2>/dev/null)
  [ -n "$WAYLAND_DISPLAY" ] && [ -n "$NIRI_SOCKET" ] && break
  sleep 0.1
done
[ -n "$NIRI_SOCKET" ] || { echo "niri did not start"; exit 1; }
export WAYLAND_DISPLAY NIRI_SOCKET

failed=0
expect() {
  for _ in $(seq 50); do [ "$(tail -1 "$runtime/log")" = "$2" ] && { echo "ok    $1"; return; }; sleep 0.1; done
  echo "FAIL  $1: expected '$2', got '$(tail -1 "$runtime/log")'"; failed=1
}
"$runtime/niri-watch" > "$runtime/log" 2>&1 &
watch_pid=$!
expect "the workspaces niri started with" "[1 web] 2 chat 3 | "
foot -T 'Ünïcode "quoted" 🦀' sleep 60 2>/dev/null &
expect "a window that opens" '[1 web] 2 chat 3 | Ünïcode "quoted" 🦀'
timeout 5 "$runtime/niri-watch" focus 2
expect "focusing a workspace from our side" "1 web [2 chat] 3 | "
niri msg action focus-workspace web
expect "focusing one from niri's side" '[1 web] 2 chat 3 | Ünïcode "quoted" 🦀'
niri msg action set-workspace-name work
expect "renaming one" '[1 work] 2 chat 3 | Ünïcode "quoted" 🦀'
niri msg action close-window
expect "closing the window" "[1 work] 2 chat 3 | "
pkill -P "$cage_pid"
for _ in $(seq 30); do kill -0 "$watch_pid" 2>/dev/null || break; sleep 0.1; done
kill -0 "$watch_pid" 2>/dev/null && { echo "FAIL  still running after niri left"; failed=1; } || echo "ok    ends when niri does"
exit $failed
