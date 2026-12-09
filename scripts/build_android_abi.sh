#!/bin/bash

# BLE Messenger - Android ABI Cross-Compilation Script
# Builds Go FFI library for all Android ABIs.
# Usage: bash scripts/build_android_abi.sh

set -e

echo "=== BLE Messenger Android ABI Cross-Compilation ==="
echo "OS: $(uname -s)"

if ! command -v go > /dev/null 2>&1; then
  echo "ERROR: Go is not installed or not in PATH"
  echo "Install from: https://golang.org/dl/"
  exit 1
fi

echo "Go version: $(go version)"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
GO_DIR="$PROJECT_ROOT/go"
OUTPUT_DIR="$PROJECT_ROOT/build_output"

echo "Project root: $PROJECT_ROOT"
echo "Go module directory: $GO_DIR"
echo "Output directory: $OUTPUT_DIR"

mkdir -p "$OUTPUT_DIR/android/arm64-v8a"
mkdir -p "$OUTPUT_DIR/android/armeabi-v7a"
mkdir -p "$OUTPUT_DIR/android/x86"
mkdir -p "$OUTPUT_DIR/android/x86_64"

abis=(
  "arm64-v8a|aarch64-linux-android|arm64|"
  "armeabi-v7a|armv7a-linux-androideabi|arm|7"
  "x86|i686-linux-android|386|"
  "x86_64|x86_64-linux-android|amd64|"
)

if [ -z "$ANDROID_NDK_ROOT" ]; then
  if [ -d "$HOME/Android/Sdk/ndk" ]; then
    ANDROID_NDK_ROOT="$HOME/Android/Sdk/ndk"
  elif [ -d "$HOME/Library/Android/sdk/ndk" ]; then
    ANDROID_NDK_ROOT="$HOME/Library/Android/sdk/ndk"
  else
    echo "ERROR: ANDROID_NDK_ROOT not detected. Set it manually:"
    echo "export ANDROID_NDK_ROOT=/path/to/android/ndk"
    exit 1
  fi
fi

if [ -d "$ANDROID_NDK_ROOT" ] && [ ! -d "$ANDROID_NDK_ROOT/toolchains" ]; then
  NDK_VERSION="$(cd "$ANDROID_NDK_ROOT" && printf '%s\n' */ | grep '^[0-9]' | sort -t. -k1,1n -k2,2n -k3,3n | tail -1)"
  NDK_PATH="$ANDROID_NDK_ROOT/${NDK_VERSION%/}"
else
  NDK_PATH="$ANDROID_NDK_ROOT"
fi

echo "Android NDK path: $NDK_PATH"

if [ ! -d "$NDK_PATH" ]; then
  echo "ERROR: Android NDK not found at $NDK_PATH"
  exit 1
fi

TOOLCHAIN="$NDK_PATH/toolchains/llvm/prebuilt"

if [ -d "$TOOLCHAIN/linux-x86_64" ]; then
  TOOLCHAIN="$TOOLCHAIN/linux-x86_64"
elif [ -d "$TOOLCHAIN/darwin-x86_64" ]; then
  TOOLCHAIN="$TOOLCHAIN/darwin-x86_64"
elif [ -d "$TOOLCHAIN/darwin-arm64" ]; then
  TOOLCHAIN="$TOOLCHAIN/darwin-arm64"
elif [ -d "$TOOLCHAIN/windows-x86_64" ]; then
  TOOLCHAIN="$TOOLCHAIN/windows-x86_64"
else
  echo "ERROR: Could not find NDK toolchain at $TOOLCHAIN"
  echo "Available directories:"
  ls "$NDK_PATH/toolchains/llvm/prebuilt/"
  exit 1
fi

echo "Toolchain path: $TOOLCHAIN"

build_abi() {
  local abi="$1"
  local clang_target="$2"
  local goarch="$3"
  local goarm="$4"
  local api_level=21

  echo ""
  echo "Building for $abi (clang: $clang_target, GoArch: $goarch, API: $api_level)..."

  local clang="$TOOLCHAIN/bin/${clang_target}${api_level}-clang"
  if [ ! -f "$clang" ]; then
    echo "ERROR: Clang not found at $clang"
    echo "Available compilers in toolchain:"
    ls "$TOOLCHAIN/bin/" | grep clang | head -8
    exit 1
  fi

  export CGO_ENABLED=1
  export GOOS=android
  export GOARCH="$goarch"
  if [ -n "$goarm" ]; then
    export GOARM="$goarm"
  else
    unset GOARM
  fi
  export CC="$clang"

  cd "$GO_DIR"
  go build \
    -trimpath \
    -ldflags="-s -w" \
    -o "$OUTPUT_DIR/android/$abi/libble_packet.so" \
    -buildmode=c-shared \
    ./cmd/ble-packet

  if [ -f "$OUTPUT_DIR/android/$abi/libble_packet.so" ]; then
    mkdir -p "$PROJECT_ROOT/flutter/android/app/src/main/jniLibs/$abi"
    cp "$OUTPUT_DIR/android/$abi/libble_packet.so" "$PROJECT_ROOT/flutter/android/app/src/main/jniLibs/$abi/"
    size=$(du -h "$OUTPUT_DIR/android/$abi/libble_packet.so" | cut -f1)
    echo "OK: Build successful: $abi ($size)"
  else
    echo "ERROR: Build failed for $abi"
    exit 1
  fi
}

for config in "${abis[@]}"; do
  IFS='|' read -r abi clang_target goarch goarm <<< "$config"
  build_abi "$abi" "$clang_target" "$goarch" "$goarm"
done

echo ""
echo "OK: All Android ABIs compiled successfully!"
echo ""
echo "Output structure:"
find "$OUTPUT_DIR/android" -name "libble_packet.so" -print
echo ""
echo "Next steps:"
echo "1. Libraries have been copied to Android native library directories:"
echo "   flutter/android/app/src/main/jniLibs/<abi>/libble_packet.so"
echo "2. Run: cd flutter && flutter pub get && flutter build apk --debug"
