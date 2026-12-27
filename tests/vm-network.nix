# NixOS VM test for the network service of Milestone 10, against the real NetworkManager: a cable that is pulled,
# Wi-Fi from simulated radios, a hotspot that another machine joins, WireGuard, and a VPN plugin with a banner.
# `serve` is pkg/bolts/services/testdata/network-serve.
{ pkgs, serve }:
let
  bus = "DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/dbus/system_bus_socket";
  python = pkgs.python3.withPackages (p: [ p.pygobject3 ]);
  # Everyone may own the name and talk to it, on this machine.
  policy = pkgs.writeTextDir "share/dbus-1/system.d/stand.conf" ''
    <!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN" "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
    <busconfig><policy context="default">
      <allow own="org.freedesktop.NetworkManager.stand"/><allow send_destination="org.freedesktop.NetworkManager.stand"/>
    </policy></busconfig>
  '';
in
pkgs.testers.runNixOSTest {
  name = "bolts-network";

  nodes.machine = { lib, ... }: {
    virtualisation.memorySize = 1536;
    virtualisation.cores = 2;
    virtualisation.vlans = [ ];
    virtualisation.qemu.options = [
      "-netdev user,id=cable,net=10.0.5.0/24"
      "-device e1000,netdev=cable,id=card,mac=52:54:00:00:00:99"
    ];
    systemd.network.links."10-cable" = {
      matchConfig.PermanentMACAddress = "52:54:00:00:00:99";
      linkConfig.Name = "cable0";
    };

    boot.kernelModules = [ "mac80211_hwsim" "wireguard" "tun" ];
    # wlan0 is a router, wlan1 is ours, and wlan2 is somebody who joins our hotspot.
    boot.extraModprobeConfig = "options mac80211_hwsim radios=3";
    services.hostapd = {
      enable = true;
      radios.wlan0 = {
        band = "2g";
        channel = 6;
        countryCode = "US";
        networks.wlan0 = {
          ssid = "Router";
          authentication = {
            mode = "wpa2-sha256";
            wpaPassword = "router password";
          };
        };
      };
    };

    networking.useDHCP = lib.mkForce false;
    # Off in every VM unless one insists.
    networking.wireless.enable = lib.mkOverride 0 true;
    networking.networkmanager = {
      enable = true;
      logLevel = "INFO";
      unmanaged = [ "interface-name:eth0" "interface-name:wlan0" "interface-name:wlan2" ];
      plugins = lib.mkForce [ ];
    };
    # A copy, because it must belong to root, and the store of a test doesn't.
    environment.etc."NetworkManager/VPN/nm-stand-service.name" = {
      mode = "0644";
      text = "[VPN Connection]\nname=stand\nservice=org.freedesktop.NetworkManager.stand\nprogram=/not/needed/because/it/runs\n";
    };
    services.dbus.packages = [ policy ];
    systemd.services.vpn = {
      wantedBy = [ "multi-user.target" ];
      after = [ "dbus.service" ];
      path = [ pkgs.iproute2 ];
      environment.GI_TYPELIB_PATH = "${lib.getLib pkgs.glib}/lib/girepository-1.0:${pkgs.gobject-introspection}/lib/girepository-1.0";
      serviceConfig.ExecStart = "${python}/bin/python3 -I ${./network/vpn.py}";
    };
    environment.systemPackages = [ serve pkgs.iw pkgs.wpa_supplicant ];
  };

  testScript = ''
    import json
    import shlex
    import time

    def state(says, holds, seconds=20):
        """Waits until this is true for the state that the service printed last."""
        end = time.time() + seconds
        while True:
            line = machine.execute("tail -n 1 /tmp/state")[1]
            now = json.loads(line) if line.strip() else {}
            try:
                if holds(now):
                    print(f"ok    {says}")
                    return now
            except (KeyError, IndexError, StopIteration):
                pass
            if time.time() > end:
                raise Exception(f"{says}: {line}\n{machine.execute('nmcli device; nmcli connection; journalctl -b -u NetworkManager -u vpn --no-pager | tail -n 40')[1]}")
            time.sleep(0.2)

    def do(action):
        print(machine.succeed(f"${bus} network-serve {shlex.quote(json.dumps(action))} 2>&1"))

    active = lambda s, name: next(a for a in s["active"] if a["name"] == name)
    saved = lambda s, name: next(a for a in s["saved"] if a["name"] == name)

    machine.wait_for_unit("NetworkManager.service")
    machine.wait_for_unit("hostapd.service")
    machine.wait_for_unit("vpn.service")
    machine.succeed("${bus} network-serve > /tmp/state 2> /tmp/errors &")

    with subtest("a cable"):
        s = state("has carrier and speed", lambda s: s["wired"] == [{"device": "cable0", "carrier": True, "speed_mbps": 1000}])
        s = state("and an address", lambda s: s["active"][0]["ipv4"] == "10.0.5.15")
        a = s["active"][0]
        assert (a["kind"], a["device"], a["gateway"], a["speed_mbps"]) == ("Ethernet", "cable0", "10.0.5.2", 1000), a
        machine.send_monitor_command("set_link card off")
        state("is pulled", lambda s: s["wired"] == [{"device": "cable0", "carrier": False, "speed_mbps": None}] and s["active"] == [])
        machine.send_monitor_command("set_link card on")
        state("and comes back", lambda s: s["active"][0]["ipv4"] == "10.0.5.15")

    with subtest("Wi-Fi"):
        do("ScanWifi")
        state("is in reach", lambda s: any(w["ssid"] == "Router" and w["secured"] and w["frequency"] == 2437 for w in s["wifi"]))
        do({"ConnectWifi": {"ssid": "Router", "password": "router password"}})
        s = state("is joined", lambda s: s["wifi"][0]["connected"] and active(s, "Router")["frequency"] == 2437)
        assert not active(s, "Router")["hotspot"] and saved(s, "Router")["kind"] == "Wifi"

    with subtest("a hotspot"):
        do({"DisconnectNet": {"id": "Router"}})
        state("the radio is free", lambda s: all(a["name"] != "Router" for a in s["active"]))
        do({"StartHotspot": {"ssid": "Mine"}})
        do({"StartHotspot": {"ssid": "Mine", "password": "short"}})
        assert "Mine" not in machine.succeed("nmcli -g NAME connection"), "a hotspot without a password"
        do({"StartHotspot": {"ssid": "Mine", "password": "correct horse"}})
        state("starts", lambda s: active(s, "Mine")["hotspot"] and saved(s, "Mine"))
        assert "type AP" in machine.succeed("iw dev wlan1 info")

        def joins(password):
            machine.succeed(f"wpa_passphrase Mine {shlex.quote(password)} | sed 's/^}}/scan_freq=2412 2437 2462\\n}}/' > /tmp/join.conf")
            machine.succeed("rm -f /tmp/join.log; wpa_supplicant -B -f /tmp/join.log -P /tmp/join.pid -i wlan2 -c /tmp/join.conf")
            says = machine.wait_until_succeeds("grep -m 1 -oE 'CTRL-EVENT-CONNECTED|pre-shared key may be incorrect' /tmp/join.log", timeout=30)
            machine.succeed("kill $(cat /tmp/join.pid)")
            machine.wait_until_fails("pgrep wpa_supplicant -a | grep join.conf")
            return "CONNECTED" in says

        assert joins("correct horse"), "nobody can join"
        assert not joins("wrong horse"), "joined with a wrong password"
        do({"DisconnectNet": {"id": "Mine"}})
        state("stops", lambda s: all(not a["hotspot"] for a in s["active"]))
        do({"StartHotspot": {"ssid": "Mine"}})
        state("starts again without its password", lambda s: active(s, "Mine")["hotspot"])
        assert joins("correct horse"), "it has another password"
        do({"StartHotspot": {"ssid": "Mine", "band": "Ghz5"}})
        assert "a" == machine.succeed("nmcli -g 802-11-wireless.band connection show Mine").strip()
        do({"StartHotspot": {"ssid": "Mine", "password": "battery staple", "band": "Ghz2"}})
        state("takes a new password", lambda s: active(s, "Mine")["hotspot"])
        assert joins("battery staple"), "the new password doesn't work"
        assert not joins("correct horse"), "the old password still works"
        assert machine.succeed("nmcli -g NAME connection").split().count("Mine") == 1
        do("StopHotspot")
        state("and stops", lambda s: all(not a["hotspot"] for a in s["active"]))

        machine.succeed("nmcli connection add type wifi ifname wlan1 con-name Open autoconnect no ssid Open mode ap ipv4.method shared")
        uuid = saved(state("an open one is saved", lambda s: saved(s, "Open")), "Open")["uuid"]
        do({"ConnectSaved": {"uuid": uuid}})
        do({"StartHotspot": {"ssid": "Open"}})
        assert "Open" not in machine.succeed("nmcli -g NAME connection show --active"), "an open hotspot"

    with subtest("saved connections"):
        machine.succeed("nmcli connection add type wireguard ifname wg0 con-name Tunnel autoconnect no ipv4.method manual ipv4.addresses 10.7.0.2/24 wireguard.private-key $(${pkgs.wireguard-tools}/bin/wg genkey)")
        uuid = saved(state("a WireGuard tunnel", lambda s: saved(s, "Tunnel")["kind"] == "Vpn"), "Tunnel")["uuid"]
        do({"ConnectSaved": {"uuid": uuid}})
        state("starts", lambda s: active(s, "Tunnel")["ipv4"] == "10.7.0.2" and active(s, "Tunnel")["device"] == "wg0" and active(s, "Tunnel")["kind"] == "Vpn")
        machine.succeed("nmcli connection add type vpn con-name Work vpn-type stand autoconnect no")
        uuid = saved(state("a VPN of a plugin", lambda s: saved(s, "Work")["kind"] == "Vpn"), "Work")["uuid"]
        do({"ConnectSaved": {"uuid": uuid}})
        state("starts with its banner", lambda s: active(s, "Work")["vpn_banner"] == "Welcome to work.\nBe nice." and active(s, "Work")["ipv4"] == "10.99.0.7")
        do({"DisconnectNet": {"id": "Work"}})
        state("stops", lambda s: all(a["name"] != "Work" for a in s["active"]))
        machine.succeed("nmcli connection modify Work connection.id Office")
        state("has another name", lambda s: saved(s, "Office")["uuid"] == uuid)
        do({"ForgetSaved": {"uuid": uuid}})
        state("and is forgotten", lambda s: all(a["uuid"] != uuid for a in s["saved"]))
        assert "Office" not in machine.succeed("nmcli -g NAME connection")

    with subtest("very many, and a restart"):
        machine.succeed(
            "cd /etc/NetworkManager/system-connections; for i in $(seq 1000); do "
            "printf '[connection]\\nid=Net %s\\nuuid=00000000-0000-4000-8000-%012d\\ntype=wifi\\nautoconnect=false\\n[wifi]\\nssid=Net %s\\n' $i $i $i > $i.nmconnection; done; "
            "chmod 600 *.nmconnection; nmcli connection reload"
        )
        state("a thousand more are 256 in the list", lambda s: len(s["saved"]) == 256, 40)
        machine.succeed("systemctl stop NetworkManager")
        state("without NetworkManager there is nothing", lambda s: s["saved"] == [] and s["wired"] == [] and s["active"] == [])
        machine.succeed("systemctl start NetworkManager")
        state("it comes back", lambda s: len(s["saved"]) == 256 and any(a["ipv4"] == "10.0.5.15" for a in s["active"]), 40)

    with subtest("quiet and discreet"):
        time.sleep(2)
        ticks = lambda: int(machine.succeed("awk '{print $14+$15}' /proc/$(pgrep -o -x network-serve)/stat"))
        before, lines = ticks(), machine.succeed("wc -l < /tmp/state")
        time.sleep(8)
        print(f"ticks in 8 s: {ticks() - before}, lines: {lines.strip()} then {machine.succeed('wc -l < /tmp/state').strip()}")
        for secret in ("router password", "correct horse", "battery staple"):
            assert secret not in machine.succeed("cat /tmp/state /tmp/errors"), "a password"
  '';
}
