# 3. Configs are Blood, settings are TOML

**Decided 2026-12-23.**

Desktops are written in Blood and compiled. Colors, fonts, sizes and service switches live in `settings.toml`.

**Considered:** TSX, as in `screws`, which needs a script engine and a second type system. A declarative file with fixed widgets, which can't express a custom desktop.

**Why Blood:** types and one language throughout, and it tests the compiler the way users would. A one-line change to a tiny library rebuilt in 0.34 seconds on 0.0.19. A realistic config has not been timed.

**Cost:** users need the compiler and Clang, and a config runs with their full permissions.
