"""Stands in for greetd: greetd.py SOCKET LOG. Everyone's password is `right one`.

It writes each request to LOG, except answers to prompts: there it only says whether they were right.
Like the real one, it joins a session's command with spaces and gives it to a shell once the greeter left.
"""
import json, os, socket, struct, subprocess, sys

path, log_path = sys.argv[1:]
log = open(log_path, "a", buffering=1)
server = socket.socket(socket.AF_UNIX)
server.bind(path)
server.listen(1)


def receive(client):
    head = client.recv(4, socket.MSG_WAITALL)
    if len(head) < 4:
        return None
    return json.loads(client.recv(struct.unpack("=I", head)[0], socket.MSG_WAITALL))


def send(client, **message):
    body = json.dumps(message).encode()
    client.sendall(struct.pack("=I", len(body)) + body)


while True:
    client, _ = server.accept()
    print("connected", file=log)
    user = command = None
    allowed = False
    while (request := receive(client)) is not None:
        kind = request["type"]
        if kind == "create_session":
            if user is not None:
                send(client, type="error", error_type="error", description="a session is already being configured")
                continue
            user, allowed = request["username"], False
            print("user", user, file=log)
            send(client, type="auth_message", auth_message_type="secret", auth_message="Password: ")
        elif kind == "post_auth_message_response":
            allowed = request.get("response") == "right one"
            print("password", "right" if allowed else "wrong", file=log)
            if allowed:
                send(client, type="success")
            else:
                send(client, type="error", error_type="auth_error", description="pam_authenticate: AUTH_ERR")
        elif kind == "cancel_session":
            print("cancel", file=log)
            user = None
            send(client, type="success")
        elif kind == "start_session" and allowed:
            command = request["cmd"]
            print("start", json.dumps(command), " ".join(request["env"]), file=log)
            send(client, type="success")
        else:
            send(client, type="error", error_type="error", description="not now")
    print("left", file=log)
    client.close()
    if command:
        subprocess.run(["/bin/sh", "-c", "exec " + " ".join(command)], env={**os.environ, "USER": user})
