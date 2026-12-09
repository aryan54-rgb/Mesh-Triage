#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
bash "$ROOT/scripts/build_go_library.sh"
case "$(uname -s)" in
  Darwin) export BLE_PACKET_LIBRARY="$ROOT/build_output/libble_packet.dylib" ;;
  *) export BLE_PACKET_LIBRARY="$ROOT/build_output/libble_packet.so" ;;
esac
(cd "$ROOT/go" && go test ./...)
cd "$ROOT/flutter"
flutter pub get
flutter analyze
flutter test
