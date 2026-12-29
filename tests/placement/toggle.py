"""Time from just before spawning the CLI. Match commits in report.nu."""
import os, subprocess, sys, time

if "--first" in sys.argv:
    print(time.monotonic_ns(), flush=True)
    subprocess.run([os.environ["BIN"], "ctl", "--name", "test", "toggle", "launcher"], check=True)
    time.sleep(.35)
    sys.exit()

for run in range(1, 4):
    for trial in range(1, 31):
        for action in ("open", "close"):
            print(action, run, trial, time.monotonic_ns(), sep=",", flush=True)
            subprocess.run([os.environ["BIN"], "ctl", "--name", "test", "toggle", "launcher"], check=True)
            time.sleep(.25 if action == "open" else .12)
