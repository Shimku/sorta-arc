#!/bin/zsh
# Builds and runs the fixture tests. No real Arc data is used.
set -euo pipefail
cd "${0:A:h}/.."
mkdir -p build
swiftc -swift-version 5 -O Sources/Core/*.swift tests/main.swift -o build/tests
./build/tests
