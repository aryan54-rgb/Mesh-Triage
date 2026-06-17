#!/bin/bash

# BLE Messenger - Go FFI Library Build Script (Unix/macOS/Linux)
# This script builds the Go library for FFI usage on the current platform
# Usage: bash scripts/build_go_library.sh

set -e

echo "=== BLE Messenger Go FFI Build ==="
echo "OS: $(uname -s)"

# Detect platform
OS=$(uname -s)
case $OS in
  Darwin)
    EXT="dylib"
    PLATFORM="macOS"
    ;;
  Linux)
    EXT="so"
    PLATFORM="Linux"
    ;;
  *)
    echo "Unsupported OS: $OS"
    exit 1
    ;;
esac

echo "Platform: $PLATFORM"

# Verify Go is installed
if ! command -v go &> /dev/null; then
  echo "ERROR: Go is not installed or not in PATH"
  echo "Install from: https://golang.org/dl/"
  exit 1
fi

echo "Go version: $(go version)"

# Navigate to Go project directory
GO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../go" && pwd)"
OUTPUT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../build_output" && pwd)"

echo "Go module directory: $GO_DIR"
echo "Output directory: $OUTPUT_DIR"

# Create output directory if it doesn't exist
mkdir -p "$OUTPUT_DIR"

# Build the shared library
echo "Building libble_packet.$EXT..."
cd "$GO_DIR"
go build \
  -o "$OUTPUT_DIR/libble_packet.$EXT" \
  -buildmode=c-shared \
  ./cmd/ble-packet

if [ -f "$OUTPUT_DIR/libble_packet.$EXT" ]; then
  echo "✅ Build successful!"
  echo "Library: $OUTPUT_DIR/libble_packet.$EXT"
  ls -lh "$OUTPUT_DIR/libble_packet.$EXT"
else
  echo "❌ Build failed!"
  exit 1
fi

# Also generate C header (for reference, not used by Dart FFI)
if [ -f "$OUTPUT_DIR/libble_packet.h" ]; then
  echo "✅ C header generated: $OUTPUT_DIR/libble_packet.h"
fi

echo "Done!"
