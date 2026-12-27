"""Stands in for programs that can't run in a test, and for ones that mean harm. It prints what it is told.

    stand upower                  a battery on the system bus. `percent NUMBER` on standard input changes it
    stand player ID TITLE COVER   a media player with a file as its cover. `title TEXT` changes the title, which is
                                  another track. It seeks, shuffles, loops, and has a volume and a length of 100 s
    stand notifications           a notification server
    stand item TITLE ICON [FOLDER]  a tray item with one entry in its menu, and a folder for its icons
    stand hanging                 a tray item that never answers when its menu opens
    stand busy                    a tray item whose icon changes as fast as it can
    stand flood COUNT PICTURE...  notifications, as fast as the bus takes them, each with one of the pictures in turn
    stand big BYTES               one notification with a body of that size
    stand many COUNT              one notification with a hint of so many tiny structs. In the shell's memory each would
                                  be 100 times as large as in the message
    stand ping SECONDS            asks the notification server something all the time, and prints how long the
                                  answers took, in ms: the longest, the longest without the slowest 1 % and the mean
"""

import sys
import time

from gi.repository import Gio, GLib

kind, *args = sys.argv[1:]
bus = Gio.bus_get_sync(Gio.BusType.SYSTEM if kind == "upower" else Gio.BusType.SESSION)
loop = GLib.MainLoop()
S, I, B, D = (lambda v, t=t: GLib.Variant(t, v) for t in "sibd")


def say(*words):
    print(*words, flush=True)


def export(path, name, methods, properties, call=lambda name, values: None, writable=()):
    """Offers an object. `methods` are `NAME(TYPES)TYPES`, and `properties` can change later."""
    xml = f'<node><interface name="{name}">'
    for m in methods:
        method, rest = m.split("(", 1)
        takes, returns = rest.split(")", 1)
        each = lambda types, way: "".join(f'<arg type="{t}" direction="{way}"/>' for t in types.split(",") if t)
        xml += f'<method name="{method}">{each(takes, "in")}{each(returns, "out")}</method>'
    # One that is a function has another value each time.
    value = lambda name: properties[name]() if callable(properties[name]) else properties[name]
    access = lambda name: "readwrite" if name in writable else "read"
    xml += "".join(f'<property name="{k}" type="{value(k).get_type_string()}" access="{access(k)}"/>' for k in properties)
    node = Gio.DBusNodeInfo.new_for_xml(xml + "</interface></node>")

    def called(_bus, _sender, _path, _interface, method, values, invocation):
        say(method, *values.unpack())
        answer = call(method, values.unpack())
        if answer != "never":
            invocation.return_value(answer)

    def asked(_bus, _sender, _path, _interface, property):
        if callable(properties[property]):
            say("Get", property)
        return value(property)

    def written(_bus, _sender, _path, interface, property, new):
        say("Set", property, new.unpack())
        changed(path, interface, properties, **{property: new})
        return True

    bus.register_object(path, node.interfaces[0], called, asked, written)


def changed(path, interface, properties, **new):
    properties.update(new)
    body = GLib.Variant("(sa{sv}as)", (interface, new, []))
    bus.emit_signal(None, path, "org.freedesktop.DBus.Properties", "PropertiesChanged", body)


def own(name):
    done = lambda *_: say("owns", name)
    Gio.bus_own_name_on_connection(bus, name, Gio.BusNameOwnerFlags.NONE, done, None)


def commands(act):
    def read(_fd, _why):
        line = sys.stdin.readline()
        if line:
            act(*line.rstrip("\n").split(" ", 1))
        return bool(line)

    GLib.io_add_watch(sys.stdin, GLib.IO_IN | GLib.IO_HUP, read)


def upower():
    path, name = "/org/freedesktop/UPower/devices/DisplayDevice", "org.freedesktop.UPower.Device"
    uint = lambda n: GLib.Variant("u", n)
    device = {"IsPresent": B(True), "Percentage": D(73.0), "State": uint(2), "TimeToEmpty": GLib.Variant("x", 5400)}
    export(path, name, [], device)
    commands(lambda _, n: changed(path, name, device, Percentage=D(float(n))))
    own("org.freedesktop.UPower")


def player(id, title, cover):
    path, name = "/org/mpris/MediaPlayer2", "org.mpris.MediaPlayer2.Player"
    int64 = lambda n: GLib.Variant("x", int(n))
    track = 1
    about = lambda t: GLib.Variant("a{sv}", {
        "mpris:trackid": GLib.Variant("o", f"/track/{track}"), "mpris:length": int64(100e6),
        "xesam:title": S(t), "xesam:artist": GLib.Variant("as", ["The Artists"]), "mpris:artUrl": S(f"file://{cover}"),
    })
    playing = {"PlaybackStatus": S("Playing"), "Metadata": about(title)}
    playing |= {k: B(True) for k in ("CanControl", "CanPlay", "CanPause", "CanGoNext", "CanGoPrevious", "CanSeek")}
    playing |= {"Volume": D(1.0), "Shuffle": B(False), "LoopStatus": S("None"), "Rate": D(1.0)}
    # In microseconds, and when it was there.
    base, since = 0.0, time.monotonic()
    is_playing = lambda: playing["PlaybackStatus"].unpack() == "Playing"
    position = lambda: min(base + (time.monotonic() - since) * 1e6 * is_playing(), 100e6)
    playing["Position"] = lambda: int64(position())

    def go(to):
        nonlocal base, since
        base, since = max(to, 0.0), time.monotonic()

    def call(method, values):
        if method == "PlayPause":
            go(position())
            changed(path, name, playing, PlaybackStatus=S("Paused" if is_playing() else "Playing"))
        if method in ("Seek", "SetPosition"):
            go(position() + values[0] if method == "Seek" else values[1])
            bus.emit_signal(None, path, name, "Seeked", GLib.Variant("(x)", (int(base),)))

    def retitle(_, text):
        nonlocal track
        track += 1
        go(0)
        changed(path, name, playing, Metadata=about(text))

    export(path, "org.mpris.MediaPlayer2", ["Raise()", "Quit()"], {"Identity": S(id), "CanRaise": B(True), "CanQuit": B(True)})
    export(path, name, ["PlayPause()", "Play()", "Next()", "Previous()", "Seek(x)", "SetPosition(o,x)"], playing, call, ("Volume", "Shuffle", "LoopStatus"))
    commands(retitle)
    own(f"org.mpris.MediaPlayer2.{id}")


