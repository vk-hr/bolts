# Bolts Greeter (`bolts.greeter`)

Standalone Wayland login greeter backed by [`greetd`](https://sr.ht/~kennylevinsen/greetd/) and the pure Sans-I/O [`pkg/greetd`](../pkg/greetd/README.md) protocol library.

## Security & Isolation

`pkg/bolts/greeter` follows the same isolation principles as `pkg/bolts/lock`:

- **Zero shell/host dependencies**: never imports `bolts`, `bolts.host`, `bolts.supervisor`, `bolts.services`, `bolts.library`, `bolts.glue`, `bolts.control`, `bolts.windows`, `bolts.lock`, `pam`, `dbus`, `pipewire`, `niri`, `sway`, or `hyprland`.
- **Fail-closed pre-check**: validates and connects to `$GREETD_SOCK` (requiring an absolute path `< 108` bytes with no NUL or control characters) *before* opening a Wayland connection. If the socket is missing, invalid, or unreachable, the greeter exits non-zero immediately.
- **Secret memory hygiene**: PAM responses are stored in a bounded 4096-byte `SecretBuf` (rejecting NUL and ASCII control bytes). Both `SecretBuf` and the encoded `PostAuthMessageResponse` wire buffer are wiped with `explicit_bzero` immediately after `send()`, on UTF-8 backspace, on `Escape` / `Ctrl+U`, on errors, and on teardown. Secret bytes are never written into rendered text buffers or logs. Each key also passes through libxkbcommon and short strings that are not wiped, so the process is not dumpable (`PR_SET_DUMPABLE`): it leaves no core dump, and other programs of its user cannot read its memory.
- **Bounded file reads**: session `.desktop` files are read via `read_regular_bounded` (`<= 262_144` bytes) and optional background images via `bolts.pictures` (`<= bolts.pictures.MAX_BYTES`).

## Dual Wayland Shell Support

`bolts.greeter` automatically adapts to the Wayland compositor launched by `greetd`:

1. **`zwlr_layer_shell_v1` (preferred)**: when advertised (e.g., `niri`, `sway`, `river`), creates a fullscreen `Overlay` layer surface per `wl_output` with exclusive keyboard focus (`exclusive_zone = -1`), and tracks output hotplug (`wl_registry.global` / `global_remove`).
2. **`xdg_wm_base` fallback**: when `zwlr_layer_shell_v1` is not advertised (e.g., `cage -s -- bolts greeter`), creates a fullscreen `xdg_toplevel` window and answers `xdg_wm_base.ping` events.

## Session Discovery

Wayland sessions are discovered from:

1. `greeter.sessions_dir` from the settings (then nowhere else), or
2. In priority order (first `.desktop` filename wins, shadowing lower-priority entries even when `Hidden=true` or `NoDisplay=true`):
   - `/run/current-system/sw/share/wayland-sessions`
   - `/usr/local/share/wayland-sessions`
   - `/usr/share/wayland-sessions`
   - `$XDG_DATA_DIRS/wayland-sessions` (absolute entries, deduplicated)

Each `.desktop` entry is parsed with `xdg.apps.parse`, `Exec=` is expanded via `xdg.apps.expand_exec`, and `StartSession.env` is populated with:

- `XDG_SESSION_TYPE=wayland`
- `XDG_SESSION_DESKTOP` (first entry in `DesktopNames=`, or the `.desktop` file stem if omitted)
- `XDG_CURRENT_DESKTOP` (colon-joined `DesktopNames=`, when present)

An entry whose `TryExec=` is an absolute path that doesn't exist is left out. greetd gives the command to a shell, so the greeter quotes each part of it.

## Controls

| Input | Action |
|---|---|
| `Tab` / `Shift+Tab` | Switch focus between input field and session picker |
| `Left` / `Right` (or `<` / `>` click) | Cycle available Wayland sessions |
| `Enter` (or **Sign in** click) | Submit username or PAM prompt response |
| `Ctrl+U` | Clear and wipe current input buffer |
| `Escape` | Clear input, or wipe secret and cancel active `greetd` session (`CancelSession`) |

After a wrong password it asks for the password of the same user again. `Escape` goes back to the name.

## Settings

`bolts greeter` reads `/etc/bolts/settings.toml`, or `settings.toml` in the folder after `--config`. The user that greetd runs it as has to be able to read it. Problems go to standard error and never keep the greeter from starting.

```toml
[theme]                          # as for the shell
scheme = "colors.toml"

[greeter]
background = "login.png"         # with a path that starts at this folder
default_user = "ada"             # asks for this user's password at once
default_session = "niri"         # the name of a session, or of its file
sessions_dir = "/etc/sessions"   # the only folder to look for sessions in
```

## `greetd` Deployment

See [`docs/systemd/greetd-config.toml`](systemd/greetd-config.toml) for a ready-to-use `/etc/greetd/config.toml` template using `cage -s -- bolts greeter`.

On NixOS:

```nix
services.greetd = {
  enable = true;
  settings = {
    default_session = {
      command = "${pkgs.cage}/bin/cage -s -- ${pkgs.bolts}/bin/bolts greeter";
      user = "greeter";
    };
  };
};
```
