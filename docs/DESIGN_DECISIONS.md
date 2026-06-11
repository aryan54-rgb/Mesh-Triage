# Simhastha Mesh Triage — Design Decisions

This document records key design decisions and their rationale.

## DD-001: Fixed 18-Byte Packet Format (vs Protobuf/CBOR)

**Decision:** Hand-rolled fixed-size binary encoding instead of protobuf, CBOR, or MessagePack.

**Rationale:**
- Protobuf adds varint overhead (variable-length encoding complicates BLE frame budgets)
- Generated code increases binary size for mobile FFI
- 6 fixed fields → no schema evolution needed at this stage
- Zero-allocation serialization is trivial with fixed-size formats
- BLE advertisement payload is severely constrained (31 bytes legacy, ~255 extended)

**Trade-off:** If we need to add fields later, we'll version the format with a 1-byte header.

---

## DD-002: int32 × 10⁷ Coordinate Encoding (vs float32/float64)

**Decision:** Store GPS as signed int32 multiplied by 10,000,000.

**Rationale:**
- IEEE 754 float32 only gives ~7 significant digits (poor for high-precision GPS)
- float64 takes 8 bytes per coordinate (16 total, exceeding our budget)
- int32 × 10⁷ gives ~1.1cm precision in 4 bytes
- Deterministic: no cross-platform floating-point representation issues
- Same encoding as Protocol Buffers `google.type.LatLng`

---

## DD-003: Separate Go Modules for Engine and Backend

**Decision:** `engine/go.mod` and `backend/go.mod` are independent Go modules.

**Rationale:**
- Engine is compiled to a C shared library (`.so`) via `go build -buildmode=c-shared`
- Backend is a standard Go server binary
- Separate modules prevent accidental import of server-only dependencies into the mobile FFI
- Engine must remain dependency-minimal to keep the shared lib small

---

## DD-004: Big-Endian Byte Order

**Decision:** All multi-byte fields use network byte order (big-endian).

**Rationale:**
- Network byte order is the universal standard for wire protocols (TCP/IP, DNS, TLS, etc.)
- Eliminates byte-order negotiation between heterogeneous Android devices
- `encoding/binary.BigEndian` is well-tested in Go's standard library

---

## DD-005: BLE Advertising (vs GATT Connections)

**Decision:** Use BLE advertising/scanning for mesh relay, not GATT connections.

**Rationale:**
- GATT connections are 1:1 and expensive to establish/maintain
- Advertising is broadcast: one transmission reaches all nearby scanners
- No pairing or connection management overhead
- Better suited for fire-and-forget SOS relay
- Trade-off: limited payload size (mitigated by our compact 18-byte packet)
