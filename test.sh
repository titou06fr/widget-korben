#!/bin/zsh
# Tests du code partagé : ./test.sh (hors ligne) ou ./test.sh --reseau
set -euo pipefail
cd "${0:A:h}"

BUILD=build/tests
mkdir -p "$BUILD"
STORE="$(mktemp -d)"
trap 'rm -rf "$STORE"' EXIT

echo "▸ Compilation des tests"
swiftc -O -parse-as-library -target "$(uname -m)-apple-macos14.0" \
  Sources/Shared/*.swift Tests/RunTests.swift -o "$BUILD/RunTests"

echo "▸ Exécution"
KORBEN_STORE_DIR="$STORE" "$BUILD/RunTests" Tests/Fixtures "$@"
