# Controls

Audio, network, Bluetooth, brightness, clipboard history, on-screen display and `bolts ctl`. The types and actions are in [`state.blood`](../../pkg/bolts/state.blood).

## Audio (PipeWire)

Per [decision 9](../decisions/0009-pipewire.md), we try PipeWire's native protocol in Blood first (`pkg/pipewire`, no dependency on `bolts`, no I/O in the protocol layer). If a hard blocker stops the trial, `pkg/pipewire` wraps `libpipewire` and records why in [decisions/README.md](../decisions/README.md).

- Tracks sinks (`Audio/Sink`), sources (`Audio/Source`), playback streams (`Stream/Output/Audio`), and the `default` metadata (`default.audio.sink`, `default.audio.source`).
- Volume is exposed as 0 to 150 (cubic scale matching `wpctl`: `volume_linear = (percent / 100)^3`, so `wpctl` agrees within 1%).
- Actions: `SetVolume` (node 0 means default sink), `StepVolume` (clamped 0..=150), `ToggleMute`, `SetDefaultSink`, `SetDefaultSource`, `SetStreamVolume`, `ToggleStreamMute`.
- Changing volume or mute updates `State.osd` (`OsdKind.Volume` or `OsdKind.Mic`) for 1.5 seconds.
- Reconnects with exponential backoff (1s to 30s) when PipeWire restarts.

## Network (NetworkManager)

Over the system D-Bus (`org.freedesktop.NetworkManager`).

- Tracks `NetworkingEnabled`, `WirelessEnabled`, active connections (Wi-Fi, Ethernet, VPN, Other) and Wi-Fi access points across Wi-Fi devices.
- Deduplicates access points by SSID, keeping the strongest signal and marking whether the SSID is secured, currently connected, or has a saved connection profile.
- Actions: `SetWifiEnabled`, `ScanWifi`, `ConnectWifi`, `DisconnectNet`, `CancelWifiPrompt`.
- Connecting to a secured SSID without a saved profile and with `password: .None` sets `network.prompt = .Some(WifiPrompt { ssid, error: .None })` so the config can show a password field. Submitting `ConnectWifi { ssid, password: .Some(pw) }` creates/activates the connection and clears the prompt; passwords are never stored in `bolts.State`.
- Also: wired devices with their carrier and speed, addresses, gateway, frequency, the banner of a VPN, and saved connections, which can be started and forgotten. Secrets are never read.
- A hotspot always has WPA2 and a password of 8 to 63 characters. Without a password, only a saved one that is protected starts. Open ones never do, not as a saved connection either.
- At most 128 access points, 256 saved connections and 32 active ones.
- Missing NetworkManager leaves `state.network` empty and recovers when it appears.

## Bluetooth (BlueZ)

Over the system D-Bus (`org.bluez`), using `org.freedesktop.DBus.ObjectManager` (`GetManagedObjects`, `InterfacesAdded`, `InterfacesRemoved`) and `PropertiesChanged`.

- Tracks the first adapter's `Powered` and `Discovering` flags, and all devices (address, alias/name, icon, connected, paired, trusted, optional `org.bluez.Battery1` percentage).
- Registers a `org.bluez.Agent1` object at `/org/bolts/BluetoothAgent` with `KeyboardDisplay` capability when Bluetooth is active.
- Incoming pairing requests (`RequestConfirmation`, `RequestPinCode`, `RequestPasskey`, `RequestAuthorization`) set `bluetooth.prompt` and hold the D-Bus reply until `RespondBluetooth { accept, text }` arrives, `Cancel` is called by BlueZ, or 30 seconds elapse.
- Actions: `SetBluetoothPowered`, `ScanBluetooth`, `ConnectBluetooth`, `DisconnectBluetooth`, `PairBluetooth`, `RemoveBluetooth`, `RespondBluetooth`.

## Brightness

Reads `/sys/class/backlight/*` (choosing the first usable device, preferring `intel_backlight`/`amdgpu_bl*`/`acpi_video*` or the one with the largest `max_brightness`).

- Reads `brightness` and `max_brightness` as regular files. `percent` is `round(brightness * 100 / max_brightness)`.
- Writes via `org.freedesktop.login1.Session.SetBrightness("backlight", device, value)` on the system D-Bus so no extra permissions are needed; falls back to direct sysfs write when writable (e.g. in tests with a fake sysfs dir).
- Watches the backlight file (or refreshes on `SetBrightness` / `StepBrightness`) and sets `State.osd` (`OsdKind.Brightness`) for 1.5 seconds.
- On a machine without `/sys/class/backlight/*` entries, `state.brightness` is `.None`.

## Clipboard history

Off unless `services.clipboard_history` is true in `settings.toml`. Uses `ext_data_control_v1`.

- Tracks `text/plain;charset=utf-8` and `text/plain` offers.
- Skips offers that advertise password-manager MIME types (`x-kde-passwordManagerHint` or `application/x-keepass`).
- Bounded to 50 entries and 64 KB per entry; deduplicates consecutive identical entries and moves repeated entries to the top.
- `CopyClipboard { id }` sets the selection to that entry's text via `ext_data_control_source_v1`. `ClearClipboard` empties the list.
- History is kept in memory only (not written to disk).

## On-screen display (OSD)

- `State.osd` is set by the host when audio volume/mute or brightness changes from an action, and cleared after 1.5 seconds of inactivity.
- Configs show it with `v.osd(output, corner)` or a custom `v.panel` / `v.overlay` when `s.osd is .Some(o)`.

## `bolts ctl`

- The shell listens on `$XDG_RUNTIME_DIR/bolts/ctl.sock` with mode `0600`.
- Every connection is checked with `SO_PEERCRED`; peers whose UID does not match `getuid()` are closed immediately.
- Protocol: one JSON `bolts.Action` per line; replies with `{"ok":true}` or `{"ok":false,"error":"..."}`.
- `bolts ctl` accepts ergonomic subcommands (`volume +5%`, `volume 50%`, `mute`, `brightness +10%`, `brightness 80%`, `toggle <id>`, `action <json>`) and exits non-zero on error.

## Done when

- [x] `pkg/pipewire` passes the decision 9 trial against a real private PipeWire + WirePlumber + `wpctl`, and audio controls work in the shell
- [x] NetworkManager and BlueZ (including password and pairing prompts) work against a private D-Bus with stand-in services and recover on restart
- [x] Brightness reads sysfs, writes via logind (or fake sysfs), and triggers OSD
- [x] `bolts ctl` controls volume, brightness, and overlay toggling over the mode-0600 UID-checked socket
- [x] Clipboard history works with `ext_data_control_v1` when enabled and stays off by default
