# NixOS VM test of a user's own lock screen (Milestone 12), session 4 of the lock's tests: battery, a media player with a cover,
# keyboard layouts and pictures, clicks and media keys, and that none of them can get in the way of locking and unlocking.
# Unlike sessions 1 to 3 it uses a virtual monitor, keyboard and mouse, so that input goes the same way as on a real computer.
{ pkgs, bolts, nixosModule }:
let
  python = pkgs.python3.withPackages (p: [ p.dbus-next ]);

  # Plain colors that nothing else on the screen has. The wallpaper is as large as a 4K monitor, with lines one pixel wide.
  pictures = pkgs.runCommand "bolts-lock-pictures" { nativeBuildInputs = [ pkgs.imagemagick pkgs.python3 ]; } ''
    mkdir $out
    magick -size 3840x2400 gradient:'#103050'-'#503070' \
      \( -size 6x6 xc:'#ffffff' -fill '#000000' -draw 'rectangle 0,0 2,5' -write mpr:lines +delete -size 900x900 tile:mpr:lines \) \
      -geometry +150+1350 -composite $out/wallpaper.png
    magick -size 256x256 xc:'#ff8800' $out/logo.png
    magick -size 600x800 xc:'#88ff00' $out/avatar.png
    magick -size 640x640 xc:'#ff00aa' $out/one.png
    magick -size 640x640 xc:'#00aaff' $out/two.png
    # Few bytes that would become 40000 by 40000 pixels.
    python3 - $out/huge.png <<'END'
    import struct, sys, zlib
    def chunk(kind, data): return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    pack = zlib.compressobj(9)
    rows = b"".join(pack.compress(bytes(5001 * 1000)) for _ in range(40)) + pack.flush()
    with open(sys.argv[1], "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", 40000, 40000, 1, 0, 0, 0, 0)) + chunk(b"IDAT", rows) + chunk(b"IEND", b""))
    END
  '';

  # A media player. It writes down what it is told.
  player = pkgs.writeText "player.py" ''
    import asyncio, sys
    from dbus_next import Variant, PropertyAccess
    from dbus_next.aio import MessageBus
    from dbus_next.service import ServiceInterface, dbus_property, method

    name, log, pictures = sys.argv[1:]
    songs = [("First song", "one.png"), ("Second song", "two.png"), ("Third song", "huge.png")]

    class Root(ServiceInterface):
        def __init__(self): super().__init__("org.mpris.MediaPlayer2")
        @dbus_property(access=PropertyAccess.READ)
        def Identity(self) -> "s": return name

    class Player(ServiceInterface):
        def __init__(self):
            super().__init__("org.mpris.MediaPlayer2.Player")
            self.song, self.playing = 0, True
        def write(self, what):
            with open(log, "a") as f: f.write(what + "\n")
        def go(self, by):
            self.song = (self.song + by) % len(songs)
            self.emit_properties_changed({"Metadata": self.Metadata})
        @method()
        def PlayPause(self):
            self.write("PlayPause")
            self.playing = not self.playing
            self.emit_properties_changed({"PlaybackStatus": self.PlaybackStatus})
        @method()
        def Next(self):
            self.write("Next")
            self.go(1)
        @method()
        def Previous(self):
            self.write("Previous")
            self.go(-1)
        @dbus_property(access=PropertyAccess.READ)
        def PlaybackStatus(self) -> "s": return "Playing" if self.playing else "Paused"
        @dbus_property(access=PropertyAccess.READ)
        def Metadata(self) -> "a{sv}":
            title, cover = songs[self.song]
            return {
                "mpris:trackid": Variant("o", f"/song/{self.song}"), "xesam:title": Variant("s", title),
                "xesam:artist": Variant("as", ["Somebody"]), "mpris:artUrl": Variant("s", f"file://{pictures}/{cover}"),
            }
        @dbus_property(access=PropertyAccess.READ)
        def CanPlay(self) -> "b": return True
        @dbus_property(access=PropertyAccess.READ)
        def CanPause(self) -> "b": return True
        @dbus_property(access=PropertyAccess.READ)
        def CanGoNext(self) -> "b": return True
        @dbus_property(access=PropertyAccess.READ)
        def CanGoPrevious(self) -> "b": return True
        @dbus_property(access=PropertyAccess.READ)
        def CanControl(self) -> "b": return True

    async def main():
        bus = await MessageBus().connect()
        bus.export("/org/mpris/MediaPlayer2", Root())
        bus.export("/org/mpris/MediaPlayer2", Player())
        await bus.request_name("org.mpris.MediaPlayer2." + name)
        await asyncio.get_running_loop().create_future()

    asyncio.run(main())
  '';

  # Starts the lock and measures how long it takes until --ready-fd says that the screen is locked.
  timed = pkgs.writeText "timed.py" ''
    import os, subprocess, sys, time
    out, *command = sys.argv[1:]
    r, w = os.pipe()
    start = time.monotonic()
    p = subprocess.Popen([*command, "--ready-fd", str(w)], pass_fds=(w,), stdin=subprocess.DEVNULL, stdout=open(out + ".log", "w"), stderr=subprocess.STDOUT)
    os.close(w)
    byte = os.read(r, 1)
    with open(out + ".ready", "w") as f: f.write(f"{(time.monotonic() - start) * 1000:.0f}" if byte == b"\x01" else "failed")
    code = p.wait()
    with open(out + ".rc", "w") as f: f.write(str(code))
  '';

  settings = pkgs.writeText "settings.toml" ''
    [theme]
    font = "DejaVu Sans"
    [lock]
    background = "${pictures}/wallpaper.png"
    avatar = "${pictures}/avatar.png"
    [lock.images]
    logo = "${pictures}/logo.png"
  '';

  broken = how: pkgs.writeText "settings.toml" ''
    [lock.images]
    ${how} = "${pictures}/logo.png"
  '';
  ways = [ "slot" "size" "zone" "clip" "crash" "greedy" "hang" ];

  configs = pkgs.runCommand "bolts-lock-configs" { } ''
    mkdir -p $out/full/lock $out/plain
    cp ${settings} $out/full/settings.toml
    cp ${./lock/lock.blood} $out/full/lock/lock.blood
    cp ${settings} $out/plain/settings.toml
    ${pkgs.lib.concatMapStringsSep "\n" (how: ''
      mkdir -p $out/${how}/lock
      cp ${broken how} $out/${how}/settings.toml
      cp ${./lock/broken.blood} $out/${how}/lock/lock.blood
    '') ways}
  '';

  swayConfig = pkgs.writeText "sway-config" ''
    output * bg #00ff00 solid_color
    output Virtual-1 resolution 1280x800 position 0,0
    input type:keyboard xkb_layout us,de
    xwayland disable
  '';
