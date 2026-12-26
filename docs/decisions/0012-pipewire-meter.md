# 12. C shim for PipeWire audio peak metering

**Decided 2026-12-26.**

[Decision 9](0009-pipewire.md) proved PipeWire's control plane (registry, nodes, devices, volume, mute, balance, profiles, routes, links) works cleanly in pure Blood via [`pkg/pipewire`](../../pkg/pipewire/README.md) with zero C/FFI.

Live audio level meters require the data plane: negotiating `SPA_PARAM_EnumFormat` / `SPA_PARAM_Buffers` memfd rings, driving a real-time `pw_thread_loop`, running PipeWire's `resample.peaks` monitor adapter, and dequeuing/requeuing `pw_buffer`s without blocking or allocating. Re-implementing PipeWire's streaming buffer/graph protocol in Blood would duplicate thousands of lines of subtle RT code for a single feature.

**Decision:** Keep all control-plane PipeWire logic in pure Blood (`pkg/pipewire`), and isolate live peak metering in a small standalone C shim (`pkg/pwmeter/meter.c`) linked against `libpipewire-0.3` and `pthread`.

**Limits:**

- Used only by `pkg/pwmeter`, which exposes 6 C symbols (`bolts_pwmeter_*`) and a `linear struct Meter` with zero `bolts.*` dependencies.
- At most 8 concurrent passive monitor streams (`node.passive = "true"`, `node.dont-reconnect = "true"`, `resample.peaks = "true"`, mono `f32` at `1/25` rate).
- Lock-free `on_process` callback publishing clamped `[0.0, 1.0]` peaks via atomics and signaling a rate-limited (`>= 40 ms`) non-blocking `eventfd` only when a peak moves by `>= 0.005` or decays to `0.0` (0% idle CPU when silent).
