# Parts of try.sh for media and audio depth: `sound`, and `levels` for what the levels cost.

# A PipeWire of our own, with a sound card that isn't there. WirePlumber must never run without `-p policy` here: it
# would open the real sound card.
in_sound() {
  bus session; bus system
  # None of them may find the user's own PipeWire, even if one here ends.
  export PIPEWIRE_RUNTIME_DIR=$here PIPEWIRE_REMOTE=$here/pipewire-0 HOME=$here XDG_CONFIG_HOME=$here XDG_DATA_HOME=$here/data XDG_STATE_HOME=$here/state XDG_DATA_DIRS=$here/none
  in_niri
  trap 'kill -9 ${supervisor:-} 2>/dev/null; pkill -P $compositor; sleep 0.5; kill $(jobs -p) 2>/dev/null' EXIT
  "${CC:-cc}" -O1 -o "$here/fake-card" examples/shell/fake-card.c -lpipewire-0.3 -lm || fail "can't build fake-card"
  python3 -I - "$here" <<'K'
import math, struct, sys, wave
def write(name, loud):
    w = wave.open(f"{sys.argv[1]}/{name}.wav", "wb"); w.setnchannels(1); w.setsampwidth(2); w.setframerate(48000)
    w.writeframes(b"".join(struct.pack("<h", int(loud(i) * math.sin(math.tau * 440 * i / 48000))) for i in range(48000)) * 60)
write("tone", lambda i: 16384)
# Every 20 ms, another one of 50 levels.
write("music", lambda i: 600 * (i // 960 * 7 % 50 + 1))
K
  pipewire_starts; "$here/fake-card" > "$here/card" 2>&1 &
}
pipewire_starts() {
  rm -f "$here/pipewire-0"
  pipewire -c "$PWD/examples/shell/pipewire.conf" > "$here/pipewire.log" 2>&1 & pipewire=$!
  until_true 5 test -S "$here/pipewire-0" || fail "no PipeWire: $(tail -n 5 "$here/pipewire.log")"
  "$programs/bin/wireplumber" -p policy > "$here/wireplumber.log" 2>&1 &
}
# tone NODE [music]: half of full volume, or always another one. Kill `tone` to end it.
tone() { pw-cat -p --target "$1" "$here/${2:-tone}.wav" > "$here/tone.log" 2>&1 & tone=$!; }
# The streams of the shell that measure.
meters() { pw-dump | grep -c '"node.name": "bolts-peak-meter"'; }
has_meters() { [ "$(meters)" = "$1" ]; }
measures() { until_true 5 has_meters "$2" && ok "$1" || fail "$1: $(meters) streams, $(niri msg --json windows)"; }
do_it() { "$bolts" ctl action "$1" > "$here/ctl" 2>&1 || fail "ctl $1: $(cat "$here/ctl")"; }
# What the config sees, which it puts in the title of a window.
seen() { niri msg --json windows | grep -o '"title":"[^"]*"' | grep -qE -- "$1"; }
sees() { until_true "${3:-5}" seen "$2" && ok "$1" || fail "$1: no '$2' in $(niri msg --json windows | grep -o '"title":"[^"]*"')"; }
node() { pw-dump | python3 -I -c 'import json,sys; [print(o["id"]) for o in json.load(sys.stdin) if ((o.get("info") or {}).get("props") or {}).get("'"${2:-node.name}"'") == sys.argv[1]]' "$1" | head -n 1; }
at_second() { niri msg --json windows | grep -oE 'demo First song at [0-9]+'; }
peaks() { printf '[theme]\n[services]\naudio_peaks = %s\n' "$1" > "$config/settings.toml"; }

telling_sound() {
  remembering; cat > "$config/shell/shell.blood" <<'K'
/// Tells what it sees in the title of a window.
namespace shell

@derive(Copy, std.Json)
pub struct State { crash: bool = false }

pub enum Msg { Never }

pub fn update(mut _my: State, move _msg: Msg, mut _cmds: bolts.Cmds<Msg>) { () }

pub fn on_io(mut my: State, move ev: bolts.IoEvent, mut cmds: bolts.Cmds<Msg>) {
    match ev {
        .Ipc { target, payload } => {
            if target == "crash" { my.crash = true }
            let id = std.num.parse_u64(payload) catch { std.Malformed { .. } | std.Overflow { .. } => return }
            if target == "watch" { cmds.watch_audio_peak(id.to_u32()) }
            if target == "unwatch" { cmds.unwatch_audio_peak(id.to_u32()) }
        }
        _ => ()
    }
}

fn node(n: bolts.AudioNode) -> str { "${n.name} ${n.volume}% ${n.channel_volumes} bal ${n.balance} level ${n.peak}" }

pub fn shell(s: bolts.State, my: State, mut v: bolts.Shell<Msg>) {
    let title = ""
    if s.audio.sink is .Some(n) { title.push("out ${node(n)};") }
    if s.audio.source is .Some(n) { title.push(" in ${node(n)};") }
    for x in s.audio.streams { title.push(" stream ${x.app} level ${x.peak};") }
    for n in s.audio.sinks { if !n.default { title.push(" other ${n.name} level ${n.peak};") } }
    for d in s.audio.devices {
        title.push(" card ${d.name} ${d.id}:")
        for p in d.profiles { if p.active { title.push(" ${p.description},") } }
        for p in d.ports { title.push(" ${p.description} ${p.index}/${p.card_device}${if p.active { " on" } else { "" }},") }
    }
    for p in s.players {
        title.push(" player ${p.id} ${p.title} at ${p.position} of ${p.length ?? 0} vol ${p.volume ?? 0} ${p.shuffle ?? false} ${p.loop_status ?? .Off};")
    }
    v.window("told", title, 300, 100) { mut p => p.text("hello") }
    if my.crash { let none: Vec<str> = []; v.window(none[title.len()], "", 1, 1) { mut p => p.text("") } }
}
K
}

sound() {
  debug=${DEBUG_WAYLAND:-}
  local tone pipewire card sink mic i sinks; in_sound; telling_sound; peaks false
  start; sees "the config sees the card" "card fake_card [0-9]+: Analog Stereo Duplex, .*Speakers 1/4 on, Headphones 2/4" 100
  sees "the default output, with channels" 'out fake.output 100% \[100, 100\] bal 0\.0'
  card=$(node fake_card device.name) sink=$(node fake.output) mic=$(node fake.input)

  # Volumes. The card says what it is told.
  do_it "{\"SetChannelVolumes\":{\"node\":$sink,\"percents\":[50,100]}}"
  heard "volumes of channels reach the card's port" card 'route 1 on 4 volumes 0\.125 1\.000'
  sees "and come back" 'out fake.output 100% \[50, 100\] bal 0\.5'
  do_it "{\"SetBalance\":{\"node\":$sink,\"balance\":-0.5}}"; sees "balance" 'out fake.output 100% \[100, 50\] bal -0\.5'
  "$bolts" ctl volume 50%; sees "the volume keeps it" 'out fake.output 50% \[50, 25\] bal -0\.5'
  do_it "{\"SetAudioPort\":{\"device\":$card,\"port\":2,\"card_device\":4}}"
  heard "another port" card 'route 2 on 4'; sees "with its own volume" 'out fake.output 50% \[50, 50\] .*Speakers 1/4, Headphones 2/4 on'
  do_it "{\"SetAudioProfile\":{\"device\":$card,\"profile\":1}}"
  heard "another profile" card 'profile 1'; sees "has no microphone" 'card fake_card [0-9]+: Analog Stereo Output, Speakers 1/4, Headphones 2/4 on,("| player)'
  do_it "{\"SetAudioPort\":{\"device\":$card,\"port\":0,\"card_device\":3}}"
  do_it "{\"SetAudioProfile\":{\"device\":$card,\"profile\":77}}"
  do_it "{\"SetAudioProfile\":{\"device\":$card,\"profile\":0}}"; sees "and Off has no output" 'out quiet .*card fake_card [0-9]+: Off,'
  grep -qE 'refused|profile 77' "$here/card" && fail "it asked for what isn't there" || ok "what isn't there isn't asked for"
  do_it "{\"SetAudioProfile\":{\"device\":$card,\"profile\":2}}"; sees "back again" 'out fake.output .* in fake.input'

  # A player.
  stand player player demo "First song" "$here/cover.png"; sees "a player with its position" 'player demo First song at [1-3] of 100 vol 100 false LoopStatus.Off'
  sees "which counts on" 'demo First song at 4 of'
  # Once, with all the other properties.
  [ "$(grep -c '^Get Position' "$here/player")" = 1 ] && ok "without asking for it" || fail "it asks"
  do_it '{"Seek":{"player":"demo","seconds":40}}'; sees "it seeks" 'demo First song at 4[4-7] of'
  do_it '{"SetPosition":{"player":"demo","seconds":70}}'; sees "and goes to a position" 'demo First song at 7[0-2] of'
  heard "with the track" player '^SetPosition /track/1 70000000'
  do_it '{"SetPlayerVolume":{"player":"demo","percent":25}}'; sees "volume" 'of 100 vol 25 '; heard "as a part of 1" player '^Set Volume 0\.25'
  do_it '{"SetShuffle":{"player":"demo","shuffle":true}}'; do_it '{"SetLoopStatus":{"player":"demo","status":"Playlist"}}'
  sees "shuffle and loop" 'vol 25 true LoopStatus.Playlist'
  do_it '{"PlayPause":{"player":"demo"}}'; sleep 0.5; i=$(at_second); sleep 2; [ "$(at_second)" = "$i" ] && ok "it stands still while paused" || fail "it goes on: $i"
  do_it '{"RaisePlayer":{"player":"demo"}}'; do_it '{"QuitPlayer":{"player":"demo"}}'; heard "raise" player '^Raise'; heard "and quit" player '^Quit'

  # Levels.
  tone fake.output; sees "a program plays" 'stream pw-cat'; sleep 1
  has_meters 0 && seen 'out fake.output .* level 0\.0; in' && ok "without the setting nothing is measured" || fail "it measures"
  peaks true; measures "the setting measures two" 2
  sees "the output has a level" 'out fake.output [^;]* level 0\.(4[5-9]|5)'
  sees "the microphone sleeps, because nobody uses it" 'in fake.input [^;]* level 0\.0'
  mic=$(node fake.input); "$bolts" ctl emit watch "$mic"; sees "until the config asks for it" 'in fake.input [^;]* level (0\.[1-9]|1\.0)'
  "$bolts" ctl emit unwatch "$mic"; sees "and then sleeps again" 'in fake.input [^;]* level 0\.0'
  "$bolts" ctl emit watch "$(node pw-cat)"; sees "a program's own level" 'stream pw-cat level 0\.(4[5-9]|5)'
  kill $tone; sees "silence when it ends" 'out fake.output [^;]* level 0\.0'; measures "and its stream ends" 2
  # Nodes to watch, more than there may be.
  for i in $(seq 9); do pw-cli create-node adapter "{ factory.name=support.null-audio-sink node.name=extra$i media.class=Audio/Sink object.linger=true audio.position=[FL FR] }" > /dev/null 2>&1; done
  sees "nine more outputs" 'other extra9'
  sinks=$(pw-dump | python3 -I -c 'import json,sys; [print(o["id"]) for o in json.load(sys.stdin) if ((o.get("info") or {}).get("props") or {}).get("node.name","").startswith("extra")]')
  for i in $sinks; do "$bolts" ctl emit watch "$i"; done
  measures "at most eight at once" 8
  mark; edit 's/"hello"/"again"/'; expect "a reload" 'building' ; measures "ends what the config asked for" 2
  "$bolts" ctl emit watch "$(echo "$sinks" | head -n 1)"; measures "it asks again" 3
  mark; "$bolts" ctl emit crash 0; expect "a crash" 'The config crashed'; measures "ends what the config asked for too" 2
  kill -9 $pipewire; sees "PipeWire ends" '"title":" player demo'
  pipewire_starts; sees "and comes back" '"title":"out quiet' 10; measures "and so do the levels" 1
  peaks false; measures "switched off, nothing is measured" 0
  [ "$(ls "/proc/$(shell_pid)/task" | wc -l)" -ge 1 ] && ! grep -qh bolts-pwmeter "/proc/$(shell_pid)/task/"*/comm && ok "and the thread is gone" || fail "the thread stays"
}

# cost NAME: what the shell and PipeWire need for 5 s, and how often the shell shows something new
cost() {
  local shell a b c; shell=$(shell_pid)
  a=$(cpu "$shell") b=$(cpu "$pipewire") c=$(grep -c 'wl_surface#.*commit' "$here/log"); sleep 5
  printf '      %-16s shell %4d ms, PipeWire %4d ms, %3d frames in 5 s\n' "$1" $(($(cpu "$shell") - a)) $(($(cpu "$pipewire") - b)) $(($(grep -c 'wl_surface#.*commit' "$here/log") - c))
}
# What the levels cost, in CPU time of the shell with all its threads. Best on an idle machine, but not more than a
# minute. A line for each: the levels are off, silent because nothing plays, silent although something plays, and loud.
levels() {
  debug=1
  local tone pipewire shows; in_sound
  config=$here/config; "$bolts" init --config "$config" 2>> "$here/log" || fail "init"
  # As many as people have, because the config gets them all with every state.
  mkdir -p "$here/data/applications"
  for i in $(seq 200); do printf '[Desktop Entry]\nType=Application\nName=Program number %s\nComment=Does what programs of its kind do\nIcon=program-%s\nExec=program%s --open %%U\n' "$i" "$i" "$i" > "$here/data/applications/org.example.Program$i.desktop"; done
  for shows in no yes; do
    cat > "$config/shell/shell.blood" <<K
namespace shell
pub fn shell(s: bolts.State, mut v: bolts.Shell) {
    for out in s.outputs {
        v.bar(out, .Top, 32) { mut b =>
            b.workspaces(out)
            b.title()
            b.spacer()
            $([ $shows = yes ] && echo 'if s.audio.sink is .Some(n) { b.text("Level ${(n.peak * 100.0).to_u32()}%") }
            for p in s.players { b.text("${p.position}") }')
            b.text(s.clock.format("%H:%M"))
        }
    }
}
K
    peaks false
    if [ $shows = no ]; then start; bar "a bar without levels"; else mark; until_true 60 eval 'said "building" && [ -z "$(pgrep -P "$supervisor" -x blood)" ]'; sleep 3; echo "      a bar that shows a level"; fi
    cost "off"
    peaks true; measures "it measures" 2 > /dev/null; sleep 1; cost "nothing plays"
    pw-cat -p --target fake.output --raw --rate 48000 --channels 1 --format s16 /dev/zero > /dev/null 2>&1 & tone=$!; sleep 1; cost "silence plays"
    kill $tone; tone fake.output music; sleep 1; cost "music plays"; kill $tone; peaks false; sleep 1
    # Its position changes once a second.
    if [ $shows = no ]; then stand player player demo "First song" none; else do_it '{"PlayPause":{"player":"demo"}}'; fi; sleep 1; cost "a player plays"
    do_it '{"PlayPause":{"player":"demo"}}'; cost "a player waits"
  done
  echo "      load average: $(cut -d' ' -f1-3 /proc/loadavg)"
}