in
pkgs.testers.runNixOSTest {
  name = "bolts-lock-custom";
  # Mypy can't follow the lambdas.
  skipTypeCheck = true;

  nodes.machine = { pkgs, ... }: {
    imports = [ nixosModule ];

    virtualisation.memorySize = 3072;
    virtualisation.cores = 4;
    virtualisation.qemu.options = [ "-vga none -device virtio-gpu-pci" ];

    programs.bolts = {
      enable = true;
      package = bolts;
    };

    users.users.alice = {
      isNormalUser = true;
      password = "correct-horse-battery-staple";
      extraGroups = [ "video" ];
    };

    services.getty.autologinUser = "alice";
    services.upower.enable = true;
    # A battery that isn't there.
    boot.kernelModules = [ "test_power" ];
    hardware.graphics.enable = true;
    fonts.packages = [ pkgs.dejavu_fonts ];
    environment.systemPackages = [ pkgs.sway pkgs.swaybg pkgs.grim pkgs.imagemagick pkgs.jq pkgs.util-linux ];

    programs.bash.loginShellInit = ''
      if [ "$(tty)" = "/dev/tty1" ]; then
        export WLR_RENDERER=pixman WLR_BACKENDS=drm,libinput,headless WLR_HEADLESS_OUTPUTS=0 SWAYSOCK=/tmp/sway.sock
        exec sway -c ${swayConfig} > /tmp/sway.log 2>&1
      fi
    '';
  };

  testScript = ''
    import shlex
    import time

    PASSWORD = "correct-horse-battery-staple"
    GREEN, LOGO, AVATAR, ONE, TWO = "#00ff00", "#ff8800", "#88ff00", "#ff00aa", "#00aaff"
    # The wallpaper's lines, made three times smaller. They would all be gray if it had been smaller on its way.
    LIGHT, DARK, LINES = "#d5d5d5", "#2a2a2a", "290x290+55+455"
    # Where tests/lock/lock.blood has its buttons on this screen.
    PREVIOUS, PLAY, NEXT = (726, 701), (774, 701), (822, 701)
    ENV = (
        "HOME=/home/alice USER=alice XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus "
        "SWAYSOCK=/tmp/sway.sock WAYLAND_DISPLAY=wayland-1 PATH=/run/wrappers/bin:/run/current-system/sw/bin "
        "VK_DRIVER_FILES=${pkgs.mesa}/share/vulkan/icd.d/lvp_icd.x86_64.json"
    )
    report = []

    # Not su, whose PAM session would wait for the bus that is frozen below.
    def alice(cmd):
        return f"setpriv --reuid alice --regid users --init-groups --reset-env env {ENV} bash -c {shlex.quote(cmd)}"

    def as_alice(cmd):
        return machine.succeed(alice(cmd))

    def background(cmd):
        machine.succeed(alice(cmd) + " < /dev/null > /dev/null 2>&1 &")

    def read(path):
        return machine.execute(f"cat {path} 2> /dev/null")[1].strip()

    def wait_until(what, pred, timeout=15.0, interval=0.2):
        end = time.time() + timeout
        while time.time() < end:
            if pred():
                return
            time.sleep(interval)
        machine.screenshot("failed")
        raise Exception(f"timed out waiting for: {what}\n" + machine.execute("tail -n 30 /tmp/*.log")[1])

    # How much of a part of the screen has a color, in percent.
    def share(color, part="1280x800+0+0", output="Virtual-1"):
        return float(as_alice(
            f"grim -o {output} - | magick - -alpha off -crop {part} +repage -fuzz 3% -fill black +opaque '{color}' "
            f"-fill white -opaque '{color}' -format '%[fx:mean*100]' info:"
        ))

    def desktop_hidden(output="Virtual-1"):
        assert share(GREEN, output=output) < 0.1, "the desktop is visible"

    def pids():
        return [int(p) for p in machine.execute("pgrep -u alice -x bolts")[1].split()]

    def still_locked():
        assert len(pids()) == 1, "the lock is gone"
        desktop_hidden()

    # Where it has the player's cover and the user's picture.
    COVER, PICTURE = "88x88+422+657", "96x96+592+273"

    def lock(config, tag):
        machine.execute(f"rm -f /tmp/{tag}.*")
        background(f"${pkgs.python3}/bin/python3 ${timed} /tmp/{tag} bolts lock --config ${configs}/{config}")
        wait_until(f"{tag}: locked", lambda: read(f"/tmp/{tag}.ready") != "", timeout=30)
        ms = read(f"/tmp/{tag}.ready")
        assert ms != "failed", read(f"/tmp/{tag}.log")
        desktop_hidden()
        report.append(f"{tag}: locked and drawn {ms} ms after the start")
        return int(ms)

    # Characters that were typed before belong to the password, and nothing may be lost.
    def unlock(tag, rest=PASSWORD):
        start = time.time()
        machine.send_chars(rest + "\n")
        wait_until(f"{tag}: unlocked", lambda: read(f"/tmp/{tag}.rc") != "")
        report.append(f"{tag}: unlocked {(time.time() - start) * 1000:.0f} ms after the first of {len(rest)} keys")
        assert read(f"/tmp/{tag}.rc") == "0", read(f"/tmp/{tag}.log")
        wait_until(f"{tag}: the desktop is back", lambda: share(GREEN) > 90)
        assert pids() == [] and machine.execute("pgrep -u alice -x 'bolts-pictures|bolts-lock-draw'")[0] != 0, "something of the lock is left"

    def calls():
        return read("/tmp/player.calls").split()

    def mouse(*events):
        machine.qmp_client.send("input-send-event", {"events": [{"type": kind, "data": data} for kind, data in events]})

    def move(x, y):
        mouse(("abs", {"axis": "x", "value": round(x / 1280 * 32767)}), ("abs", {"axis": "y", "value": round(y / 800 * 32767)}))

    def click(at):
        move(*at)
        time.sleep(0.3)
        mouse(("btn", {"button": "left", "down": True}))
        time.sleep(0.05)
        mouse(("btn", {"button": "left", "down": False}))

    def expect_call(what, before):
        wait_until(f"the player hears {what}", lambda: calls() == before + [what], timeout=5)

    machine.wait_for_unit("multi-user.target")
    machine.succeed("systemctl start upower.service")
    machine.wait_until_succeeds("test -S /tmp/sway.sock && test -S /run/user/1000/wayland-1", timeout=30)
    wait_until("the desktop", lambda: share(GREEN) > 90)
    # Of the mice that QEMU has, the one that can be put anywhere.
    [tablet] = [line for line in machine.send_monitor_command("info mice").splitlines() if "Tablet" in line]
    machine.send_monitor_command("mouse_set " + tablet.split("#")[1].split(":")[0])
    background("${python}/bin/python3 ${player} good /tmp/player.calls ${pictures} 2> /tmp/player.log")
    wait_until("the player", lambda: machine.execute(alice("busctl --user list | grep -q MediaPlayer2.good"))[0] == 0)

    with subtest("4a: everything is shown, first by the built-in screen and then by the user's own"):
        lock("full", "cold")
        # It is still being built. What is typed meanwhile stays.
        machine.send_chars("corr")
        wait_until("the wallpaper on the built-in screen", lambda: share(LIGHT, LINES) > 40)
        machine.screenshot("4a-built-in")
        machine.succeed("pgrep -u alice -x blood")
        wait_until("the user's lock screen", lambda: share(LOGO, "40x40+24+24") > 90, timeout=240, interval=1)
        wait_until("the cover", lambda: share(ONE, COVER) > 90)
        assert share(AVATAR, PICTURE) > 70, "no picture of the user"
        assert share(LIGHT, LINES) > 40 and share(DARK, LINES) > 40, "the wallpaper is blurry"
        machine.screenshot("4a-custom")
        still_locked()

        # The keyboard's second layout, and Caps Lock.
        before = share("#d8d8d8", "200x40+924+24")
        as_alice("swaymsg input type:keyboard xkb_switch_layout 1")
        machine.send_key("caps_lock")
        wait_until("Caps Lock is on", lambda: share("#ab4642", "312x40+484+461") > 1)
        assert share("#d8d8d8", "200x40+924+24") != before, "the layout's name is the same"
        # The battery is nearly empty.
        assert share("#ab4642", "120x40+1136+24") < 0.1
        machine.succeed("echo 7 > /sys/module/test_power/parameters/battery_capacity")
        wait_until("a red battery", lambda: share("#ab4642", "120x40+1136+24") > 1)
        machine.screenshot("4a-changed")
        machine.send_key("caps_lock")
        as_alice("swaymsg input type:keyboard xkb_switch_layout 0")
        wait_until("Caps Lock is off", lambda: share("#ab4642", "312x40+484+461") < 0.1)

    with subtest("4b: clicks and media keys reach the player, and nothing else"):
        have = calls()
        assert have == []
        # Next to all buttons, on the field and in a corner.
        for at in [(640, 437), (2, 2), (600, 701), (1270, 790)]:
            click(at)
        time.sleep(0.5)
        assert calls() == have, f"a click beside the buttons did something: {calls()}"
        move(*PLAY)
        wait_until("the button lights up", lambda: share("#7cafc2", "44x44+752+679") > 30)
        machine.screenshot("4b-hover")
        click(PLAY)
        expect_call("PlayPause", have)
        time.sleep(0.3)
        machine.send_key("audioplay")
        expect_call("PlayPause", have + ["PlayPause"])
        have = calls()
        time.sleep(0.3)
        machine.send_key("audionext")
        expect_call("Next", have)
        wait_until("the next cover", lambda: share(TWO, COVER) > 90)
        machine.screenshot("4b-next")
        # The third song's cover is a decompression bomb. It must not be shown, and not hurt.
        have = calls()
        click(NEXT)
        expect_call("Next", have)
        wait_until("no cover", lambda: share(TWO, COVER) < 1)
        machine.screenshot("4b-bomb")
        have = calls()
        click(PREVIOUS)
        expect_call("Previous", have)
        wait_until("the cover before", lambda: share(TWO, COVER) > 90)
        time.sleep(0.3)
        have = calls()
        machine.send_key("audioprev")
        expect_call("Previous", have)
        still_locked()

    with subtest("4b: a monitor that is plugged in shows the pictures too"):
        as_alice("swaymsg create_output")
        wait_until("a second monitor", lambda: "HEADLESS-1" in as_alice("swaymsg -t get_outputs | jq -r '.[].name'"))
        wait_until("the user's lock screen on it", lambda: share(LOGO, "40x40+24+24", "HEADLESS-1") > 90)
        desktop_hidden("HEADLESS-1")
        as_alice("swaymsg output HEADLESS-1 unplug")
        time.sleep(0.5)
        still_locked()

    with subtest("nobody can look into the lock, and what it costs"):
        [pid] = pids()
        [helper] = machine.succeed("pgrep -u alice -x bolts-pictures").split()
        for look in ["ls /proc/{}/fd", "head -c 1 /proc/{}/environ", "head -c 1 /proc/{}/maps"]:
            # Any other program of alice's shows that the command works.
            as_alice(look.format("self"))
            assert machine.execute(alice(look.format(pid)))[0] != 0, f"alice can {look} of the lock"
        for who, p in [("lock", pid), ("helper", helper)]:
            rollup = machine.succeed(f"cat /proc/{p}/smaps_rollup /proc/{p}/status")
            size = {line.split(":")[0]: int(line.split()[1]) // 1024 for line in rollup.splitlines() if line.endswith(" kB")}
            report.append(f"memory of the {who}: {size['VmRSS']} MB, at most {size['VmHWM']} MB, its share {size['Pss']} MB, its own {size['Private_Dirty']} MB")
        def cpu():
            fields = [read(f"/proc/{p}/stat").rsplit(")", 1)[1].split() for p in [pid, helper]]
            return [(int(f[11]) + int(f[12])) * 10 for f in fields]
        # Something plays, and nobody touches anything.
        before = cpu()
        time.sleep(60)
        report.append("CPU time in a locked minute (lock, helper): " + ", ".join(f"{b - a} ms" for a, b in zip(before, cpu())))

        unlock("cold", PASSWORD[4:])

    with subtest("4c: a broken frame brings the built-in screen, and what was typed stays"):
        for how in ${builtins.toJSON ways}:
            lock(how, how)
            # The first has to be built.
            wait_until(f"{how}: the user's lock screen", lambda: share("#0000ff") > 90, timeout=240)
            machine.send_chars(PASSWORD[:7])
            wait_until(f"{how}: the built-in screen", lambda: "custom lock disabled" in read(f"/tmp/{how}.log") and share("#0000ff") < 0.1)
            still_locked()
            machine.screenshot(f"4c-{how}")
            unlock(how, PASSWORD[7:])
            print(read(f"/tmp/{how}.log"))

    with subtest("4c: whoever started the lock may be gone before it is ready"):
        background("bolts lock --config ${configs}/plain --ready-fd 9 9> >(true) > /tmp/unheard.log 2>&1; echo $? > /tmp/unheard.rc")
        wait_until("unheard: locked", lambda: share(GREEN) < 0.1)
        time.sleep(1)
        still_locked()
        unlock("unheard")

    buses = "dbus-daemon|dbus-broker|dbus-broker-lau"
    def freeze(signal, who=buses):
        machine.succeed(f"pkill -{signal} -x '{who}'")

    with subtest("4d: a player and a helper that are dead or frozen change nothing"):
        lock("full", "warm")
        wait_until("the cover", lambda: share(ONE, COVER) > 90)
        machine.succeed("pkill -STOP -f ${player}")
        click(PLAY)
        machine.send_key("audioplay")
        machine.send_chars(PASSWORD[:7])
        machine.succeed("pkill -9 -x bolts-pictures")
        time.sleep(1)
        still_locked()
        machine.succeed("pkill -CONT -f ${player}")
        have = calls()
        machine.send_key("audionext")
        wait_until("the player hears again", lambda: "Next" in calls()[len(have):], timeout=10)
        machine.screenshot("4d-helper-killed")
        still_locked()
        assert share(LOGO, "40x40+24+24") > 90, "the user's lock screen is gone"
        machine.succeed("pkill -9 -x bolts-lock-draw")
        machine.send_key("caps_lock")
        machine.send_key("caps_lock")
        wait_until("the built-in screen", lambda: share(LOGO, "40x40+24+24") < 1)
        still_locked()
        unlock("warm", PASSWORD[7:])

        machine.succeed("pkill -STOP -f ${player}")
        lock("full", "frozen-player")
        wait_until("the user's lock screen", lambda: share(LOGO, "40x40+24+24") > 90)
        unlock("frozen-player")
        machine.succeed("pkill -CONT -f ${player}")

    with subtest("4d: frozen buses never delay locking, typing or unlocking"):
        lock("full", "freeze-later")
        wait_until("the user's lock screen", lambda: share(LOGO, "40x40+24+24") > 90)
        freeze("STOP")
        click(PLAY)
        machine.send_key("audioplay")
        unlock("freeze-later")
        for config in ["full", "plain"]:
            ms = lock(config, f"frozen-{config}")
            assert ms < 3000, f"locking took {ms} ms with frozen buses"
            machine.screenshot(f"4d-frozen-{config}")
            machine.send_chars("wrong\n")
            wait_until("the password is wrong", lambda: share("#ab4642", "312x50+484+455") > 0.5)
            unlock(f"frozen-{config}")
        freeze("CONT")

    with subtest("a crash leaves the screen locked and no core dump"):
        machine.succeed("systemctl start systemd-coredump.socket")
        background("sleep 1000")
        machine.succeed("pkill -SEGV -u alice -x sleep")
        machine.wait_until_succeeds("coredumpctl list sleep", timeout=20)
        lock("full", "killed")
        machine.send_chars(PASSWORD)
        time.sleep(0.5)
        machine.succeed("pkill -SEGV -u alice -x bolts")
        wait_until("the lock is gone", lambda: pids() == [])
        time.sleep(2)
        desktop_hidden()
        assert machine.execute("coredumpctl list bolts")[0] != 0, "there is a core dump of the lock"
        wait_until("the helpers go with it", lambda: machine.execute("pgrep -x 'bolts-pictures|bolts-lock-draw'")[0] != 0, timeout=5)
        # The next one takes over.
        lock("full", "after-killed")
        unlock("after-killed")

    print("\n".join(["MEASURED", *report]))
    machine.succeed("cat > /tmp/measured.txt <<'END'\n" + "\n".join(report) + "\nEND")
    machine.copy_from_machine("/tmp/measured.txt")
  '';
}
