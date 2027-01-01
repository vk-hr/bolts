# Security (Milestone 4)

Production-grade lock screen, Polkit authorization agent, and idle/sleep/lid handling.

## `pkg/pam`

Standalone library wrapping `libpam` ([decision 8](../decisions/0008-pam.md)). Never depends on `bolts`.

- `service_exists(service: str) -> bool` checks `/etc/pam.d/<service>`, `/run/current-system/sw/etc/pam.d/<service>`, and `/usr/lib/pam.d/<service>` (rejecting empty names, `/`, or `..`).
- `authenticate(service, user, password)` runs `pam_start` -> `pam_authenticate` -> `pam_acct_mgmt` -> `pam_end` on a dedicated `pthread` worker thread, returning a pollable notification pipe fd so callers never block the Wayland event loop.
- Password bytes are wiped with `explicit_bzero` immediately after the PAM conversation completes, on every error path, and on teardown.
- Only one authentication attempt may run per `Authenticator` instance at a time.

## Lock screen (`pkg/bolts/lock`, `bolts lock`)

Separate process. **Never depends on `bolts.host`, `bolts.library`, `bolts.services`, or the user's bar.** The one code of the user that it may run is `lock/lock.blood`, see [below](#custom-lock-screen).

- Reads only `settings.toml` (`[theme]` and `[lock]`), the color scheme that `[theme]` names, the files that `[lock]` names, and `lock/lock.blood`.
- Prints what is wrong with the settings, and uses the defaults for it. If it can't tell what they say about media, it shows none.
- With `--ready-fd` it says there what became of it: byte 1 once the screen is locked and drawn, byte 2 if the compositor refuses because of another lock screen, which may still be starting, or else a text that says why it isn't locked. Nobody has to listen.
- Refuses to lock (exits non-zero without calling `ext_session_lock_manager_v1.lock`) if `pam.service_exists(pam_service)` is false.
- Binds `ext_session_lock_manager_v1`, `wl_compositor`, `wl_output`, `wl_seat` (`wl_keyboard`, `wl_pointer`), `wp_cursor_shape_manager_v1`, `wp_fractional_scale_v1`, `wp_viewporter`.
- Creates an `ext_session_lock_surface_v1` for every existing monitor AND every monitor added while locked; cleans up when a monitor leaves.
- Draws on every surface `configure` so the compositor confirms `locked`. After that it draws again only when the compositor asks for a frame, so that a monitor that is off can't hold up typing.
- Only a PAM `Ok` result for the current lock session calls `lock.unlock_and_destroy()`. No `bolts.Action`, no `bolts ctl` command, and no signal can unlock it.
- Killing `bolts lock`, `bolts run`, or the shell while locked leaves the compositor locked (`ext_session_lock_v1` invariant: desktop is never revealed).
- Password buffer in `bolts.lock` is wiped with `explicit_bzero` after every submit, on Escape/Ctrl+U, and on exit.
- Other programs of the user can't read its memory or files, and it leaves no core dump (`PR_SET_DUMPABLE` is 0, from before the password can be typed).
- Ignores Enter while a PAM check is in flight and shows `"Wrong password"` on failure. Shows Caps Lock, and the keyboard's layout if there are several.

### Battery, players and pictures

They come from outside, so nothing about them may hold up or decide anything. Each round of the main loop does PAM, then drawing, then Wayland's events, and these last. Nothing connects to a bus or opens a picture before the screen is locked and drawn.

| Process | Has | Reads from others |
|---|---|---|
| `bolts lock` | The password, PAM, Wayland, the GPU, both buses | Messages of UPower and of media players, sizes and pixels from the helper, commands of the custom lock as text |
| `bolts-pictures`, the helper | No secrets: it is forked before there are any | The lock's requests |
| One child of it for each picture | The file, and memory. seccomp takes everything else away | The picture: PNG or JPEG |
| `bolts-lock-draw`, only if there is a `lock/lock.blood` | The custom lock. No secrets: it is forked before there are any | The lock's requests |
| `blood`, only while it compiles a changed `lock.blood` | What the user has | `lock.blood` |

