# Posted: comment on #797

I'm starting on this for [Bolts](https://github.com/vk-hr/bolts), a toolkit for bars and lock screens on Wayland, and want to publish it as a separate package.

The plan:

- one API with two backends, like Rust's `wayland-client`: Blood by default, and `libwayland` as an option for programs that draw with Vulkan or wgpu
- the Blood backend only encodes and decodes messages and does no I/O, so it works with any event loop
- a generator that turns any protocol XML into typed Blood requests and events
- a fake compositor for tests
- file descriptors through libc for now, moving to `std` when #796 lands

The `libwayland` side works as a prototype on 0.0.19: a layer-shell bar on niri, drawn by `ui`'s wgpu renderer, with pointer input and no C source of our own. The rest is at the design stage. If someone on the team is already working on this, I'd rather help with that than duplicate it. Requirements I should know about are welcome too.
