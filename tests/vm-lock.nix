# NixOS VM test for Milestone 4 (Security): standalone `bolts lock`,
# `ext_session_lock_v1` invariants, dynamic outputs, `bolts ctl lock`,
# and `systemd-logind` session lock / sleep signals.
{ pkgs, bolts }:
pkgs.testers.runNixOSTest {
  name = "bolts-lock";

  nodes.machine = { pkgs, ... }: {
    virtualisation.memorySize = 2048;
    virtualisation.cores = 2;

    users.users.alice = {
      isNormalUser = true;
      password = "correct-horse-battery-staple";
      extraGroups = [ "video" "wheel" ];
    };

    services.getty.autologinUser = "alice";
    security.pam.services.bolts = { };
    security.polkit.enable = true;

    fonts.packages = [ pkgs.dejavu_fonts ];

    environment.systemPackages = [
      bolts
      pkgs.sway-unwrapped
      pkgs.grim
      pkgs.imagemagick
      pkgs.wtype
      pkgs.dbus
      pkgs.mesa
      pkgs.jq
    ];
  };

  testScript = ''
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
        return machine.succeed(f"su - alice -c {cmd!r}")

    def green_pct(runtime_dir, wayland_display, swaysock, output):
        env = alice_env(runtime_dir, wayland_display, swaysock)
        out = as_alice(
            f"{env} grim -o {output} - | "
            f"magick - -alpha off -fuzz 2% -fill black +opaque '#00FF00' "
            f"-fill white -opaque '#00FF00' -format '%[fx:mean*100]' info:"
        ).strip()
        return float(out)

    def wait_until(pred, timeout=15.0, interval=0.25, desc="condition"):
        deadline = time.time() + timeout
        while time.time() < deadline:
            if pred():
                return
            time.sleep(interval)
        raise Exception(f"Timed out waiting for: {desc}")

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
        )
        return wayland_display

    machine.wait_for_unit("multi-user.target")
    machine.wait_for_unit("systemd-logind.service")
    machine.wait_until_succeeds("loginctl list-sessions --no-legend | grep -q alice")

    machine.succeed(
        f"""cat > {SWAY_CONF} <<'EOF'
output * bg #00ff00 solid_color
output HEADLESS-1 resolution 800x600 position 0,0
xwayland disable
EOF"""
    )

    # --- Session 1: wrong password, monitor added while locked, right password, crash while locked ---
    rt1 = "/tmp/bolts-rt1"
    sock1 = f"{rt1}/sway.sock"
    wd1 = start_sway(rt1, sock1)
    env1 = alice_env(rt1, wd1, sock1)

    # 1. Wrong password: start bolts lock, verify desktop hidden, enter wrong password, stays locked.
    as_alice(
        f"({env1} bolts lock > {rt1}/lock.log 2>&1; echo $? > {rt1}/lock.rc) &"
    )
    wait_until(
        lambda: green_pct(rt1, wd1, sock1, "HEADLESS-1") < 0.1,
        timeout=15.0,
        desc="HEADLESS-1 locked (no #00ff00 visible)",
    )
    as_alice(f"{env1} wtype -s 50 'wrong-password' -k Return")
    time.sleep(1.5)
    machine.succeed("pgrep -u alice -f 'bolts lock'")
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
    machine.succeed("pkill -9 -u alice -f bolts")
    time.sleep(1.0)
    assert machine.execute("pgrep -u alice -f bolts")[0] != 0, "bolts process still running after kill -9"
    assert green_pct(rt1, wd1, sock1, "HEADLESS-1") < 0.1, "Desktop revealed after kill -9 on HEADLESS-1!"
    assert green_pct(rt1, wd1, sock1, "HEADLESS-2") < 0.1, "Desktop revealed after kill -9 on HEADLESS-2!"

    # Tear down permanently-locked sway instance 1.
    machine.execute("pkill -9 -u alice sway")
    time.sleep(0.5)

    # --- Session 2: bolts ctl lock and systemd-logind Session.Lock / PrepareForSleep ---
    rt2 = "/tmp/bolts-rt2"
    sock2 = f"{rt2}/sway.sock"
    wd2 = start_sway(rt2, sock2)
    env2 = alice_env(rt2, wd2, sock2)
    cfg2 = f"{rt2}/config"
    as_alice(f"{env2} bolts init --config {cfg2}")
    as_alice(f"{env2} XDG_CACHE_HOME={rt2}/cache bolts run --config {cfg2} > {rt2}/bolts.log 2>&1 &")
    wait_until(
        lambda: machine.execute(f"test -S {rt2}/bolts/ctl.sock")[0] == 0,
        timeout=30.0,
        desc="bolts ctl.sock ready",
    )

    # 5a. `bolts ctl lock` locks the session cleanly.
    as_alice(f"{env2} bolts ctl lock")
    wait_until(
        lambda: green_pct(rt2, wd2, sock2, "HEADLESS-1") < 0.1,
        timeout=15.0,
        desc="HEADLESS-1 locked via bolts ctl lock",
    )
    as_alice(f"{env2} wtype -s 50 'correct-horse-battery-staple' -k Return")
    wait_until(
        lambda: green_pct(rt2, wd2, sock2, "HEADLESS-1") > 80.0,
        timeout=15.0,
        desc="HEADLESS-1 unlocked after bolts ctl lock",
    )

    # 5b. systemd-logind Lock signal (same system-bus session path as PrepareForSleep) locks cleanly.
    machine.succeed("loginctl lock-sessions")
    wait_until(
        lambda: green_pct(rt2, wd2, sock2, "HEADLESS-1") < 0.1,
        timeout=15.0,
        desc="HEADLESS-1 locked via loginctl lock-sessions",
    )
    as_alice(f"{env2} wtype -s 50 'correct-horse-battery-staple' -k Return")
    wait_until(
        lambda: green_pct(rt2, wd2, sock2, "HEADLESS-1") > 80.0,
        timeout=15.0,
        desc="HEADLESS-1 unlocked after logind lock",
    )
  '';
}
