# Parts of try.sh for do not disturb with answers to notifications, and for the network with a stand-in for NetworkManager.
# tests/vm-network.nix has the real one.

# A config with a button at the left that writes the state to a file.
quiet_config() {
  printf '#!/bin/sh\nprintf "%%s\\n" "$@" > %s/state.new; mv %s/state.new %s/state\n' "$here" "$here" "$here" > "$here/tell"; chmod +x "$here/tell"
  cat > "$config/shell/shell.blood" <<K
namespace shell
pub fn shell(s: bolts.State, mut v: bolts.Shell) {
    v.bar(s.primary(), .Top, 32) { mut b =>
        b.button("State", .Spawn { command: ["$here/tell", if s.dnd { "quiet" } else { "loud" }, std.json.encode(s.network), std.json.encode(s.notifications)] })
        b.spacer()
    }
    v.toasts(s.primary(), .TopRight)
    v.panel("hotspot", s.primary(), .BottomLeft, 300) { mut p =>
        p.text_field("password", "Password", true)
        p.button("Hotspot", .StartHotspot { ssid: "Mine", password: .Some(p.field_text("password")) })
    }
}
K
}
state_has() { rm -f "$here/state"; click 25 16; until_true 1 test -s "$here/state" && grep -qE -- "$1" "$here/state"; }
state() { until_true "${3:-5}" state_has "$2" && ok "$1" || fail "$1: no '$2' in: $(cut -c 1-3000 "$here/state")"; }
state_lacks() { ! state_has "$1" && [ -s "$here/state" ]; }

# Where toasts are. The panel of `quiet_config` has the accent colour too.
corner() { echo 420 33 $((width - 420)) 300; }
# Do not disturb, and answers from a notification.
quiet() {
  local width fx fy; in_services
  quiet_config; switch true false; start; bar "a config with toasts" 45; until_true 5 owned org.freedesktop.Notifications || fail "no name"
  state "it starts without do not disturb" '^loud'
  "$programs/bin/notify-send" -t 60000 "Before"; shows "a toast shows" 5 $accent $(corner)
  "$bolts" ctl dnd on || fail "ctl dnd on"
  hides "do not disturb takes it away" 5 $accent $(corner); state "the state says so" '^quiet'
  "$programs/bin/notify-send" -u critical "Critical"; "$programs/bin/notify-send" "Normal"
  timeout 5 "$programs/bin/notify-send" -e -w "Transient" && ok "a transient one is over at once" || fail "still waiting"
  state "the others are in the list" '"title":"Normal".*"title":"Critical".*"title":"Before"'
  find $accent $(corner) || find $red $(corner) && fail "a toast"; ok "without a toast"
  edit 's/"quiet"/"still quiet"/'; state "it is still on after a reload" '^still quiet' 30
  switch false false; until_true 5 not_owned org.freedesktop.Notifications; switch true false; until_true 5 owned org.freedesktop.Notifications
  state "and after switching notifications off and on" '^still quiet'
  "$programs/bin/notify-send" "Quiet"; state "it works" '"title":"Quiet".*"toast":false'
  "$bolts" ctl dnd toggle; state "toggled, it is off" '^loud'; sleep 0.5
  find $accent $(corner) && fail "a late toast"; ok "and nothing pops up late"
  "$programs/bin/notify-send" -t 1000 "After"; shows "but a new one does" 5 $accent $(corner); hides "and goes" 5 $accent $(corner)
  "$bolts" ctl dnd perhaps 2> /dev/null && fail "ctl dnd perhaps"; ok "ctl refuses other words"

  # A program with KDE's library.
  "$programs/bin/reply" > "$here/reply" 2>&1 &
  shows "a chat program's toast shows" 10 $accent $(corner); shot reply
  state "with a field for the answer" '"title":"Ada".*"can_reply":true,"reply_placeholder":"Reply to Ada"'
  find $accent $(corner); click "$fx" $((fy + 25)); wtype "Yes, at eight."; shot typed; wtype -k Return
  heard "the program gets what was typed" reply '^replied Yes, at eight\.$'; heard "and hears that it is closed" reply '^closed'
  hides "the toast goes" 5 $accent $(corner)
  grep -rlE 'at eight' "$here" --include='*log' --include=cache && fail "the answer is in a log"; ok "nothing logged what was typed"
  grep -q 'ended with' "$here/log" && fail "the shell ended"; ok "all in one shell"
}

