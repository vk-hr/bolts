#!/usr/bin/env bash
# Builds the library and the program that loads it, then runs it. Usage, from the repository root:
#   pkg/bolts/gfx/load_test/run.sh
set -eu
out=$PWD/out/gfx
mkdir -p "$out"
# The library's missing functions are only found when it is loaded. Blood has no option for that.
cat > "$out/cc" <<K
#!/bin/sh
case " \$* " in *" -shared "*) set -- "\$@" -Wl,-z,undefs ;; esac
exec $BLOOD_CC "\$@"
K
chmod +x "$out/cc"
# A store of its own, because the test that runs this may hold the usual one.
build() { blood build --db "$out/store" --dev "$@" >&2; }
BLOOD_CC=$out/cc build bolts.gfx.load_test.library.size --emit cdylib -o "$out/library.so"
build bolts.gfx.load_test.main --export-rt -o "$out/load_test"
"$out/load_test"
