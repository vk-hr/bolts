#!/usr/bin/env bash
# Writes this folder's Blood files again from xml/. Run it after changing the generator or a file there.
set -e
cd "$(dirname "$0")/../../.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
blood build wayland.scan.cli.main --dev -o "$tmp/wayland-scan"
"$tmp/wayland-scan" --namespace wayland.protocols --out pkg/wayland/protocols pkg/wayland/protocols/xml/*.xml
