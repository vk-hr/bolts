# Posted: Nix store headers

**Title:** [compiler] NixOS: packages with C sources are refused because system headers are in `/nix/store`

---

**Version**
`blood 0.0.19`. A compiler built from `dev` at bfc2f669, with its own `std-store`, gives the same result.

**Platform**
NixOS, x86-64, Clang and glibc from nixpkgs.

An external package with a C source can't be built on NixOS. Blood refuses the first glibc header it reaches, because the header is outside the package root. #391 was the same problem on Debian 13, and its fix (#691) allows that distribution's path.

**Minimal reproduction**

```blood
Package {
    name: "repro"
    entry: "repro.main"
    deps: [Dep { name: "pty", source: .Blood, allow_ffi: true }]
}
```

```blood
namespace repro

pub fn main() -> u8 { pty.WinSize.new(24, 80).rows.to_u8() }
```

**Command**

```sh
blood pkg lock && blood build -o repro
```

For `dev`, the dependency was `.Git` at bfc2f669 with `path: "pkg/pty"`.

**Expected vs actual**

- Expected: it builds, as it does where headers are in `/usr/include`.
- Actual:

```text
error: native link failed for repro.main -> repro
refused external package `pty` (.../pty.c): `/nix/store/...-glibc-2.44-79-dev/include/alloca.h` is outside package root `...`: errno 1
```

**Cause, from reading the source**
`compiler/emit/native/probe/paths.blood` lists the allowed system directories, such as `/usr/include` and `/usr/lib/clang`. On NixOS the headers are in `/nix/store/<hash>-<name>/include`, so none match.

**Possible fix**
Allow the system include directories that the configured compiler itself reports (`$BLOOD_CC -E -v`), rather than a list per distribution. That keeps the check for everything else. Allowing all of `/nix/store` would be simpler but wider.

An AI assistant helped investigate this and write the report. The commands were run and the output is real, with paths shortened.
