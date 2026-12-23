#!/usr/bin/env bash
# Can the host survive a crash in the config? Builds the config as a `cdylib`, which has its own
# runtime and turns a crash into an error the caller can read. State isn't carried over here:
# separate runtimes don't share `std.hot`, so that would need bytes.
set -u
cd "$(dirname "$0")"
./setup.sh || exit 1
rm -rf out live
mkdir out
cp -r config live
blood build host.main --dev --export-rt -o out/host || exit 1
. ./session.sh

build() {
  # A `cdylib` must link completely, but the host's functions only exist once it is loaded.
  BLOOD_CC=$BLOOD_CC_UNDEFS blood build live --dev --emit cdylib -o "out/building-$1.so" || exit 1
  mv "out/building-$1.so" "out/shell-$1.so"
}

sed -i 's/v.spacer(/if my.clicks > 0 { let none: Vec<u64> = []; v.label("${none[my.clicks]}") }\n        v.spacer(/' live/shell.blood
build 1
out/host > out/host.log 2>&1 &
host_pid=$!
expect "a config that will crash shows a frame" "^shell 1: frame shown"
wlrctl pointer move -5000 -5000; sleep 0.1; wlrctl pointer move 800 15; sleep 0.2; wlrctl pointer click left
expect "the crash is reported" "^shell 1: crashed"
alive "the host survived it"
shot 1-after-crash

cp config/shell.blood live/shell.blood
sed -i 's/Version A/Fixed/' live/shell.blood
build 2
expect "a fixed config loads into the same window" "^shell 2: frame shown, configures=1$"
wlrctl pointer click left; sleep 0.2
alive "and takes a click"
shot 2-fixed
grep -av 'frame shown' out/host.log | sed 's/^/      /'
exit $failed
