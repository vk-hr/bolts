# `pwmeter`

Standalone real-time PipeWire audio peak meter backed by a small `libpipewire-0.3` C shim (`meter.c`).

Control-plane PipeWire state (nodes, volumes, mute, balance, profiles, routes, links) stays in pure Blood in [`pkg/pipewire`](../pipewire/README.md). `pwmeter` handles only the real-time audio buffer capture path needed for live level meters (see [ADR 12](../../docs/decisions/0012-pipewire-meter.md)).

## Usage

```blood
provide { pwmeter.Native } {
    // The socket's path, as `pipewire.socket_path` gives it.
    let meter = pwmeter.Meter.open(path)?
    defer meter.close()

    let _ = meter.watch(sink_id, .Output)
    // A microphone, or a program that plays.
    let _ = meter.watch(source_id, .Input { keep_awake: false })

    // Poll for `meter.wakeup_fd()`. When it is readable:
    if meter.is_lost() { return }
    for r in meter.read() {
        // r.node_id: u32, r.peak: f32 in 0.0..=1.0
    }
}
```

## Properties

- **Up to 8 streams at once** (`MAX_STREAMS`), each with 25 samples a second that hold the peak since the one before.
- **No real-time thread.** Everything runs in one ordinary thread, and the graph never waits for it.
- **Nothing happens in silence:** `wakeup_fd()` is only written when a level changes by at least `0.005`, falls back to `0.0`, or the connection ends, and at most every 40 ms for levels.
- **A level never stays behind:** when a node stops or goes away, its level becomes `0.0`.
- **Doesn't keep hardware awake**, unless `keep_awake` is set. Without it, a microphone that nobody else uses has no level.
- `close` stops the thread and all streams, and can be called twice.
