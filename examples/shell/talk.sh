# Parts of try.sh about talking to a config, shells with names, and the login screen: talk, named, greeter.

# A config that answers. It has a bar, so that others can see that it runs.
talking() {
  config=$1; mkdir -p "$config/shell"; cp examples/shell/package.blood "$config/shell/"
  cat > "$config/shell/shell.blood" <<'K'
/// Talks to programs, and shows a bar.
namespace shell

/// What clients and programs said.
@derive(std.Json)
pub struct State { said: Vec<str> = [] }

/// Nothing can be clicked.
@derive(Copy)
pub enum Msg { Nothing }

/// Never called.
pub fn update(mut _my: State, move _msg: Msg, mut _cmds: bolts.Cmds<Msg>) {}

/// Answers.
pub fn on_io(mut my: State, move ev: bolts.IoEvent, mut cmds: bolts.Cmds<Msg>) {
    match ev {
        .Started => my.said.push("started")
        .Ipc { target: "setup", .. } => {
            cmds.listen_socket("door", "door")
            cmds.stream("cat", ["cat"])
            cmds.stream("stuck", ["sleep", "200"])
            cmds.write_stdin("stuck", "x".repeat(200_000))
        }
        .Ipc { target: "cat", payload } => cmds.write_stdin("cat", "$payload\n")
        .Ipc { target: "end", .. } => cmds.close_stdin("cat")
        .StreamLine { id, line, .. } => my.said.push("$id: $line")
        .StreamEnded { id, code } => my.said.push("$id ended: $code")
        .SocketListening { ok, path, .. } => my.said.push("listening $ok $path")
        .SocketAccepted { client, .. } => cmds.send_socket_client("door", client, "hello $client\n")
        .SocketClientLine { client, line, .. } => cmds.send_socket_client("door", client, if line == "flood" { "x".repeat(900_000) } else { "you said $line\n" })
        .SocketClientClosed { client, .. } => my.said.push("client $client left")
        .IpcCall { id, target: "said", .. } => cmds.reply_ipc(id, std.json.encode(my.said))
        .IpcCall { id, target: "echo", payload } => cmds.reply_ipc(id, payload)
        .IpcCall { id, target: "big", .. } => cmds.reply_ipc(id, std.json.encode("x".repeat(700_000)))
        .IpcCall { target: "silent", .. } => ()
        .IpcCall { target: "crash", .. } => assert false
        .IpcCall { id, target, .. } => cmds.fail_ipc(id, "nobody knows $target")
        _ => ()
    }
}

/// A bar on every monitor.
pub fn shell(s: bolts.State, _my: State, mut v: bolts.Shell<Msg>) {
    for out in s.outputs { v.bar(out, .Top, 32) { mut b => b.text("HERE") } }
}
K
}
ctl() { "$bolts" ctl "$@" 2>> "$here/ctl.log"; }
answers() { until_true 15 eval '[ "$(ctl '"$2"')" = "$want" ]' && ok "$1" || fail "$1: $(ctl $2) instead of $want"; }
# ends_with WHAT CODE ARGUMENTS...: the exit code of bolts ctl
ends_with() {
  local what=$1 code=$2 got; shift 2
  "$bolts" ctl "$@" > "$here/out" 2> "$here/err"; got=$?
  [ $got = "$code" ] && [ ! -s "$here/out" ] && [ -s "$here/err" ] && ok "$what: $(cat "$here/err")" || fail "$what: exit code $got, $(cat "$here/out" "$here/err")"
}
says() { ctl call said | grep -qF -- "$1"; }
descriptors() { ls "/proc/$(shell_pid)/fd" | wc -l; }
children() { pgrep -P "$(shell_pid)" | wc -l; }
none_left() { [ "$(children)" = 0 ] && [ ! -e "$here/bolts/door" ]; }