network() {
  local width height nm; in_services; height=$(grim - | magick - -format '%[fx:floor(h/1.5)]' info:)
  mkfifo "$here/nm.in"; "$programs/bin/stand" network < "$here/nm.in" > "$here/nm" 2>&1 & nm=$!
  exec 7> "$here/nm.in"
  quiet_config; start; bar "a config that tells" 45
  state "a cable with its speed" '"wired":\[\{"device":"enp3s0","carrier":true,"speed_mbps":1000\}\]' 10
  state "with addresses and gateway" '"name":"Cable","kind":"Ethernet",.*"uuid":"dddd-cable","device":"enp3s0","ipv4":"192.168.1.7","ipv6":"2001:db8::7","gateway":"192.168.1.1"'
  state "saved networks, the last used first" '"saved":\[\{"uuid":"bbbb-work","name":"Work","kind":"Vpn"\},\{"uuid":"cccc-open".*\{"uuid":"aaaa-home"'
  state "and frequencies" '"ssid":"Home","strength":60,"secured":true,"connected":false,"saved":true,"frequency":5180'
  echo "carrier off" >&7; state "the cable is pulled" '"wired":\[\{"device":"enp3s0","carrier":false,"speed_mbps":null\}\]'

  "$bolts" ctl action '{"ConnectSaved":{"uuid":"bbbb-work"}}'; state "a saved VPN starts, with what its server says" '"name":"Work","kind":"Vpn".*"vpn_banner":"Welcome to work\.\\nBe nice\."'
  "$bolts" ctl action '{"ForgetSaved":{"uuid":"aaaa-home"}}'; heard "a network is forgotten" nm '^Delete'
  until_true 5 state_lacks '"aaaa-home"' && ok "and gone" || fail "still there"

  "$bolts" ctl action '{"StartHotspot":{"ssid":"Mine","password":"correct horse"}}' 2> /dev/null && fail "ctl takes a password"; ok "ctl takes no password"
  "$bolts" ctl action '{"StartHotspot":{"ssid":"Mine"}}'; "$bolts" ctl action '{"StartHotspot":{"ssid":"Open"}}'; "$bolts" ctl action '{"ConnectSaved":{"uuid":"cccc-open"}}'
  shot network; click 150 $((height - 20)); sleep 0.5
  grep -qE '^AddAndActivate|^ActivateConnection.*Settings/3' "$here/nm" && fail "an open hotspot"; ok "without a password there is no hotspot"
  click 150 $((height - 52)); wtype "correct horse"; click 150 $((height - 20))
  heard "with one there is" nm "^AddAndActivateConnection.*'mode': 'ap'.*'key-mgmt': 'wpa-psk'.*'psk': 'correct horse'"
  state "and the state knows it" '"name":"New","kind":"Wifi".*"hotspot":true'
  grep -q 'correct horse' "$here/state" "$here/log" && fail "the password leaked"; ok "but not its password"
  "$bolts" ctl action '"StopHotspot"'; until_true 5 state_lacks '"hotspot":true' && ok "and it stops" || fail "still a hotspot"
  grep -q GetSecrets "$here/nm" && fail "secrets were read"; ok "nobody read a secret"

  # Another NetworkManager, with very much.
  kill $nm; state "without NetworkManager there is nothing" '"wired":\[\],"saved":\[\]'
  local shell a; shell=$(shell_pid); a=$(cpu "$shell")
  stand many network 3000
  state "it returns with 3000 saved networks" '"name":"Network 2999' 20
  local names points; names=$(grep -o '"uuid":"uuid-' "$here/state" | wc -l) points=$(grep -o '"ssid":' "$here/state" | wc -l)
  [ "$names" = 256 ] && [ "$points" = 128 ] && ok "of which 256 are shown, and 128 of 402 networks in reach" || fail "$names and $points"
  sleep 1; echo "      CPU time to read them: $(($(cpu "$shell") - a)) ms"
  a=$(cpu "$shell"); local calls; calls=$(wc -l < "$here/many"); sleep 10
  [ "$(wc -l < "$here/many")" = "$calls" ] && ok "nothing polls" || fail "it asks: $(tail -n 3 "$here/many")"
  echo "      CPU time in 10 s after that: $(($(cpu "$shell") - a)) ms, clock included"
  grep -q 'ended with' "$here/log" && fail "the shell ended"; ok "all in one shell"
}
