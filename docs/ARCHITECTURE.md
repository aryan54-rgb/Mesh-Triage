# Architecture

The application has three layers: Flutter UI/state, BLE transport, and a Go packet codec. There is no backend. Go does not manage Bluetooth.

## Message flow

```text
Chat → AppController → Go BuildPacket via Dart FFI
     → frame encoder → GATT write / indication → remote frame reassembler
     → Go ParsePacket via Dart FFI → remote AppController → Chat
```

Each phone starts an Android GATT server and advertises the messenger service. One phone initiates the central connection using `flutter_blue_plus`; it stops advertising while acting as central. The other phone accepts one peer and becomes ready when that peer enables indications on the characteristic. A connection is not considered ready until service discovery and subscription finish.

Central sends use writes with response. Peripheral sends use indications (`confirm=true`) and wait for `onNotificationSent` before sending another frame. A message is shown as sent only after all transport operations finish. This is transport acknowledgement, not proof that the other app decoded/read the message. `onValueReceived` is used for incoming central data, avoiding the local-write echo of `lastValueStream`.

The native bridge uses `ble_messenger/peripheral` (methods) and `ble_messenger/peripheral_events` (events). Android GATT callbacks are marshalled onto the main thread. It owns permission requests, the server, CCCD handling, advertising, and one outstanding indication. Android 13+ uses the byte-array overload of `notifyCharacteristicChanged`; older Android uses the legacy overload.

## Packet format (Go protocol version 1)

All numeric fields use big-endian byte order.

| Offset | Bytes | Field |
| --- | --- | --- |
| 0 | 1 | Version, currently 1 |
| 1 | 4 | uint32 message ID |
| 5 | 8 | int64 Unix timestamp, seconds |
| 13 | 2 | uint16 payload byte length |
| 15 | 0–512 | UTF-8 payload |

Maximum packet size is 527 bytes. The parser rejects unsupported versions, size violations, and mismatched payload lengths. The app rejects blank messages and checks UTF-8 byte length before calling Go.

## JSON FFI contract

`BuildPacket`, `ParsePacket`, and `FreeString` are exported from a CGO shared library. Requests and responses are null-terminated UTF-8 JSON strings. Go's `encoding/json` represents `[]byte` as **base64 strings**; Dart explicitly encodes/decodes base64.

```json
{"messageId":42,"payload":"Hello"}
```

Build response: `{"success":true,"data":"<base64 packet>"}`.
Parse request: `{"data":"<base64 packet>"}`.
Parse response contains `success`, `version`, `messageId`, `timestamp`, and `payload`. An empty payload or zero-valued field may be omitted by Go's JSON tags. Failures contain `success:false` and `error`.

Dart frees input allocations in `finally` and frees output strings using Go's `FreeString`. `BLE_PACKET_LIBRARY` can override the library location for host tests. Android normally loads packaged `libble_packet.so`.

## Transport framing (version 1)

The 527-byte Go packet cannot fit a minimum-MTU GATT operation. Every write/indication is at most 20 bytes:

| Offset | Bytes | Field |
| --- | --- | --- |
| 0 | 1 | Magic `0xB1` |
| 1 | 1 | Framing version `1` |
| 2 | 2 | Transfer ID, big endian, wraps at 65536 |
| 4 | 1 | Zero-based frame index |
| 5 | 1 | Total frames (1–38) |
| 6 | 1–14 | Packet chunk |

The sender serializes frames and allows one outgoing message at a time. The receiver requires matching transfer ID, count, and sequential indices. Non-final chunks must have 14 payload bytes. It bounds the result to 527 bytes and rejects a continuation after ten seconds of inactivity. Index zero starts a new transfer. Disconnect resets reassembly; a send failure disconnects to avoid confusing late acknowledgements with a later message.

These frames are not compatible with older prototypes that wrote a raw packet directly to the characteristic. Install the same build on both phones.

The reserved seven-byte frame `B1 01 00 00 00 00 00` requests session disconnection. A user-initiated disconnect sends this frame before closing GATT. The receiver closes its side without echoing the request. This clears both UIs even on Android stacks where server-side cancellation alone leaves the central connected. Notification failure times out after two seconds and still permits local cleanup.

## Lifecycle and state

- Scan state follows the plugin stream, including timeout and stop, allowing rescans.
- BLE connection events update both the peripheral and central UI.
- Disconnection clears selected peer, writable characteristic, signal strength, subscriptions, and partial packet state.
- Messages and recent duplicate keys are capped at 500 entries and live only in memory.
- Duplicate suppression uses peer ID, packet message ID, and packet timestamp.
- Received timestamps are range-checked before constructing a Dart `DateTime`.
- UI actions catch failures and expose a retryable error banner. Send is disabled while disconnected, busy, empty, oversized, or already sending.

## Scope

Foreground Android, one peer at a time, no automatic reconnect, no mesh routing, no persistence, no application encryption or authenticated peer identity. No claim of background or emergency-message reliability. Device radio behavior must be verified with physical phones; see [TESTING.md](TESTING.md).
