"""Clients for the config in try_talk.sh: door.py SOCKET, or door.py SOCKET stay to connect until the shell hangs up."""
import socket, sys


def connect():
    s = socket.socket(socket.AF_UNIX)
    s.settimeout(5)
    s.connect(sys.argv[1])
    lines = s.makefile("rw", encoding="utf-8")
    assert lines.readline().startswith("hello ")
    return s, lines


if sys.argv[2:] == ["stay"]:
    s, lines = connect()
    s.settimeout(60)
    lines.read()
    sys.exit()
one, one_lines = connect()
two, two_lines = connect()
slow, _ = connect()
# Much more than it takes, and it never reads.
slow.sendall(b"flood\n" * 4)
for i in range(50):
    for lines, name in (one_lines, "one"), (two_lines, "two"):
        lines.write(f"{name} {i}\n")
        lines.flush()
    for lines, name in (one_lines, "one"), (two_lines, "two"):
        assert lines.readline() == f"you said {name} {i}\n"
received = 0
try:
    while part := slow.recv(65536):
        received += len(part)
except ConnectionResetError:
    pass
assert received < 4 * 900_000, received
