#!/usr/bin/env bash
# Records the messages on a private bus while dbus-send talks to it. Usage, from the repository root:
#   nix develop -c pkg/dbus/testdata/record.sh
set -eu
cd "$(dirname "$0")"
unset DBUS_SESSION_BUS_ADDRESS DBUS_SYSTEM_BUS_ADDRESS
folder=$(mktemp -d /tmp/dbus.XXXXXX)
trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$folder"' EXIT
export DBUS_SESSION_BUS_ADDRESS=unix:path=$folder/bus
dbus-daemon --config-file="$BOLTS_TEST_BUS" --nofork --address="$DBUS_SESSION_BUS_ADDRESS" &
for _ in $(seq 50); do [ -S "$folder/bus" ] && break; sleep 0.1; done
dbus-monitor --session --binary > "$folder/messages" &
for _ in $(seq 50); do [ -s "$folder/messages" ] && break; sleep 0.1; done
bus=(dbus-send --session --print-reply --dest=org.freedesktop.DBus /org/freedesktop/DBus)
"${bus[@]}" org.freedesktop.DBus.ListNames > /dev/null
"${bus[@]}" org.freedesktop.DBus.Introspectable.Introspect > /dev/null
"${bus[@]}" org.freedesktop.DBus.Properties.GetAll string:org.freedesktop.DBus > /dev/null
"${bus[@]}" org.freedesktop.DBus.GetNameOwner string:org.example.Missing 2> /dev/null || true
dbus-send --session --type=signal /org/example/Thing org.example.Thing.Changed \
  byte:255 boolean:true int16:-2 uint16:65535 int32:-3 uint32:4294967295 int64:-4 uint64:18446744073709551615 \
  double:0.5 string:'Ünïcode 🦀' objpath:/a/b array:string:one,two array:byte:1,2,3 \
  dict:string:int32:one,1,two,2 variant:string:inside
sleep 0.5
cp "$folder/messages" dbus-1.16.bin
