# BLE Messenger

An Android Flutter + Go app for direct text messaging between two nearby phones, without internet or a backend. This repository implements a single-peer BLE messenger; it does not implement mesh routing or medical triage.

## What works in the implementation

- Discovery, connection, disconnect, and rescanning after the scan timeout.
- Both phones can send on one connection: acknowledged GATT writes in one direction and acknowledged indications in the other.
- Android runtime permission handling with visible errors and retry controls.
- Go packet serialization through Dart FFI, including a startup round-trip self-check.
- UTF-8 text up to **512 bytes**, split into frames that fit even the minimum BLE MTU.
- Nearby, Chat, and Diagnostics screens; packet and byte counters; connection status and central-side RSSI.
- Invalid-frame rejection, incomplete-transfer timeout, duplicate message filtering, and bounded in-memory history.

The app is intended for foreground use on **two physical Android phones, Android 7/API 24 or later**, with BLE advertising support. Keep both apps open. Messages are not persisted after app exit, and there is no application-level encryption, identity verification, delivery/read receipt, or background service. Do not use it for sensitive or emergency communications.

## Build an APK

Prerequisites:

- Flutter **3.35.6 or newer** (Dart 3.9+), Go 1.21+, and a C compiler for host FFI tests.
- JDK **17**, Android SDK platform **36**, build-tools **35.0.0**, and NDK **27.0.12077973**.
- `flutter doctor` should report a working Android toolchain. Set `JAVA_HOME`, `ANDROID_HOME`, or `ANDROID_NDK_ROOT` when tools are not auto-detected. `ANDROID_NDK_ROOT` can point to either a versioned NDK directory or its parent.

From the repository root on Windows:

```powershell
powershell -ExecutionPolicy Bypass -File scripts/build_apk.ps1
# If Flutter is not on PATH:
powershell -ExecutionPolicy Bypass -File scripts/build_apk.ps1 -Flutter C:/path/to/flutter/bin/flutter.bat
```

On Linux/macOS:

```bash
bash scripts/build_apk.sh
```

The scripts compile Go for all four Android ABIs, copy the libraries into `jniLibs`, resolve Flutter dependencies, and build the APK. Find it at:

`flutter/build/app/outputs/flutter-apk/app-debug.apk`

For development after building the libraries:

```bash
cd flutter
flutter run
```

Release builds (`-Release` in PowerShell or `--release` in Bash) currently use the Android debug signing key. Configure your own signing before public distribution. The pinned `flutter_blue_plus` dependency has its own license; the app currently selects its nonprofit mode. Review that dependency's license before commercial use.

## Use it on two phones

1. Install the same APK on both phones. Turn Bluetooth on and open BLE Messenger.
2. Grant Nearby devices access. On Android 11 and earlier, grant Location access and enable system Location for discovery.
3. Keep both phones on the Nearby screen. Scans last ten seconds; tap **Scan** again if needed. Devices without a broadcast name appear with their Bluetooth address.
4. **On one phone only**, tap the other phone. Wait for both phones to show Connected.
5. Open **Chat** on both phones and send messages in either direction. The byte counter accounts for emoji and non-ASCII characters.
6. Tap **Disconnect** before changing peers. Use **Scan** to reconnect.

If a permission was permanently denied, grant it in Android Settings → Apps → BLE Messenger → Permissions, return to the app, and tap Retry. If Bluetooth was turned off, turn it on and retry. A link failure leaves the unsent text in the composer.

## Automated checks

These scripts build a host Go shared library and run Go tests, Flutter analysis, and Flutter tests against the **real native codec**:

```powershell
powershell -ExecutionPolicy Bypass -File scripts/test.ps1
```

```bash
bash scripts/test.sh
```

`flutter test` needs `BLE_PACKET_LIBRARY` set to the absolute path of the compiled host library (`.dll`, `.so`, or `.dylib`); the scripts set it automatically. Tests cover native round trips, Unicode byte limits, fragmentation/reassembly, malformed and expired frames, controller errors/retry/disconnect, and disabled send controls.

Radio interoperability requires the [two-phone acceptance checks](docs/TESTING.md); automated host tests cannot verify physical Bluetooth behavior.

## Code map

| Location | Responsibility |
| --- | --- |
| `flutter/lib/screens/` | Discovery, chat, diagnostics, and app shell |
| `flutter/lib/state/app_controller.dart` | UI state, errors, messages, counters |
| `flutter/lib/services/ble_transport_service.dart` | Central BLE client, native peripheral bridge, link lifecycle |
| `flutter/lib/services/packet_framing.dart` | Bounded 20-byte wire frames and reassembly |
| `flutter/android/app/src/main/kotlin/com/example/ble_messenger/BlePeripheral.kt` | Permissions, advertising, GATT server, acknowledged indications |
| `flutter/lib/ffi/ble_packet.dart` | Native library loading and JSON/base64 FFI contract |
| `go/pkg/packet/` | Binary packet format and validation |
| `scripts/` | Native builds, APK builds, and tests |

See [Architecture](docs/ARCHITECTURE.md) for the packet and transport protocols.
