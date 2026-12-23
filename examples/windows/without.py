"""Stands between a program and the compositor, and hides one global from the program.

    without.py INTERFACE SOCKET

Listens on SOCKET in $XDG_RUNTIME_DIR until it is stopped, and connects to $WAYLAND_DISPLAY.
"""
import contextlib, os, select, socket, sys, threading

hidden = sys.argv[1].encode() + b"\0"
folder = os.environ["XDG_RUNTIME_DIR"]


def forward(client):
    server = socket.socket(socket.AF_UNIX)
    server.connect(f"{folder}/{os.environ['WAYLAND_DISPLAY']}")
    with client, server, contextlib.suppress(ConnectionError):
        while True:
            for source in select.select([client, server], [], [])[0]:
                data, fds, _, _ = socket.recv_fds(source, 65536, 64)
                if not data:
                    return
                if source is server:
                    # Another name of the same length, so that nothing else moves.
                    data = data.replace(hidden, b"x" * (len(hidden) - 1) + b"\0")
                target = client if source is server else server
                sent = socket.send_fds(target, [data], fds)
                target.sendall(data[sent:])
                for fd in fds:
                    os.close(fd)


listener = socket.socket(socket.AF_UNIX)
listener.bind(f"{folder}/{sys.argv[2]}")
listener.listen()
while True:
    # Vulkan drivers open connections of their own.
    threading.Thread(target=forward, args=[listener.accept()[0]], daemon=True).start()
