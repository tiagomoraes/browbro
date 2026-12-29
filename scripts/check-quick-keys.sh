#!/usr/bin/env bash
# Builds and runs the self-check for Sources/QuickKeys.swift.
set -euo pipefail
cd "$(dirname "$0")/.."
out="$(mktemp -d)/check-quick-keys"
swiftc Sources/QuickKeys.swift scripts/check-quick-keys/main.swift -o "$out"
"$out"
