// Package packet implements binary serialization and deserialization for the
// Simhastha Mesh Triage SOS packet format.
//
// # Wire Format
//
// Each SOS packet is a fixed-size 18-byte big-endian binary frame:
//
//	Offset  Size  Field       Type    Description
//	0       4     PacketID    uint32  Unique identifier for deduplication
//	4       4     Timestamp   uint32  Unix epoch seconds (UTC)
//	8       4     Latitude    int32   Lat × 10⁷ (microdegree precision)
//	12      4     Longitude   int32   Lon × 10⁷ (microdegree precision)
//	16      1     TriageCode  uint8   Emergency category
//	17      1     TTL         uint8   Hop counter (decremented per relay)
//
// # Coordinate Encoding
//
// GPS coordinates are stored as signed 32-bit integers representing the
// coordinate multiplied by 10,000,000 (10⁷). This gives ~1.1cm precision
// at the equator without floating-point ambiguity.
//
// Use [EncodeLatitude] and [EncodeLongitude] to convert from float64,
// and [Packet.LatitudeFloat64] and [Packet.LongitudeFloat64] to convert back.
//
// # Zero-Allocation Serialization
//
// For hot paths (e.g., mesh relay), use [Packet.MarshalTo] with a pre-allocated
// buffer to avoid heap allocations entirely.
//
// # Usage
//
//	p := packet.Packet{
//	    PacketID:   42,
//	    Timestamp:  uint32(time.Now().Unix()),
//	    Latitude:   packet.EncodeLatitude(23.1765),
//	    Longitude:  packet.EncodeLongitude(75.7885),
//	    TriageCode: packet.TriageMedical,
//	    TTL:        10,
//	}
//
//	data, err := p.Marshal()
//	if err != nil {
//	    log.Fatal(err)
//	}
//
//	decoded, err := packet.Unmarshal(data)
//	if err != nil {
//	    log.Fatal(err)
//	}
package packet
