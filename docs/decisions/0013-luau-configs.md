# 13. Luau as an embedded config language

**Decided 2026-12-30.**

Alongside Blood configs ([Decision 3](0003-config-in-blood.md)), Bolts embeds a sandboxed Luau VM (`pkg/bolts/luau`) so users can write typed, multi-file desktop configs without installing the Blood compiler or Clang.

**Considered:** QuickJS (heavier runtime and weak static typing), LuaJIT (untyped, platform constraints, harder sandboxing), and Blood-only configs (requires a native toolchain and rebuild step per edit).

**Why Luau:** fast bytecode compiler and VM, built-in `luaL_sandbox`/`luaL_sandboxthread`, gradual strict typing (`--!strict` checked with `luau-analyze`), and clean static libraries (`libLuau.{VM,Compiler,Bytecode,Ast,Common}.a`). A thin C++ shim (`libbolts_luau.a`, built in Nix alongside Luau) exposes a flat `extern "C"` ABI and JSON bridge to Blood, keeping the Blood package free of C++ compiler flags.

**Cost:** adds Luau static libraries and a C++ shim to the C/C++ boundary list, plus a JSON encode/decode hop per render frame between `bolts.State` / `bolts.Shell<u32>` and Luau.
