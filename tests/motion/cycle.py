"""Interrupt each 210 ms transition with a new target after 90 ms."""
import os
import subprocess
import time
from pathlib import Path

supervisor = Path("/proc") / os.environ["CLIENT"]


def stats():
    children = (supervisor / "task" / supervisor.name / "children").read_text().split()
    processes = [supervisor] + [Path("/proc") / pid for pid in children]
    return b"".join((p / "stat").read_bytes() for p in processes if (p / "comm").read_text().strip() == "bolts")


folder = Path(os.environ["XDG_CACHE_HOME"]).parent

for run in range(1, 4):
    (folder / f"before-{run}").write_bytes(stats())
    for trial in range(30):
        mode = ("notification", "volume", "calendar", "music")[trial % 4]
        print(run, mode, time.monotonic_ns(), sep=",", flush=True)
        subprocess.run([os.environ["BIN"], "ctl", "--name", "test", "emit", "center", mode], check=True)
        time.sleep(.09)
    print(run, "end", time.monotonic_ns(), sep=",", flush=True)
    (folder / f"after-{run}").write_bytes(stats())
    time.sleep(.5)
    print(run, "idle", time.monotonic_ns(), sep=",", flush=True)
    time.sleep(1)
    print(run, "stop", time.monotonic_ns(), sep=",", flush=True)

with (folder / "duration").open("w") as log:
    for mode in ("notification", "volume", "calendar", "music") * 3:
        print(mode, time.monotonic_ns(), sep=",", file=log, flush=True)
        subprocess.run([os.environ["BIN"], "ctl", "--name", "test", "emit", "center", mode], check=True)
        time.sleep(.5)
