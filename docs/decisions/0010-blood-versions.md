# 10. Pin Blood releases via `blood-nix`

**Decided 2026-12-23; updated 2026-12-25.**

Blood is pre-alpha and promises no compatibility before 1.0. Originally, `flake.nix` also built a pinned `blood-dev` commit alongside the release because `dev` was 640 commits past `0.0.19`.

As Blood releases accelerated (`0.0.19` → `0.0.22` in days) and [`blood-nix`](https://github.com/grisetio/blood-nix) began tracking releases promptly, maintaining a separate source-built `blood-dev` compiler added ~19 minutes to every `nix flake check` with little extra signal.

- `flake.nix` pins Blood through the `blood-nix` flake input (`nix flake update blood-nix` moves to newer Blood releases).
- `nix flake check` builds `bolts` and runs `blood check`, `blood test`, and `blood lint` offline against the pinned release.
- Update the compiler pin in its own commit so regressions are easy to bisect.
