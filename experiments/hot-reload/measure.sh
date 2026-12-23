#!/usr/bin/env bash
# Times an edit from saving the file to the compositor showing the new frame. Run it on a machine
# that does nothing else. Usage: measure.sh [cdylib|dylib]
set -u
cd "$(dirname "$0")"
kind=${1:-cdylib}
./setup.sh || exit 1
rm -rf out live
mkdir out
cp -r config live
if [ "$kind" = cdylib ]; then
  cp carry/json.blood live/carry.blood
  sed -i 's/^pub struct State/@derive(std.Json)\n&/' live/shell.blood
else
  cp carry/handle.blood live/carry.blood
fi
blood build host.main --dev --export-rt -o out/host > /dev/null || exit 1
. ./session.sh
echo "load before: $(cut -d' ' -f1-3 /proc/loadavg)"
python3 - "$kind" <<'P'
import os, re, shutil, statistics as st, subprocess, sys, tempfile, threading, time
kind = sys.argv[1]
env = dict(os.environ)
if kind == "cdylib": env["BLOOD_CC"] = env["BLOOD_CC_UNDEFS"]
seen, news = {}, threading.Condition()
host = subprocess.Popen(["out/host"], stderr=subprocess.PIPE, stdout=subprocess.DEVNULL)
def read():
    for line in host.stderr:
        now = time.monotonic()
        m = re.match(rb"shell (\d+): (loaded|frame shown)", line)
        with news:
            if m: seen.setdefault((int(m[1]), m[2].decode()), now)
            news.notify_all()
threading.Thread(target=read, daemon=True).start()
def wait(n, what):
    with news:
        if not news.wait_for(lambda: (n, what) in seen, 20): sys.exit(f"shell {n}: no '{what}'")
        return seen[n, what]

n = 0
def reload(text=None, env=env):
    """Saves `text`, builds and waits. Returns ms for build, load, draw and all of it."""
    global n
    n += 1
    start = time.monotonic()
    if text is not None: open("live/shell.blood", "w").write(text)
    flags = ["--state-type", "config.State"] if kind == "dylib" else []
    subprocess.run(["blood", "build", "live", "--dev", "--emit", kind, *flags, "-o", f"out/building-{n}.so"],
                   env=env, check=True, stdout=subprocess.DEVNULL)
    os.rename(f"out/building-{n}.so", f"out/shell-{n}.so")
    built = time.monotonic()
    loaded, shown = wait(n, "loaded"), wait(n, "frame shown")
    time.sleep(0.1)
    return [1000 * x for x in (built - start, loaded - built, shown - loaded, shown - start)]

def report(name, rows):
    cols = list(zip(*rows))
    cell = lambda c: f"{st.median(c):5.0f} ({min(c):.0f}-{max(c):.0f})"
    print(f"{name:34}", *(f"{cell(c):>18}" for c in cols), flush=True)

print(f"{kind}: median (lowest-highest) in ms\n{'':34}", *(f"{h:>18}" for h in ("build", "load", "draw", "save to shown")))
# Nothing built before, neither in this folder nor in the user's cache. Sources come along.
cold = []
for _ in range(3):
    shutil.rmtree(".blood")
    with tempfile.TemporaryDirectory() as cache: cold.append(reload(env={**env, "XDG_CACHE_HOME": cache}))
report("first build ever", cold)
base = open("live/shell.blood").read()
reload(base)
report("one-line edit: text", [reload(base.replace("Version A", f"Edit {i}")) for i in range(15)])
report("one-line edit: another button", [reload(base.replace('v.spacer(', f'v.button("b{i}", "New {i}", .Click)\n        v.spacer(')) for i in range(10)])
report("one-line edit: a State field", [reload(base.replace("clicks: u64 = 0", f"clicks: u64 = 0, f{i}: u64 = {i}")) for i in range(10)])
report("no change", [reload(base) for _ in range(5)])
host.kill()
P
echo "load after: $(cut -d' ' -f1-3 /proc/loadavg)"
