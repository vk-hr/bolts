"""Keeps a virtual keyboard with an English and a German layout plugged in, until its standard input ends. Each line of
that is a list of keys, as numbers from linux/input-event-codes.h, to hold down together for a moment: `125 32` is Super
and D."""
import os, socket, struct, sys, tempfile, time

KEYMAP = b"""xkb_keymap {
  xkb_keycodes { include "evdev+aliases(qwerty)" };
  xkb_types { include "complete" };
  xkb_compat { include "complete" };
  xkb_symbols { include "pc+us+de:2+inet(evdev)" };
};\0"""
# The bits of these keys in a mask of modifiers: Shift, Control, Super.
MODIFIERS = {42: 1, 29: 4, 125: 64}

wayland = socket.socket(socket.AF_UNIX)
wayland.connect(os.path.join(os.environ["XDG_RUNTIME_DIR"], os.environ["WAYLAND_DISPLAY"]))


def send(object, opcode, *words, tail=b"", fds=()):
    body = struct.pack("=%dI" % len(words), *words) + tail
    socket.send_fds(wayland, [struct.pack("=II", object, (len(body) + 8) << 16 | opcode) + body], fds)


def bind(name, version, id):
    # The global's number is before the length of its name.
    number = struct.unpack("=I", seen[seen.index(name) - 8 : seen.index(name) - 4])[0]
    padded = name + b"\0" * (-len(name) % 4)
    send(2, 0, number, len(name), tail=padded + struct.pack("=II", version, id))  # wl_registry.bind


SEAT, MANAGER = b"wl_seat\0", b"zwp_virtual_keyboard_manager_v1\0"
send(1, 1, 2)  # wl_display.get_registry
seen = b""
while SEAT not in seen or MANAGER not in seen:
    seen += wayland.recv(65536)
bind(SEAT, 1, 3)
bind(MANAGER, 1, 4)
send(4, 0, 3, 5)  # create_virtual_keyboard
with tempfile.TemporaryFile() as file:
    file.write(KEYMAP)
    file.flush()
    send(5, 0, 1, len(KEYMAP), fds=[file.fileno()])  # keymap
for line in sys.stdin:
    keys = [int(k) for k in line.split()]
    mask = sum(MODIFIERS.get(k, 0) for k in keys)
    now = time.monotonic_ns() // 1_000_000 & 0xFFFFFFFF
    for key in keys:
        send(5, 1, now, key, 1)
        if key in MODIFIERS:
            send(5, 2, mask, 0, 0, 0)
    time.sleep(0.1)
    for key in reversed(keys):
        send(5, 1, now + 100, key, 0)
    send(5, 2, 0, 0, 0, 0)
