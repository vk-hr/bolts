# 1. Blood first

**Decided 2026-12-23.**

Bolts has two goals: a desktop toolkit, and a serious test of Blood. When they conflict, testing Blood wins.

- New code is Blood.
- C is allowed behind a Blood API where rewriting it is unreasonable or unsafe, or where it saves a lot of time early on. Many Rust libraries do the same. Each case is listed in [the index](README.md#c-we-allow).
- The API is what must be Blood. If it hides the C well, we can replace the C later without changing anything that uses it.
- A compiler bug is a result, not only an obstacle. It gets a [draft](../upstream/README.md) even if we have a workaround.

**Cost:** features arrive more slowly than they would by wrapping existing libraries everywhere.