talk() {
  local want before
  in_sway; talking "$here/config"; start; bar "a config that talks" 60
  want=""; answers "ctl call without a payload answers nothing" "call echo"
  want='{"a": [1, "é"]}'; [ "$("$bolts" ctl call echo "$want")" = "$want" ] && ok "with JSON it is on stdout" || fail "no echo"
  [ "$(ctl call big | wc -c)" = 700003 ] && ok "also when it is long" || fail "a long answer got cut"
  ends_with "the config's error" 3 call nothing
  ends_with "an answer that isn't JSON" 3 call echo oops
  before=$(date +%s%N); ends_with "no answer in time" 4 call --timeout 300 silent
  [ $((($(date +%s%N) - before) / 1000000)) -lt 1300 ] && ok "after about 300 ms" || fail "too late"
  ends_with "a timeout that is too long" 2 call --timeout 60000 silent

  none_left || fail "something is left over from before"
  before=$(descriptors)
  ctl emit setup; until_true 5 says "listening true $here/bolts/door" && ok "a listener says where it is" || fail "no listener: $(ctl call said)"
  [ "$(stat -c %a "$here/bolts/door")" = 600 ] && ok "which only its owner can use" || fail "wrong mode"
  ctl emit cat "to the program"; until_true 5 says "cat: to the program" && ok "a program gets text and answers" || fail "$(ctl call said)"
  ctl emit end; until_true 5 says "cat ended: 0" && ok "and ends when its input does" || fail "$(ctl call said)"
  python3 -I examples/shell/door.py "$here/bolts/door" && ok "three clients get their own answers, while one that never reads is disconnected" || fail "clients"
  [ "$(children)" = 1 ] && ok "a program that never reads its input is still there, and holds up nothing" || fail "$(children) children"

  # With everything open and a call that waits. Each reload takes a build, so 20 of them only on request.
  local i pids=() shell; shell=$(shell_pid)
  for i in $(seq "${RELOADS:-2}"); do
    ctl emit setup; until_true 5 test -S "$here/bolts/door" || fail "no listener in round $i"
    python3 -I examples/shell/door.py "$here/bolts/door" stay & pids+=($!)
    until_true 5 test "$(children)" -ge 2
    echo "// $i" >> "$config/shell/shell.blood"
    # The build may take longer than a call can wait.
    until "$bolts" ctl call --timeout 10000 silent 2> "$here/waits"; [ $? = 4 ] || fail "round $i: an answer"; ! grep -q "in time" "$here/waits"; do :; done
    grep -q "loaded again" "$here/waits" || fail "round $i: $(cat "$here/waits")"
    until_true 5 none_left || fail "round $i left something: $(children) programs, $(ls "$here/bolts")"
  done
  wait "${pids[@]}"; ok "$i reloads end the programs, clients and calls, and remove the socket"
  want=$((i + 1)); until_true 5 eval '[ "$(ctl call said | grep -o started | wc -l)" = "$want" ]' && ok "the config hears each time that it starts" || fail "$(ctl call said)"
  [ "$(shell_pid)" = "$shell" ] || fail "another shell"
  [ "$(descriptors)" -le "$before" ] && ok "without a descriptor more" || fail "$(descriptors) descriptors after $before"

  ends_with "a crash" 4 call crash
  problem "which shows on screen"
  ctl emit setup; until_true 5 test -S "$here/bolts/door" || fail "no listener"
  ("$bolts" ctl call --timeout 10000 silent 2> "$here/waits"; echo $? > "$here/code") & sleep 0.5
  mark; kill -9 "$(shell_pid)"
  until_true 2 test -s "$here/code" && grep -q 'the shell ended' "$here/waits" && [ "$(cat "$here/code")" = 4 ] && ok "a shell that is killed: $(cat "$here/waits")" || fail "the call still waits"
  until_true 10 test ! -e "$here/bolts/door" && ok "the next one removes its socket" || fail "a stale socket"
  want=1; answers "and answers again" "call echo 1"
  ctl emit setup; until_true 5 test -S "$here/bolts/door" || fail "no listener"
  # Stopped first: otherwise the shell may see that its input closed and still tidy up before it gets killed.
  kill -STOP "$(shell_pid)"; kill -9 "$supervisor"; wait "$supervisor" 2> /dev/null; sleep 0.5; [ -S "$here/bolts/door" ] || fail "who removed the socket?"
  start; want=1; answers "a new start after both were killed" "call echo 1"
  [ ! -e "$here/bolts/door" ] && ok "cleans up after them" || fail "a stale socket"
  ctl emit setup; until_true 5 test -S "$here/bolts/door" || fail "no listener"
  kill -TERM "$supervisor"; wait "$supervisor"
  ls "$here/bolts" | grep -q . && fail "left: $(ls "$here/bolts")"; ok "a normal end leaves no files"
  ends_with "no shell at all" 4 call echo
}

named() {
  local first second left right want
  in_sway; talking "$here/config"; cp -r "$here/config" "$here/other"
  sed -i 's/, .Top, 32/, .Bottom, 32/' "$here/other/shell/shell.blood"
  start; first=$supervisor; bar "a shell without a name" 60
  "$bolts" run --name left --config "$here/other" >> "$here/log.left" 2>&1 & second=$!
  trap "kill -9 $first $second 2>/dev/null; kill $compositor" EXIT
  colour "one called left, at the bottom" $background 400 525 60
  at $background 400 16 && ok "both at once" || fail "the first is gone"
  want='"left"'; answers "each has its own socket" "--name left call echo '\"left\"'"
  ctl --name left emit cat; ctl --name left emit setup
  until_true 5 eval 'ctl --name left call said | grep -q listening' && ! says listening && ok "and its own state" || fail "mixed up"
  [ -S "$here/bolts/ctl.sock" ] && [ -S "$here/bolts/ctl-left.sock" ] && [ -d "$here/cache/bolts/instances/left" ] || fail "files: $(ls "$here/bolts")"
  "$bolts" run --name left --config "$here/other" 2> "$here/err" && fail "two with the same name"; ok "a second one is refused: $(tail -n 1 "$here/err")"
  "$bolts" run --config "$here/other" 2> "$here/err" && fail "two without a name"; ok "also without a name: $(tail -n 1 "$here/err")"
  "$bolts" check --name left --config "$here/other" 2> "$here/err" && ok "check works beside it" || fail "check: $(cat "$here/err")"
  want='"left"'; answers "nothing happened to the first left" "--name left call echo '\"left\"'"
  kill -TERM $second; wait $second
  colour "it leaves alone" 204060 400 525; at $background 400 16 || fail "both left"
  [ ! -e "$here/bolts/ctl-left.sock" ] && [ ! -e "$here/bolts/door" ] && ok "with its files" || fail "left: $(ls "$here/bolts")"
  ends_with "it doesn't answer any more" 4 --name left call echo
  ends_with "a name with a path in it" 2 --name ../left mute
}

