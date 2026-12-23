# Wayland

## `fdio`

Calls libc directly from Blood through `extern service`. No C source.

| Operation | Rules |
|---|---|
| Send bytes with descriptors | After a partial send, the caller learns that the descriptors have already gone |
| Receive bytes with descriptors | Received descriptors are close-on-exec and owned. If control data was cut off, close what arrived and fail |
| Create shared memory | `memfd_create`, sized, sealed against shrinking, mapped for writing |

These follow the proposal in [#796](https://github.com/anomalyco/blood/issues/796), so we can switch to `std` later.

## `wayland`

One API for objects, requests and events, with two backends behind it. See [decision 6](../decisions/0006-gpu-rendering.md).

```blood
pub trait Backend {
    fn send(mut b: Self, on: ObjectId, opcode: u32, args: [Arg]) fails { Error }
    fn create(mut b: Self, on: ObjectId, opcode: u32, args: [Arg], interface: Interface, version: Option<u32>) -> ObjectId fails { Error }
    fn next(mut b: Self) -> Option<Event> fails { Error }
    fn version(b: Self, id: ObjectId) -> Option<u32>
}
```

None of these do I/O, with either backend. Requests are checked and queued, and events have already arrived. Blood requires this: a function that calls C must say so in its signature, and shared protocol code can't.

`ObjectId` is opaque, because each backend identifies objects its own way. Generated protocol code uses only this trait, so it works with both. What differs is how bytes move:

| | Blood | `libwayland` |
|---|---|---|
| Package | `wayland` | `wayland.libwayland` |
| Who owns the socket | The caller | `libwayland` |
| The caller's job | Pass bytes and descriptors in and out | Poll a descriptor, then call read and flush |
| Can give a GPU driver the raw surface | No | Yes |

They are separate packages, so using the default never links C.

## Blood backend

Pure code, `caps: []`. It holds the connection's state and no socket.

```blood
pub fn Client.new() -> Client
pub fn Client.feed(mut c: Client, bytes: [u8], move fds: Vec<std.os.Fd>) fails { Error }
pub fn Client.take_output(mut c: Client) -> Output   // bytes and descriptors to send, and descriptors to close
pub fn Client.close(move c: Client) -> Vec<std.os.Fd> // the descriptors that are left, to close
```

The client can't close descriptors, because that is I/O. So it gives back the ones that nobody needs.

### Messages

- A message is a 32-bit object id, then a 32-bit word with the size in the upper 16 bits and the opcode in the lower 16, then arguments padded to 4 bytes.
- Words use the machine's byte order.
- Strings carry their length including a final NUL.
- Descriptors travel beside the bytes and are matched to messages in order.
- A message may arrive in pieces, and one read may hold many.

### Objects

- The client creates ids from 1 to `0xFEFFFFFF`. An id is reused only after `wl_display.delete_id`.
- Each id records its interface and version.
- Events for an object we destroyed are dropped, and any descriptors in them are closed.
- An event for an id that never existed is an error.

### Errors

`wl_display.error` is fatal. Report the interface, the code and the text. The shell then exits and the supervisor restarts it.

Broken input returns an error from `next`, after the events that came before it. It never traps, because the compositor is outside our control.

## `libwayland` backend

Calls `libwayland-client` from Blood through `extern service`. No C source.

```blood
// All but `raw_display` and `wants_write` also need `wayland.libwayland.Native`, which `main` provides.
pub fn Connection.open() -> Connection fails { Error }
pub fn Connection.poll_fd(c: Connection) -> i32
pub fn Connection.prepare(mut c: Connection) -> bool fails { Error }       // before polling: send, and get ready to read
pub fn Connection.wants_write(c: Connection) -> bool                       // whether to also poll for writing
pub fn Connection.finish(mut c: Connection, readable: bool) fails { Error }  // after polling: read, or cancel the read
pub fn Connection.submit(mut c: Connection) fails { Error }                // before the GPU driver draws
pub fn Connection.raw_display(c: Connection) -> u64
pub fn Connection.raw_object(mut c: Connection, id: ObjectId) -> u64 fails { Error }
pub fn Connection.close(move c: Connection)
```

The prototype showed how to do this:

- **Requests** go through `wl_proxy_marshal_array_flags`. It takes an array, so no variadic C calls are needed.
- **Events** all arrive in one Blood function registered with `wl_proxy_add_dispatcher`. It copies the event into a queue and returns. No other Blood code runs inside a C callback.
- **Event data** such as strings is only valid during that callback, so it must be copied there. Queues grow as needed and never drop events. The prototype's fixed queue did drop them when full.
- **Interface tables** are built from the generator's output, for the core protocol too, so every interface works the same way. Mesa's Intel driver accepts surfaces made this way: [`gpu-bar`](../../examples/gpu-bar/main.blood) draws to one on niri. Other drivers are untested.
- **Memory** in C is only touched through `memcpy`, because Blood lets no library read raw memory outside a C callback.
- **The GPU driver sends its own requests** when it draws, ahead of any that still wait. Call `submit` before drawing.
- **Reading** follows `prepare_read`, `flush`, `poll`, then `read_events` or `cancel_read`, then `dispatch_pending`. The GPU driver reads the same connection with its own queue, and skipping a step can hang or lose events.

If a flush can't send everything, also poll for writing and flush again.

Destroy the renderer before its surface, and the surface before the connection.

## `wayland.scan`

Reads protocol XML and writes Blood source. Output is committed, so building doesn't need the generator, and a test checks that regenerating changes nothing.

For each interface it writes:

- requests as methods that check the object's version
- one event enum
- enums and bitfields as Blood types, keeping unknown values
- each request's and event's argument types, which both backends read
- the XML's descriptions as doc comments

It accepts any protocol XML, not only ours, since that is what makes it useful to others.

## Fake compositor

A test double that speaks the server side. It can advertise chosen globals and versions, send configure events, remove an output and check the client's requests. `wayland` tests use it together with bytes recorded from niri. Both backends run the same tests against it, over a socket pair.

## Windows in `bolts.host`

### Opening a layer surface

1. Create a `wl_surface`, then its layer surface for the chosen output.
2. Set anchors, size, margins, reserved space and keyboard mode.
3. Commit with no buffer attached.
4. Wait for `configure`, acknowledge it, then draw at that size.

Attaching a buffer before step 4 is a protocol error. Opening the renderer doesn't attach one, but drawing with it does.

### Outputs

- An output is identified to configs by connector name, such as `eDP-1`.
- When one disappears, its surfaces close. When it returns, they reopen from the config.

### Versions

Bind the lower of what the compositor offers and what we generated. If a required global is missing, exit with a message naming it.

Required in milestone 1: `wl_compositor`, `wl_seat`, `zwlr_layer_shell_v1`. Starting without a monitor is fine: windows open when one comes. Without fractional scale or cursor shape, continue with whole-number scaling or the default pointer.

### Pointer

Group events until `wl_pointer.frame` before passing them on. Support enter, leave, motion, left, middle and right buttons, and scrolling on both axes. Keyboard input arrives in milestone 3.

## Done when

- A bar with a solid color shows on niri with the Blood backend, linked without `libwayland`.
- The same example code, apart from connecting, polling and drawing, works with the `libwayland` backend.
- Both backends give the same events for the same recorded traffic.
- Splitting recorded traffic at every byte gives the same events.
- Random input never traps.
- The example in the package README opens a window without Bolts.
