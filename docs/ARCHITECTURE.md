# Architecture & Design Documentation

## Project Overview

**BLE Messenger** is an Android-first Flutter + Go MVP that demonstrates direct Bluetooth Low Energy (BLE) communication between two Android phones without internet or backend.

## Design Philosophy

### Separation of Concerns
- **Go:** Packet serialization/deserialization ONLY. No BLE logic, no platform code.
- **Flutter/Dart:** UI, state management, BLE discovery, connection, and GATT operations.
- **Dart FFI:** Bridge between Dart and Go via C interop.

### Portability First
- Zero hardcoded absolute paths
- Relative paths throughout
- Platform-agnostic build scripts
- Self-contained module dependencies

## Message Packet Structure

### Byte Layout (Max 527 bytes)
```
Offset  Size    Field           Type      Description
------  ------  -------         -----     ------------------------------------------
0       1       Version         uint8     Protocol version (currently 1)
1       4       MessageID       uint32    Unique message identifier (big-endian)
5       8       Timestamp       int64     Unix timestamp in seconds (big-endian)
13      2       Length          uint16    Payload length in bytes (big-endian)
15      0-512   Payload         bytes     UTF-8 encoded text message

Total: 15 bytes header + 512 bytes max payload = 527 bytes max
```

### Example Packet (Message: "Hi")
```
Hex:  01 00 00 00 42 00 00 00 00 67 D5 A1 00 00 02 48 69
      |  |----v----|  |--------v--------|  |--v--|  |--v--|
      Version 1      MessageID = 0x42       Length=2  Payload="Hi"
                     Timestamp = unixtime
```

## Go Module: `github.com/haik/ble-messenger`

### Package Structure
```
go/
├── go.mod                              # Module manifest
├── go.sum                              # Dependency checksums
├── cmd/ble-packet/
│   └── main.go                         # FFI entry point and exports
└── pkg/packet/
    └── packet.go                       # Core serialization logic
```

### Exported FFI Functions

#### `BuildPacket(requestJSON *C.char) *C.char`
**Purpose:** Serialize a message into a BLE packet

**Input (JSON):**
```json
{
  "messageId": 66,
  "payload": "Hello World"
}
```

**Output (JSON):**
```json
{
  "success": true,
  "data": [1, 0, 0, 0, 66, ...],
  "error": ""
}
```

**Error Response (JSON):**
```json
{
  "success": false,
  "data": null,
  "error": "payload size 600 exceeds maximum 512"
}
```

#### `ParsePacket(requestJSON *C.char) *C.char`
**Purpose:** Deserialize a BLE packet into a message

**Input (JSON):**
```json
{
  "data": [1, 0, 0, 0, 66, 0, 0, 0, 0, 107, 213, 161, 0, 0, 11, 72, 101, 108, 108, 111, 32, 87, 111, 114, 108, 100]
}
```

**Output (JSON):**
```json
{
  "success": true,
  "version": 1,
  "messageId": 66,
  "timestamp": 1718620961,
  "payload": "Hello World",
  "error": ""
}
```

**Error Response (JSON):**
```json
{
  "success": false,
  "version": 0,
  "messageId": 0,
  "timestamp": 0,
  "payload": "",
  "error": "packet too small: got 10 bytes, need at least 15"
}
```

### Why JSON Over Binary FFI?

1. **Simplicity:** Avoids complex C struct marshaling
2. **Flexibility:** Easy to extend with additional fields
3. **Debugging:** Human-readable error messages
4. **Portability:** Works consistently across platforms and Dart FFI implementations
5. **Safety:** Reduces memory management complexity

## BLE GATT Design

### Service & Characteristic UUIDs
- **Service UUID:** `12345678-1234-1234-1234-1234567890ab`
- **Characteristic UUID:** `87654321-4321-4321-4321-ba0987654321`
- **Properties:** Read, Write, Notify

### Data Flow
```
Phone A (Central)                         Phone B (Peripheral)
  |                                          |
  +-- BLE Scan ------> (Discovery)          |
  |                                          |
  +-- Connect --------------------------------> BLE Server
  |                                          |
  +-- Write Packet ---> Characteristic       |
  |                    (Notification) -----> App Logic
  |                                    |
  |                    Parse Packet <--+
  |                    Display Message
  |
  (Reverse for B -> A communication)
```

## Flutter Integration Points

### Phase 3 Deliverables
1. **FFI Bindings** (`flutter/lib/ffi/ble_packet.dart`)
   - Load `libble_packet.so/dll/dylib`
   - Map `BuildPacket()` and `ParsePacket()` functions
   - Handle JSON serialization/deserialization

2. **BLE Layer** (`flutter/lib/services/ble_service.dart`)
   - Use `flutter_blue_plus` or similar package
   - Implement GattServer (phone as peripheral)
   - Implement GattClient (phone as central)

3. **State Management** (`flutter/lib/models/`)
   - Message model
   - Device model
   - Connection state

4. **UI** (`flutter/lib/screens/`)
   - Nearby Devices screen
   - Chat Window screen
   - Diagnostics screen

## Build Pipeline

### Development
```bash
# From project root
cd go
go mod download
go build -o ../build_output/libble_packet.so -buildmode=c-shared ./cmd/ble-packet

cd ../flutter
flutter pub get
flutter run
```

### Production
```bash
# Use build scripts
bash scripts/build_go_library.sh          # Unix/macOS/Linux
powershell scripts\build_go_library.ps1   # Windows

cd flutter
flutter build apk --release                # For distribution
```

## Error Handling Strategy

### Go Layer
- Return errors as JSON in the `"error"` field
- Always set `"success"` boolean flag
- Never panic or abort (graceful degradation)

### Dart/Flutter Layer
- Check `success` field first
- Log errors to diagnostics screen
- Show user-friendly error messages
- Retry on recoverable errors

### Example Flow
```dart
final response = buildPacket(messageId, "Hello");
if (!response['success']) {
  logger.error("Failed to build packet: ${response['error']}");
  showDialog("Message too long. Max 512 bytes.");
  return;
}
final bytes = response['data'] as List<int>;
await gattCharacteristic.write(bytes);
```

## Testing Strategy (Phase 3+)

### Unit Tests (Go)
```bash
cd go
go test ./...
```

### Integration Tests (Flutter)
```bash
cd flutter
flutter test
```

### End-to-End Tests (Two Phones)
- See **Phase 4** output

## Version Management

### Go Module Versioning
```bash
go mod tidy          # Clean up dependencies
go mod verify        # Verify checksums
go list -m all       # List dependencies
```

### Flutter Pubspec
```bash
flutter pub upgrade  # Update packages
flutter pub get      # Install packages
```

## Continuous Integration

Use the build scripts in CI/CD pipelines:
- GitHub Actions, GitLab CI, Jenkins, etc.
- Scripts auto-detect platform
- Fail on build errors
- Generate binaries for each platform

## Future Enhancements (Post-MVP)

- [ ] iOS support (Phase 3+)
- [ ] End-to-end encryption (Go layer)
- [ ] Message acknowledgments (protocol extension)
- [ ] File transfer (extend payload handling)
- [ ] Backend sync (optional)
- [ ] Database persistence (SQLite)

---

**Status:** Phase 1 Complete - Go Module & FFI Exports Ready  
**Next:** Phase 2 - Dart FFI Bindings & Build Scripts
