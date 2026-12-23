# Posted: comment on #170

I plan to write one for [Bolts](https://github.com/vk-hr/bolts), a toolkit for bars and lock screens on Wayland, and publish it as a separate package. It comes after a Wayland client (#797), so it isn't started yet.

The plan covers what this issue asks for: both buses with `EXTERNAL` authentication, calls, signals, properties, exported objects and a test double. The library would only encode and decode messages, leaving sockets to the caller.

If someone on the team is already working on this, please say so and I'll use theirs.
