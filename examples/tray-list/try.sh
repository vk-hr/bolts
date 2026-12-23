#!/usr/bin/env bash
# Runs tray-list on a private bus with two real programs, one using GTK and one using Qt, in a compositor that nobody
# can see. It never touches your own session. The first run downloads the programs. Usage, from the repository root:
#   nix develop -c examples/tray-list/try.sh
set -u
cd "$(dirname "$0")/../.."
unset DBUS_SESSION_BUS_ADDRESS DBUS_SYSTEM_BUS_ADDRESS WAYLAND_DISPLAY WAYLAND_SOCKET DISPLAY SWAYSOCK NIRI_SOCKET
folder=$(mktemp -d /tmp/tray.XXXXXX)
programs=$(nix build --no-link --print-out-paths --impure --expr "import $PWD/examples/tray-list/programs.nix") || exit 1
trap 'kill $(jobs -p) 2>/dev/null; wait 2>/dev/null; rm -rf "$folder"' EXIT
list=$folder/tray-list
blood build tray_list.main --dev -o "$list" || exit 1

export HOME=$folder XDG_RUNTIME_DIR=$folder XDG_CONFIG_HOME=$folder XDG_CACHE_HOME=$folder XDG_DATA_HOME=$folder GSETTINGS_BACKEND=memory NO_AT_BRIDGE=1
export DBUS_SESSION_BUS_ADDRESS=unix:path=$folder/bus DBUS_SYSTEM_BUS_ADDRESS=unix:path=$folder/none
dbus-daemon --config-file="$BOLTS_TEST_BUS" --nofork --address="$DBUS_SESSION_BUS_ADDRESS" 2> "$folder/bus.log" &
echo 'xwayland disable' > "$folder/sway.conf"
WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 WLR_RENDERER=pixman "$programs/bin/sway" -c "$folder/sway.conf" > "$folder/sway.log" 2>&1 &
for _ in $(seq 100); do [ -S "$folder/bus" ] && [ -S "$folder/wayland-1" ] && break; sleep 0.1; done
[ -S "$folder/wayland-1" ] || { echo "FAIL  sway did not start"; cat "$folder/sway.log"; exit 1; }
export WAYLAND_DISPLAY=wayland-1 QT_QPA_PLATFORM=wayland GDK_BACKEND=wayland

# The last list that was printed.
last() { awk '/^--$/ { shown = text; text = ""; next } { text = text $0 "\n" } END { printf "%s", shown }' "$folder/$1"; }
# shows WHAT FILE LINE...: these lines are in the last list, in this order and without others between them.
shows() {
  local what=$1 file=$2 wanted; shift 2
  wanted=$(printf '%s\n' "$@")
  for _ in $(seq 80); do [[ $'\n'"$(last "$file")"$'\n' == *$'\n'"$wanted"$'\n'* ]] && { echo "ok    $what"; return; }; sleep 0.1; done
  echo "FAIL  $what: expected"; echo "$wanted"; echo "in:"; last "$file"; echo "programs said:"; cat "$folder"/{gtk,qt}.log; exit 1
}
# hears WHAT FILE LINE [TIMES]
hears() {
  for _ in $(seq 80); do [ "$(grep -cxF -- "$3" "$folder/$2")" = "${4:-1}" ] && { echo "ok    $1"; return; }; sleep 0.1; done
  echo "FAIL  $1: expected '$3' in:"; cat "$folder/$2"; exit 1
}
does() { local what=$1; shift; "$list" "$@" && echo "ok    $what" || { echo "FAIL  $what"; exit 1; }; }
# Without a network.
run() { unshare --map-current-user -n "$programs/bin/$1" > "$folder/$2" 2>&1 & }

"$list" --watcher > "$folder/list" 2> "$folder/list.err" & watcher=$!
sleep 0.3
run tray-gtk gtk.log; gtk=$!
shows "a GTK program's item and menu" list 'Mail (active, icon mail-read)' '  Receive' '  No new_mail (off)' '  ----' '  [x] Notify' '  Account >' '    (o) Home' '    ( ) Work' '  Quit <application-exit>'
run tray-qt qt.log; qt=$!
shows "a Qt program's, with pixels and a submenu that is filled late" list 'music (active, icon - 22x22 22x22)' '  Play <png 101 bytes>' '  Recent >' '    A song' '  ----' '  Stop (off)'
echo; last list | sed 's/^/      /'; echo

# These are hosts of another program's watcher.
does "choosing works" choose Mail Receive
hears "and the program hears it" gtk.log 'chose Receive'
shows "the item and its menu change" list 'Mail (wants attention, icon mail-read)' '  Receive' '  1 new (off)' '  ----' '  [x] Notify' '  Account >' '    (o) Home' '    ( ) Work' '  Quit <application-exit>' '  Mark as read'
does "a check" choose Mail Notify
shows "is off then" list '  [ ] Notify'
does "a radio in a submenu" choose Mail Work
shows "is on then" list '    ( ) Home' '    (o) Work'
"$list" choose Mail Secret 2>/dev/null & hidden=$!
does "an entry of the late submenu" choose music 'A song'
hears "and the program hears it" qt.log 'chose A song'
does "a click on the item" activate music
hears "and the program hears it" qt.log 'activated Trigger'
does "a click on one that only has a menu" activate Mail
wait $hidden && { echo "FAIL  chose a hidden entry"; exit 1; }; echo "ok    a hidden entry can't be chosen"

"$list" --watcher > "$folder/second" 2>&1 &
shows "a second list, while the first is the watcher" second 'music (active, icon - 22x22 22x22)'
kill $watcher; wait $watcher 2>/dev/null
does "the second takes over, and the programs register again" choose music Play
hears "and the program hears it" qt.log 'chose Play'
does "the other one too" choose Mail Quit
wait $gtk
shows "whose item goes when it ends" second 'music (active, icon - 22x22 22x22)' '  Play <png 101 bytes>'
last second | grep -q '^Mail' && { echo "FAIL  Mail is still there"; exit 1; }
[ -s "$folder/list.err" ] && { echo "FAIL  unexpected errors:"; cat "$folder/list.err"; exit 1; }
exit 0
