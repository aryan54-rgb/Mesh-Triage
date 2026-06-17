# BLE Messenger - Android Flutter + Go MVP

A direct Bluetooth Low Energy messaging app for Android that allows two phones to exchange text messages without internet or backend infrastructure.

## Quick Start

### After Cloning This Repository

1. **Verify Prerequisites:**
   ```bash
   go version          # Ensure Go 1.21+
   gcc --version       # Ensure C compiler installed (required for CGO)
   flutter --version   # Ensure latest stable Flutter
   flutter doctor      # Verify Android SDK and NDK setup
   ```

2. **Build Go FFI Library for Android:**
   - **Windows:** `powershell -ExecutionPolicy Bypass -File scripts\build_android_abi.ps1`
   - **macOS/Linux:** `bash scripts/build_android_abi.sh`

3. **Copy Libraries to Flutter:**
   Copy from `build_output/android/<abi>/libble_packet.so` to `flutter/android/app/src/main/jniLibs/<abi>/`

4. **Run Flutter App:**
   ```bash
   cd flutter
   flutter pub get
   flutter run
   ```

5. **Run FFI Tests:**
   Tap "Run Tests" in the app to verify Dart ↔ Go communication

## Project Structure

```
haik_ble/
├── go/                          # Go packet serialization module
│   ├── cmd/ble-packet/          # FFI exports (BuildPacket, ParsePacket)
│   └── pkg/packet/              # Core packet logic
├── flutter/                     # Flutter UI and BLE logic
│   ├── lib/
│   │   ├── main.dart           # Entry point
│   │   ├── ffi/                # FFI bindings (Phase 2)
│   │   ├── services/           # BLE service (Phase 3)
│   │   ├── models/             # Data models (Phase 3)
│   │   └── screens/            # UI screens (Phase 3)
│   └── pubspec.yaml
├── scripts/                     # Build scripts (portable)
├── docs/
│   ├── MIGRATION.md            # Detailed setup guide
│   └── ARCHITECTURE.md         # Design documentation
├── build_output/               # Generated binaries (git-ignored)
└── README.md                   # This file
```

## Technology Stack

- **Flutter** (latest stable) - Android UI
- **Go** (1.21+) - Packet serialization/deserialization
- **Dart FFI** - Flutter ↔ Go bridge
- **BLE GATT** - Bluetooth communication
- **Android NDK** - Native library support

## Key Features

- ✅ 100% Portable - No hardcoded paths
- ✅ Two-phone BLE messaging
- ✅ Simple packet format (max 527 bytes)
- ✅ No encryption/backend (MVP scope)
- ✅ Detailed diagnostics screen
- ✅ Cross-platform build scripts

## Phase Breakdown

### Phase 1 ✅ Complete
- Portable folder structure
- Go packet serialization module
- FFI exports: `BuildPacket()`, `ParsePacket()`
- Migration guide and architecture documentation

### Phase 2 ✅ Complete
- Dart FFI bindings (`flutter/lib/ffi/ble_packet.dart`)
- Cross-platform Go Android ABI compilation scripts
- Flutter test application (7 test suites)
- Android native library integration

### Phase 3 (Next)
- Flutter UI (3 screens: Nearby Devices, Chat, Diagnostics)
- BLE GATT server/client implementation
- FFI integration with BLE logic
- Message model and state management

### Phase 4
- Two-phone testing instructions
- Debugging guide

## Detailed Documentation

- [Migration Guide](docs/MIGRATION.md) - Setup, troubleshooting, and migration steps
- [Architecture](docs/ARCHITECTURE.md) - Design decisions, packet format, and FFI interface
- [Phase 1 Completion](PHASE_1_COMPLETION.md) - Go packet serialization implementation
- [Phase 2 Completion](docs/PHASE_2_COMPLETION.md) - Dart FFI bindings and Android ABI compilation
- [Phase 2 Quick Reference](PHASE_2_QUICK_REFERENCE.md) - Quick start for Phase 2

## Testing a Build

### 1. Verify Go Works
```bash
cd go
go test ./...
```

### 2. Build Library
```bash
cd go
go build -o ../build_output/libble_packet.dll -buildmode=c-shared ./cmd/ble-packet
```

### 3. Verify Library Exists
```bash
ls -la build_output/libble_packet.*
```

### 4. Run App
```bash
cd flutter
flutter run
```

## Environment Variables

Most tools are auto-detected. If you need to override:

**Windows (PowerShell):**
```powershell
$env:GOROOT = "C:\Program Files\Go"
$env:ANDROID_SDK_ROOT = "$env:LOCALAPPDATA\Android\Sdk"
```

**macOS/Linux (Bash):**
```bash
export GOROOT="/usr/local/go"
export ANDROID_SDK_ROOT="$HOME/Android/Sdk"
```

## Troubleshooting

### Go build fails
- Verify Go is installed: `go version`
- Check Go is in PATH
- Run `go mod download` in `go/` directory

### Flutter build fails
- Run `flutter doctor` and fix any issues
- Ensure Android SDK is installed
- Delete `flutter/pubspec.lock` and retry `flutter pub get`

### Library not found in build_output/
- Verify build script ran without errors
- Check that `go/cmd/ble-packet/main.go` exists
- Try `go clean -cache` then rebuild

See [MIGRATION.md](docs/MIGRATION.md) for more troubleshooting.

## Contributing

This is an MVP. Future enhancements:
- [ ] iOS support
- [ ] End-to-end encryption
- [ ] Message persistence
- [ ] File transfer
- [ ] Database backend

## License

MIT License - See LICENSE file (to be added)

---

**Status:** Phase 1 Complete | Next: Phase 2  
**Last Updated:** 2026-06-17  
**Portable:** ✅ Ready for Migration
