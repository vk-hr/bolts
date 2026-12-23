#!/usr/bin/env bash
# Sends notifications with the real notify-send to the service, on a private bus. It never touches
# your own buses. Usage, from the repository root:
#   nix develop -c nix shell nixpkgs#libnotify -c pkg/bolts/services/testdata/notifications-try.sh
set -u
cd "$(dirname "$0")/../../../.." || exit 1
unset DBUS_SESSION_BUS_ADDRESS DBUS_SYSTEM_BUS_ADDRESS
folder=$(mktemp -d /tmp/notes.XXXXXX)
trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$folder"' EXIT
blood build notifications_serve.main --dev -o "$folder/serve" || exit 1

export DBUS_SESSION_BUS_ADDRESS=unix:path=$folder/bus
dbus-daemon --config-file="$BOLTS_TEST_BUS" --nofork --address="$DBUS_SESSION_BUS_ADDRESS" 2> "$folder/bus.log" &
for _ in $(seq 50); do [ -S "$folder/bus" ] && break; sleep 0.1; done
"$folder/serve" > "$folder/log" 2>&1 &

# Checks that the last line of the log is like this.
expect() {
  for _ in $(seq 50); do
    tail -n 1 "$folder/log" | grep -qE "$2" && { echo "ok    $1"; return; }
    sleep 0.1
  done
  echo "FAIL  $1: expected '$2' at the end of:"; cat "$folder/log"; exit 1
}
# Checks what a command prints.
prints() {
  local got; got=$(timeout 5 "${@:3}" 2>&1); local code=$?
  [ "$got" = "$2" ] && [ $code = 0 ] && { echo "ok    $1"; return; }
  echo "FAIL  $1: exit $code, expected '$2', not:"; echo "$got"; cat "$folder/log"; exit 1
}

expect "gets the name" '^ready$'
notify-send --app-name=Mail --icon=mail-unread --action=yes=Yes --wait --expire-time=300 "Hello" $'<b>one</b> &amp; two\nthree' > "$folder/first" 2>&1 &
expect "shows it" '"app":"Mail","title":"Hello","body":"one & two\\nthree","icon":\{"id":1\},"urgency":"Normal","choices":\[\{"key":"yes","label":"Yes"\}\].*"toast":true'
expect "its time as a toast ends" '"title":"Hello".*"toast":false'
prints "prints the number" 2 notify-send --print-id --transient --expire-time=200 "Short"
expect "a transient one goes" '^state \[\{"id":1,'
prints "an action comes back" yes notify-send --action=yes=Yes --action=no=No "choose yes"
prints "so does the click itself" default notify-send --action=default=Open "open"
prints "--wait ends when the user closes it" "" notify-send --wait "close"
prints "a script chooses its number" 9999 notify-send --print-id --replace-id=9999 "Volume 1"
prints "and changes it" 9999 notify-send --print-id --replace-id=9999 --urgency=critical "Volume 2"
expect "in place" '^state \[\{"id":9999,"app":"notify-send","title":"Volume 2".*"urgency":"Critical".*\},\{"id":1,'

"$folder/serve" > "$folder/second" 2>&1 &
for _ in $(seq 50); do grep -q . "$folder/second" && break; sleep 0.1; done
grep -q '^problem Another program' "$folder/second" && echo "ok    a second server says that the name is taken" || { echo "FAIL  second server"; cat "$folder/second"; exit 1; }
