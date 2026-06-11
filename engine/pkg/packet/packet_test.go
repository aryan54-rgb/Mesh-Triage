package packet

import (
	"bytes"
	"encoding/binary"
	"fmt"
	"math"
	"testing"
)

// ---------------------------------------------------------------------------
// Test Helpers
// ---------------------------------------------------------------------------

// ujjainPacket returns a reference packet located at the Mahakaleshwar Temple
// in Ujjain, India — the site of Simhastha Kumbh Mela.
func ujjainPacket() Packet {
	return Packet{
		PacketID:   0x0000002A, // 42
		Timestamp:  1700000000, // 2023-11-14T22:13:20Z
		Latitude:   EncodeLatitude(23.1765),
		Longitude:  EncodeLongitude(75.7885),
		TriageCode: TriageMedical,
		TTL:        10,
	}
}

// ---------------------------------------------------------------------------
// Round-Trip Tests
// ---------------------------------------------------------------------------

func TestMarshalUnmarshalRoundTrip(t *testing.T) {
	original := ujjainPacket()

	data, err := original.Marshal()
	if err != nil {
		t.Fatalf("Marshal failed: %v", err)
	}

	if len(data) != PacketSize {
		t.Fatalf("Marshal returned %d bytes, want %d", len(data), PacketSize)
	}

	decoded, err := Unmarshal(data)
	if err != nil {
		t.Fatalf("Unmarshal failed: %v", err)
	}

	if decoded != original {
		t.Errorf("round-trip mismatch:\n  got:  %+v\n  want: %+v", decoded, original)
	}
}

func TestMarshalToRoundTrip(t *testing.T) {
	original := ujjainPacket()
	buf := make([]byte, PacketSize)

	if err := original.MarshalTo(buf); err != nil {
		t.Fatalf("MarshalTo failed: %v", err)
	}

	decoded, err := Unmarshal(buf)
	if err != nil {
		t.Fatalf("Unmarshal failed: %v", err)
	}

	if decoded != original {
		t.Errorf("MarshalTo round-trip mismatch:\n  got:  %+v\n  want: %+v", decoded, original)
	}
}

// TestMarshalToLargerBuffer verifies MarshalTo works with a buffer larger than PacketSize
// and only writes to the first 18 bytes.
func TestMarshalToLargerBuffer(t *testing.T) {
	original := ujjainPacket()
	buf := make([]byte, 64)
	sentinel := byte(0xAB)

	// Fill with sentinel
	for i := range buf {
		buf[i] = sentinel
	}

	if err := original.MarshalTo(buf); err != nil {
		t.Fatalf("MarshalTo failed: %v", err)
	}

	// Check that bytes beyond PacketSize are untouched.
	for i := PacketSize; i < len(buf); i++ {
		if buf[i] != sentinel {
			t.Errorf("MarshalTo wrote beyond PacketSize at index %d: got 0x%02X, want 0x%02X",
				i, buf[i], sentinel)
		}
	}

	// Verify the packet still decodes correctly.
	decoded, err := Unmarshal(buf[:PacketSize])
	if err != nil {
		t.Fatalf("Unmarshal failed: %v", err)
	}
	if decoded != original {
		t.Errorf("mismatch: got %+v, want %+v", decoded, original)
	}
}

// ---------------------------------------------------------------------------
// Known-Vector Test
// ---------------------------------------------------------------------------

func TestKnownVector(t *testing.T) {
	// Hand-craft the expected byte sequence for the Ujjain packet.
	expected := make([]byte, PacketSize)

	binary.BigEndian.PutUint32(expected[0:4], 0x0000002A)   // PacketID = 42
	binary.BigEndian.PutUint32(expected[4:8], 1700000000)    // Timestamp
	binary.BigEndian.PutUint32(expected[8:12], uint32(EncodeLatitude(23.1765)))
	binary.BigEndian.PutUint32(expected[12:16], uint32(EncodeLongitude(75.7885)))
	expected[16] = TriageMedical // 1
	expected[17] = 10            // TTL

	p := ujjainPacket()
	data, err := p.Marshal()
	if err != nil {
		t.Fatalf("Marshal failed: %v", err)
	}

	if !bytes.Equal(data, expected) {
		t.Errorf("known vector mismatch:\n  got:  %x\n  want: %x", data, expected)
	}
}

