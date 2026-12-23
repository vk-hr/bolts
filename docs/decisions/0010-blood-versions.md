# 10. Pin the release, also test `dev`

**Decided 2026-12-23.**

Blood is pre-alpha and promises no compatibility before 1.0. `dev` was 640 commits past 0.0.19 one day after its release.

- Normal work uses the latest release, pinned in `flake.nix`.
- A second Nix shell, `nix develop .#dev`, pins a `dev` commit. `nix flake check` runs all tests with both.
- If we need an unreleased fix, the main pin moves to a `dev` commit until the next release.
- Update one pin at a time, in its own commit.
