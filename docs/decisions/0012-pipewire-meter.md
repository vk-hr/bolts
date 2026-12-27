# 12. C shim for PipeWire audio peak metering

**Decided 2026-12-26.**

[Decision 9](0009-pipewire.md) proved PipeWire's control plane (registry, nodes, devices, volume, mute, balance, profiles, routes, links) works cleanly in pure Blood via [`pkg/pipewire`](../../pkg/pipewire/README.md) with zero C/FFI.

Live audio level meters require the data plane: negotiating `SPA_PARAM_EnumFormat` / `SPA_PARAM_Buffers` memfd rings, driving a real-time `pw_thread_loop`, running PipeWire's `resample.peaks` monitor adapter, and dequeuing/requeuing `pw_buffer`s without blocking or allocating. Re-implementing PipeWire's streaming buffer/graph protocol in Blood would duplicate thousands of lines of subtle RT code for a single feature.

**Decision:** Keep all control-plane PipeWire logic in pure Blood (`pkg/pipewire`), and isolate live peak metering in a small standalone C shim (`pkg/pwmeter/meter.c`) linked against `libpipewire-0.3` and `pthread`.

**Limits:**

- Used only by `bolts.host`. `pkg/pwmeter` exposes C symbols named `bolts_pwmeter_*` and `struct Meter`, and depends on nothing of `bolts.*`.
- At most 8 streams (`node.dont-reconnect`, `resample.peaks`, mono `f32` at 25 samples per second). They are passive, so they don't keep hardware awake, except for an input that the config asks for.
- `on_process` publishes clamped `[0.0, 1.0]` peaks with atomics and writes a non-blocking `eventfd` at most every 40 ms, only when a peak moves by `>= 0.005` or falls to `0.0` (no CPU time in silence).

**Changed on 2026-12-27**, when it was joined to the host:

- No real-time thread. The callback runs in the ordinary thread of `pw_thread_loop`, so the loop's lock keeps it away from a stream that is being destroyed, and the graph never waits for us.
- No `node.rate`. It is a wish for the rate of the whole graph, and could change it for people with several allowed rates.
- `Meter` is a plain struct instead of a linear one, because the host keeps it in an `Option`. `close` can be called twice.
- It connects to the socket that it is given, and says when that connection is lost.
