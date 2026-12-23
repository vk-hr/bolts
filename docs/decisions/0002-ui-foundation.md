# 2. Build on the Blood part of `ui`

**Decided 2026-12-23.**

Upstream's `ui` has layout, text fields, animation and many widgets written in Blood. Its Linux window code is C and has no session lock that we could find.

**We use** its Blood part, from a pinned copy, and write our own window handling. Configs see only the `bolts` API.

**Why hide it:** `screws`, the Rust project before this one, was built directly on a UI framework and script engine. That made user configs messy and the framework impossible to replace.

**Why not write our own:** layout and text editing are large, already exist in Blood, and using them finds bugs that help upstream.

**Cost:** upstream changes quickly, so updating the copy takes work. [Packages](../packages.md#pinned-copy-of-ui) says how.
