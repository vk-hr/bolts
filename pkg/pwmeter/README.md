# `pwmeter`

Standalone real-time PipeWire audio peak meter backed by a small `libpipewire-0.3` C shim (`meter.c`).

Control-plane PipeWire state (nodes, volumes, mute, balance, profiles, routes, links) stays in pure Blood in [`pkg/pipewire`](../pipewire/README.md). `pwmeter` handles only the real-time audio buffer capture path needed for live level meters (see [ADR 12](../../docs/decisions/0012-pipewire-meter.md)).

## Usage

```blood
provide { pwmeter.Native } {
    let meter = pwmeter.Meter.open()?
    defer meter.close()

    // Watch a sink (is_sink = true) or source/stream (is_sink = false):
    let _ = meter.watch(sink_id, true)

    // Include meter.wakeup_fd() in poll(). When readable:
    for r in meter.read() {
        // r.node_id: u32, r.peak: f32 in 0.0..=1.0
    }
}
```

## Properties

- **Up to 8 concurrent streams** (`MAX_STREAMS = 8`), using `resample.peaks = "true"`, `node.rate = "1/25"`, `node.passive = "true"`, and `node.dont-reconnect = "true"`.
- **Lock-free processing callback:** `on_process` computes `max(|sample|)` clamped to `0.0..=1.0` (`NaN -> 0.0`) and publishes peak levels via C11 atomics.
- **Zero idle CPU when silent:** `wakeup_fd()` (`eventfd(EFD_NONBLOCK | EFD_CLOEXEC)`) is signaled at most once every 40 ms and only when a stream's peak changes by at least `0.005` or decays back to `0.0`.
- **Linear lifecycle:** `Meter` is a `linear struct`; always call `meter.close()` to stop the `pw_thread_loop`, destroy streams, and close the wakeup fd.