def notifications():
    answers = {
        "Notify": GLib.Variant("(u)", (1,)),
        "GetServerInformation": GLib.Variant("(ssss)", ("stand", "", "", "1.2")),
        "GetCapabilities": GLib.Variant("(as)", ([],)),
    }
    methods = ["Notify(s,u,s,s,s,as,a{sv},i)u", "GetServerInformation()s,s,s,s", "GetCapabilities()as"]
    export("/org/freedesktop/Notifications", "org.freedesktop.Notifications", methods, {}, lambda method, _: answers[method])
    own("org.freedesktop.Notifications")


def item(title, more, menu):
    path, name = "/StatusNotifierItem", "org.kde.StatusNotifierItem"
    properties = {"Id": S(title), "Title": S(title), "Status": S("Active"), "Menu": GLib.Variant("o", "/Menu")} | more
    export(path, name, ["Activate(i,i)"], properties)
    export("/Menu", "com.canonical.dbusmenu", ["GetLayout(i,i,as)u,(ia{sv}av)", "AboutToShow(i)b", "Event(i,s,v,u)"], {"Version": GLib.Variant("u", 3)}, menu)
    register = lambda: bus.call("org.kde.StatusNotifierWatcher", "/StatusNotifierWatcher", "org.kde.StatusNotifierWatcher",
                                "RegisterStatusNotifierItem", GLib.Variant("(s)", (path,)), None, 0, 1000, None, None)
    Gio.bus_watch_name_on_connection(bus, "org.kde.StatusNotifierWatcher", 0, lambda *_: register(), None)
    return lambda signal, **new: (properties.update(new), bus.emit_signal(None, path, name, signal, None))


def plain(title, icon, folder=""):
    entry = GLib.Variant("(ia{sv}av)", (1, {"label": S("Entry")}, []))
    layout = GLib.Variant("(u(ia{sv}av))", (1, (0, {}, [entry])))
    answers = {"GetLayout": layout, "AboutToShow": GLib.Variant("(b)", (False,))}
    item(title, {"IconName": S(icon), "IconThemePath": S(folder)}, lambda method, _: answers.get(method))


def hanging():
    item("Hanging", {"IconName": S("dialog-error")}, lambda *_: "never")


def busy():
    pixels = lambda n: GLib.Variant("a(iiay)", [(22, 22, bytes([255, n % 256, 90, 200]) * 484)])
    tell = item("Busy", {"IconPixmap": pixels(0)}, lambda *_: "never")
    count = [0]

    def change():
        count[0] += 1
        tell("NewIcon", IconPixmap=pixels(count[0]))
        return True

    GLib.idle_add(change)


def notify(title, body, picture="", timeout=-1):
    hints = {"image-path": S(picture)} if picture else {}
    values = GLib.Variant("(susssasa{sv}i)", ("stand", 0, "", title, body, ["default", "", "yes", "Yes"], hints, timeout))
    server = "org.freedesktop.Notifications"
    return bus.call_sync(server, "/org/freedesktop/Notifications", server, "Notify", values, None, 0, 60000, None)


def flood(count, *pictures):
    for n in range(int(count)):
        notify(f"Number {n}", "Words " * 50, pictures[n % len(pictures)] if pictures else "")
    say("sent all")
    sys.exit()


def big(size):
    notify("Big", "a" * int(size))
    say("sent")
    sys.exit()


def many(count):
    structs = GLib.Variant.new_from_bytes(GLib.VariantType("a(y)"), GLib.Bytes.new(bytes(int(count))), True)
    # The shell drops it, so there is no answer to wait for.
    values = GLib.Variant("(susssasa{sv}i)", ("stand", 0, "", "Many", "", [], {"structs": structs}, -1))
    server = "org.freedesktop.Notifications"
    bus.call(server, "/org/freedesktop/Notifications", server, "Notify", values, None, 0, -1, None)
    bus.flush_sync()
    say("sent")


def ping(seconds):
    server, times, end = "org.freedesktop.Notifications", [], time.monotonic() + float(seconds)
    while time.monotonic() < end:
        start = time.monotonic()
        bus.call_sync(server, "/org/freedesktop/Notifications", server, "GetServerInformation", None, None, 0, 60000, None)
        times.append((time.monotonic() - start) * 1000)
        time.sleep(0.005)
    times.sort()
    say(f"{times[-1]:.0f} {times[-1 - len(times) // 100]:.0f} {sum(times) / len(times):.1f}")
    sys.exit()


{"item": plain}.get(kind, globals().get(kind))(*args)
loop.run()
