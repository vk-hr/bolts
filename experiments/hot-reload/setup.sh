#!/usr/bin/env bash
# Copies `ui` and the renderer's C files from the Blood source that the flake pins.
# The copy loses its own C sources: the host does the windowing, so configs link no C.
set -eu
cd "$(dirname "$0")"
[ -d pkg/ui ] && exit 0
mkdir -p pkg host/gfx
cp -r "$BLOOD_SOURCE/pkg/abi" pkg/abi
cp -r "$BLOOD_SOURCE/pkg/ui" pkg/ui
chmod -R u+w pkg
cp "$BLOOD_SOURCE/LICENSE" pkg/LICENSE
find pkg -name '*_tests.blood' -delete
rm -rf pkg/ui/{android,app,examples,terminal,web}
mkdir -p host/gfx/linux host/gfx/mac
cp pkg/ui/linux/{wgpu_linux.c,text_linux.c,ui_linux.h,shaders_wgsl.h,shaders.wgsl.inc} host/gfx/linux/
cp pkg/ui/mac/ui_types.h host/gfx/mac/
cp pkg/ui/ui_*.h host/gfx/
python3 - <<'P'
# Drop what refers to the deleted tests, and the C sources of `ui`.
import glob, re
for f in glob.glob('pkg/**/package.blood', recursive=True):
    s = open(f).read()
    s = re.sub(r'\n    test_deps: \[.*?\](?=\n)', '', s, flags=re.S)
    s = re.sub(r'\n    batches: \[.*?\n    \]', '', s, flags=re.S)
    s = re.sub(r'\n    ffi: \.Some \{ value: Ffi \{.*?\n    \} \}', '\n    ffi: Ffi { symbols: ["blood_ui_*", "blood_mac_*", "blood_linux_*"] }', s, flags=re.S)
    open(f, 'w').write(s)
P
