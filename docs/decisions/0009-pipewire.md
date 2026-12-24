# 9. Try PipeWire in Blood first

**Decided 2026-12-23. The trial happens at the start of milestone 3.**

A shell needs devices, volume, mute and the list of streams. It doesn't process audio. That part of PipeWire's protocol may be small enough to write in Blood.

**Trial, at most three working days.** It passes if, on a real session, it can:

1. list outputs, inputs and streams, and follow changes
2. set volume and mute, with `wpctl` agreeing
3. switch the default output
4. recover after PipeWire restarts

**If it fails:** wrap `libpipewire` and add it to the [C list](README.md#c-we-allow), with what stopped us.

**Result (2026-12-24): passed.** [`pkg/pipewire`](../../pkg/pipewire/README.md) speaks PipeWire's native binary protocol in pure Blood (`caps: []`, zero C/FFI). [`examples/pw-list/try.sh`](../../examples/pw-list/try.sh) passes all four criteria against a private PipeWire 1.6.12 + WirePlumber instance and `wpctl`.
