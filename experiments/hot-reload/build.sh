#!/usr/bin/env bash
# What the supervisor will do: build the config, then make it appear under the next number at once.
# Usage: build.sh <number>
set -eu
cd "$(dirname "$0")"
blood build live --dev --emit dylib --state-type config.State -o "out/building-$1.so"
# The state-layout file goes first, so it is there when the library appears.
mv "out/building-$1.so.state-abi.json" "out/shell-$1.so.state-abi.json"
mv "out/building-$1.so" "out/shell-$1.so"
