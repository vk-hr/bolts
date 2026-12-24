# `pam`

Standalone, non-blocking Blood wrapper around `libpam` for authenticating users on a dedicated `pthread` worker thread.

## Usage

```blood
provide { pam.Native } {
    if !pam.service_exists("bolts-lock") {
        // Refuse to lock when PAM service is missing.
    }

    let auth = pam.Authenticator.new()
    defer auth.close()

    if let .Some(user) = pam.current_user() {
        let pw = std.bytes.of_str("secret")
        let started = auth.start("bolts-lock", user, pw)
        pam.wipe_bytes(mut pw)

        if started {
            // Include auth.poll_fd() in the Wayland event loop's poll().
            // When readable, call auth.poll_result():
            if let .Some(res) = auth.poll_result() {
                match res {
                    .Ok => { /* unlock */ }
                    .Denied => { /* wrong password */ }
                    .Error { code } => { /* PAM error */ }
                }
            }
        }
    }
}
```

## Security Properties

- **Non-blocking:** PAM runs on a dedicated `pthread` and signals completion through a `pipe2(O_CLOEXEC | O_NONBLOCK)` fd (`Authenticator.poll_fd()`).
- **Single-flight:** At most one authentication attempt may run per `Authenticator` instance.
- **Memory hygiene:** Password buffers are copied into owned C memory and wiped with `explicit_bzero` immediately after `pam_authenticate`, on every error path, and on teardown. Callers can also wipe their own buffers with `pam.wipe_bytes`.
- **Strict input validation:** `service_exists` / `service_exists_in` and `Authenticator.start` reject empty names, names > 64 bytes, `/`, `..`, NUL, control characters, and non-ASCII bytes. No environment-variable overrides exist.
- **Trusted identity:** `current_user()` queries `getpwuid_r(getuid(), ...)` and never reads `$USER`.
