set -eu
D=$PWD/out/b1-recheck
mkdir -p "$D"
xml=$PROTOCOLS/stable/presentation-time/presentation-time.xml
wayland-scanner client-header "$xml" "$D/presentation.h"
wayland-scanner private-code "$xml" "$D/presentation.c"
clang -shared -fPIC -I"$D" tests/curves/feedback.c "$D/presentation.c" -lwayland-client -ldl -o "$D/feedback.so"
xml=$WLR_PROTOCOLS/unstable/wlr-screencopy-unstable-v1.xml
wayland-scanner client-header "$xml" "$D/sc.h"
wayland-scanner private-code "$xml" "$D/sc.c"
clang -I"$D" tests/curves/capture.c "$D/sc.c" -lwayland-client -o "$D/capture"
