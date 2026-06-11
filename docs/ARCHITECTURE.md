# Simhastha Mesh Triage — Architecture

## System Overview

Simhastha Mesh Triage is an offline-first emergency communication system designed
for the Simhastha (Kumbh) Mela and similar mass-gathering events where cellular
networks become congested or fail entirely.

## Layers

### 1. Presentation Layer (`mobile/lib/presentation/`)
- Flutter UI screens: SOS trigger, alert history, node diagnostics
- State management via BLoCs/Cubits

### 2. Application Layer (`mobile/lib/application/`)
- Orchestrates use cases: send SOS, view history, manage BLE connections
- Coordinates between domain and infrastructure

### 3. Domain Layer (`mobile/lib/domain/`, `engine/pkg/`)
- Pure business logic with no framework dependencies
- Packet codec, mesh relay rules, encryption primitives
- Abstract repository interfaces

### 4. Infrastructure Layer (`mobile/lib/infrastructure/`, `backend/`)
- Dart FFI bridge to Go engine
- BLE platform channels
- PostgreSQL repositories
- REST/WebSocket API handlers

## Data Flow

```
User taps SOS
    │
    ▼
Flutter UI → BLoC → FFI Bridge → Go Engine
    │                                  │
    │                                  ▼
    │                          Packet.Marshal()
    │                                  │
    │                                  ▼
    │                          AES-GCM Encrypt
    │                                  │
    │                                  ▼
    │                          BLE Advertise
    │                                  │
    ▼                                  ▼
Local Storage              Nearby devices scan
                                       │
                                       ▼
                              TTL > 0? ──No──► Drop
                                  │
                                 Yes
                                  │
                                  ▼
                          Seen before? ──Yes──► Drop (dedup)
                                  │
                                  No
                                  │
                                  ▼
                          Decrement TTL
                          Random jitter (50-250ms)
                          Re-advertise
                                  │
                                  ▼
                          ... relay chain ...
                                  │
                                  ▼
                          Gateway node receives
                                  │
                                  ▼
                          Upload to Backend
                                  │
                                  ▼
                          PostgreSQL + PostGIS
```
