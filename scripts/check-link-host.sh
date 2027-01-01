#!/usr/bin/env bash
# Builds and runs the self-check for Sources/LinkHostInstaller.swift.
set -euo pipefail
cd "$(dirname "$0")/.."
out="$(mktemp -d)/check-link-host"
swiftc Sources/LinkHostInstaller.swift Sources/Preferences.swift scripts/check-link-host/main.swift -o "$out"
"$out"
