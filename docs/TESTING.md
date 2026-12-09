# Two-phone acceptance checks

Automated tests validate codec, framing, state, and UI behavior. These checks require **two physical Android phones** and are not replaced by an emulator or host tests. Record each phone model, Android version, build, and result when executing them.

1. **Fresh install / permissions:** Open on both phones. Deny permission once; verify a helpful error appears. Grant it and retry. Both should advertise and scan.
2. **Bluetooth off:** Launch with Bluetooth disabled. Enable it and retry. Turn it off during a connection; the UI must clear the connection and sending must become unavailable.
3. **Discovery / scan timeout:** Let the scan expire. Verify the scan flag turns off and Scan starts a new scan. Place another phone nearby and discover it.
4. **Connection:** Tap the peer on one phone only. Both phones should show Connected; the initiating phone should show periodic RSSI readings. The other phone may show `--` for RSSI.
5. **Bidirectional text:** Send `Hello` from A to B and a reply from B to A. Each message appears once on the receiver, with no local echo marked as received.
6. **Unicode:** Send `नमस्ते 🌍` in both directions. Text must be identical.
7. **Maximum length:** Send 512 ASCII characters and 128 globe emoji (512 UTF-8 bytes). Each must arrive as one complete message. A 513-byte message must be blocked by the composer.
8. **Simultaneous sends:** Send a multi-frame message from each phone at roughly the same time. Each direction must reassemble independently.
9. **Link loss during send:** Move out of range or disable Bluetooth during a long message. A failed send must keep the text in the composer and not increment the sent counter. Reconnect and resend.
10. **Disconnect / reconnect:** Disconnect from each side in turn. Both UIs must clear the peer. Scan and reconnect without restarting the apps.
11. **Roles reversed:** Repeat with the other phone initiating the connection.
12. **Restart:** Close/reopen the app. It should discover again; previous chat history is intentionally gone.

Keep apps foregrounded throughout. If both users tap Connect simultaneously, disconnect/retry and initiate from one phone only. “Sent” means Bluetooth operations completed; there is no remote read or application-level delivery receipt.

## Local automated validation

Run `scripts/test.ps1` on Windows or `bash scripts/test.sh` on Linux/macOS from the repository root. Both build the host native library before Flutter tests. Run the APK build script to validate Kotlin, manifests, Gradle, and native library packaging.

## Validation record — 9 December 2026

- Go tests passed; Flutter analysis reported no issues; all 16 Flutter tests passed, including real host Dart/Go FFI round trips.
- Android debug and release builds succeeded. The final release APK's signature verified, with Flutter and Go libraries packaged for ARM64, ARMv7, and x86-64; minimum Android API 24, target API 36. Signing is the development/debug key, not a store release key.
- The release app launched in Android 15 x86-64 emulators, passed the native codec startup check, advertised, discovered the peer, and reset scan state after timeout.
- Two emulators using a shared simulated Bluetooth network exchanged messages in both directions. Exactly 512 ASCII bytes were entered and verified intact on the opposite device in both directions (38 transport frames per packet).
- The emulator test exposed a stale central connection after peripheral-side cancellation. The explicit disconnect control frame fixed it: both sides cleared their state, reconnected with reversed roles, and exchanged a message after reconnecting.
- Physical two-phone testing, including vendor radio behavior, range, background interruption, and Bluetooth/permission changes, remains outstanding. Simulated Bluetooth is not a substitute for those checks.

The final installable development build is `build_output/deliverables/BLE-Messenger.apk`, with a SHA-256 file beside it. Generated binaries are intentionally excluded from Git.