// TestKnownVectorExplicitBytes verifies against manually-computed byte values
// independent of the EncodeLatitude/EncodeLongitude helpers.
func TestKnownVectorExplicitBytes(t *testing.T) {
	// PacketID = 1, Timestamp = 0, Lat = 0, Lon = 0, Triage = 0, TTL = 1
	p := Packet{
		PacketID:   1,
		Timestamp:  0,
		Latitude:   0,
		Longitude:  0,
		TriageCode: TriageUnknown,
		TTL:        1,
	}

	data, err := p.Marshal()
	if err != nil {
		t.Fatalf("Marshal failed: %v", err)
	}

	want := []byte{
		0x00, 0x00, 0x00, 0x01, // PacketID = 1
		0x00, 0x00, 0x00, 0x00, // Timestamp = 0
		0x00, 0x00, 0x00, 0x00, // Latitude = 0 (equator)
		0x00, 0x00, 0x00, 0x00, // Longitude = 0 (prime meridian)
		0x00,                   // TriageCode = Unknown
		0x01,                   // TTL = 1
	}

	if !bytes.Equal(data, want) {
		t.Errorf("explicit bytes mismatch:\n  got:  %x\n  want: %x", data, want)
	}
}

// ---------------------------------------------------------------------------
// Boundary Tests
// ---------------------------------------------------------------------------

func TestBoundaryCoordinates(t *testing.T) {
	tests := []struct {
		name string
		lat  int32
		lon  int32
	}{
		{"origin", 0, 0},
		{"north_pole", MaxLatitude, 0},
		{"south_pole", MinLatitude, 0},
		{"date_line_east", 0, MaxLongitude},
		{"date_line_west", 0, MinLongitude},
		{"all_max", MaxLatitude, MaxLongitude},
		{"all_min", MinLatitude, MinLongitude},
	}

	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			p := Packet{
				PacketID:  1,
				Latitude:  tc.lat,
				Longitude: tc.lon,
				TTL:       1,
			}

			data, err := p.Marshal()
			if err != nil {
				t.Fatalf("Marshal failed for %s: %v", tc.name, err)
			}

			decoded, err := Unmarshal(data)
			if err != nil {
				t.Fatalf("Unmarshal failed for %s: %v", tc.name, err)
			}

			if decoded.Latitude != tc.lat {
				t.Errorf("latitude: got %d, want %d", decoded.Latitude, tc.lat)
			}
			if decoded.Longitude != tc.lon {
				t.Errorf("longitude: got %d, want %d", decoded.Longitude, tc.lon)
			}
		})
	}
}

func TestBoundaryTTL(t *testing.T) {
	for _, ttl := range []uint8{0, 1, 127, 255} {
		t.Run(fmt.Sprintf("TTL_%d", ttl), func(t *testing.T) {
			p := Packet{PacketID: 1, TTL: ttl}
			data, err := p.Marshal()
			if err != nil {
				t.Fatalf("Marshal failed: %v", err)
			}

			decoded, err := Unmarshal(data)
			if err != nil {
				t.Fatalf("Unmarshal failed: %v", err)
			}

			if decoded.TTL != ttl {
				t.Errorf("TTL: got %d, want %d", decoded.TTL, ttl)
			}
		})
	}
}

func TestBoundaryPacketID(t *testing.T) {
	for _, id := range []uint32{0, 1, math.MaxUint32 / 2, math.MaxUint32} {
		t.Run(fmt.Sprintf("ID_%d", id), func(t *testing.T) {
			p := Packet{PacketID: id, TTL: 1}
			data, err := p.Marshal()
			if err != nil {
				t.Fatalf("Marshal failed: %v", err)
			}

			decoded, err := Unmarshal(data)
			if err != nil {
				t.Fatalf("Unmarshal failed: %v", err)
			}

			if decoded.PacketID != id {
				t.Errorf("PacketID: got %d, want %d", decoded.PacketID, id)
			}
		})
	}
}

func TestBoundaryTimestamp(t *testing.T) {
	for _, ts := range []uint32{0, 1, math.MaxUint32} {
		t.Run(fmt.Sprintf("TS_%d", ts), func(t *testing.T) {
			p := Packet{PacketID: 1, Timestamp: ts, TTL: 1}
			data, err := p.Marshal()
			if err != nil {
				t.Fatalf("Marshal failed: %v", err)
			}

			decoded, err := Unmarshal(data)
			if err != nil {
				t.Fatalf("Unmarshal failed: %v", err)
			}

			if decoded.Timestamp != ts {
				t.Errorf("Timestamp: got %d, want %d", decoded.Timestamp, ts)
			}
		})
	}
}

func TestAllTriageCodes(t *testing.T) {
	// Verify all 256 possible triage code values round-trip correctly.
	for i := 0; i < 256; i++ {
		code := uint8(i)
		p := Packet{PacketID: 1, TriageCode: code, TTL: 1}
		data, err := p.Marshal()
		if err != nil {
			t.Fatalf("Marshal failed for triage code %d: %v", code, err)
		}

		decoded, err := Unmarshal(data)
		if err != nil {
			t.Fatalf("Unmarshal failed for triage code %d: %v", code, err)
		}

		if decoded.TriageCode != code {
			t.Errorf("TriageCode: got %d, want %d", decoded.TriageCode, code)
		}
	}
}