# The login screen, in cage and in sway. Everyone's password is `right one`.
types() { wtype "$@"; sleep 0.3; }
asked() { until_true 8 grep -qxF -- "$2" "$here/greetd.log" && ok "$1" || fail "$1: $(cat "$here/greetd.log")"; }
greeter() {
  local first
  mkdir -p "$here/sessions" "$here/config"
  printf '[Desktop Entry]\nType=Application\nName=Alpha\nExec=touch %s/alpha\n' "$here" > "$here/sessions/alpha.desktop"
  printf '[Desktop Entry]\nType=Application\nName=Beta\nExec=touch "%s/be ta;x"\nDesktopNames=beta;wl;\n' "$here" > "$here/sessions/beta.desktop"
  printf '[greeter]\nsessions_dir = "%s"\ndefault_session = "alpha"\nnonsense = 1\n' "$here/sessions" > "$here/config/settings.toml"
  "$bolts" greeter --config "$here/config" 2>> "$here/log" && fail "starts without greetd"; ok "without greetd it doesn't start"
  export GREETD_SOCK=$here/greetd.sock
  python3 -I examples/shell/greetd.py "$GREETD_SOCK" "$here/greetd.log" & greetd=$!
  until_true 5 test -S "$GREETD_SOCK"

  cage -s -- "$bolts" greeter --config "$here/config" >> "$here/log" 2>&1 & compositor=$!
  trap 'kill $greetd $compositor 2>/dev/null' EXIT
  until_true 10 socket 1; export WAYLAND_DISPLAY
  # A keyboard that stays. Without one, the first key of each wtype comes before the greeter has a keyboard.
  wtype -s 100000 & 
  colour "cage shows a card" "2[78]2[78]2[78]" 440 360; sleep 0.5; shot greeter-name
  expect "a wrong setting is reported" 'settings.toml:4: greeter.nonsense: unknown setting' 
  types ada -k Return; asked "a name" "user ada"
  sleep 0.5; types wrong; shot greeter-password; types -k Return; asked "a wrong password" "password wrong"
  colour "is refused in red" A[0-9A-F]4 640 348; shot greeter-wrong
  until_true 5 test "$(grep -c 'user ada' "$here/greetd.log")" = 2 && ok "and asked for again" || fail "$(cat "$here/greetd.log")"
  types -k Tab -k Right -k Tab; types "right one" -k Return; asked "the right one starts the other session" "password right"
  until_true 5 test -e "$here/be ta;x" && ok "with its arguments as they are" || fail "$(cat "$here/greetd.log")"
  grep -q 'XDG_CURRENT_DESKTOP=beta:wl' "$here/greetd.log" || fail "no desktop names"
  wait $compositor && ok "and the greeter leaves" || fail "exit code $?"

  : > "$here/greetd.log"; printf 'default_user = "ada"\n' >> "$here/config/settings.toml"
  cat > "$here/sway.conf" <<K
output HEADLESS-1 resolution 1200x800 position 0,0
output HEADLESS-2 resolution 1000x600 position 2000,0
xwayland disable
exec "'$bolts' greeter --config '$here/config' >> '$here/log' 2>&1; swaymsg exit"
K
  rm -f "$here"/wayland-*; export SWAYSOCK=$here/sway.sock
  WLR_HEADLESS_OUTPUTS=2 sway -c "$here/sway.conf" > "$here/compositor.log" 2>&1 & compositor=$!
  until_true 10 socket 1; export WAYLAND_DISPLAY
  wtype -s 100000 &
  colour "sway shows it on one monitor" "2[78]2[78]2[78]" 400 400; colour "and on the other" "2[78]2[78]2[78]" 2300 300
  asked "a user from the settings is asked for the password at once" "user ada"
  types right; swaymsg -q output HEADLESS-1 unplug; sleep 0.7
  types " o"; swaymsg -q create_output; sleep 0.7
  until_true 5 test "$(swaymsg -t get_outputs | grep -c '"name": "HEADLESS')" = 2 || fail "no new monitor"
  shot greeter-monitors
  first=$(pgrep -P "$(pgrep -P $compositor sh)" -x bolts)
  local cpu; cpu=$(cpu "$first"); sleep 5; echo "      CPU time in 5 s: $(($(cpu "$first") - cpu)) ms"
  types ne -k Return; asked "monitors come and go while typing" "password right"
  until_true 5 test -e "$here/alpha" && ok "and the session starts" || fail "$(cat "$here/greetd.log")"
  wait $compositor && ok "after the greeter left" || fail "exit code $?"
}
