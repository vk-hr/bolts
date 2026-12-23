"""Keeps a virtual pointer plugged in until it is killed. `wlrctl` unplugs its own after every click, and sway then
tells clients that there is no pointer, before they could ask for its events."""
import os, socket, struct, time

wayland = socket.socket(socket.AF_UNIX)
wayland.connect(os.path.join(os.environ["XDG_RUNTIME_DIR"], os.environ["WAYLAND_DISPLAY"]))


def send(object, opcode, body):
    wayland.sendall(struct.pack("=III", object, (len(body) + 8) << 16 | opcode, *struct.unpack("=I", body[:4])) + body[4:])


NAME = b"zwlr_virtual_pointer_manager_v1\0"
send(1, 1, struct.pack("=I", 2))  # wl_display.get_registry
seen = b""
while NAME not in seen:
    seen += wayland.recv(65536)
# The global's number is before the length of its name.
number = struct.unpack("=I", seen[seen.index(NAME) - 8 : seen.index(NAME) - 4])[0]
send(2, 0, struct.pack("=II", number, len(NAME)) + NAME + struct.pack("=II", 1, 3))  # wl_registry.bind
send(3, 0, struct.pack("=II", 0, 4))  # create_virtual_pointer
time.sleep(1000)
