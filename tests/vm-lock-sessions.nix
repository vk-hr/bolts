# NixOS VM test for Milestone 4 (Security): NixOS module, standalone `bolts lock`,
# `ext_session_lock_v1` invariants, dynamic outputs, `bolts ctl lock` / `inhibit`,
# `polkitd` agent registration, and `systemd-logind` session lock / sleep inhibitor.
# Session 3 covers the optional custom `lock/lock.blood` screen and its automatic fail-safe fallback.
{ pkgs, bolts, nixosModule }:
pkgs.testers.runNixOSTest {
  name = "bolts-lock";

  nodes.machine = { pkgs, ... }: {
    imports = [ nixosModule ];

    virtualisation.memorySize = 2048;
    virtualisation.cores = 2;

    programs.bolts = {
      enable = true;
      package = bolts;
    };

    users.users.alice = {
      isNormalUser = true;
      password = "correct-horse-battery-staple";
      extraGroups = [ "video" "wheel" ];
    };

    services.getty.autologinUser = "alice";
    security.polkit.enable = true;

    fonts.packages = [ pkgs.dejavu_fonts ];

    environment.systemPackages = [
      pkgs.sway
      pkgs.swaybg
      pkgs.grim
      pkgs.imagemagick
      pkgs.wtype
      pkgs.dbus
      pkgs.mesa
      pkgs.jq
      pkgs.python3
    ];
  };

  testScript = ''
    import shlex
    import time

    VK_ICD = "${pkgs.mesa}/share/vulkan/icd.d/lvp_icd.x86_64.json"
    SWAY_CONF = "/tmp/bolts-sway.conf"

    def alice_env(runtime_dir, wayland_display, swaysock):
        return (
            f"XDG_RUNTIME_DIR={runtime_dir} "
            f"WAYLAND_DISPLAY={wayland_display} "
            f"SWAYSOCK={swaysock} "
            f"VK_DRIVER_FILES={VK_ICD} "
            f"WLR_BACKENDS=headless "
            f"WLR_LIBINPUT_NO_DEVICES=1 "
            f"WLR_RENDERER=pixman"
        )

    def as_alice(cmd):
        return machine.succeed(f"su - alice -c {shlex.quote(cmd)}")

    def green_pct(runtime_dir, wayland_display, swaysock, output):
        env = alice_env(runtime_dir, wayland_display, swaysock)
        out = as_alice(
            f"{env} grim -o {output} - | "
            f"magick - -alpha off -fuzz 2% -fill black +opaque '#00FF00' "
            f"-fill white -opaque '#00FF00' -format '%[fx:mean*100]' info:"
        ).strip()
        return float(out)

    def wait_until(pred, timeout=15.0, interval=0.25, desc="condition", on_fail=None):
        deadline = time.time() + timeout
        while time.time() < deadline:
            if pred():
                return
            time.sleep(interval)
        extra = f"\n{on_fail()}" if on_fail else ""
        raise Exception(f"Timed out waiting for: {desc}{extra}")

    def start_sway(runtime_dir, swaysock):
        machine.succeed(
            f"mkdir -p {runtime_dir} && chown alice:users {runtime_dir} && chmod 700 {runtime_dir}"
        )
        as_alice(
            f"XDG_RUNTIME_DIR={runtime_dir} SWAYSOCK={swaysock} "
            f"WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 WLR_RENDERER=pixman "
            f"sway -c {SWAY_CONF} > {runtime_dir}/sway.log 2>&1 &"
        )
        wait_until(
            lambda: machine.execute(f"test -S {swaysock}")[0] == 0,
            timeout=15.0,
            desc=f"sway socket {swaysock}",
        )
        wayland_display = as_alice(
            f"cd {runtime_dir} && ls -d wayland-[0-9] | head -n 1"
        ).strip()
        assert wayland_display, "WAYLAND_DISPLAY not found"
        wait_until(
            lambda: green_pct(runtime_dir, wayland_display, swaysock, "HEADLESS-1") > 90.0,
            timeout=15.0,
            desc="HEADLESS-1 shows #00ff00 desktop",
            on_fail=lambda: f"green={green_pct(runtime_dir, wayland_display, swaysock, 'HEADLESS-1')} log={machine.execute(f'cat {runtime_dir}/sway.log')[1]}",
        )
        return wayland_display

    machine.wait_for_unit("multi-user.target")
    machine.wait_for_unit("systemd-logind.service")
    machine.wait_until_succeeds("loginctl list-sessions --no-legend | grep -q alice")

    sway_cfg = (
        "output * bg #00ff00 solid_color\n"
        "output HEADLESS-1 resolution 800x600 position 0,0\n"
        "xwayland disable\n"
    )
    machine.succeed(f"printf '%s' {shlex.quote(sway_cfg)} > {SWAY_CONF}")

    # --- Session 1: wrong password, monitor added while locked, right password, crash while locked ---
    rt1 = "/tmp/bolts-rt1"
    sock1 = f"{rt1}/sway.sock"
    wd1 = start_sway(rt1, sock1)
    env1 = alice_env(rt1, wd1, sock1)

    # 1. Wrong password: start bolts lock, verify desktop hidden, enter wrong password, stays locked.
    as_alice(
        f"({env1} bolts lock > {rt1}/lock.log 2>&1; echo $? > {rt1}/lock.rc) </dev/null >/dev/null 2>&1 &"
    )
    wait_until(
        lambda: green_pct(rt1, wd1, sock1, "HEADLESS-1") < 0.1,
        timeout=15.0,
        desc="HEADLESS-1 locked (no #00ff00 visible)",
    )
    as_alice(f"{env1} wtype -s 50 'wrong-password' -k Return")
    time.sleep(1.5)
    machine.succeed("pgrep -u alice -x bolts")
    assert green_pct(rt1, wd1, sock1, "HEADLESS-1") < 0.1, "Desktop leaked after wrong password!"

    # 2. Monitor added while locked: create HEADLESS-2 and verify it is also locked (never shows #00ff00).
    as_alice(f"{env1} swaymsg create_output")
    wait_until(
        lambda: "HEADLESS-2" in as_alice(f"{env1} swaymsg -t get_outputs | jq -r '.[].name'"),
        timeout=10.0,
        desc="HEADLESS-2 created",
    )
    wait_until(
        lambda: green_pct(rt1, wd1, sock1, "HEADLESS-2") < 0.1,
        timeout=10.0,
        desc="HEADLESS-2 covered by lock surface",
    )
    assert green_pct(rt1, wd1, sock1, "HEADLESS-1") < 0.1, "HEADLESS-1 leaked after create_output!"

    # 3. Right password: type real password, verify bolts lock exits 0 and #00ff00 desktop returns.
    as_alice(f"{env1} wtype -k Escape")
    time.sleep(0.2)
    as_alice(f"{env1} wtype -s 50 'correct-horse-battery-staple' -k Return")
    wait_until(
        lambda: machine.execute(f"test -s {rt1}/lock.rc")[0] == 0,
        timeout=15.0,
        desc="bolts lock exits after right password",
    )
    rc = machine.succeed(f"cat {rt1}/lock.rc").strip()
    assert rc == "0", f"bolts lock exited with {rc}, expected 0"
    wait_until(
        lambda: green_pct(rt1, wd1, sock1, "HEADLESS-1") > 90.0,
        timeout=10.0,
        desc="#00ff00 desktop visible again after unlock",
    )

    # 4. Crash / kill while locked: kill -9 bolts lock and verify desktop is NEVER revealed.
    as_alice(f"{env1} bolts lock > {rt1}/lock2.log 2>&1 &")
    wait_until(
        lambda: green_pct(rt1, wd1, sock1, "HEADLESS-1") < 0.1,
        timeout=15.0,
        desc="HEADLESS-1 locked before kill -9",
    )
    machine.succeed("pkill -9 -u alice -x bolts")
    time.sleep(1.0)
    assert machine.execute("pgrep -u alice -x bolts")[0] != 0, "bolts process still running after kill -9"
    assert green_pct(rt1, wd1, sock1, "HEADLESS-1") < 0.1, "Desktop revealed after kill -9 on HEADLESS-1!"
    assert green_pct(rt1, wd1, sock1, "HEADLESS-2") < 0.1, "Desktop revealed after kill -9 on HEADLESS-2!"

    # Tear down permanently-locked sway instance 1.
    machine.execute("pkill -9 -u alice sway")
    time.sleep(0.5)

    # --- Session 2: sleep delay inhibitor, --ready-fd, bolts ctl lock, and logind Session.Lock ---
    rt2 = "/tmp/bolts-rt2"
    sock2 = f"{rt2}/sway.sock"
    wd2 = start_sway(rt2, sock2)
    env2 = alice_env(rt2, wd2, sock2)
    cfg2 = f"{rt2}/config"
    alice_sid = machine.succeed("loginctl list-sessions --no-legend | awk '/alice/{print $1; exit}'").strip()
    assert alice_sid, "alice logind session id not found"
    alice_uid = machine.succeed("id -u alice").strip()
    session_cgroup = f"/sys/fs/cgroup/user.slice/user-{alice_uid}.slice/session-{alice_sid}.scope/cgroup.procs"

    def in_alice_session(cmd):
        return machine.execute(
            f"sh -c 'echo $$ > {session_cgroup} && exec su - alice -c \"$1\"' _ {shlex.quote(cmd)}"
        )

    as_alice(f"{env2} bolts init --config {cfg2}")
    as_alice(f"sed -i 's/^# *polkit_agent = true/polkit_agent = true/' {cfg2}/settings.toml && grep -q '^polkit_agent = true' {cfg2}/settings.toml")
    rc_run, out_run = in_alice_session(
        f"{env2} XDG_SESSION_ID={alice_sid} XDG_CACHE_HOME={rt2}/cache "
        f"BOLTS_COPY_FALLBACK=1 bolts run --config {cfg2} > {rt2}/bolts.log 2>&1 &"
    )
    assert rc_run == 0, f"failed to start bolts run in session: {out_run}"
    wait_until(
        lambda: machine.execute(f"test -S {rt2}/bolts/ctl.sock")[0] == 0,
        timeout=30.0,
        desc="bolts ctl.sock ready",
    )

    # 5a. Sleep delay inhibitor is held in systemd-logind while lock_on_sleep = true.
    wait_until(
        lambda: "bolts" in machine.succeed("systemd-inhibit --list --no-legend"),
        timeout=15.0,
        desc="systemd-logind sleep delay inhibitor held by bolts",
    )
    inhibit_list = machine.succeed("systemd-inhibit --list --no-legend")
    assert any("bolts" in line and "sleep" in line and "delay" in line for line in inhibit_list.splitlines()), (
        f"Expected bolts sleep delay inhibitor in:\n{inhibit_list}"
    )

    # 5a2. Polkit authentication agent registered with real polkitd for alice's session:
    # probing RegisterAuthenticationAgent for the same session must fail with "already exists".
    probe_cmd = (
        f"busctl --system call org.freedesktop.PolicyKit1 "
        f"/org/freedesktop/PolicyKit1/Authority org.freedesktop.PolicyKit1.Authority "
        f"RegisterAuthenticationAgent '(sa{{sv}})ss' unix-session 1 session-id s {alice_sid} "
        f"en_US.UTF-8 /org/bolts/Probe 2>&1"
    )
    def polkit_registered():
        rc, out = in_alice_session(probe_cmd)
        return rc != 0 and "already exists" in out

    wait_until(
        polkit_registered,
        timeout=15.0,
        desc="polkitd reports an authentication agent already exists for alice's session",
        on_fail=lambda: f"probe={in_alice_session(probe_cmd)}\nbolts.log:\n{machine.execute(f'cat {rt2}/bolts.log')[1]}",
    )

    # 5a3. Idle inhibitor (`bolts ctl inhibit on` / `off`) succeeds over ctl.sock.
    as_alice(f"{env2} bolts ctl inhibit on")
    as_alice(f"{env2} bolts ctl inhibit off")

    # 5b. `bolts ctl lock` locks the session cleanly.
    as_alice(f"{env2} bolts ctl lock")
    wait_until(
        lambda: green_pct(rt2, wd2, sock2, "HEADLESS-1") < 0.1,
        timeout=15.0,
        desc="HEADLESS-1 locked via bolts ctl lock",
    )
    time.sleep(0.5)
    as_alice(f"{env2} wtype -s 50 'correct-horse-battery-staple' -k Return")
    wait_until(
        lambda: green_pct(rt2, wd2, sock2, "HEADLESS-1") > 80.0,
        timeout=15.0,
        desc="HEADLESS-1 unlocked after bolts ctl lock",
        on_fail=lambda: f"green={green_pct(rt2, wd2, sock2, 'HEADLESS-1')} procs={machine.execute('pgrep -a bolts')[1]} log={machine.execute(f'cat {rt2}/bolts.log')[1]}",
    )

    # 5c. systemd-logind Lock signal for alice's session locks cleanly.
    machine.succeed(f"loginctl lock-session {alice_sid}")
    wait_until(
        lambda: green_pct(rt2, wd2, sock2, "HEADLESS-1") < 0.1,
        timeout=15.0,
        desc="HEADLESS-1 locked via loginctl lock-session",
    )
    time.sleep(0.5)
    as_alice(f"{env2} wtype -s 50 'correct-horse-battery-staple' -k Return")
    wait_until(
        lambda: green_pct(rt2, wd2, sock2, "HEADLESS-1") > 80.0,
        timeout=15.0,
        desc="HEADLESS-1 unlocked after logind lock",
    )

    # 5c2. A lock that refuses to start is reported, and the inhibitor is still held. The next lock works.
    as_alice(f"cp {cfg2}/settings.toml {rt2}/good.toml && sed -i 's/^# pam_service = .*/pam_service = \"missing\"/' {cfg2}/settings.toml && grep -q '^pam_service' {cfg2}/settings.toml")
    as_alice(f"{env2} bolts ctl lock")
    refused = "The screen could not be locked: PAM service 'missing' not found"
    wait_until(
        lambda: refused in machine.succeed(f"cat {rt2}/bolts.log"),
        timeout=15.0,
        desc="the shell says that the lock refused",
        on_fail=lambda: machine.execute(f"cat {rt2}/bolts.log")[1],
    )
    assert "bolts" in machine.succeed("systemd-inhibit --list --no-legend"), "a lock without suspend gave the inhibitor up"
    as_alice(f"cp {rt2}/good.toml {cfg2}/settings.toml")
    as_alice(f"{env2} bolts ctl lock")
    wait_until(
        lambda: green_pct(rt2, wd2, sock2, "HEADLESS-1") < 0.1,
        timeout=15.0,
        desc="HEADLESS-1 locked after a lock that refused",
    )
    time.sleep(0.5)
    as_alice(f"{env2} wtype -s 50 'correct-horse-battery-staple' -k Return")
    wait_until(
        lambda: green_pct(rt2, wd2, sock2, "HEADLESS-1") > 80.0,
        timeout=15.0,
        desc="HEADLESS-1 unlocked after a lock that refused",
    )

    # 5d. `bolts lock --ready-fd N` signals byte 1 only after the lock surface is drawn.
    ready_py = (
        f"import os, subprocess; r, w = os.pipe(); "
        f"p = subprocess.Popen(['bolts', 'lock', '--config', {cfg2!r}, '--ready-fd', str(w)], "
        f"pass_fds=(w,), stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL); "
        f"os.close(w); b = os.read(r, 1); os.close(r); "
        f"assert b == b'\\x01', f'got {{b!r}}'; print(b[0])"
    )
    ready_out = as_alice(f"{env2} python3 -c {shlex.quote(ready_py)}").strip()
    assert ready_out == "1", f"Expected ready byte 1, got {ready_out!r}"
    assert green_pct(rt2, wd2, sock2, "HEADLESS-1") < 0.1, "Desktop still visible after --ready-fd signaled!"
    time.sleep(0.3)
    as_alice(f"{env2} wtype -s 50 'correct-horse-battery-staple' -k Return")
    wait_until(
        lambda: green_pct(rt2, wd2, sock2, "HEADLESS-1") > 80.0,
        timeout=15.0,
        desc="HEADLESS-1 unlocked after --ready-fd lock",
    )

    # --- Session 3: optional custom lock screen (`<config>/lock/lock.blood`) and its fail-safe fallback ---
    machine.execute("pkill -u alice -x bolts")
    machine.execute("pkill -9 -u alice sway")
    time.sleep(0.5)
    rt3 = "/tmp/bolts-rt3"
    sock3 = f"{rt3}/sway.sock"
    wd3 = start_sway(rt3, sock3)
    env3 = alice_env(rt3, wd3, sock3) + f" XDG_CACHE_HOME={rt3}/cache"

    def color_pct(output, hex_color):
        out = as_alice(
            f"{alice_env(rt3, wd3, sock3)} grim -o {output} - | "
            f"magick - -alpha off -fuzz 2% -fill black +opaque '{hex_color}' "
            f"-fill white -opaque '{hex_color}' -format '%[fx:mean*100]' info:"
        ).strip()
        return float(out)

    def write_custom_lock(cfg, source):
        as_alice(f"mkdir -p {cfg}/lock")
        machine.succeed(f"cat > {cfg}/lock/lock.blood <<'BLOOD_EOF'\n{source}\nBLOOD_EOF")
        machine.succeed(f"chown -R alice:users {cfg}")

    def start_lock(cfg, tag):
        as_alice(
            f"({env3} bolts lock --config {cfg} > {rt3}/{tag}.log 2>&1; echo $? > {rt3}/{tag}.rc) "
            f"</dev/null >/dev/null 2>&1 &"
        )

    def lock_log(tag):
        return machine.execute(f"cat {rt3}/{tag}.log")[1]

    def finish_unlock(tag):
        as_alice(f"{env3} wtype -k Escape")
        time.sleep(0.2)
        as_alice(f"{env3} wtype -s 50 'correct-horse-battery-staple' -k Return")
        wait_until(
            lambda: machine.execute(f"test -s {rt3}/{tag}.rc")[0] == 0,
            timeout=15.0,
            desc=f"bolts lock ({tag}) exits after right password",
            on_fail=lambda: lock_log(tag),
        )
        assert machine.succeed(f"cat {rt3}/{tag}.rc").strip() == "0", f"{tag}: bolts lock did not exit 0"
        wait_until(
            lambda: green_pct(rt3, wd3, sock3, "HEADLESS-1") > 90.0,
            timeout=10.0,
            desc=f"#00ff00 desktop visible again after {tag} unlock",
        )

    # 3a. A valid custom lock.blood is built in the background, then takes over from the built-in
    # screen. The desktop stays hidden throughout, wrong passwords are rejected, and a monitor that
    # is added while locked is covered too.
    cfg3a = f"{rt3}/config-a"
    write_custom_lock(cfg3a, "\n".join([
        "namespace lock",
        "",
        "pub fn draw(state: bolts.lock.kit.LockState, mut v: bolts.lock.kit.LockView) {",
        "    v.fill(0, 0, 255, 255)",
        "    v.text(0.0, 20.0, 300.0, 40.0, 24.0, state.clock_hm, 255, 255, 255, 255)",
        "}",
    ]))
    start_lock(cfg3a, "lock3a")
    wait_until(
        lambda: green_pct(rt3, wd3, sock3, "HEADLESS-1") < 0.1,
        timeout=15.0,
        desc="HEADLESS-1 locked (built-in screen while the custom one builds)",
        on_fail=lambda: lock_log("lock3a"),
    )
    wait_until(
        lambda: color_pct("HEADLESS-1", "#0000ff") > 80.0,
        timeout=180.0,
        interval=1.0,
        desc="HEADLESS-1 shows the custom #0000ff lock screen",
        on_fail=lambda: lock_log("lock3a"),
    )
    assert green_pct(rt3, wd3, sock3, "HEADLESS-1") < 0.1, "Desktop leaked behind the custom lock!"
    as_alice(f"{env3} wtype -s 50 'wrong-password' -k Return")
    time.sleep(1.5)
    machine.succeed("pgrep -u alice -x bolts")
    assert green_pct(rt3, wd3, sock3, "HEADLESS-1") < 0.1, "Desktop leaked after wrong password on custom lock!"
    assert color_pct("HEADLESS-1", "#0000ff") > 80.0, "Custom lock vanished after a wrong password"
    as_alice(f"{env3} swaymsg create_output")
    wait_until(
        lambda: "HEADLESS-2" in as_alice(f"{env3} swaymsg -t get_outputs | jq -r '.[].name'"),
        timeout=10.0,
        desc="HEADLESS-2 created",
    )
    wait_until(
        lambda: color_pct("HEADLESS-2", "#0000ff") > 80.0,
        timeout=15.0,
        desc="HEADLESS-2 covered by the custom lock screen",
        on_fail=lambda: lock_log("lock3a"),
    )
    assert green_pct(rt3, wd3, sock3, "HEADLESS-2") < 0.1, "HEADLESS-2 leaked the desktop"
    finish_unlock("lock3a")

    # 3b. A crashing lock.blood is caught and the built-in screen takes over. Zero lockout risk.
    cfg3b = f"{rt3}/config-b"
    write_custom_lock(cfg3b, "\n".join([
        "namespace lock",
        "",
        "pub fn draw(state: bolts.lock.kit.LockState, mut v: bolts.lock.kit.LockView) {",
        "    assert state.width == 12345",
        "    v.fill(0, 0, 255, 255)",
        "}",
    ]))
    start_lock(cfg3b, "lock3b")
    wait_until(
        lambda: "custom lock disabled" in lock_log("lock3b"),
        timeout=180.0,
        interval=1.0,
        desc="crashing custom lock is caught and disabled",
        on_fail=lambda: lock_log("lock3b"),
    )
    time.sleep(0.5)
    machine.succeed("pgrep -u alice -x bolts")
    assert green_pct(rt3, wd3, sock3, "HEADLESS-1") < 0.1, "Desktop leaked after the custom lock crashed!"
    assert green_pct(rt3, wd3, sock3, "HEADLESS-2") < 0.1, "HEADLESS-2 leaked after the custom lock crashed!"
    assert color_pct("HEADLESS-1", "#0000ff") < 1.0, "Built-in lock screen did not replace the crashed custom one"
    finish_unlock("lock3b")

    # 3c. A hanging lock.blood is stopped by the 500 ms watchdog, then the built-in screen takes over.
    cfg3c = f"{rt3}/config-c"
    write_custom_lock(cfg3c, "\n".join([
        "namespace lock",
        "",
        "pub fn draw(state: bolts.lock.kit.LockState, mut v: bolts.lock.kit.LockView) {",
        "    let n: u64 = 0",
        "    while state.width != 12345 { n += 1 }",
        "    v.fill(0, 0, 255, 255)",
        "}",
    ]))
    start_lock(cfg3c, "lock3c")
    wait_until(
        lambda: "custom lock disabled" in lock_log("lock3c"),
        timeout=180.0,
        interval=1.0,
        desc="hanging custom lock is stopped by the watchdog",
        on_fail=lambda: lock_log("lock3c"),
    )
    assert "500 ms" in lock_log("lock3c"), f"Expected a watchdog diagnostic:\n{lock_log('lock3c')}"
    time.sleep(0.5)
    machine.succeed("pgrep -u alice -x bolts")
    assert green_pct(rt3, wd3, sock3, "HEADLESS-1") < 0.1, "Desktop leaked after the custom lock hung!"
    assert green_pct(rt3, wd3, sock3, "HEADLESS-2") < 0.1, "HEADLESS-2 leaked after the custom lock hung!"
    assert color_pct("HEADLESS-1", "#0000ff") < 1.0, "Built-in lock screen did not replace the hung custom one"
    finish_unlock("lock3c")
  '';
}