- Buses (`bus.blood`, `follow.blood`): connecting, reading and writing never block, and there is a limit for messages in one round. A bus that misbehaves is dropped, and tried again later. Values that don't have the right type count as missing, and text is cut and cleaned.
- Pictures (`loader.c`): a file has to be a regular one of a limited size. Its child has a limit for memory (320 MiB and the file's size) and time (1 s for covers, 3 s for pictures of the user, 10 s for the wallpaper). The lock checks the size of what it gets, and never opens or decodes a picture itself.
- Clicks and media keys can cause only `Context.media`: `PlayPause`, `Next` or `Previous` of a player that is shown, at most 10 in 5 seconds. `media_controls = false` switches that off.

### Custom lock screen

`lock/lock.blood` is a library in a process of its own, `bolts-lock-draw` (`artist.c`). It is the user's own code, and is protected against mistakes, not against malice.

- It gets a `LockState` as text, and returns commands and media zones as text (`kit.blood`). A password, PAM or a way to unlock isn't in there.
- Each frame has 500 ms and the process 1 GiB. If it is late, crashes or ends, it is killed, and the lock screen goes on without it. The two share a socket, a piece of memory and stderr, and nothing else: no Wayland, bus or file of the lock.
- Its answer is checked as a whole: numbers, counts, sizes, clips, that each slot has a picture on this monitor, and that each zone names a player that is shown. One mistake, and the built-in screen is there until it is unlocked. Nothing that was typed is lost.

## Polkit agent (`bolts.services.Polkit`)

Off unless `services.polkit_agent = true` in `settings.toml`.

- Registers `/org/bolts/PolkitAgent` (`org.freedesktop.PolicyKit1.AuthenticationAgent`) with `org.freedesktop.PolicyKit1.Authority` on the system D-Bus for the current `unix-session`.
- `BeginAuthentication` sets `state.polkit = .Some(PolkitPrompt { cookie, action_id, message, icon, user, error: .None, checking: false })` and holds the D-Bus reply serial until a right password, a cancel, `CancelAuthentication`, another request, or 60s without an answer. All but the right password reply `org.freedesktop.PolicyKit1.Error.Cancelled`, and the 60s also write a line to stderr. Each password gives 60s more.
- `user` is the login name for the `unix-user` that polkitd sends: the current user if they are in the list, or else the first. The helper needs the name.
- Passwords never enter `bolts.State` or logs.
- On `Action.RespondPolkit { cookie, accept: true, password }`, `bolts.host` validates username/cookie/password (capped at 4096 bytes). It connects to `/run/polkit/agent-helper.socket` and writes `user\n` + `cookie\n` + `password\n`. Without that socket it spawns `polkit-agent-helper-1` from fixed root-owned system paths (`/run/wrappers/bin/polkit-agent-helper-1`, `/usr/lib/polkit-1/polkit-agent-helper-1`, `/usr/libexec/polkit-agent-helper-1`, with no env-var override), writes `cookie\n` + `password\n` to stdin and closes it. Then it wipes the password buffer with `explicit_bzero` and reads `SUCCESS` or `FAILURE`. After `FAILURE` the request goes on with an `error`.
- Cleanly unregisters when `services.polkit_agent` is turned off or on shutdown, and re-registers if `polkitd` restarts.

## Idle, sleep and lid (`bolts.services.Session`, `ext_idle_notifier_v1`)

- Follows `org.freedesktop.login1.Manager.PrepareForSleep(bool)`, `org.freedesktop.login1.Session.Lock`, and `UPower`/`logind` `LidClosed`.
- Holds a `logind` `delay` sleep inhibitor (`Inhibit("sleep", "bolts", "Lock screen before suspend", "delay")`) while `idle.lock_on_sleep` is true: when `PrepareForSleep(true)` arrives, spawns `bolts lock`, waits up to 4 s until it says that the screen is locked, then releases the inhibitor fd so suspend proceeds; re-acquires the inhibitor on `PrepareForSleep(false)`.
- **Suspend can win.** logind lets a program delay it for 5 s at most by default, not prevent it. If the lock refuses to start or needs longer, the computer sleeps unlocked, or locks when it wakes up.
- The shell listens to every lock that it starts, and shows on screen why one didn't lock, or that it needs more than 4 s. It starts no second one meanwhile. A lock screen that something else started, such as `swaylock`, counts as locked, although it may still be starting.
- Binds `ext_idle_notifier_v1` in `bolts.windows` for five idle timers, all default `0` (off) and accepting whole seconds `0` to `86400` from `settings.toml`:
  - `idle.dim_seconds`: saves brightness and dims to 20% (or half when `<= 40%`), only when brightness is known. Input, a DPMS resume, a timeout change or inhibition starting restores the saved brightness. Unknown brightness is never overwritten.
  - `idle.lock_seconds`: spawns `bolts lock`. `LockResumed` is a no-op, so resume never unlocks.
  - `idle.dpms_seconds`: sends niri `PowerOffMonitors`; resume sends `PowerOnMonitors`. `WmLink.power_monitors` only talks to niri, so DPMS has no monitor effect on Sway, Hyprland or generic Wayland. A DPMS resume also restores any brightness saved by dimming.
  - `idle.suspend_seconds` / `idle.hibernate_seconds`: call `org.freedesktop.login1.Manager.Suspend(true)` / `Hibernate(true)` via `Session.act` (only when `login1` is owned). They do not lock first themselves; with `idle.lock_on_sleep = true` (default) the `PrepareForSleep(true)` handler above locks and holds the delay inhibitor. There are no suspend/hibernate resume events.
  - Each stage registers its own `ext_idle_notification_v1`, so all five count separately from the last input activity and fire in whatever order their seconds give. Without `ext_idle_notifier_v1` (or with a stage at `0`), its notification is not created and the stage never fires.
- A settings reload keeps the last working value of each `[idle]` field when the value is wrong, or when the file or `[idle]` table is broken or unreadable. Removing a key gives its default, and 0 turns a timer off. If Bolts starts with a broken file there is no last working value, so the idle timers start off, and Bolts says on screen that idle locking is off because `lock_seconds` can't be read.
- Holds `zwp_idle_inhibit_manager_v1` and suppresses all five `ext_idle_notifier_v1` notifications while idle inhibition is effective. The effective value is `manual || (mpris_inhibit && any_playing)` (`IdleInhibit.effective`):
  - `mpris_inhibit` comes from `idle.mpris_inhibit` (default `false`). `any_playing` is true while any followed MPRIS player has `PlaybackStatus` `Playing` (`playerctld` is excluded; `Paused` and `Stopped` do not count). Media following needs no `[services]` flag beyond a session bus connection.
  - `manual` starts `false`, survives settings reloads, and is changed only by `Action.SetIdleInhibit { active }`, `Action.ToggleIdleInhibit` and `bolts ctl inhibit on|off` (bare `bolts ctl inhibit` and `inhibit toggle` send `ToggleIdleInhibit`).
  - `bolts ctl inhibit off` therefore does not override playing media when `mpris_inhibit = true`. Playback stops holding only when the player pauses or stops, or when `mpris_inhibit = false`. `state.idle_inhibited` (and `s.idle_inhibited` in Luau) mirrors the effective value.
  - While inhibited, none of the five idle stages fire, even when an event was already queued. Already-dimmed brightness is restored (`DimResumed`) and monitors turned off by DPMS are powered back on (`DpmsResumed`), while a screen already locked stays locked and a suspend or hibernate already requested is not withdrawn. Ending inhibition recreates the notifications from the configured timeouts so they count afresh. `lock_on_sleep` and `lock_on_lid` are unaffected.
- `bolts ctl lock` and `Action.Lock` spawn `bolts lock`. There is never an `Unlock` action or `bolts ctl unlock`, and `ctl.sock` rejects credential-bearing actions (`RespondPolkit`, `ConnectWifi` with password).

## Done when

- [x] Virtual machine tests ([`tests/vm-lock-sessions.nix`](../../tests/vm-lock-sessions.nix)) cover wrong password, right password, crash while locked, monitor added while locked, `logind` sleep delay inhibitor, `loginctl lock-session`, `--ready-fd`, a lock that refuses to start, and `polkitd` agent registration
- [x] [`tests/vm-lock-custom.nix`](../../tests/vm-lock-custom.nix) covers a custom lock with battery, a player and pictures, clicks and media keys, every kind of broken frame while typing, a starter that is gone, and a frozen or dead bus, player and helper while locking, typing and unlocking
- [x] Killing any Bolts process while locked never shows the desktop
- [x] A dedicated security review has audited only Milestone 4's code (all 14 findings fixed)
- [x] Another has audited Milestone 12's code, and a third the fixes (all findings fixed)
- [ ] Tested in a nested session before a real one