// ---------------------------------------------------------------------------
// Error Tests
// ---------------------------------------------------------------------------

func TestUnmarshalNilBuffer(t *testing.T) {
	_, err := Unmarshal(nil)
	if err != ErrNilBuffer {
		t.Errorf("expected ErrNilBuffer, got: %v", err)
	}
}

func TestUnmarshalShortBuffer(t *testing.T) {
	for _, size := range []int{0, 1, 10, 17} {
		t.Run(fmt.Sprintf("size_%d", size), func(t *testing.T) {
			data := make([]byte, size)
			_, err := Unmarshal(data)
			if err != ErrBufferTooShort {
				t.Errorf("size %d: expected ErrBufferTooShort, got: %v", size, err)
			}
		})
	}
}

func TestMarshalToShortBuffer(t *testing.T) {
	p := Packet{PacketID: 1, TTL: 1}
	buf := make([]byte, PacketSize-1)

	err := p.MarshalTo(buf)
	if err != ErrBufferTooShort {
		t.Errorf("expected ErrBufferTooShort, got: %v", err)
	}
}

func TestMarshalLatitudeOutOfRange(t *testing.T) {
	tests := []struct {
		name string
		lat  int32
	}{
		{"too_high", MaxLatitude + 1},
		{"too_low", MinLatitude - 1},
		{"way_too_high", math.MaxInt32},
		{"way_too_low", math.MinInt32},
	}

	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			p := Packet{PacketID: 1, Latitude: tc.lat, TTL: 1}
			_, err := p.Marshal()
			if err != ErrLatitudeOutOfRange {
				t.Errorf("expected ErrLatitudeOutOfRange, got: %v", err)
			}
		})
	}
}

func TestMarshalLongitudeOutOfRange(t *testing.T) {
	tests := []struct {
		name string
		lon  int32
	}{
		{"too_high", MaxLongitude + 1},
		{"too_low", MinLongitude - 1},
	}

	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			p := Packet{PacketID: 1, Longitude: tc.lon, TTL: 1}
			_, err := p.Marshal()
			if err != ErrLongitudeOutOfRange {
				t.Errorf("expected ErrLongitudeOutOfRange, got: %v", err)
			}
		})
	}
}

// TestUnmarshalInvalidCoordinates verifies that Unmarshal rejects payloads
// where the deserialized coordinates fall outside valid ranges.
func TestUnmarshalInvalidCoordinates(t *testing.T) {
	// Craft a payload with latitude = MaxLatitude + 1
	buf := make([]byte, PacketSize)
	binary.BigEndian.PutUint32(buf[0:4], 1)    // PacketID
	binary.BigEndian.PutUint32(buf[4:8], 0)    // Timestamp
	binary.BigEndian.PutUint32(buf[8:12], uint32(MaxLatitude+1)) // Invalid lat
	binary.BigEndian.PutUint32(buf[12:16], 0)  // Longitude
	buf[16] = 0                                 // TriageCode
	buf[17] = 1                                 // TTL

	_, err := Unmarshal(buf)
	if err != ErrLatitudeOutOfRange {
		t.Errorf("expected ErrLatitudeOutOfRange for invalid deserialized lat, got: %v", err)
	}
}

// ---------------------------------------------------------------------------
// Coordinate Encoding Tests
// ---------------------------------------------------------------------------

func TestEncodeDecodeLatitude(t *testing.T) {
	tests := []struct {
		name string
		lat  float64
	}{
		{"ujjain", 23.1765},
		{"equator", 0.0},
		{"north_pole", 90.0},
		{"south_pole", -90.0},
		{"london", 51.5074},
		{"sydney", -33.8688},
		{"small_positive", 0.0000001},
		{"small_negative", -0.0000001},
	}

	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			encoded := EncodeLatitude(tc.lat)
			p := Packet{PacketID: 1, Latitude: encoded, TTL: 1}
			decoded := p.LatitudeFloat64()

			// Should be accurate to within 1e-7 degrees (~1.1cm).
			diff := math.Abs(decoded - tc.lat)
			if diff > 1e-7 {
				t.Errorf("latitude precision loss: input=%.10f, output=%.10f, diff=%.10e",
					tc.lat, decoded, diff)
			}
		})
	}
}

