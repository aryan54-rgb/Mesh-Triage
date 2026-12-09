#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
bash "$ROOT/scripts/build_android_abi.sh"
cd "$ROOT/flutter"
flutter pub get
flutter build apk "${1:---debug}"
