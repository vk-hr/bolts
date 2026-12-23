#!/usr/bin/env bash
# The same experiment with the config built as a `cdylib`. It has its own runtime, so a crash
# becomes an error the host can read, and the state has to cross from build to build as JSON.
set -u
cd "$(dirname "$0")"
./setup.sh || exit 1
rm -rf out live
mkdir out
cp -r config live   # the script edits this copy
cp carry/json.blood live/carry.blood
sed -i 's/^pub struct State/@derive(std.Json)\n&/' live/shell.blood
blood build host.main --dev --export-rt -o out/host || exit 1
. ./session.sh

build() {
  # A `cdylib` must link completely, but the host's functions only exist once it is loaded.
  BLOOD_CC=$BLOOD_CC_UNDEFS blood build live --dev --emit cdylib -o "out/building-$1.so" > out/build.log 2>&1 ||
    { cat out/build.log; exit 1; }
  mv "out/building-$1.so" "out/shell-$1.so"
}
edit() { sed -i "$1" live/shell.blood; }
click() { wlrctl pointer click left; sleep 0.2; }
none='let none: Vec<u64> = []; v.label("${none[my.clicks]}")'

build 1
out/host > out/host.log 2>&1 &
host_pid=$!
expect "the first build shows a frame" "^shell 1: frame shown"
wlrctl pointer move -5000 -5000; sleep 0.1; wlrctl pointer move 800 15; sleep 0.2
click; click; click

edit 's/Version A/Version B/; s/0x1E5F74/0x8A4B08/'
build 2
expect "an edited config keeps its state" '^shell 2: loaded, state kept \{"clicks":3\}'
expect "and shows a frame in the same window" "^shell 2: frame shown, configures=1$"
shot c1-edited

edit 's/clicks: u64 = 0/clicks: u64 = 0, extra: bool = true/'
build 3
expect "a new field gets its default, and the rest is kept" "^shell 3: loaded, state kept"
click

edit 's/extra: bool = true/extra: str = "x"/'
build 4
expect "a field with another type is reset" '^shell 4: loaded, state partly kept \{"clicks":4,"extra":true\}'
click; click

edit "s/v.spacer(/if my.clicks > 6 { $none }\n        v.spacer(/"
build 5
expect "a config that will crash loads" "^shell 5: frame shown"
click
expect "the crash is reported" "^shell 5: crashed"
alive "the host survived it"
shot c2-after-crash

edit '/let none/d; s/Version B/Fixed/'
build 6
expect "the fixed config continues from before the crash, so only that field was reset" '^shell 6: loaded, state kept \{"clicks":6,"extra":"x"\}'
expect "in the same window" "^shell 6: frame shown, configures=1$"
click
shot c3-fixed

edit "s/v.spacer(/if my.clicks > 0 { $none }\n        v.spacer(/"
build 7
expect "a config that can't draw the old state is loaded again without it" "^shell 7: loaded, state new"
edit "s/my.clicks > 0/my.clicks < 9/"
build 8
expect "a config that can't draw at all is refused twice" "^shell 8: crashed"
edit '/let none/d; s/Fixed/After/'
build 9
expect "and the one after it loads" "^shell 9: frame shown, configures=1$"
[ "$(grep -ac '^shell 8: crashed' out/host.log)" = 2 ] && echo "ok    refused exactly twice" || { echo "FAIL  refused more or less than twice"; failed=1; }

rss() { awk '/VmRSS/ { print $2 }' "/proc/$host_pid/status"; }
before=$(rss)
for i in $(seq 10 59); do cp out/shell-9.so out/tmp.so; mv out/tmp.so "out/shell-$i.so"; done
expect "fifty more reloads" "^shell 59: frame shown, configures=1$"
echo "      memory: $before kB before, $(rss) kB after"
alive "the host is still running"
grep -av 'frame shown\|^shell [1-5][0-9]:' out/host.log | sed 's/^/      /'
exit $failed
