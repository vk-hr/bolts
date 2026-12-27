"""A plugin for NetworkManager that is no real VPN: it only makes an interface, and has a banner.

See org.freedesktop.NetworkManager.VPN.Plugin in NetworkManager's documentation.
"""
import socket, struct, subprocess
from gi.repository import Gio, GLib

NAME, PATH = "org.freedesktop.NetworkManager.stand", "/org/freedesktop/NetworkManager/VPN/Plugin"
INTERFACE = "org.freedesktop.NetworkManager.VPN.Plugin"
bus = Gio.bus_get_sync(Gio.BusType.SYSTEM)
state = [3]  # Stopped. 2 is starting, and 4 is started.
number = lambda ip: GLib.Variant("u", struct.unpack("=I", socket.inet_aton(ip))[0])
text = lambda s: GLib.Variant("s", s)


def emit(signal, body):
    bus.emit_signal(None, PATH, INTERFACE, signal, body)


def become(new):
    state[0] = new
    emit("StateChanged", GLib.Variant("(u)", (new,)))


def connect():
    subprocess.run("ip link del vpn0; ip tuntap add vpn0 mode tun && ip link set vpn0 up", shell=True)
    emit("Config", GLib.Variant("(a{sv})", ({
        "tundev": text("vpn0"), "gateway": number("10.0.2.2"), "has-ip4": GLib.Variant("b", True),
        "banner": text("Welcome to work.\nBe nice.")},)))
    emit("Ip4Config", GLib.Variant("(a{sv})", ({"address": number("10.99.0.7"), "prefix": GLib.Variant("u", 24)},)))
    become(4)


def called(_bus, _sender, _path, _interface, method, _values, invocation):
    invocation.return_value(GLib.Variant("(s)", ("",)) if method == "NeedSecrets" else None)
    if method in ("Connect", "ConnectInteractive"):
        become(2)
        GLib.idle_add(connect)
    if method == "Disconnect":
        subprocess.run(["ip", "link", "del", "vpn0"])
        become(3)


settings = '<arg type="a{sa{sv}}" direction="in"/>'
dict_ = '<arg type="a{sv}" direction="in"/>'
node = Gio.DBusNodeInfo.new_for_xml(f"""<node><interface name="{INTERFACE}">
<method name="Connect">{settings}</method><method name="ConnectInteractive">{settings}{dict_}</method>
<method name="NeedSecrets">{settings}<arg type="s" direction="out"/></method><method name="NewSecrets">{settings}</method>
<method name="Disconnect"/><method name="SetConfig">{dict_}</method><method name="SetIp4Config">{dict_}</method>
<method name="SetIp6Config">{dict_}</method><method name="SetFailure"><arg type="s" direction="in"/></method>
<property name="State" type="u" access="read"/></interface></node>""")
bus.register_object(PATH, node.interfaces[0], called, lambda *_: GLib.Variant("u", state[0]), None)
Gio.bus_own_name_on_connection(bus, NAME, Gio.BusNameOwnerFlags.NONE, None, None)
GLib.MainLoop().run()
