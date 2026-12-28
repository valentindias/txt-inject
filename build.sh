#!/bin/zsh
# Compile le moteur → build/txt-inject
set -e
cd "${0:A:h}"; mkdir -p build
swiftc -O -swift-version 5 Sources/*.swift -o build/txt-inject
echo "✓ build/txt-inject"