func TestEncodeDecodeLongitude(t *testing.T) {
	tests := []struct {
		name string
		lon  float64
	}{
		{"ujjain", 75.7885},
		{"prime_meridian", 0.0},
		{"date_line_east", 180.0},
		{"date_line_west", -180.0},
		{"new_york", -74.0060},
		{"tokyo", 139.6917},
	}

	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			encoded := EncodeLongitude(tc.lon)
			p := Packet{PacketID: 1, Longitude: encoded, TTL: 1}
			decoded := p.LongitudeFloat64()

			diff := math.Abs(decoded - tc.lon)
			if diff > 1e-7 {
				t.Errorf("longitude precision loss: input=%.10f, output=%.10f, diff=%.10e",
					tc.lon, decoded, diff)
			}
		})
	}
}

// ---------------------------------------------------------------------------
// Stringer Test
// ---------------------------------------------------------------------------

func TestString(t *testing.T) {
	p := ujjainPacket()
	s := p.String()

	// Verify it contains key fields.
	if s == "" {
		t.Fatal("String() returned empty string")
	}

	expectedSubstrings := []string{"42", "Medical", "TTL:10"}
	for _, sub := range expectedSubstrings {
		if !contains(s, sub) {
			t.Errorf("String() = %q, missing substring %q", s, sub)
		}
	}
}

func TestTriageNameKnown(t *testing.T) {
	p := Packet{TriageCode: TriageFire}
	if name := p.TriageName(); name != "Fire" {
		t.Errorf("TriageName() = %q, want %q", name, "Fire")
	}
}

func TestTriageNameReserved(t *testing.T) {
	p := Packet{TriageCode: 200}
	name := p.TriageName()
	if !contains(name, "Reserved") {
		t.Errorf("TriageName() = %q, want it to contain 'Reserved'", name)
	}
}

// ---------------------------------------------------------------------------
// Fuzz Test
// ---------------------------------------------------------------------------

// FuzzUnmarshal feeds arbitrary byte sequences to Unmarshal to detect panics.
// Run with: go test -fuzz=FuzzUnmarshal -fuzztime=10s
func FuzzUnmarshal(f *testing.F) {
	// Seed with valid packet.
	p := ujjainPacket()
	seed, _ := p.Marshal()
	f.Add(seed)

	// Seed with edge cases.
	f.Add([]byte{})
	f.Add(make([]byte, PacketSize))
	f.Add(bytes.Repeat([]byte{0xFF}, PacketSize))

	f.Fuzz(func(t *testing.T, data []byte) {
		// Must not panic. Errors are expected and acceptable.
		pkt, err := Unmarshal(data)
		if err != nil {
			return
		}

		// If Unmarshal succeeded, Marshal must also succeed and round-trip.
		reencoded, err := pkt.Marshal()
		if err != nil {
			t.Fatalf("Unmarshal succeeded but Marshal failed: %v", err)
		}

		// Verify the first PacketSize bytes match.
		if len(data) >= PacketSize && !bytes.Equal(reencoded, data[:PacketSize]) {
			t.Errorf("round-trip mismatch:\n  input:     %x\n  reencoded: %x", data[:PacketSize], reencoded)
		}
	})
}

// ---------------------------------------------------------------------------
// Benchmarks
// ---------------------------------------------------------------------------

func BenchmarkMarshal(b *testing.B) {
	p := ujjainPacket()
	b.ReportAllocs()
	b.ResetTimer()

	for i := 0; i < b.N; i++ {
		_, _ = p.Marshal()
	}
}

func BenchmarkMarshalTo(b *testing.B) {
	p := ujjainPacket()
	buf := make([]byte, PacketSize)
	b.ReportAllocs()
	b.ResetTimer()

	for i := 0; i < b.N; i++ {
		_ = p.MarshalTo(buf)
	}
}

func BenchmarkUnmarshal(b *testing.B) {
	p := ujjainPacket()
	data, _ := p.Marshal()
	b.ReportAllocs()
	b.ResetTimer()

	for i := 0; i < b.N; i++ {
		_, _ = Unmarshal(data)
	}
}

// BenchmarkRoundTrip measures the full Marshal+Unmarshal cycle.
func BenchmarkRoundTrip(b *testing.B) {
	p := ujjainPacket()
	buf := make([]byte, PacketSize)
	b.ReportAllocs()
	b.ResetTimer()

	for i := 0; i < b.N; i++ {
		_ = p.MarshalTo(buf)
		_, _ = Unmarshal(buf)
	}
}

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

func contains(s, substr string) bool {
	return len(s) >= len(substr) && searchString(s, substr)
}

func searchString(s, substr string) bool {
	for i := 0; i <= len(s)-len(substr); i++ {
		if s[i:i+len(substr)] == substr {
			return true
		}
	}
	return false
}


