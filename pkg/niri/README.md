# niri

Reads events from the [niri](https://github.com/YaLTeR/niri) compositor, keeps a list of its workspaces and windows, and writes requests. Pure Blood with no dependencies.

It does no I/O. You open the socket named by `$NIRI_SOCKET` and pass the bytes in, so it fits any event loop. [`examples/niri-watch`](../../examples/niri-watch/main.blood) is a complete program.

```blood
// Send niri.Request.EventStream.encode() first. Then, for each read from the socket:
reader.feed(bytes)
while reader.next() is .Some(message) {
    match message {
        .Event { event } => state.apply(event.clone())
        .Refused { message } => // niri said no
        .Invalid { line, reason } => // log it, the next line is read on its own
        .Started | .Unknown => ()
    }
}
// state.workspaces and state.windows are now up to date.
```

- **One connection per purpose.** After `EventStream`, a connection only sends events. Use another one for requests such as `niri.Request.FocusWorkspace { id }`, and read the answer with `niri.Reply.decode`.
- **After losing the connection,** start again with a new reader and a new `State`. Niri sends everything again.
- **Unknown events and fields are skipped,** because niri adds them between versions.
- **Window titles are untrusted.** They come from the programs themselves.

## What it covers

Workspaces, windows, their focus and their urgency, window sizes, keyboard layouts, and focusing a workspace. Outputs, window positions, the overview and screencasts aren't covered yet.

Types follow the 26.04 release. Tested against one build that reports 26.04 (`c8c137d`), on Blood 0.0.19 and a later `dev` commit.

## Tests

From the repository root:

```sh
blood test pkg/niri
nix shell nixpkgs#cage nixpkgs#foot -c nix develop -c examples/niri-watch/try.sh   # a real niri, without a screen
```

`testdata/niri-26.04.jsonl` was recorded from a niri without a screen, with made-up windows. Its list of keyboard layouts was shortened by hand.
