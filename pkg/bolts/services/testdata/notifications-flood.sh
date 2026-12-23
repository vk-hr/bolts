#!/usr/bin/env bash
# Measures what a flood of notifications costs the service: processor time, memory and redraws. On a
# private bus. Usage, from the repository root:
#   nix develop -c pkg/bolts/services/testdata/notifications-flood.sh
set -u
cd "$(dirname "$0")/../../../.." || exit 1
unset DBUS_SESSION_BUS_ADDRESS DBUS_SYSTEM_BUS_ADDRESS
folder=$(mktemp -d /tmp/notes.XXXXXX)
trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$folder"' EXIT
blood build notifications_serve.main --release -o "$folder/serve" || exit 1

export DBUS_SESSION_BUS_ADDRESS=unix:path=$folder/bus
dbus-daemon --config-file="$BOLTS_TEST_BUS" --nofork --address="$DBUS_SESSION_BUS_ADDRESS" 2> "$folder/bus.log" &
for _ in $(seq 50); do [ -S "$folder/bus" ] && break; sleep 0.1; done

echo "load average before: $(cut -d' ' -f1-3 /proc/loadavg) on $(nproc) processors"
# COUNT PER_SECOND IMAGE_SIDE, each with a new server.
for run in "5000 1000 0" "5000 1000 64" "5000 1000 256" "50000 1000000 0"; do
  "$folder/serve" > "$folder/log" 2>&1 & pid=$!
  for _ in $(seq 50); do grep -q ready "$folder/log" && break; sleep 0.1; done
  echo "== flood $run (count, per second, image side)"
  before=$(awk '/VmRSS/ {print $2}' "/proc/$pid/status")
  # shellcheck disable=SC2086
  "$folder/serve" flood $run &
  client=$!
  sleep 1; early=$(awk '/VmRSS/ {print $2}' "/proc/$pid/status")
  wait $client
  sleep 0.2
  awk -v hz="$(getconf CLK_TCK)" '{printf "service: %.2f s of processor time\n", ($14 + $15) / hz}' "/proc/$pid/stat"
  echo "memory: $before KB before, $early KB after 1 s, $(awk '/VmRSS/ {print $2}' "/proc/$pid/status") KB after, $(awk '/VmHWM/ {print $2}' "/proc/$pid/status") KB at most"
  echo "redraws: $(grep -c '^state' "$folder/log")"
  kill $pid; wait $pid 2>/dev/null || true
done
