#!/usr/bin/env bash
# Verifies pkg/pipewire and examples/pw-list against a private PipeWire + WirePlumber instance.
# Never touches the user's live PipeWire session or state directory.
# Usage, from the repository root:
#   direnv exec . examples/pw-list/try.sh
set -euo pipefail
cd "$(dirname "$0")/../.."

dir=$(mktemp -d /tmp/pw-try.XXXXXX)
pw_pid=""
wp_pid=""
stream_pid=""
watch_pid=""

cleanup() {
  local rc=$?
  for pid in "$watch_pid" "$stream_pid" "$wp_pid" "$pw_pid"; do
    if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
      kill "$pid" 2>/dev/null || true
    fi
  done
  sleep 0.2
  for pid in "$watch_pid" "$stream_pid" "$wp_pid" "$pw_pid"; do
    if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
      kill -9 "$pid" 2>/dev/null || true
    fi
  done
  wait 2>/dev/null || true
  rm -rf "$dir"
  exit "$rc"
}
trap cleanup EXIT

blood build pw_list.main --dev -o "$dir/pw-list"

unset DBUS_SESSION_BUS_ADDRESS DBUS_SYSTEM_BUS_ADDRESS PIPEWIRE_REMOTE
export XDG_RUNTIME_DIR="$dir"
export PIPEWIRE_RUNTIME_DIR="$dir"
export XDG_STATE_HOME="$dir/state"
export XDG_CONFIG_HOME="$dir/config"
export XDG_CACHE_HOME="$dir/cache"
mkdir -p "$XDG_STATE_HOME" "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME"

expect_line() {
  local label="$1" file="$2" pattern="$3" count="${4:-1}"
  for _ in $(seq 80); do
    if [ -f "$file" ] && [ "$(grep -cE "$pattern" "$file" || true)" -ge "$count" ]; then
      echo "ok    $label"
      return 0
    fi
    sleep 0.1
  done
  echo "FAIL  $label: expected '$pattern' >=$count times in $file:"
  cat "$file" 2>/dev/null || true
  exit 1
}

start_stack() {
  rm -f "$dir/pipewire-0" "$dir/pipewire-0.lock" "$dir/pipewire-0-manager" "$dir/pipewire-0-manager.lock"
  pipewire >"$dir/pw.log" 2>&1 &
  pw_pid=$!
  for _ in $(seq 60); do [ -S "$dir/pipewire-0" ] && break; sleep 0.1; done
  [ -S "$dir/pipewire-0" ] || { echo "FAIL  pipewire socket did not appear"; cat "$dir/pw.log"; exit 1; }

  # Only the policy: the default profile would open the sound card of this machine.
  wireplumber -p policy >"$dir/wp.log" 2>&1 &
  wp_pid=$!
  # Wait for WirePlumber to register the 'default' metadata object
  for _ in $(seq 60); do
    if pw-dump 2>/dev/null | grep -q '"metadata.name": "default"'; then
      break
    fi
    sleep 0.1
  done
}

start_stack

# Create two null sinks and a virtual source
pw-cli create-node adapter '{ factory.name=support.null-audio-sink node.name=test-sink-1 node.description="Test Sink 1" media.class=Audio/Sink object.linger=true audio.channels=2 audio.position=[FL,FR] }' >/dev/null
pw-cli create-node adapter '{ factory.name=support.null-audio-sink node.name=test-sink-2 node.description="Test Sink 2" media.class=Audio/Sink object.linger=true audio.channels=2 audio.position=[FL,FR] }' >/dev/null
pw-cli create-node adapter '{ factory.name=support.null-audio-sink node.name=test-source-1 node.description="Test Source 1" media.class=Audio/Source/Virtual object.linger=true audio.channels=2 audio.position=[FL,FR] }' >/dev/null

# Start a dummy playback stream targeting test-sink-1 (silent null sink)
if command -v pw-cat >/dev/null 2>&1 && command -v python3 >/dev/null 2>&1; then
  python3 -c "
import wave
with wave.open('$dir/silence.wav', 'wb') as w:
    w.setnchannels(2); w.setsampwidth(2); w.setframerate(48000)
    w.writeframes(b'\x00' * (48000 * 4 * 15))
"
  pw-cat -p --target test-sink-1 -P '{ application.name="Test Player" node.name="test-playback" }' "$dir/silence.wav" >"$dir/stream.log" 2>&1 &
  stream_pid=$!
else
  pw-cli create-node adapter '{ factory.name=support.null-audio-sink node.name=test-stream-1 application.name="Test Player" media.class=Stream/Output/Audio object.linger=true audio.channels=2 audio.position=[FL,FR] }' >/dev/null
fi

# Start watcher
"$dir/pw-list" watch >"$dir/watch.log" 2>&1 &
watch_pid=$!

# 1. Lists outputs, inputs, and streams, and follows changes
expect_line "connects to private PipeWire" "$dir/watch.log" '^connected$' 1
expect_line "lists sink 1" "$dir/watch.log" '^sink .* name=test-sink-1 desc="Test Sink 1"$' 1
expect_line "lists sink 2" "$dir/watch.log" '^sink .* name=test-sink-2 desc="Test Sink 2"$' 1
expect_line "lists source 1" "$dir/watch.log" '^source .* name=test-source-1 desc="Test Source 1"$' 1
expect_line "lists playback stream" "$dir/watch.log" '^stream ' 1

