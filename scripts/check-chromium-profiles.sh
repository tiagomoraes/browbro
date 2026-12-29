#!/usr/bin/env bash
# Builds and runs the self-check for Sources/ChromeProfiles.swift.
set -euo pipefail
cd "$(dirname "$0")/.."
out="$(mktemp -d)/check-chromium-profiles"
swiftc Sources/ChromeProfiles.swift scripts/check-chromium-profiles/main.swift -o "$out"
"$out"
