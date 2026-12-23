#!/usr/bin/env bash
# Runs experiment 1: edit a config while its window stays open.
set -u
cd "$(dirname "$0")"
./setup.sh || exit 1
rm -rf out live
mkdir out
cp -r config live   # the script edits this copy
cp carry/handle.blood live/carry.blood
blood build host.main --dev --export-rt -o out/host || exit 1
. ./session.sh

./build.sh 1 || exit 1
out/host > out/host.log 2>&1 &
host_pid=$!
expect "the first build shows a frame" "^shell 1: frame shown"
wlrctl pointer move -5000 -5000; sleep 0.1; wlrctl pointer move 800 15; sleep 0.2
for _ in 1 2 3; do wlrctl pointer click left; sleep 0.15; done
shot 1-three-clicks

sed -i 's/Version A/Version B/; s/0x1E5F74/0x8A4B08/' live/shell.blood
./build.sh 2 || exit 1
expect "an edited config keeps its state" "^shell 2: loaded, state kept"
expect "and shows a frame in the same window" "^shell 2: frame shown, configures=1$"
shot 2-edited
wlrctl pointer click left; shot 3-clicked-again

sed -i 's/clicks: u64 = 0/clicks: u64 = 0, extra: bool = false/; s/Version B/Version C/' live/shell.blood
./build.sh 3 || exit 1
expect "a changed State type starts fresh" "^shell 3: loaded, state new"
shot 4-new-state

sed -i 's/v.label(/v.lable(/' live/shell.blood
./build.sh 4 > out/broken.log 2>&1 && { echo "FAIL  a broken config must not build"; failed=1; }
echo "ok    a broken config doesn't build: $(grep -m1 -aE 'rejected|error' out/broken.log)"
alive "the host is still running"

# Fifty more reloads of the same build. Old libraries stay loaded, so this shows what each costs.
rss() { awk '/VmRSS/ { print $2 }' "/proc/$host_pid/status"; }
before=$(rss)
for i in $(seq 4 53); do cp out/shell-3.so "out/tmp.so"; mv out/tmp.so "out/shell-$i.so"; done
expect "fifty more reloads" "^shell 53: frame shown"
expect "and the window never closed" "^shell 53: frame shown, configures=1$"
echo "      memory: $before kB before, $(rss) kB after"

# A config that crashes takes the host with it, which is why a supervisor has to exist.
sed -i 's/v.lable(/v.label(/; s/v.spacer(/if my.clicks > 0 { let none: Vec<u64> = []; v.label("${none[my.clicks]}") }\n        v.spacer(/' live/shell.blood
./build.sh 54 || exit 1
expect "the crashing config loads, because it only crashes later" "^shell 54: frame shown"
wlrctl pointer click left
wait "$host_pid"; echo "ok    after the click the host exited with code $?"
host_pid=
grep -av '^shell [0-9]*: frame\|^shell [1-4][0-9]: ' out/host.log | sed 's/^/      /'
exit $failed
