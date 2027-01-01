#!/usr/bin/env bash
# Builds and runs the self-check for LaunchTarget.menuName(among:).
set -euo pipefail
cd "$(dirname "$0")/.."
out="$(mktemp -d)/check-menu-names"
swiftc Sources/LaunchTarget.swift Sources/ChromeProfiles.swift scripts/check-menu-names/main.swift -o "$out"
"$out"
