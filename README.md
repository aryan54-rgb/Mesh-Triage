# Simhastha Mesh Triage

An offline-first emergency communication system for extreme network congestion or internet outages. Android devices form a Bluetooth Low Energy (BLE) mesh network and relay emergency SOS packets between nearby phones until the message reaches a gateway node with internet access.

## Architecture

```
┌─────────────┐    BLE Mesh     ┌─────────────┐    BLE Mesh     ┌─────────────┐
│  SOS Device │ ◄─────────────► │ Relay Node  │ ◄─────────────► │   Gateway   │
│  (Flutter)  │                 │  (Flutter)  │                 │  (Flutter)  │
└─────────────┘                 └─────────────┘                 └──────┬──────┘
                                                                       │
                                                                  HTTPS/WS
                                                                       │
                                                                ┌──────▼──────┐
                                                                │   Backend   │
                                                                │  (Go+PG)   │
                                                                └─────────────┘
```

## Tech Stack

| Layer       | Technology                        |
|-------------|-----------------------------------|
| Frontend    | Flutter (Dart), Android-first     |
| Engine      | Go (compiled to shared lib via CGo) |
| FFI Bridge  | Dart FFI ↔ Go C-exports           |
| Backend     | Go REST/WebSocket server          |
| Database    | PostgreSQL + PostGIS              |
| Encryption  | AES-256-GCM                       |
| Transport   | Bluetooth Low Energy 5.0          |

## Project Structure

```
simhastha-mesh-triage/
├── mobile/          # Flutter application
├── engine/          # Go core networking engine (packet codec, mesh, crypto, cache)
├── backend/         # Go backend server (REST API, WebSocket, PostgreSQL)
├── proto/           # Shared protocol documentation
├── infra/           # Docker, deployment configs
└── docs/            # Architecture documentation
```

## Getting Started

### Prerequisites

- Go 1.22+
- Flutter 3.x
- Android SDK 33+
- PostgreSQL 15+ with PostGIS
- Docker (optional, for backend)

### Run Packet Codec Tests

```bash
cd engine
go test ./pkg/packet/ -v
```

### Run Benchmarks

```bash
cd engine
go test ./pkg/packet/ -bench=. -benchmem
```

## Packet Wire Format

See [proto/PACKET_FORMAT.md](proto/PACKET_FORMAT.md) for the canonical 18-byte binary packet specification.

## License

MIT
