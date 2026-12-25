# greetd

Pure Sans-I/O (`caps: []`) implementation of the `greetd` IPC binary protocol (`u32` LE length `<= 64 KiB` + UTF-8 JSON): request/response codecs and streaming reader.

It does no I/O. Open `$GREETD_SOCK`, write `greetd.encode_request(...)` frames, and feed received bytes into `greetd.Reader`.

```blood
let req = greetd.encode_request(.CreateSession { username: "alice" })
// Write `req` to $GREETD_SOCK, then feed response bytes:
reader.feed(bytes)
while reader.next() is .Some(packet) {
    match packet {
        .Response { response } => // handle Success / AuthMessage / Error
        .Invalid { reason } => // framing or JSON error
    }
}
```

## Protocol coverage

- **Framing:** `u32` LE payload length (bounded `<= 64 KiB`) + UTF-8 JSON payload.
- **Requests:** `CreateSession { username }`, `PostAuthMessageResponse { response }`, `StartSession { cmd, env }`, `CancelSession`.
- **Responses:** `Success`, `Error { error_type, description }`, `AuthMessage { auth_message_type, auth_message }`.

## Tests

```sh
blood test pkg/greetd
```
