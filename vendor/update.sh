#!/usr/bin/env bash
# Copies `ui`, what it needs and its renderer from a checkout of github.com/anomalyco/blood, then applies our
# patches. Usage, from the repository root: vendor/update.sh PATH/TO/blood
#
# If a patch no longer applies, fix the patch. Never edit the copies directly.
set -euo pipefail
from=$(realpath "$1")
cd "$(dirname "$0")"
[ -z "$(git -C "$from" status --porcelain pkg)" ] || { echo "$from has changes in pkg"; exit 1; }
rm -rf abi color gpu motion svg ui ui_renderer

# Blood sources without tests, and without the parts for other systems, programs and examples.
(cd "$from/pkg" && find abi color gpu motion svg ui -name '*.blood' ! -name '*_tests.blood' ! -path 'abi/export_tests/*' ! -path 'gpu/sim/*' \
  | grep -vE '^ui/(android|app|desktop|examples|inbox|ios|terminal|web|win|mac|linux)/') \
  | while read -r file; do install -Dm644 "$from/pkg/$file" "$file"; done

# The renderer is a package of its own, so that only what draws has to compile and link it.
for file in linux/{wgpu_linux.c,text_linux.c,fc_linux.h,hb_linux.h,ui_linux.h,shaders_wgsl.h,shaders.wgsl.inc} \
  mac/ui_types.h ui_clips.h ui_host_abi.h ui_host_abi_gen.h ui_ime.h; do
  install -Dm644 "$from/pkg/ui/$file" "ui_renderer/$file"
done

install -Dm644 -t upstream "$from"/{LICENSE,THIRD-PARTY-NOTICES.md}
git -C "$from" log -1 --format=%H > upstream/COMMIT
for patch in patches/*.patch; do patch --no-backup-if-mismatch -sp1 < "$patch"; done
