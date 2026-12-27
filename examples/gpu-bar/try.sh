#!/usr/bin/env bash
# Runs gpu-bar in a niri that nobody can see, checks what it draws, and clicks it. Usage, from the repository root:
#   nix shell nixpkgs#cage nixpkgs#wlrctl nixpkgs#grim nixpkgs#imagemagick -c nix develop -c examples/gpu-bar/try.sh
set -u
cd "$(dirname "$0")/../.."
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
blood build gpu_bar.main --dev -o "$runtime/gpu-bar" || exit 1

unset WAYLAND_DISPLAY WAYLAND_SOCKET DISPLAY NIRI_SOCKET DBUS_SESSION_BUS_ADDRESS
export XDG_RUNTIME_DIR=$runtime
cat > "$runtime/niri.kdl" <<'K'
hotkey-overlay { skip-at-startup; }
output "winit" { scale 1.5; }
layout { background-color "#204060"; }
gestures { hot-corners { off; }; }
K
WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 cage -- niri -c "$runtime/niri.kdl" > "$runtime/niri.log" 2>&1 &
cage_pid=$!
for _ in $(seq 100); do
  WAYLAND_DISPLAY=$(cd "$runtime" && ls -d wayland-[0-9] 2>/dev/null | sed -n 2p)
  [ -n "$WAYLAND_DISPLAY" ] && break
  sleep 0.1
done
[ -n "$WAYLAND_DISPLAY" ] || { echo "niri did not start"; exit 1; }
export WAYLAND_DISPLAY

expect() {
  for _ in $(seq 50); do grep -qE "$2" "$runtime/log" && { echo "ok    $1"; return; }; sleep 0.1; done
  echo "FAIL  $1: nothing like '$2' in:"; cat "$runtime/log"; exit 1
}
colour() {
  for _ in $(seq 30); do
    got=$(grim - | magick - -format "%[hex:p{$3,${4:-15}}]" info:)
    [[ "${got:0:6}" =~ ^($2)$ ]] && { echo "ok    $1"; return; }
    sleep 0.1
  done
  echo "FAIL  $1: expected $2, got $got"; exit 1
}
click() { wlrctl pointer click left; sleep 0.2; }
"$runtime/gpu-bar" > "$runtime/log" 2>&1 &
bar_pid=$!
expect "draws at the size the compositor asked for" '^drew [0-9]{3,}x30 as [0-9]+x45$'
expect "the frame reaches the screen" '^shown$'
width=$(sed -nE 's/^drew .* as ([0-9]+)x45$/\1/p' "$runtime/log" | tail -1)
# Real pixels: niri runs at scale 1.5.
colour "the left is blue" 3366FF $((width / 3 - 20))
colour "the empty part shows the background" 204060 $((width - 20))
colour "the middle mixes white with the background" "90A0B0|8F9FAF" $((width / 2))
# Move to the corner first, because wlrctl only moves relative to the current position.
wlrctl pointer move -5000 -5000; sleep 0.1; wlrctl pointer move 200 15
click
expect "receives a click" '^click 1$'
expect "resizes" '^drew [0-9]{3,}x60 as [0-9]+x90$'
colour "draws in the new colour" FF9933 $((width / 3 - 20))
colour "fills the new height" FF9933 $((width / 3 - 20)) 85
click
for _ in $(seq 30); do kill -0 "$bar_pid" 2>/dev/null || break; sleep 0.1; done
wait "$bar_pid"; code=$?
[ "$code" = 0 ] && echo "ok    closes after the second click" || { echo "FAIL  exit $code"; cat "$runtime/log"; exit 1; }
# Mesa complains about each driver that this machine has no GPU for.
[ -z "$(grep -vE '^(drew|shown|click|MESA: )' "$runtime/log")" ] || { echo "FAIL  unexpected output:"; cat "$runtime/log"; exit 1; }
exit 0
