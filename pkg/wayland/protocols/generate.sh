#!/usr/bin/env bash
# Writes this folder's Blood files again from xml/. Run it after changing the generator or a file there.
set -e
cd "$(dirname "$0")/../../.."
# The generator is built on its own, because Blood builds nothing in a workspace while code that
# waits for these files is broken.
tmp=$(mktemp -d)
trap 'chmod -R u+w "$tmp" 2>/dev/null || true; rm -rf "$tmp"' EXIT
cp -r pkg/wayland/scan package.lock "$tmp"
printf 'Workspace {\n    members: ["scan", "scan/cli"]\n}\n' > "$tmp/workspace.blood"
(cd "$tmp" && blood build wayland.scan.cli.main --dev -o "$tmp/wayland-scan")
"$tmp/wayland-scan" --namespace wayland.protocols --out pkg/wayland/protocols pkg/wayland/protocols/xml/*.xml
