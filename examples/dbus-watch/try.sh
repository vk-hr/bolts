#!/usr/bin/env bash
# Runs dbus-watch on a private bus, restarts the service that it follows, and calls it with dbus-send.
# It never touches your own buses. Usage, from the repository root:
#   nix develop -c examples/dbus-watch/try.sh
set -u
cd "$(dirname "$0")/../.."
unset DBUS_SESSION_BUS_ADDRESS DBUS_SYSTEM_BUS_ADDRESS
folder=$(mktemp -d /tmp/dbus.XXXXXX)
trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$folder"' EXIT
blood build dbus_watch.main --dev -o "$folder/dbus-watch" || exit 1

export DBUS_SESSION_BUS_ADDRESS=unix:path=$folder/bus
dbus-daemon --config-file="$BOLTS_TEST_BUS" --nofork --address="$DBUS_SESSION_BUS_ADDRESS" 2> "$folder/bus.log" &
bus_pid=$!
for _ in $(seq 50); do [ -S "$folder/bus" ] && break; sleep 0.1; done

# Checks that a file gets this many lines like that.
expect() {
  for _ in $(seq 50); do
    [ "$(grep -cE "$3" "$folder/$2")" = "${4:-1}" ] && { echo "ok    $1"; return; }
    sleep 0.1
  done
  echo "FAIL  $1: expected '$3' ${4:-1} times in:"; cat "$folder/$2"; exit 1
}
# Checks what dbus-send prints for a call.
call() {
  dbus-send --session --print-reply --reply-timeout=5000 --dest=org.example."$2" "${@:4}" > "$folder/answer" 2>&1
  grep -qE "$3" "$folder/answer" && { echo "ok    $1"; return; }
  echo "FAIL  $1: expected '$3' in:"; cat "$folder/answer"; exit 1
}
serve() { "$folder/dbus-watch" serve "$1" 2> "$folder/serve.log" & service_pid=$!; }

"$folder/dbus-watch" org.example.Thing /org/example/Thing org.example.Thing > "$folder/log" 2>&1 &
watch_pid=$!
expect "connects before the service runs" log '^connected as :1\.[0-9]+$'
serve 40
expect "shows the properties when it starts" log '^Level = 40, Title = "a thing"$'
call "the service takes a new level" Thing '^method return' /org/example/Thing org.example.Thing.SetLevel uint32:55
expect "follows the change" log '^Level = 55, Title = "a thing"$'
kill "$service_pid"
expect "notices that the service ended" log '^org.example.Thing is gone$'
serve 70
expect "follows the new one" log '^Level = 70, Title = "a thing"$'
call "the new one takes a level too" Thing '^method return' /org/example/Thing org.example.Thing.SetLevel uint32:71
expect "and is followed" log '^Level = 71, Title = "a thing"$'
kill "$service_pid"
expect "notices the second end" log '^org.example.Thing is gone$' 2

watch=/org/example/Watch
call "answers a call" Watch 'string "you said hello"' $watch org.example.Watch.Say string:hello
expect "and saw it" log '^someone says hello$'
call "describes itself" Watch '<method name="Say">' $watch org.freedesktop.DBus.Introspectable.Introspect
call "is found from the root" Watch '<node name="org"/>' / org.freedesktop.DBus.Introspectable.Introspect
call "says its properties" Watch 'uint32 6' $watch org.freedesktop.DBus.Properties.Get string:org.example.Watch string:Changes
call "answers a ping" Watch '^method return' $watch org.freedesktop.DBus.Peer.Ping
call "refuses wrong types" Watch 'Error org.freedesktop.DBus.Error.InvalidArgs' $watch org.example.Watch.Say int32:1
call "refuses an unknown method" Watch 'Error org.freedesktop.DBus.Error.UnknownMethod' $watch org.example.Watch.Shout
call "refuses an unknown object" Watch 'Error org.freedesktop.DBus.Error.UnknownObject' /org/example/No org.example.Watch.Say string:hello

# The bus has properties too, and wasn't written with this library.
"$folder/dbus-watch" org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus > "$folder/other" 2>&1 &
expect "reads another library's properties" other 'Interfaces = \["org.freedesktop.DBus'
kill "$bus_pid"
for _ in $(seq 50); do kill -0 "$watch_pid" 2>/dev/null || break; sleep 0.1; done
wait "$watch_pid"; code=$?
[ "$code" = 1 ] && echo "ok    ends when the bus does" || { echo "FAIL  exit $code"; cat "$folder/log"; exit 1; }