# Dynamically add a third sink and confirm watch follows it
pw-cli create-node adapter '{ factory.name=support.null-audio-sink node.name=test-sink-3 node.description="Test Sink 3" media.class=Audio/Sink object.linger=true audio.channels=2 audio.position=[FL,FR] }' >/dev/null
expect_line "follows newly added sink" "$dir/watch.log" '^sink .* name=test-sink-3 desc="Test Sink 3"$' 1

# Grab sink IDs from one-shot pw-list
"$dir/pw-list" >"$dir/list.txt"
sink1_id=$(awk '/name=test-sink-1 / { for (i=1; i<=NF; i++) if ($i ~ /^[0-9]+$/) { print $i; exit } }' "$dir/list.txt")
sink2_id=$(awk '/name=test-sink-2 / { for (i=1; i<=NF; i++) if ($i ~ /^[0-9]+$/) { print $i; exit } }' "$dir/list.txt")
[ -n "$sink1_id" ] && [ -n "$sink2_id" ] || { echo "FAIL  could not parse sink IDs"; cat "$dir/list.txt"; exit 1; }

# 2. Set volume and mute, with wpctl agreeing
"$dir/pw-list" set-volume "$sink1_id" 50
expect_line "watch sees volume 50%" "$dir/watch.log" "^sink .* $sink1_id vol=50% name=test-sink-1" 1
wp_vol=$(wpctl get-volume "$sink1_id")
echo "$wp_vol" | grep -q 'Volume: 0.50' || { echo "FAIL  wpctl volume mismatch: $wp_vol"; exit 1; }
echo "ok    wpctl agrees on 50% volume ($wp_vol)"

"$dir/pw-list" set-mute "$sink1_id" on
expect_line "watch sees mute on" "$dir/watch.log" "^sink .* $sink1_id vol=50% MUTED name=test-sink-1" 1
wp_vol=$(wpctl get-volume "$sink1_id")
echo "$wp_vol" | grep -q '\[MUTED\]' || { echo "FAIL  wpctl mute mismatch: $wp_vol"; exit 1; }
echo "ok    wpctl agrees on mute on ($wp_vol)"

"$dir/pw-list" set-mute "$sink1_id" off
wp_vol=$(wpctl get-volume "$sink1_id")
if echo "$wp_vol" | grep -q '\[MUTED\]'; then echo "FAIL  wpctl unmute mismatch: $wp_vol"; exit 1; fi
echo "ok    wpctl agrees on mute off ($wp_vol)"

"$dir/pw-list" set-volume "$sink1_id" 125
wp_vol=$(wpctl get-volume "$sink1_id")
echo "$wp_vol" | grep -q 'Volume: 1.25' || { echo "FAIL  wpctl 125% volume mismatch: $wp_vol"; exit 1; }
echo "ok    wpctl agrees on 125% volume ($wp_vol)"

# 3. Switch the default output, with wpctl inspect @DEFAULT_AUDIO_SINK@ agreeing
"$dir/pw-list" set-default-sink "$sink1_id"
expect_line "watch sees test-sink-1 as default" "$dir/watch.log" '^sink   \* .* name=test-sink-1 ' 1
for _ in $(seq 40); do
  if wpctl inspect @DEFAULT_AUDIO_SINK@ 2>/dev/null | grep -q 'node.name = "test-sink-1"'; then
    break
  fi
  sleep 0.1
done
wpctl inspect @DEFAULT_AUDIO_SINK@ | grep -q 'node.name = "test-sink-1"' || { echo "FAIL  wpctl default sink != test-sink-1"; wpctl inspect @DEFAULT_AUDIO_SINK@; exit 1; }
echo "ok    wpctl agrees default sink is test-sink-1"

"$dir/pw-list" set-default-sink "$sink2_id"
expect_line "watch sees test-sink-2 as default" "$dir/watch.log" '^sink   \* .* name=test-sink-2 ' 1
for _ in $(seq 40); do
  if wpctl inspect @DEFAULT_AUDIO_SINK@ 2>/dev/null | grep -q 'node.name = "test-sink-2"'; then
    break
  fi
  sleep 0.1
done
wpctl inspect @DEFAULT_AUDIO_SINK@ | grep -q 'node.name = "test-sink-2"' || { echo "FAIL  wpctl default sink != test-sink-2"; wpctl inspect @DEFAULT_AUDIO_SINK@; exit 1; }
echo "ok    wpctl agrees default sink is test-sink-2"

# 4. Recover cleanly after PipeWire restarts
[ -n "$stream_pid" ] && kill "$stream_pid" 2>/dev/null || true
stream_pid=""
kill "$wp_pid" "$pw_pid" 2>/dev/null || true
wait "$wp_pid" "$pw_pid" 2>/dev/null || true
wp_pid=""
pw_pid=""

expect_line "watch notices PipeWire disconnect" "$dir/watch.log" '^disconnected$' 1

start_stack
pw-cli create-node adapter '{ factory.name=support.null-audio-sink node.name=after-restart-sink node.description="After Restart" media.class=Audio/Sink object.linger=true audio.channels=2 audio.position=[FL,FR] }' >/dev/null

expect_line "watch reconnects after PipeWire restart" "$dir/watch.log" '^connected$' 2
expect_line "watch lists sink created after restart" "$dir/watch.log" '^sink .* name=after-restart-sink desc="After Restart"$' 1

echo "ALL 4 PIPEWIRE TRIAL CRITERIA PASSED"
