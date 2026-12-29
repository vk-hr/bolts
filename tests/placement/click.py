"""Click a logical point in the private 1280x800 Niri output."""
import os, socket, struct, sys, time

assert os.environ["WAYLAND_DISPLAY"] == "wayland-1"
client = socket.socket(socket.AF_UNIX)
client.connect(os.path.join(os.environ["XDG_RUNTIME_DIR"], "wayland-1"))


def send(obj, opcode, *words, tail=b""):
    body = struct.pack(f"={len(words)}I", *words) + tail
    client.sendall(struct.pack("=II", obj, (len(body) + 8) << 16 | opcode) + body)


name = b"zwlr_virtual_pointer_manager_v1\0"
send(1, 1, 2)
seen = b""
while name not in seen:
    seen += client.recv(65536)
number = struct.unpack_from("=I", seen, seen.index(name) - 8)[0]
send(2, 0, number, len(name), tail=name + b"\0" * (-len(name) % 4) + struct.pack("=II", 1, 3))
send(3, 0, 0, 4)
now = time.monotonic_ns() // 1000000 & 0xffffffff
send(4, 1, now, int(sys.argv[1]), int(sys.argv[2]), 1280, 800)
send(4, 4)
if "--up" in sys.argv or "--down" in sys.argv:
    time.sleep(.06)
    send(4, 3, now + 60, 0, (-2560 if "--up" in sys.argv else 2560) & 0xffffffff)
    send(4, 4)
    time.sleep(.08)
    sys.exit()
for state in (() if "--move" in sys.argv else (1, 0)):
    time.sleep(.06)
    send(4, 2, (now + 60 * (2 - state)) & 0xffffffff, 272, state)
    send(4, 4)
time.sleep(.08)
