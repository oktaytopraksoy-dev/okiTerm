#!/bin/sh
# Builds and runs Checks/main.swift in a throwaway $HOME.
set -e
repo="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
swiftc -o "$tmp/checks" "$repo/Sources/okiTerm/ClaudeBridge.swift" "$repo/Sources/okiTerm/Skills.swift" "$repo/Sources/okiTerm/Todo.swift" "$repo/Sources/okiTerm/Lang.swift" "$repo/Sources/okiTerm/Monitor.swift" "$repo/Sources/okiTerm/Agents.swift" "$repo/Sources/okiTerm/Watch.swift" "$repo/Sources/okiTerm/Extensions.swift" "$repo/Checks/main.swift"
cd "$tmp" && HOME="$tmp" ./checks
