# NixOS VM test for `bolts greeter` with the real greetd and PAM, in cage on a screen and keyboard of the VM.
{ pkgs, bolts }:
let
  # Writes down who and what it is, and stays until the file `leave` is there.
  session = pkgs.writeShellScript "session" ''
    { id -un; printf '%s\n' "$@" "$XDG_SESSION_TYPE" "$XDG_CURRENT_DESKTOP"; } > "$HOME/$1.tmp"
    mv "$HOME/$1.tmp" "$HOME/$1"
    until [ -e "$HOME/leave" ]; do sleep 0.2; done
  '';
  entry = name: pkgs.writeTextDir "${name}.desktop" ''
    [Desktop Entry]
    Type=Application
    Name=${name}
    Exec=${session} ${name} "two words; $HOME"
    DesktopNames=${name};wl;
  '';
in
pkgs.testers.runNixOSTest {
  name = "bolts-greeter";

  nodes.machine = {
    virtualisation.memorySize = 2048;
    virtualisation.cores = 2;
    hardware.graphics.enable = true;
    fonts.packages = [ pkgs.dejavu_fonts ];

    users.users.alice = {
      isNormalUser = true;
      password = "correct horse";
    };

    environment.etc."bolts/settings.toml".text = ''
      [greeter]
      sessions_dir = "${pkgs.symlinkJoin { name = "sessions"; paths = [ (entry "alpha") (entry "beta") ]; }}"
      default_session = "alpha"
    '';

    services.greetd = {
      enable = true;
      settings.default_session = {
        user = "greeter";
        command = "${pkgs.writeShellScript "greeter" ''
          export WLR_RENDERER=pixman VK_DRIVER_FILES=${pkgs.mesa}/share/vulkan/icd.d/lvp_icd.x86_64.json
          export HOME=$(mktemp -d)
          exec ${pkgs.cage}/bin/cage -s -- ${bolts}/bin/bolts greeter > /tmp/greeter.log 2>&1
        ''}";
      };
    };
  };

  testScript = ''
    def failures():
        return int(machine.succeed("grep -c 'greetd says' /tmp/greeter.log || true"))

    def greeter_runs():
        machine.wait_until_succeeds("pgrep -u greeter -f 'bolts greeter$'", timeout=60)
        machine.sleep(6)

    machine.wait_for_unit("greetd.service")
    greeter_runs()
    machine.screenshot("name")
    machine.send_chars("alice\n", delay=0.05)
    machine.sleep(2)
    machine.send_chars("wrong", delay=0.05)
    machine.screenshot("password")
    machine.send_chars("\n")
    machine.wait_until_succeeds("grep -q 'greetd says' /tmp/greeter.log", timeout=20)
    machine.sleep(3)
    machine.screenshot("wrong")
    machine.fail("test -e /home/alice/alpha")

    # The password is asked for again, and the other session is chosen.
    machine.send_key("tab")
    machine.send_key("right")
    machine.send_key("tab")
    machine.send_chars("correct horse\n", delay=0.05)
    machine.wait_until_succeeds("test -e /home/alice/beta", timeout=30)
    said = machine.succeed("cat /home/alice/beta").splitlines()
    assert said == ["alice", "beta", "two words; $HOME", "wayland", "beta:wl"], said
    machine.succeed("loginctl list-sessions --no-legend | grep -q alice")
    machine.fail("pgrep -u greeter -f 'bolts greeter$'")
    # Other programs of its user can't see what it knew, and nothing of it is in the logs.
    machine.fail("journalctl --no-pager | grep -q 'correct horse'")
    machine.fail("grep -q 'correct horse' /tmp/greeter.log")

    # When the session ends, the next one can log in.
    machine.succeed("touch /home/alice/leave")
    greeter_runs()
    machine.succeed("rm /home/alice/leave")
    machine.send_chars("alice\n", delay=0.05)
    machine.sleep(2)
    machine.send_chars("correct horse\n", delay=0.05)
    machine.wait_until_succeeds("test -e /home/alice/alpha", timeout=30)
  '';
}
